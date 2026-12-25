// QGUI-P0-021: the start gate wired into the manager — process cap
// and host-memory preflight refuse starts with an explanatory dialog
// instead of letting the host swap or spawn unbounded QEMU processes.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/machines/application/start_queue.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/presentation/list/manager.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late Directory directory;
  late Directory original;
  late FakeVirtualizationBackend backend;
  late FakePreferencesRepository preferences;
  late FakeHostProbe host;

  void writeConf(String name, {String ram = '4G', int? sshPort}) {
    final portLine = sshPort == null ? '' : 'ssh_port="$sshPort"\n';
    File('${directory.path}${Platform.pathSeparator}$name.conf')
        .writeAsStringSync(
          'guest_os="linux"\nram="$ram"\ndisk_size="32G"\n$portLine',
        );
  }

  setUp(() {
    original = Directory.current;
    directory = Directory.systemTemp.createTempSync('qg-gate-');
    Directory.current = directory;
    writeConf('linux-test');
    backend = FakeVirtualizationBackend()
      ..vms = ['linux-test']
      ..capabilities = {
        'capabilities': {'structuredStatus': true},
      }
      ..states = {
        'linux-test': {'state': 'stopped'},
      }
      ..jsonResponses['start'] = <String, dynamic>{};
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
    expect(find.text('linux-test'), findsWidgets);
  }

  Future<void> tapStart(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Start the virtual machine').first);
    await tester.pumpAndSettle();
  }

  bool startReachedBackend() =>
      backend.jsonCalls.any((c) => c.first == 'start');

  group('start gate (QGUI-P0-021)', () {
    testWidgets('a start within the limits reaches the backend', (
      tester,
    ) async {
      await open(tester);
      await tapStart(tester);
      expect(find.text('Cannot start the machine'), findsNothing);
      expect(startReachedBackend(), isTrue);
    });

    testWidgets('the process cap refuses the start with the reason', (
      tester,
    ) async {
      // Four machines already running — the default cap — plus the
      // stopped linux-test. Running rows do not offer a start button,
      // so the tap target is unambiguous.
      for (var i = 1; i <= 4; i++) {
        writeConf('busy-$i');
        backend.vms.add('busy-$i');
        backend.states['busy-$i'] = {'state': 'running'};
      }
      await open(tester);
      await tapStart(tester);
      expect(find.text('Cannot start the machine'), findsOneWidget);
      expect(
        find.textContaining('already runs 4 virtual machines'),
        findsOneWidget,
      );
      expect(startReachedBackend(), isFalse);
    });

    testWidgets(
      'a port conflict offers reassignment — accepting rewrites the conf and retries',
      (tester) async {
        writeConf('linux-test', sshPort: 22222);
        host.occupiedTcpPorts = {22222};
        backend.nextFreePort = 22245;
        await open(tester);
        await tapStart(tester);
        expect(find.text('Cannot start the machine'), findsOneWidget);
        expect(startReachedBackend(), isFalse);

        // The reassign action is the conflict-specific offer.
        await tester.tap(find.text('Assign free ports'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        // The conf now carries the registry-assigned port and the
        // retried start passed the gate into the backend.
        final conf = File(
          '${directory.path}${Platform.pathSeparator}linux-test.conf',
        ).readAsStringSync();
        expect(conf, contains('ssh_port="22245"'));
        expect(startReachedBackend(), isTrue);
      },
    );

    testWidgets(
      'an exhausted range reports the failure without touching the conf',
      (tester) async {
        writeConf('linux-test', sshPort: 22222);
        host.occupiedTcpPorts = {22222};
        backend.nextFreePort = null; // range exhausted
        await open(tester);
        await tapStart(tester);
        expect(find.text('Cannot start the machine'), findsOneWidget);
        await tester.tap(find.text('Assign free ports'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final conf = File(
          '${directory.path}${Platform.pathSeparator}linux-test.conf',
        ).readAsStringSync();
        expect(conf, contains('ssh_port="22222"'));
        expect(startReachedBackend(), isFalse);
      },
    );

    testWidgets('the memory preflight refuses a guest that cannot fit', (
      tester,
    ) async {
      // 3 GiB available: a 4G guest plus the 2 GiB reserve cannot fit.
      host.availableMemoryBytes = 3 * 1024 * 1024 * 1024;
      await open(tester);
      await tapStart(tester);
      expect(find.text('Cannot start the machine'), findsOneWidget);
      expect(
        find.textContaining('Not enough memory available'),
        findsOneWidget,
      );
      expect(startReachedBackend(), isFalse);
    });

    testWidgets('a zero cap means uncapped even beyond the default', (
      tester,
    ) async {
      // Regression guard for the hydration barrier: the configured
      // zero must be the value the gate reads, not the default 4
      // the provider holds before the initial load lands.
      preferences.store[prefMaxRunningVms] = 0;
      for (var i = 1; i <= 5; i++) {
        writeConf('busy-$i');
        backend.vms.add('busy-$i');
        backend.states['busy-$i'] = {'state': 'running'};
      }
      await open(tester);
      await tapStart(tester);
      expect(find.text('Cannot start the machine'), findsNothing);
      expect(startReachedBackend(), isTrue);
    });

    testWidgets('a missing ram key skips the preflight but keeps the cap', (
      tester,
    ) async {
      // No ram in the conf — quickemu falls back to its own default,
      // so the gate cannot know the worst case. The honest behaviour
      // is degrading the memory preflight, never inventing a refusal.
      File('${directory.path}${Platform.pathSeparator}linux-test.conf')
          .writeAsStringSync('guest_os="linux"\ndisk_size="32G"\n');
      host.availableMemoryBytes = 512 * 1024 * 1024;
      await open(tester);
      await tapStart(tester);
      expect(find.text('Cannot start the machine'), findsNothing);
      expect(startReachedBackend(), isTrue);
    });

    testWidgets('an occupied configured port refuses the start naming it', (
      tester,
    ) async {
      // QGUI-P1-044: the conf pins ssh to 2222 and something else
      // listens there — qemu would fail the bind deterministically,
      // so the gate refuses before the backend ever runs.
      writeConf('linux-test', sshPort: 2222);
      host.occupiedTcpPorts = {2222};
      await open(tester);
      await tapStart(tester);
      expect(find.text('Cannot start the machine'), findsOneWidget);
      expect(find.textContaining('ssh 2222'), findsOneWidget);
      expect(startReachedBackend(), isFalse);
    });

    testWidgets('a free configured port lets the start through', (
      tester,
    ) async {
      writeConf('linux-test', sshPort: 2222);
      // Occupied elsewhere — the VM's own port is free.
      host.occupiedTcpPorts = {9999};
      await open(tester);
      await tapStart(tester);
      expect(find.text('Cannot start the machine'), findsNothing);
      expect(startReachedBackend(), isTrue);
    });

    testWidgets('a port conflict surfaces before the memory heuristic', (
      tester,
    ) async {
      // Both facts true — the deterministic bind failure must be the
      // reason the user reads, not the worst-case memory estimate.
      writeConf('linux-test', sshPort: 2222);
      host.occupiedTcpPorts = {2222};
      host.availableMemoryBytes = 3 * 1024 * 1024 * 1024;
      await open(tester);
      await tapStart(tester);
      expect(find.textContaining('ssh 2222'), findsOneWidget);
      expect(find.textContaining('Not enough memory'), findsNothing);
    });

    testWidgets('a refused start can wait in the queue', (tester) async {
      // Cap saturated — the dialog must offer the wait, and choosing
      // it enqueues a positioned operation instead of failing.
      for (var i = 1; i <= 4; i++) {
        writeConf('busy-$i');
        backend.vms.add('busy-$i');
        backend.states['busy-$i'] = {'state': 'running'};
      }
      // The queue processor reads the backend inventory, which is
      // independent of the scan fixtures — keep it consistent so the
      // machine exists but the cap stays saturated.
      backend.inventoryResult = VmInventory({
        for (var i = 1; i <= 4; i++)
          'busy-$i': {'vm': 'busy-$i', 'state': 'running', 'ram': '4G'},
        'linux-test': {'vm': 'linux-test', 'state': 'stopped', 'ram': '4G'},
      });
      await open(tester);
      await tapStart(tester);
      expect(find.text('Cannot start the machine'), findsOneWidget);
      expect(find.text('Wait in queue'), findsOneWidget);

      await tester.tap(find.text('Wait in queue'));
      // Bounded pumps, not pumpAndSettle: the queue's tick timer is a
      // periodic that never lets the frame tree settle while entries
      // wait — the snackbar is up long before the first tick anyway.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.textContaining('will start automatically when there is room'),
        findsOneWidget,
      );
      // The cap is still saturated: queued, not launched.
      expect(startReachedBackend(), isFalse);
      // Leave the queue empty so the periodic tick cancels itself
      // instead of outliving the test.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(Manager)),
      );
      for (final entry in container.read(startQueueProvider)) {
        container.read(startQueueProvider.notifier).dequeue(entry.opId);
      }
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('cancelling the refusal enqueues nothing', (tester) async {
      for (var i = 1; i <= 4; i++) {
        writeConf('busy-$i');
        backend.vms.add('busy-$i');
        backend.states['busy-$i'] = {'state': 'running'};
      }
      await open(tester);
      await tapStart(tester);
      expect(find.text('Cannot start the machine'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('will start automatically when there is room'),
        findsNothing,
      );
      expect(startReachedBackend(), isFalse);
    });
  });
}
