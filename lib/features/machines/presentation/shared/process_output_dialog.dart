import 'package:quickgui/features/machines/application/ports/proc.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/shared/widgets/labeled_icon.dart';

/// Maps well-known failure patterns in backend output to a short,
/// actionable hint shown under the raw command output.
String? actionableErrorHint(BuildContext context, String output) {
  final lower = output.toLowerCase();
  if (lower.contains('/dev/kvm') &&
      (lower.contains('permission denied') || lower.contains('denied'))) {
    return context.t(
      'KVM is not accessible. Add your user to the kvm group or check /dev/kvm permissions.',
    );
  }
  if (lower.contains('no space left')) {
    return context.t(
      'The disk is full. Free space in the working directory or move the VMs to a larger disk.',
    );
  }
  if (lower.contains('swtpm')) {
    return context.t(
      'swtpm is not installed. Windows guests need a TPM 2.0 emulator.',
    );
  }
  if (lower.contains('address already in use') ||
      lower.contains('port') && lower.contains('in use')) {
    return context.t(
      'A required port is already in use. Stop the conflicting VM or change the port forwards.',
    );
  }
  if (lower.contains('could not open') && lower.contains('.img')) {
    return context.t(
      'The disk image is missing or corrupted. Verify the image or download it again.',
    );
  }
  if (lower.contains('spice') && lower.contains('not found')) {
    return context.t(
      'The SPICE viewer was not found. Install spicy or pick another display viewer in Settings.',
    );
  }
  return null;
}

/// Shows the stdout/stderr of backend invocations: stderr renders in
/// the error colour so failures stand out from normal output, long
/// lines can be unwrapped for easier reading, and the whole output can
/// be copied in one tap. An actionable hint appears on top when the
/// output matches a known failure pattern.
void showProcessOutputDialog(BuildContext context, List<ProcResult> results) {
  final output = results
      .map((r) => '${r.stdout}${r.stderr}')
      .where((s) => s.trim().isNotEmpty)
      .join('\n')
      .trim();
  if (output.isEmpty) {
    return;
  }
  final hint = actionableErrorHint(context, output);
  final errorColor = Theme.of(context).colorScheme.error;
  // stderr keeps its own colour inside the shared selectable text, so
  // failures are visually distinct even when stdout surrounds them.
  final spans = <InlineSpan>[
    for (final r in results) ...[
      if (r.exitCode != 0)
        TextSpan(
          text: 'Exit code: ${r.exitCode}\n',
          style: TextStyle(color: errorColor, fontWeight: FontWeight.bold),
        ),
      if ('${r.stdout}'.trim().isNotEmpty) TextSpan(text: '${r.stdout}'),
      if ('${r.stderr}'.trim().isNotEmpty)
        TextSpan(
          text: '${r.stderr}',
          style: TextStyle(color: errorColor),
        ),
    ],
  ];
  var wrapLines = true;
  showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: Row(
          children: [
            Expanded(child: Text(context.t('Command output'))),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: context.t('Toggle line wrap'),
              icon: labeledIcon(
                Icon(
                  wrapLines ? Icons.wrap_text : Icons.format_align_left,
                  size: 20,
                ),
                context.t('Toggle line wrap'),
              ),
              onPressed: () => setDialogState(() => wrapLines = !wrapLines),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: context.t('Copy output'),
              icon: labeledIcon(
                const Icon(Icons.copy, size: 20),
                context.t('Copy output'),
              ),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: output));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(context.t('Output copied to clipboard')),
                    duration: const Duration(seconds: 2),
                  ),
                );
              },
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hint != null) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.lightbulb_outline,
                        size: 18,
                        color: Theme.of(context).colorScheme.tertiary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(hint)),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                if (wrapLines)
                  SelectableText.rich(
                    TextSpan(
                      children: spans,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                      ),
                    ),
                  )
                else
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SelectableText.rich(
                      TextSpan(
                        children: spans,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
              ],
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
  );
}
