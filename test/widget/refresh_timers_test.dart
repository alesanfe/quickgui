// QGU-005/QGU-006 — manager refresh-timer semantics, deterministic
// under FakeAsync: periodic cadence, app-lifecycle pause/resume,
// reentry guard while a refresh is slower than the period, cancel on
// dispose, error degradation and freshness across refreshes.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/presentation/list/manager.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';
import '../support/scenarios.dart';

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late Directory directory;
  late Directory original;
  late FakeVirtualizationBackend backend;
  late FakePreferencesRepository preferences;
  late FakeHostProbe host;

  setUp(() {
    original = Directory.current;
    directory = Directory.systemTemp.createTempSync('qg-refresh-');
    Directory.current = directory;
    File('${directory.path}/linux-test.conf')
        .writeAsStringSync(minimalVmConf());
    backend = FakeVirtualizationBackend()
      ..vms = ['linux-test']
      ..capabilities = {
        'capabilities': {'structuredStatus': true},
      }
      ..states = {
        'linux-test': {'state': 'stopped'},
      };
    preferences = FakePreferencesRepository()
      ..store[prefWorkingDirectory] = directory.path
      ..store[prefFirstRunHintShown] = true;
    host = FakeHostProbe()..dir = directory.path;
  });
  tearDown(() {
    Directory.current = original;
    if (directory.existsSync()) directory.deleteSync(recursive: true);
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
    expect(find.text('linux-test'), findsWidgets);
  }

  testWidgets('periodic refresh re-reads the backend every ~5s', (
    tester,
  ) async {
    await open(tester);
    final inventoryAfterOpen = backend.inventoryCalls;
    final listVmsAfterOpen = backend.listVmsCalls;
    expect(inventoryAfterOpen, greaterThan(0));

    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(backend.inventoryCalls, greaterThan(inventoryAfterOpen));
    // Inventory returns empty → the inspect fallback re-lists too.
    expect(backend.listVmsCalls, greaterThan(listVmsAfterOpen));
  });

  testWidgets('app pause suspends refresh; resume restarts it', (tester) async {
    await open(tester);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    final paused = backend.inventoryCalls;

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 12));
    await tester.pumpAndSettle();
    expect(
      backend.inventoryCalls,
      paused,
      reason: 'no refresh may run while the app is paused',
    );

    // Real lifecycle never jumps paused → resumed: it walks back
    // through hidden → inactive (window hidden but process alive).
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(backend.inventoryCalls, greaterThan(paused));
  });

  testWidgets('a refresh slower than the period never overlaps', (
    tester,
  ) async {
    await open(tester);
    final before = backend.inventoryCalls;

    // Hold the next inventory call open: every periodic tick inside
    // the window must hit the _getVmsInFlight guard, not the backend.
    backend.inventoryGate = Completer<void>();
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(milliseconds: 100));
    expect(backend.inventoryCalls, before + 1);

    await tester.pump(const Duration(seconds: 12));
    await tester.pumpAndSettle();
    expect(
      backend.inventoryCalls,
      before + 1,
      reason: 'in-flight refresh must serialize periodic ticks',
    );

    backend.inventoryGate!.complete();
    backend.inventoryGate = null;
    await tester.pumpAndSettle();
  });

  testWidgets('leaving the page cancels the periodic refresh', (tester) async {
    await open(tester);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    final before = backend.inventoryCalls;

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 12));
    await tester.pumpAndSettle();
    expect(
      backend.inventoryCalls,
      before,
      reason: 'dispose must cancel the refresh timer',
    );
  });

  testWidgets('inventory failure degrades to the inspect fallback', (
    tester,
  ) async {
    backend.inventoryError = Exception('registry unavailable');
    await open(tester);
    // The VM still lists — via ListVms + per-VM inspect, not silently
    // dropped and not a crash.
    expect(find.text('linux-test'), findsWidgets);
    expect(backend.listVmsCalls, greaterThan(0));
  });

  testWidgets('a VM appearing between refreshes shows up on the next tick', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('linux-two'), findsNothing);

    File('${directory.path}/linux-two.conf').writeAsStringSync(minimalVmConf());
    backend
      ..vms = ['linux-test', 'linux-two']
      ..states = {
        'linux-test': {'state': 'stopped'},
        'linux-two': {'state': 'stopped'},
      };
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('linux-two'), findsWidgets);
  });
}
