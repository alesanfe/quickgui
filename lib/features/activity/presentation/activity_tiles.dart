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
                    LabeledIconButton(
                      icon: Icons.cancel_outlined,
                      label: context.t('Cancel'),
                      onPressed: () =>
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
    if (spec.requiresConfirmation) {
      final confirmed = await showConfirmDialog(
        context,
        title: context.t('Retry {0}?', args: [entry.target]),
        message: context.t('This operation may be destructive. Run it again?'),
        confirmLabel: context.t('Retry'),
        destructive: true,
      );
      if (!confirmed || !context.mounted) return;
    }
    try {
      await ref.read(activityProvider.notifier).retry(entry);
    } catch (e) {
      if (context.mounted) {
        showAppFailureSnackBar(context, e);
      }
    }
  }
}
