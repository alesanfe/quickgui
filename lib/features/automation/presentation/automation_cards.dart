// Aux widgets for the automation page: unavailable notice, plan
// card, run card, status chip and step tile. Same library.
part of 'automation_page.dart';

/// Shown when `quickprovision` is not on PATH — the engine ships with
/// quickemu, so this usually means an older backend install.
class _UnavailableNotice extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.auto_awesome, size: 48),
          const SizedBox(height: 12),
          Text(
            context.t('The quickprovision binary was not found on PATH.'),
            style: Theme.of(context).textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            context.t(
              'Automation runs need the quickprovision engine that ships '
              'with quickemu. Install or update quickemu and try again.',
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );
}

/// The resolved plan: target VM, provider, the steps the engine will
/// run and the artefacts it will create (QGUI-AUTO-101).
class PlanCard extends StatelessWidget {
  const PlanCard({required this.plan, required this.profile, super.key});

  final ProvisionPlan plan;
  final AutomationProfile profile;

  @override
  Widget build(BuildContext context) {
    final steps = plan.steps.isNotEmpty ? plan.steps : const <dynamic>[];
    final warnings = plan.warnings.isNotEmpty
        ? plan.warnings
        : const <dynamic>[];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t('Plan — {0}', args: [plan.provider ?? 'auto']),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            // Target + resources: what the user is about to create.
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                Chip(
                  avatar: const Icon(Icons.computer, size: 16),
                  label: Text(
                    '${profile.name} — ${profile.os} ${profile.release}',
                  ),
                ),
                Chip(label: Text('${profile.cpus} CPU · ${profile.ram} RAM')),
                Chip(label: Text('${profile.diskSize} disk')),
                if (profile.boot.isNotEmpty)
                  Chip(label: Text('boot ${profile.boot}')),
                if (profile.sshPort > 0)
                  Chip(label: Text('ssh :${profile.sshPort}')),
                if (profile.allowVisualInstall)
                  Chip(
                    avatar: const Icon(Icons.touch_app_outlined, size: 16),
                    label: Text(context.t('visual fallback')),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              context.t('Steps the engine will run:'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final s in steps) Chip(label: Text('$s'))],
            ),
            const SizedBox(height: 8),
            // ONB-02: say plainly whether the run completes on its own
            // or stops at the graphical installer for the user. The
            // interactive case gets a banner — a run that "completes"
            // by opening a manual installer must not surprise anyone.
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: plan.interactive
                    ? Theme.of(context).colorScheme.tertiaryContainer
                    : Theme.of(context).colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(
                    plan.interactive
                        ? Icons.touch_app_outlined
                        : Icons.bolt_outlined,
                    size: 16,
                    color: plan.interactive
                        ? Theme.of(context).colorScheme.onTertiaryContainer
                        : Colors.green,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      plan.interactive
                          ? context.t(
                              'Requires interaction — the run downloads '
                              'the image and opens the installer window; '
                              'you finish the setup by hand. No '
                              'provisioning, verify or sealed snapshot.',
                            )
                          // Appliance plans end at launch on purpose —
                          // the pre-imaged disk is the installed system.
                          : (steps.isNotEmpty && steps.last == 'launch')
                          ? context.t(
                              'Boots a ready system — the image is the '
                              'installed OS, nothing to set up.',
                            )
                          : context.t(
                              'Fully unattended — no interaction needed '
                              'until the VM is sealed.',
                            ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              context.t(
                    'Creates {0}/ with the disk and {0}.conf',
                    args: [profile.name],
                  ) +
                  (profile.snapshot.isNotEmpty
                      ? context.t(
                          ', plus snapshot "{0}"',
                          args: [profile.snapshot],
                        )
                      : '') +
                  (profile.shutdown
                      ? context.t(', and shuts down when done')
                      : ''),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (profile.checks.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                context.t(
                  'Post-install checks: {0}',
                  args: [profile.checks.map((c) => c.name).join(', ')],
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            for (final w in warnings)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber,
                      size: 18,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(width: 6),
                    Expanded(child: Text('$w')),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Live run view: step list, progress bar, verify results and the
/// event log tail.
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
            // AUT-FILE-005/AUT-CMD-004: per-file/command outcomes from
            // provision.file/provision.command events.
            if (run.provisionOps.isNotEmpty) ...[
              const Divider(),
              Text(
                context.t('Provisioning'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              for (final op in run.provisionOps)
                ListTile(
                  dense: true,
                  leading: Icon(
                    op.status == 'failed'
                        ? Icons.error
                        : op.status == 'rebooting'
                        ? Icons.restart_alt
                        : op.status == 'partial'
                        ? Icons.warning_amber
                        : op.status == 'completed' || op.status == 'done'
                        ? Icons.check_circle
                        : Icons.sync,
                    size: 18,
                    color: op.status == 'failed'
                        ? Theme.of(context).colorScheme.error
                        : op.status == 'rebooting' || op.status == 'partial'
                        ? Colors.orange
                        : op.status == 'completed' || op.status == 'done'
                        ? Colors.green
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  title: Row(
                    children: [
                      Icon(
                        switch (op.kind) {
                          'file' => Icons.upload_file_outlined,
                          'user' => Icons.person_outline,
                          'sysctl' => Icons.tune,
                          'scrub' => Icons.cleaning_services_outlined,
                          _ => Icons.terminal,
                        },
                        size: 13,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          op.key,
                          style: const TextStyle(fontSize: 13),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  subtitle: op.detail.isNotEmpty
                      ? Text(op.detail, style: const TextStyle(fontSize: 11))
                      : null,
                ),
            ],
            // provision.skip rows — the honest gap between what the
            // profile declared and what the guest dialect applied.
            if (run.provisionSkips.isNotEmpty)
              for (final skip in run.provisionSkips)
                ListTile(
                  dense: true,
                  leading: Icon(
                    Icons.skip_next_outlined,
                    size: 18,
                    color: Colors.orange.shade800,
                  ),
                  title: Text(
                    [
                      skip.section,
                      if (skip.item.isNotEmpty) skip.item,
                      if (skip.detail.isNotEmpty) '(${skip.detail})',
                      if (skip.items > 1) '×${skip.items}',
                    ].join(' '),
                    style: const TextStyle(fontSize: 13),
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    skip.reason,
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
            if (run.results.isNotEmpty) ...[
              const Divider(),
              Row(
                children: [
                  Text(
                    context.t('Checks'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const Spacer(),
                  if (run.verifySummary case final s?) ...[
                    for (final e in s.counts.entries)
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: Chip(
                          avatar: Icon(
                            e.key == 'passed'
                                ? Icons.check_circle
                                : e.key == 'blocked' || e.key == 'notApplicable'
                                ? Icons.block
                                : e.key == 'needsManualReview'
                                ? Icons.fact_check_outlined
                                : e.key == 'timedOut'
                                ? Icons.timer_off
                                : Icons.error,
                            size: 12,
                            color: e.key == 'passed'
                                ? Colors.green
                                : e.key == 'blocked' || e.key == 'notApplicable'
                                ? Theme.of(context).disabledColor
                                : Colors.orange,
                          ),
                          label: Text(
                            '${e.value} ${e.key}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    Text(
                      context.t('{0} checks', args: ['${s.total}']),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  // "Is the VM fit for its declared purpose" — a
                  // required failure inside an isolation purpose is
                  // unsafeForPurpose, not just failed.
                  if (run.results.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    _readinessChip(context, run.readiness),
                  ],
                ],
              ),
              if (run.purposeReadiness.keys.any((k) => k.isNotEmpty))
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    children: [
                      for (final e in run.purposeReadiness.entries)
                        if (e.key.isNotEmpty)
                          Tooltip(
                            message: _readinessLabel(context, e.value),
                            child: Chip(
                              label: Text(
                                '${e.key}: ${_readinessShort(context, e.value)}',
                                style: const TextStyle(fontSize: 11),
                              ),
                              visualDensity: VisualDensity.compact,
                              side: BorderSide(
                                color: _readinessColor(context, e.value),
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
              for (final r in run.results)
                ListTile(
                  dense: true,
                  leading: Icon(
                    r.status == 'blocked' || r.status == 'notApplicable'
                        ? Icons.block
                        : r.status == 'needsManualReview'
                        ? Icons.fact_check_outlined
                        : r.timedOut || r.status == 'timedOut'
                        ? Icons.timer_off
                        : r.pass && r.repaired
                        ? Icons.build_circle_outlined
                        : r.pass
                        ? Icons.check_circle
                        : r.severity != 'required'
                        ? Icons.warning_amber
                        : Icons.error,
                    color: r.status == 'blocked' || r.status == 'notApplicable'
                        ? Theme.of(context).disabledColor
                        : r.status == 'needsManualReview'
                        ? Theme.of(context).colorScheme.primary
                        : r.timedOut || r.status == 'timedOut'
                        ? Colors.orange
                        : r.pass
                        ? Colors.green
                        : r.severity != 'required'
                        ? Colors.orange
                        : Theme.of(context).colorScheme.error,
                    size: 20,
                  ),
                  title: Row(
                    children: [
                      // Host-side checks ran WITHOUT SSH — the badge
                      // tells apart a probe of the socket layer from
                      // an in-guest command at a glance.
                      if (r.type == 'tcp' ||
                          r.type == 'qmp' ||
                          r.type == 'proc')
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Tooltip(
                            message: context.t(
                              'host-side check — ran without SSH',
                            ),
                            child: Icon(
                              Icons.computer,
                              size: 14,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                        ),
                      Expanded(child: Text(r.name)),
                    ],
                  ),
                  // AUT-VER-003: surface the expectation — a check can
                  // fail because rc!=0 OR because `expect` didn't
                  // match; the engine now reports which. Blocked
                  // checks name their failed dependency instead.
                  subtitle: Text(
                    [
                      if (r.status == 'blocked' && r.blockedBy.isNotEmpty)
                        context.t(
                          'blocked: {0} did not pass',
                          args: [r.blockedBy],
                        ),
                      if (r.timedOut || r.status == 'timedOut')
                        context.t('timed out'),
                      if (r.pass && r.repaired)
                        context.t('repaired — fix ran, check passed'),
                      if (r.postRepairOf.isNotEmpty)
                        context.t(
                          're-verified after {0} was repaired',
                          args: [r.postRepairOf],
                        ),
                      if (r.repairPending && r.repairLevel == 'manual-only')
                        context.t(
                          'repair declared — manual-only, not auto-run',
                        ),
                      if (r.repairPending && r.repairLevel != 'manual-only')
                        context.t(
                          'repair pending approval ({0})',
                          args: [r.repairLevel],
                        ),
                      if (r.rebootRequired)
                        context.t('repair ran — reboot needed to verify'),
                      if (r.output.isNotEmpty) r.output,
                      if (r.expected.isNotEmpty)
                        context.t('expects "{0}"', args: [r.expected]),
                      if (!r.pass && !r.matched && r.status != 'blocked')
                        context.t('output did not contain the expectation'),
                    ].join('\n'),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontFamily: 'monospace'),
                  ),
                  trailing:
                      r.status == 'needsManualReview' &&
                          run.artifactsDir.isNotEmpty
                      ? _ManualReviewAction(
                          check: r,
                          artifactsDir: run.artifactsDir,
                        )
                      : r.status == 'blocked'
                      ? Text(context.t('blocked'))
                      : r.timedOut || r.status == 'timedOut'
                      ? Text(context.t('timeout'))
                      : r.pass
                      ? null
                      : Text('rc=${r.rc}'),
                ),
            ],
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
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.lightbulb_outline,
                      size: 14,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        errorHint,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            if (run.diagnostics != null) _DiagnosticsSection(run: run),
            if (run.artifacts.isNotEmpty) _EvidenceSection(run: run),
            const Divider(),
            ExpansionTile(
              dense: true,
              title: Text(context.t('Event log')),
              childrenPadding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 260),
                  child: SingleChildScrollView(
                    child: SizedBox(
                      width: double.infinity,
                      child: SelectableText(
                        log.join('\n'),
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                ),
                if (logDropped > 0)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      context.t(
                        '…{0} earlier lines — full stream in '
                        'events.jsonl',
                        args: ['$logDropped'],
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    icon: const Icon(Icons.copy, size: 16),
                    label: Text(context.t('Copy')),
                    onPressed: () =>
                        Clipboard.setData(ClipboardData(text: log.join('\n'))),
                  ),
                ),
              ],
            ),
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
                  IconButton(
                    icon: Icon(
                      Icons.refresh,
                      size: 16,
                      semanticLabel: context.t('Refresh status'),
                    ),
                    tooltip: context.t('Refresh status'),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => ref
                        .read(automationControllerProvider.notifier)
                        .refreshStatus(run),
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
Future<void> _confirmReconfigure(BuildContext context, WidgetRef ref) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(ctx.t('Re-apply provisioning?')),
      content: Text(
        ctx.t(
          'This re-runs the packages, services, files, commands and '
          'checks from the profile over SSH on the installed guest. '
          'The VM is booted if needed and keeps running — nothing '
          'is reinstalled.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(ctx.t('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(ctx.t('Re-apply')),
        ),
      ],
    ),
  );
  if (ok == true && context.mounted) {
    await ref.read(automationControllerProvider.notifier).reconfigureCurrent();
  }
}

/// Same confirmation for a discovered run — pins --run to that run's
/// id so the engine borrows the right sshPort when several completed
/// runs share the VM dir.
Future<void> _confirmReconfigureExternal(
  BuildContext context,
  WidgetRef ref,
  AutomationRunSummary s,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(ctx.t('Re-apply provisioning?')),
      content: Text(
        ctx.t(
          'This re-runs the packages, services, files, commands and '
          'checks from the profile over SSH on {0}. The VM is booted '
          'if needed and keeps running — nothing is reinstalled.',
          args: [s.vmDir],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(ctx.t('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(ctx.t('Re-apply')),
        ),
      ],
    ),
  );
  if (ok == true && context.mounted) {
    await ref
        .read(automationControllerProvider.notifier)
        .reconfigureExternal(s);
  }
}

/// AUT-RUN-004/007: runs discovered on disk — external (CLI/batch)
/// origins the GUI did not launch. Inspection is read-only; Resume is
/// the only mutating action and goes through the engine's resume.
/// Re-scans on a timer so runs finished elsewhere appear without a
/// manual refresh (AUT-RUN-005).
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
    await _scan();
    if (mounted) _scheduleNext();
  }

  Future<void> _scan({bool manual = false}) async {
    if (!mounted) return;
    final dir = await ref.read(automationWorkDirProvider.future);
    if (!mounted) return;
    await ref
        .read(automationControllerProvider.notifier)
        .discoverRuns(dir, manual: manual);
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
                IconButton(
                  icon: Icon(
                    Icons.refresh,
                    size: 18,
                    semanticLabel: context.t('Scan again'),
                  ),
                  tooltip: context.t('Scan again'),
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
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber,
                      size: 14,
                      color: Colors.orange.shade800,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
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
                  ],
                ),
              ),
            if (runs.length > 1)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: TextField(
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search, size: 16),
                    hintText: context.t('Filter runs…'),
                    border: const OutlineInputBorder(),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                  ),
                  style: const TextStyle(fontSize: 12),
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
                      IconButton(
                        icon: Icon(
                          Icons.manage_search,
                          size: 18,
                          semanticLabel: context.t('Poll run status'),
                        ),
                        tooltip: context.t('Poll run status'),
                        onPressed: () async {
                          final st = await ref
                              .read(automationControllerProvider.notifier)
                              .externalStatus(s);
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
                    IconButton(
                      icon: Icon(
                        Icons.visibility_off_outlined,
                        size: 18,
                        semanticLabel: context.t('Hide run'),
                      ),
                      tooltip: context.t('Hide run'),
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
                        IconButton(
                          icon: Icon(
                            Icons.sync_alt,
                            size: 18,
                            semanticLabel: context.t('Re-apply provisioning'),
                          ),
                          tooltip: context.t('Re-apply provisioning'),
                          onPressed: runBusy
                              ? null
                              : () => _confirmReconfigureExternal(
                                  context,
                                  ref,
                                  s,
                                ),
                        ),
                      IconButton(
                        icon: Icon(
                          Icons.folder_open,
                          size: 18,
                          semanticLabel: context.t('Open artifacts folder'),
                        ),
                        tooltip: context.t('Open artifacts folder'),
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
class _DiagnosticsSection extends StatelessWidget {
  const _DiagnosticsSection({required this.run});

  final AutomationRun run;

  @override
  Widget build(BuildContext context) {
    final d = run.diagnostics!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        Text(
          context.t('Diagnostics'),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        if (d.reason.isNotEmpty || d.phase.isNotEmpty)
          Text(
            '${d.reason}${d.phase.isNotEmpty ? ' · ${d.phase}' : ''}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (d.serialTail.isNotEmpty)
          _TailTile(
            title: context.t('Serial output'),
            body: d.serialTail,
            truncated: d.serialTruncated,
          ),
        if (d.seedTail.isNotEmpty)
          _TailTile(
            title: context.t('Seed requests'),
            body: d.seedTail,
            truncated: d.seedTruncated,
          ),
        for (final s in d.screenshots)
          ListTile(
            dense: true,
            leading: const Icon(Icons.screenshot_outlined, size: 20),
            title: Text(s),
            trailing: TextButton(
              onPressed: () => _EvidenceSection.openArtifact(run, s),
              child: Text(context.t('Open')),
            ),
          ),
        for (final e in d.errors)
          Text(e, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
    );
  }
}

/// Collapsed tail of a log — the full file stays in the artifact dir.
class _TailTile extends StatelessWidget {
  const _TailTile({
    required this.title,
    required this.body,
    required this.truncated,
  });

  final String title;
  final String body;
  final bool truncated;

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      dense: true,
      tilePadding: EdgeInsets.zero,
      title: Text(
        truncated ? '$title (${context.t('tail')})' : title,
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      children: [
        SizedBox(
          width: double.infinity,
          child: SelectableText(
            body,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ),
      ],
    );
  }
}

/// AUT-EVI-005: typed artifact inventory from the `artifacts` event —
/// sealed badge, per-file type/size/hash and safe open actions. Paths
/// are validated against the artifact directory before use (AUT-SEC-003).
class _EvidenceSection extends ConsumerStatefulWidget {
  const _EvidenceSection({required this.run});

  final AutomationRun run;

  /// Rejects traversal/absolute paths smuggled through the event —
  /// only plain basenames under artifactDirectory may be opened.
  static bool safeName(String path) => isSafeArtifactName(path);

  static Future<void> openArtifact(AutomationRun run, String name) async {
    final dir = run.artifactDirectory.isNotEmpty
        ? run.artifactDirectory
        : run.artifactsDir;
    if (dir.isEmpty || !safeName(name)) return;
    await runHost('xdg-open', ['$dir/$name']);
  }

  static Future<void> openDir(AutomationRun run) async {
    final dir = run.artifactDirectory.isNotEmpty
        ? run.artifactDirectory
        : run.artifactsDir;
    if (dir.isEmpty) return;
    await runHost('xdg-open', [dir]);
  }

  @override
  ConsumerState<_EvidenceSection> createState() => _EvidenceSectionState();
}

class _EvidenceSectionState extends ConsumerState<_EvidenceSection> {
  AutomationIntegrityResult? _verdict;
  bool _verifying = false;

  /// AUT-EVI-001: type filter — screenshots/logs/checksums group
  /// separately so the inventory stays scannable on big runs.
  String _typeFilter = '';

  Future<void> _verify() async {
    setState(() {
      _verifying = true;
      _verdict = null;
    });
    final result = await ref
        .read(automationControllerProvider.notifier)
        .verifyArtifacts();
    if (!mounted) return;
    setState(() {
      _verifying = false;
      _verdict = result;
    });
    if (result == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.t('Integrity check unavailable'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final run = widget.run;
    final dir = run.artifactDirectory.isNotEmpty
        ? run.artifactDirectory
        : run.artifactsDir;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        Row(
          children: [
            Expanded(
              child: Text(
                context.t('Evidence'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            if (run.artifactSealed)
              const Icon(Icons.verified, size: 16, color: Colors.green),
            if (dir.isNotEmpty) ...[
              TextButton.icon(
                icon: _verifying
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.fact_check_outlined, size: 16),
                label: Text(context.t('Verify integrity')),
                onPressed: _verifying ? null : _verify,
              ),
              IconButton(
                icon: Icon(
                  Icons.folder_open,
                  size: 18,
                  semanticLabel: context.t('Open artifacts folder'),
                ),
                tooltip: context.t('Open artifacts folder'),
                onPressed: () => _EvidenceSection.openDir(run),
              ),
            ],
          ],
        ),
        if (_verdict != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              _verdict!.isValid
                  ? context.t(
                      'Integrity OK — {0}/{1} files match SHA256SUMS',
                      args: ['${_verdict!.ok}', '${_verdict!.checked}'],
                    )
                  : context.t(
                      'Integrity FAILED — {0}/{1} files bad or missing',
                      args: ['${_verdict!.bad}', '${_verdict!.checked}'],
                    ),
              style: TextStyle(
                color: _verdict!.isValid ? Colors.green : Colors.red,
                fontSize: 12,
              ),
            ),
          ),
        // Type filter — only rendered when the run has >6 artifacts
        // of mixed types (small runs don't need the chrome).
        if (run.artifacts.length > 6 &&
            run.artifacts.map((a) => a.type).toSet().length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isDense: true,
                value: _typeFilter,
                hint: Text(
                  context.t('All types'),
                  style: const TextStyle(fontSize: 12),
                ),
                items: [
                  DropdownMenuItem(
                    value: '',
                    child: Text(context.t('All types')),
                  ),
                  for (final t
                      in run.artifacts.map((a) => a.type).toSet().toList()
                        ..sort())
                    DropdownMenuItem(value: t, child: Text(t)),
                ],
                onChanged: (v) => setState(() => _typeFilter = v ?? ''),
              ),
            ),
          ),
        for (final a in run.artifacts)
          if (_EvidenceSection.safeName(a.path) &&
              (_typeFilter.isEmpty || a.type == _typeFilter))
            ListTile(
              dense: true,
              leading: Icon(switch (a.type) {
                'screenshot' => Icons.screenshot_outlined,
                'serial-log' ||
                'http-log' ||
                'event-log' => Icons.article_outlined,
                'checksums' => Icons.fingerprint,
                'summary' => Icons.summarize_outlined,
                _ => Icons.insert_drive_file_outlined,
              }, size: 20),
              title: Text(a.path),
              subtitle: Text(
                '${a.type} · ${a.size} B'
                '${a.sha256.isNotEmpty ? ' · ${a.sha256.substring(0, a.sha256.length > 12 ? 12 : a.sha256.length)}…' : ''}',
                style: const TextStyle(fontSize: 11),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // AUT-EVI-006: screenshots preview in-app (PPM
                  // decoded natively); "Open" stays the external
                  // escape hatch for every artifact type.
                  if (a.type == 'screenshot' && dir.isNotEmpty)
                    IconButton(
                      icon: Icon(
                        Icons.image_outlined,
                        size: 16,
                        semanticLabel: context.t('Preview'),
                      ),
                      tooltip: context.t('Preview'),
                      onPressed: () =>
                          showPpmPreview(context, '$dir/${a.path}'),
                    ),
                  IconButton(
                    icon: Icon(
                      Icons.open_in_new,
                      size: 16,
                      semanticLabel: context.t('Open'),
                    ),
                    tooltip: context.t('Open'),
                    onPressed: () => _EvidenceSection.openArtifact(run, a.path),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.run});

  final AutomationRun run;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (run.status) {
      AutomationRunStatus.running => (
        context.t('Running'),
        Theme.of(context).colorScheme.primary,
      ),
      AutomationRunStatus.completed => (context.t('Completed'), Colors.green),
      AutomationRunStatus.failed => (
        context.t('Failed'),
        Theme.of(context).colorScheme.error,
      ),
      AutomationRunStatus.cancelled => (
        context.t('Cancelled'),
        Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      AutomationRunStatus.idle => (
        context.t('Idle'),
        Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    };
    return Chip(
      label: Text(label),
      side: BorderSide(color: color),
    );
  }
}

class _StepTile extends StatelessWidget {
  const _StepTile({required this.step});

  final AutomationStep step;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (step.status) {
      AutomationStepStatus.pending => (
        Icons.radio_button_unchecked,
        Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      AutomationStepStatus.running => (
        Icons.hourglass_top,
        Theme.of(context).colorScheme.primary,
      ),
      AutomationStepStatus.done => (Icons.check_circle, Colors.green),
      AutomationStepStatus.failed => (
        Icons.error,
        Theme.of(context).colorScheme.error,
      ),
    };
    return ListTile(
      dense: true,
      leading: Icon(icon, color: color, size: 20),
      title: Text('${step.index}. ${step.id}'),
      subtitle: step.error.isNotEmpty
          ? Text(
              step.error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            )
          : step.message.isNotEmpty
          ? Text(step.message, maxLines: 1, overflow: TextOverflow.ellipsis)
          : null,
    );
  }
}

/// AUT-ERR-003: structured error code → the action that resolves it.
/// Returns '' for codes that need no hint (CANCELLED is self-explanatory)
/// and a generic pointer for anything the engine adds later.
String _errorHint(BuildContext context, String code) {
  return switch (code) {
    'BAD_PROFILE' => context.t(
      "Fix the profile TOML — Raw TOML mode shows the parser's "
      'line/column — then plan again.',
    ),
    'NO_PROVIDER' => context.t(
      'The engine could not pick an install provider — check '
      'system.os/release or set automation.provider explicitly.',
    ),
    'RESUME_LIVE' => context.t(
      'Another runner still owns this run — wait for it or cancel '
      'it before resuming.',
    ),
    'RESUME' => context.t(
      'Nothing resumable was found — start a new run instead.',
    ),
    'KEYPAIR' || 'PORTS' => context.t(
      'Host resource problem (SSH keypair or free port) — check '
      'the Diagnostics page and retry.',
    ),
    'STEP_FAILED' => context.t(
      'Open Diagnostics for the serial/seed tails, then Resume — '
      'the run continues at the failed step.',
    ),
    'INSTALL_TIMEOUT' => context.t(
      'The installer did not finish in time — check Diagnostics '
      '(serial/seed tails, screenshots) and consider raising '
      'install_timeout_min or enabling the visual fallback.',
    ),
    'NO_MANIFEST' => context.t(
      'No SHA256SUMS manifest in this run — it may predate '
      'integrity sealing or failed before sealing.',
    ),
    'CANCELLED' => '',
    _ => context.t(
      'Check Diagnostics and Evidence for details, then Resume '
      'if the failure is transient.',
    ),
  };
}

/// Action on a needsManualReview check row — records the operator's
/// verdict into `<artifactsDir>/manual-reviews.json` so the human
/// decision lands in the run evidence alongside verify-results.json.
class _ManualReviewAction extends StatefulWidget {
  const _ManualReviewAction({required this.check, required this.artifactsDir});

  final VerifyResult check;
  final String artifactsDir;

  @override
  State<_ManualReviewAction> createState() => _ManualReviewActionState();
}

class _ManualReviewActionState extends State<_ManualReviewAction> {
  String _verdict = '';

  Future<void> _record(String verdict) async {
    final f = File('${widget.artifactsDir}/manual-reviews.json');
    var rows = <Map<String, Object?>>[];
    try {
      rows = (jsonDecode(await f.readAsString()) as List)
          .cast<Map<String, Object?>>();
    } catch (_) {}
    rows.add({
      'check': widget.check.name,
      'verdict': verdict,
      'at': DateTime.now().toUtc().toIso8601String(),
    });
    await f.writeAsString(const JsonEncoder.withIndent('  ').convert(rows));
    if (mounted) setState(() => _verdict = verdict);
  }

  @override
  Widget build(BuildContext context) {
    if (_verdict.isNotEmpty) {
      return Text(
        _verdict == 'approved'
            ? context.t('reviewed ✓')
            : context.t('rejected ✗'),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: context.t('Mark reviewed'),
          icon: Icon(
            Icons.check_circle_outline,
            size: 20,
            semanticLabel: context.t('Mark reviewed'),
          ),
          onPressed: () => _record('approved'),
        ),
        IconButton(
          tooltip: context.t('Mark rejected'),
          icon: Icon(
            Icons.cancel_outlined,
            size: 20,
            semanticLabel: context.t('Mark rejected'),
          ),
          onPressed: () => _record('rejected'),
        ),
      ],
    );
  }
}

// ── Readiness (AUT-VER-005) ──────────────────────────────────────

Color _readinessColor(BuildContext context, RunReadiness r) => switch (r) {
  RunReadiness.ready => Colors.green,
  RunReadiness.readyWithWarnings => Colors.orange,
  RunReadiness.unsafeForPurpose => Colors.purple,
  RunReadiness.failed => Theme.of(context).colorScheme.error,
  RunReadiness.pending => Theme.of(context).disabledColor,
};

String _readinessLabel(BuildContext context, RunReadiness r) => switch (r) {
  RunReadiness.ready => context.t('Ready'),
  RunReadiness.readyWithWarnings => context.t('Ready with warnings'),
  RunReadiness.unsafeForPurpose => context.t('Unsafe for purpose'),
  RunReadiness.failed => context.t('Failed'),
  RunReadiness.pending => context.t('Pending'),
};

String _readinessShort(BuildContext context, RunReadiness r) => switch (r) {
  RunReadiness.ready => context.t('ready'),
  RunReadiness.readyWithWarnings => context.t('warnings'),
  RunReadiness.unsafeForPurpose => context.t('unsafe'),
  RunReadiness.failed => context.t('failed'),
  RunReadiness.pending => context.t('pending'),
};

Widget _readinessChip(BuildContext context, RunReadiness r) => Chip(
  avatar: Icon(
    switch (r) {
      RunReadiness.ready => Icons.check_circle,
      RunReadiness.readyWithWarnings => Icons.warning_amber,
      RunReadiness.unsafeForPurpose => Icons.gpp_bad,
      RunReadiness.failed => Icons.error,
      RunReadiness.pending => Icons.hourglass_empty,
    },
    size: 12,
    color: _readinessColor(context, r),
  ),
  label: Text(
    _readinessLabel(context, r),
    style: const TextStyle(fontSize: 11),
  ),
  visualDensity: VisualDensity.compact,
  side: BorderSide(color: _readinessColor(context, r)),
);
