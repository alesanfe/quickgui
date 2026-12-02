import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/presentation/details/vm_console_page.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_rfb_server.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

/// Live-console input tests: the page prefers the RFB stream when the
/// VM publishes a `vnc,port,host` endpoint in `<vm>.ports`, so a real
/// loopback FakeRfbServer drives the whole path — socket, handshake,
/// framebuffer decode, gesture/keyboard forwarding.
void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late Directory vmDir;
  late FakeRfbServer rfb;

  setUp(() async {
    vmDir = await Directory.systemTemp.createTemp('qg-console-test');
    rfb = FakeRfbServer(width: 64, height: 64);
    await rfb.start();
    // Runtime state lives inside the VM directory: <workdir>/x.conf
    // pairs with <workdir>/x/x.ports — the published VNC endpoint.
    await Directory('${vmDir.path}/x').create();
    File('${vmDir.path}/x.conf').writeAsStringSync('name="x"\n');
    File('${vmDir.path}/x/x.ports')
        .writeAsStringSync('vnc,${rfb.port},127.0.0.1\n');
  });

  tearDown(() async {
    await rfb.stop();
    await vmDir.delete(recursive: true);
  });

  /// Pumps the console and drains real-async socket traffic until the
  /// framebuffer is decoded and the VNC viewport is on screen.
  Future<void> pumpLiveConsole(WidgetTester tester) async {
    final backend = FakeVirtualizationBackend();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(backend),
          preferencesRepositoryProvider.overrideWithValue(
            FakePreferencesRepository(),
          ),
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
  }

  testWidgets('a drag presses and releases the guest button', (tester) async {
    await pumpLiveConsole(tester);
    final center = tester.getCenter(find.byType(RawImage));
    // A real drag: down, move past the pan slop, up. The pan recognizer
    // wins the arena before the tap deadline, so onTapDown never fires —
    // button state must come from raw pointer events, not tap callbacks,
    // or the guest sees the cursor move with no button held.
    final gesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 30));
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(6, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    final masks = rfb.pointerEvents.map((e) => e[0]).toList();
    expect(
      masks,
      contains(1),
      reason: 'drag must press the primary button guest-side',
    );
    expect(
      masks.last,
      0,
      reason: 'pointer-up must release the button (mask 0)',
    );
  });

  testWidgets('typing non-BMP text sends the full code point keysym', (
    tester,
  ) async {
    await pumpLiveConsole(tester);
    // 'a' + U+1F600 (😀) — split('') would cut the emoji into two lone
    // surrogates and send two garbage keysyms instead of one UCS keysym.
    await tester.enterText(find.byType(TextField), 'a\u{1F600}');
    await tester.tap(find.widgetWithText(FilledButton, 'Type'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    final keysyms = rfb.keyEvents.map((e) => e[1]).toList();
    expect(keysyms, contains(0x61)); // 'a'
    expect(keysyms, contains(0x01000000 | 0x1F600)); // U+1F600 UCS keysym
    expect(
      keysyms.where(
        (k) => (k & 0x01000000) != 0 && k != (0x01000000 | 0x1F600),
      ),
      isEmpty,
      reason: 'no surrogate-half keysyms may leak to the guest',
    );
  });

  testWidgets('fullscreen toggle resolving after dispose does not crash', (
    tester,
  ) async {
    await pumpLiveConsole(tester);
    // Hold the window_manager platform call in flight so the page is
    // disposed before setFullScreen resolves — the post-await
    // _armOverlayTimer must not setState on a defunct element.
    final pending = Completer<dynamic>();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('window_manager'),
      (call) => pending.future,
    );
    await tester.tap(find.byTooltip('Fullscreen (F11)'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    pending.complete(null);
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
  });
}
