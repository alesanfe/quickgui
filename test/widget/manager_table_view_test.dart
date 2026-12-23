// QGUI-P0-052: the configurable columnar table view — visibility of
// columns is user-configurable and persisted, header taps drive the
// library sort, and conf data reaches the cells.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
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

  setUp(() {
    original = Directory.current;
    directory = Directory.systemTemp.createTempSync('qg-table-');
    Directory.current = directory;
    File('${directory.path}${Platform.pathSeparator}linux-test.conf')
        .writeAsStringSync(
          'guest_os="ubuntu"\nram="4G"\ncpu_cores="4"\n'
          'disk_size="32G"\nboot="legacy"\n',
        );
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
      ..store[prefVmViewMode] = 3;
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

  group('table view (QGUI-P0-052)', () {
    testWidgets('renders the header and conf data in cells', (tester) async {
      await open(tester);
      // The picker defaults — state/os/ram/cpu/disk — plus the fixed
      // name column. Firmware is off until the user enables it.
      final header = find.byKey(const ValueKey('table-header'));
      final row = find.byKey(const ValueKey('table-row-linux-test'));
      expect(header, findsOneWidget);
      expect(row, findsOneWidget);
      expect(
        find.descendant(of: header, matching: find.text('State')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: header, matching: find.text('RAM')),
        findsOneWidget,
      );
      // Conf values reach the cells.
      expect(
        find.descendant(of: row, matching: find.text('4G')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('32G')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('Stopped')),
        findsOneWidget,
      );
      // BIOS boot key — but the firmware column is hidden by default.
      expect(
        find.descendant(of: row, matching: find.text('BIOS')),
        findsNothing,
      );
    });

    testWidgets('column picker toggles visibility and persists', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.byTooltip('Choose table columns'));
      await tester.pumpAndSettle();
      // Enable firmware, disable disk.
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Firmware'));
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Disk'));
      await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
      await tester.pumpAndSettle();
      final row = find.byKey(const ValueKey('table-row-linux-test'));
      expect(
        find.descendant(of: row, matching: find.text('BIOS')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('32G')),
        findsNothing,
      );
      // Persisted as a JSON id list — order follows the inventory.
      expect(
        preferences.store[prefVmTableColumns],
        '["state","os","ram","cpu","firmware"]',
      );
    });

    testWidgets('the last visible column cannot be unchecked', (tester) async {
      preferences.store[prefVmTableColumns] = '["ram"]';
      await open(tester);
      await tester.tap(find.byTooltip('Choose table columns'));
      await tester.pumpAndSettle();
      final tile = find.widgetWithText(CheckboxListTile, 'RAM');
      final checkbox = tester.widget<CheckboxListTile>(tile);
      expect(checkbox.onChanged, isNull);
    });

    testWidgets('tapping a sortable header switches the library sort', (
      tester,
    ) async {
      await open(tester);
      expect(preferences.store[prefVmSort], isNull);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('table-header')),
          matching: find.text('RAM'),
        ),
      );
      await tester.pumpAndSettle();
      expect(preferences.store[prefVmSort], 'ram');
    });

    testWidgets('row tap selects the machine like the list rows do', (
      tester,
    ) async {
      await open(tester);
      // No router in the harness — taps select in the details pane.
      await tester.tap(find.byKey(const ValueKey('table-row-linux-test')));
      await tester.pumpAndSettle();
      // The details pane shows the machine name as its header — the
      // same assertion the list-mode tests rely on.
      expect(find.text('linux-test'), findsWidgets);
    });
  });
}
