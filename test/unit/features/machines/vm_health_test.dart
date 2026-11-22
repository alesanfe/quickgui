// Covers the health-check mapping (QG-041): every signal renders a
// deterministic level so the card can trust the domain output.
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/guest_ip.dart';
import 'package:quickgui/features/machines/domain/vm_health.dart';

List<HealthCheck> report({
  String state = 'running',
  GuestIpStatus agent = GuestIpStatus.ready,
  bool ports = true,
  int? free = 40 * 1024 * 1024 * 1024,
  int issues = 0,
}) => VmHealthReport.build(
  state: state,
  agent: agent,
  portsPresent: ports,
  freeBytes: free,
  recentIssues: issues,
);

void main() {
  HealthCheck check(List<HealthCheck> checks, HealthCheckKind kind) =>
      checks.singleWhere((c) => c.kind == kind);

  test('healthy running VM is all ok/info', () {
    final checks = report();
    expect(
      checks.every(
        (c) => c.level == HealthLevel.ok || c.level == HealthLevel.info,
      ),
      isTrue,
    );
    expect(check(checks, HealthCheckKind.machineState).level, HealthLevel.ok);
    expect(check(checks, HealthCheckKind.guestAgent).level, HealthLevel.ok);
  });

  test('stopped VM skips agent/port checks entirely', () {
    final checks = report(state: 'stopped');
    expect(check(checks, HealthCheckKind.machineState).level, HealthLevel.info);
    expect(checks.any((c) => c.kind == HealthCheckKind.guestAgent), isFalse);
    expect(
      checks.any((c) => c.kind == HealthCheckKind.forwardedPorts),
      isFalse,
    );
  });

  test('stale state is bad — it means an unexpected exit', () {
    final c = check(report(state: 'stale'), HealthCheckKind.machineState);
    expect(c.level, HealthLevel.bad);
    expect(c.detail, HealthDetail.stateStale);
  });

  test('paused keeps agent checks but shows info state', () {
    final checks = report(state: 'paused', agent: GuestIpStatus.noAddress);
    expect(check(checks, HealthCheckKind.machineState).level, HealthLevel.info);
    expect(check(checks, HealthCheckKind.guestAgent).level, HealthLevel.warn);
    expect(
      check(checks, HealthCheckKind.machineState).detail,
      HealthDetail.statePaused,
    );
  });

  test('missing agent warns, unsupported only informs', () {
    expect(
      check(
        report(agent: GuestIpStatus.agentMissing),
        HealthCheckKind.guestAgent,
      ).level,
      HealthLevel.warn,
    );
    final unsupported = check(
      report(agent: GuestIpStatus.unsupported),
      HealthCheckKind.guestAgent,
    );
    expect(unsupported.level, HealthLevel.info);
    expect(unsupported.detail, HealthDetail.agentUnsupported);
  });

  test('absent ports file warns while running', () {
    expect(
      check(report(ports: false), HealthCheckKind.forwardedPorts).level,
      HealthLevel.warn,
    );
  });

  test('disk space: <5 GiB bad, <20 GiB warn, else ok, null informs', () {
    expect(
      check(
        report(free: 4 * 1024 * 1024 * 1024),
        HealthCheckKind.hostDiskSpace,
      ).level,
      HealthLevel.bad,
    );
    expect(
      check(
        report(free: 10 * 1024 * 1024 * 1024),
        HealthCheckKind.hostDiskSpace,
      ).level,
      HealthLevel.warn,
    );
    final ok = check(report(), HealthCheckKind.hostDiskSpace);
    expect(ok.level, HealthLevel.ok);
    expect(ok.detail, HealthDetail.diskFree);
    expect(ok.detailArgs, ['40.0']);
    final unknown = check(report(free: null), HealthCheckKind.hostDiskSpace);
    expect(unknown.level, HealthLevel.info);
    expect(unknown.detail, HealthDetail.diskUnknown);
  });

  test('recent journal issues warn, none is ok', () {
    final issues = check(report(issues: 3), HealthCheckKind.recentIssues);
    expect(issues.level, HealthLevel.warn);
    expect(issues.detail, HealthDetail.issuesAttention);
    expect(issues.detailArgs, ['3']);
    expect(
      check(report(), HealthCheckKind.recentIssues).detail,
      HealthDetail.issuesNone,
    );
  });
}
