part of 'automation_page.dart';

class _ExternalRunsCard extends ConsumerStatefulWidget {
  const _ExternalRunsCard({required this.runs});

  final List<AutomationRunSummary> runs;

  @override
  ConsumerState<_ExternalRunsCard> createState() => _ExternalRunsCardState();
}

class _ExternalRunsCardState extends ConsumerState<_ExternalRunsCard> {
  Timer? _rescan;
  String _statusFilter = '';
  String _originFilter = '';
  bool _resumableOnly = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _scheduleNext();
  }

  @override
  void dispose() {
    _rescan?.cancel();
    super.dispose();
  }

  /// AUT-DISC-006: self-rescheduling scan — the delay comes from the
  /// controller's adaptive policy (30 s while runs change, backing
  /// off to 120 s when quiet) instead of a fixed periodic timer.
  void _scheduleNext() {
    _rescan?.cancel();
    final delay = ref
        .read(automationControllerProvider.notifier)
        .discoveryDelay;
    _rescan = Timer(delay, () => unawaited(_scanThenSchedule()));
  }

  Future<void> _scanThenSchedule() async {
    try {
      await _scan();
    } catch (_) {
      // Discovery is best-effort — a rejecting provider must not
      // escape the zone via the unawaited timer callback.
    }
    if (mounted) _scheduleNext();
  }

  Future<void> _scan({bool manual = false}) async {
    if (!mounted) return;
    try {
      final dir = await ref.read(automationWorkDirProvider.future);
      if (!mounted) return;
      await ref
          .read(automationControllerProvider.notifier)
          .discoverRuns(dir, manual: manual);
    } catch (_) {
      // Workdir/provider failure — the card keeps its last state.
    }
  }

  @override
  Widget build(BuildContext context) {
    final runs = widget.runs;
    // AUT-RUN-001: client-side filters — status, origin, resumable.
    // Values are engine data, not translated strings.
    final statuses = {for (final s in runs) s.status}.toList()..sort();
    final origins = {
      for (final s in runs) s.origin,
    }.where((o) => o.isNotEmpty).toList()..sort();
    final q = _query.trim().toLowerCase();
    final filtered = runs.where((s) {
      if (_statusFilter.isNotEmpty && s.status != _statusFilter) {
        return false;
      }
      if (_originFilter.isNotEmpty && s.origin != _originFilter) {
        return false;
      }
      if (_resumableOnly && !(s.resumable && s.status != 'completed')) {
        return false;
      }
      // AUT-RUN-001: free-text covers VM dir, profile, run id and the
      // RFC3339 timestamps (a date prefix like "2026-11-16" matches).
      if (q.isNotEmpty) {
        final hay =
            '${s.runId} ${s.profile} ${s.vmDir} ${s.createdAt} ${s.updatedAt}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
    // AUT-LIF-003: one run at a time — while a run is in flight the
    // Resume buttons stay disabled (the engine also refuses, but the
    // UI shouldn't offer a dead action).
    final runBusy =
        ref.watch(automationControllerProvider).run?.isTerminal == false;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.t('Runs found on this machine'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                LabeledIconButton(
                  icon: Icons.refresh,
                  label: context.t('Scan again'),
                  iconSize: 18,
                  onPressed: () => _scan(manual: true),
                ),
              ],
            ),
            // AUT-DISC-007: partial scan — some VM dirs could not be
            // inspected, so the list may be missing runs. Honest
            // note instead of silently showing an incomplete set.
            if (ref.watch(automationControllerProvider).discoveryFailures > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: InlineNote(
                  icon: Icons.warning_amber,
                  color: Colors.orange.shade800,
                  iconSize: 14,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  child: Text(
                    context.t(
                      '{0} VM folder(s) could not be inspected — '
                      'the list may be incomplete',
                      args: [
                        '${ref.watch(automationControllerProvider).discoveryFailures}',
                      ],
                    ),
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: Colors.orange.shade800),
                  ),
                ),
              ),
            if (runs.length > 1)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: FilterSearchField(
                  hint: context.t('Filter runs…'),
                  outlined: true,
                  iconSize: 16,
                  style: const TextStyle(fontSize: 12),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
            // AUT-RUN-001: filter row — only rendered when there is
            // something to filter.
            if (runs.length > 3 ||
                _statusFilter.isNotEmpty ||
                _originFilter.isNotEmpty ||
                _resumableOnly)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final st in statuses)
                      ChoiceChip(
                        label: Text(st),
                        selected: _statusFilter == st,
                        visualDensity: VisualDensity.compact,
                        onSelected: (v) =>
                            setState(() => _statusFilter = v ? st : ''),
                      ),
                    for (final o in origins)
                      ChoiceChip(
                        label: Text(o),
                        selected: _originFilter == o,
                        visualDensity: VisualDensity.compact,
                        onSelected: (v) =>
                            setState(() => _originFilter = v ? o : ''),
                      ),
                    FilterChip(
                      label: Text(context.t('Resumable')),
                      selected: _resumableOnly,
                      visualDensity: VisualDensity.compact,
                      onSelected: (v) => setState(() => _resumableOnly = v),
                    ),
                  ],
                ),
              ),
            for (final s in filtered.take(10))
              ListTile(
                dense: true,
                leading: Icon(
                  s.isTerminal ? Icons.check_circle_outline : Icons.sync,
                  size: 20,
                ),
                title: Text(s.profile.isNotEmpty ? s.profile : s.runId),
                // AUT-RUN-005/007: journal verdict + declared origin —
                // a stale "running" (interrupted) reads differently
                // from a live one.
                subtitle: Text(
                  '${s.status}'
                  '${s.journalState.isNotEmpty ? ' · journal:${s.journalState}' : ''}'
                  '${s.origin.isNotEmpty ? ' · ${s.origin}' : ''}'
                  ' · step ${s.completedIndex} · ${s.runId}'
                  // AUT-STA-003: where it is/why it died — straight
                  // from state.json, no events.jsonl replay needed.
                  '${s.currentStep.isNotEmpty ? ' · ${s.currentStep}' : ''}'
                  '${s.lastError.isNotEmpty ? ' · ${s.lastError.length > 80 ? '${s.lastError.substring(0, 80)}…' : s.lastError}' : ''}'
                  // AUT-RUN-003: last state save — sorting key, now visible.
                  '${s.updatedAt.length >= 16 ? ' · ${s.updatedAt.substring(0, 16).replaceAll('T', ' ')}' : ''}',
                  style: const TextStyle(fontSize: 11),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // AUT-STA-004: poll the ops journal — the engine's
                    // verdict is independent of any live stream, so it
                    // also answers "still alive?" after a GUI restart.
                    if (s.opId.isNotEmpty)
                      LabeledIconButton(
                        icon: Icons.manage_search,
                        label: context.t('Poll run status'),
                        iconSize: 18,
                        onPressed: () async {
                          AutomationOpStatus? st;
                          try {
                            st = await ref
                                .read(automationControllerProvider.notifier)
                                .externalStatus(s);
                          } catch (_) {
                            st = null;
                          }
                          if (!context.mounted || st == null) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                context.t(
                                  'Run {0}: {1}',
                                  args: [s.runId, st.state],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    // AUT-RUN-004: hide from the list — persisted in
                    // preferences, evidence untouched, reversible.
                    LabeledIconButton(
                      icon: Icons.visibility_off_outlined,
                      label: context.t('Hide run'),
                      iconSize: 18,
                      onPressed: () => ref
                          .read(automationControllerProvider.notifier)
                          .hideExternalRun(s),
                    ),
                    if (s.resumable && !s.isTerminal)
                      TextButton.icon(
                        icon: const Icon(Icons.replay, size: 16),
                        label: Text(context.t('Resume')),
                        onPressed: runBusy
                            ? null
                            : () => ref
                                  .read(automationControllerProvider.notifier)
                                  .resumeExternal(s),
                      )
                    else ...[
                      // AUT-MID-002/003: re-apply this run's recorded
                      // profile to the installed guest — only when the
                      // TOML path survived in state.json.
                      if (s.isTerminal &&
                          s.profile.isNotEmpty &&
                          s.vmDir.isNotEmpty)
                        LabeledIconButton(
                          icon: Icons.sync_alt,
                          label: context.t('Re-apply provisioning'),
                          iconSize: 18,
                          onPressed: runBusy
                              ? null
                              : () => _confirmReconfigureExternal(
                                  context,
                                  ref,
                                  s,
                                ),
                        ),
                      LabeledIconButton(
                        icon: Icons.folder_open,
                        label: context.t('Open artifacts folder'),
                        iconSize: 18,
                        onPressed: s.artifactsDir.isEmpty
                            ? null
                            : () => runHost('xdg-open', [s.artifactsDir]),
                      ),
                    ],
                  ],
                ),
              ),
            // AUT-RUN-004: hidden runs stay hidden until explicitly
            // restored — the pref is the only state, evidence intact.
            if (ref
                .watch(automationControllerProvider)
                .hiddenRunKeys
                .isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.visibility, size: 16),
                  label: Text(
                    context.t(
                      'Show hidden runs ({0})',
                      args: [
                        '${ref.watch(automationControllerProvider).hiddenRunKeys.length}',
                      ],
                    ),
                  ),
                  onPressed: () => ref
                      .read(automationControllerProvider.notifier)
                      .showHiddenRuns(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// AUT-DIA-004: structured diagnostics rendered as sections — reason,
/// phase, serial/seed tails (marked truncated), screenshots and
/// collection errors — instead of one prose blob.
