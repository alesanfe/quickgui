import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/presentation/list/manager.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

/// QGUI-P0-062: the same machine name in two pools resolves to the
/// first pool everywhere — the copy in the later pool is shadowed,
/// not lost, and the banner says so instead of the duplicate silently
/// hijacking actions or vanishing.
void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late Directory directory;
  late Directory original;
  late FakeVirtualizationBackend backend;
  late FakePreferencesRepository preferences;
  late FakeHostProbe host;
  late String extraPool;

  void writeConf(String dir, String name, {String ram = '4G'}) {
    File('$dir${Platform.pathSeparator}$name.conf')
        .writeAsStringSync('guest_os="linux"\nram="$ram"\ndisk_size="32G"\n');
  }

  setUp(() {
    original = Directory.current;
    directory = Directory.systemTemp.createTempSync('qg-pool-dup-');
    Directory.current = directory;
    extraPool = '${directory.path}${Platform.pathSeparator}extra-pool';
    Directory(extraPool).createSync();
    // The SAME machine name in the primary pool and the extra pool.
    writeConf(directory.path, 'linux-test');
    writeConf(extraPool, 'linux-test', ram: '8G');
    writeConf(extraPool, 'unique-to-extra');
    backend = FakeVirtualizationBackend()
      ..vms = ['linux-test', 'unique-to-extra']
      ..states = {
        'linux-test': {'state': 'stopped'},
        'unique-to-extra': {'state': 'stopped'},
      };
    preferences = FakePreferencesRepository()
      ..store[prefWorkingDirectory] = directory.path
      ..store[prefExtraLibraryDirs] = jsonEncode([extraPool]);
    host = FakeHostProbe()..dir = directory.path;
  });

  tearDown(() {
    Directory.current = original;
    directory.deleteSync(recursive: true);
  });

  Future<ProviderContainer> pump(WidgetTester tester) async {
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
    return ProviderScope.containerOf(tester.element(find.byType(Manager)));
  }

  testWidgets('the library keeps the first-pool copy only', (tester) async {
    final container = await pump(tester);
    final machines = await container.read(vmLibraryProvider.future);
    // Two linux-test confs exist on disk — one entry survives, and it
    // is the primary pool's (ram 4G, not the extra pool's 8G).
    expect(machines.where((m) => m.name == 'linux-test'), hasLength(1));
    final winner = machines.firstWhere((m) => m.name == 'linux-test');
    expect(winner.values['ram'], '4G');
    expect(winner.pool, directory.path);
    // The non-duplicated machine in the extra pool is unaffected.
    expect(machines.where((m) => m.name == 'unique-to-extra'), hasLength(1));
  });

  testWidgets('the shadowed copy surfaces with both pools', (tester) async {
    final container = await pump(tester);
    final shadowed = await container.read(shadowedLibraryVmsProvider.future);
    expect(shadowed, hasLength(1));
    expect(shadowed.single.name, 'linux-test');
    expect(shadowed.single.winningPool, directory.path);
    expect(shadowed.single.shadowedPool, extraPool);
  });

  testWidgets('the banner names the duplicated machine', (tester) async {
    await pump(tester);
    expect(find.textContaining('Duplicated machine name'), findsOneWidget);
    expect(find.textContaining('linux-test'), findsWidgets);
  });

  testWidgets('no duplicates means no banner and an empty surface', (
    tester,
  ) async {
    // Remove the duplicate — only the primary copy remains.
    File('$extraPool${Platform.pathSeparator}linux-test.conf').deleteSync();
    final container = await pump(tester);
    expect(find.textContaining('Duplicated machine name'), findsNothing);
    final shadowed = await container.read(shadowedLibraryVmsProvider.future);
    expect(shadowed, isEmpty);
  });

  testWidgets('a broken first-pool copy neither wins nor shadows', (
    tester,
  ) async {
    // The primary pool's linux-test loses its guest_os — the library
    // scan drops it, so the extra pool's VALID copy is the one that
    // claims the name. There is no conflict to surface: shadowing a
    // valid machine behind a broken conf would be the phantom version
    // of exactly what this surface exists to prevent.
    File('${directory.path}${Platform.pathSeparator}linux-test.conf')
        .writeAsStringSync('ram="4G"\n');
    final container = await pump(tester);
    final shadowed = await container.read(shadowedLibraryVmsProvider.future);
    expect(shadowed, isEmpty);
    final machines = await container.read(vmLibraryProvider.future);
    final winner = machines.firstWhere((m) => m.name == 'linux-test');
    expect(winner.values['ram'], '8G');
    expect(winner.pool, extraPool);
  });
}
