import 'dart:convert';

/// QGUI-P1-063: app-settings backup document — the portable,
/// self-describing snapshot of QuickGUI's own configuration.
///
/// Layout:
/// ```json
/// {
///   "schema": 1,
///   "app": "quickgui",
///   "appVersion": "2.0.0",
///   "createdAt": "2024-01-01T00:00:00.000Z",
///   "values": { "workingDirectory": "/home/u/vms", ... }
/// }
/// ```
///
/// Design rules:
/// - Values are limited to the shared-preferences type domain
///   (`String`/`int`/`bool`/`double`/`List<String>`) — anything else is a
///   corrupt or hand-crafted file and fails validation up front.
/// - Keys are stored WITHOUT the `flutter.` storage prefix — the
///   prefix is an implementation detail of the platform plugin.
/// - Secret keys never enter a backup (see [secretSettingsKeys]) and
///   are refused on import even in a hand-crafted file: a backup that
///   travels between machines must not smuggle credentials.
const int kSettingsBackupSchema = 1;

/// Preference keys excluded from every backup, export or import —
/// credentials travel with the machine, never with the config file.
const Set<String> secretSettingsKeys = {'quickemuApiToken'};

/// Operational journals rather than configuration — large, noisy and
/// re-derivable. Activity history has its own export in the Activity
/// page; it does not belong in a *config* backup.
const Set<String> journalSettingsKeys = {
  'activityHistory',
  'activeOperations',
  'downloadHistory',
};

/// Keys a backup never carries — neither exports nor imports them.
Set<String> get excludedSettingsKeys => {
  ...secretSettingsKeys,
  ...journalSettingsKeys,
};

/// Automatic snapshots kept in the app data directory — bounded so
/// repeated restores never grow the disk usage without limit.
const int keepAutomaticSettingsBackups = 5;

/// A parsed, validated backup document.
class SettingsBackup {
  const SettingsBackup({
    required this.appVersion,
    required this.createdAt,
    required this.values,
  });

  final String appVersion;
  final DateTime createdAt;

  /// Preference key → value in the shared-preferences type domain.
  final Map<String, Object?> values;
}

/// Validation failure with a user-presentable reason — import reports
/// this instead of crashing or silently importing nothing.
class SettingsBackupFormatException implements Exception {
  const SettingsBackupFormatException(this.reason);

  final String reason;

  @override
  String toString() => 'SettingsBackupFormatException: $reason';
}

/// Whether [value] belongs to the shared-preferences type domain —
/// the only shapes the stores can persist.
bool isPreferenceValue(Object? value) {
  if (value == null || value is String || value is bool) return true;
  if (value is int || value is double) return true;
  return value is List && value.every((e) => e is String);
}

/// Builds the portable JSON document from preference [values], dropping
/// secret keys. Keys are sorted so two backups of the same settings
/// diff cleanly.
String encodeSettingsBackup(
  Map<String, Object?> values, {
  required String appVersion,
  required DateTime createdAt,
}) {
  final safe = <String, Object?>{
    for (final key in values.keys.toList()..sort())
      if (!excludedSettingsKeys.contains(key) && isPreferenceValue(values[key]))
        key: values[key],
  };
  const encoder = JsonEncoder.withIndent('  ');
  return encoder.convert({
    'schema': kSettingsBackupSchema,
    'app': 'quickgui',
    'appVersion': appVersion,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'values': safe,
  });
}

/// Parses and validates a backup document. Throws
/// [SettingsBackupFormatException] with a user-presentable reason —
/// the import flow reports it verbatim, so the reasons are written
/// for end users, not for logs.
SettingsBackup decodeSettingsBackup(String raw) {
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } catch (_) {
    throw const SettingsBackupFormatException(
      'The file is not valid JSON — it is not a settings backup or it '
      'is damaged.',
    );
  }
  if (decoded is! Map) {
    throw const SettingsBackupFormatException(
      'The file does not look like a settings backup — no settings '
      'document inside.',
    );
  }
  final schema = decoded['schema'];
  if (schema is! int) {
    throw const SettingsBackupFormatException(
      'The file has no backup schema version — it was not written by '
      'QuickGUI.',
    );
  }
  if (schema > kSettingsBackupSchema) {
    throw const SettingsBackupFormatException(
      'The backup was written by a newer QuickGUI version — update the '
      'app before restoring it.',
    );
  }
  final appVersion = decoded['appVersion'];
  final createdRaw = decoded['createdAt'];
  final created = createdRaw is String ? DateTime.tryParse(createdRaw) : null;
  final valuesRaw = decoded['values'];
  if (valuesRaw is! Map) {
    throw const SettingsBackupFormatException(
      'The backup has no settings values — it is incomplete or damaged.',
    );
  }
  final values = <String, Object?>{};
  for (final entry in valuesRaw.entries) {
    final key = entry.key;
    if (key is! String || key.isEmpty || key.startsWith('flutter.')) {
      throw const SettingsBackupFormatException(
        'The backup contains malformed keys — it is damaged or was not '
        'written by QuickGUI.',
      );
    }
    if (!isPreferenceValue(entry.value)) {
      throw SettingsBackupFormatException(
        'The backup holds a value for "$key" this app cannot store — '
        'it is damaged or hand-edited.',
      );
    }
    values[key] = entry.value;
  }
  if (values.isEmpty) {
    throw const SettingsBackupFormatException(
      'The backup contains no settings — there is nothing to restore.',
    );
  }
  return SettingsBackup(
    appVersion: appVersion is String ? appVersion : '',
    createdAt: created ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    values: values,
  );
}

/// One key's difference between the live settings and the backup.
class BackupValueChange {
  const BackupValueChange({
    required this.key,
    required this.current,
    required this.incoming,
  });

  final String key;

  /// Live value — null when the key is absent locally.
  final Object? current;

  /// Value the backup would write.
  final Object? incoming;
}

/// Keys of the backup whose value differs from the live settings —
/// the import preview shows exactly these, since applying an identical
/// value is invisible either way. Secret keys are filtered even when
/// present in the document: restoring a backup must never write a
/// credential.
List<BackupValueChange> diffSettingsBackup(
  Map<String, Object?> current,
  SettingsBackup backup,
) {
  final changes = <BackupValueChange>[];
  for (final key in backup.values.keys.toList()..sort()) {
    if (excludedSettingsKeys.contains(key)) continue;
    final incoming = backup.values[key];
    if (!_valueEquals(current[key], incoming)) {
      changes.add(
        BackupValueChange(key: key, current: current[key], incoming: incoming),
      );
    }
  }
  return changes;
}

bool _valueEquals(Object? a, Object? b) {
  if (a is List && b is List) {
    return a.length == b.length &&
        [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((e) => e);
  }
  return a == b;
}
