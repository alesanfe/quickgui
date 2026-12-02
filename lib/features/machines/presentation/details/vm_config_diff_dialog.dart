import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

/// Semantic diff of pending `.conf` edits before saving: added /
/// changed / removed `key="value"` pairs — far more readable than a
/// raw line diff. Pops itself; [onSave] runs after the pop so the
/// caller can persist.
class VmPendingChangesDialog extends StatelessWidget {
  const VmPendingChangesDialog({
    required this.before,
    required this.after,
    required this.onSave,
    super.key,
  });

  /// Parsed keys of the saved content.
  final Map<String, String> before;

  /// Parsed keys of the editor content.
  final Map<String, String> after;

  /// Invoked when the user chooses Save (dialog already popped).
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final removed = [
      for (final k in before.keys)
        if (!after.containsKey(k)) (k, before[k]!),
    ];
    final added = [
      for (final k in after.keys)
        if (!before.containsKey(k)) (k, after[k]!),
    ];
    final changed = [
      for (final k in after.keys)
        if (before.containsKey(k) && before[k] != after[k])
          (k, before[k]!, after[k]!),
    ];
    final scheme = Theme.of(context).colorScheme;
    const mono = TextStyle(fontFamily: 'monospace', fontSize: 12.5);
    Widget section(String label, List<Widget> rows) => rows.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 4),
                ...rows,
              ],
            ),
          );
    return AlertDialog(
      title: Text(context.t('Pending changes')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (removed.isEmpty && added.isEmpty && changed.isEmpty)
              Text(context.t('No key changes — only comments or whitespace.')),
            section(context.t('Added'), [
              for (final (k, v) in added)
                Text('+ $k=$v', style: mono.copyWith(color: scheme.primary)),
            ]),
            section(context.t('Changed'), [
              for (final (k, oldV, newV) in changed)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '− $k=$oldV',
                      style: mono.copyWith(color: scheme.error),
                    ),
                    Text(
                      '+ $k=$newV',
                      style: mono.copyWith(color: scheme.primary),
                    ),
                  ],
                ),
            ]),
            section(context.t('Removed'), [
              for (final (k, v) in removed)
                Text('− $k=$v', style: mono.copyWith(color: scheme.error)),
            ]),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.t('Close')),
        ),
        FilledButton(
          onPressed: () {
            Navigator.of(context).pop();
            onSave();
          },
          child: Text(context.t('Save')),
        ),
      ],
    );
  }
}
