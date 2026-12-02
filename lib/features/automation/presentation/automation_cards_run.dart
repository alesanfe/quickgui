part of 'automation_page.dart';

class _RunCard extends ConsumerWidget {
  const _RunCard({
    required this.run,
    required this.log,
    this.logDropped = 0,
    this.profilePath,
  });

  final AutomationRun run;
  final List<String> log;

  /// AUT-UX-004: lines the bounded tail discarded — the full stream
  /// stays in the run's events.jsonl artifact.
  final int logDropped;

  /// AUT-MID-002: the TOML that produced this run — reconfigure
  /// re-applies it to the installed guest. Null when unknown.
  final String? profilePath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final running = !run.isTerminal;
    final errorHint = run.errorCode.isEmpty
        ? ''
        : _errorHint(context, run.errorCode);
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
                    '${run.profileName.isNotEmpty ? run.profileName : run.vmName} '
                    '${run.vmName.isNotEmpty ? '· ${run.vmName}' : ''}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                _StatusChip(run: run),
              ],
            ),
            // AUT-TOML-001/AUT-RUN-007: provenance — which profile
            // (hash) and who launched it (gui|cli|batch|…). Empty on
            // legacy streams; the screenshot action rides the same
            // row when a screendump exists.
            if (run.mode == 'reconfigure')
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Chip(
                  avatar: const Icon(Icons.sync_alt, size: 14),
                  label: Text(
                    context.t('reconfigure → {0}', args: [run.targetRun]),
                    style: const TextStyle(fontSize: 11),
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            if (run.profileHash.isNotEmpty ||
                run.origin.isNotEmpty ||
                run.journalState.isNotEmpty ||
                run.lastScreenshot.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(
                  spacing: 6,
                  children: [
                    // AUT-STA-004/005: live ops-journal verdict —
                    // visible divergence between stream and journal.
                    if (run.journalState.isNotEmpty)
                      Chip(
                        avatar: const Icon(Icons.sync, size: 14),
                        label: Text(
                          'journal:${run.journalState}',
                          style: const TextStyle(fontSize: 11),
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    if (run.origin.isNotEmpty)
                      Chip(
                        avatar: const Icon(Icons.tag, size: 14),
                        label: Text(run.origin),
                        visualDensity: VisualDensity.compact,
                      ),
                    // recheck_interval_min — the profile declared a
                    // degradation watch; the app re-applies
                    // provisioning at this cadence while it stays
                    // open (session watch, not a persisted schedule).
                    if (run.recheckIntervalMin > 0)
                      Tooltip(
                        message: context.t(
                          'Provisioning is re-applied every {0} min while '
                          'Quickgui stays open — the watch stops when '
                          'the app closes',
                          args: ['${run.recheckIntervalMin}'],
                        ),
                        child: Chip(
                          avatar: const Icon(Icons.schedule, size: 14),
                          label: Text(
                            context.t(
                              're-verify every {0}m (this session)',
                              args: ['${run.recheckIntervalMin}'],
                            ),
                            style: const TextStyle(fontSize: 11),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    if (run.profileHash.isNotEmpty)
                      Tooltip(
                        message: run.profileHash,
                        child: Chip(
                          avatar: const Icon(Icons.fingerprint, size: 14),
                          label: Text(
                            'sha256:${run.profileHash.substring(0, run.profileHash.length > 12 ? 12 : run.profileHash.length)}…',
                            style: const TextStyle(fontSize: 11),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    // AUT-EVI-007: latest QMP screendump — opens
                    // straight from the run card while evidence is
                    // still being collected.
                    if (run.lastScreenshot.isNotEmpty)
                      ActionChip(
                        avatar: const Icon(Icons.screenshot_monitor, size: 14),
                        label: Text(
                          context.t('Latest console screenshot'),
                          style: const TextStyle(fontSize: 11),
                        ),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _EvidenceSection.openArtifact(
                          run,
                          run.lastScreenshot,
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: running ? run.progress : 1),
            // Engine warnings (VISUAL_FALLBACK, SOURCE_CHANGED, profile
            // drift on resume) — visible without digging into the log.
            if (run.warnings.isNotEmpty)
              for (final w in run.warnings)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.warning_amber,
                        size: 16,
                        color: Colors.orange.shade800,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          w,
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.orange.shade800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            const SizedBox(height: 12),
            for (final s in run.steps) _StepTile(step: s),
            ..._provisionSections(context, ref),
            ..._resultSections(context, ref),
            if (run.error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SelectableText(
                  run.error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            // AUT-ERR-003: map the structured error code to the action
            // that resolves it — decisions come from `code`, never
            // from parsing the human-readable message.
            if (errorHint.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: InlineNote(
                  icon: Icons.lightbulb_outline,
                  iconSize: 14,
                  child: Text(
                    errorHint,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
            if (run.diagnostics != null) _DiagnosticsSection(run: run),
            if (run.artifacts.isNotEmpty) _EvidenceSection(run: run),
            const Divider(),
            _eventLogTile(context),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                // AUT-STA-004: last successful journal poll + manual
                // refresh — visible proof the status loop is alive.
                if (!run.isTerminal && run.opId.isNotEmpty) ...[
                  if (run.lastStatusAt != null)
                    Text(
                      context.t(
                        'updated {0}',
                        args: [
                          MaterialLocalizations.of(context).formatTimeOfDay(
                            TimeOfDay.fromDateTime(run.lastStatusAt!),
                          ),
                        ],
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  LabeledIconButton(
                    icon: Icons.refresh,
                    label: context.t('Refresh status'),
                    iconSize: 16,
                    onPressed: () => ref
                        .read(automationControllerProvider.notifier)
                        .refreshStatus(run),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
                if (running)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.stop),
                    label: Text(context.t('Cancel run')),
                    onPressed: () => ref
                        .read(automationControllerProvider.notifier)
                        .cancelRun(),
                  ),
                if (run.status == AutomationRunStatus.failed)
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.replay),
                    label: Text(context.t('Resume run')),
                    onPressed: () => ref
                        .read(automationControllerProvider.notifier)
                        .resume(),
                  ),
                if (run.isTerminal) ...[
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.add),
                    label: Text(context.t('New run')),
                    onPressed: () {
                      ref.invalidate(vmLibraryProvider);
                      ref.read(automationControllerProvider.notifier).reset();
                    },
                  ),
                  // AUT-MID-002/003: re-apply this profile's
                  // provisioning to the installed guest — needs the
                  // TOML on disk and a completed run.
                  if (run.status == AutomationRunStatus.completed &&
                      profilePath != null &&
                      profilePath!.isNotEmpty)
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.sync_alt),
                      label: Text(context.t('Re-apply provisioning')),
                      onPressed: () => _confirmReconfigure(context, ref),
                    ),
                  if (run.status == AutomationRunStatus.completed)
                    FilledButton.icon(
                      icon: const Icon(Icons.computer),
                      label: Text(context.t('Open in Machines')),
                      onPressed: () {
                        ref.invalidate(vmLibraryProvider);
                        GoRouter.maybeOf(context)?.go('/machines');
                      },
                    ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// AUT-MID-002/003: confirm before re-applying provisioning — the
/// engine runs packages/services/files/commands + verify over SSH on
/// the live guest, so it is a mutating action, not a view.
