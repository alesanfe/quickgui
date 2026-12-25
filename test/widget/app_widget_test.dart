import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/app/app.dart';

import '../support/harness/test_app.dart';

import 'package:quickgui/app/router/app_router.dart';
import 'package:quickgui/features/machines/presentation/list/manager.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/settings/domain/settings_state.dart';
import 'package:quickgui/features/settings/providers/settings_providers.dart';

import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_backend_preflight.dart';
import '../support/fakes/fake_virtualization_backend.dart';

void main() {
  setUpAll(TestLocalizationsDelegate.preload);
  Future<void> pumpApp(
    WidgetTester tester,
    SettingsState initial, {
    List<Override> extraOverrides = const [],
    FakePreferencesRepository? prefs,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hostProbeProvider.overrideWithValue(FakeHostProbe()),
          backendPreflightProbeProvider.overrideWithValue(
            FakeBackendPreflightProbe(),
          ),
          backendProvider.overrideWithValue(
            FakeVirtualizationBackend()..vms = ['vm1'],
          ),
          preferencesRepositoryProvider.overrideWithValue(
            prefs ?? FakePreferencesRepository(),
          ),
          initialSettingsProvider.overrideWithValue(initial),
          ...extraOverrides,
        ],
        child: const App(localizationsDelegate: TestLocalizationsDelegate()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('app builds a MaterialApp with a fake backend', (tester) async {
    await pumpApp(tester, const SettingsState());
    await tester.pumpAndSettle();
    expect(find.byType(MaterialApp), findsOneWidget);
    final context = tester.element(find.byType(App));
    final container = ProviderScope.containerOf(context);
    expect(
      container.read(appRouterProvider).routeInformationProvider.value.uri.path,
      '/home',
    );
    container.read(appRouterProvider).go('/machines');
    await tester.pumpAndSettle();
    expect(find.byType(Manager), findsOneWidget);
    expect(find.byType(NavigationRail), findsOneWidget);
  });

  testWidgets('navigation persists the session route', (tester) async {
    final prefs = FakePreferencesRepository();
    await pumpApp(tester, const SettingsState(), prefs: prefs);
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(App));
    final container = ProviderScope.containerOf(context);
    container.read(appRouterProvider).go('/machines');
    await tester.pumpAndSettle();
    expect(prefs.store['lastRoute'], 'machines');
    container.read(appRouterProvider).go('/activity');
    await tester.pumpAndSettle();
    expect(prefs.store['lastRoute'], 'activity');
  });

  testWidgets('the initial-view preference drives the first route', (
    tester,
  ) async {
    await pumpApp(
      tester,
      const SettingsState(),
      extraOverrides: [initialViewProvider.overrideWithValue('machines')],
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(App));
    final container = ProviderScope.containerOf(context);
    expect(
      container.read(appRouterProvider).routeInformationProvider.value.uri.path,
      '/machines',
    );
    expect(find.byType(Manager), findsOneWidget);
  });

  testWidgets(
    'resizing across the breakpoint preserves route and branch state',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(901, 800);
      addTearDown(tester.view.reset);
      await pumpApp(tester, const SettingsState());
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(App)),
      );
      final router = container.read(appRouterProvider);
      router.go('/machines');
      await tester.pumpAndSettle();
      final managerState = tester.state(find.byType(Manager));
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Settings'),
        ),
      );
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/settings');
      for (final width in [
        639.0,
        640.0,
        641.0,
        899.0,
        900.0,
        901.0,
        1199.0,
        1200.0,
        1201.0,
        639.0,
      ]) {
        tester.view.physicalSize = Size(width, 800);
        await tester.pumpAndSettle();
        expect(
          find.byType(NavigationRail),
          width >= 640 ? findsOneWidget : findsNothing,
        );
        expect(
          find.byType(NavigationBar),
          width < 640 ? findsOneWidget : findsNothing,
        );
        expect(router.routeInformationProvider.value.uri.path, '/settings');
        expect(
          ProviderScope.containerOf(tester.element(find.byType(App))),
          same(container),
        );
        expect(tester.takeException(), isNull);
      }
      router.go('/machines');
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(Manager)), same(managerState));
    },
  );

  testWidgets('minimum window supports large text in the shell', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    // 692px is the wide (NavigationRail) layout at minimum size; 560px is
    // below the 650 breakpoint, exercising the NavigationBar reflow.
    // Bounded settle: providers with periodic refreshes never quiesce,
    // so pumpAndSettle can time out under parallel-suite load. Layout
    // errors (RenderFlex overflow) surface synchronously during pump —
    // a fixed number of frames still catches every one of them.
    Future<void> settle() async {
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    for (final size in [const Size(692, 580), const Size(560, 640)]) {
      tester.view.physicalSize = size;
      await pumpApp(tester, const SettingsState());
      await settle();
      expect(tester.takeException(), isNull, reason: '/home at 2x text, $size');
      final container = ProviderScope.containerOf(
        tester.element(find.byType(App)),
      );
      final router = container.read(appRouterProvider);
      for (final path in [
        '/machines',
        '/create',
        '/automation',
        '/activity',
        '/diagnostics',
        '/settings',
      ]) {
        router.go(path);
        await settle();
        expect(router.routeInformationProvider.value.uri.path, path);
        expect(
          tester.takeException(),
          isNull,
          reason: '$path at 2x text, $size',
        );
      }
    }
  });

  testWidgets('window title names the active section', (tester) async {
    await pumpApp(tester, const SettingsState());
    await tester.pumpAndSettle();
    Finder titled(String t) =>
        find.byWidgetPredicate((w) => w is Title && w.title == t);
    expect(titled('Home'), findsOneWidget);
    final router = ProviderScope.containerOf(tester.element(find.byType(App)))
        .read(appRouterProvider);
    router.go('/machines');
    await tester.pumpAndSettle();
    expect(titled('Machines'), findsOneWidget);
    router.go('/diagnostics');
    await tester.pumpAndSettle();
    expect(titled('Diagnostics'), findsOneWidget);
  });

  testWidgets('theme mode follows the settings provider', (tester) async {
    await pumpApp(
      tester,
      const SettingsState(themeMode: AppThemePreference.dark),
    );
    await tester.pumpAndSettle();
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.dark);
    expect(app.locale, const Locale('en'));
  });
}
