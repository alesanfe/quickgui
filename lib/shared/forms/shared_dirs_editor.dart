import 'dart:io';

import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

import 'row_list_editor.dart';

/// Paired editor for quickemu's `share_dirs` + `share_tags`
/// (QGUI-SHARE-102): each row binds one host directory to its guest
/// mount tag instead of two space-separated lists that must match in
/// order — the most error-prone part of the virtiofs setup.
///
/// Both controllers keep the upstream space-separated serialisation,
/// so saved .conf files are unchanged.
class SharedDirsEditor extends StatelessWidget {
  const SharedDirsEditor({
    required this.dirsController,
    required this.tagsController,
    this.label,
    this.helper,
    super.key,
  });

  final TextEditingController dirsController;
  final TextEditingController tagsController;
  final String? label;
  final String? helper;

  /// Zips the two space-separated lists into (dir, tag) rows — a
  /// missing trailing tag is a recoverable input error, not a crash.
  static List<(String, String)> parse(String dirs, String tags) {
    final d = dirs.trim().isEmpty
        ? const <String>[]
        : dirs.trim().split(RegExp(r'\s+'));
    final t = tags.trim().isEmpty
        ? const <String>[]
        : tags.trim().split(RegExp(r'\s+'));
    return [
      for (var i = 0; i < d.length; i++) (d[i], i < t.length ? t[i] : ''),
    ];
  }

  @override
  Widget build(BuildContext context) => RowListEditor(
    label: label,
    helper: helper,
    columns: [
      RowFieldSpec(
        context.t('Host directory'),
        flex: 3,
        browseForDirectory: true,
      ),
      RowFieldSpec(
        context.t('Mount tag'),
        hint: context.t('e.g. shared'),
        flex: 2,
      ),
    ],
    separators: const [SizedBox(width: 4)],
    initialRows: [
      for (final (d, t) in parse(dirsController.text, tagsController.text))
        [d, t],
    ],
    onSync: (rows) {
      final filled = rows.where((r) => r[0].trim().isNotEmpty);
      dirsController.text = filled.map((r) => r[0].trim()).join(' ');
      tagsController.text = filled.map((r) => r[1].trim()).join(' ');
    },
    // Missing directories and missing tags are both launch-time
    // failures today.
    validate: (context, rows) {
      for (final r in rows) {
        final dir = r[0].trim();
        if (dir.isEmpty) continue;
        if (r[1].trim().isEmpty) {
          return context.t('Every shared directory needs a mount tag');
        }
        // share_dirs is space-separated upstream — a spaced path
        // serialises ambiguously (DirListEditor rejects the same).
        if (dir.contains(' ')) {
          return context.t('Directory paths cannot contain spaces');
        }
        if (!Directory(dir).existsSync()) {
          return context.t('The directory does not exist: {0}', args: [dir]);
        }
      }
      return null;
    },
    addLabel: context.t('Add shared directory'),
    removeTooltip: context.t('Remove share'),
  );
}
