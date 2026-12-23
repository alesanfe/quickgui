// LUKS exposure: the menu surfaces the backend's key rotation only
// for machines whose disk actually carries a LUKS key sidecar, and
// the confirmation explains the full-rewrite cost before the op runs.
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
    directory = Directory.systemTemp.createTempSync('qg-luks-');
    Directory.current = directory;
    File('${directory.path}${Platform.pathSeparator}linux-test.conf')
        .writeAsStringSync('guest_os="linux"\nram="4G"\ndisk_size="32G"\n');
    backend = FakeVirtualizationBackend()
      ..vms = ['linux-test']
      ..capabilities = {
        'capabilities': {'structuredStatus': true, 'diskOps': true},
      }
      ..states = {
        'linux-test': {'state': 'stopped'},
      }
      ..jsonResponses['luks-rekey'] = <String, dynamic>{
        'message': 'disk rekeyed',
      };
    preferences = FakePreferencesRepository()
      ..store[prefWorkingDirectory] = directory.path;
    host = FakeHostProbe()..dir = directory.path;
  });
  tearDown(() {
    Directory.current = original;
    directory.deleteSync(recursive: true);
  });

  /// Creates the encrypted-disk sidecar pair the detection scans for.
  void makeLuks() {
    final vmDir = Directory(
      '${directory.path}${Platform.pathSeparator}linux-test',
    )..createSync(recursive: true);
    File('${vmDir.path}${Platform.pathSeparator}disk.qcow2')
        .writeAsBytesSync(List.filled(1024, 0));
    File('${vmDir.path}${Platform.pathSeparator}disk.qcow2.key')
        .writeAsStringSync('00' * 32);
  }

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

  Future<bool> menuOffers(WidgetTester tester, String label) async {
    await tester.tap(find.byTooltip('More actions').first);
    await tester.pumpAndSettle();
    var item = find.widgetWithText(MenuItemButton, label);
    for (final sub in find.byType(SubmenuButton).evaluate().toList()) {
      if (item.evaluate().isNotEmpty) break;
      await tester.tap(find.byWidget(sub.widget));
      await tester.pumpAndSettle();
      item = find.widgetWithText(MenuItemButton, label);
    }
    final offered = item.evaluate().isNotEmpty;
    if (offered) {
      await tester.ensureVisible(item.first);
      await tester.pumpAndSettle();
      await tester.tap(item.first.hitTestable());
      await tester.pumpAndSettle();
    } else {
      // Close the menu without choosing.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
    }
    return offered;
  }

  group('LUKS key rotation exposure', () {
    testWidgets('the menu hides rotation for a plain qcow2 machine', (
      tester,
    ) async {
      await open(tester);
      expect(await menuOffers(tester, 'Rotate disk encryption key'), isFalse);
    });

    testWidgets('a LUKS machine is offered rotation, which asks first', (
      tester,
    ) async {
      makeLuks();
      await open(tester);
      expect(await menuOffers(tester, 'Rotate disk encryption key'), isTrue);
      // The confirmation explains the rewrite before anything runs.
      expect(find.text('Rotate encryption key?'), findsOneWidget);
      expect(find.textContaining('rewrites the whole disk'), findsOneWidget);
      expect(backend.jsonCalls.any((c) => c.first == 'luks-rekey'), isFalse);
      // Confirming runs the backend op with the conf-scoped args.
      await tester.tap(find.text('Rotate key'));
      await tester.pumpAndSettle();
      final call = backend.jsonCalls.firstWhere((c) => c.first == 'luks-rekey');
      expect(call, contains('--luks-rekey'));
      // The conf travels as the library scan resolved it — an
      // absolute path in this harness, so match the tail rather
      // than the exact element.
      expect(call.any((a) => a.endsWith('linux-test.conf')), isTrue);
    });

    testWidgets('cancelling the confirmation never reaches the backend', (
      tester,
    ) async {
      makeLuks();
      await open(tester);
      expect(await menuOffers(tester, 'Rotate disk encryption key'), isTrue);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(backend.jsonCalls.any((c) => c.first == 'luks-rekey'), isFalse);
    });
  });
}
