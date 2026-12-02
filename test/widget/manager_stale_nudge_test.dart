// QG-005 — the stale-banner nudge inside Manager._getVms must never
// reach setState on a defunct element, and a lifecycle resume during
// teardown must not resurrect the refresh timer. A hung refresh also
// gets one nudge per generation, not one per 5s tick.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/domain/backend_link.dart';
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
  late Duration savedThreshold;

  setUp(() {
    original = Directory.current;
    directory = Directory.systemTemp.createTempSync('qg-nudge-');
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
    savedThreshold = managerStaleThreshold;
    managerStaleThreshold = Duration.zero;
  });
  tearDown(() {
    managerStaleThreshold = savedThreshold;
    Directory.current = original;
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  Widget app() => ProviderScope(
    overrides: [
      backendProvider.overrideWithValue(backend),
      hostProbeProvider.overrideWithValue(host),
      preferencesRepositoryProvider.overrideWithValue(preferences),
      osIconsProvider.overrideWithValue({}),
    ],
    child: testApp(home: const Manager()),
  );

  testWidgets('a lifecycle resume on a defunct element neither nudges nor '
      'resurrects the refresh timer', (tester) async {
    tester.view.physicalSize = const Size(1600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final state = tester.state(find.byType(Manager)) as dynamic;
    final callsBeforeDispose = backend.inventoryCalls;

    // Hold a refresh open so the in-flight branch is latched, then
    // dispose — the stale threshold is zero so any late `_getVms`
    // would take the nudge path.
    backend.inventoryGate = Completer<void>();
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());

    // Direct delivery on the defunct observer: pre-fix this hits the
    // unguarded `setState` in the nudge and also restarts the timer.
    state.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 12));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(
      backend.inventoryCalls,
      callsBeforeDispose + 1,
      reason: 'only the still-hung refresh may have reached the backend',
    );
    backend.inventoryGate!.complete();
    await tester.pump();
  });

  testWidgets('a hung refresh nudges the stale banner exactly once', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    backend.inventoryGate = Completer<void>();
    // Tick far past the (zeroed) stale threshold repeatedly: the banner
    // appears once and the latch holds across later ticks.
    await tester.pump(const Duration(seconds: 26));
    await tester.pump();
    expect(find.text('Updates paused'), findsOneWidget);
    expect(
      backend.inventoryCalls,
      inInclusiveRange(1, 2),
      reason: 'every tick must hit the in-flight guard',
    );
    expect(tester.takeException(), isNull);

    backend.inventoryGate!.complete();
    await tester.pumpAndSettle();
  });
}
