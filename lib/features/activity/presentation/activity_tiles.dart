// Operation/history tiles for the activity page. Same library —
// OperationTile is public and re-exported to dashboard_page via this
// library, so the part split keeps the existing import surface.
part of 'activity_page.dart';

/// Icon per operation kind.
IconData operationKindIcon(OperationKind kind) => switch (kind) {
  OperationKind.download => Icons.download,
  OperationKind.start => Icons.play_arrow,
  OperationKind.stop => Icons.stop,
  OperationKind.clone => Icons.content_copy,
  OperationKind.export => Icons.archive,
  OperationKind.verify => Icons.verified,
  OperationKind.resize => Icons.expand,
  OperationKind.snapshot => Icons.photo_camera,
  OperationKind.delete => Icons.delete,
  OperationKind.import => Icons.upload_file,
  OperationKind.convert => Icons.transform,
  OperationKind.restore => Icons.restore,
  OperationKind.command => Icons.terminal,
  OperationKind.automation => Icons.auto_awesome,
};

/// Title per operation kind.
String operationKindLabel(BuildContext context, OperationKind kind) =>
    switch (kind) {
      OperationKind.download => context.t('Download'),
      OperationKind.start => context.t('Start'),
      OperationKind.stop => context.t('Stop'),
      OperationKind.clone => context.t('Clone'),
      OperationKind.export => context.t('Export'),
      OperationKind.verify => context.t('Verify image'),
      OperationKind.resize => context.t('Resize disk'),
      OperationKind.snapshot => context.t('Snapshots'),
      OperationKind.delete => context.t('Delete'),
      OperationKind.import => context.t('Import'),
      OperationKind.convert => context.t('Convert'),
      OperationKind.restore => context.t('Restore'),
      OperationKind.command => context.t('Command'),
      OperationKind.automation => context.t('Automation run'),
    };

/// Label per failure origin (P0-030/P0-034) — presentation composes
/// translations; the domain stays pure.
String failureOriginLabel(BuildContext context, FailureOrigin origin) =>
    switch (origin) {
      FailureOrigin.validation => context.t('Validation'),
      FailureOrigin.configuration => context.t('Configuration'),
      FailureOrigin.filesystem => context.t('Filesystem'),
      FailureOrigin.permission => context.t('Permissions'),
      FailureOrigin.network => context.t('Network'),
      FailureOrigin.upstream => context.t('Upstream server'),
      FailureOrigin.download => context.t('Download'),
      FailureOrigin.checksum => context.t('Checksum'),
      FailureOrigin.extraction => context.t('Extraction'),
      FailureOrigin.conversion => context.t('Conversion'),
      FailureOrigin.unsupportedFormat => context.t('Unsupported format'),
      FailureOrigin.resourceExhaustion => context.t('Resource exhaustion'),
      FailureOrigin.portConflict => context.t('Port conflict'),
      FailureOrigin.backend => context.t('Backend'),
      FailureOrigin.qemu => context.t('QEMU'),
      FailureOrigin.firmware => context.t('Firmware'),
      FailureOrigin.guest => context.t('Guest'),
      FailureOrigin.timeout => context.t('Timeout'),
      FailureOrigin.cancelled => context.t('Cancelled'),
      FailureOrigin.unknown => context.t('Unknown origin'),
    };

