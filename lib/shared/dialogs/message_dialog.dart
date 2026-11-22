import 'package:flutter/material.dart';

/// Single-message notice dialog: localized title + plain-text body +
/// one dismiss button. Replaces the hand-rolled
/// `AlertDialog(title: Text(t), content: Text(msg), actions: [OK])`
/// blocks scattered across features — use `QDialog` instead when the
/// body is taller than a paragraph or carries controls.
///
/// The button label defaults to the platform "OK"; pass [buttonLabel]
/// for notices that read better as "Close"/"Got it".
Future<void> showMessageDialog(
  BuildContext context, {
  required String title,
  required String message,
  String? buttonLabel,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(
            buttonLabel ?? MaterialLocalizations.of(ctx).okButtonLabel,
          ),
        ),
      ],
    ),
  );
}
