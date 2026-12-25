import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/serial_console.dart';
import 'package:quickgui/features/machines/presentation/details/vm_serial_console.dart';

import '../support/harness/test_app.dart';

/// Regression: the persisted serial.log must stay bounded — before the
/// trim, every chunk appended forever and the UI (which renders only
/// the tail) never showed the growth.
///
/// The cap is 2 MiB, so the tests pre-seed the log just under it and
/// push small payloads instead of streaming megabytes through the
/// socket. Socket wiring mirrors vm_serial_console_race_test: a real
/// pre-connected pair handed over through a gated IOOverrides — the
/// only deterministic shape under FakeAsync.
void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('qg_trim_');
    Directory('${dir.path}/.s').createSync();
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  const cap = 4 * 512 * 1024;

  File logFile() => File(serialLogPath(dir.path));

  void seedLog(int bytes) {
    // Sync IO: the async sink close is unawaited and the test
    // would read the file before the flush lands.
    final buf = StringBuffer();
    var written = 0;
    while (written < bytes) {
      final line = 'seed-line-${written.toString().padLeft(8, '0')}\n';
      buf.write(line);
      written += line.length;
    }
    logFile().writeAsStringSync(buf.toString(), flush: true);
  }

  Widget console() => testApp(
    home: Scaffold(
      body: VmSerialConsole(vmName: 'vm1', vmDir: dir.path),
    ),
  );

  testWidgets('an over-cap log is trimmed to its tail on open', (tester) async {
    seedLog(cap + 4096);
    expect(logFile().lengthSync(), greaterThan(cap));

    // No listener: the connect fails fast, but the trim is synchronous
    // inside _open before the first await.
    await tester.pumpWidget(console());
    await tester.pump();

    final len = logFile().lengthSync();
    expect(len, lessThanOrEqualTo(cap));
    expect(len, greaterThan(cap ~/ 2));
    final tail = logFile().readAsStringSync();
    expect(tail, contains('seed-line-'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('mid-session growth past the cap triggers a trim', (
    tester,
  ) async {
    seedLog(cap - 512);

    // Pre-connected real pair, exactly as the race harness.
    late ServerSocket server;
    late Socket accepted;
    late Socket client;
    await tester.runAsync(() async {
      server = await ServerSocket.bind(
        InternetAddress(
          '${dir.path}/.s/serial',
          type: InternetAddressType.unix,
        ),
        0,
      );
      server.listen((c) => accepted = c);
      client = await Socket.connect(
        InternetAddress(
          '${dir.path}/.s/serial',
          type: InternetAddressType.unix,
        ),
        0,
      );
      // Let the accept fire before handing out the pair.
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    final gate = Completer<void>()..complete();

    await IOOverrides.runZoned(
      () async {
        await tester.pumpWidget(console());
        await tester.pumpAndSettle();
      },
      socketConnect: (host, port, {sourceAddress, sourcePort = 0, timeout}) =>
          gate.future.then((_) => client),
    );
    expect(find.textContaining('Connected'), findsOneWidget);

    // Push enough to cross the cap; real IO needs the real loop.
    await tester.runAsync(() async {
      accepted.add(List.filled(2048, 0x41));
      accepted.add('tail-marker-line\n'.codeUnits);
      await accepted.flush();
      // Ingest + byte accounting + close/rewrite/reopen of the log.
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    // The IOSink pipeline and the unawaited trim land through the event
    // loop — settle before measuring the file.
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });

    final len = logFile().lengthSync();
    expect(
      len,
      lessThan(cap),
      reason: 'file must shrink back under the cap after the trim',
    );
    expect(
      logFile().readAsStringSync(),
      contains('tail-marker-line'),
      reason: 'the newest output survives the rewrite',
    );

    await tester.runAsync(() async {
      accepted.destroy();
      client.destroy();
      await server.close();
    });
    expect(tester.takeException(), isNull);
  });
}
