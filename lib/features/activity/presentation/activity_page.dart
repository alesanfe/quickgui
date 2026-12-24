import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quickgui/features/machines/application/start_queue.dart';
import 'package:quickgui/features/machines/application/shutdown_orchestrator.dart';
import 'package:quickgui/features/machines/domain/vm_shutdown.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:go_router/go_router.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/activity/domain/failure_origin.dart';
import 'package:quickgui/features/activity/presentation/operation_tile.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/downloads/providers/download_tasks_provider.dart';
import 'package:quickgui/shared/components/molecules/copy_chip.dart';
import 'package:quickgui/shared/components/molecules/empty_state.dart';
import 'package:quickgui/shared/components/atoms/section_header.dart';
import 'package:quickgui/shared/models/operation_state.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/shared/components/atoms/destructive_button.dart';
import 'package:quickgui/shared/widgets/app_failure_snackbar.dart';
import 'package:quickgui/shared/components/molecules/filter_search_field.dart';
import 'package:quickgui/shared/components/molecules/notice_banner.dart';
import 'package:quickgui/shared/components/atoms/labeled_icon_button.dart';
part 'activity_tiles.dart';

/// Activity centre: tabbed view of in-flight operations plus the
/// persisted history, filterable by status, kind, target, age,
/// retryability, attention state and free text (QG-014). Filters are
/// persisted across sessions.
class ActivityPage extends ConsumerStatefulWidget {
  const ActivityPage({super.key});

  @override
  ConsumerState<ActivityPage> createState() => _ActivityPageState();
}

enum _StatusTab { running, succeeded, failed, cancelled, all }

