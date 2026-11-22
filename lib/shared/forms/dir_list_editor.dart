import 'dart:io';

import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

import 'row_list_editor.dart';

/// Editor for a space-separated directory list (`share_in_dirs`): one
/// validated row per path with Browse, instead of a single text field
/// where a space inside a path silently splits it into two entries.
///
/// [controller] keeps the upstream space-separated serialisation.
class DirListEditor extends StatelessWidget {
  const DirListEditor({
    required this.controller,
    this.label,
    this.helper,
    super.key,
  });

  final TextEditingController controller;
  final String? label;
  final String? helper;

  @override
  Widget build(BuildContext context) => RowListEditor(
    label: label,
    helper: helper,
    columns: [RowFieldSpec(context.t('Directory'), browseForDirectory: true)],
    initialRows: [
      for (final d
          in controller.text.trim().isEmpty
              ? const <String>[]
              : controller.text.trim().split(RegExp(r'\s+')))
        [d],
    ],
    onSync: (rows) => controller.text = rows
        .map((r) => r[0].trim())
        .where((d) => d.isNotEmpty)
        .join(' '),
    validate: (context, rows) {
      for (final r in rows) {
        final dir = r[0].trim();
        if (dir.isEmpty) continue;
        if (dir.contains(' ')) {
          return context.t('Directory paths cannot contain spaces');
        }
        // One stat covers existence + writability (validators run per
        // keystroke — keep them cheap).
        final FileStat stat;
        try {
          stat = Directory(dir).statSync();
        } on FileSystemException {
          return context.t('The directory does not exist: {0}', args: [dir]);
        }
        // An inbox the guest cannot write into fails the same way —
        // POSIX owner-write bit is the cheap signal (VISTA-037).
        if ((stat.mode & 0x80) == 0) {
          return context.t('The directory is not writable: {0}', args: [dir]);
        }
      }
      return null;
    },
    addLabel: context.t('Add directory'),
    removeTooltip: context.t('Remove directory'),
  );
}
