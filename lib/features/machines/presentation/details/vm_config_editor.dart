import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import 'package:quickgui/features/machines/application/conf_sync.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/components/molecules/copy_chip.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:quickgui/infrastructure/storage/vm_config.dart';
import 'package:quickgui/shared/dialogs/conf_conflict.dart';
import 'package:quickgui/shared/widgets/lined_text_field.dart';
import 'package:quickgui/shared/widgets/scroll_dialog.dart';
import 'package:quickgui/shared/components/atoms/labeled_icon_button.dart';
import 'package:quickgui/shared/components/atoms/dialog_cancel_button.dart';

import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/presentation/shared/conf_validation_dialog.dart';
import 'package:quickgui/features/machines/domain/conf_validation.dart';
import 'package:quickgui/infrastructure/storage/conf_document.dart';

import 'vm_config_diff_dialog.dart';

import 'package:quickgui/shared/widgets/app_failure_snackbar.dart';

class VmConfigEditorDialog extends ConsumerStatefulWidget {
  final String vmName;
  final String confPath;

  const VmConfigEditorDialog({
    required this.vmName,
    required this.confPath,
    super.key,
  });

  @override
  ConsumerState<VmConfigEditorDialog> createState() =>
      _VmConfigEditorDialogState();
}

class _VmConfigEditorDialogState extends ConsumerState<VmConfigEditorDialog> {
  /// `widget.confPath` may arrive relative (`<name>.conf`) — resolve it
  /// inside the working directory for every file/fingerprint call.
  String get _conf => p.isAbsolute(widget.confPath)
      ? widget.confPath
      : p.join(ref.read(workingDirectoryProvider), widget.confPath);
  final TextEditingController _editorController = _ConfSyntaxController();
  final FocusNode _editorFocus = FocusNode(debugLabel: 'conf-editor');
  bool _loading = true;

  /// Invalid line numbers from the last save attempt — shown as a
  /// navigable summary and highlighted in the gutter.
  List<int> _badLines = const [];
  String? _error;

  /// quickemu conf lines are `key="value"`; comments (#) and blank lines
  /// are allowed. Returns every offending 1-based line number so the
  /// error summary can list — and navigate to — all of them
  /// (QGUI-CONF-003).
  static List<int> _invalidLines(String text) {
    final lines = text.split('\n');
    return [
      for (var i = 0; i < lines.length; i++)
        if (lines[i].trim().isNotEmpty &&
            !lines[i].trim().startsWith('#') &&
            // Key charset must match VmConfigFileStore.saveRaw's
            // assignment regex — bash identifiers cannot contain '-',
            // and bash allows no whitespace before '=', so a
            // `my-key=` or `ram =` line the editor accepts would make
            // saveRaw throw an uncaught VmConfigWriteException.
            !RegExp(r'^[a-zA-Z_]\w*=').hasMatch(lines[i].trim()))
          i + 1,
    ];
  }

  String _initialContent = '';
  String _fingerprint = '';

  /// Parses `key="value"` lines (comments/blanks ignored) into an
  /// ordered map — the basis of the semantic diff shown by
  /// [_previewChanges].
  static Map<String, String> _parseKeys(String text) => {
    for (final line in text.split('\n'))
      if (line.trim().isNotEmpty &&
          !line.trim().startsWith('#') &&
          line.contains('='))
        line.substring(0, line.indexOf('=')).trim(): line
            .substring(line.indexOf('=') + 1)
            .trim(),
  };

  /// PopScope flag — set once the user explicitly accepts leaving
  /// (discard or successful save) so internal pops are not re-blocked.
  bool _allowPop = false;

  bool get _isDirty => _editorController.text != _initialContent;

