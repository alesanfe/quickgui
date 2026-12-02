import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

/// Copies [text] to the clipboard and confirms with a snackbar.
/// [message] overrides the default 'Copied' confirmation.
Future<void> copyTextToClipboard(
  BuildContext context,
  String text, {
  String? message,
}) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
  } catch (_) {
    // Clipboard plugin absent (tests, headless) — callers fire this
    // unawaited, so a platform failure must not escape the zone.
    return;
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message ?? context.t('Copied'))));
}

/// Compact ActionChip that copies [value] to the clipboard and shows a
/// "Copied" snackbar — used for ports, paths and ids the user may need
/// in a terminal.
class CopyChip extends StatelessWidget {
  const CopyChip(this.label, this.value, {super.key});

  /// Chip caption prefix (`SPICE`, `SSH`…) — rendered as `label :value`.
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => ActionChip(
    visualDensity: VisualDensity.compact,
    avatar: const Icon(Icons.copy, size: 13),
    label: Text('$label :$value', style: const TextStyle(fontSize: 12)),
    tooltip: context.t('Copy {0} port', args: [label]),
    onPressed: () => copyTextToClipboard(context, value),
  );
}
