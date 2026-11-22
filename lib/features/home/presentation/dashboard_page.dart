import 'dart:convert';
import 'dart:io';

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
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:quickgui/shared/widgets/bytes_formatter.dart';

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
          IconButton(
            tooltip: context.t('Refresh'),
            onPressed: () {
              ref.invalidate(vmLibraryProvider);
              ref.invalidate(hostFreeSpaceProvider);
            },
            icon: Icon(Icons.refresh, semanticLabel: context.t('Refresh')),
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
          _hostActivityCard(context, ref, machines),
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
        child: ListTile(
          title: Text(context.t('Could not load machines')),
          subtitle: Text(
            appFailurePresenter
                .present(
                  error,
                  localize: FailureLocalizer(
                    (key, {args}) => context.t(key, args: args),
                  ),
                )
                .userMessage,
          ),
          trailing: IconButton(
            tooltip: context.t('Retry'),
            icon: Icon(Icons.refresh, semanticLabel: context.t('Retry')),
            onPressed: () => ref.invalidate(vmLibraryProvider),
          ),
        ),
      ),
      data: (items) => items.isEmpty
          ? Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.t('No virtual machines yet'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      context.t(
                        'Choose an operating system or import an existing image to get started.',
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => context.go('/create'),
                      child: Text(context.t('Create your first machine')),
                    ),
                  ],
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
                '${machine.values['cpu_cores'] ?? '—'} CPU · ${machine.values['ram'] ?? '—'} RAM',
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

  /// MET-06: aggregate host activity — sums the newest persisted
  /// sample of each running VM (from .thumbnails/*.metrics.jsonl, no
  /// extra QMP polling) into one card: combined CPU%, guest memory,
  /// disk and network throughput.
  Widget _hostActivityCard(
    BuildContext context,
    WidgetRef ref,
    List<LibraryMachine> machines,
  ) {
    final wd = ref.watch(workingDirectoryProvider);
    var cpu = 0.0;
    var mem = 0;
    var rd = 0;
    var wr = 0;
    var rx = 0;
    var tx = 0;
    var counted = 0;
    for (final m in machines.where((m) => m.state == 'running')) {
      final f = File('$wd/.thumbnails/${m.name}.metrics.jsonl');
      if (!f.existsSync()) continue;
      final lines = f.readAsLinesSync();
      if (lines.isEmpty) continue;
      final s = VmSample.fromJson(jsonDecode(lines.last));
      if (s == null) continue;
      counted++;
      cpu += s.cpuPercent?.toDouble() ?? 0;
      mem += s.balloonBytes?.toInt() ?? 0;
      rd += s.diskReadBps?.toInt() ?? 0;
      wr += s.diskWriteBps?.toInt() ?? 0;
      rx += s.netRxBps?.toInt() ?? 0;
      tx += s.netTxBps?.toInt() ?? 0;
    }
    if (counted == 0) return const SizedBox.shrink();
    String rate(int bps) => '${formatBytes(bps)}/s';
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
              children: [
                Text('CPU ${cpu.toStringAsFixed(0)}%'),
                Text(context.t('Mem {0}', args: [formatBytes(mem)])),
                Text('↓ ${rate(rd)} ↑ ${rate(wr)}'),
                Text('⭣ ${rate(rx)} ⭡ ${rate(tx)}'),
              ],
            ),
            Text(
              context.t(
                'Aggregated from {0} machine(s) with collected metrics',
                args: ['$counted'],
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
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
  Widget _stateBadge(BuildContext context, String state) {
    final scheme = Theme.of(context).colorScheme;
    final (label, color) = switch (state) {
      'running' => (context.t('Running'), Colors.green),
      'paused' => (context.t('Paused'), scheme.tertiary),
      'stale' => (context.t('Stale'), scheme.error),
      _ => (context.t('Stopped'), scheme.onSurfaceVariant),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(color: color)),
      ],
    );
  }

  /// One metric card: icon → value → label, a chevron affordance when
  /// it navigates, and a warning tint for exception states
  /// (QGUI-DASH-001/003). Focusable + semantic so it works by keyboard.
  /// Relative freshness for async metrics — 'checked just now',
  /// 'checked N s ago', 'checked N min ago'.
  String _checkedAgo(BuildContext context, DateTime? at) {
    if (at == null) return '';
    final s = DateTime.now().difference(at).inSeconds;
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
