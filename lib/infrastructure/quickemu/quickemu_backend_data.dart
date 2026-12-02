part of 'quickemu_backend.dart';

/// Data & recovery envelope ops: trash, backups, snapshot trees and
/// the per-VM event log.
mixin _BackendDataOps {
  StructuredQuickemu get _structured;

  Future<List<TrashEntry>> listTrash() async {
    final response = await _structured.run('trash-list', ['--trash-list']);
    final items = response.dataMap?['items'] ?? response.dataMap?['trash'];
    return items is List
        ? [
            for (final i in items)
              if (i is Map) TrashEntry(Map<String, dynamic>.from(i)),
          ]
        : const [];
  }

  Future<void> restoreFromTrash(String vm) async {
    await _structured.run('trash-restore', ['--trash-restore', vm]);
  }

  Future<void> emptyTrash() async {
    await _structured.run('trash-empty', ['--trash-empty']);
  }

  Future<List<JournalEvent>> readEvents(String target, {int cursor = 0}) async {
    final response = await _structured.run('events', [
      '--vm',
      '$target.conf',
      '--events',
      '$cursor',
    ]);
    final events = response.dataMap?['events'];
    return events is List
        ? [
            for (final e in events)
              if (e is Map) JournalEvent(Map<String, dynamic>.from(e)),
          ]
        : const [];
  }

  Future<List<BackupEntry>> listBackups(String target) async {
    final response = await _structured.run('backup-list', [
      '--vm',
      '$target.conf',
      '--backup-list',
    ]);
    final items = response.dataMap?['backups'] ?? response.dataMap?['items'];
    return items is List
        ? [
            for (final i in items)
              if (i is Map) BackupEntry(Map<String, dynamic>.from(i)),
          ]
        : const [];
  }

  Future<void> createBackup(String target) async {
    await _structured.run('backup', ['--vm', '$target.conf', '--backup']);
  }

  Future<void> restoreBackup(String target, String backupFile) async {
    await _structured.run('backup-restore', [
      '--vm',
      '$target.conf',
      '--backup-restore',
      backupFile,
    ]);
  }

  Future<void> pruneBackups(String target, {int keep = 5}) async {
    await _structured.run('backup-prune', [
      '--vm',
      '$target.conf',
      '--backup-prune',
      '$keep',
    ]);
  }

  Future<void> verifyBackup(String target, String backupFile) async {
    await _structured.run('backup-verify', [
      '--vm',
      '$target.conf',
      '--backup-verify',
      backupFile,
    ]);
  }

  Future<List<SnapshotEntry>> snapshotTree(String confPath) async {
    final response = await _structured.run('snapshot-tree', [
      '--vm',
      confPath,
      '--snapshot-tree',
    ]);
    final items = response.dataMap?['snapshots'] ?? response.dataMap?['tree'];
    return items is List
        ? [
            for (final i in items)
              if (i is Map) SnapshotEntry(Map<String, dynamic>.from(i)),
          ]
        : const [];
  }

  Future<void> verifySnapshots(String confPath) async {
    await _structured.run('snapshot-verify', [
      '--vm',
      confPath,
      '--snapshot-verify',
    ]);
  }
}
