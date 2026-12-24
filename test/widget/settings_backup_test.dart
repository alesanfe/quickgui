import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/settings/domain/settings_backup.dart';
import 'package:quickgui/features/settings/presentation/settings_page.dart';
import 'package:quickgui/features/settings/providers/settings_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_backend_preflight.dart';
import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

void main() {
  late Directory backupsDir;
  late FakePreferencesRepository prefs;

  setUpAll(() async {
    await TestLocalizationsDelegate.preload();
  });

  setUp(() {
    backupsDir = Directory.systemTemp.createTempSync('qgui-bak-widget');
    prefs = FakePreferencesRepository();
  });

  tearDown(() {
    if (backupsDir.existsSync()) backupsDir.deleteSync(recursive: true);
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
      settingsBackupsDirProvider.overrideWithValue(backupsDir),
    ],
    child: testApp(home: const SettingsPage()),
  );

  String backupJson(Map<String, Object?> values) => encodeSettingsBackup(
    values,
    appVersion: '2.0.0',
    createdAt: DateTime.utc(2024),
  );

  File seedBackup(String name, Map<String, Object?> values) {
    backupsDir.createSync(recursive: true);
    return File('${backupsDir.path}/settings-backup-$name.json')
      ..writeAsStringSync(backupJson(values));
  }

  Future<void> openBackupSection(WidgetTester tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Automatic backups'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the backup section surfaces export, import and snapshots', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    // The settings ListView culls children outside the viewport — a
    // tile scrolled out of view is not in the tree at all, so each
    // one is asserted right after its own scroll into view.
    for (final title in [
      'Export settings',
      'Import settings',
      'Automatic backups',
    ]) {
      await tester.scrollUntilVisible(
        find.text(title),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
    }
  });

  testWidgets('the automatic backups dialog reports the empty state', (
    tester,
  ) async {
    await openBackupSection(tester);
    await tester.tap(find.text('Automatic backups'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No automatic backups yet'), findsOneWidget);
  });

  testWidgets('snapshots list with size and date; deletion refreshes', (
    tester,
  ) async {
    seedBackup('2024-01-01', {'workingDirectory': '/vms'});
    seedBackup('2024-01-02', {'workingDirectory': '/vms2'});
    await openBackupSection(tester);
    await tester.tap(find.text('Automatic backups'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Restore this backup'), findsNWidgets(2));
    expect(find.byTooltip('Delete this backup'), findsNWidgets(2));

    await tester.tap(find.byTooltip('Delete this backup').first);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Delete this backup'), findsOneWidget);
    // One file really left on disk — the list is not cosmetic.
    expect(backupsDir.listSync().whereType<File>().length, 1);
  });

  testWidgets('restoring a snapshot previews, applies and snapshots first', (
    tester,
  ) async {
    prefs.store['workingDirectory'] = '/old-vms';
    seedBackup('2024-01-01', {
      'workingDirectory': '/new-vms',
      'themeMode': 'dark',
    });

    await openBackupSection(tester);
    await tester.tap(find.text('Automatic backups'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Restore this backup').first);
    await tester.pumpAndSettle();

    // Preview: both differing keys are listed, all preselected.
    expect(find.text('workingDirectory'), findsOneWidget);
    expect(find.text('themeMode'), findsOneWidget);
    expect(find.textContaining('/old-vms'), findsOneWidget);
    expect(find.textContaining('/new-vms'), findsOneWidget);

    await tester.tap(find.textContaining('Restore 2 settings'));
    await tester.pumpAndSettle();

    // Applied…
    expect(prefs.store['workingDirectory'], '/new-vms');
    expect(prefs.store['themeMode'], 'dark');
    // …and the pre-restore snapshot captured the previous values: the
    // directory now holds the original + the automatic one.
    final files = backupsDir.listSync().whereType<File>().toList();
    expect(files, hasLength(2));
    final automatic = files.firstWhere(
      (f) => !f.path.endsWith('settings-backup-2024-01-01.json'),
    );
    final snapshot = decodeSettingsBackup(automatic.readAsStringSync());
    expect(snapshot.values['workingDirectory'], '/old-vms');
  });

  testWidgets('deselecting a key keeps it out of the restore', (tester) async {
    prefs.store['workingDirectory'] = '/old-vms';
    seedBackup('2024-01-01', {
      'workingDirectory': '/new-vms',
      'themeMode': 'dark',
    });

    await openBackupSection(tester);
    await tester.tap(find.text('Automatic backups'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Restore this backup').first);
    await tester.pumpAndSettle();

    // Uncheck themeMode — the selective restore of the letter.
    await tester.tap(find.text('themeMode'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Restore 1 settings'));
    await tester.pumpAndSettle();

    expect(prefs.store['workingDirectory'], '/new-vms');
    expect(prefs.store.containsKey('themeMode'), isFalse);
  });

  testWidgets('a corrupt backup reports instead of applying', (tester) async {
    backupsDir.createSync(recursive: true);
    File('${backupsDir.path}/settings-backup-broken.json')
        .writeAsStringSync('{"schema": 1, "values": "not-a-map"}');

    await openBackupSection(tester);
    await tester.tap(find.text('Automatic backups'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Restore this backup').first);
    await tester.pumpAndSettle();

    expect(find.textContaining('Cannot restore settings'), findsOneWidget);
    expect(prefs.store, isEmpty);
  });

  testWidgets('a backup identical to the live settings says so', (
    tester,
  ) async {
    prefs.store['workingDirectory'] = '/vms';
    seedBackup('2024-01-01', {'workingDirectory': '/vms'});

    await openBackupSection(tester);
    await tester.tap(find.text('Automatic backups'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Restore this backup').first);
    await tester.pumpAndSettle();

    expect(find.textContaining('already applies'), findsOneWidget);
  });

  testWidgets('smuggled secrets never enter a restore', (tester) async {
    // Hand-crafted file — the encoder never emits secrets, so a backup
    // carrying one was tampered with or written by hand.
    backupsDir.createSync(recursive: true);
    File('${backupsDir.path}/settings-backup-crafted.json').writeAsStringSync(
      jsonEncode({
        'schema': 1,
        'app': 'quickgui',
        'appVersion': '2.0.0',
        'createdAt': '2024-06-01T00:00:00.000Z',
        'values': {'quickemuApiToken': 'hunter2', 'workingDirectory': '/vms'},
      }),
    );

    await openBackupSection(tester);
    await tester.tap(find.text('Automatic backups'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Restore this backup').first);
    await tester.pumpAndSettle();

    // The preview lists only the honest key — the token is invisible.
    expect(find.text('workingDirectory'), findsOneWidget);
    expect(find.text('quickemuApiToken'), findsNothing);

    await tester.tap(find.textContaining('Restore 1 settings'));
    await tester.pumpAndSettle();
    expect(prefs.store.containsKey('quickemuApiToken'), isFalse);
    expect(prefs.store['workingDirectory'], '/vms');
  });
}
