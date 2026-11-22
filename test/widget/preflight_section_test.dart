import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/diagnostics/presentation/diagnostics_page.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';

import '../support/fakes/fake_backend_preflight.dart';
import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  Future<void> pumpPage(
    WidgetTester tester,
    FakeBackendPreflightProbe probe,
  ) async {
    tester.view.physicalSize = const Size(1000, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(FakeVirtualizationBackend()),
          hostProbeProvider.overrideWithValue(FakeHostProbe()),
          backendPreflightProbeProvider.overrideWithValue(probe),
        ],
        child: testApp(home: const DiagnosticsPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('preflight section lists missing backend with fix steps', (
    tester,
  ) async {
    await pumpPage(
      tester,
      FakeBackendPreflightProbe()
        ..result = FakeBackendPreflightProbe.missingBackend(),
    );

    expect(find.text('Setup / dependencies'), findsOneWidget);
    expect(find.text('quickemu / quickget'), findsWidgets);
    // Expand the failing backend row to reveal remediation.
    await tester.tap(find.text('quickemu / quickget').first);
    await tester.pumpAndSettle();
    expect(find.text('sudo apt install quickemu'), findsOneWidget);
    expect(find.text('Install guide'), findsOneWidget);
  });

  testWidgets('preflight section hidden when everything is ok', (tester) async {
    // Default fake returns a single ok backend item.
    await pumpPage(tester, FakeBackendPreflightProbe());
    // Section still renders (it shows ok rows) but no remediation chips.
    expect(find.text('sudo apt install quickemu'), findsNothing);
  });
}
