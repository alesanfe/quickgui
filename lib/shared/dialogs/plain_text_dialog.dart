import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/shared/components/atoms/dialog_cancel_button.dart';
import 'package:quickgui/shared/widgets/dispose_on_unmount.dart';

/// Single free-text field dialog for values that need no validation
/// (notes, descriptions, tags, capacities the backend re-checks).
/// Returns the trimmed text, or null when cancelled.
///
/// For inputs with real validation rules use `showValidatedTextDialog`
/// instead — it disables confirm until the Formz input is valid.
Future<String?> showPlainTextDialog(
  BuildContext context, {
  required String title,
  String? label,
  String? hint,
  String? helper,
  String initialValue = '',
  int maxLines = 1,
  TextInputType? keyboardType,
  String? confirmLabel,
  bool outlined = false,
}) {
  final controller = TextEditingController(text: initialValue);
  return showDialog<String>(
    context: context,
    builder: (context) => DisposeOnUnmount(
      onDispose: [controller.dispose],
      child: AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: maxLines,
          keyboardType: keyboardType,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            helperText: helper,
            border: outlined ? const OutlineInputBorder() : null,
          ),
          onSubmitted: maxLines == 1
              ? (_) => Navigator.of(context).pop(controller.text.trim())
              : null,
        ),
        actions: [
          const DialogCancelButton(),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: Text(confirmLabel ?? context.t('Save')),
          ),
        ],
      ),
    ),
  );
}
