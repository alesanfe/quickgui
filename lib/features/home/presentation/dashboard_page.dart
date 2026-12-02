import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:go_router/go_router.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/activity/presentation/operation_tile.dart';
import 'package:quickgui/features/activity/presentation/activity_page.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_stats_sampler.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/core/errors/app_failure_presenter.dart';
import 'package:quickgui/shared/components/molecules/empty_state.dart';
import 'package:quickgui/shared/components/molecules/error_retry_tile.dart';
import 'package:quickgui/shared/widgets/bytes_formatter.dart';
import 'package:quickgui/shared/widgets/sparkline.dart';
import 'package:quickgui/shared/widgets/vm_state_label.dart';
import 'package:quickgui/shared/components/atoms/labeled_icon_button.dart';

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(vmLibraryProvider);
    final activity = ref.watch(activityProvider);
    final available = ref.watch(backendAvailableProvider);
    final free = ref.watch(hostFreeSpaceProvider);
    final machines = library.asData?.value ?? const <LibraryMachine>[];
    return Scaffold(
      appBar: AppBar(
        title: Text(context.t('Home')),
        actions: [
          LabeledIconButton(
            icon: Icons.refresh,
            label: context.t('Refresh'),
            onPressed: () {
              ref.invalidate(vmLibraryProvider);
              ref.invalidate(hostFreeSpaceProvider);
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            context.t('Welcome to Quickgui'),
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 8),
          Text(context.t('Create, run and manage your virtual machines.')),
          const SizedBox(height: 24),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton.icon(
                key: const ValueKey('nav.create-machine'),
                onPressed: () => context.go('/create'),
                icon: const Icon(Icons.add),
                label: Text(context.t('Create a machine')),
              ),
              OutlinedButton.icon(
                key: const ValueKey('nav.import-disk'),
                onPressed: () => context.go('/create'),
                icon: const Icon(Icons.upload_file),
                label: Text(context.t('Import a disk image')),
              ),
            ],
          ),
          const SizedBox(height: 24),
          _metricsWrap(context, ref, machines, free),
          const SizedBox(height: 24),
          _hostActivityCard(context, ref),
          const SizedBox(height: 24),
          _backendStatusCard(context, available),
          const SizedBox(height: 24),
          Text(
            context.t('Machines'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          _machinesSection(context, ref, library),
          const SizedBox(height: 24),
          ..._activitySection(context, activity),
        ],
      ),
    );
  }

  /// Actionable metrics (QGUI-DASH-002): each card navigates to the
  /// filtered/related view, so it reads as interactive — chevron +
  /// pointer — not as a static figure.
  Widget _metricsWrap(
    BuildContext context,
    WidgetRef ref,
    List<LibraryMachine> machines,
    AsyncValue<int?> free,
  ) {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        _metric(
          context,
          Icons.computer,
          context.t('Machines'),
          '${machines.length}',
          route: '/machines',
        ),
        _metric(
          context,
          Icons.play_circle,
          context.t('Running'),
          '${machines.where((m) => m.active).length}',
          route: '/machines?status=running',
        ),
        // Zero warnings is a healthy state — a neutral check
        // reads as "all clear" instead of an active alert.
        _metric(
          context,
          machines.any((m) => m.state == 'stale')
              ? Icons.warning_amber
              : Icons.check_circle_outline,
          context.t('Warnings'),
          '${machines.where((m) => m.state == 'stale').length}',
          route: '/machines?status=stale',
          warning: machines.any((m) => m.state == 'stale'),
        ),
        _metric(
          context,
          Icons.storage,
          context.t('Free disk space'),
          free.when(
            data: (value) => value == null ? '—' : formatBytes(value),
            loading: () => '…',
            error: (_, _) => '—',
          ),
          route: '/diagnostics',
          // Under ~10 GB VM creation/resizes will likely fail.
          warning: (free.asData?.value ?? 1 << 40) < (10 << 30),
          subtitle: _checkedAgo(
            context,
            ref.watch(hostFreeSpaceCheckedAtProvider),
          ),
        ),
      ],
    );
  }

  /// Backend availability tile — routes to diagnostics when quickemu
  /// is missing or the check failed.
  Widget _backendStatusCard(BuildContext context, AsyncValue<bool> available) {
    return Card(
      child: ListTile(
        leading: Icon(
          available.asData?.value == true
              ? Icons.check_circle_outline
              : Icons.info_outline,
        ),
        title: Text(context.t('Backend status')),
        subtitle: Text(
          available.when(
            data: (ok) => ok
                ? context.t('Quickemu is available')
                : context.t(
                    'Quickemu is unavailable. Open diagnostics for installation help.',
                  ),
            loading: () => context.t('Checking…'),
            error: (_, _) => context.t('Could not check Quickemu'),
          ),
        ),
        trailing: TextButton(
          onPressed: () => context.go('/diagnostics'),
          child: Text(context.t('Diagnostics')),
        ),
      ),
    );
  }

  /// Machine library states — loading bar, error card with retry, the
  /// getting-started empty card, or the attention summary card.
  Widget _machinesSection(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<List<LibraryMachine>> library,
  ) {
    return library.when(
      loading: () => const LinearProgressIndicator(),
      error: (error, _) => Card(
        child: ErrorRetryTile(
          title: context.t('Could not load machines'),
          subtitle: appFailurePresenter
              .present(
                error,
                localize: FailureLocalizer(
                  (key, {args}) => context.t(key, args: args),
                ),
              )
              .userMessage,
          actionLabel: context.t('Retry'),
          onRetry: () => ref.invalidate(vmLibraryProvider),
        ),
      ),
      data: (items) => items.isEmpty
          ? Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: EmptyState(
                  icon: Icons.computer,
                  title: context.t('No virtual machines yet'),
                  message: context.t(
                    'Choose an operating system or import an existing image to get started.',
                  ),
                  action: FilledButton(
                    onPressed: () => context.go('/create'),
                    child: Text(context.t('Create your first machine')),
                  ),
                ),
              ),
            )
          : _attentionCard(context, items),
    );
  }

  /// Attention summary, not a second library — the machine grid lives
  /// in /machines. The dashboard surfaces only what needs a glance:
  /// rows for machines that are not stopped (running first, then
  /// paused, then stale warnings), a calm "all stopped" line when the
  /// fleet is idle, and one entry point into the full library.
  Widget _attentionCard(BuildContext context, List<LibraryMachine> items) {
    const rank = {'running': 0, 'paused': 1, 'stale': 2};
    final attention = items.where((m) => m.state != 'stopped').toList()
      ..sort((a, b) => (rank[a.state] ?? 3).compareTo(rank[b.state] ?? 3));
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final machine in attention.take(4))
            ListTile(
              leading: const Icon(Icons.computer),
              title: Text(machine.name),
              subtitle: Text(
                context.t(
                  '{0} CPU · {1} RAM',
                  args: [
                    machine.values['cpu_cores'] ?? '—',
                    machine.values['ram'] ?? '—',
                  ],
                ),
              ),
              // Live region so screen readers hear state transitions.
              trailing: Semantics(
                liveRegion: true,
                child: _stateBadge(context, machine.state),
              ),
              onTap: () => context.push(
                '/machines/${Uri.encodeComponent(machine.name)}',
              ),
            ),
          if (attention.isEmpty)
            ListTile(
              leading: Icon(
                Icons.check_circle_outline,
                color: scheme.onSurfaceVariant,
              ),
              title: Text(
                context.t('All machines are stopped'),
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ),
          if (attention.length > 4)
            ListTile(
              dense: true,
              title: Text(
                context.t('+{0} more', args: ['${attention.length - 4}']),
              ),
            ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.grid_view_outlined),
            title: Text(
              context.t('View all {0} machines', args: ['${items.length}']),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go('/machines'),
          ),
        ],
      ),
    );
  }

  /// Live fleet activity: `fleetStatsProvider` polls `vmStats` for
  /// every running VM (bounded fan-out, paused while the window is
  /// hidden) and yields summed samples — the card shows current
  /// totals plus CPU/memory sparklines over the sampled window.
  /// Hidden until the first tick reports at least one VM.
  Widget _hostActivityCard(BuildContext context, WidgetRef ref) {
    final ticks =
        ref.watch(fleetStatsProvider).whenData((v) => v).value ??
        const <FleetTick>[];
    if (ticks.isEmpty) return const SizedBox.shrink();
    final samples = [for (final t in ticks) t.sample];
    final last = samples.last;
    final reported = ticks.last.vms;
    String rate(num? bps) =>
        bps == null ? '—' : '${formatBytes(bps.toInt())}/s';
    final cpuText = last.cpuPercent == null
        ? '—'
        : '${last.cpuPercent!.toStringAsFixed(0)}%';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.monitor_heart_outlined),
                const SizedBox(width: 8),
                Text(
                  context.t('Host activity'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 24,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(context.t('CPU {0}', args: [cpuText])),
                Text(
                  context.t(
                    'Mem {0}',
                    args: [formatBytes(last.balloonBytes?.toInt() ?? 0)],
                  ),
                ),
                _metricIcon(
                  context,
                  icon: Icons.arrow_downward,
                  semantic: context.t(
                    'Disk read {0}',
                    args: [rate(last.diskReadBps)],
                  ),
                  value: rate(last.diskReadBps),
                ),
                _metricIcon(
                  context,
                  icon: Icons.arrow_upward,
                  semantic: context.t(
                    'Disk write {0}',
                    args: [rate(last.diskWriteBps)],
                  ),
                  value: rate(last.diskWriteBps),
                ),
                _metricIcon(
                  context,
                  icon: Icons.download_outlined,
                  semantic: context.t(
                    'Download {0}',
                    args: [rate(last.netRxBps)],
                  ),
                  value: rate(last.netRxBps),
                ),
                _metricIcon(
                  context,
                  icon: Icons.upload_outlined,
                  semantic: context.t(
                    'Upload {0}',
                    args: [rate(last.netTxBps)],
                  ),
                  value: rate(last.netTxBps),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _fleetSpark(
                    context,
                    samples,
                    context.t('CPU'),
                    (s) => s.cpuPercent?.toDouble(),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _fleetSpark(
                    context,
                    samples,
                    context.t('Memory'),
                    (s) => s.balloonBytes?.toDouble(),
                  ),
                ),
              ],
            ),
            Text(
              context.t(
                'Live across {0} running machine(s)',
                args: ['$reported'],
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  /// Directional metric — the arrow is an Icon (not a unicode glyph)
  /// so screen readers get a real label via [semantic] instead of a
  /// bare "downwards arrow" or nothing; the visible text stays the
  /// bare rate, compact like the other metrics.
  Widget _metricIcon(
    BuildContext context, {
    required IconData icon,
    required String semantic,
    required String value,
  }) {
    return Semantics(
      label: semantic,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 3),
            Text(value),
          ],
        ),
      ),
    );
  }

  /// Compact sparkline for the fleet card — same normalisation as the
  /// per-VM monitor, labelled above the 28 px plot.
  Widget _fleetSpark(
    BuildContext context,
    List<VmSample> samples,
    String label,
    double? Function(VmSample) get,
  ) {
    final vals = <double>[
      for (final s in samples)
        if (get(s) != null) get(s)!,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelSmall),
        SizedBox(
          height: 28,
          child: vals.length < 2
              ? Center(
                  child: Text(
                    context.t('no data'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                )
              : CustomPaint(
                  painter: SparklinePainter(
                    vals,
                    max: vals.reduce((a, b) => a > b ? a : b),
                  ),
                  size: const Size(double.infinity, 28),
                ),
        ),
      ],
    );
  }

  /// Recent activity header, running/history tiles and the empty
  /// state with its contextual next step (D-2).
  List<Widget> _activitySection(BuildContext context, ActivityState activity) {
    return [
      Row(
        children: [
          Expanded(
            child: Text(
              context.t('Recent activity'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          TextButton(
            onPressed: () => context.go('/activity'),
            child: Text(context.t('View all')),
          ),
        ],
      ),
      for (final operation in activity.active) OperationTile(op: operation),
      for (final entry in activity.history.take(5))
        HistoryEntryTile(entry: entry),
      if (activity.active.isEmpty && activity.history.isEmpty)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(
                Icons.history,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  context.t(
                    'No activity yet. Downloads and machine operations will show up here.',
                  ),
                ),
              ),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.add),
                label: Text(context.t('Create a machine')),
                onPressed: () => context.go('/create'),
              ),
            ],
          ),
        ),
    ];
  }

  /// Compact status badge matching the details-pane state colours.
  Widget _stateBadge(BuildContext context, String state) => VmStateBadge(state);

  /// One metric card: icon → value → label, a chevron affordance when
  /// it navigates, and a warning tint for exception states
  /// (QGUI-DASH-001/003). Focusable + semantic so it works by keyboard.
  /// Relative freshness for async metrics — 'checked just now',
  /// 'checked N s ago', 'checked N min ago'.
  String _checkedAgo(BuildContext context, DateTime? at) {
    if (at == null) return '';
    final s = clock.now().difference(at).inSeconds;
    if (s < 5) return context.t('checked just now');
    if (s < 60) return context.t('checked {0} s ago', args: ['$s']);
    return context.t('checked {0} min ago', args: ['${s ~/ 60}']);
  }

  Widget _metric(
    BuildContext context,
    IconData icon,
    String label,
    String value, {
    String? route,
    bool warning = false,
    String subtitle = '',
  }) {
    final scheme = Theme.of(context).colorScheme;
    final iconColor = warning ? scheme.error : scheme.primary;
    final chevron = route != null
        ? Icon(Icons.chevron_right, size: 18, color: scheme.onSurfaceVariant)
        : null;
    // At large text scales the horizontal layout leaves ~120px for text
    // and labels wrap mid-word ("Machine s") — stack vertically so value
    // and label use the full card width (VISTA-027 V-200-1). Cards with
    // a subtitle ("checked just now") stack too — the side column is
    // too narrow for two text lines (VISTA-037).
    final stacked =
        subtitle.isNotEmpty || MediaQuery.textScalerOf(context).scale(1) > 1.4;
    return SizedBox(
      width: 190,
      child: Card(
        color: warning ? scheme.errorContainer : null,
        child: InkWell(
          onTap: route == null ? null : () => context.go(route),
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Icon(icon, color: iconColor),
                          const Spacer(),
                          ?chevron,
                        ],
                      ),
                      const SizedBox(height: 12),
                      // Extreme values ("999.9 GB") shrink instead of
                      // wrapping mid-token or overflowing the card.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          value,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                      ),
                      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  )
                : Row(
                    children: [
                      Icon(icon, color: iconColor),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                value,
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall,
                              ),
                            ),
                            Text(label),
                            if (subtitle.isNotEmpty)
                              Text(
                                subtitle,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                          ],
                        ),
                      ),
                      ?chevron,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
