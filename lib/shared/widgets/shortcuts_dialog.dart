import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

/// Keyboard-shortcuts reference (WCAG 2.2 operable): every accelerator in
/// the app is discoverable here from Settings and the F1 key.
class ShortcutsDialog extends StatelessWidget {
  const ShortcutsDialog({super.key});

  static Future<void> show(BuildContext context) => showDialog<void>(
    context: context,
    builder: (_) => const ShortcutsDialog(),
  );

  @override
  Widget build(BuildContext context) {
    final entries = <(String, String)>[
      (context.t('Ctrl+1…7'), context.t('Switch between the seven sections')),
      (context.t('Ctrl+F'), context.t('Filter the machines list')),
      (context.t('Ctrl+N'), context.t('Create a new virtual machine')),
      (context.t('Ctrl+R'), context.t('Refresh the machines list')),
      (context.t('Esc'), context.t('Cancel multi-select / close dialogs')),
      (context.t('F1'), context.t('Open this shortcuts reference')),
    ];
    // ACC-02: console keys are forwarded to the guest while grabbed,
    // so they must be discoverable here too.
    final consoleEntries = <(String, String)>[
      (context.t('F11'), context.t('Toggle console fullscreen')),
      (
        context.t('Ctrl+Alt+G'),
        context.t('Release keyboard input from the guest'),
      ),
      (
        context.t('Esc'),
        context.t('Exit fullscreen when the keyboard is not grabbed'),
      ),
    ];
    return AlertDialog(
      title: Text(context.t('Keyboard shortcuts')),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (keys, action) in entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 110,
                        child: Chip(
                          label: Text(
                            keys,
                            style: const TextStyle(fontFamily: 'monospace'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Text(action)),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                context.t('Console'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              for (final (keys, action) in consoleEntries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 110,
                        child: Chip(
                          label: Text(
                            keys,
                            style: const TextStyle(fontFamily: 'monospace'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Text(action)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.t('Close')),
        ),
      ],
    );
  }
}
