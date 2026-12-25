import 'dart:io';

import 'package:clock/clock.dart';
import 'package:path/path.dart' as p;

import 'package:quickgui/features/settings/application/ports/preferences_repository.dart';
import 'package:quickgui/features/settings/domain/settings_backup.dart';

/// QGUI-P1-063 use cases: export the app configuration to a portable
/// document, snapshot it automatically before a restore, and keep the
/// automatic snapshots bounded.
///
/// Automatic snapshots live in `<appDataDir>/settings-backups/` so a
/// restore never destroys the only copy of the previous configuration
/// — the pre-restore snapshot is written *before* any key is applied.

/// Reads every preference and encodes the portable backup document.
/// Secret keys never enter the output.
Future<String> exportSettingsBackup(
  PreferencesRepository repo, {
  required String appVersion,
}) async {
  final keys = await repo.keys();
  final values = <String, Object?>{};
  for (final key in keys) {
    if (excludedSettingsKeys.contains(key)) continue;
    values[key] = await repo.get(key);
  }
  return encodeSettingsBackup(
    values,
    appVersion: appVersion,
    createdAt: clock.now(),
  );
}

/// One automatic snapshot file with its display metadata.
class SettingsBackupFile {
  const SettingsBackupFile({
    required this.file,
    required this.modified,
    required this.sizeBytes,
  });

  final File file;
  final DateTime modified;
  final int sizeBytes;
}

/// Automatic snapshots in [backupsDir], newest first. Files that do
/// not match the snapshot naming are ignored — the directory is the
/// app's, but a stray foreign file must never become restorable by
/// accident.
Future<List<SettingsBackupFile>> listAutomaticSettingsBackups(
  Directory backupsDir,
) async {
  if (!backupsDir.existsSync()) return const [];
  final backups = <SettingsBackupFile>[];
  for (final entity in backupsDir.listSync()) {
    if (entity is! File) continue;
    final name = p.basename(entity.path);
    if (!name.startsWith('settings-backup-') || !name.endsWith('.json')) {
      continue;
    }
    final stat = entity.statSync();
    backups.add(
      SettingsBackupFile(
        file: entity,
        modified: stat.modified,
        sizeBytes: stat.size,
      ),
    );
  }
  backups.sort((a, b) => b.modified.compareTo(a.modified));
  return backups;
}

/// Writes a snapshot of the live settings into [backupsDir] and prunes
/// the directory to the newest [keepAutomaticSettingsBackups] files —
/// the rotation bounds growth no matter how often the user restores.
Future<File> writeAutomaticSettingsBackup(
  PreferencesRepository repo,
  Directory backupsDir, {
  required String appVersion,
}) async {
  final json = await exportSettingsBackup(repo, appVersion: appVersion);
  // Sync IO throughout, same as the library scanner: backup files are
  // KB-scale and real async file IO never drains inside the fake-async
  // test zone — an async create/write here hangs every widget test
  // that exercises a restore.
  if (!backupsDir.existsSync()) backupsDir.createSync(recursive: true);
  final stamp = clock
      .now()
      .toUtc()
      .toIso8601String()
      .replaceAll(':', '-')
      .replaceAll('.', '-');
  final file = File(p.join(backupsDir.path, 'settings-backup-$stamp.json'));
  // Sync IO, same as the library scanner: backups are KB-scale, and
  // real async file IO never drains inside the fake-async test zone —
  // an async write here would hang every widget test that restores.
  // tmp+rename — a crash mid-write must produce no backup at all,
  // never a torn JSON the restore path later picks as "newest".
  final tmp = File('${file.path}.quickgui-tmp');
  try {
    tmp.writeAsStringSync(json, flush: true);
    tmp.renameSync(file.path);
  } finally {
    if (tmp.existsSync()) tmp.deleteSync();
  }
  await _pruneSettingsBackups(backupsDir);
  return file;
}

Future<void> _pruneSettingsBackups(Directory backupsDir) async {
  final backups = await listAutomaticSettingsBackups(backupsDir);
  for (final stale in backups.skip(keepAutomaticSettingsBackups)) {
    try {
      stale.file.deleteSync();
    } catch (_) {
      // A file that refuses deletion (permissions, race) must not sink
      // the snapshot that was just written — retention is best-effort
      // hygiene, never a reason to lose the backup itself.
    }
  }
}

/// Applies [keys] from the backup to the live settings. Restore is a
/// merge: keys absent from the backup are never removed — per-VM
/// dynamic keys (console scale, event cursors) would otherwise be
/// destroyed by every restore of an older document.
Future<void> applySettingsBackup(
  PreferencesRepository repo,
  SettingsBackup backup,
  Set<String> keys,
) async {
  for (final key in keys) {
    if (excludedSettingsKeys.contains(key)) continue;
    if (!backup.values.containsKey(key)) continue;
    await repo.set(key, backup.values[key]);
  }
}

/// Deletes one automatic snapshot. Returns false when the file was
/// already gone — the UI treats both as "no longer listed". Sync IO:
/// KB-scale files, and async file IO never drains in fake-async tests.
Future<bool> deleteAutomaticSettingsBackup(File file) async {
  try {
    file.deleteSync();
    return true;
  } on FileSystemException {
    return false;
  }
}
