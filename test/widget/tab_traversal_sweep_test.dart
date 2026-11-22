import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/activity/presentation/activity_page.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/application/ports/vm_config_store.dart';
import 'package:quickgui/features/machines/presentation/details/vm_settings_page.dart';
import 'package:quickgui/features/machines/presentation/list/manager.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/features/settings/domain/settings_state.dart';
import 'package:quickgui/features/settings/presentation/settings_page.dart';
import 'package:quickgui/features/settings/providers/settings_providers.dart';
import 'package:quickgui/features/settings/providers/update_check_providers.dart';
import 'package:quickgui/infrastructure/networking/quickgui_releases.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

class _Store implements VmConfigStore {
  @override
  Future<String> loadRaw(String confPath) async => 'guest_os="linux"\n';

  @override
  String? read(String confPath, String key) => null;

  @override
  Map<String, String?> readKeys(String confPath, Iterable<String> keys) => {
    for (final k in keys) k: null,
  };

  @override
  void write(String confPath, String key, String value) {}

  @override
  void writeAll(String confPath, Map<String, String> entries) {}

  @override
  void delete(String confPath, String key) {}

  @override
  Future<void> saveRaw(String confPath, String content) async {}
}

/// Sends [tabs] Tab key events and returns how many times the
/// primary focus node actually changed. A pane with a broken
/// traversal keeps the same node (moves = 0/1); a healthy pane
/// cycles through several.
Future<int> _tabMoves(WidgetTester tester, {int tabs = 14}) async {
  var moved = 0;
  String? last;
  for (var i = 0; i < tabs; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final desc = FocusManager.instance.primaryFocus?.toStringShort() ?? '';
    if (desc != last) moved++;
    last = desc;
  }
  return moved;
}

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  testWidgets('ActivityPage: Tab traverses history controls', (tester) async {
    // Timestamps must stay inside the ACT-001 retention window —
    // fixed dates eventually age out and the entries never restore.
    final end = DateTime.now().toUtc();
    final start = end.subtract(const Duration(minutes: 5)).toIso8601String();
    final endIso = end.toIso8601String();
    final prefs = FakePreferencesRepository()
      ..store['activityHistory'] = [
        '{"kind":"start","target":"ok-vm","startedAt":"$start","completedAt":"$endIso","status":"succeeded","message":"m"}',
        '{"kind":"stop","target":"bad-vm","startedAt":"$start","completedAt":"$endIso","status":"failed","message":"m","retryable":true,"failureCode":"X"}',
        '{"kind":"delete","target":"gone-vm","startedAt":"$start","completedAt":"$endIso","status":"cancelled","message":"m"}',
      ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [preferencesRepositoryProvider.overrideWithValue(prefs)],
        child: testApp(home: const ActivityPage()),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    expect(await _tabMoves(tester), greaterThan(2));
    expect(FocusManager.instance.primaryFocus, isNotNull);
  });

  testWidgets('SettingsPage: Tab traverses preference controls', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          preferencesRepositoryProvider.overrideWithValue(
            FakePreferencesRepository(),
          ),
          hostProbeProvider.overrideWithValue(FakeHostProbe()),
          // The version tile probes QuickemuBackend.version — a real
          // backend would spawn a process with a 15-min timeout that
          // outlives FakeAsync.
          backendProvider.overrideWithValue(FakeVirtualizationBackend()),
          initialSettingsProvider.overrideWithValue(const SettingsState()),
          // The page checks GitHub for updates on load — a real
          // HttpClient against api.github.com would leave pending
          // timers inside FakeAsync.
          latestReleaseProvider.overrideWithValue(
            ({bool includePrerelease = false}) async => (
              version: '0.0.0',
              errorKind: null,
              errorDetail: null,
              notes: '',
              assets: const <ReleaseAsset>[],
              prerelease: false,
            ),
          ),
        ],
        child: testApp(home: const SettingsPage()),
      ),
    );
    // Drain real-time timers the page may have armed (probes,
    // one-shot refreshes) so FakeAsync ends clean.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 12)),
    );
    await tester.pumpAndSettle();

    expect(await _tabMoves(tester), greaterThan(2));
    expect(FocusManager.instance.primaryFocus, isNotNull);
  });

  testWidgets('Manager list: Tab traverses the library pane', (tester) async {
    final original = Directory.current;
    final dir = Directory.systemTemp.createTempSync('qg-trav-');
    Directory.current = dir;
    addTearDown(() => Directory.current = original);
    File('${dir.path}${Platform.pathSeparator}linux-test.conf')
        .writeAsStringSync('guest_os="linux"\nram="4G"\n');
    final backend = FakeVirtualizationBackend()
      ..vms = ['linux-test']
      ..states = {
        'linux-test': {'state': 'stopped'},
      };
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(backend),
          hostProbeProvider.overrideWithValue(FakeHostProbe()),
          preferencesRepositoryProvider.overrideWithValue(
            FakePreferencesRepository(),
          ),
          osIconsProvider.overrideWithValue({}),
        ],
        child: testApp(home: const Manager()),
      ),
    );
    await tester.pumpAndSettle();

    expect(await _tabMoves(tester), greaterThan(2));
    expect(FocusManager.instance.primaryFocus, isNotNull);
  });

  testWidgets('VmSettingsPage: Tab traverses editor sections', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vmConfigStoreProvider.overrideWithValue(_Store()),
          preferencesRepositoryProvider.overrideWithValue(
            FakePreferencesRepository(),
          ),
          hostProbeProvider.overrideWithValue(FakeHostProbe()),
          vmLibraryProvider.overrideWith((ref) async => const []),
        ],
        child: testApp(home: const VmSettingsPage(vmName: 'example')),
      ),
    );
    await tester.pumpAndSettle();

    expect(await _tabMoves(tester), greaterThan(2));
    expect(FocusManager.instance.primaryFocus, isNotNull);
  });
}
