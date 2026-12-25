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

  Future<int?> findFor(String service, int oldPort) {
    if (service == 'ssh') {
      return backend.findFreeRegistryPort(
        lo: sshPortRange.$1,
        hi: sshPortRange.$2,
      );
    }
    if (service == 'spice') {
      return backend.findFreeRegistryPort(
        lo: spicePortRange.$1,
        hi: spicePortRange.$2,
      );
    }
    // Forwarded ports have no canonical range — they are user-picked
    // host ports. Scan a window above the taken one: close enough to
    // stay memorable, wide enough to matter.
    return backend.findFreeRegistryPort(lo: oldPort + 1, hi: oldPort + 100);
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
