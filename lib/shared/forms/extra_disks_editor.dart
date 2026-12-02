import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

import 'row_list_editor.dart';

/// STO-01: structured editor for `extra_disks` — each row is an image
/// path with an optional format suffix (`disk.qcow2:raw`). Serialised
/// comma-separated so the `_arrayKeys` conf write produces
/// `extra_disks=("a.qcow2" "b.raw:raw")`.
class ExtraDisksEditor extends StatelessWidget {
  const ExtraDisksEditor({
    required this.controller,
    required this.label,
    this.helper,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final String? helper;

  static const formats = {'', 'qcow2', 'raw', 'vmdk', 'vdi', 'vhdx', 'img'};

  /// `a.qcow2, b.raw:raw` → rows of [path, format]. Entries also split
  /// on whitespace: hand-written confs use the backend's space form.
  /// The format suffix splits at the LAST ':' (matching the launcher)
  /// so host paths with drive letters (`C:\img.qcow2`) survive intact.
  static List<List<String>> parseRows(String raw) => [
    for (final part in raw.split(RegExp(r'[\s,]+')))
      if (part.trim().isNotEmpty)
        () {
          final p = part.trim();
          final j = p.lastIndexOf(':');
          if (j > 0 && formats.contains(p.substring(j + 1).toLowerCase())) {
            return [p.substring(0, j).trim(), p.substring(j + 1).trim()];
          }
          return [p, ''];
        }(),
  ];

  static String serialise(List<List<String>> rows) => rows
      .where((r) => r[0].trim().isNotEmpty)
      .map(
        (r) =>
            r[1].trim().isEmpty ? r[0].trim() : '${r[0].trim()}:${r[1].trim()}',
      )
      .join(', ');

  @override
  Widget build(BuildContext context) => RowListEditor(
    label: label,
    helper: helper,
    columns: [
      RowFieldSpec(context.t('Disk image path'), hint: 'data2.qcow2', flex: 3),
      RowFieldSpec(context.t('Format'), hint: 'qcow2'),
    ],
    initialRows: parseRows(controller.text),
    onSync: (rows) => controller.text = serialise(rows),
    validate: (context, rows) {
      for (final r in rows) {
        if (r[0].trim().isEmpty && r[1].trim().isEmpty) continue;
        if (r[0].trim().isEmpty) {
          return context.t('Every disk needs an image path');
        }
        if (!formats.contains(r[1].trim().toLowerCase())) {
          return context.t('Format must be qcow2, raw, vmdk, vdi, vhdx or img');
        }
      }
      return null;
    },
    addLabel: context.t('Add disk image'),
    removeTooltip: context.t('Remove disk'),
  );
}
