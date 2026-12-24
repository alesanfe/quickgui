import 'dart:async';
import 'dart:io';

import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/domain/option.dart';
import 'package:quickgui/features/catalog/domain/version.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:go_router/go_router.dart';
import 'package:quickgui/features/activity/presentation/activity_page.dart';
import 'package:quickgui/features/create/presentation/create_page.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/home/presentation/dashboard_page.dart';
import 'package:quickgui/features/settings/infrastructure/app_autostart.dart';
import 'package:quickgui/features/settings/presentation/settings_page.dart';
import 'package:quickgui/features/settings/providers/profile_providers.dart';
import 'package:quickgui/features/settings/providers/update_check_providers.dart';
import 'package:quickgui/infrastructure/networking/quickgui_releases.dart';
import 'package:quickgui/infrastructure/networking/update_install.dart';
import 'package:quickgui/features/settings/providers/ui_preferences_providers.dart';
import 'package:quickgui/features/machines/presentation/details/vm_config_editor.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:quickgui/shared/widgets/dependency_warning.dart';

import '../support/fakes/fake_backend_preflight.dart';
import '../support/fakes/fake_file_picker.dart';
import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_process.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';
import '../support/scenarios.dart';

import 'package:quickgui/features/machines/application/ports/proc.dart';

OperatingSystem os(
  String name,
  String code, [
  List<Version> versions = const [],
]) => OperatingSystem(name, code)..versions.addAll(versions);

