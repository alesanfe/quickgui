import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/core/errors/app_failure_presenter.dart';
import 'package:quickgui/core/errors/failure.dart';

void main() {
  const presenter = AppFailurePresenter();

  group('AppFailurePresenter', () {
    test('passes a stamped AppFailure through as the same instance', () {
      final f = AppFailure(
        AppFailureKind.timeout,
        'BACKEND_TIMEOUT',
        'Timed out.',
        retryable: true,
        timestamp: DateTime.utc(2026, 1, 2, 3, 4, 5),
      );
      expect(presenter.present(f), same(f));
    });

    test('maps Failure to typed AppFailure with derived code', () {
      final f = presenter.present(
        const Failure('backend.unavailable', 'Backend not found'),
      );
      expect(f.code, 'BACKEND_UNAVAILABLE');
      expect(f.userMessage, 'Backend not found');
      expect(f.kind, AppFailureKind.internal);
    });

    test('maps ProcessException to processGone with retry', () {
      final f = presenter.present(
        const ProcessException('quickemu', [], 'not found', 2),
      );
      expect(f.kind, AppFailureKind.processGone);
      expect(f.code, 'PROCESS_SPAWN_FAILED');
      expect(f.retryable, isTrue);
      expect(f.technical, contains('quickemu'));
    });

    test('maps SocketException to connection', () {
      final f = presenter.present(const SocketException('no route to host'));
      expect(f.kind, AppFailureKind.connection);
      expect(f.code, 'NETWORK_UNREACHABLE');
      expect(f.retryable, isTrue);
    });

    test('maps TimeoutException to timeout', () {
      final f = presenter.present(
        TimeoutException('slow', const Duration(seconds: 3)),
      );
      expect(f.kind, AppFailureKind.timeout);
      expect(f.code, 'OPERATION_TIMEOUT');
    });

    test('maps FileSystemException to fileWrite', () {
      final f = presenter.present(
        const FileSystemException('denied', '/x/y.conf'),
      );
      expect(f.kind, AppFailureKind.fileWrite);
      expect(f.code, 'FILE_ACCESS_FAILED');
      expect(f.technical, contains('/x/y.conf'));
    });

    test('maps FormatException to validation', () {
      final f = presenter.present(const FormatException('bad json'));
      expect(f.kind, AppFailureKind.validation);
      expect(f.code, 'INVALID_DATA');
      expect(f.retryable, isFalse);
    });

    test('maps StateError to internal', () {
      final f = presenter.present(StateError('bad state'));
      expect(f.kind, AppFailureKind.internal);
      expect(f.code, 'INVALID_STATE');
    });

    test('unknown errors degrade to UNEXPECTED_ERROR, not raw text', () {
      final f = presenter.present(Exception('weird backend blob /secret/path'));
      expect(f.code, 'UNEXPECTED_ERROR');
      expect(f.kind, AppFailureKind.internal);
      expect(f.userMessage, isNot(contains('/secret/path')));
      expect(f.technical, contains('weird backend blob'));
      expect(f.retryable, isFalse);
    });

    test('localizer produces translated user messages', () {
      final f = presenter.present(
        const SocketException('down'),
        localize: FailureLocalizer((key, {args}) => 'ES:$key'),
      );
      expect(f.userMessage, 'ES:The network is unreachable.');
      expect(f.suggestion, 'ES:Check your connection and try again.');
    });

    test('vm/operation annotations propagate', () {
      final f = presenter.present(
        Exception('x'),
        vm: 'debian-12',
        operation: 'start',
      );
      expect(f.vm, 'debian-12');
      expect(f.operation, 'start');
    });

    test('transient Failure codes default retryable', () {
      final f = presenter.present(
        const Failure('backend.timeout', 'timed out'),
      );
      expect(f.retryable, isTrue);
    });

    test('toReportLine carries code and never stack', () {
      final f = presenter.present(Exception('boom'));
      final line = f.toReportLine();
      expect(line, contains('code=UNEXPECTED_ERROR'));
      expect(line, isNot(contains('StackTrace')));
    });

    test('presentation stamps the failure time (QGUI-P0-035)', () {
      final before = DateTime.now().toUtc();
      final f = presenter.present(Exception('boom'));
      final after = DateTime.now().toUtc();
      expect(f.timestamp, isNotNull);
      expect(
        f.timestamp!.isBefore(before) || f.timestamp!.isAfter(after),
        isFalse,
        reason:
            'the stamp is the moment the error surfaced — the '
            'diagnostically meaningful time a report can be anchored to',
      );
      // And the report line carries it — an exported diagnostic
      // without a time anchor is nearly useless in triage.
      expect(f.toReportLine(), contains('at='));
    });

    test('a pre-stamped failure keeps its original timestamp', () {
      const original = AppFailure(AppFailureKind.internal, 'X', 'x');
      final stamped = original.stamped(DateTime.utc(2026, 1, 2, 3, 4, 5));
      final f = presenter.present(stamped);
      expect(
        f.timestamp,
        DateTime.utc(2026, 1, 2, 3, 4, 5),
        reason:
            'an existing stamp is evidence — never overwritten by '
            'a later presentation pass',
      );
    });
  });
}
