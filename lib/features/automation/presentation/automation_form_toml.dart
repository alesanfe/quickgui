// Raw-TOML dialogs for the automation page — line diff,
// regenerate/edit/export/import. Same library (`part of`
// automation_page), extension on _AutomationPageState.
part of 'automation_page.dart';

extension on _AutomationPageState {
  /// AUT-TOML-005: multiset line diff between the hand-edited TOML
  /// and what the form would generate — shown before regenerating so
  /// manual edits are never silently discarded. Lines that look like
  /// secret assignments are masked before display or copy.
  ({List<String> yours, List<String> generated, String text}) _tomlLineDiff(
    String yoursToml,
    String generatedToml,
  ) {
    Map<String, int> counts(String s) {
      final m = <String, int>{};
      for (final l in s.split('\n')) {
        m[l] = (m[l] ?? 0) + 1;
      }
      return m;
    }

    final inGen = counts(generatedToml);
    final onlyYours = <String>[];
    for (final l in yoursToml.split('\n')) {
      final c = inGen[l] ?? 0;
      if (c > 0) {
        inGen[l] = c - 1;
      } else {
        onlyYours.add(l);
      }
    }
    final inYours = counts(yoursToml);
    final onlyGenerated = <String>[];
    for (final l in generatedToml.split('\n')) {
      final c = inYours[l] ?? 0;
      if (c > 0) {
        inYours[l] = c - 1;
      } else {
        onlyGenerated.add(l);
      }
    }
    // Mask anything shaped like a secret assignment — the diff must
    // never become a side channel for a literal password.
    String mask(String l) => maskTomlSecretLine(l);
    final buf = StringBuffer()
      ..writeln('# only in your TOML:')
      ..writeln(onlyYours.map((l) => '- ${mask(l)}').join('\n'))
      ..writeln('# only in generated TOML:')
      ..writeln(onlyGenerated.map((l) => '+ ${mask(l)}').join('\n'));
    return (yours: onlyYours, generated: onlyGenerated, text: buf.toString());
  }

