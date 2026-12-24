import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/settings/application/settings_backup_usecases.dart';
import 'package:quickgui/features/settings/domain/settings_backup.dart';

import '../../../support/fakes/fake_preferences_repository.dart';

void main() {
  group('encodeSettingsBackup', () {
    test('round-trips the preference type domain', () {
      final json = encodeSettingsBackup(
        {
          'aString': 'value',
          'anInt': 3,
          'aBool': true,
          'aDouble': 1.5,
          'aList': ['x', 'y'],
          'aNull': null,
        },
        appVersion: '2.0.0',
        createdAt: DateTime.utc(2024),
      );
      final backup = decodeSettingsBackup(json);
      expect(backup.values['aString'], 'value');
      expect(backup.values['anInt'], 3);
      expect(backup.values['aBool'], true);
      expect(backup.values['aDouble'], 1.5);
      expect(backup.values['aList'], ['x', 'y']);
      expect(backup.values.containsKey('aNull'), isTrue);
      expect(backup.appVersion, '2.0.0');
    });

    test('never carries secret or journal keys', () {
      final json = encodeSettingsBackup(
        {
          'quickemuApiToken': 'hunter2',
          'activityHistory': ['entry'],
          'activeOperations': ['op'],
          'downloadHistory': ['dl'],
          'workingDirectory': '/vms',
        },
        appVersion: '2.0.0',
        createdAt: DateTime.utc(2024),
      );
      final backup = decodeSettingsBackup(json);
      expect(backup.values.keys, ['workingDirectory']);
      expect(json, isNot(contains('hunter2')));
    });

    test('sorts keys so two backups of the same settings diff clean', () {
      final a = encodeSettingsBackup(
        {'b': 1, 'a': 2, 'c': 3},
        appVersion: '2.0.0',
        createdAt: DateTime.utc(2024),
      );
      final bIndex = a.indexOf('"b"');
      final aIndex = a.indexOf('"a"');
      final cIndex = a.indexOf('"c"');
      expect(aIndex, lessThan(bIndex));
      expect(bIndex, lessThan(cIndex));
    });
  });

  group('decodeSettingsBackup validation', () {
    String document(Map<String, Object?> overrides) => jsonEncode({
      'schema': 1,
      'app': 'quickgui',
      'appVersion': '2.0.0',
      'createdAt': '2024-01-01T00:00:00.000Z',
      'values': {'workingDirectory': '/vms'},
      ...overrides,
    });

    test('rejects non-JSON with a user-readable reason', () {
      expect(
        () => decodeSettingsBackup('not json at all'),
        throwsA(
          isA<SettingsBackupFormatException>().having(
            (e) => e.reason,
            'reason',
            contains('not valid JSON'),
          ),
        ),
      );
    });

    test('rejects a document without schema', () {
      expect(
        () => decodeSettingsBackup(
          jsonEncode({
            'values': {'a': 1},
          }),
        ),
        throwsA(isA<SettingsBackupFormatException>()),
      );
    });

    test('rejects a newer schema with an update hint', () {
      expect(
        () => decodeSettingsBackup(document({'schema': 99})),
        throwsA(
          isA<SettingsBackupFormatException>().having(
            (e) => e.reason,
            'reason',
            contains('newer'),
          ),
        ),
      );
    });

    test('rejects values outside the preference type domain', () {
      final nested = jsonEncode({
        'schema': 1,
        'appVersion': '2.0.0',
        'createdAt': '2024-01-01T00:00:00.000Z',
        'values': {
          'bad': {'nested': 'map'},
        },
      });
      expect(
        () => decodeSettingsBackup(nested),
        throwsA(
          isA<SettingsBackupFormatException>().having(
            (e) => e.reason,
            'reason',
            contains('bad'),
          ),
        ),
      );
    });

    test('rejects flutter-prefixed keys as hand-crafted', () {
      final prefixed = jsonEncode({
        'schema': 1,
        'appVersion': '2.0.0',
        'createdAt': '2024-01-01T00:00:00.000Z',
        'values': {'flutter.workingDirectory': '/vms'},
      });
      expect(
        () => decodeSettingsBackup(prefixed),
        throwsA(isA<SettingsBackupFormatException>()),
      );
    });

    test('rejects an empty values map as nothing to restore', () {
      final empty = jsonEncode({
        'schema': 1,
        'appVersion': '2.0.0',
        'createdAt': '2024-01-01T00:00:00.000Z',
        'values': <String, Object?>{},
      });
      expect(
        () => decodeSettingsBackup(empty),
        throwsA(
          isA<SettingsBackupFormatException>().having(
            (e) => e.reason,
            'reason',
            contains('no settings'),
          ),
        ),
      );
    });

    test('a missing createdAt degrades to the epoch instead of throwing', () {
      final backup = decodeSettingsBackup(document({'createdAt': null}));
      expect(backup.createdAt.millisecondsSinceEpoch, 0);
    });
  });

  group('diffSettingsBackup', () {
    final backup = SettingsBackup(
      appVersion: '2.0.0',
      createdAt: DateTime.utc(2024),
      values: const {
        'same': 1,
        'changed': 'new',
        'absent': true,
        'sameList': ['a', 'b'],
        'changedList': ['a'],
        'quickemuApiToken': 'smuggled',
      },
    );

    test('reports only keys whose value differs', () {
      final changes = diffSettingsBackup({
        'same': 1,
        'changed': 'old',
        'sameList': ['a', 'b'],
        'changedList': ['a', 'b'],
      }, backup);
      expect(changes.map((c) => c.key), ['absent', 'changed', 'changedList']);
    });

    test('never surfaces a smuggled secret as a change', () {
      final changes = diffSettingsBackup(const {}, backup);
      expect(changes.map((c) => c.key), isNot(contains('quickemuApiToken')));
    });

    test('the current value of an absent key is null', () {
      final changes = diffSettingsBackup(const {}, backup);
      final absent = changes.firstWhere((c) => c.key == 'absent');
      expect(absent.current, isNull);
      expect(absent.incoming, true);
    });
  });

  group('exportSettingsBackup', () {
    test('enumerates every stored key minus the exclusions', () async {
      final repo = FakePreferencesRepository();
      repo.store.addAll({
        'workingDirectory': '/vms',
        'themeMode': 'dark',
        'quickemuApiToken': 'secret',
        'activityHistory': ['x'],
        'consoleScaleMode_ubuntu': 'fit',
      });
      final json = await exportSettingsBackup(repo, appVersion: '2.0.0');
      final backup = decodeSettingsBackup(json);
      expect(backup.values.keys, [
        'consoleScaleMode_ubuntu',
        'themeMode',
        'workingDirectory',
      ]);
    });
  });

  group('applySettingsBackup', () {
    test('writes only the selected keys', () async {
      final repo = FakePreferencesRepository();
      final backup = SettingsBackup(
        appVersion: '2.0.0',
        createdAt: DateTime.utc(2024),
        values: const {'a': 1, 'b': 2, 'c': 3},
      );
      await applySettingsBackup(repo, backup, {'a', 'c'});
      expect(repo.store, {'a': 1, 'c': 3});
    });

    test('refuses secrets even when explicitly selected', () async {
      final repo = FakePreferencesRepository();
      final backup = SettingsBackup(
        appVersion: '2.0.0',
        createdAt: DateTime.utc(2024),
        values: const {'quickemuApiToken': 'smuggled', 'a': 1},
      );
      await applySettingsBackup(repo, backup, {'quickemuApiToken', 'a'});
      expect(repo.store, {'a': 1});
    });
  });

  group('automatic snapshots', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('qgui-backup-test');
    });

    tearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('writes a restorable snapshot with size and date metadata', () async {
      final repo = FakePreferencesRepository();
      repo.store['workingDirectory'] = '/vms';
      final file = await writeAutomaticSettingsBackup(
        repo,
        dir,
        appVersion: '2.0.0',
      );
      expect(file.existsSync(), isTrue);
      final backups = await listAutomaticSettingsBackups(dir);
      expect(backups, hasLength(1));
      expect(backups.single.sizeBytes, greaterThan(0));
      expect(
        DateTime.now().difference(backups.single.modified).inMinutes,
        lessThan(2),
      );
      final restored = decodeSettingsBackup(await file.readAsString());
      expect(restored.values['workingDirectory'], '/vms');
    });

    test('rotation keeps only the newest five snapshots', () async {
      final repo = FakePreferencesRepository();
      for (var i = 0; i < 7; i++) {
        repo.store['counter'] = i;
        // Snapshot names carry millisecond precision — a tight loop
        // can collide, so keep the writes apart; ordering itself is
        // made deterministic by backdating mtimes below.
        final file = await writeAutomaticSettingsBackup(
          repo,
          dir,
          appVersion: '2.0.0',
        );
        file.setLastModifiedSync(
          DateTime.now().subtract(Duration(hours: 7 - i)),
        );
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      final backups = await listAutomaticSettingsBackups(dir);
      expect(backups, hasLength(keepAutomaticSettingsBackups));
      // Newest first — the last-written (counter 6) leads the list.
      final newest = decodeSettingsBackup(
        await backups.first.file.readAsString(),
      );
      expect(newest.values['counter'], 6);
    });

    test('foreign files never join the restorable list', () async {
      File('${dir.path}/settings-backup-notjson.txt').writeAsStringSync('x');
      File('${dir.path}/other.json').writeAsStringSync('{}');
      File('${dir.path}/settings-backup-real.json').writeAsStringSync('{}');
      final backups = await listAutomaticSettingsBackups(dir);
      expect(backups, hasLength(1));
      expect(backups.single.file.path, endsWith('settings-backup-real.json'));
    });

    test('deleteAutomaticSettingsBackup is idempotent', () async {
      final file = File('${dir.path}/settings-backup-x.json')
        ..writeAsStringSync('{}');
      expect(await deleteAutomaticSettingsBackup(file), isTrue);
      expect(file.existsSync(), isFalse);
      expect(await deleteAutomaticSettingsBackup(file), isFalse);
    });

    test('a missing directory lists as empty', () async {
      final gone = Directory('${dir.path}/never-created');
      expect(await listAutomaticSettingsBackups(gone), isEmpty);
    });
  });
}