  /// Intercepts closing (Escape/system back/Cancel) while edits are
  /// unsaved — offers Save, Discard and Cancel.
  Future<void> _onPopAttempt() async {
    if (_allowPop) return;
    if (!_isDirty) {
      _releaseAndPop();
      return;
    }
    // onPopInvokedWithResult fires mid-pop while the Navigator is
    // debug-locked — pushing the confirm dialog synchronously asserts.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.t('Discard unsaved changes?')),
        content: Text(
          context.t('Your edits to this configuration have not been saved.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'cancel'),
            child: Text(context.t('Keep editing')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'discard'),
            child: Text(context.t('Discard')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: Text(context.t('Save')),
          ),
        ],
      ),
    );
    if (!mounted || choice == null || choice == 'cancel') return;
    if (choice == 'discard') {
      _releaseAndPop();
      return;
    }
    await _save();
  }

  /// Releases the pop guard, then pops the dialog once the PopScope has
  /// rebuilt with `canPop: true`.
  void _releaseAndPop() {
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Loads the raw conf and snapshots its fingerprint for the external-
  /// change check. A failed read (permissions, IO error) must surface
  /// as an error instead of pinning the spinner forever.
  Future<void> _load() async {
    try {
      final content = await ref.read(vmConfigStoreProvider).loadRaw(_conf);
      final fingerprint = VmConfigFileStore.fingerprint(_conf);
      if (!mounted) return;
      _editorController.text = content;
      _initialContent = content;
      _fingerprint = fingerprint;
    } catch (_) {
      if (mounted) {
        _error = context.t('Unable to load configuration');
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  /// Moves the caret (and scroll) to [line] (1-based) so a click on an
  /// error row lands exactly on the offending text.
  void _goToLine(int line) {
    final lines = _editorController.text.split('\n');
    var offset = 0;
    for (var i = 0; i < line - 1 && i < lines.length; i++) {
      offset += lines[i].length + 1;
    }
    _editorController.selection = TextSelection.collapsed(offset: offset);
    _editorFocus.requestFocus();
  }

  Future<void> _save() async {
    final bad = _invalidLines(_editorController.text);
    if (bad.isNotEmpty) {
      setState(() {
        _badLines = bad;
        _error = context.t(
          '{0} line(s) do not match key="value".',
          args: ['${bad.length}'],
        );
      });
      _goToLine(bad.first);
      return;
    }
    if (!mounted) return;
    setState(() {
      _badLines = const [];
      _error = null;
    });
    // QGUI-P0-027: semantic validation before persist — the line-format
    // check above guards syntax, this guards meaning. Errors (unbootable
    // media, missing files, malformed values) block the save outright;
    // warnings list themselves and let the user decide — intentional
    // exotic configs must stay possible.
    final doc = ConfDocument.parse(_editorController.text);
    final facts = await assembleConfValidationFacts(
      ref.read(hostProbeProvider),
      p.dirname(_conf),
    );
    if (!mounted) return;
    final issues = validateConfEntries(doc.toMap(), facts: facts);
    if (doc.duplicateKeys.isNotEmpty) {
      issues.add(
        ConfIssue(
          ConfIssueSeverity.warning,
          'keys.duplicate',
          params: [doc.duplicateKeys.join(', ')],
        ),
      );
    }
    if (!await confirmConfSave(context, issues)) return;
    if (!mounted) return;
    try {
      if (!await _checkExternalChange()) return;
      if (!mounted) return;
      await ref
          .read(vmConfigStoreProvider)
          .saveRaw(_conf, _editorController.text);
      // The store wrote the .conf edit surface — re-migrate so a
      // migrated VM's backend-facing .toml picks the edits up.
      await remigrateConfIfNeeded(ref.read(backendProvider), _conf);
      _fingerprint = VmConfigFileStore.fingerprint(_conf);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = context.t(
            'Could not save configuration: {0}',
            args: [presentedFailureMessage(context, e)],
          ),
        );
      }
      return;
    }
    _initialContent = _editorController.text; // saved — no longer dirty
    if (!mounted) return;
    _releaseAndPop();
  }

  /// Detects an external modification since the editor was opened and
  /// resolves it via the conflict dialog. Returns true when the save may
  /// proceed, false when the user reloaded/aborted.
  Future<bool> _checkExternalChange() async {
    if (VmConfigFileStore.fingerprint(_conf) == _fingerprint) {
      return true;
    }
    final disk = await ref.read(vmConfigStoreProvider).loadRaw(_conf);
    if (!mounted) return false;
    final result = await showConfConflictDialog(
      context,
      confPath: _conf,
      original: _initialContent,
      local: _editorController.text,
      disk: disk,
    );
    switch (result?.action) {
      case ConfConflictAction.reload:
        _editorController.text = disk;
        _initialContent = disk;
        _fingerprint = VmConfigFileStore.fingerprint(_conf);
        return false;
      case ConfConflictAction.merge:
        _editorController.text = result?.merged ?? _editorController.text;
        return true;
      case ConfConflictAction.overwrite:
        return true;
      case ConfConflictAction.saveCopy:
        if (!mounted) return false;
        final path = await pickAndSaveConfCopy(
          context,
          _conf,
          _editorController.text,
        );
        if (mounted && path != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(context.t('Local copy saved to {0}', args: [path])),
            ),
          );
        }
        return false;
      case ConfConflictAction.cancel:
      case null:
        return false;
    }
  }

  /// Lists rotated .bak files, previews the chosen one and restores it
  /// atomically — the current content is backed up first so the restore
  /// is itself undoable.
  /// Preview text for a backup entry — a file deleted or unreadable
  /// between listing and build must not crash the dialog builder.
  static String _backupPreview(File f) {
    try {
      // Backups are byte copies — a non-UTF-8 conf must preview
      // lossily, not crash the dialog builder.
      return utf8.decode(f.readAsBytesSync(), allowMalformed: true);
    } catch (_) {
      return '…';
    }
  }

  Future<void> _restoreBackup() async {
    final List<File> backups;
    try {
      backups = VmConfigFileStore.listBackups(_conf);
    } catch (_) {
      if (mounted) setState(() => _error = context.t('Backup problem'));
      return;
    }
    if (backups.isEmpty) return;
    final chosen = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.t('Restore backup')),
        children: [
          for (final f in backups)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, f.path),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(f.path.split(RegExp(r'[/\\]')).last),
                  Text(
                    _backupPreview(f),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    try {
      VmConfigFileStore.restoreBackup(_conf, chosen);
      // The restore landed on the .conf edit surface — re-migrate so
      // a migrated VM's backend-facing .toml picks it up.
      await remigrateConfIfNeeded(ref.read(backendProvider), _conf);
      // loadRaw decodes lossily — a restored conf may hold non-UTF-8
      // bytes that a strict readAsStringSync would throw on.
      _editorController.text = await ref
          .read(vmConfigStoreProvider)
          .loadRaw(_conf);
      _initialContent = _editorController.text;
      _fingerprint = VmConfigFileStore.fingerprint(_conf);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = context.t(
            'Could not restore the backup: {0}',
            args: [presentedFailureMessage(context, e)],
          ),
        );
      }
      return;
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.t('Backup restored'))));
    }
  }

  /// Compact live diff summary — added/changed/removed key counts.
  Widget _changeSummary(BuildContext context) {
    final before = _parseKeys(_initialContent);
    final after = _parseKeys(_editorController.text);
    final added = after.keys.where((k) => !before.containsKey(k)).length;
    final removed = before.keys.where((k) => !after.containsKey(k)).length;
    final changed = after.keys
        .where((k) => before.containsKey(k) && before[k] != after[k])
        .length;
    final parts = <String>[
      if (added > 0) context.t('{0} added', args: ['$added']),
      if (changed > 0) context.t('{0} changed', args: ['$changed']),
      if (removed > 0) context.t('{0} removed', args: ['$removed']),
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Icon(
            Icons.difference_outlined,
            size: 16,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              context.t('Unsaved: {0}', args: [parts.join(' · ')]),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  /// Semantic diff of the pending edits before saving — the dialog
  /// itself lives in vm_config_diff_dialog.dart.
  void _previewChanges() {
    showDialog<void>(
      context: context,
      builder: (context) => VmPendingChangesDialog(
        before: _parseKeys(_initialContent),
        after: _parseKeys(_editorController.text),
        onSave: _save,
      ),
    );
  }

  void _openDocs() async {
    const url =
        'https://github.com/quickemu-project/quickemu/blob/master/docs/quickemu_conf.5.md';
    final uri = Uri.parse(url);
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {
      // No browser/handler — the docs link is best-effort.
    }
  }

  @override
  void dispose() {
    _editorController.dispose();
    _editorFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const mono = TextStyle(fontFamily: 'monospace', fontSize: 13, height: 1.4);
    // Content-adaptive editor height: grows with the line count so
    // short .conf files don't leave dead space, bounded so long files
    // stay inside the scrollable dialog body. 18.2 = 13pt × 1.4.
    final editorHeight =
        ((_editorController.text.split('\n').length + 1) * 18.2 + 40).clamp(
          160.0,
          560.0,
        );
    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) {
        // An imperative Navigator.pop bypasses canPop and reports
        // didPop=true — the guard only owns blocked (didPop=false)
        // attempts, same contract as VmSettingsPage.
        if (!didPop) _onPopAttempt();
      },
      child: QDialog(
        title: context.t('Edit VM: {0}', args: [widget.vmName]),
        width: 900,
        trailing: TextButton.icon(
          icon: const Icon(Icons.help_outline, size: 18),
          onPressed: _openDocs,
          label: Text(context.t('Config documentation')),
        ),
        actions: _editorActions(),
        child: _loading
            ? const SizedBox(
                height: 100,
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _pathRow(mono),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: editorHeight,
                    child: LinedTextField(
                      controller: _editorController,
                      focusNode: _editorFocus,
                      style: mono,
                      errorLines: _badLines.toSet(),
                      onChanged: (v) {
                        // Live format feedback: malformed key="value"
                        // lines highlight in the gutter and list below
                        // while typing, not only after Save.
                        setState(() {
                          _error = null;
                          _badLines = _invalidLines(v);
                        });
                      },
                    ),
                  ),
                  // Live change summary vs the saved file — a compact
                  // semantic count, so "what did I touch?" is answered
                  // without opening the full Preview diff (VISTA-036).
                  if (_isDirty) _changeSummary(context),
                  if (_error != null || _badLines.isNotEmpty) _errorBlock(),
                ],
              ),
      ),
    );
  }

  /// Path at AA contrast, copyable, elided for long working
  /// directories (QGUI-CONF-001).
  Widget _pathRow(TextStyle mono) {
    return Row(
      children: [
        Expanded(
          child: Tooltip(
            message: _conf,
            child: Text(
              _conf,
              overflow: TextOverflow.ellipsis,
              style: mono.copyWith(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        LabeledIconButton(
          icon: Icons.copy,
          label: context.t('Copy path'),
          iconSize: 16,
          onPressed: () => copyTextToClipboard(context, _conf),
        ),
      ],
    );
  }

  /// Save error / malformed-line block — each bad line is a jump
  /// link into the editor.
  Widget _errorBlock() {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.error_outline,
                size: 16,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _error ??
                      context.t(
                        '{0} malformed line(s) — expected key="value"',
                        args: ['${_badLines.length}'],
                      ),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ],
          ),
          for (final line in _badLines)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: InkWell(
                onTap: () => _goToLine(line),
                child: Text(
                  context.t(
                    'Line {0}: expected key="value" — click to jump',
                    args: ['$line'],
                  ),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Dialog actions — restore/preview appear only when relevant.
  List<Widget> _editorActions() {
    return [
      const DialogCancelButton(),
      if (VmConfigFileStore.listBackups(_conf).isNotEmpty)
        TextButton.icon(
          onPressed: _restoreBackup,
          icon: const Icon(Icons.restore),
          label: Text(context.t('Restore backup')),
        ),
      if (_isDirty)
        TextButton.icon(
          onPressed: _previewChanges,
          icon: const Icon(Icons.difference_outlined, size: 18),
          label: Text(context.t('Preview changes')),
        ),
      FilledButton(onPressed: _save, child: Text(context.t('Save'))),
    ];
  }
}

/// Lightweight syntax highlighting for quickemu `key="value"` conf
/// files: keys in the primary colour, comments dimmed, values and the
/// rest in the base style. Caret/selection math stays intact because
/// the rendered text is byte-identical to the plain text.
class _ConfSyntaxController extends TextEditingController {
  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    required bool withComposing,
    TextStyle? style,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final commentStyle = style?.copyWith(
      color: scheme.onSurfaceVariant,
      fontStyle: FontStyle.italic,
    );
    final keyStyle = style?.copyWith(color: scheme.primary);
    final lines = text.split('\n');
    final spans = <InlineSpan>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final suffix = i < lines.length - 1 ? '\n' : '';
      final trimmed = line.trimLeft();
      if (trimmed.startsWith('#')) {
        spans.add(TextSpan(text: '$line$suffix', style: commentStyle));
      } else if (line.contains('=')) {
        final eq = line.indexOf('=');
        spans.add(TextSpan(text: line.substring(0, eq), style: keyStyle));
        spans.add(TextSpan(text: '${line.substring(eq)}$suffix'));
      } else {
        spans.add(TextSpan(text: '$line$suffix'));
      }
    }
    return TextSpan(style: style, children: spans);
  }
}
