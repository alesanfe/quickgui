import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

/// Host-path input with a native picker (QGUI-SHARE-001): an
/// editable path plus a Browse button, validated for existence so a
/// typo surfaces before saving instead of failing at launch.
/// [isDirectory] picks a directory (default); false picks a file.
class PathPickerField extends StatelessWidget {
  const PathPickerField({
    required this.controller,
    required this.label,
    this.helper,
    this.allowEmpty = true,
    this.isDirectory = true,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final String? helper;
  final bool allowEmpty;
  final bool isDirectory;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextFormField(
            controller: controller,
            decoration: InputDecoration(
              labelText: label,
              helperText: helper,
              helperMaxLines: 4,
              // An explicit placeholder beats a blank field — '(none)'
              // reads as "not configured" rather than "missing label".
              // The label floats permanently so the hint stays visible
              // while the field is empty and unfocused.
              hintText: allowEmpty ? context.t('(none)') : null,
              floatingLabelBehavior: allowEmpty
                  ? FloatingLabelBehavior.always
                  : FloatingLabelBehavior.auto,
              isDense: true,
              border: const OutlineInputBorder(),
            ),
            validator: (raw) {
              final v = (raw ?? '').trim();
              if (v.isEmpty) {
                return allowEmpty
                    ? null
                    : context.t(
                        isDirectory ? 'Pick a directory' : 'Pick a file',
                      );
              }
              final exists = isDirectory
                  ? Directory(v).existsSync()
                  : File(v).existsSync();
              if (!exists) {
                return context.t(
                  isDirectory
                      ? 'The directory does not exist'
                      : 'The file does not exist',
                );
              }
              return null;
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 8, top: 4),
          child: OutlinedButton.icon(
            icon: Icon(
              isDirectory ? Icons.folder_open : Icons.insert_drive_file,
              size: 18,
            ),
            label: Text(context.t('Browse')),
            onPressed: () async {
              if (isDirectory) {
                final dir = await FilePicker.getDirectoryPath(
                  dialogTitle: context.t('Pick a folder'),
                );
                if (!context.mounted) return;
                if (dir != null && dir.isNotEmpty) {
                  controller.text = dir;
                }
              } else {
                final picked = await FilePicker.pickFiles(
                  dialogTitle: context.t('Pick a file'),
                );
                if (!context.mounted) return;
                final file = picked.firstOrNull?.path;
                if (file != null && file.isNotEmpty) {
                  controller.text = file;
                }
              }
            },
          ),
        ),
      ],
    );
  }
}
