import 'package:flutter/material.dart';
import 'package:quickgui/shared/components/atoms/destructive_button.dart';
import 'package:quickgui/shared/components/atoms/dialog_cancel_button.dart';

/// Yes/no confirmation dialog: localized title + plain-text body +
/// Cancel/[confirmLabel] actions. Returns true only when the user
/// explicitly confirms; cancel, dismiss and barrier-tap all yield
/// false, so callers can `if (!await showConfirmDialog(...)) return;`
/// without null checks.
///
/// [destructive] tints the confirm button with the theme error colour
/// — use it for delete/overwrite/reset-class actions so the danger
/// affordance is consistent instead of each dialog inventing its own.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String? cancelLabel,
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        DialogCancelButton(result: false, label: cancelLabel),
        if (destructive)
          DestructiveButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            label: confirmLabel,
          )
        else
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirmLabel),
          ),
      ],
    ),
  );
  return result ?? false;
}
