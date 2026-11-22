import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/domain/backend_link.dart';
import 'package:quickgui/features/machines/presentation/list/manager.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

/// ACT-002: a backend that answers the first availability probes then
/// hangs forever — simulates quickemu dying mid-session without the
/// process call ever returning.
class _HangAfterFirstBackend extends FakeVirtualizationBackend {
  int availabilityCalls = 0;

  @override
  Future<bool> checkAvailability() {
    availabilityCalls++;
    if (availabilityCalls > 1) {
      return Completer<bool>().future;
    }
    return Future.value(true);
  }
}

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late Directory directory;
  late Directory original;
  late FakeVirtualizationBackend backend;
  late FakePreferencesRepository preferences;
  late FakeHostProbe host;

  setUp(() {
    original = Directory.current;
    directory = Directory.systemTemp.createTempSync('qg-link-');
    Directory.current = directory;
    File('${directory.path}${Platform.pathSeparator}linux-test.conf')
        .writeAsStringSync('guest_os="linux"\nram="4G"\ndisk_size="32G"\n');
    backend = FakeVirtualizationBackend()
      ..vms = ['linux-test']
      ..capabilities = {
        'capabilities': {'structuredStatus': true},
      }
      ..states = {
        'linux-test': {'state': 'stopped'},
      };
    preferences = FakePreferencesRepository()
      ..store[prefWorkingDirectory] = directory.path;
    host = FakeHostProbe()..dir = directory.path;
  });
  tearDown(() {
    Directory.current = original;
    directory.deleteSync(recursive: true);
  });

  Future<void> open(WidgetTester tester) async {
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
  }

  testWidgets('unreachable backend shows banner, list still scans confs', (
    tester,
  ) async {
    backend.available = false;
    await open(tester);

    expect(find.text('Cannot reach Quickemu'), findsOneWidget);
    // The local conf scan still lists the VM — degraded, not empty.
    expect(find.text('linux-test'), findsWidgets);

    // Backend recovers → next refresh clears the banner.
    backend.available = true;
    await tester.tap(find.byIcon(Icons.refresh).first);
    await tester.pumpAndSettle();
    expect(find.text('Cannot reach Quickemu'), findsNothing);
  });

  testWidgets('hung backend call surfaces the stale banner', (tester) async {
    backend = _HangAfterFirstBackend()
      ..vms = ['linux-test']
      ..capabilities = {
        'capabilities': {'structuredStatus': true},
      }
      // A non-empty inventory keeps the first refresh on the probe +
      // inventory path (one checkAvailability call) so it completes
      // and `_refreshedAt` gets stamped before the hang begins.
      ..inventoryQueue = [
        const VmInventory({
          'linux-test': {'vm': 'linux-test', 'state': 'stopped'},
        }),
      ]
      ..states = {
        'linux-test': {'state': 'stopped'},
      };
    await open(tester);
    expect(find.text('linux-test'), findsWidgets);
    expect(find.text('Updates paused'), findsNothing);

    // Shrink the stale window, then fire two poll cycles (fake clock):
    // the first starts the hung refresh (`_getVmsInFlight` latches),
    // the second hits the skip path which nudges a rebuild once real
    // time — DateTime.now is NOT fake under testWidgets — ages past
    // the threshold.
    managerStaleThreshold = const Duration(milliseconds: 100);
    addTearDown(() => managerStaleThreshold = const Duration(seconds: 15));
    await tester.pump(const Duration(seconds: 11));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    expect(find.text('Updates paused'), findsOneWidget);
    // The last good data stays on screen — stale, not wiped.
    expect(find.text('linux-test'), findsWidgets);
  });
}
