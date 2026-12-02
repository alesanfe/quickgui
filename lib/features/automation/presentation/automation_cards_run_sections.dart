// Run-card sections — provisioning ops, check results and the event
// log tile. Same library (`part of` automation_page), extension on
// _RunCard.
part of 'automation_page.dart';

extension on _RunCard {
  /// AUT-FILE-005/AUT-CMD-004: per-file/command provisioning outcomes.

  List<Widget> _provisionSections(BuildContext context, WidgetRef ref) => [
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
          subtitle: Text(skip.reason, style: const TextStyle(fontSize: 11)),
        ),
  ];

  /// Verify summary, purpose readiness and per-check result tiles.

  List<Widget> _resultSections(BuildContext context, WidgetRef ref) => [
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
              if (r.type == 'tcp' || r.type == 'qmp' || r.type == 'proc')
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Tooltip(
                    message: context.t('host-side check — ran without SSH'),
                    child: Icon(
                      Icons.computer,
                      size: 14,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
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
                context.t('blocked: {0} did not pass', args: [r.blockedBy]),
              if (r.timedOut || r.status == 'timedOut') context.t('timed out'),
              if (r.pass && r.repaired)
                context.t('repaired — fix ran, check passed'),
              if (r.postRepairOf.isNotEmpty)
                context.t(
                  're-verified after {0} was repaired',
                  args: [r.postRepairOf],
                ),
              if (r.repairPending && r.repairLevel == 'manual-only')
                context.t('repair declared — manual-only, not auto-run'),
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
              r.status == 'needsManualReview' && run.artifactsDir.isNotEmpty
              ? _ManualReviewAction(check: r, artifactsDir: run.artifactsDir)
              : r.status == 'blocked'
              ? Text(context.t('blocked'))
              : r.timedOut || r.status == 'timedOut'
              ? Text(context.t('timeout'))
              : r.pass
              ? null
              : Text('rc=${r.rc}'),
        ),
    ],
  ];

  /// Collapsible raw event stream with copy action.

  Widget _eventLogTile(BuildContext context) => ExpansionTile(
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
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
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
  );
}
