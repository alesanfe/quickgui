import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/machines/presentation/details/vm_console_page.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_rfb_server.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

/// Guest auto-resize (DISP-04) tests: the viewport→guest `xrandr`
/// pipeline debounces layout changes and must never drop a request
/// just because a previous exec is still in flight.
void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late Directory vmDir;
  late FakeRfbServer rfb;

  setUp(() async {
    vmDir = await Directory.systemTemp.createTemp('qg-autoresize-test');
    rfb = FakeRfbServer(width: 64, height: 64);
    await rfb.start();
    await Directory('${vmDir.path}/x').create();
    File('${vmDir.path}/x.conf').writeAsStringSync('name="x"\n');
    File('${vmDir.path}/x/x.ports')
        .writeAsStringSync('vnc,${rfb.port},127.0.0.1\n');
  });

  tearDown(() async {
    await rfb.stop();
    await vmDir.delete(recursive: true);
  });

  /// Pumps the live console with auto-resize pre-enabled and returns
  /// the backend once the framebuffer is decoded and VNC is active.
  Future<FakeVirtualizationBackend> pumpAutoResizeConsole(
    WidgetTester tester,
  ) async {
    final backend = FakeVirtualizationBackend();
    final prefs = FakePreferencesRepository()
      ..store['${prefConsoleAutoResize}x'] = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(backend),
          preferencesRepositoryProvider.overrideWithValue(prefs),
        ],
        child: testApp(
          home: VmConsolePage(vm: 'x', confPath: '${vmDir.path}/x.conf'),
        ),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pump(const Duration(milliseconds: 80));
      if (find.byType(RawImage).evaluate().isNotEmpty) break;
    }
    expect(find.byType(RawImage), findsOneWidget);
    return backend;
  }

  String? resizeDims((String, List<String>, bool) call) {
    final cmd = call.$2.isNotEmpty ? call.$2.last : '';
    final m = RegExp(r'xrandr --fb (\d+)x(\d+)').firstMatch(cmd);
    return m == null ? null : '${m.group(1)}x${m.group(2)}';
  }

  testWidgets('a resize landing while a previous guest exec is in flight is '
      'not dropped', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = await pumpAutoResizeConsole(tester);

    // The first layout may already have scheduled a resize for the
    // default viewport — let it fire ungated, then start recording
    // from a clean slate.
    await tester.pump(const Duration(seconds: 1));
    backend.guestExecCalls.clear();

    // Park every guestExec on a gate so the first resize stays in
    // flight while the viewport changes again.
    final gate = Completer<void>();
    backend.guestExecGate = gate.future;

    // First viewport → debounce → exec #1 (hangs on the gate).
    tester.view.physicalSize = const Size(900, 700);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(backend.guestExecCalls, hasLength(1));
    final firstDims = resizeDims(backend.guestExecCalls.single);
    expect(firstDims, isNotNull);

    // Second viewport while exec #1 is still running → debounce →
    // the timer fires into _resizeInFlight.
    tester.view.physicalSize = const Size(1000, 800);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));

    // Release exec #1 — the queued resize must still fire.
    gate.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));

    expect(
      backend.guestExecCalls,
      hasLength(2),
      reason:
          'the second resize was dropped: _lastRequestedSize was '
          'already updated when its debounce timer fired into an '
          'in-flight exec, so the dedup never re-armed it',
    );
    final secondDims = resizeDims(backend.guestExecCalls.last);
    expect(secondDims, isNotNull);
    expect(
      secondDims,
      isNot(firstDims),
      reason: 'the retried exec must carry the newest viewport size',
    );
  });
}