  /// AUT-TOML-002/005: dropping the hand-edited TOML reverts to the
  /// form-generated document — the user's edits are lost, so gate it
  /// and show exactly which lines would disappear.
  Future<void> _confirmRegenerateToml() async {
    // AUT-PERF-003: regenerating builds a profile from the form —
    // without a resolved target there is nothing honest to generate
    // (the chip can outlive a re-picked OS that nulled the version).
    if (!_formValid) return;
    final ui = ref.read(automationControllerProvider);
    final yours = ui.rawToml;
    final generated = _buildProfile().toToml();
    final diff = yours == null ? null : _tomlLineDiff(yours, generated);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.t('Discard TOML edits?')),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.t(
                    'The profile will be regenerated from the form '
                    'fields — your hand-edited TOML will be '
                    'overwritten.',
                  ),
                ),
                if (diff != null &&
                    (diff.yours.isNotEmpty || diff.generated.isNotEmpty)) ...[
                  const SizedBox(height: 8),
                  Text(
                    context.t(
                      '{0} lines exist only in your TOML, {1} only '
                      'in the generated one:',
                      args: [
                        '${diff.yours.length}',
                        '${diff.generated.length}',
                      ],
                    ),
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: SelectableText(
                      diff.text.length > 4000
                          ? '${diff.text.substring(0, 4000)}\n…'
                          : diff.text,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          const DialogCancelButton(result: false),
          if (diff != null)
            TextButton.icon(
              icon: const Icon(Icons.copy, size: 16),
              label: Text(context.t('Copy diff')),
              onPressed: () =>
                  Clipboard.setData(ClipboardData(text: diff.text)),
            ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(context.t('Regenerate')),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      ref.read(automationControllerProvider.notifier).setRawToml(null);
    }
  }

  /// AUT-TOML-001/002: raw-TOML escape hatch — the edited document
  /// becomes the profile source of truth until "Regenerate" hands
  /// control back to the form. Validation is the engine's job: the
  /// next plan/run loads the file and reports BAD_PROFILE with the
  /// parser's line/column.
  Future<void> _editToml() async {
    final ui = ref.read(automationControllerProvider);
    final profile = _buildProfile();
    final ctrl = TextEditingController(text: ui.rawToml ?? profile.toToml());
    // AUT-TOML-006/AUT-CMD-003: surface secret literals and risky
    // command patterns while editing — warn, never block.
    List<String> warningsFor(String toml) {
      final w = <String>[];
      if (RegExp(
        '^\\s*password\\s*=\\s*["\']',
        multiLine: true,
      ).hasMatch(toml)) {
        w.add(
          context.t(
            'Literal password detected — prefer password_env so the '
            'secret never lands in the profile file',
          ),
        );
      }
      for (final pat in [
        'rm -rf',
        'mkfs',
        'dd if=',
        '> /dev/',
        'curl ',
        'wget ',
        '| sh',
        '| bash',
        'sudo ',
      ]) {
        if (toml.contains(pat)) {
          w.add(context.t('Suspicious pattern in TOML: {0}', args: [pat]));
        }
      }
      return w;
    }

    var warnings = warningsFor(ctrl.text);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(context.t('Edit profile TOML')),
          content: SizedBox(
            width: 640,
            height: 460,
            child: Column(
              children: [
                if (warnings.isNotEmpty)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Theme.of(ctx).colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final w in warnings)
                          Row(
                            children: [
                              const Icon(Icons.warning_amber, size: 14),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  w,
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                Expanded(
                  child: TextField(
                    controller: ctrl,
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    onChanged: (_) =>
                        setDlg(() => warnings = warningsFor(ctrl.text)),
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      helperText: context.t(
                        'Full quickprovision schema — fields without a form '
                        'control (provision.files, provision.commands…) go here',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            const DialogCancelButton(result: false),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(context.t('Use this TOML')),
            ),
          ],
        ),
      ),
    );
    final text = ctrl.text;
    ctrl.dispose();
    if (saved == true && mounted) {
      ref.read(automationControllerProvider.notifier).setRawToml(text);
    }
  }

  /// Export the effective TOML (hand-edited wins over the generated
  /// document, exactly what the run would load) to a user-picked file.
  Future<void> _exportToml() async {
    final ui = ref.read(automationControllerProvider);
    final toml = ui.rawToml ?? _buildProfile().toToml();
    final Uri? uri;
    try {
      uri = await FilePicker.saveFile(
        dialogTitle: context.t('Export profile TOML'),
        fileName: '${_buildProfile().slug}.toml',
        bytes: utf8.encode(toml),
      );
    } catch (_) {
      return;
    }
    if (uri == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.t('Profile saved to {0}', args: [uri.toFilePath()]),
        ),
      ),
    );
  }

  /// Import a profile TOML — the file's content becomes the source
  /// of truth exactly like a hand edit (the modified-TOML chip and
  /// Regenerate still apply). When edits are already in flight the
  /// user confirms before they are replaced.
  Future<void> _importToml() async {
    final ui = ref.read(automationControllerProvider);
    if (ui.rawTomlModified) {
      final ok = await showConfirmDialog(
        context,
        title: context.t('Replace TOML edits?'),
        message: context.t(
          'Importing a file overwrites the TOML you edited by hand.',
        ),
        confirmLabel: context.t('Import'),
      );
      if (!ok || !mounted) return;
    }
    final List<PlatformFile> picked;
    try {
      picked = await FilePicker.pickFiles(
        dialogTitle: context.t('Import profile TOML'),
        type: FileType.custom,
        allowedExtensions: ['toml'],
      );
    } catch (_) {
      return;
    }
    final file = picked.firstOrNull;
    if (file == null || !mounted) return;
    final int size;
    try {
      size = await file.xFile.length();
    } catch (_) {
      return;
    }
    if (!mounted) return;
    if (!profileSizeOk(size)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.t('Profile files must be 1 MB or smaller')),
        ),
      );
      return;
    }
    List<int>? bytes;
    try {
      // asyncfile:deliberate — XFile (file_picker) exposes only async
      // reads, and the picker platform channel already makes this
      // flow undrivable in widget tests regardless of IO style.
      bytes = await file.readAsBytes();
    } on FileSystemException {
      bytes = null;
    }
    if (bytes == null || !mounted) return;
    ref
        .read(automationControllerProvider.notifier)
        .setRawToml(decodeUtf8Lenient(bytes));
  }
}

/// Picked files are user-controlled — a multi-GB selection would OOM
/// `readAsBytes`, so size is checked before the read. TOML profiles
/// are KB-scale; 1 MB is generous headroom.
bool profileSizeOk(int bytes) => bytes >= 0 && bytes <= 1024 * 1024;

/// UTF-8 decode for imported files — the picker's extension filter
/// only checks the name, so a binary renamed to `.toml` must not
/// throw FormatException inside the handler. Malformed sequences
/// become U+FFFD and the TOML editor's own validation reports the
/// file as invalid, which is honest feedback instead of a crash.
String decodeUtf8Lenient(List<int> bytes) =>
    utf8.decode(bytes, allowMalformed: true);

/// Masks TOML assignments whose key looks secret-bearing — the
/// regenerate-diff and its "Copy diff" button must never leak a
/// literal password. TOML basic strings (`"..."`, escapes honoured)
/// and literal strings (`'...'`) are both covered; multi-line `"""`
/// values are masked best-effort per line.
String maskTomlSecretLine(String line) {
  // TOML string forms: basic "..." (backslash escapes honoured),
  // literal '...' (no escapes), and their """ / ''' multi-line
  // variants. Triple-quoted arms come first so `"""x"""` is not
  // partially eaten by the basic-string arm; a `"` preceded by `\`
  // never terminates the basic string.
  final secretRe = RegExp(
    r'(password|passwd|secret|token|api[_-]?key)\s*=\s*('
    r'"""[\s\S]*?"""|'
    r"'''[\s\S]*?'''|"
    r'"(?:[^"\\]|\\.)*"|'
    "'[^']*'"
    ')',
    caseSensitive: false,
  );
  return line.replaceAllMapped(secretRe, (m) => '${m[1]} = "«redacted»"');
}
