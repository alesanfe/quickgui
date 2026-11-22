// Diagnostics report section. Same library, extension on
// _SettingsPageState.
part of 'settings_page.dart';

extension on _SettingsPageState {
  Future<void> _showReport() async {
    final proc = await ref.read(backendProvider).diagnosticsReport();
    if (!mounted) return;
    final report = '${proc.stdout}${proc.stderr}'.trim();
    showDialog<void>(
      context: context,
      // QGUI-SYSDIAG-001/002: monospace at the 12px repo floor, explicit
      // copy action, fixed action bar via the shared dialog shell.
      builder: (context) => QDialog(
        title: context.t('Quickemu report'),
        width: 720,
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.copy, size: 18),
            label: Text(context.t('Copy')),
            onPressed: () async {
              await copyTextToClipboard(context, report);
            },
          ),
          TextButton.icon(
            icon: const Icon(Icons.save_alt, size: 18),
            label: Text(context.t('Save report')),
            onPressed: () async {
              final uri = await FilePicker.saveFile(
                dialogTitle: context.t('Save Quickemu report'),
                fileName: 'quickemu-report.txt',
                bytes: utf8.encode('$report\n'),
              );
              final path = uri?.toFilePath();
              if (path == null || path.isEmpty) return;
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(context.t('Report saved'))),
                );
              }
            },
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.t('Dismiss')),
          ),
        ],
        // Sections collapse routine output so failures surface first;
        // a block containing a failing line stays expanded (VISTA-036).
        child: _reportBlocks(context, report),
      ),
    );
  }

  /// Split the report into blocks separated by blank lines; each block
  /// is a collapsible section. Without a clear block structure the
  /// report renders flat, as before.
  Widget _reportBlocks(BuildContext context, String report) {
    const mono = TextStyle(fontFamily: 'monospace', fontSize: 12);
    final blocks = <List<String>>[[]];
    for (final line in report.split('\n')) {
      if (line.trim().isEmpty) {
        blocks.add([]);
      } else {
        blocks.last.add(line);
      }
    }
    final nonEmpty = blocks.where((b) => b.isNotEmpty).toList();
    // No usable block structure (or a single block) — flat render.
    if (nonEmpty.length < 2) {
      return SelectableText.rich(
        TextSpan(children: _reportSpans(context, report), style: mono),
      );
    }
    final fail = RegExp(
      'fail|error|not found|missing|cannot|denied|unavailable',
      caseSensitive: false,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final block in nonEmpty)
          if (block.length == 1)
            SelectableText.rich(
              TextSpan(
                children: _reportSpans(context, block.first),
                style: mono,
              ),
            )
          else
            Theme(
              data: Theme.of(context)
                  .copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(left: 12, bottom: 8),
                dense: true,
                visualDensity: VisualDensity.compact,
                initiallyExpanded: block.any(fail.hasMatch),
                title: Text(
                  block.first,
                  style: mono.copyWith(fontWeight: FontWeight.w600),
                ),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SelectableText.rich(
                      TextSpan(
                        children: _reportSpans(
                          context,
                          block.skip(1).join('\n'),
                        ),
                        style: mono,
                      ),
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  /// Failure-looking lines render in the error colour, warnings in the
  /// warning colour; everything else stays default.
  List<InlineSpan> _reportSpans(BuildContext context, String report) {
    final scheme = Theme.of(context).colorScheme;
    final fail = RegExp(
      'fail|error|not found|missing|cannot|denied|unavailable',
      caseSensitive: false,
    );
    final warn = RegExp('warn|deprecat', caseSensitive: false);
    return [
      for (final line in report.split('\n'))
        TextSpan(
          text: '$line\n',
          style: fail.hasMatch(line)
              ? TextStyle(color: scheme.error, fontWeight: FontWeight.w600)
              : warn.hasMatch(line)
              ? TextStyle(color: scheme.tertiary)
              : null,
        ),
    ];
  }

  /// DropdownButton sizes its button to the widest item's intrinsic
  /// width; unbounded labels get clipped on narrow layouts, which trips
  /// the debug semantics assertion (`!semantics.parentDataDirty`).
  Widget _boundedText(String label) => ConstrainedBox(
    // VISTA-027 V-200-3: scale the bound with the text scaler — a fixed
    // 120px clips "Automatic" to "Autom…" at 200%.
    constraints: BoxConstraints(
      maxWidth: 120 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 2),
    ),
    child: Text(label, overflow: TextOverflow.ellipsis),
  );
}
