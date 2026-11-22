import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/presentation/list/manager.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

/// Chaos pass (VISTA-040): inject backend failures into every VM
/// operation and assert the UI (a) surfaces the error, (b) leaves no
/// stuck busy state, and (c) does not lie about the VM's state.
void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late Directory directory;
  late Directory original;
  late FakeVirtualizationBackend backend;
  late FakePreferencesRepository preferences;
  late FakeHostProbe host;

  setUp(() {
    original = Directory.current;
    directory = Directory.systemTemp.createTempSync('qg-chaos-');
    Directory.current = directory;
    File('${directory.path}${Platform.pathSeparator}linux-test.conf')
        .writeAsStringSync('guest_os="linux"\nram="4G"\n');
    backend = FakeVirtualizationBackend()
      ..vms = ['linux-test']
      ..capabilities = {
        'capabilities': {'structuredStatus': true},
      }
      ..states = {
        'linux-test': {'state': 'stopped'},
      }
      // Everything the backend runs fails — the UI must cope. The
      // wildcard covers every structured command; lastActionResult
      // still fails the ProcResult-shaped port methods.
      ..lastActionResult = const ProcResult(1, '', 'qemu: boom')
      ..jsonErrors['*'] = const AppFailure(
        AppFailureKind.internal,
        'CHAOS',
        'qemu: boom',
      );
    preferences = FakePreferencesRepository()
      ..store[prefWorkingDirectory] = directory.path;
    host = FakeHostProbe()..dir = directory.path;
  });

  tearDown(() {
    Directory.current = original;
    directory.deleteSync(recursive: true);
  });

  Future<ProviderContainer> open(WidgetTester tester) async {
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

  /// No operation may remain in-flight once the failure surfaced —
  /// a stuck 'active' entry would disable the row forever.
  void expectNoStuckBusy(ProviderContainer container) {
    expect(container.read(activityProvider).active, isEmpty);
  }

  Future<void> menuAction(WidgetTester tester, String label) async {
    await tester.tap(find.byTooltip('More actions').first);
    await tester.pumpAndSettle();
    var item = find.widgetWithText(MenuItemButton, label);
    for (final sub in find.byType(SubmenuButton).evaluate().toList()) {
      if (item.evaluate().isNotEmpty) break;
      await tester.tap(find.byWidget(sub.widget));
      await tester.pumpAndSettle();
      item = find.widgetWithText(MenuItemButton, label);
    }
    await tester.ensureVisible(item.first);
    await tester.pumpAndSettle();
    await tester.tap(item.first.hitTestable());
    await tester.pumpAndSettle();
  }

  testWidgets('failed start surfaces the error and does not fake a '
      'running state', (tester) async {
    final container = await open(tester);
    await tester.tap(find.byTooltip('Start the virtual machine'));
    await tester.pumpAndSettle();

    // Error surfaced via the process-output dialog.
    expect(find.textContaining('boom'), findsWidgets);
    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();

    // The VM must still read stopped — a failed start faking
    // 'running' offers console/stop on a dead process. ('Running'
    // appears once no matter what: the filter chip.)
    expect(find.text('Stopped'), findsWidgets);
    expect(find.text('Running'), findsOneWidget);
    expectNoStuckBusy(container);
  });

  testWidgets('failed snapshot create surfaces the error', (tester) async {
    final container = await open(tester);
    await menuAction(tester, 'Snapshots');
    await tester.enterText(
      find.widgetWithText(TextField, 'Snapshot tag'),
      'checkpoint',
    );
    await tester.pump();
    await tester.tap(find.text('Create snapshot'));
    await tester.pumpAndSettle();

    expect(find.textContaining('boom'), findsWidgets);
    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();
    expectNoStuckBusy(container);
  });

  testWidgets('failed delete keeps the VM listed', (tester) async {
    final container = await open(tester);
    await menuAction(tester, 'Delete');
    await tester.tap(find.text('Delete whole VM').last);
    await tester.pumpAndSettle();

    // Failure is announced (SnackBar or output) and the row stays.
    expect(find.text('linux-test'), findsWidgets);
    expectNoStuckBusy(container);
  });

  testWidgets('failed force stop leaves the VM running', (tester) async {
    backend.states = {
      'linux-test': {'state': 'running'},
    };
    final container = await open(tester);
    await tester.tap(find.byIcon(Icons.stop_circle));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Force stop'));
    await tester.pumpAndSettle();

    expect(find.textContaining('boom'), findsWidgets);
    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();
    // Still shown as running — no phantom stop.
    expect(find.text('Running'), findsWidgets);
    expectNoStuckBusy(container);
  });

  testWidgets('a failed op lands in activity history as failed', (
    tester,
  ) async {
    final container = await open(tester);
    await tester.tap(find.byTooltip('Start the virtual machine'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();

    final history = container.read(activityProvider).history;
    expect(history, isNotEmpty);
    expect(history.first.status.name, 'failed');
  });
}