class OperationTile extends ConsumerWidget {
  const OperationTile({required this.op, super.key});
  final AppOperation op;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = switch (op.state) {
      OperationRunning(:final progress?) => progress,
      OperationPaused(:final progress?) => progress,
      _ => null,
    };
    final baseSubtitle = switch (op.state) {
      OperationRunning(:final progress?) => '${(progress * 100).toInt()}%',
      OperationRunning() => context.t('Running'),
      OperationQueued() => context.t('Queued'),
      OperationPaused() => context.t('Paused'),
      OperationCancelling() => context.t('Cancelling'),
      OperationValidating() => context.t('Validating'),
      OperationWaitingForConfirmation() => context.t(
        'Waiting for confirmation',
      ),
      _ => context.t('Running'),
    };
    // QGUI-P0-022: a graceful shutdown in flight shows the method and
    // the live grace countdown — method + timeout are the backlog's
    // visible contract, and the orchestrator's per-second repaint is
    // what ticks the number down here.
    final shutdown = ref.watch(shutdownOrchestratorProvider)[op.target];
    final shutdownMethod = shutdown == null
        ? null
        : shutdown.method == ShutdownMethod.guestAgent
        ? context.t('the guest agent')
        : context.t('ACPI');
    final subtitle = shutdown == null
        ? baseSubtitle
        : shutdown.forcing
        ? context.t(
            'Guest ignored the shutdown — forcing stop (unsaved changes may be lost).',
          )
        : shutdown.escalationCancelled
        ? context.t(
            'Shutdown requested via {0} — waiting, no automatic force.',
            args: [shutdownMethod!],
          )
        : context.t(
            'Shutdown requested via {0} — force in {1} s if the guest does not finish.',
            args: [
              shutdownMethod!,
              '${shutdown.secondsToForce(clock.now()).clamp(0, 1 << 31)}',
            ],
          );
    return Card(
      child: ListTile(
        onTap: op.output.isEmpty
            ? null
            : () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text(op.target),
                  content: SizedBox(
                    width: 720,
                    child: SingleChildScrollView(
                      child: SelectableText(
                        op.output,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(context.t('Dismiss')),
                    ),
                  ],
                ),
              ),
        leading: Icon(operationKindIcon(op.kind)),
        title: Text('${operationKindLabel(context, op.kind)} — ${op.target}'),
        // Live region: screen readers announce state transitions
        // (queued → running → % → terminal) without a focus change.
        subtitle: Semantics(
          liveRegion: true,
          label:
              '${operationKindLabel(context, op.kind)} ${op.target}: $subtitle',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(subtitle),
              if (op.output.isNotEmpty)
                Text(
                  op.output.trim().split('\n').last,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              const SizedBox(height: 4),
              LinearProgressIndicator(value: progress),
            ],
          ),
        ),
        trailing: op.isTerminal
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // QGUI-P0-021: a queued start can be reprioritised
                  // in place — the queue order is the admission
                  // order, and moving is the user's explicit override
                  // of strict FIFO.
                  if (op.state is OperationQueued &&
                      ref
                          .watch(startQueueProvider)
                          .any((e) => e.opId == op.id)) ...[
                    IconButton(
                      icon: Icon(
                        Icons.arrow_upward,
                        size: 18,
                        semanticLabel: context.t('Move earlier in the queue'),
                      ),
                      tooltip: context.t('Move earlier in the queue'),
                      onPressed: () =>
                          ref.read(startQueueProvider.notifier).move(op.id, -1),
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.arrow_downward,
                        size: 18,
                        semanticLabel: context.t('Move later in the queue'),
                      ),
                      tooltip: context.t('Move later in the queue'),
                      onPressed: () =>
                          ref.read(startQueueProvider.notifier).move(op.id, 1),
                    ),
                  ],
                  // QGUI-P0-022: the force escalation controls are
                  // explicit actions, never a repeated dialog — the
                  // data-loss warning already rode the stop dialog.
                  if (shutdown != null && !shutdown.forcing) ...[
                    if (!shutdown.escalationCancelled)
                      LabeledIconButton(
                        icon: Icons.timer_off_outlined,
                        label: context.t('Cancel force'),
                        onPressed: () => ref
                            .read(shutdownOrchestratorProvider.notifier)
                            .cancelEscalation(op.target),
                      ),
                    LabeledIconButton(
                      icon: Icons.bolt,
                      label: context.t('Force now'),
                      onPressed: () => ref
                          .read(shutdownOrchestratorProvider.notifier)
                          .forceNow(op.target),
                    ),
                  ],
                  if (op.onCancel != null)
                    // QGUI-P0-032 incompatible actions disabled: while
                    // cancellation is pending the cancel affordance
                    // itself must not stay live — a second tap is a
                    // silent no-op in the controller but reads as if
                    // the first never landed. The disabled button IS
                    // the pending-state signal.
                    LabeledIconButton(
                      icon: Icons.cancel_outlined,
                      label: op.state is OperationCancelling
                          ? context.t('Cancelling…')
                          : context.t('Cancel'),
                      onPressed: op.state is OperationCancelling
                          ? null
                          : () =>
                                ref.read(activityProvider.notifier).cancel(op),
                    ),
                ],
              ),
      ),
    );
  }
}

