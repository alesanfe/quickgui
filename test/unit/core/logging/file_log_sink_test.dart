import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/logging/app_logging.dart';
import 'package:quickgui/core/logging/file_log_sink.dart';

AppLogRecord rec(String msg) => AppLogRecord(
  at: DateTime.utc(2025, 1, 1, 12),
  level: 'INFO',
  logger: 'test',
  message: msg,
);

void main() {
  late Directory dir;
  late File logFile;
  late FileLogSink sink;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('quickgui-logsink-');
    logFile = File('${dir.path}/quickgui.log');
    sink = FileLogSink(logFile);
  });

  tearDown(() async {
    await sink.close();
    dir.deleteSync(recursive: true);
  });

  test('writes each record as a JSON line', () async {
    sink.add(rec('first'));
    sink.add(rec('second'));
    await sink.close();

    final lines = logFile.readAsLinesSync();
    expect(lines, hasLength(2));
    final first = jsonDecode(lines[0]) as Map<String, dynamic>;
    expect(first['message'], 'first');
    expect(first['level'], 'INFO');
    expect(first['logger'], 'test');
    expect(first['at'], isNotEmpty);
  });

  test('creates parent directories lazily', () async {
    final nested = File('${dir.path}/a/b/c/quickgui.log');
    final s = FileLogSink(nested);
    s.add(rec('deep'));
    await s.close();
    expect(nested.existsSync(), isTrue);
    expect(nested.readAsLinesSync(), hasLength(1));
  });

  test('rotates to .1 once the file exceeds maxBytes', () async {
    final small = FileLogSink(logFile, maxBytes: 200);
    // Pad the file past the limit, then add a record to trigger rotate.
    logFile.writeAsStringSync('x' * 300);
    small.add(rec('after-rotate'));
    await small.close();

    expect(File('${logFile.path}.1').existsSync(), isTrue);
    expect(File('${logFile.path}.1').lengthSync(), greaterThan(0));
    // The active file now holds only the new record.
    final lines = logFile.readAsLinesSync();
    expect(lines, hasLength(1));
    expect((jsonDecode(lines[0]) as Map)['message'], 'after-rotate');
  });

  test('survives an unwritable path without throwing', () {
    // A path under a regular file cannot be created — add() must not throw.
    final blocker = File('${dir.path}/blocker')..writeAsStringSync('x');
    final bad = FileLogSink(File('${blocker.path}/sub/quickgui.log'));
    expect(() => bad.add(rec('nope')), returnsNormally);
    expect(() => bad.add(rec('still fine')), returnsNormally);
  });

  test('LogStore forwards records to the registered sink', () {
    final captured = <String>[];
    final prev = LogStore.sink;
    LogStore.sink = (r) => captured.add(r.message);
    try {
      LogStore.add(rec('via-store'));
      expect(captured, ['via-store']);
    } finally {
      LogStore.sink = prev;
    }
  });
}
