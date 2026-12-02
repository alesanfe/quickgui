import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/shared/widgets/dispose_on_unmount.dart';

/// PIN prompt used by the per-VM lock (SEC-04). Returns the entered PIN,
/// or null on cancel. With [confirm] a second field must match. With
/// [verify], the PIN is checked inside the dialog: a rejected PIN keeps
/// the dialog open with the error under the field and focus stays put
/// (ACC-02 surface #8), instead of closing and reporting via snackbar.
Future<String?> showPinDialog({
  required BuildContext context,
  required String title,
  bool confirm = false,
  String? Function(String pin)? verify,
}) {
  final pin = TextEditingController();
  final pin2 = TextEditingController();
  final form = GlobalKey<FormState>();
  final error = ValueNotifier<String?>(null);
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => DisposeOnUnmount(
      onDispose: [pin.dispose, pin2.dispose, error.dispose],
      child: AlertDialog(
        title: Text(title),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: pin,
                obscureText: true,
                autofocus: true,
                decoration: InputDecoration(labelText: dialogContext.t('PIN')),
                validator: (v) => (v ?? '').length < 4
                    ? dialogContext.t('At least 4 characters')
                    : null,
                onChanged: (_) => error.value = null,
              ),
              ValueListenableBuilder<String?>(
                valueListenable: error,
                builder: (context, errorText, _) => errorText == null
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          errorText,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
              ),
              if (confirm)
                TextFormField(
                  controller: pin2,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: dialogContext.t('Confirm PIN'),
                  ),
                  validator: (v) => v != pin.text
                      ? dialogContext.t('PINs do not match')
                      : null,
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(dialogContext.t('Cancel')),
          ),
          FilledButton(
            onPressed: () {
              if (!form.currentState!.validate()) return;
              final failure = verify?.call(pin.text);
              if (failure != null) {
                error.value = failure;
                return;
              }
              Navigator.pop(dialogContext, pin.text);
            },
            child: Text(dialogContext.t('OK')),
          ),
        ],
      ),
    ),
  );
}