class _ActivityPageState extends ConsumerState<ActivityPage> {
  _StatusTab _tab = _StatusTab.all;
  ActivityFilter _filter = const ActivityFilter();
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'activity-search');
  var _restored = false;

  /// P0-030: user-controlled freeze of visual updates. When non-null
  /// the page renders this snapshot instead of live state — entries
  /// stop moving, inserting and animating so the user can read and
  /// act on a stable list. Operations keep running and completing
  /// underneath; the controller state is untouched.
  ActivityState? _frozen;

  void _toggleVisualFreeze() {
    setState(() {
      if (_frozen == null) {
        _frozen = ref.read(activityProvider);
      } else {
        _frozen = null;
      }
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _restoreFilters() async {
    final prefs = ref.read(preferencesRepositoryProvider);
    final raw = await prefs.getAs<String>(prefActivityFilters);
    if (!mounted || raw == null || raw.isEmpty) return;
    try {
      final json = jsonDecode(raw);
      if (json is Map<String, dynamic>) {
        setState(() {
          _filter = ActivityFilter.fromJson(json);
          _searchCtrl.text = _filter.query;
          _tab = switch (_filter.status) {
            OperationStatus.succeeded => _StatusTab.succeeded,
            OperationStatus.failed => _StatusTab.failed,
            OperationStatus.cancelled => _StatusTab.cancelled,
            _ => _StatusTab.all,
          };
        });
      }
    } catch (_) {
      // Corrupt preference: keep defaults.
    }
  }

  void _apply(ActivityFilter next) {
    setState(() => _filter = next);
    final prefs = ref.read(preferencesRepositoryProvider);
    prefs.set(prefActivityFilters, jsonEncode(next.toJson()));
  }

  void _setTab(_StatusTab tab) {
    setState(() => _tab = tab);
    _apply(
      _filter.copyWith(
        status: () => switch (tab) {
          _StatusTab.succeeded => OperationStatus.succeeded,
          _StatusTab.failed => OperationStatus.failed,
          _StatusTab.cancelled => OperationStatus.cancelled,
          _ => null,
        },
      ),
    );
  }

  void _clearFilters() {
    _searchCtrl.clear();
    setState(() => _tab = _StatusTab.all);
    _apply(const ActivityFilter());
  }

  /// Failed entries whose retry can run unattended — destructive
  /// (requiresConfirmation), plan-regenerating or already in-flight
  /// retries stay manual (QG-014).
  List<OperationHistoryEntry> _retryableFailed(
    List<OperationHistoryEntry> entries,
  ) {
    final notifier = ref.read(activityProvider.notifier);
    return [
      for (final e in entries)
        if (e.canRetry &&
            !(e.retrySpec?.requiresConfirmation ?? false) &&
            !notifier.retryInFlight(e))
          e,
    ];
  }

  Future<void> _retryAllFailed() async {
    for (final e in _retryableFailed(ref.read(activityProvider).history)) {
      if (!mounted) return;
      try {
        await dispatchOperationRetry(ref, e);
      } catch (_) {
        // Individual failures are surfaced on the entry's tile.
      }
    }
  }

  /// Dumps the persisted operation history as pretty JSON to a
  /// user-picked file — the data already serialises via
  /// [OperationHistoryEntry.toJson] for the SharedPreferences store.
  Future<void> _exportHistory(List<OperationHistoryEntry> entries) async {
    final payload = const JsonEncoder.withIndent('  ').convert({
      'exportedAt': DateTime.now().toIso8601String(),
      'operations': [for (final e in entries) e.toJson()],
    });
    Uri? uri;
    try {
      uri = await FilePicker.saveFile(
        dialogTitle: context.t('Export activity history'),
        fileName: 'quickgui-activity.json',
        bytes: utf8.encode(payload),
      );
    } catch (e) {
      if (mounted) {
        showAppFailureSnackBar(context, e);
      }
      return;
    }
    if (uri == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.t('History exported to {0}', args: [uri.toFilePath()]),
        ),
      ),
    );
  }

  /// Range → translated label. Labels are produced eagerly so each
  /// msgid stays a literal `context.t()` the extractor can see.
  List<(Duration?, String)> _timeRanges(BuildContext context) => [
    (null, context.t('All time')),
    (const Duration(hours: 1), context.t('Last hour')),
    (const Duration(hours: 24), context.t('Last 24 hours')),
    (const Duration(days: 7), context.t('Last 7 days')),
    (const Duration(days: 30), context.t('Last 30 days')),
  ];

  @override
  Widget build(BuildContext context) {
    if (!_restored) {
      _restored = true;
      _restoreFilters();
    }
    final live = ref.watch(activityProvider);
    // The freeze only affects what is rendered — `live` keeps
    // updating (and completing operations) regardless.
    final activity = _frozen ?? live;
    final all = activity.history;
    final now = clock.now();
    final counts = <OperationStatus, int>{
      for (final s in OperationStatus.values)
        s: all.where((e) => e.status == s).length,
    };
    final interrupted = counts[OperationStatus.interrupted] ?? 0;
    final cancelledCount =
        (counts[OperationStatus.cancelled] ?? 0) + interrupted;
    final kinds = all.map((e) => e.kind).toSet().toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    final targets = all.map((e) => e.target).toSet().toList()..sort();
    // Origins that actually occur in the history — offering buckets
    // nothing can ever match is dead weight.
    final origins =
        all
            .map((e) => classifyFailureOrigin(e.failureCode))
            .where((o) => o != FailureOrigin.unknown)
            .toSet()
            .toList()
          ..sort((a, b) => a.index.compareTo(b.index));

    final filtered = [
      for (final e in all)
        if (_filter.matches(e, now)) e,
    ];
    final visibleActive = [
      for (final op in activity.active)
        if ((_filter.kind == null || op.kind == _filter.kind) &&
            (_filter.target == null || op.target == _filter.target) &&
            (_filter.query.isEmpty ||
                '${op.target} ${op.kind.wire}'.toLowerCase().contains(
                  _filter.query.toLowerCase(),
                )))
          op,
    ];

    final tabs = [
      (context.t('In progress'), activity.active.length),
      (context.t('Completed'), counts[OperationStatus.succeeded] ?? 0),
      (context.t('Failed'), counts[OperationStatus.failed] ?? 0),
      (context.t('Cancelled'), cancelledCount),
      (context.t('All'), all.length),
    ];
    final requiresActionCount = all.where((e) => e.requiresAction).length;

    return CallbackShortcuts(
      // Keyboard parity with the manager: Ctrl+F jumps to search.
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _searchFocus.requestFocus,
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.t('Activity')),
          actions: [
            LabeledIconButton(
              icon: _frozen == null
                  ? Icons.pause_circle_outline
                  : Icons.play_circle_outline,
              label: _frozen == null
                  ? context.t('Pause visual updates')
                  : context.t('Resume visual updates'),
              onPressed: _toggleVisualFreeze,
            ),
            if (_filter.isActive || _tab != _StatusTab.all)
              LabeledIconButton(
                icon: Icons.filter_alt_off,
                label: context.t('Clear filters'),
                onPressed: _clearFilters,
              ),
            if (all.isNotEmpty)
              LabeledIconButton(
                icon: Icons.download_outlined,
                label: context.t('Export history'),
                onPressed: () => _exportHistory(all),
              ),
            if (all.isNotEmpty)
              LabeledIconButton(
                icon: Icons.clear_all,
                label: context.t('Clear history'),
                onPressed: () =>
                    ref.read(activityProvider.notifier).clearHistory(),
              ),
          ],
        ),
        // QGUI-P0-059: the history is the one unbounded part of this
        // page — users can raise the retention cap into the thousands,
        // and a plain ListView would realize every tile up front. The
        // bounded chrome (banners, filters, the handful of in-progress
        // operations) stays in a box adapter; the history entries are
        // a lazily-built sliver.
        body: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ACT-002: a dead --op-watch stream pauses live
                    // progress — say so instead of letting tiles look
                    // silently frozen.
                    if (activity.degradedStreams.isNotEmpty) ...[
                      _streamDegradedBanner(activity.degradedStreams),
                      const SizedBox(height: 12),
                    ],
                    if (_frozen != null) ...[
                      _visualFreezeBanner(live),
                      const SizedBox(height: 12),
                    ],
                    // The whole filter bar hides on an empty history —
                    // disabled controls still read as dead weight above
                    // the empty-state call to action (VISTA-036).
                    if (all.isNotEmpty) _searchField(),
                    if (all.isNotEmpty) const SizedBox(height: 12),
                    _filterChips(
                      all,
                      tabs,
                      kinds,
                      targets,
                      origins,
                      requiresActionCount,
                    ),
                    const SizedBox(height: 16),
                    if (_tab == _StatusTab.running ||
                        _tab == _StatusTab.all) ...[
                      if (visibleActive.isNotEmpty)
                        SectionHeader(
                          context.t('In progress'),
                          prominent: true,
                        ),
                      for (final op in visibleActive) OperationTile(op: op),
                      if (visibleActive.isNotEmpty) const SizedBox(height: 16),
                    ],
                    if (filtered.isNotEmpty || visibleActive.isNotEmpty)
                      SectionHeader(
                        context.t('History'),
                        prominent: true,
                        // Bulk retry for failed operations that can be
                        // re-dispatched without user confirmation —
                        // destructive ones keep their per-entry confirm
                        // (QG-014).
                        trailing: _retryableFailed(all).isEmpty
                            ? null
                            : TextButton.icon(
                                icon: const Icon(Icons.replay, size: 18),
                                label: Text(
                                  context.t(
                                    'Retry all ({0})',
                                    args: ['${_retryableFailed(all).length}'],
                                  ),
                                ),
                                onPressed: _retryAllFailed,
                              ),
                      ),
                    if (filtered.isEmpty && visibleActive.isEmpty)
                      _emptyState(),
                  ],
                ),
              ),
            ),
            if (filtered.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                sliver: SliverList.builder(
                  itemCount: filtered.length,
                  itemBuilder: (context, index) =>
                      _HistoryTile(entry: filtered[index]),
                ),
              )
            else
              const SliverToBoxAdapter(child: SizedBox(height: 16)),
          ],
        ),
      ),
    );
  }

  /// P0-030 freeze banner: visual updates are paused at the user's
  /// request. Reports how much work landed underneath the frozen
  /// view so pausing never hides completion.
  Widget _visualFreezeBanner(ActivityState live) {
    final scheme = Theme.of(context).colorScheme;
    final frozen = _frozen!;
    // History is bounded and merges duplicates — count entries in the
    // live history the frozen view never showed, by identity.
    final frozenIds = frozen.history.map((e) => e.id).toSet();
    final newCompletions = live.history
        .where((e) => !frozenIds.contains(e.id))
        .length;
    final subtitle = newCompletions > 0
        ? context.t(
            '{0} operation(s) finished while paused',
            args: ['$newCompletions'],
          )
        : context.t('Operations are still running and being tracked');
    return Card(
      margin: EdgeInsets.zero,
      child: NoticeBanner(
        icon: Icons.pause_circle_outline,
        color: scheme.primary,
        title: context.t('Visual updates paused'),
        subtitle: subtitle,
        action: TextButton(
          onPressed: _toggleVisualFreeze,
          child: Text(context.t('Resume')),
        ),
      ),
    );
  }

  /// ACT-002 banner: push streams for these targets died mid-operation.
  /// Ops still complete via their own futures — only live progress is
  /// affected, and the controller auto-resubscribes with backoff.
  Widget _streamDegradedBanner(Set<String> targets) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: NoticeBanner(
        icon: Icons.cloud_off_outlined,
        color: scheme.error,
        title: context.t(
          'Live updates paused for {0} — operations are still tracked to completion',
          args: [targets.join(', ')],
        ),
      ),
    );
  }

  /// Search box bound to `_searchCtrl` — clear button appears only
  /// when a query is present.
  Widget _searchField() {
    return FilterSearchField(
      controller: _searchCtrl,
      focusNode: _searchFocus,
      hint: context.t('Search by machine, message or error code'),
      outlined: true,
      onChanged: (v) => _apply(_filter.copyWith(query: v.trim())),
    );
  }

  /// Tab chips plus the secondary kind/target/age/retryable/
  /// requires-action filters — the secondary ones are pointless over
  /// an empty history, so they hide until there is something to
  /// filter (V-01/D-2 residual).
  Widget _filterChips(
    List<OperationHistoryEntry> all,
    List<(String, int)> tabs,
    List<OperationKind> kinds,
    List<String> targets,
    List<FailureOrigin> origins,
    int requiresActionCount,
  ) {
    final timeRanges = _timeRanges(context);
    final timeLabel = timeRanges
        .firstWhere(
          (e) => e.$1 == _filter.maxAge,
          orElse: () => timeRanges.first,
        )
        .$2;
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (all.isNotEmpty)
          for (var i = 0; i < tabs.length; i++)
            FilterChip(
              selected: _tab == _StatusTab.values[i],
              label: Text(
                tabs[i].$2 > 0 ? '${tabs[i].$1} (${tabs[i].$2})' : tabs[i].$1,
              ),
              onSelected: (_) => _setTab(_StatusTab.values[i]),
            ),
        if (all.isNotEmpty) const VerticalDivider(),
        if (all.isNotEmpty && kinds.length > 1)
          _FilterMenuChip<OperationKind?>(
            tooltip: context.t('Filter by type'),
            icon: Icons.filter_list,
            label: _filter.kind == null
                ? context.t('Type')
                : operationKindLabel(context, _filter.kind!),
            items: [
              PopupMenuItem(child: Text(context.t('All types'))),
              for (final k in kinds)
                PopupMenuItem(
                  value: k,
                  child: Text(operationKindLabel(context, k)),
                ),
            ],
            onSelected: (k) => _apply(_filter.copyWith(kind: () => k)),
          ),
        if (all.isNotEmpty && targets.length > 1)
          _FilterMenuChip<String?>(
            tooltip: context.t('Filter by machine'),
            icon: Icons.computer,
            label: _filter.target ?? context.t('Machine'),
            items: [
              PopupMenuItem(child: Text(context.t('All machines'))),
              for (final t in targets) PopupMenuItem(value: t, child: Text(t)),
            ],
            onSelected: (t) => _apply(_filter.copyWith(target: () => t)),
          ),
        if (all.isNotEmpty)
          _FilterMenuChip<Duration?>(
            tooltip: context.t('Filter by time'),
            icon: Icons.schedule,
            label: timeLabel,
            items: [
              for (final (duration, label) in timeRanges)
                PopupMenuItem(value: duration, child: Text(label)),
            ],
            onSelected: (d) => _apply(_filter.copyWith(maxAge: () => d)),
          ),
        if (all.isNotEmpty && origins.isNotEmpty)
          _FilterMenuChip<FailureOrigin?>(
            tooltip: context.t('Filter by failure origin'),
            icon: Icons.error_outline,
            label: _filter.failureOrigin == null
                ? context.t('Failure origin')
                : failureOriginLabel(context, _filter.failureOrigin!),
            items: [
              PopupMenuItem(child: Text(context.t('All origins'))),
              for (final o in origins)
                PopupMenuItem(
                  value: o,
                  child: Text(failureOriginLabel(context, o)),
                ),
            ],
            onSelected: (o) => _apply(_filter.copyWith(failureOrigin: () => o)),
          ),
        if (all.isNotEmpty)
          FilterChip(
            selected: _filter.retryableOnly,
            label: Text(context.t('Retryable only')),
            onSelected: (v) => _apply(_filter.copyWith(retryableOnly: v)),
          ),
        if (all.isNotEmpty)
          FilterChip(
            selected: _filter.requiresActionOnly,
            avatar: requiresActionCount > 0
                ? Badge(label: Text('$requiresActionCount'))
                : null,
            label: Text(context.t('Requires action')),
            tooltip: context.t(
              'Operations waiting for your input or retry decision',
            ),
            onSelected: (v) => _apply(_filter.copyWith(requiresActionOnly: v)),
          ),
      ],
    );
  }

  /// Empty state — plain "no activity" with a create call-to-action
  /// when unfiltered, or the no-match message under active filters.
  Widget _emptyState() {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Center(
        child: EmptyState(
          icon: Icons.history,
          title: context.t('No activity'),
          message: !_filter.isActive
              ? context.t(
                  'No activity yet. Downloads and machine '
                  'operations will show up here.',
                )
              : context.t('No operations match the current filters.'),
          action: !_filter.isActive
              ? FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: Text(context.t('Create a machine')),
                  onPressed: () => context.push('/create'),
                )
              : null,
        ),
      ),
    );
  }
}

/// Dropdown filter rendered as a compact chip — the kind / machine /
/// age selectors in the filter bar share this shape.
class _FilterMenuChip<T> extends StatelessWidget {
  const _FilterMenuChip({
    required this.tooltip,
    required this.icon,
    required this.label,
    required this.items,
    required this.onSelected,
  });

  final String tooltip;
  final IconData icon;
  final String label;
  final List<PopupMenuEntry<T>> items;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<T>(
      tooltip: tooltip,
      onSelected: onSelected,
      itemBuilder: (_) => items,
      child: Chip(avatar: Icon(icon, size: 18), label: Text(label)),
    );
  }
}
