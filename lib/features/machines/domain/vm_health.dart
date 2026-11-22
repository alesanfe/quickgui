import 'package:quickgui/features/machines/domain/guest_ip.dart';

/// Severity of one health indicator — maps to icon + colour in the
/// presentation layer; the domain stays widget-free (QG-041).
enum HealthLevel { ok, info, warn, bad }

/// What a health row measures. Presentation owns the label msgid —
/// the domain emits the kind, never display strings (MNT-002).
enum HealthCheckKind {
  machineState,
  guestAgent,
  forwardedPorts,
  hostDiskSpace,
  recentIssues,
}

/// Which message a row shows. Presentation maps each value to its
/// msgid through an exhaustive switch — a new variant cannot ship
/// untranslated the way a free-form string could.
enum HealthDetail {
  stateStale,
  stateRunning,
  statePaused,
  stateStopped,
  agentReady,
  agentNoAddress,
  agentMissing,
  agentUnsupported,
  portsRegistered,
  portsMissing,
  diskUnknown,

  /// `{0} GiB free.` — [HealthCheck.detailArgs] carries the value.
  diskFree,
  issuesNone,

  /// `{0} journal event(s) need attention (24 h).` — args carry the
  /// count.
  issuesAttention,
}

class HealthCheck {
  const HealthCheck(this.kind, this.level, this.detail, [this.detailArgs]);

  final HealthCheckKind kind;
  final HealthLevel level;
  final HealthDetail detail;

  /// Positional args for `{0}`… placeholders in the detail msgid.
  final List<String>? detailArgs;
}

/// Aggregates per-VM health signals into a small, ordered checklist:
/// runtime state, guest-agent reachability, forwarded-port readiness,
/// host headroom and recent journal issues. Pure so the mapping can
/// be asserted without pumping widgets.
class VmHealthReport {
  VmHealthReport._();

  static const int lowDiskBadBytes = 5 * 1024 * 1024 * 1024; // 5 GiB
  static const int lowDiskWarnBytes = 20 * 1024 * 1024 * 1024; // 20 GiB

  static List<HealthCheck> build({
    required String state,
    required GuestIpStatus agent,
    required bool portsPresent,
    required int? freeBytes,
    required int recentIssues,
  }) {
    final running = state == 'running' || state == 'paused';
    final checks = <HealthCheck>[
      HealthCheck(
        HealthCheckKind.machineState,
        switch (state) {
          'stale' => HealthLevel.bad,
          'running' => HealthLevel.ok,
          _ => HealthLevel.info,
        },
        switch (state) {
          'stale' => HealthDetail.stateStale,
          'running' => HealthDetail.stateRunning,
          'paused' => HealthDetail.statePaused,
          _ => HealthDetail.stateStopped,
        },
      ),
    ];
    if (running) {
      checks.addAll([
        HealthCheck(
          HealthCheckKind.guestAgent,
          switch (agent) {
            GuestIpStatus.ready => HealthLevel.ok,
            GuestIpStatus.noAddress ||
            GuestIpStatus.agentMissing => HealthLevel.warn,
            GuestIpStatus.unsupported => HealthLevel.info,
          },
          switch (agent) {
            GuestIpStatus.ready => HealthDetail.agentReady,
            GuestIpStatus.noAddress => HealthDetail.agentNoAddress,
            GuestIpStatus.agentMissing => HealthDetail.agentMissing,
            GuestIpStatus.unsupported => HealthDetail.agentUnsupported,
          },
        ),
        HealthCheck(
          HealthCheckKind.forwardedPorts,
          portsPresent ? HealthLevel.ok : HealthLevel.warn,
          portsPresent
              ? HealthDetail.portsRegistered
              : HealthDetail.portsMissing,
        ),
      ]);
    }
    checks.add(
      HealthCheck(
        HealthCheckKind.hostDiskSpace,
        switch (freeBytes) {
          null => HealthLevel.info,
          < lowDiskBadBytes => HealthLevel.bad,
          < lowDiskWarnBytes => HealthLevel.warn,
          _ => HealthLevel.ok,
        },
        freeBytes == null ? HealthDetail.diskUnknown : HealthDetail.diskFree,
        freeBytes == null
            ? null
            : [(freeBytes / (1024 * 1024 * 1024)).toStringAsFixed(1)],
      ),
    );
    checks.add(
      HealthCheck(
        HealthCheckKind.recentIssues,
        recentIssues == 0 ? HealthLevel.ok : HealthLevel.warn,
        recentIssues == 0
            ? HealthDetail.issuesNone
            : HealthDetail.issuesAttention,
        recentIssues == 0 ? null : ['$recentIssues'],
      ),
    );
    return checks;
  }
}
