import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/presentation/details/vm_console_page.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/components/atoms/labeled_icon_button.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_rfb_server.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

/// Screendump-path backend: `monitorCommand('screendump <path>')` writes
/// a valid P6 PPM at the requested path so `_grab` decodes a real frame.
/// Same shape as the recording-test backend — deliberately NO `x.ports`
/// file exists in the fixture, so the console never finds a VNC
/// endpoint and falls back to view-only screendump polling.
class _ScreendumpBackend extends FakeVirtualizationBackend {
  static final Uint8List _ppm = () {
    const w = 16;
    const h = 16;
    final b = BytesBuilder()..add('P6\n$w $h\n255\n'.codeUnits);
    b.add(Uint8List(w * h * 3));
    return b.takeBytes();
  }();

  @override
  Future<ProcResult> monitorCommand(String target, String command) async {
    const prefix = 'screendump ';
    if (command.startsWith(prefix)) {
      File(command.substring(prefix.length).trim()).writeAsBytesSync(_ppm);
    }
    return const ProcResult(0, '', '');
  }
}

/// QGUI-P1-024 console-policy tests: view-only visibility in screendump
/// mode, clipboard-sync consent, and the no-auto-save screenshot rule.
///
/// Harness note: dart:io awaits inside a testWidgets body never complete
/// (FakeAsync zone), so assertions on files are synchronous and the
/// widget's real IO is drained through runAsync.
void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late Directory pool;
  late FakePreferencesRepository prefs;

  setUp(() async {
    pool = await Directory.systemTemp.createTemp('qg-privacy-pool');
    await Directory(p.join(pool.path, 'x')).create();
    File(p.join(pool.path, 'x.conf')).writeAsStringSync('name="x"\n');
    prefs = FakePreferencesRepository();
  });

  tearDown(() async {
    await pool.delete(recursive: true);
  });

  /// Pumps the console against the screendump backend and drains until
  /// the first frame decodes (RawImage on screen).
  Future<void> pumpScreendumpConsole(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(_ScreendumpBackend()),
          preferencesRepositoryProvider.overrideWithValue(prefs),
        ],
        child: testApp(
          home: VmConsolePage(vm: 'x', confPath: p.join(pool.path, 'x.conf')),
        ),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 80));
      if (find.byType(RawImage).evaluate().isNotEmpty) break;
    }
    expect(find.byType(RawImage), findsOneWidget);
  }

  Future<void> drain(WidgetTester tester, [int rounds = 6]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('screendump mode explains itself with a view-only banner', (
    tester,
  ) async {
    await pumpScreendumpConsole(tester);

    expect(
      find.textContaining('View-only display'),
      findsOneWidget,
      reason: 'screendump mode must say why direct input is dead',
    );
    expect(
      find.textContaining('type with the field below'),
      findsOneWidget,
      reason: 'the banner must point at the input path that still works',
    );

    // Dismissible for the session — it is information, not a blocker.
    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pump();
    expect(find.textContaining('View-only display'), findsNothing);
  });

  testWidgets('the first clipboard-sync enable requires informed consent', (
    tester,
  ) async {
    await pumpScreendumpConsole(tester);

    // Opt-in default: sync starts OFF even with no stored preference.
    expect(
      find.byIcon(Icons.sync_disabled),
      findsOneWidget,
      reason: 'clipboard sync must never start implicitly enabled',
    );

    // Even here — screendump mode, sync off — paste stays enabled: it
    // types through the same sendkey path as the text field, which the
    // view-only banner itself points at.
    final paste = find.widgetWithIcon(LabeledIconButton, Icons.paste);
    expect(
      tester.widget<LabeledIconButton>(paste).onPressed,
      isNotNull,
      reason:
          'paste must work wherever typed input works — both go '
          'through sendkey, neither needs the live stream',
    );

    // First enable → the privacy warning appears.
    await tester.tap(find.byIcon(Icons.sync_disabled));
    await drain(tester);
    expect(find.text('Enable clipboard sync?'), findsOneWidget);
    expect(
      find.textContaining('software inside the guest can replace'),
      findsOneWidget,
      reason: 'the warning must name the guest-to-host overwrite risk',
    );

    // Cancel — sync stays off.
    await tester.tap(find.text('Cancel'));
    await drain(tester);
    expect(find.byIcon(Icons.sync_disabled), findsOneWidget);
    expect(prefs.store[prefConsoleClipboardSync], isNot(true));

    // Enable for real — sync turns on and the ack is persisted.
    await tester.tap(find.byIcon(Icons.sync_disabled));
    await drain(tester);
    await tester.tap(find.text('Enable sync'));
    await drain(tester);
    expect(find.byIcon(Icons.sync), findsOneWidget);
    expect(prefs.store[prefConsoleClipboardSync], isTrue);
    expect(prefs.store[prefConsoleClipboardAcked], isTrue);

    // Toggling off and on again must NOT re-ask — consent is once.
    await tester.tap(find.byIcon(Icons.sync));
    await drain(tester);
    expect(find.byIcon(Icons.sync_disabled), findsOneWidget);
    await tester.tap(find.byIcon(Icons.sync_disabled));
    await drain(tester);
    expect(find.text('Enable clipboard sync?'), findsNothing);
    expect(find.byIcon(Icons.sync), findsOneWidget);
  });

  testWidgets('a stored sync preference is honoured without re-asking', (
    tester,
  ) async {
    // Users who already consented keep their explicit choice — the
    // opt-in migration only affects the never-chosen default.
    prefs.store[prefConsoleClipboardSync] = true;
    prefs.store[prefConsoleClipboardAcked] = true;
    await pumpScreendumpConsole(tester);
    expect(find.byIcon(Icons.sync), findsOneWidget);
  });

  testWidgets('paste stays available with sync off — only the passive '
      'direction needs consent', (tester) async {
    // Live RFB session: paste-into-guest is explicit and already
    // confirms, so the passive-sync consent must not gate it.
    final rfb = FakeRfbServer(width: 64, height: 64);
    await rfb.start();
    addTearDown(rfb.stop);
    File(p.join(pool.path, 'x', 'x.ports'))
        .writeAsStringSync('vnc,${rfb.port},127.0.0.1\n');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(FakeVirtualizationBackend()),
          preferencesRepositoryProvider.overrideWithValue(prefs),
        ],
        child: testApp(
          home: VmConsolePage(vm: 'x', confPath: p.join(pool.path, 'x.conf')),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 80));
      if (find.byType(RawImage).evaluate().isNotEmpty) break;
    }
    expect(find.byType(RawImage), findsOneWidget);

    // Sync is off (never consented) — yet paste must be enabled.
    expect(find.byIcon(Icons.sync_disabled), findsOneWidget);
    final paste = find.widgetWithIcon(LabeledIconButton, Icons.paste);
    expect(paste, findsOneWidget);
    expect(
      tester.widget<LabeledIconButton>(paste).onPressed,
      isNotNull,
      reason:
          'paste is the explicit, confirmed direction — the passive '
          'sync consent must not gate it',
    );

    // And the view-only banner must NOT appear over a live session.
    expect(find.textContaining('View-only display'), findsNothing);
  });

  testWidgets('the screenshot action never writes behind the user', (
    tester,
  ) async {
    await pumpScreendumpConsole(tester);

    // The capture button is enabled once a frame exists.
    final shot = find.widgetWithIcon(IconButton, Icons.photo_camera_outlined);
    expect(shot, findsOneWidget);
    expect(
      tester.widget<IconButton>(shot).onPressed,
      isNotNull,
      reason: 'a decoded frame must make the capture available',
    );

    final before = pool
        .listSync(recursive: true)
        .whereType<File>()
        .map((f) => f.path)
        .toSet();

    // In the test environment the platform file-picker channel is
    // missing, so the save itself cannot complete — the assertion that
    // matters is the policy one: nothing appears anywhere the user did
    // not choose. The screendump PNGs the backend fixture writes land
    // in system temp (the monitor command's target), not the pool.
    await tester.tap(shot);
    await drain(tester, 12);

    final after = pool
        .listSync(recursive: true)
        .whereType<File>()
        .map((f) => f.path)
        .toSet();
    expect(
      after.difference(before),
      isEmpty,
      reason:
          'no-auto-save: a screenshot must write nothing until the user '
          'picks a destination in the save dialog',
    );
  });
}
