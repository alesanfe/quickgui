import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/features/machines/domain/guest_ip.dart';
import 'package:quickgui/features/machines/domain/vm_health.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';

/// At-a-glance health summary for one VM (QG-041): state, guest-agent
/// reachability, forwarded-port registration, host headroom and
/// recent journal issues. Purely informational — actions still live
/// in the Console/Connection surfaces.
class VmHealthCard extends ConsumerWidget {
  const VmHealthCard({
    required this.vm,
    required this.confPath,
    required this.state,
    super.key,
  });

  final String vm;
  final String confPath;
  final String state;

  (IconData, Color) _icon(HealthLevel level, ColorScheme scheme) =>
      switch (level) {
        HealthLevel.ok => (Icons.check_circle_outline, Colors.green),
        HealthLevel.info => (Icons.info_outline, scheme.onSurfaceVariant),
        HealthLevel.warn => (Icons.warning_amber_outlined, Colors.orange),
        HealthLevel.bad => (Icons.error_outline, scheme.error),
      };

  /// Check kind → localized label. Exhaustive on the enum — a new
  /// [HealthCheckKind] fails to compile here until it gets a msgid.
  static String _checkLabel(BuildContext context, HealthCheckKind kind) =>
      switch (kind) {
        HealthCheckKind.machineState => context.t('Machine state'),
        HealthCheckKind.guestAgent => context.t('Guest agent'),
        HealthCheckKind.forwardedPorts => context.t('Forwarded ports'),
        HealthCheckKind.hostDiskSpace => context.t('Host disk space'),
        HealthCheckKind.recentIssues => context.t('Recent issues'),
      };

  /// Check detail → localized text (with `{0}` args intact). Also
  /// exhaustive — [HealthDetail] values cannot leak through
  /// untranslated.
  static String _checkDetail(
    BuildContext context,
    HealthDetail detail,
    List<String>? args,
  ) => switch (detail) {
    HealthDetail.stateStale => context.t(
      'Stale — the process exited unexpectedly.',
    ),
    HealthDetail.stateRunning => context.t('Running'),
    HealthDetail.statePaused => context.t('Paused'),
    HealthDetail.stateStopped => context.t('Stopped'),
    HealthDetail.agentReady => context.t(
      'Answering — network details available.',
    ),
    HealthDetail.agentNoAddress => context.t('Up, but no network address yet.'),
    HealthDetail.agentMissing => context.t(
      'Not answering — qemu-guest-agent missing or stopped.',
    ),
    HealthDetail.agentUnsupported => context.t(
      'This backend cannot query the agent.',
    ),
    HealthDetail.portsRegistered => context.t(
      'SPICE/SSH port forwards registered.',
    ),
    HealthDetail.portsMissing => context.t(
      'No forwarded ports registered yet.',
    ),
    HealthDetail.diskUnknown => context.t('Free space unknown.'),
    HealthDetail.diskFree => context.t('{0} GiB free.', args: args),
    HealthDetail.issuesNone => context.t(
      'No crashes or failed operations in the last 24 h.',
    ),
    HealthDetail.issuesAttention => context.t(
      '{0} journal event(s) need attention (24 h).',
      args: args,
    ),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agent = ref.watch(guestIpProvider(confPath)).asData?.value.status;
    final freeBytes = ref.watch(hostFreeSpaceProvider).asData?.value;
    final issues = ref.watch(vmRecentIssuesProvider(vm)).asData?.value ?? 0;
    final running = state == 'running' || state == 'paused';
    final portsPresent = File(p.join(p.dirname(confPath), vm, '$vm.ports'))
        .existsSync();

    final checks = VmHealthReport.build(
      state: state,
      agent: agent ?? GuestIpStatus.unsupported,
      portsPresent: running && portsPresent,
      freeBytes: freeBytes,
      recentIssues: issues,
    );

    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.monitor_heart_outlined),
            title: Text(context.t('Health')),
            dense: true,
          ),
          const Divider(height: 1),
          for (final check in checks)
            Builder(
              builder: (context) {
                final (icon, color) = _icon(check.level, scheme);
                return ListTile(
                  dense: true,
                  leading: Icon(icon, color: color, size: 20),
                  title: Text(_checkLabel(context, check.kind)),
                  subtitle: Text(
                    _checkDetail(context, check.detail, check.detailArgs),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