Version ver(String v, [List<Option> options = const []]) =>
    Version(v)..options.addAll(options);

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late Directory directory;
  late Directory original;
  late FakeVirtualizationBackend backend;
  late FakePreferencesRepository preferences;
  late FakeHostProbe host;

  setUp(() {
    original = Directory.current;
    directory = Directory.systemTemp.createTempSync('qg-home-');
    Directory.current = directory;
    backend = FakeVirtualizationBackend();
    preferences = FakePreferencesRepository();
    host = FakeHostProbe()..dir = directory.path;
  });

  tearDown(() {
    Directory.current = original;
    directory.deleteSync(recursive: true);
  });

  Future<void> flush(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> open(
    WidgetTester tester,
    Widget home, {
    List<OperatingSystem> catalogue = const [],
    bool fullPage = false,
    List<Override> extraOverrides = const [],
  }) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(backend),
          hostProbeProvider.overrideWithValue(host),
          backendPreflightProbeProvider.overrideWithValue(
            FakeBackendPreflightProbe(),
          ),
          preferencesRepositoryProvider.overrideWithValue(preferences),
          osIconsProvider.overrideWithValue({}),
          osCatalogueProvider.overrideWithValue(Future.value(catalogue)),
          ...extraOverrides,
        ],
        child: testApp(
          home: fullPage ? home : Scaffold(body: Row(children: [home])),
        ),
      ),
    );
    await flush(tester);
  }

  group('CreatePage — working directory', () {
    testWidgets('honours the stored working directory preference', (
      tester,
    ) async {
      final stored = Directory.systemTemp.createTempSync('qg-pref-');
      addTearDown(stored.deleteSync);
      preferences.store[prefWorkingDirectory] = stored.path;
      await open(tester, const CreatePage(), fullPage: true);
      expect(find.text(stored.path), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(CreatePage)),
      );
      expect(container.read(workingDirectoryProvider), stored.path);
      // The provider resolves the directory; the process cwd is not
      // mutated by the app anymore (QGUI-M-005).
      expect(Directory.current.path, directory.path);
    });

    testWidgets('falls back to a writable directory when cwd is not', (
      tester,
    ) async {
      final fallback = Directory.systemTemp.createTempSync('qg-fallback-');
      addTearDown(fallback.deleteSync);
      host
        ..writable = false
        ..fallbackDir = fallback.path;
      await open(tester, const CreatePage(), fullPage: true);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(CreatePage)),
      );
      expect(container.read(workingDirectoryProvider), fallback.path);
      expect(preferences.store[prefWorkingDirectory], fallback.path);
      expect(Directory.current.path, directory.path);
    });
  });

  group('DownloadControls', () {
    final catalogue = [
      os('Ubuntu', 'ubuntu', [
        ver('24.04', [Option('', 'curl')]),
        ver('22.04', [Option('', 'curl')]),
      ]),
      os('macOS', 'macos', [
        ver('sonoma', [Option('', 'curl')]),
      ]),
      os('Windows 11', 'windows-11', [
        ver('23h2', [Option('', 'curl')]),
      ]),
    ];

    Future<void> pick(
      WidgetTester tester, {
      String osName = 'Ubuntu',
      String version = '24.04',
    }) async {
      await tester.tap(find.text('Select...').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(osName).last);
      await tester.pumpAndSettle();
      // Single-version operating systems auto-select the version.
      if (find.text('Select...').evaluate().isEmpty) return;
      await tester.tap(find.text('Select...').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(version).last);
      await tester.pumpAndSettle();
    }

    testWidgets('selects an OS and version before enabling download', (
      tester,
    ) async {
      await open(
        tester,
        const CreatePage(),
        catalogue: catalogue,
        fullPage: true,
      );
      final download = find.widgetWithText(ElevatedButton, 'Download');
      expect(tester.widget<ElevatedButton>(download).onPressed, isNull);

      await tester.tap(find.text('Select...').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('macOS').last);
      await tester.pumpAndSettle();
      // Single version+option is auto-selected.
      expect(find.textContaining('sonoma'), findsWidgets);
      expect(tester.widget<ElevatedButton>(download).onPressed, isNotNull);
    });

    testWidgets('macOS CPU requirement blocks the download flow', (
      tester,
    ) async {
      host.missingMacos = ['sse4_2', 'avx2'];
      await open(
        tester,
        const CreatePage(),
        catalogue: catalogue,
        fullPage: true,
      );
      await tester.tap(find.text('Select...').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('macOS').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Download'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('requires a CPU with SSE4 2 and AVX2'),
        findsOneWidget,
      );
      expect(backend.quickgetCalls, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('windows without swtpm shows a TPM requirement error', (
      tester,
    ) async {
      host.tools = {};
      await open(
        tester,
        const CreatePage(),
        catalogue: catalogue,
        fullPage: true,
      );
      await pick(tester, osName: 'Windows 11', version: '23h2');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Download'));
      await tester.pumpAndSettle();
      expect(find.textContaining('swtpm was not found'), findsOneWidget);
      expect(backend.quickgetCalls, isEmpty);
    });

    testWidgets('unwritable directory blocks before any backend call', (
      tester,
    ) async {
      final fallback = Directory.systemTemp.createTempSync('qg-fallback-');
      addTearDown(fallback.deleteSync);
      host
        ..writable = false
        ..fallbackDir = fallback.path;
      await open(
        tester,
        const CreatePage(),
        catalogue: catalogue,
        fullPage: true,
      );
      Directory.current = directory;
      await pick(tester);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Download'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not write'), findsOneWidget);
      // --variants is a selector-open probe, not part of the download.
      expect(
        backend.quickgetCalls.where((c) => c.first != '--variants'),
        isEmpty,
      );
    });

    testWidgets('an unavailable image reports the backend check failure', (
      tester,
    ) async {
      backend.lastActionResult = const ProcResult(4, '', 'gone');
      await open(
        tester,
        const CreatePage(),
        catalogue: catalogue,
        fullPage: true,
      );
      await pick(tester);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Download'));
      await tester.pumpAndSettle();
      expect(backend.quickgetCalls.where((c) => c.first != '--variants'), [
        ['--check-json', 'ubuntu', '24.04'],
      ]);
      expect(find.textContaining('currently unavailable'), findsOneWidget);
    });

    testWidgets('quick start card selects OS and latest version in one tap', (
      tester,
    ) async {
      await open(
        tester,
        const CreatePage(),
        catalogue: catalogue,
        fullPage: true,
      );
      // The card is one tap: OS + latest version + recommended
      // resources, straight into pre-flight and the customise dialog.
      await tester.tap(find.text('Ubuntu 24.04'));
      await tester.pumpAndSettle();
      expect(backend.quickgetCalls.where((c) => c.first != '--variants'), [
        ['--check-json', 'ubuntu', '24.04'],
      ]);
      expect(find.text('Customise VM (optional)'), findsOneWidget);
      // The recap names the card's pick so the user confirms the right guest.
      expect(find.textContaining('Ubuntu 24.04'), findsWidgets);
    });

    testWidgets('a passing check offers customisation then hands off to '
        'the activity centre', (tester) async {
      backend.downloadProcess = FakeProcess();
      await open(
        tester,
        const CreatePage(),
        catalogue: catalogue,
        fullPage: true,
      );
      await pick(tester);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Download'));
      await tester.pumpAndSettle();
      expect(find.text('Customise VM (optional)'), findsOneWidget);

      // Empty RAM disables the confirm button (validation).
      await tester.enterText(
        find.widgetWithText(TextFormField, 'RAM'),
        'bogus',
      );
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Download'))
            .onPressed,
        isNull,
      );
      await tester.enterText(find.widgetWithText(TextFormField, 'RAM'), '8G');
      await tester.enterText(find.widgetWithText(TextFormField, 'CPU'), '4');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Download'));
      // The task starts in the activity centre and the UI navigates to it
      // (plain Navigator fallback when no GoRouter is in the tree).
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(find.byType(ActivityPage), findsOneWidget);
      expect(backend.downloadCalls, [
        ['ubuntu', '24.04', ''],
      ]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('unattended and cloud-init checkboxes forward quickget '
        'flags to the download task', (tester) async {
      backend.downloadProcess = FakeProcess();
      await open(
        tester,
        const CreatePage(),
        catalogue: catalogue,
        fullPage: true,
      );
      await pick(tester);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Download'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unattended install'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Include cloud-init seed'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('amd64'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('arm64').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Download'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(backend.downloadCalls, [
        [
          'ubuntu',
          '24.04',
          '',
          '--arch',
          'arm64',
          '--unattended',
          '--cloud-init',
        ],
      ]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('cancelling customisation does not start a download', (
      tester,
    ) async {
      await open(
        tester,
        const CreatePage(),
        catalogue: catalogue,
        fullPage: true,
      );
      await pick(tester);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Download'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(ActivityPage), findsNothing);
      expect(backend.downloadCalls, isEmpty);
    });
  });

  group('SettingsPage — versions', () {
    testWidgets('renders application and backend versions', (tester) async {
      backend.backendVersion = '4.9.7';
      await open(tester, const SettingsPage(), fullPage: true);
      // '4.9.7' in the Backend version tile (Quickemu section),
      // '2.0.0' in the About tile ('Version {0} — Powered by
      // Quickemu') at the bottom. Since the vms section grew they
      // never share a viewport, and slivers deflate children outside
      // the cache extent — each one must be scrolled into view before
      // its assertion.
      await tester.scrollUntilVisible(
        find.textContaining('Backend version'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('4.9.7'), findsWidgets);
      await tester.scrollUntilVisible(
        find.textContaining('Powered by Quickemu'),
        400,
        // The page has two Scrollables: the settings ListView and the
        // (single-line) search TextField inside it — the list's is the
        // ancestor, so it comes first in the widget tree.
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('2.0.0'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a stored font scale outside the offered set cannot assert', (
      tester,
    ) async {
      // An older build or hand-edited prefs may hold a functional
      // value that is not one of the dropdown choices — the tile must
      // surface it, not crash on "exactly one item".
      preferences.store[prefFontScale] = 1.1;
      await open(tester, const SettingsPage(), fullPage: true);
      await tester.scrollUntilVisible(
        find.textContaining('Scales all text'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.widgetWithText(DropdownMenuItem<double>, '110%'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'stored activity limits outside the offered sets cannot assert',
      (tester) async {
        preferences.store[prefActivityRetentionDays] = 45;
        preferences.store[prefActivityMaxEntries] = 250;
        await open(tester, const SettingsPage(), fullPage: true);
        await tester.scrollUntilVisible(
          find.text('Activity history retention'),
          400,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.widgetWithText(DropdownMenuItem<int>, '45 days'),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.text('Activity history limit'),
          400,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.widgetWithText(DropdownMenuItem<int>, '250'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('SettingsPage — backend compatibility', () {
    // _checkBackendCompat awaits backendCapabilitiesProvider.future
    // with no guard — a probe failure escapes as an unhandled async
    // error instead of a snackbar.
    testWidgets('a failed capabilities probe surfaces an error, not a crash', (
      tester,
    ) async {
      await open(
        tester,
        const SettingsPage(),
        fullPage: true,
        extraOverrides: [
          backendCapabilitiesProvider.overrideWith(
            (ref) async => throw StateError('backend gone'),
          ),
        ],
      );
      await tester.scrollUntilVisible(
        find.text('Backend version'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Backend version'));
      await flush(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(SnackBar), findsOneWidget);
    });
  });

  group('SettingsPage — profile picker (PLAT-06)', () {
    testWidgets('lists profiles and a switch delegates to the provider', (
      tester,
    ) async {
      final calls = <String?>[];
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            backendProvider.overrideWithValue(backend),
            hostProbeProvider.overrideWithValue(host),
            preferencesRepositoryProvider.overrideWithValue(preferences),
            osIconsProvider.overrideWithValue({}),
            osCatalogueProvider.overrideWithValue(Future.value(const [])),
            profileProvider.overrideWithValue((
              active: 'work',
              names: ['personal', 'work'],
            )),
            profileSwitchProvider.overrideWithValue((p) async => calls.add(p)),
          ],
          child: testApp(home: const SettingsPage()),
        ),
      );
      await flush(tester);
      await tester.scrollUntilVisible(
        find.text('Profile'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      // Default + both names are listed; the active one is checked.
      expect(find.text('Default profile'), findsOneWidget);
      expect(find.text('personal'), findsOneWidget);
      expect(find.text('work'), findsWidgets); // tile subtitle + dialog
      await tester.tap(find.text('personal'));
      await tester.pumpAndSettle();
      expect(calls, ['personal']);
      expect(tester.takeException(), isNull);
    });
  });

  group('SettingsPage — scoped restore (UX-006)', () {
    testWidgets('section restore resets only that section', (tester) async {
      preferences.store[prefNotifyOnComplete] = false;
      preferences.store[prefConfirmRiskyActions] = false;
      preferences.store[prefRefreshIntervalSeconds] = 30;
      await open(tester, const SettingsPage(), fullPage: true);
      // The Behaviour section sits below the fold — scroll its
      // section-restore button (distinct per-section tooltip) into
      // view and open the preview dialog.
      await tester.scrollUntilVisible(
        find.byTooltip('Restore Behaviour defaults'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byTooltip('Restore Behaviour defaults'));
      await tester.pumpAndSettle();
      // The preview lists only Behaviour-scope settings — the VMs
      // refresh interval must not appear.
      expect(find.textContaining('Notify when a download ends'), findsWidgets);
      expect(find.textContaining('Confirm risky actions'), findsWidgets);
      expect(find.textContaining('Refresh interval'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsPage)),
      );
      final prefs = container.read(uiPreferencesProvider);
      expect(prefs.notifyOnDownloadEnd, isTrue);
      expect(prefs.confirmRiskyActions, isTrue);
      // Untouched scope keeps its non-default value.
      expect(prefs.refreshIntervalSeconds, 30);
      expect(tester.takeException(), isNull);
    });
  });

  group('DependencyWarning', () {
    testWidgets('shows a warning when the backend is missing', (tester) async {
      backend.available = false;
      await open(
        tester,
        const SizedBox(width: 800, child: DependencyWarning()),
      );
      expect(find.textContaining('Quickemu was not found'), findsOneWidget);
      expect(find.text('Open diagnostics'), findsOneWidget);
    });

    testWidgets('stays hidden when the backend is available', (tester) async {
      await open(
        tester,
        const SizedBox(width: 800, child: DependencyWarning()),
      );
      expect(find.textContaining('Quickemu was not found'), findsNothing);
    });
  });

  group('DashboardPage navigation', () {
    Future<void> openDashboard(
      WidgetTester tester, {
      required Map<String, GoRouterWidgetBuilder> stubs,
      GoRouterWidgetBuilder? dashboardBuilder,
    }) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder:
                dashboardBuilder ?? (context, state) => const DashboardPage(),
          ),
          for (final e in stubs.entries) GoRoute(path: e.key, builder: e.value),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            backendProvider.overrideWithValue(backend),
            hostProbeProvider.overrideWithValue(host),
            preferencesRepositoryProvider.overrideWithValue(preferences),
            osIconsProvider.overrideWithValue({}),
            osCatalogueProvider.overrideWithValue(Future.value([])),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            locale: const Locale('en'),
            supportedLocales: const [Locale('en')],
            localizationsDelegates: const [
              TestLocalizationsDelegate(),
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
            ],
          ),
        ),
      );
      await flush(tester);
    }

    testWidgets('navigates to the machines library', (tester) async {
      backend
        ..vms = []
        ..capabilities = {'capabilities': <String, dynamic>{}};
      await openDashboard(
        tester,
        stubs: {
          '/machines': (context, state) =>
              const Scaffold(body: Text('ROUTE /machines')),
        },
      );
      await tester.tap(find.widgetWithText(InkWell, 'Machines'));
      await tester.pumpAndSettle();
      expect(find.text('ROUTE /machines'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('metric values shrink instead of overflowing at 200% scale', (
      tester,
    ) async {
      // Extreme free-space value (VISTA-029 N-3): the FittedBox must scale
      // it down inside the 220px card instead of overflowing or wrapping
      // mid-token.
      host.free = 999950 * 1024 * 1024 * 1024; // ~999.9 TB
      backend
        ..vms = []
        ..capabilities = {'capabilities': <String, dynamic>{}};
      await openDashboard(
        tester,
        stubs: {},
        dashboardBuilder: (context, state) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2.0)),
          child: const DashboardPage(),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('999950.0 GB'), findsOneWidget);
    });

    testWidgets('navigates to the create flow', (tester) async {
      backend.vms = [];
      await openDashboard(
        tester,
        stubs: {
          '/create': (context, state) =>
              const Scaffold(body: Text('ROUTE /create')),
        },
      );
      await tester.tap(find.byKey(const ValueKey('nav.create-machine')));
      await tester.pumpAndSettle();
      expect(find.text('ROUTE /create'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('VmConfigEditorDialog', () {
    /// Drains the async save pipeline, tapping through the semantic
    /// validation warning the media-less fixture trips (QGUI-P0-027)
    /// as soon as the dialog surfaces.
    Future<void> drainSave(WidgetTester tester, {int rounds = 10}) async {
      for (var i = 0; i < rounds; i++) {
        await flush(tester);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        final saveAnyway = find.text('Save anyway');
        if (saveAnyway.evaluate().isNotEmpty) {
          await tester.tap(saveAnyway);
        }
      }
      await flush(tester);
    }

    testWidgets('loads the conf file and saves edits back', (tester) async {
      File('${directory.path}/linux-test.conf')
          .writeAsStringSync(minimalVmConf());
      await open(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) => VmConfigEditorDialog(
                vmName: 'linux-test',
                confPath: '${directory.path}/linux-test.conf',
              ),
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      // loadRaw is real file I/O chained with FakeAsync microtasks;
      // interleave frame pumps and real event-loop time to drain it.
      for (var i = 0; i < 6; i++) {
        await flush(tester);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
      }
      await flush(tester);
      expect(find.text('Edit VM: linux-test'), findsOneWidget);
      await tester.enterText(
        find.byType(TextField).first,
        minimalVmConf(ram: '8G'),
      );
      await tester.tap(find.text('Save'));
      // The atomic save pipeline (temp+verify+backup+rename) is several
      // real file IOs — drainSave's budget covers it, plus the validation
      // dialog tap-through.
      await drainSave(tester);
      expect(
        File('${directory.path}/linux-test.conf').readAsStringSync(),
        contains('ram="8G"'),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('rejects malformed lines and reports the line number', (
      tester,
    ) async {
      final confPath = '${directory.path}/linux-test.conf';
      File(confPath).writeAsStringSync(minimalVmConf());
      await open(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) => VmConfigEditorDialog(
                vmName: 'linux-test',
                confPath: confPath,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      for (var i = 0; i < 6; i++) {
        await flush(tester);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
      }
      await flush(tester);
      await tester.enterText(
        find.byType(TextField).first,
        vmConfContent({'guest_os': 'linux'}, rawLines: ['not a conf line']),
      );
      await tester.tap(find.text('Save'));
      await flush(tester);
      // Save is blocked: the dialog stays open, shows the error and the
      // file on disk is untouched.
      expect(
        find.textContaining('Line 2: expected key="value"'),
        findsOneWidget,
      );
      expect(File(confPath).readAsStringSync(), contains('ram="4G"'));
      // Editing the text dismisses the error.
      await tester.enterText(find.byType(TextField).first, minimalVmConf());
      await flush(tester);
      expect(find.textContaining('expected key='), findsNothing);
    });

    testWidgets('Preview changes shows the pending key diff', (tester) async {
      final confPath = '${directory.path}/linux-test.conf';
      File(confPath)
          .writeAsStringSync(minimalVmConf(extra: {'display': 'sdl'}));
      await open(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) => VmConfigEditorDialog(
                vmName: 'linux-test',
                confPath: confPath,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      // State-based wait, not fixed iterations: the dialog loads the
      // conf through real async IO, and under suite load six 80ms
      // rounds are not a promise. Poll until the editor field shows
      // the loaded conf (non-empty) with a generous ceiling.
      var loaded = false;
      for (var i = 0; i < 40 && !loaded; i++) {
        await flush(tester);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        final field = tester.widgetList<TextField>(find.byType(TextField));
        loaded =
            field.isNotEmpty &&
            (field.first.controller?.text.isNotEmpty ?? false);
      }
      await flush(tester);
      // No edits yet — the preview button only appears while dirty.
      expect(find.text('Preview changes'), findsNothing);
      await tester.enterText(
        find.byType(TextField).first,
        minimalVmConf(ram: '8G', extra: {'ssh_port': '2222'}),
      );
      await flush(tester);
      await tester.tap(find.text('Preview changes'));
      await flush(tester);
      expect(find.text('Pending changes'), findsOneWidget);
      expect(find.text('+ ram="8G"'), findsOneWidget);
      expect(find.text('− ram="4G"'), findsOneWidget);
      expect(find.text('− display="sdl"'), findsOneWidget);
      expect(find.text('+ ssh_port="2222"'), findsOneWidget);
    });

    testWidgets('an external change offers conflict resolution', (
      tester,
    ) async {
      final confPath = '${directory.path}/linux-test.conf';
      File(confPath).writeAsStringSync(minimalVmConf());
      await open(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) => VmConfigEditorDialog(
                vmName: 'linux-test',
                confPath: confPath,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      for (var i = 0; i < 6; i++) {
        await flush(tester);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
      }
      await flush(tester);
      // Simulate an external edit after the editor captured its fingerprint.
      File(confPath).writeAsStringSync(minimalVmConf(ram: '2G'));
      await tester.tap(find.text('Save'));
      // Validation gates BEFORE the conflict check: the media-less
      // fixture's warning must be tapped through whenever it surfaces,
      // then the conflict re-read completes and its dialog appears —
      // the loop is condition-bounded, not fixed-count.
      for (
        var i = 0;
        i < 10 &&
            find.textContaining('changed outside Quickgui').evaluate().isEmpty;
        i++
      ) {
        await flush(tester);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        final saveAnyway = find.text('Save anyway');
        if (saveAnyway.evaluate().isNotEmpty) {
          await tester.tap(saveAnyway);
        }
      }
      expect(find.textContaining('changed outside Quickgui'), findsOneWidget);
      await tester.tap(find.text('Reload from disk'));
      await flush(tester);
      // The editor buffer was replaced by the disk version.
      final field = tester.widget<TextField>(find.byType(TextField).first);
      expect(field.controller?.text, contains('ram="2G"'));
      // The fingerprint was refreshed, so saving now hits no conflict —
      // only the validation warning of the media-less fixture.
      await tester.tap(find.text('Save'));
      await drainSave(tester, rounds: 6);
      expect(File(confPath).readAsStringSync(), contains('ram="2G"'));
      expect(tester.takeException(), isNull);
    });

    // bash identifiers cannot contain '-': the store's saveRaw rejects
    // `my-key=` lines, so the editor must flag them up front instead
    // of letting Save hit an uncaught VmConfigWriteException.
    testWidgets('a dash in a key is rejected before saveRaw throws', (
      tester,
    ) async {
      final confPath = '${directory.path}/linux-test.conf';
      File(confPath).writeAsStringSync(minimalVmConf());
      await open(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) => VmConfigEditorDialog(
                vmName: 'linux-test',
                confPath: confPath,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      for (var i = 0; i < 6; i++) {
        await flush(tester);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
      }
      await flush(tester);
      await tester.enterText(
        find.byType(TextField).first,
        minimalVmConf(rawLines: ['my-key="v"']),
      );
      await tester.tap(find.text('Save'));
      await flush(tester);
      expect(find.textContaining('expected key="value"'), findsWidgets);
      expect(File(confPath).readAsStringSync(), isNot(contains('my-key')));
      expect(tester.takeException(), isNull);
    });

    // Choosing 'Save' in the discard-changes prompt runs _save() — when
    // that save is refused (malformed lines), the pop guard must stay
    // armed or the next close silently drops the edits.
    testWidgets('a refused save-from-close keeps the dirty guard armed', (
      tester,
    ) async {
      final confPath = '${directory.path}/linux-test.conf';
      File(confPath).writeAsStringSync(minimalVmConf());
      await open(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) => VmConfigEditorDialog(
                vmName: 'linux-test',
                confPath: confPath,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      for (var i = 0; i < 6; i++) {
        await flush(tester);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
      }
      await flush(tester);
      // Dirty AND unsavable: 'bogus line' fails key="value" validation.
      await tester.enterText(
        find.byType(TextField).first,
        minimalVmConf(rawLines: ['bogus line']),
      );
      await flush(tester);
      await tester.tap(find.text('Cancel'));
      await flush(tester);
      expect(find.text('Discard unsaved changes?'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Save'),
        ),
      );
      await flush(tester);
      // The save was refused — the editor stays open showing the error.
      expect(find.text('Edit VM: linux-test'), findsOneWidget);
      // A second close attempt must re-prompt, not pop silently.
      await tester.tap(find.text('Cancel'));
      await flush(tester);
      expect(find.text('Discard unsaved changes?'), findsOneWidget);
      expect(find.text('Edit VM: linux-test'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    Future<void> openEditor(WidgetTester tester, String confPath) async {
      File(confPath).writeAsStringSync(minimalVmConf());
      await open(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) => VmConfigEditorDialog(
                vmName: 'linux-test',
                confPath: confPath,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      for (var i = 0; i < 6; i++) {
        await flush(tester);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
      }
      await flush(tester);
    }

    testWidgets('cancelling the validation dialog aborts the save', (
      tester,
    ) async {
      final confPath = '${directory.path}/linux-test.conf';
      await openEditor(tester, confPath);
      final original = File(confPath).readAsStringSync();
      await tester.tap(find.text('Save'));
      // minimalVmConf carries no bootable media — the semantic warning
      // dialog must surface before any write.
      for (
        var i = 0;
        i < 10 && find.text('Save anyway').evaluate().isEmpty;
        i++
      ) {
        await flush(tester);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
      }
      expect(find.text('Save anyway'), findsOneWidget);
      expect(
        find.textContaining('warning(s) in this configuration'),
        findsOneWidget,
      );
      // Keep editing — the write must not happen and the editor
      // stays open.
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Keep editing'),
        ),
      );
      await flush(tester);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      expect(File(confPath).readAsStringSync(), original);
      expect(find.text('Edit VM: linux-test'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('accepting the validation warning completes the save', (
      tester,
    ) async {
      final confPath = '${directory.path}/linux-test.conf';
      await openEditor(tester, confPath);
      await tester.enterText(
        find.byType(TextField).first,
        '${minimalVmConf()}cpu_cores="2"\n',
      );
      await flush(tester);
      await tester.tap(find.text('Save'));
      for (
        var i = 0;
        i < 10 && find.text('Save anyway').evaluate().isEmpty;
        i++
      ) {
        await flush(tester);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
      }
      expect(find.text('Save anyway'), findsOneWidget);
      await tester.tap(find.text('Save anyway'));
      for (
        var i = 0;
        i < 10 && find.text('Edit VM: linux-test').evaluate().isNotEmpty;
        i++
      ) {
        await flush(tester);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
      }
      // The dialog closed and the write landed.
      expect(File(confPath).readAsStringSync(), contains('cpu_cores="2"'));
      expect(tester.takeException(), isNull);
    });
  });

  group('SettingsPage — async dispose gaps', () {
    late ValueNotifier<bool> showPage;

    /// Pumps the page inside a ProviderScope whose home can be swapped
    /// out without disposing the container — models navigating away
    /// while a native picker / file write is still in flight.
    Future<ProviderContainer> openSwitchable(
      WidgetTester tester,
      Widget page,
    ) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      showPage = ValueNotifier(true);
      addTearDown(showPage.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            backendProvider.overrideWithValue(backend),
            hostProbeProvider.overrideWithValue(host),
            backendPreflightProbeProvider.overrideWithValue(
              FakeBackendPreflightProbe(),
            ),
            preferencesRepositoryProvider.overrideWithValue(preferences),
            osIconsProvider.overrideWithValue({}),
            osCatalogueProvider.overrideWithValue(
              Future.value(const <OperatingSystem>[]),
            ),
          ],
          child: ValueListenableBuilder<bool>(
            valueListenable: showPage,
            builder: (context, visible, _) =>
                testApp(home: visible ? page : const SizedBox()),
          ),
        ),
      );
      await flush(tester);
      return ProviderScope.containerOf(
        tester.element(find.byType(SettingsPage)),
      );
    }

    testWidgets('working-directory picker resolving after unmount still '
        'applies the directory', (tester) async {
      final prior = FilePickerPlatform.instance;
      final picker = FakeFilePicker()..directoryGate = Completer<String?>();
      FilePickerPlatform.instance = picker;
      addTearDown(() => FilePickerPlatform.instance = prior);
      final target = Directory.systemTemp.createTempSync('qg-wd-');
      addTearDown(() => target.deleteSync(recursive: true));

      final container = await openSwitchable(tester, const SettingsPage());
      await tester.scrollUntilVisible(
        find.text('Working directory'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(ListTile, 'Working directory'),
          matching: find.byType(TextButton),
        ),
      );
      await tester.pump();
      // Navigate away while the native picker is still in flight.
      showPage.value = false;
      await tester.pump();
      picker.directoryGate!.complete(target.path);
      await tester.pump();
      await flush(tester);
      // The picked directory is still applied — the write is app-scoped.
      expect(container.read(workingDirectoryProvider), target.path);
      expect(tester.takeException(), isNull);
    });

    testWidgets('autostart toggle resolving after unmount does not crash', (
      tester,
    ) async {
      final autostartHome = Directory.systemTemp.createTempSync('qg-auto-');
      addTearDown(() => autostartHome.deleteSync(recursive: true));
      final autostart = _GatedAutostart(autostartHome.path);
      await openSwitchable(tester, SettingsPage(autostart: autostart));
      await tester.scrollUntilVisible(
        find.text('Launch Quickgui at login'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(SwitchListTile, 'Launch Quickgui at login'),
          matching: find.byType(Switch),
        ),
      );
      await tester.pump();
      // Navigate away while the desktop-file write is still in flight.
      showPage.value = false;
      await tester.pump();
      autostart.gate.complete();
      await tester.pump();
      await flush(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('restore-defaults loop resolving after unmount cannot '
        'throw on the activity notifier read', (tester) async {
      // Two non-default prefs put a plain apply before the retention
      // applies — the first parks on the repo gate while the page
      // unmounts, so the retention closure's ref.read runs disposed.
      preferences.store[prefVmDefaultRam] = '8G';
      preferences.store[prefActivityRetentionDays] = 7;
      await openSwitchable(tester, const SettingsPage());
      await tester.tap(find.byTooltip('Restore defaults'));
      await tester.pumpAndSettle();
      preferences.setGate = Completer<void>();
      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      // Navigate away while the first apply's prefs write is in flight.
      showPage.value = false;
      await tester.pump();
      preferences.setGate!.complete();
      await flush(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('update download picker resolving after dialog dismiss '
        'does not crash', (tester) async {
      final picker = FakeFilePicker()..directoryGate = Completer<String?>();
      final prior = FilePickerPlatform.instance;
      FilePickerPlatform.instance = picker;
      addTearDown(() => FilePickerPlatform.instance = prior);
      await open(
        tester,
        const SettingsPage(),
        fullPage: true,
        extraOverrides: [
          latestReleaseProvider.overrideWithValue(
            ({bool includePrerelease = false}) async => (
              version: '9.9.9',
              errorKind: null,
              errorDetail: null,
              notes: '',
              assets: const <ReleaseAsset>[
                (
                  name: 'quickgui-9.9.9-x86_64.appimage',
                  url: 'https://example.com/qg.appimage',
                  size: 0,
                ),
              ],
              prerelease: false,
            ),
          ),
          installChannelProvider.overrideWithValue(InstallChannel.appimage),
        ],
      );
      await tester.scrollUntilVisible(
        find.text('Check for updates'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      // scrollUntilVisible stops at first paint — the button can still
      // sit half-clipped at the viewport edge where tap() misses.
      await tester.ensureVisible(find.text('Check for updates'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check for updates'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download update'));
      await tester.pump();
      // Dismiss the dialog while the native folder picker is in flight.
      await tester.tap(find.text('Dismiss'));
      await tester.pumpAndSettle();
      picker.directoryGate!.complete('/tmp');
      await flush(tester);
      expect(tester.takeException(), isNull);
    });
  });
}

/// Autostart backend whose setEnabled stays in flight until released —
/// models the desktop-file write resolving after the page unmounts.
class _GatedAutostart extends AppAutostart {
  _GatedAutostart(String home) : super(home: home);

  final gate = Completer<void>();

  @override
  Future<void> setEnabled(bool value) => gate.future;
}
