/// Domain model for the graceful-shutdown taxonomy (QGUI-P0-022).
///
/// A shutdown is a *process*, not a command: the guest is asked to
/// power off through the cleanest available channel, the request is
/// then observed until the machine actually leaves the running state,
/// and only a guest that ignores the request past its grace period is
/// force-stopped. Force is the escalation of last resort — never the
/// first response — because it discards unsaved guest state.
library;

/// How a graceful shutdown request was delivered to the guest.
enum ShutdownMethod {
  /// The qemu guest agent orchestrated an OS-level shutdown — the
  /// cleanest path: the guest runs its own poweroff sequence.
  guestAgent,

  /// ACPI `system_powerdown` over the QEMU monitor — the guest still
  /// gets a clean request, but no OS cooperation is guaranteed beyond
  /// what the firmware/os do with the power button event.
  acpi,
}

/// Lifecycle of one observed shutdown.
enum ShutdownPhase {
  /// The backend accepted the request; the guest is expected to be
  /// winding down.
  waiting,

  /// The grace period elapsed with the guest still running and the
  /// escalation was not cancelled — the VM is being force-stopped.
  forceEscalating,

  /// The VM left the running state (guest finished, or was forced).
  completed,

  /// The shutdown request itself was rejected (no control channel,
  /// VM not running) or the force escalation failed.
  failed,
}

/// One in-flight graceful shutdown, tracked for the activity surface.
class PendingShutdown {
  const PendingShutdown({
    required this.vmName,
    required this.method,
    required this.requestedAt,
    required this.forceDeadline,
    this.escalationCancelled = false,
    this.forcing = false,
  });

  final String vmName;
  final ShutdownMethod method;
  final DateTime requestedAt;

  /// When the VM will be force-stopped if still running — unless
  /// [escalationCancelled] is set first. The deadline is the visible
  /// contract of the grace period: the user can always see how long
  /// is left and opt out of the force entirely.
  final DateTime forceDeadline;

  /// True when the user explicitly cancelled the automatic force
  /// escalation. The shutdown keeps being observed — the guest may
  /// still finish on its own — but no force will ever come from this
  /// tracker again.
  final bool escalationCancelled;

  /// True once the grace period elapsed and the force-stop is in
  /// flight — the surface shows "forcing" rather than a countdown
  /// that no longer applies.
  final bool forcing;

  PendingShutdown copyWith({bool? escalationCancelled, bool? forcing}) =>
      PendingShutdown(
        vmName: vmName,
        method: method,
        requestedAt: requestedAt,
        forceDeadline: forceDeadline,
        escalationCancelled: escalationCancelled ?? this.escalationCancelled,
        forcing: forcing ?? this.forcing,
      );

  /// Seconds until the force deadline — negative once elapsed.
  int secondsToForce(DateTime now) => forceDeadline.difference(now).inSeconds;
}
