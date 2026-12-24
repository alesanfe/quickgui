import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/settings/presentation/settings_page.dart';
import 'package:quickgui/features/settings/providers/ui_preferences_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_backend_preflight.dart';
import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

void main() {
  late FakePreferencesRepository prefs;

  setUpAll(() async {
    await TestLocalizationsDelegate.preload();
  });

  setUp(() {
    prefs = FakePreferencesRepository();
  });

  Widget app() => ProviderScope(
    overrides: [
      backendProvider.overrideWithValue(
        FakeVirtualizationBackend()..available = true,
      ),
      hostProbeProvider.overrideWithValue(FakeHostProbe()),
      backendPreflightProbeProvider.overrideWithValue(
        FakeBackendPreflightProbe(),
      ),
      preferencesRepositoryProvider.overrideWithValue(prefs),
    ],
    child: testApp(home: const SettingsPage()),
  );

  Future<void> scrollTo(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(
      find.text(text),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('close-to-tray tile toggles the preference', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await scrollTo(tester, 'Close to the system tray');
    final tile = find.ancestor(
      of: find.text('Close to the system tray'),
      matching: find.byType(SwitchListTile),
    );
    expect(tile, findsOneWidget);
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(prefs.store['closeToTray'], isTrue);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(prefs.store['closeToTray'], isFalse);
  });

  testWidgets('initial-view dropdown writes a validated choice', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await scrollTo(tester, 'Initial view');
    final tile = find.ancestor(
      of: find.text('Initial view'),
      matching: find.byType(ListTile),
    );
    expect(tile, findsOneWidget);

    final dropdown = find.descendant(
      of: tile,
      matching: find.byType(DropdownButton<String>),
    );
    expect(dropdown, findsOneWidget);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Machines').last);
    await tester.pumpAndSettle();

    expect(prefs.store['initialView'], 'machines');
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsPage)),
    );
    expect(container.read(uiPreferencesProvider).initialView, 'machines');
  });
}
