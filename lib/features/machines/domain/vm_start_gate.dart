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
enum StartBlockReason { cap, memory }

class StartGateDecision {
  const StartGateDecision.allow() : allowed = true, reason = null;

  const StartGateDecision.block(this.reason) : allowed = false;

  final bool allowed;
  final StartBlockReason? reason;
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
StartGateDecision evaluateStartGate({
  required int vmRamMb,
  required int runningCount,
  required int? hostAvailableMb,
  required int maxRunning,
  required int reserveMb,
}) {
  if (maxRunning > 0 && runningCount >= maxRunning) {
    return const StartGateDecision.block(StartBlockReason.cap);
  }
  if (hostAvailableMb != null && hostAvailableMb < vmRamMb + reserveMb) {
    return const StartGateDecision.block(StartBlockReason.memory);
  }
  return const StartGateDecision.allow();
}
