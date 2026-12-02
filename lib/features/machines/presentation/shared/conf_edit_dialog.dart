import 'dart:io';

import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/shared/widgets/scroll_dialog.dart';

import '../../domain/vm_config_value.dart';

import 'package:quickgui/shared/components/atoms/dialog_cancel_button.dart';
import 'package:quickgui/shared/widgets/dispose_on_unmount.dart';

/// Edits one or more `key="value"` entries of a VM .conf file.
/// [title] names the purpose of the dialog (e.g. 'Resources') so the
/// user sees a semantic heading instead of the raw .conf filename.
///
/// [keys] maps conf keys to human labels; [options] optionally maps a
/// key to the list of allowed values, rendered as a dropdown that keeps
/// unknown current values selectable.
Future<void> showConfEditDialog(
  BuildContext context, {
  required String confPath,
  required String vmName,
  required Map<String, String> keys,
  required String title,
  Map<String, List<String>>? options,
}) async {
  final file = File(confPath);
  final List<String> lines;
  try {
    lines = file.existsSync() ? await file.readAsLines() : <String>[];
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
    return;
  }
  final controllers = <String, TextEditingController>{};
  for (final key in keys.keys) {
    final re = RegExp('^${RegExp.escape(key)}="(.*)"');
    var current = '';
    for (final l in lines) {
      final m = re.firstMatch(l);
      if (m != null) current = m.group(1)!;
    }
    controllers[key] = TextEditingController(text: decodeVmValue(current));
  }
  if (!context.mounted) return;
  final result = await QDialog.show<bool>(
    context,
    title: '$title — $vmName',
    child: DisposeOnUnmount(
      onDispose: [for (final c in controllers.values) c.dispose],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: keys.entries.map((e) {
          final opts = options?[e.key];
          final current = controllers[e.key]!.text;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: opts == null
                ? TextField(
                    controller: controllers[e.key],
                    autofocus: e.key == keys.entries.first.key,
                    decoration: InputDecoration(labelText: e.value),
                  )
                : DropdownButtonFormField<String>(
                    autofocus: e.key == keys.entries.first.key,
                    // Keep the current value as an extra item when it
                    // is not one of the known options — picking
                    // opts.first would silently rewrite the .conf on OK.
                    initialValue: current.isEmpty ? null : current,
                    decoration: InputDecoration(labelText: e.value),
                    items: {...opts, if (current.isNotEmpty) current}
                        .map((o) => DropdownMenuItem(value: o, child: Text(o)))
                        .toList(),
                    onChanged: (v) => controllers[e.key]!.text = v ?? '',
                  ),
          );
        }).toList(),
      ),
    ),
    actions: [
      const DialogCancelButton(result: false),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(true),
        child: Text(context.t('Save')),
      ),
    ],
  );
  if (result != true) return;
  for (final key in keys.keys) {
    final value = encodeVmValue(controllers[key]!.text);
    final re = RegExp('^${RegExp.escape(key)}="');
    var replaced = false;
    for (var i = 0; i < lines.length; i++) {
      if (re.hasMatch(lines[i])) {
        lines[i] = '$key="$value"';
        replaced = true;
        break;
      }
    }
    if (!replaced) lines.add('$key="$value"');
  }
  try {
    await file.writeAsString('${lines.join('\n')}\n');
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }
}
