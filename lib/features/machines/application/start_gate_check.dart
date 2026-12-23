import 'package:quickgui/features/diagnostics/application/ports/host_probe.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';
import 'package:quickgui/features/machines/domain/vm_sorting.dart';
import 'package:quickgui/features/machines/domain/vm_start_gate.dart';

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
  /// inventory entry is the fallback source.
  Future<StartGateDecision> evaluate(
    String vmName, {
    required int maxRunning,
    required int reserveMb,
    String? confRam,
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
    return evaluateStartGate(
      vmRamMb: vmRamMb ?? 0,
      runningCount: runningCount,
      hostAvailableMb: vmRamMb == null || availBytes == null
          ? null
          : availBytes ~/ (1024 * 1024),
      maxRunning: maxRunning,
      reserveMb: reserveMb,
    );
  }
}
