/// QGUI-P0-021 — admission control for VM starts. Pure domain: the
/// decision is a function of already-gathered facts, so it is fully
/// unit-testable and the presentation layer never re-implements the
/// arithmetic inline.
///
/// Two independent protections:
///
/// - **Running cap**: a configurable ceiling on simultaneously running
///   QEMU processes. Running one more VM than the host can hold is not
///   an error the backend reports — it is a slow-motion freeze the
///   user experiences. The cap makes the limit explicit instead.
/// - **RAM preflight**: the host must keep a reserve after accounting
///   for the new guest. Guests do not allocate their full conf `ram`
///   at once, but admitting a start that cannot possibly fit is how
///   the OOM killer picks a random victim — often the wrong one.
///
/// Neither check is a hard guarantee (memory is dynamic); they exist
/// to refuse starts that are *obviously* wrong, with the reason shown
/// to the user rather than a silent queue or a mysterious failure.
library;

/// Why a start was refused.
enum StartBlockReason { cap, memory, portConflict }

/// QGUI-P1-044 — one host-port conflict fact: [service] names what
/// the VM wants the port for ('ssh', 'spice' or a forward rule),
/// [port] is occupied by something that is not this VM. The gate is
/// pure — probing and attribution live in the fact-gathering layer,
/// so what arrives here is already the adjudicated truth.
class StartPortConflict {
  const StartPortConflict({required this.port, required this.service});

  final int port;
  final String service;
}

class StartGateDecision {
  const StartGateDecision.allow()
    : allowed = true,
      reason = null,
      conflicts = null;

  const StartGateDecision.block(this.reason, {this.conflicts})
    : allowed = false;

  final bool allowed;
  final StartBlockReason? reason;

  /// Occupied host ports when [reason] is
  /// [StartBlockReason.portConflict] — null otherwise. Carried so the
  /// presentation layer can name the exact ports instead of a generic
  /// "something is in the way".
  final List<StartPortConflict>? conflicts;
}

/// Evaluates whether a VM requiring [vmRamMb] mebibytes may start.
///
/// - [runningCount]: VMs currently running (any pool).
/// - [hostAvailableMb]: host memory available *now* (MemAvailable or
///   equivalent). Null means "could not be determined" — the gate
///   then degrades to the cap check only, because blocking every
///   start on a probe failure would be strictly worse than no
///   preflight at all.
/// - [maxRunning]: configured cap; 0 or negative disables it.
/// - [reserveMb]: host memory to keep free after the new guest's
///   worst-case allocation; validated upstream, never negative here.
/// - [portConflicts]: host ports the VM explicitly configures that
///   are already occupied by something else (QGUI-P1-044). Empty when
///   probing found nothing or could not probe — occupation that
///   cannot be established must never invent a refusal, matching the
///   memory contract. Only explicitly configured ports arrive here:
///   unconfigured ports are auto-assigned by the backend through the
///   port registry, which already dedups them.
StartGateDecision evaluateStartGate({
  required int vmRamMb,
  required int runningCount,
  required int? hostAvailableMb,
  required int maxRunning,
  required int reserveMb,
  List<StartPortConflict> portConflicts = const [],
}) {
  if (maxRunning > 0 && runningCount >= maxRunning) {
    return const StartGateDecision.block(StartBlockReason.cap);
  }
  // Certain failure before heuristic: an occupied host port makes the
  // qemu bind fail deterministically, while the memory check is a
  // worst-case estimate — the actionable fact surfaces first.
  if (portConflicts.isNotEmpty) {
    return StartGateDecision.block(
      StartBlockReason.portConflict,
      conflicts: portConflicts,
    );
  }
  if (hostAvailableMb != null && hostAvailableMb < vmRamMb + reserveMb) {
    return const StartGateDecision.block(StartBlockReason.memory);
  }
  return const StartGateDecision.allow();
}
