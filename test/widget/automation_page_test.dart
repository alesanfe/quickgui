import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/automation/domain/automation_profile.dart';
import 'package:quickgui/features/automation/presentation/automation_page.dart';
import 'package:quickgui/features/automation/providers/automation_providers.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/domain/option.dart';
import 'package:quickgui/features/catalog/domain/version.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_automation_backend.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/harness/test_app.dart';

const _profile = AutomationProfile(os: 'ubuntu', release: '24.04');

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  testWidgets('renders the profile form when quickprovision is available', (
    t,
  ) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          automationAvailableProvider.overrideWith((ref) async => true),
        ],
        child: testApp(home: const AutomationPage()),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Automation'), findsOneWidget);
    expect(find.text('Machine'), findsOneWidget);
    expect(find.text('Operating system'), findsOneWidget);
    expect(find.text('Preview plan'), findsOneWidget);
    expect(find.text('Start automation run'), findsOneWidget);
    // No OS picked yet — actions stay disabled.
    final start = t.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Start automation run'),
    );
    expect(start.onPressed, isNull);
  });

  testWidgets('interactive plan shows the hand-over banner', (t) async {
    await t.pumpWidget(
      testApp(
        home: const Scaffold(
          body: PlanCard(
            plan: ProvisionPlan({
              'provider': 'visual',
              'interactive': true,
              'steps': ['resolve', 'acquire-image', 'prepare', 'launch'],
              'warnings': <String>[],
            }),
            profile: _profile,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Plan — visual'), findsOneWidget);
    expect(find.textContaining('Requires interaction'), findsOneWidget);
    expect(find.textContaining('opens the installer window'), findsOneWidget);
  });

  testWidgets('unattended plan advertises the sealed outcome', (t) async {
    await t.pumpWidget(
      testApp(
        home: const Scaffold(
          body: PlanCard(
            plan: ProvisionPlan({
              'provider': 'nocloud-image',
              'steps': ['resolve', 'launch-install', 'await-install', 'seal'],
              'warnings': <String>[],
            }),
            profile: _profile,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('Fully unattended'), findsOneWidget);
    expect(find.textContaining('Requires interaction'), findsNothing);
  });

  testWidgets('appliance plan advertises the ready-image outcome', (t) async {
    await t.pumpWidget(
      testApp(
        home: const Scaffold(
          body: PlanCard(
            plan: ProvisionPlan({
              'provider': 'appliance-image',
              'steps': ['resolve', 'acquire-image', 'prepare', 'launch'],
              'warnings': <String>[],
            }),
            profile: _profile,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('Boots a ready system'), findsOneWidget);
    expect(find.textContaining('Requires interaction'), findsNothing);
    expect(find.textContaining('Fully unattended'), findsNothing);
  });

  testWidgets('shows the unavailable notice when quickprovision is missing', (
    t,
  ) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          automationAvailableProvider.overrideWith((ref) async => false),
        ],
        child: testApp(home: const AutomationPage()),
      ),
    );
    await t.pumpAndSettle();
    expect(
      find.text('The quickprovision binary was not found on PATH.'),
      findsOneWidget,
    );
    expect(find.text('Machine'), findsNothing);
  });

  testWidgets('autologin switch lands in the generated profile TOML', (
    t,
  ) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          automationBackendProvider.overrideWithValue(FakeAutomationBackend()),
          automationAvailableProvider.overrideWith((ref) async => true),
          // Never resolves: the OS pick schedules an auto-preview that
          // suspends on this provider BEFORE busy/writeProfile — real
          // file IO never completes inside the fake zone, so pending
          // here keeps the form usable instead of spinning forever.
          automationWorkDirProvider.overrideWith(
            (ref) => Completer<String>().future,
          ),
          preferencesRepositoryProvider.overrideWithValue(
            FakePreferencesRepository(),
          ),
          osCatalogueProvider.overrideWithValue(
            Future.value([
              OperatingSystem('Test OS', 'testos')
                ..versions.add(
                  Version('1.0')..options.add(Option('std', 'std')),
                ),
            ]),
          ),
          osIconsProvider.overrideWithValue(const {}),
        ],
        child: testApp(home: const AutomationPage()),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Operating system'));
    await t.pumpAndSettle(const Duration(seconds: 30));
    await t.tap(find.text('Test OS'));
    await t.pumpAndSettle(const Duration(seconds: 30));

    // The switch lives inside the collapsed "Advanced options"
    // disclosure — tap the ExpansionTile itself (the title Text
    // doesn't trigger expansion), letting the scroll settle first.
    final et = find.byType(ExpansionTile);
    await t.ensureVisible(et);
    await t.pumpAndSettle(const Duration(seconds: 30));
    await t.tap(et);
    await t.pumpAndSettle(const Duration(seconds: 30));
    final tile = find.widgetWithText(
      SwitchListTile,
      'Log straight into the desktop',
    );
    await t.ensureVisible(tile);
    await t.pumpAndSettle(const Duration(seconds: 30));
    await t.tap(tile);
    await t.pumpAndSettle(const Duration(seconds: 30));
    expect(t.widget<SwitchListTile>(tile).value, isTrue);

    // The Edit-TOML dialog renders _buildProfile().toToml() — the same
    // document writeProfile would persist — so the flag must be there.
    final editFinder = find.widgetWithText(OutlinedButton, 'Edit TOML');
    await t.ensureVisible(editFinder);
    final edit = t.widget<OutlinedButton>(editFinder);
    edit.onPressed!();
    await t.pumpAndSettle(const Duration(seconds: 30));
    final field = t.widget<TextField>(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
    );
    expect(field.controller!.text, contains('autologin = true'));
  });

  testWidgets('custom check dialog offers typed checks end-to-end', (t) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          automationAvailableProvider.overrideWith((ref) async => true),
          osCatalogueProvider.overrideWithValue(
            Future.value([
              OperatingSystem('Test OS', 'testos')
                ..versions.add(
                  Version('1.0')..options.add(Option('std', 'std')),
                ),
            ]),
          ),
          osIconsProvider.overrideWithValue(const {}),
        ],
        child: testApp(home: const AutomationPage()),
      ),
    );
    await t.pumpAndSettle();
    // Pick the only OS — its single version+option auto-select,
    // which makes the form valid and enables Add custom check.
    await t.tap(find.text('Operating system'));
    await t.pumpAndSettle();
    await t.tap(find.text('Test OS'));
    await t.pumpAndSettle();
    expect(find.text('Test OS'), findsOneWidget); // chip shows the pick
    expect(find.text('Add custom check'), findsOneWidget);
    final addChip = t.widget<ActionChip>(
      find.widgetWithText(ActionChip, 'Add custom check'),
    );
    expect(addChip.onPressed, isNotNull, reason: 'form should be valid');
    // Fire the callback directly — the enabled state is asserted
    // above; this test is about the dialog's contents, not hit-testing
    // inside the scrollable form.
    addChip.onPressed!();
    await t.pump();
    expect(
      find.byType(AlertDialog),
      findsOneWidget,
      reason: 'dialog did not open',
    );
    await t.pumpAndSettle();
    expect(find.text('Custom post-install check'), findsOneWidget);

    // Switch the type to service — the command field swaps for
    // service name + expected state.
    await t.tap(
      find.widgetWithText(DropdownButtonFormField<String>, 'command'),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('service').last);
    await t.pumpAndSettle();
    expect(find.text('Service name'), findsOneWidget);
    expect(find.text('Expected state'), findsOneWidget);

    // Add stays disabled until the required fields are filled.
    var addBtn = t.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Add'),
    );
    expect(addBtn.onPressed, isNull);
    final dlg = find.byType(AlertDialog);
    await t.enterText(
      find.descendant(
        of: dlg,
        matching: find.widgetWithText(TextField, 'Name'),
      ),
      'svc-check',
    );
    await t.enterText(
      find.descendant(
        of: dlg,
        matching: find.widgetWithText(TextField, 'Service name'),
      ),
      'docker',
    );
    await t.pumpAndSettle();
    addBtn = t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Add'));
    expect(addBtn.onPressed, isNotNull);
    await t.tap(find.widgetWithText(FilledButton, 'Add'));
    await t.pumpAndSettle();
    expect(find.text('svc-check'), findsOneWidget);
  });

  testWidgets('coded engine issues gate the Add button live', (t) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          automationAvailableProvider.overrideWith((ref) async => true),
          osCatalogueProvider.overrideWithValue(
            Future.value([
              OperatingSystem('Test OS', 'testos')
                ..versions.add(
                  Version('1.0')..options.add(Option('std', 'std')),
                ),
            ]),
          ),
          osIconsProvider.overrideWithValue(const {}),
        ],
        child: testApp(home: const AutomationPage()),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Operating system'));
    await t.pumpAndSettle();
    await t.tap(find.text('Test OS'));
    await t.pumpAndSettle();
    final addChip = t.widget<ActionChip>(
      find.widgetWithText(ActionChip, 'Add custom check'),
    );
    addChip.onPressed!();
    await t.pump();
    expect(find.byType(AlertDialog), findsOneWidget);
    await t.pumpAndSettle();

    final dlg = find.byType(AlertDialog);
    await t.enterText(
      find.descendant(
        of: dlg,
        matching: find.widgetWithText(TextField, 'Name'),
      ),
      'cmd-check',
    );
    await t.enterText(
      find.descendant(
        of: dlg,
        matching: find.widgetWithText(
          TextField,
          'Command (runs in guest over SSH)',
        ),
      ),
      'true',
    );
    // A negative timeout violates the engine's coded rule — the mirror
    // must surface it and keep Add disabled until fixed.
    await t.enterText(
      find.descendant(
        of: dlg,
        matching: find.widgetWithText(TextField, 'Timeout s'),
      ),
      '-5',
    );
    await t.pumpAndSettle();
    expect(find.textContaining('is negative'), findsOneWidget);
    var addBtn = t.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Add'),
    );
    expect(addBtn.onPressed, isNull);

    await t.enterText(
      find.descendant(
        of: dlg,
        matching: find.widgetWithText(TextField, 'Timeout s'),
      ),
      '30',
    );
    await t.pumpAndSettle();
    expect(find.textContaining('is negative'), findsNothing);
    addBtn = t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Add'));
    expect(addBtn.onPressed, isNotNull);
  });

  // The attach flow reads automationWorkDirProvider.future with no
  // guard — a prefs/backend failure escapes as an unhandled async
  // error instead of a snackbar.
  testWidgets('attach picker surfaces a work-dir failure, not a crash', (
    t,
  ) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          automationAvailableProvider.overrideWith((ref) async => true),
          automationWorkDirProvider.overrideWith(
            (ref) => Future<String>.error(StateError('prefs gone')),
          ),
          osCatalogueProvider.overrideWithValue(Future.value([])),
          osIconsProvider.overrideWithValue(const {}),
        ],
        child: testApp(home: const AutomationPage()),
      ),
    );
    await t.pumpAndSettle();
    final attach = t.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Attach to VM'),
    );
    attach.onPressed!();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.byType(SnackBar), findsOneWidget);
  });
}
