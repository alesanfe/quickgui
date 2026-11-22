import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/shared/models/operation_state.dart';

class DownloadProgressBar extends StatelessWidget {
  const DownloadProgressBar({required this.state, super.key});

  final OperationState<Object?> state;

  @override
  Widget build(BuildContext context) {
    final progress = switch (state) {
      OperationSucceeded() => 1.0,
      OperationRunning(progress: final p?) => p,
      _ => null,
    };
    // Localized state label so screen readers announce progress instead
    // of silence; indeterminate progress announces "in progress".
    // `final p?` only matches a non-null progress — running-without-
    // progress falls through to the plain OperationRunning case.
    final semanticsLabel = switch (state) {
      OperationSucceeded() => context.t('Download complete'),
      OperationFailed() => context.t('Download failed'),
      OperationCancelled() => context.t('Download cancelled'),
      OperationRunning(progress: final p?) => context.t(
        'Downloading {0}%',
        args: ['${(p * 100).round()}'],
      ),
      OperationRunning() => context.t('Downloading'),
      _ => context.t('Download in progress'),
    };
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: SizedBox(
        width: 200,
        child: Semantics(
          label: semanticsLabel,
          child: LinearProgressIndicator(value: progress),
        ),
      ),
    );
  }
}