class _HistoryTile extends ConsumerWidget {
  const _HistoryTile({required this.entry});
  final OperationHistoryEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, color, statusLabel) = switch (entry.status) {
      OperationStatus.succeeded => (
        Icons.check_circle_outline,
        Colors.green,
        context.t('Completed'),
      ),
      OperationStatus.failed => (
        Icons.error_outline,
        scheme.error,
        entry.retryable ? context.t('Failed (retryable)') : context.t('Failed'),
      ),
      OperationStatus.cancelled => (
        Icons.cancel_outlined,
        scheme.onSurfaceVariant,
        context.t('Cancelled'),
      ),
      OperationStatus.interrupted => (
        Icons.help_outline,
        scheme.tertiary,
        context.t('Interrupted'),
      ),
    };
    final notifier = ref.read(activityProvider.notifier);
    final attempt = notifier.attemptNumber(entry);
    // Watch the provider so the retry button hides while a retry is
    // actually in flight (QG-015: no duplicate concurrent retries).
    ref.watch(activityProvider);
    final inFlight = notifier.retryInFlight(entry);
    final lifecycleLabel = switch (entry.lifecycle) {
      OperationLifecycle.retrying => context.t('Retrying'),
      OperationLifecycle.recovered => context.t('Recovered'),
      OperationLifecycle.permanentlyFailed => context.t('Permanently failed'),
      OperationLifecycle.acknowledged => context.t('Acknowledged'),
      OperationLifecycle.ignored => context.t('Ignored'),
      OperationLifecycle.requiresAction => context.t('Requires action'),
      _ => null,
    };
    return ListTile(
      dense: true,
      // ACT-103: tapping a row opens the full record — start/end times,
      // message and contextual actions (Open machine, Copy report).
      onTap: () => _showDetail(context),
      leading: Icon(operationKindIcon(entry.kind)),
      title: Text(
        '${operationKindLabel(context, entry.kind)} — ${entry.target}'
        '${attempt > 1 ? context.t(' (attempt {0})', args: ['$attempt']) : ''}'
        '${entry.occurrences > 1 ? ' ×${entry.occurrences}' : ''}',
      ),
      subtitle: Text(
        // ACT-101: absolute time + relative age + duration — the row
        // answers "what, when, how long" without opening a detail view.
        '${formatOperationAbsolute(context, entry.completedAt)} '
        '(${formatOperationAgo(context, entry.completedAt)}) · '
        '${formatOperationDuration(context, entry.completedAt.difference(entry.startedAt))}'
        '${lifecycleLabel != null ? ' — $lifecycleLabel' : ''}'
        '${entry.failureCode != null ? ' — ${entry.failureCode}' : ''}'
        '${entry.message.isNotEmpty ? ' — ${entry.message}' : ''}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (entry.retryable &&
              entry.retrySpec != null &&
              entry.retrySpec!.regeneratesPlan)
            Tooltip(
              message: context.t(
                'Needs a fresh plan — re-run from the VM actions',
              ),
              child: Icon(Icons.refresh, color: scheme.onSurfaceVariant),
            ),
          if (entry.canRetry && !inFlight)
            LabeledIconButton(
              icon: Icons.replay,
              label: context.t('Retry'),
              onPressed: () => _retry(context, ref),
            ),
          if (entry.requiresAction)
            LabeledIconButton(
              icon: Icons.check,
              label: context.t('Acknowledge'),
              onPressed: () =>
                  ref.read(activityProvider.notifier).acknowledge(entry),
            ),
          if (entry.status == OperationStatus.failed ||
              entry.status == OperationStatus.interrupted)
            LabeledIconButton(
              icon: Icons.content_copy,
              label: context.t('Copy diagnostic'),
              iconSize: 18,
              onPressed: () => _copyDiagnostic(context),
            ),
          Icon(icon, color: color, semanticLabel: statusLabel),
        ],
      ),
    );
  }

  void _showDetail(BuildContext context) {
    final canOpen =
        GoRouter.maybeOf(context) != null && entry.target.isNotEmpty;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          '${operationKindLabel(context, entry.kind)} — ${entry.target}',
        ),
        content: SizedBox(
          width: 720,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${context.t('Started')}: ${formatOperationAbsolute(context, entry.startedAt)} — '
                  '${context.t('Finished')}: ${formatOperationAbsolute(context, entry.completedAt)} '
                  '(${formatOperationAgo(context, entry.completedAt)}) · '
                  '${context.t('Duration')}: ${formatOperationDuration(context, entry.completedAt.difference(entry.startedAt))}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                SelectableText(
                  entry.message.isEmpty
                      ? switch (entry.status) {
                          OperationStatus.succeeded => context.t('Completed'),
                          OperationStatus.failed => context.t('Failed'),
                          OperationStatus.cancelled => context.t('Cancelled'),
                          OperationStatus.interrupted => context.t(
                            'Interrupted',
                          ),
                        }
                      : entry.message,
                  style: const TextStyle(fontFamily: 'monospace'),
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (canOpen)
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                context.push('/machines/${Uri.encodeComponent(entry.target)}');
              },
              child: Text(context.t('Open machine')),
            ),
          TextButton(
            onPressed: () => copyTextToClipboard(
              context,
              '${entry.completedAt.toIso8601String()} '
              '${entry.kind.name} ${entry.status.name}\n'
              '${entry.message}',
            ),
            child: Text(context.t('Copy report')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.t('Close')),
          ),
        ],
      ),
    );
  }

  Future<void> _copyDiagnostic(BuildContext context) async {
    await copyTextToClipboard(
      context,
      entry.toDiagnosticLine(),
      message: context.t('Diagnostic copied'),
    );
  }

  Future<void> _retry(BuildContext context, WidgetRef ref) async {
    final spec = entry.retrySpec;
    if (spec == null) return;
    // P0-031: every retry — not just destructive ones — first shows
    // exactly what will run: the backend command, its argument tail
    // and the structured parameters. The user confirms an informed
    // decision, never a black box.
    final attempt = ref.read(activityProvider.notifier).attemptNumber(entry);
    final confirmed = await showRetryPreviewDialog(
      context,
      entry: entry,
      spec: spec,
      nextAttempt: attempt + 1,
    );
    if (!confirmed || !context.mounted) return;
    try {
      await dispatchOperationRetry(ref, entry);
    } catch (e) {
      if (context.mounted) {
        showAppFailureSnackBar(context, e);
      }
    }
  }
}

