import 'dart:async';
import 'dart:io';

import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/presentation/shared/pool_manager_dialog.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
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
    dir = Directory.systemTemp.createTempSync('qg-pool-dlg-');
    backend = FakeVirtualizationBackend();
    preferences = FakePreferencesRepository();
    host = FakeHostProbe()..dir = dir.path;
  });

  tearDown(() {
    dir.deleteSync(recursive: true);
  });

  testWidgets('add-pool picker resolving after close does not crash', (
    tester,
  ) async {
    final prior = FilePickerPlatform.instance;
    final picker = FakeFilePicker()..directoryGate = Completer<String?>();
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = prior);

    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final showDialog = ValueNotifier(true);
    addTearDown(showDialog.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(backend),
          hostProbeProvider.overrideWithValue(host),
          preferencesRepositoryProvider.overrideWithValue(preferences),
          osIconsProvider.overrideWithValue({}),
        ],
        child: ValueListenableBuilder<bool>(
          valueListenable: showDialog,
          builder: (context, visible, _) => testApp(
            home: visible ? const PoolManagerDialog() : const SizedBox(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextButton, 'Add pool'));
    await tester.pump();
    // Close the dialog while the native picker is still in flight.
    showDialog.value = false;
    await tester.pump();
    picker.directoryGate!.complete(dir.path);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // The picked pool is still registered — the write is app-scoped.
    expect(preferences.store[prefExtraLibraryDirs], contains(dir.path));
    expect(tester.takeException(), isNull);
  });
}
