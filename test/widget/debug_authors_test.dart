import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/app/theme/app_theme.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/settings/domain/settings_state.dart';
import 'package:quickgui/features/settings/presentation/settings_page.dart';
import 'package:quickgui/features/settings/providers/settings_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  testWidgets('authors RichText resolved style', (t) async {
    t.view.physicalSize = const Size(1200, 800);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(FakeVirtualizationBackend()),
          hostProbeProvider.overrideWithValue(FakeHostProbe()),
          preferencesRepositoryProvider.overrideWithValue(
            FakePreferencesRepository(),
          ),
          initialSettingsProvider.overrideWithValue(const SettingsState()),
        ],
        child: testApp(theme: AppTheme.light(), home: const SettingsPage()),
      ),
    );
    await t.pump();
    await t.pump();
    // Jump to the bottom like the capture harness does.
    final scrollable = find.byType(Scrollable).last;
    t
        .state<ScrollableState>(scrollable)
        .position
        .jumpTo(t.state<ScrollableState>(scrollable).position.maxScrollExtent);
    await t.pump();
    final rich = find.byType(RichText).last;
    final para = t.renderObject<RenderParagraph>(rich);
    final style = para.text.style;
    debugPrint(
      'fontSize=${style?.fontSize} height=${style?.height} '
      'textScaler=${para.textScaler} size=${para.size}',
    );
    final dts = DefaultTextStyle.of(t.element(rich));
    debugPrint('ctx style fontSize=${dts.style.fontSize}');
  });
}
