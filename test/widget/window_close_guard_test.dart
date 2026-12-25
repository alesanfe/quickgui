import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/app/router/app_router.dart';
import 'package:quickgui/app/shell/app_shell.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

/// Regression: close events can overlap — a tray Quit arriving while
/// the protection dialog is still open requests another close, and
/// without the reentrancy guard each event stacked its own dialog.
/// The first invocation owns the decision; later ones are dropped.
void main() {
  late Directory root;
  late FakeHostProbe probe;
  late FakePreferencesRepository prefs;
  late FakeVirtualizationBackend backend;

  setUpAll(TestLocalizationsDelegate.preload);

  setUp(() {
    root = Directory.systemTemp.createTempSync('qg-closeguard-');
    // One live VM: pidfile + conf in the primary pool, pid alive.
    final vmDir = Directory(p.join(root.path, 'debian-12'))..createSync();
    File(p.join(vmDir.path, 'debian-12.pid')).writeAsStringSync('111');
    File(p.join(root.path, 'debian-12.conf'))
        .writeAsStringSync('guest_os="linux"\n');
    // The probe's working directory must be the fixture root — the
    // close scan resolves pools through it, and the fake default
    // (/home/tester/vms) does not exist on disk, which scans empty.
    probe = FakeHostProbe()
      ..alivePids = {111}
      ..dir = root.path;
    prefs = FakePreferencesRepository();
    backend = FakeVirtualizationBackend();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('window_manager'),
          (call) async => null,
        );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), null);
    root.deleteSync(recursive: true);
  });

  Future<void> injectClose(WidgetTester t) =>
      t.binding.defaultBinaryMessenger.handlePlatformMessage(
        'window_manager',
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('onEvent', {'eventName': 'close'}),
        ),
        (_) {},
      );

  testWidgets('overlapping close events raise exactly one protection dialog', (
    t,
  ) async {
    final router = GoRouter(
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => AppShell(shell: shell),
          branches: [
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/',
                  builder: (_, _) =>
                      const Scaffold(body: Center(child: Text('branch'))),
                ),
              ],
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await t.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(backend),
          hostProbeProvider.overrideWithValue(probe),
          preferencesRepositoryProvider.overrideWithValue(prefs),
          appRouterProvider.overrideWithValue(router),
          workingDirectoryProvider.overrideWith(
            () => _FixedWorkingDirectory(root.path),
          ),
        ],
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          locale: const Locale('en'),
          supportedLocales: const [Locale('en'), Locale('es')],
          localizationsDelegates: const [
            TestLocalizationsDelegate(),
            ...GlobalMaterialLocalizations.delegates,
            GlobalWidgetsLocalizations.delegate,
          ],
          routerConfig: router,
        ),
      ),
    );
    await t.pumpAndSettle();

    // Two close events back-to-back on the real event loop — no pump
    // between them, the way a tray Quit during an open dialog fires.
    await t.runAsync(() async {
      await injectClose(t);
      await injectClose(t);
      // Real IO windows for the pid scan and the dialog future.
      for (var i = 0; i < 12; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await t.pump(const Duration(milliseconds: 50));
      }
    });
    await t.pump();

    expect(find.text('Suspend & quit'), findsOneWidget);
    expect(find.textContaining('machine(s) still running'), findsOneWidget);
  });
}

/// Pins the pool scan to the fixture root — the capture harness uses
/// the same shape because the provider otherwise reads the process
/// cwd.
class _FixedWorkingDirectory extends WorkingDirectory {
  _FixedWorkingDirectory(this._dir);

  final String _dir;

  @override
  String build() => _dir;
}
