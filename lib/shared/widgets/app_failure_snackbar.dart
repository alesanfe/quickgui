import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/core/errors/app_failure_presenter.dart';
import 'package:quickgui/shared/widgets/app_failure_view.dart';

/// Shows a localized, actionable error for any thrown [error] instead
/// of interpolating the raw exception into a [Text].
///
/// The snackbar carries the user-facing message; a "Details" action
/// opens [AppFailureView] with the technical section when the failure
/// has one. Pass [onRetry] when the failure is retryable and a retry
/// is meaningful in this context — it also marks the failure
/// retryable so [AppFailureView] offers the action.
void showAppFailureSnackBar(
  BuildContext context,
  Object error, {
  VoidCallback? onRetry,
  String? vm,
  String? operation,
}) {
  final failure = appFailurePresenter.present(
    error,
    localize: FailureLocalizer((key, {args}) => context.t(key, args: args)),
    vm: vm,
    operation: operation,
    retryable: onRetry != null ? true : null,
  );
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(failure.userMessage),
      action: failure.technical != null
          ? SnackBarAction(
              label: MaterialLocalizations.of(context).moreButtonTooltip,
              onPressed: () =>
                  showAppFailureDialog(context, failure, onRetry: onRetry),
            )
          : null,
    ),
  );
}

/// Full error surface for dialogs — what happened, what was affected,
/// partial changes, suggestion and expandable technical detail.
void showAppFailureDialog(
  BuildContext context,
  AppFailure failure, {
  VoidCallback? onRetry,
}) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(failure.userMessage),
      content: SingleChildScrollView(
        child: AppFailureView(failure: failure, onRetry: onRetry),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(MaterialLocalizations.of(ctx).okButtonLabel),
        ),
      ],
    ),
  );
}
