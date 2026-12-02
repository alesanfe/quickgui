import 'dart:async';
import 'dart:io';

import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/create/presentation/create_page.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_file_picker.dart';
import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late Directory dir;
  late FakeVirtualizationBackend backend;
  late FakePreferencesRepository preferences;
  late FakeHostProbe host;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qg-create-page-');
    backend = FakeVirtualizationBackend();
    preferences = FakePreferencesRepository();
    host = FakeHostProbe()..dir = dir.path;
  });

  tearDown(() {
    dir.deleteSync(recursive: true);
  });

  late ValueNotifier<bool> showPage;

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    showPage = ValueNotifier(true);
    addTearDown(showPage.dispose);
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
        child: ValueListenableBuilder<bool>(
          valueListenable: showPage,
          builder: (context, visible, _) =>
              testApp(home: visible ? const CreatePage() : const SizedBox()),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('working-dir picker resolving after dispose does not crash', (
    tester,
  ) async {
    final prior = FilePickerPlatform.instance;
    final picker = FakeFilePicker()..directoryGate = Completer<String?>();
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = prior);

    await open(tester);
    // The button's label is the current working directory.
    await tester.tap(find.text(Directory.current.path));
    await tester.pump();
    // Unmount only the page — the ProviderScope (app container) stays.
    showPage.value = false;
    await tester.pump();
    picker.directoryGate!.complete(dir.path);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  });
}
