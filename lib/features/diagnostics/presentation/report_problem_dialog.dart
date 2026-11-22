import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/features/diagnostics/domain/diagnostics_report.dart';
import 'package:quickgui/infrastructure/process/host_process.dart';
import 'package:quickgui/shared/components/molecules/copy_chip.dart';

/// PLAT-05: guided error report. The user describes the problem,
/// reviews exactly which sanitised diagnostics would be attached, and
/// leaves with a Markdown bundle ready to paste into an issue — or a
/// local file. There is no telemetry endpoint: sharing is always a
/// conscious copy/save by the user.
class ReportProblemDialog extends StatefulWidget {
  const ReportProblemDialog({
    required this.report,
    required this.homeDirectory,
    super.key,
  });

  final DiagnosticsReport report;
  final String homeDirectory;

  @override
  State<ReportProblemDialog> createState() => _ReportProblemDialogState();
}

class _ReportProblemDialogState extends State<ReportProblemDialog> {
  final _what = TextEditingController();
  final _steps = TextEditingController();
  // ACC-02: the buttons that switch steps disappear on switch — without
  // an explicit target the focus is stranded on the removed control.
  final _whatFocus = FocusNode();
  final _backFocus = FocusNode();
  int _step = 0;

  @override
  void dispose() {
    _what.dispose();
    _steps.dispose();
    _whatFocus.dispose();
    _backFocus.dispose();
    super.dispose();
  }

  void _goToStep(int step) {
    setState(() => _step = step);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      (step == 0 ? _whatFocus : _backFocus).requestFocus();
    });
  }

  String get _sanitised =>
      widget.report.toSanitizedText(homeDirectory: widget.homeDirectory);

  String get _markdown {
    final b = StringBuffer('## ${context.t('Problem')}\n\n')
      ..writeln(_what.text.trim().isEmpty ? '—' : _what.text.trim())
      ..writeln('\n## ${context.t('Steps to reproduce')}\n')
      ..writeln(_steps.text.trim().isEmpty ? '—' : _steps.text.trim())
      ..writeln('\n<details>\n<summary>Diagnostics</summary>\n')
      ..writeln('```')
      ..writeln(_sanitised)
      ..writeln('```\n</details>');
    return b.toString();
  }

  Future<void> _save() async {
    final uri = await FilePicker.saveFile(
      dialogTitle: context.t('Save problem report'),
      fileName: 'quickgui-problem-report.md',
      bytes: Uint8List.fromList(_markdown.codeUnits),
    );
    if (uri == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.t('Report saved to {0}', args: [uri.toFilePath()]),
        ),
      ),
    );
  }

  /// PLAT-05: no dedicated endpoint — the system browser opens the
  /// pre-filled issue form and the user still presses Submit. The
  /// full diagnostics body is too long for a URL, so it goes to the
  /// clipboard with a hint to paste it (the title travels as a query
  /// param). Sharing stays conscious end-to-end.
  Future<void> _openIssue() async {
    final what = _what.text.trim();
    final url = Uri.https(
      'github.com',
      '/quickemu-project/quickgui/issues/new',
      {if (what.isNotEmpty) 'title': what.split('\n').first},
    );
    await copyTextToClipboard(
      context,
      _markdown,
      message: context.t('Report copied — paste it into the issue body'),
    );
    await runHost('xdg-open', [url.toString()]);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.t('Report a problem')),
    content: SizedBox(
      width: 520,
      child: switch (_step) {
        0 => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _what,
              focusNode: _whatFocus,
              autofocus: true,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: context.t('What were you doing?'),
                hintText: context.t(
                  'e.g. Starting my Windows 11 VM after suspending it',
                ),
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _steps,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: context.t('Steps to reproduce'),
                hintText: context.t('What happened instead?'),
                alignLabelWithHint: true,
              ),
            ),
          ],
        ),
        _ => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(
                'This is exactly what will be shared — paths and '
                'usernames are replaced by ~.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: SingleChildScrollView(
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(8),
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: SelectableText(
                    _sanitised,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(fontFamily: 'monospace'),
                  ),
                ),
              ),
            ),
          ],
        ),
      },
    ),
    actions: [
      if (_step == 0) ...[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.t('Cancel')),
        ),
        FilledButton(
          onPressed: () => _goToStep(1),
          child: Text(context.t('Review diagnostics')),
        ),
      ] else ...[
        TextButton(
          focusNode: _backFocus,
          onPressed: () => _goToStep(0),
          child: Text(context.t('Back')),
        ),
        TextButton.icon(
          icon: const Icon(Icons.save_alt, size: 18),
          label: Text(context.t('Save')),
          onPressed: _save,
        ),
        TextButton.icon(
          icon: const Icon(Icons.open_in_new, size: 18),
          label: Text(context.t('Open as GitHub issue')),
          onPressed: _openIssue,
        ),
        FilledButton.icon(
          icon: const Icon(Icons.copy, size: 18),
          label: Text(context.t('Copy as Markdown')),
          onPressed: () async {
            await copyTextToClipboard(
              context,
              _markdown,
              message: context.t('Report copied'),
            );
            if (context.mounted) Navigator.pop(context);
          },
        ),
      ],
    ],
  );
}
