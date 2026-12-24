import 'package:quickgui/features/diagnostics/application/ports/host_probe.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';
import 'package:quickgui/features/machines/domain/vm_config_value.dart';
import 'package:quickgui/features/machines/domain/vm_sorting.dart';
import 'package:quickgui/features/machines/domain/vm_start_gate.dart';

/// QGUI-P1-044 — host-port conflict facts for the start gate. Only
/// explicitly configured ports can conflict: absent keys are
/// auto-assigned by the backend through the port registry, which
/// already dedups them. Unparseable values and probe failures yield
/// no facts — occupation that cannot be established must never invent
/// a refusal, exactly like the memory preflight.
Future<List<StartPortConflict>> probeStartPortConflicts(
  HostProbe probe,
  Map<String, String?> confValues,
) async {
  final conflicts = <StartPortConflict>[];

  Future<void> probePort(int port, String service) async {
    // 0/negative is not a bindable port — backends treat it as
    // unconfigured (auto-assign), and auto-assignment cannot conflict.
    if (port <= 0) return;
    try {
      if (await probe.isTcpPortOccupied(port)) {
        conflicts.add(StartPortConflict(port: port, service: service));
      }
    } catch (_) {
      // Probe failure — no fact, no refusal.
    }
  }

  for (final (key, service) in [('ssh_port', 'ssh'), ('spice_port', 'spice')]) {
    final raw = confValues[key];
    if (raw == null) continue;
    final port = int.tryParse(raw.trim());
    if (port == null) continue;
    await probePort(port, service);
  }

  // `port_forwards` arrives as the raw array payload `("h:g" "h:g")`
  // when the conf uses the array form (what the settings editor
  // writes) or as a whitespace/comma-separated scalar in legacy
  // confs — both spellings split into host:guest rules the same way.
  final forwardsRaw = confValues['port_forwards'];
  if (forwardsRaw != null) {
    final rules = forwardsRaw.trim().startsWith('(')
        ? parseVmArray(forwardsRaw)
        : forwardsRaw
              .split(RegExp(r'[\s,]+'))
              .where((part) => part.trim().isNotEmpty)
              .toList();
    for (final rule in rules) {
      final parts = rule.trim().split(':');
      if (parts.length != 2) continue;
      final hostPort = int.tryParse(parts[0].trim());
      if (hostPort == null) continue;
      await probePort(hostPort, 'forward');
    }
  }
  return conflicts;
}

/// QGUI-P0-021 — fact gathering for the start gate outside the
/// library manager. The manager evaluates [evaluateStartGate] with
/// facts from its own scan (fresher and free); satellite start paths
/// — the post-download offer, the routed details page — cannot see
/// that scan, so they gather the same facts from the backend
/// inventory instead.
///
/// The degradation contract is identical everywhere: any fact that
/// cannot be gathered (inventory unsupported, probe failure, missing
/// ram key) degrades the check it feeds, never invents a refusal.
class StartGateCheck {
  StartGateCheck(this._backend, this._probe);

  final VirtualizationBackend _backend;
  final HostProbe _probe;

  /// The decision for starting [vmName] right now. [confRam] is the
  /// raw conf `ram` value when the caller has it at hand — the
  /// inventory entry is the fallback source. [confValues] carries the
  /// port-relevant conf keys when the caller has them — without it
  /// the port-conflict check simply does not run (QGUI-P1-044 keeps
  /// the degradation contract: no facts, no refusal).
  Future<StartGateDecision> evaluate(
    String vmName, {
    required int maxRunning,
    required int reserveMb,
    String? confRam,
    Map<String, String?>? confValues,
  }) async {
    var runningCount = 0;
    String? ramRaw = confRam;
    try {
      final inventory = await _backend.listInventory();
      for (final entry in inventory.values) {
        if (entry.state == 'running') runningCount++;
        if (entry.vm == vmName && (ramRaw == null || ramRaw.isEmpty)) {
          ramRaw = entry.ram;
        }
      }
    } catch (_) {
      // Inventory unsupported or unreachable — the cap check degrades
      // to "only this start counts", exactly like an unprobeable host
      // degrades the memory preflight.
      runningCount = 0;
    }
    final vmRamMb = parseSizeMb(ramRaw);
    final availBytes = await _probe.hostAvailableMemoryBytes();
    final portConflicts = confValues == null
        ? const <StartPortConflict>[]
        : await probeStartPortConflicts(_probe, confValues);
    return evaluateStartGate(
      vmRamMb: vmRamMb ?? 0,
      runningCount: runningCount,
      hostAvailableMb: vmRamMb == null || availBytes == null
          ? null
          : availBytes ~/ (1024 * 1024),
      maxRunning: maxRunning,
      reserveMb: reserveMb,
      portConflicts: portConflicts,
    );
  }
}