/// Single dispatch point for retries (P0-031): downloads cannot
/// re-run as bare backend commands — they re-enter their own flow so
/// preconditions (space, catalogue resolution, quickget's resume)
/// genuinely revalidate; everything else dispatches through the
/// central VM-action path.
Future<void> dispatchOperationRetry(
  WidgetRef ref,
  OperationHistoryEntry entry,
) async {
  if (entry.kind == OperationKind.download) {
    ref.read(downloadTasksProvider).retryDownload(entry);
  } else {
    await ref.read(activityProvider.notifier).retry(entry);
  }
}

/// P0-031 retry transparency dialog: shows exactly what the retry
/// will execute before it runs — backend command, argument tail and
/// structured parameters — plus an honest side-effect statement
/// (idempotent vs destructive).
Future<bool> showRetryPreviewDialog(
  BuildContext context, {
  required OperationHistoryEntry entry,
  required RetrySpec spec,
  required int nextAttempt,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final scheme = Theme.of(dialogContext).colorScheme;
      final mono = Theme.of(dialogContext).textTheme.bodySmall
          ?.copyWith(fontFamily: 'monospace');
      return AlertDialog(
        title: Text(dialogContext.t('Retry {0}?', args: [entry.target])),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                dialogContext.t(
                  'This will be attempt {0}. The operation runs:',
                  args: ['$nextAttempt'],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  '${spec.command} ${spec.arguments.join(' ')}'.trim(),
                  style: mono,
                ),
              ),
              if (spec.parameters != null && spec.parameters!.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final param in spec.parameters!.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text('${param.key}: ${param.value}', style: mono),
                  ),
              ],
              const SizedBox(height: 12),
              if (spec.requiresConfirmation)
                Text(
                  dialogContext.t(
                    'This operation may be destructive. Run it again?',
                  ),
                  style: TextStyle(color: scheme.error),
                )
              else if (spec.idempotent)
                Text(
                  dialogContext.t(
                    'Repeating this operation has no additional '
                    'side effects.',
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.t('Cancel')),
          ),
          if (spec.requiresConfirmation)
            DestructiveButton(
              label: dialogContext.t('Retry'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
            )
          else
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(dialogContext.t('Retry')),
            ),
        ],
      );
    },
  );
  return confirmed ?? false;
}
