// Process-output dialog — merged stream, per-command sections, copy.
// Same library (`part of` manager), extension on _ManagerState.
// Extension members on _ManagerState are part of the same library,
// but `setState` is @protected on State and the analyzer does not
// treat extension code as State instance members.
part of 'manager.dart';

extension on _ManagerState {
  void _showProcessOutput(List<ProcResult> results, {String? command}) {
    final output = results
        .map((r) => '${r.stdout}${r.stderr}')
        .where((s) => s.trim().isNotEmpty)
        .join('\n')
        .trim();
    final anyFailed = results.any((r) => r.exitCode != 0);
    if (output.isEmpty && !anyFailed) {
      return;
    }
    var wrapLines = true;
    showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          // stdout and stderr are labelled channels — not colour-coded
          // hints — and the exit code is explicit (QGUI-OUTPUT-001/002).
          const mono = TextStyle(fontFamily: 'monospace', fontSize: 12);
          return QDialog(
            title: context.t('Command output'),
            width: 640,
            trailing: IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: context.t('Toggle line wrap'),
              icon: Icon(
                wrapLines ? Icons.wrap_text : Icons.format_align_left,
                size: 20,
                semanticLabel: context.t('Toggle line wrap'),
              ),
              onPressed: () => setDialogState(() => wrapLines = !wrapLines),
            ),
            actions: [
              if (output.isNotEmpty)
                TextButton.icon(
                  icon: const Icon(Icons.copy, size: 18),
                  label: Text(context.t('Copy')),
                  onPressed: () async {
                    await copyTextToClipboard(context, output);
                  },
                ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.t('Dismiss')),
              ),
            ],
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (command != null) _commandChip(context, command, mono),
                if (wrapLines)
                  _outputSections(context, results, output, mono)
                else
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: _outputSections(context, results, output, mono),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Labelled stdout/stderr channel blocks — the exit code is
  /// explicit, channels are labelled rather than colour-coded hints
  /// (QGUI-OUTPUT-001/002).
  List<Widget> _resultBody(
    BuildContext context,
    ProcResult r,
    TextStyle mono,
  ) => [
    if ('${r.stdout}'.trim().isNotEmpty) ...[
      const SizedBox(height: 4),
      Text(
        context.t('Standard output'),
        style: Theme.of(context).textTheme.labelSmall,
      ),
      SelectableText('${r.stdout}'.trim(), style: mono),
    ],
    if ('${r.stderr}'.trim().isNotEmpty) ...[
      const SizedBox(height: 4),
      Text(
        context.t('Standard error'),
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: Theme.of(context).colorScheme.error),
      ),
      SelectableText(
        '${r.stderr}'.trim(),
        style: mono.copyWith(color: Theme.of(context).colorScheme.error),
      ),
    ],
  ];

  /// Exit-code header plus channel body per result — multi-command
  /// runs (e.g. check + report) render each result as a collapsible
  /// block with failures staying open (VISTA-036).
  Widget _outputSections(
    BuildContext context,
    List<ProcResult> results,
    String output,
    TextStyle mono,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final r in results) ...[
          if (results.length > 1)
            Theme(
              data: Theme.of(context)
                  .copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(left: 12, bottom: 8),
                dense: true,
                visualDensity: VisualDensity.compact,
                initiallyExpanded: r.exitCode != 0,
                title: Text(
                  r.exitCode == 0
                      ? context.t('Exit code: 0 (success)')
                      : context.t(
                          'Exit code: {0} (failed)',
                          args: ['${r.exitCode}'],
                        ),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: r.exitCode == 0
                        ? Theme.of(context).colorScheme.onSurfaceVariant
                        : Theme.of(context).colorScheme.error,
                  ),
                ),
                children: _resultBody(context, r, mono),
              ),
            )
          else ...[
            Text(
              r.exitCode == 0
                  ? context.t('Exit code: 0 (success)')
                  : context.t(
                      'Exit code: {0} (failed)',
                      args: ['${r.exitCode}'],
                    ),
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: r.exitCode == 0
                    ? Theme.of(context).colorScheme.onSurfaceVariant
                    : Theme.of(context).colorScheme.error,
              ),
            ),
            ..._resultBody(context, r, mono),
          ],
        ],
        if (output.isEmpty) Text(context.t('The command produced no output.')),
      ],
    );
  }

  /// The exact invocation as a copyable chip — the user can paste it
  /// into a terminal to reproduce the run.
  Widget _commandChip(BuildContext context, String command, TextStyle mono) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Tooltip(
        message: context.t('Copy command'),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () async {
            await copyTextToClipboard(context, command);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.terminal, size: 14),
                const SizedBox(width: 6),
                Flexible(child: SelectableText(command, style: mono)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
