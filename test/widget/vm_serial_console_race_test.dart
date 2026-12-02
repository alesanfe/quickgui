import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/presentation/details/vm_serial_console.dart';

import '../support/harness/test_app.dart';

/// Real unix socket pair, but the widget's `Socket.connect` is routed
/// through a completer-gated `IOOverrides` — the only deterministic way
/// to hold the connect "in flight" across a dispose. Real socket IO
/// only works inside `tester.runAsync` (widget tests run FakeAsync, so
/// the native `Socket.connect` future never resolves otherwise); the
/// gated override lets the widget connect under FakeAsync by handing it
/// an already-connected socket.
class _SerialHarness {
  _SerialHarness(this.dir);

  final Directory dir;
  late final ServerSocket server;
  late final Socket clientSocket;
  Socket? accepted;

  Future<void> start() async {
    server = await ServerSocket.bind(
      InternetAddress('${dir.path}/.s/serial', type: InternetAddressType.unix),
      0,
    );
    server.listen((c) => accepted = c); // hold the accepted end
    clientSocket = await Socket.connect(
      InternetAddress('${dir.path}/.s/serial', type: InternetAddressType.unix),
      0,
    );
  }

  Future<Socket> Function(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort,
    Duration? timeout,
  })
  gatedConnect(Completer<void> gate) =>
      (host, port, {sourceAddress, sourcePort = 0, timeout}) =>
          gate.future.then((_) => clientSocket);

  Future<void> hangUp() async {
    // A real hang-up comes from the peer: destroy the accepted end so
    // the widget's socket sees the stream end. close() on our own
    // listened socket completes WITHOUT delivering onDone to the
    // existing subscription — the widget would stay "connected".
    accepted?.destroy();
    await clientSocket.close();
    await server.close();
  }
}

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('qg_serial_');
    Directory('${dir.path}/.s').createSync();
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Widget console() => testApp(
    home: Scaffold(
      body: VmSerialConsole(vmName: 'vm1', vmDir: dir.path),
    ),
  );

  testWidgets('disposal while Socket.connect is in flight is silent', (
    tester,
  ) async {
    final h = _SerialHarness(dir);
    await tester.runAsync(h.start);
    final gate = Completer<void>();

    await IOOverrides.runZoned(() async {
      await tester.pumpWidget(console());
      // Dispose before the gated connect resolves.
      await tester.pumpWidget(const SizedBox());
      gate.complete();
      await tester.pump();
    }, socketConnect: h.gatedConnect(gate));
    await tester.runAsync(h.hangUp);
    expect(tester.takeException(), isNull);
  });

  testWidgets('server hang-up transitions to the offline banner', (
    tester,
  ) async {
    final h = _SerialHarness(dir);
    await tester.runAsync(h.start);
    final gate = Completer<void>()..complete();

    await IOOverrides.runZoned(() async {
      await tester.pumpWidget(console());
      await tester.pumpAndSettle();
    }, socketConnect: h.gatedConnect(gate));
    expect(find.textContaining('Connected'), findsOneWidget);

    await tester.runAsync(h.hangUp);
    await tester.pumpAndSettle();
    expect(find.textContaining('Offline'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hang-up after disposal is harmless', (tester) async {
    final h = _SerialHarness(dir);
    await tester.runAsync(h.start);
    final gate = Completer<void>()..complete();

    await IOOverrides.runZoned(() async {
      await tester.pumpWidget(console());
      await tester.pumpAndSettle();
    }, socketConnect: h.gatedConnect(gate));
    expect(find.textContaining('Connected'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(h.hangUp);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
