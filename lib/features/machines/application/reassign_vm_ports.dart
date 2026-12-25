import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';
import 'package:quickgui/features/machines/application/ports/vm_config_store.dart';
import 'package:quickgui/features/machines/domain/vm_config_value.dart';
import 'package:quickgui/features/machines/domain/vm_start_gate.dart';

/// The launcher's own auto-assignment ranges (quickemu-launch hw.go
/// and spice.go) — reassignment must choose ports the backend would
/// have chosen, so a reassigned machine stays inside the ranges the
/// global registry coordinates.
const sshPortRange = (22220, 22319);
const spicePortRange = (5930, 5939);

/// Outcome of one key's reassignment — surfaced so the user sees
/// exactly what changed before the retry.
class PortReassignment {
  const PortReassignment({
    required this.key,
    required this.oldPort,
    required this.newPort,
  });

  final String key;
  final int oldPort;
  final int newPort;
}

/// QGUI-P1-044: rewrites the conf's conflicting ports with free ones
/// chosen through the global registry. The registry consulted is the
/// same file the launcher locks against, so the reassignment cannot
/// pick a port another instance reserved but has not bound yet — the
/// gap plain socket-probing would fall through.
///
/// Returns the applied reassignments. Keys whose range is exhausted
/// are left untouched and reported in `unresolved` — partial progress
/// is honest progress: a machine with one of two conflicts fixed is
/// closer to starting, and the gate re-runs on retry anyway.
Future<({List<PortReassignment> applied, List<String> unresolved})>
reassignVmPorts(
  VmConfigStore store,
  VirtualizationBackend backend,
  String confPath,
  List<StartPortConflict> conflicts,
) async {
  final applied = <PortReassignment>[];
  final unresolved = <String>[];

  // Ports this machine already claims — conflicted or not — plus
  // every port this run assigns. `findFreeRegistryPort` probes what
  // is bound/reserved NOW: a port this run just reassigned is neither,
  // so without the exclusion set two reassignments in the same pass
  // can land on the same port and write a worse conf than the one
  // they fixed. The conf's own healthy ports count too — reassigning
  // a forward onto the machine's own ssh port is the same failure.
  final taken = <int>{};
  for (final key in ['ssh_port', 'spice_port']) {
    final raw = store.read(confPath, key);
    final port = raw == null ? null : int.tryParse(raw.trim());
    if (port != null) taken.add(port);
  }
  final forwardsRaw0 = store.read(confPath, 'port_forwards');
  if (forwardsRaw0 != null) {
    final rules0 = forwardsRaw0.trim().startsWith('(')
        ? parseVmArray(forwardsRaw0)
        : forwardsRaw0
              .split(RegExp(r'[\s,]+'))
              .where((part) => part.trim().isNotEmpty)
              .toList();
    for (final rule in rules0) {
      final parts = rule.trim().split(':');
      final hostPort = parts.length == 2 ? int.tryParse(parts[0].trim()) : null;
      if (hostPort != null) taken.add(hostPort);
    }
  }

  Future<int?> findFor(String service, int oldPort) async {
    var lo = switch (service) {
      'ssh' => sshPortRange.$1,
      'spice' => spicePortRange.$1,
      // Forwarded ports have no canonical range — they are user-picked
      // host ports. Scan a window above the taken one: close enough to
      // stay memorable, wide enough to matter.
      _ => oldPort + 1,
    };
    final hi = switch (service) {
      'ssh' => sshPortRange.$2,
      'spice' => spicePortRange.$2,
      _ => oldPort + 100,
    };
    while (lo <= hi) {
      final free = await backend.findFreeRegistryPort(lo: lo, hi: hi);
      if (free == null) return null;
      if (!taken.contains(free)) return free;
      // `find` always returns the first free port — resume the scan
      // above the excluded one instead of looping on it forever.
      lo = free + 1;
    }
    return null;
  }

  // Single-port keys first — one conf write per key.
  for (final (service, key) in [('ssh', 'ssh_port'), ('spice', 'spice_port')]) {
    final conflict = conflicts.where((c) => c.service == service).firstOrNull;
    if (conflict == null) continue;
    final free = await findFor(service, conflict.port);
    if (free == null) {
      unresolved.add('$service ${conflict.port}');
      continue;
    }
    store.write(confPath, key, '$free');
    taken.add(free);
    applied.add(
      PortReassignment(key: key, oldPort: conflict.port, newPort: free),
    );
  }

  // Forwarded ports rewrite inside the port_forwards array — the
  // guest side never changes, only the host endpoint moves.
  final forwardConflicts = conflicts.where((c) => c.service == 'forward');
  if (forwardConflicts.isNotEmpty) {
    final raw = store.read(confPath, 'port_forwards');
    if (raw != null) {
      final rules = raw.trim().startsWith('(')
          ? parseVmArray(raw)
          : raw
                .split(RegExp(r'[\s,]+'))
                .where((part) => part.trim().isNotEmpty)
                .toList();
      final rewritten = <String>[];
      var dirty = false;
      for (final rule in rules) {
        final parts = rule.trim().split(':');
        final hostPort = parts.length == 2
            ? int.tryParse(parts[0].trim())
            : null;
        final conflicted = forwardConflicts.any((c) => c.port == hostPort);
        if (hostPort == null || !conflicted) {
          rewritten.add(rule.trim());
          continue;
        }
        final free = await findFor('forward', hostPort);
        if (free == null) {
          rewritten.add(rule.trim());
          unresolved.add('forward $hostPort');
          continue;
        }
        rewritten.add('$free:${parts[1].trim()}');
        taken.add(free);
        applied.add(
          PortReassignment(
            key: 'port_forwards',
            oldPort: hostPort,
            newPort: free,
          ),
        );
        dirty = true;
      }
      if (dirty) {
        store.write(
          confPath,
          'port_forwards',
          '(${rewritten.map((r) => '"$r"').join(' ')})',
        );
      }
    }
  }
  return (applied: applied, unresolved: unresolved);
}
