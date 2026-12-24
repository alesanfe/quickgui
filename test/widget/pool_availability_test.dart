import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/presentation/list/manager.dart';
import 'package:quickgui/features/machines/presentation/shared/pool_manager_dialog.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

/// QGUI-P0-062: a registered pool whose directory cannot be read must
/// surface as unavailable — in the library banner and in the pool
/// manager — instead of silently dropping its machines.
void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late Directory directory;
  late Directory original;
  late FakeVirtualizationBackend backend;
  late FakePreferencesRepository preferences;
  late FakeHostProbe host;

  /// A path inside the temp dir that never gets created — the
  /// unavailable pool. Using a child of the temp dir keeps the test
  /// hermetic even on hosts where a stray /nonexistent exists.
  late String missingPool;

  setUp(() {
    original = Directory.current;
    directory = Directory.systemTemp.createTempSync('qg-pool-avail-');
    Directory.current = directory;
    File('${directory.path}${Platform.pathSeparator}linux-test.conf')
        .writeAsStringSync('guest_os="linux"\nram="4G"\ndisk_size="32G"\n');
    missingPool = '${directory.path}${Platform.pathSeparator}unmounted-drive';
    backend = FakeVirtualizationBackend()
      ..vms = ['linux-test']
      ..states = {
        'linux-test': {'state': 'stopped'},
      };
    preferences = FakePreferencesRepository()
      ..store[prefWorkingDirectory] = directory.path
      ..store[prefExtraLibraryDirs] = jsonEncode([missingPool]);
    host = FakeHostProbe()
      ..dir = directory.path
      // Existence is a probe concern — the fake reports everything
      // present except explicitly missing dirs, so the unavailable
      // pool is exactly the one the test names.
      ..missingDirs = {missingPool};
  });

  tearDown(() {
    Directory.current = original;
    directory.deleteSync(recursive: true);
  });

  testWidgets('library surfaces unavailable pools instead of hiding them', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(backend),
          hostProbeProvider.overrideWithValue(host),
          preferencesRepositoryProvider.overrideWithValue(preferences),
          osIconsProvider.overrideWithValue({}),
        ],
        child: testApp(home: const Manager()),
      ),
    );
    await tester.pumpAndSettle();

    // The banner names the unavailable pool and explains that nothing
    // was deleted; the machine from the healthy primary pool still
    // scans normally.
    expect(find.textContaining('unmounted-drive'), findsWidgets);
    expect(find.textContaining('nothing has been deleted'), findsOneWidget);
    expect(find.text('linux-test'), findsWidgets);

    // The action opens the pool manager.
    await tester.tap(find.text('Manage pools'));
    await tester.pumpAndSettle();
    expect(find.text('Storage pools'), findsOneWidget);
    expect(find.textContaining('location unavailable'), findsOneWidget);
  });

  testWidgets('pool manager flags unavailable pools and keeps healthy ones', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(backend),
          hostProbeProvider.overrideWithValue(host),
          preferencesRepositoryProvider.overrideWithValue(preferences),
          osIconsProvider.overrideWithValue({}),
        ],
        child: testApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  onPressed: () => PoolManagerDialog.show(context),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // The missing pool carries the unavailable explanation and the
    // warning icon; the primary pool stays normal.
    expect(find.textContaining('location unavailable'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_outlined), findsOneWidget);
    expect(find.textContaining('(primary)'), findsOneWidget);

    // Removal of the registration stays available — cleaning up a dead
    // mount point is exactly the action the state exists for. The
    // button carries its label as tooltip, not visible text.
    expect(find.byTooltip('Remove pool from the library'), findsOneWidget);
  });

  testWidgets('no banner when every pool is readable', (tester) async {
    // Re-seed without the missing pool — only the primary remains.
    preferences.store[prefExtraLibraryDirs] = jsonEncode(const <String>[]);
    tester.view.physicalSize = const Size(1600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(backend),
          hostProbeProvider.overrideWithValue(host),
          preferencesRepositoryProvider.overrideWithValue(preferences),
          osIconsProvider.overrideWithValue({}),
        ],
        child: testApp(home: const Manager()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Manage pools'), findsNothing);
    expect(find.textContaining('nothing has been deleted'), findsNothing);
  });
}
