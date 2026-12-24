import 'dart:async';
import 'dart:io';

import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/core/errors/failure.dart';

/// Localizer injected by the presentation layer so this mapper stays
/// Flutter-free. Wraps `context.t`; msgids are passed as literals so
/// the i18n extractor sees them.
class FailureLocalizer {
  const FailureLocalizer(this._fn);

  /// Pass-through used when no localization is available (tests,
  /// non-UI layers): returns the msgid unchanged.
  const FailureLocalizer.identity() : _fn = _identity;

  static String _identity(String msgid, {List<Object>? args}) => msgid;

  final String Function(String msgid, {List<Object>? args}) _fn;

  String t(String msgid, {List<Object>? args}) => _fn(msgid, args: args);
}

/// Maps arbitrary thrown objects into typed [AppFailure]s so every
/// screen renders the same localized, actionable error surface instead
/// of interpolating `$e` into widget text.
///
/// Unknown errors degrade to a generic localized message; the raw
/// exception is preserved in [AppFailure.technical] for diagnostics
/// and never shown as the primary message.
class AppFailurePresenter {
  const AppFailurePresenter();

  /// Classify [error]. [operation]/[vm] annotate the failure for
  /// Activity and reports; [retryable] overrides the heuristic for
  /// callers that know a retry is safe.
  AppFailure present(
    Object error, {
    FailureLocalizer localize = const FailureLocalizer.identity(),
    String? vm,
    String? operation,
    bool? retryable,
  }) {
    var base = _classify(error, localize, retryable);
    // QGUI-P0-035 "error id, timestamp": the failure surface and
    // reports display when the error happened — presentation time is
    // that moment to within milliseconds, and construction sites are
    // const-unable to stamp it themselves. An already-stamped failure
    // passes through as the identical instance.
    if (base.timestamp == null) {
      base = base.stamped(DateTime.now().toUtc());
    }
    if (vm == null && operation == null) return base;
    return AppFailure(
      base.kind,
      base.code,
      base.userMessage,
      technical: base.technical,
      vm: vm ?? base.vm,
      operation: operation ?? base.operation,
      phase: base.phase,
      exitCode: base.exitCode,
      retryable: base.retryable,
      partialChanges: base.partialChanges,
      suggestion: base.suggestion,
      cause: base.cause,
      timestamp: base.timestamp,
    );
  }

  AppFailure _classify(Object error, FailureLocalizer l10n, bool? retryable) {
    if (error is AppFailure) return error;
    if (error is Failure) {
      return AppFailure(
        AppFailureKind.internal,
        error.code.toUpperCase().replaceAll('.', '_'),
        error.message,
        technical: error.detail,
        retryable: retryable ?? _looksTransient(error.code),
        suggestion: l10n.t('Check the details and try again.'),
        cause: error,
      );
    }

    return switch (error) {
      ProcessException() => AppFailure(
        AppFailureKind.processGone,
        'PROCESS_SPAWN_FAILED',
        l10n.t('A required program could not be started.'),
        technical: 'exe=${error.executable} code=${error.errorCode}',
        retryable: retryable ?? true,
        suggestion: l10n.t('Check that the tool is installed and try again.'),
        cause: error,
      ),
      SocketException() || HttpException() => AppFailure(
        AppFailureKind.connection,
        'NETWORK_UNREACHABLE',
        l10n.t('The network is unreachable.'),
        technical: '$error',
        retryable: retryable ?? true,
        suggestion: l10n.t('Check your connection and try again.'),
        cause: error,
      ),
      TimeoutException() => AppFailure(
        AppFailureKind.timeout,
        'OPERATION_TIMEOUT',
        l10n.t('The operation timed out.'),
        technical: '$error',
        retryable: retryable ?? true,
        suggestion: l10n.t('Try again — the backend may be busy.'),
        cause: error,
      ),
      FileSystemException() => AppFailure(
        AppFailureKind.fileWrite,
        'FILE_ACCESS_FAILED',
        l10n.t('A file could not be accessed.'),
        technical: 'path=${error.path} os=${error.osError}',
        retryable: retryable ?? true,
        suggestion: l10n.t('Check permissions and free space, then retry.'),
        cause: error,
      ),
      FormatException() => AppFailure(
        AppFailureKind.validation,
        'INVALID_DATA',
        l10n.t('The data received could not be parsed.'),
        technical: '$error',
        cause: error,
      ),
      StateError() => AppFailure(
        AppFailureKind.internal,
        'INVALID_STATE',
        l10n.t('The application is in an unexpected state.'),
        technical: '$error',
        cause: error,
      ),
      _ => AppFailure(
        AppFailureKind.internal,
        'UNEXPECTED_ERROR',
        l10n.t('Something went wrong.'),
        technical: '$error',
        retryable: retryable ?? false,
        cause: error,
      ),
    };
  }

  static bool _looksTransient(String code) =>
      code.contains('timeout') ||
      code.contains('unreachable') ||
      code.contains('unavailable') ||
      code.contains('busy');
}

/// Shared presenter instance — stateless.
const appFailurePresenter = AppFailurePresenter();
