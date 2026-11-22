import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

import 'row_list_editor.dart';

/// Structured editor for `host:guest` port forwards (QGUI-DEV-001):
/// each rule is a validated row of two numeric fields instead of a
/// comma-separated string the user must remember. The [controller]
/// still stores the quickemu `host:guest, host:guest` text so the
/// conf serialisation is unchanged.
class PortForwardEditor extends StatelessWidget {
  const PortForwardEditor({
    required this.controller,
    required this.label,
    this.helper,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final String? helper;

  /// Parses `2222:22, 8080:80` into editable pairs.
  static List<(String, String)> parse(String raw) => [
    for (final part in raw.split(','))
      if (part.trim().isNotEmpty)
        switch (part.trim().split(':')) {
          [final h, final g] => (h.trim(), g.trim()),
          // Unrecognised fragment: keep it verbatim in the host slot
          // so the editor never silently drops data.
          _ => (part.trim(), ''),
        },
  ];

  static String serialise(List<(String, String)> rows) => rows
      .where((r) => r.$1.trim().isNotEmpty || r.$2.trim().isNotEmpty)
      .map((r) => '${r.$1.trim()}:${r.$2.trim()}')
      .join(', ');

  static bool _validPort(String v) {
    final n = int.tryParse(v.trim());
    return n != null && n >= 1 && n <= 65535;
  }

  @override
  Widget build(BuildContext context) => RowListEditor(
    label: label,
    helper: helper,
    columns: [
      RowFieldSpec(context.t('Host port'), keyboardType: TextInputType.number),
      RowFieldSpec(context.t('Guest port'), keyboardType: TextInputType.number),
    ],
    separators: const [
      Padding(
        padding: EdgeInsets.symmetric(horizontal: 8),
        child: Icon(Icons.arrow_forward, size: 18),
      ),
    ],
    initialRows: [
      for (final (h, g) in parse(controller.text)) [h, g],
    ],
    onSync: (rows) =>
        controller.text = serialise([for (final r in rows) (r[0], r[1])]),
    validate: (context, rows) {
      final seen = <String>{};
      for (final r in rows) {
        if (r[0].trim().isEmpty && r[1].trim().isEmpty) continue;
        if (!_validPort(r[0]) || !_validPort(r[1])) {
          return context.t(
            'Use port pairs from 1 to 65535, for example 8080:80',
          );
        }
        final key = r[0].trim();
        if (!seen.add(key)) {
          return context.t('Duplicate host port {0}', args: [key]);
        }
      }
      return null;
    },
    addLabel: context.t('Add port forward'),
    removeTooltip: context.t('Remove rule'),
  );
}
