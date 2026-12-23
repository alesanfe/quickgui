import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/create/presentation/create_wizard_page.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late FakeVirtualizationBackend backend;
  late FakePreferencesRepository preferences;
  late FakeHostProbe host;

  setUp(() {
    backend = FakeVirtualizationBackend();
    preferences = FakePreferencesRepository();
    host = FakeHostProbe()..dir = Directory.systemTemp.path;
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(backend),
          hostProbeProvider.overrideWithValue(host),
          preferencesRepositoryProvider.overrideWithValue(preferences),
          osIconsProvider.overrideWithValue({}),
          osCatalogueProvider.overrideWithValue(
            Future.value(const <OperatingSystem>[]),
          ),
        ],
        child: testApp(home: const CreateWizardPage()),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('renders the five steps with the origin choice', (tester) async {
    await open(tester);
    for (final title in [
      'Origin',
      'System',
      'Resources',
      'Integration',
      'Review',
    ]) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('Download with quickget'), findsOneWidget);
    expect(find.text('Import a disk image'), findsOneWidget);
  });

  testWidgets('import origin advances to the system guidance', (tester) async {
    await open(tester);
    await tester.tap(find.text('Import a disk image'));
    await tester.pump();
    // The Stepper keeps every step's controls in the tree inside
    // collapsed cross-fades — hitTestable picks the visible Continue
    // once the expand animation has finished.
    await tester.tap(find.text('Continue').hitTestable().first);
    await tester.pumpAndSettle();
    expect(
      find.text('You will pick the disk image at the end.'),
      findsOneWidget,
    );
  });

  testWidgets('resources step shows profile and conf fields', (tester) async {
    await open(tester);
    await tester.tap(find.text('Import a disk image'));
    await tester.pump();
    await tester.tap(find.text('Continue').hitTestable().first); // → System
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue').hitTestable().first); // → Resources
    await tester.pumpAndSettle();
    expect(find.text('Profile'), findsWidgets);
    expect(find.text('RAM'), findsOneWidget);
    expect(find.text('CPU cores'), findsOneWidget);
    expect(find.text('Disk size'), findsOneWidget);
  });

  testWidgets('Back from step 1 lands focus on surviving controls', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Continue').hitTestable().first); // → System
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back').hitTestable().first); // → Origin
    await tester.pumpAndSettle();
    // ACC-02: the Back button no longer exists on step 0 — focus must
    // land on the step container (Tab walks in from there), not stay
    // stranded on a removed widget.
    final focused = FocusManager.instance.primaryFocus?.context?.widget;
    expect(
      focused is Focus && focused.debugLabel == 'create-wizard-step',
      isTrue,
      reason: 'focus stranded on the removed Back button',
    );
  });

  group('QGUI-P0-017 draft persistence', () {
    String draftJson({
      int step = 2,
      bool importImage = false,
      String? osCode,
      String? version,
      String ram = '8G',
      String disk = '128G',
    }) {
      final osPart = osCode == null ? '' : '"os":"$osCode",';
      final versionPart = version == null ? '' : '"version":"$version",';
      return '{"v":1,"step":$step,"import":$importImage,$osPart$versionPart'
          '"profile":"linux","profileAuto":false,"ram":"$ram","cores":"6",'
          '"disk":"$disk","viewer":"","startAfter":true,'
          '"savedAt":"2026-01-02T03:04:05.000Z"}';
    }

    testWidgets('discrete choices persist the draft to preferences', (
      tester,
    ) async {
      await open(tester);
      expect(preferences.store['createWizardDraft'], isNull);
      await tester.tap(find.text('Import a disk image'));
      await tester.pump();
      // The write is unawaited — let the microtask queue flush.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      final stored = preferences.store['createWizardDraft'] as String?;
      expect(stored, isNotNull);
      expect(stored, contains('"import":true'));
    });

    testWidgets('a stored draft restores state and shows the banner', (
      tester,
    ) async {
      preferences.store['createWizardDraft'] = draftJson();
      await open(tester);
      // Restoration is async (prefs + catalogue) — drain microtasks.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(
        find.text('Draft restored from your previous session'),
        findsOneWidget,
      );
      expect(find.text('Discard draft'), findsOneWidget);
    });

    testWidgets('a draft whose OS left the catalogue flags the mismatch', (
      tester,
    ) async {
      // The harness catalogue is empty — any osCode fails to resolve.
      preferences.store['createWizardDraft'] = draftJson(
        osCode: 'ubuntu',
        version: '24.04',
      );
      await open(tester);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(
        find.text(
          'Draft restored — the catalogue changed, review the system selection',
        ),
        findsOneWidget,
      );
    });

    testWidgets('discard wipes the stored draft and resets the wizard', (
      tester,
    ) async {
      preferences.store['createWizardDraft'] = draftJson();
      await open(tester);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      await tester.tap(find.text('Discard draft'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(preferences.store['createWizardDraft'], isNull);
      expect(find.text('Discard draft'), findsNothing);
    });

    testWidgets('corrupt drafts are dropped instead of half-restored', (
      tester,
    ) async {
      preferences.store['createWizardDraft'] = '{broken json';
      await open(tester);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      // No banner, no crash — and the corrupt value is cleared so it
      // does not shadow every future session.
      expect(find.text('Discard draft'), findsNothing);
      expect(preferences.store['createWizardDraft'], isNull);
    });
  });
}
