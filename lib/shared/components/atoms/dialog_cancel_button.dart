import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

/// Standard dialog Cancel button — pops the enclosing route with
/// [result]. Keeps the dismiss affordance identical across dialogs.
class DialogCancelButton extends StatelessWidget {
  const DialogCancelButton({this.result, this.label, super.key});

  final Object? result;

  /// Override for dialogs where "Cancel" would mislead (e.g. "Skip").
  final String? label;

  @override
  Widget build(BuildContext context) => TextButton(
    // maybePop, not pop: an imperative Navigator.pop bypasses
    // PopScope.canPop entirely, so a guarded route (unsaved-changes
    // prompts) would never see the dismiss attempt. maybePop
    // consults popDisposition — identical behaviour on unguarded
    // routes, intercepted on guarded ones.
    onPressed: () => Navigator.of(context).maybePop(result),
    child: Text(label ?? context.t('Cancel')),
  );
}
