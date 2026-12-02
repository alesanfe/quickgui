part of 'automation_run.dart';

/// One entry of the `artifacts` manifest (AUT-EVI-004) — typed,
/// sized and hashed evidence produced by the run.
class ArtifactEntry {
  const ArtifactEntry({
    required this.path,
    required this.type,
    required this.size,
    this.sha256 = '',
  });

  final String path;
  final String type;
  final int size;
  final String sha256;

  static ArtifactEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final path = '${raw['path'] ?? ''}';
    if (path.isEmpty) return null;
    return ArtifactEntry(
      path: path,
      type: '${raw['type'] ?? 'unknown'}',
      size: finiteJsonInt(raw['size']),
      sha256: '${raw['sha256'] ?? ''}',
    );
  }
}

/// One `provision.skip` record — a declared provision item the guest
/// dialect could not apply (mirrors the `provision-results.json`
/// `skips` rows the engine exports).
class ProvisionSkip {
  ProvisionSkip({
    required this.section,
    this.item = '',
    this.detail = '',
    this.reason = '',
    this.dialect = '',
    this.items = 0,
  });

  /// packages|sysctl|files|commands|env|identity|locale.
  final String section;
  final String item;

  /// The ignored facet — mode/owner/as/env — when the section itself
  /// applied but this detail did not.
  final String detail;
  final String reason;
  final String dialect;
  final int items;
}

/// One provision transfer/command outcome folded from
/// `provision.file`/`provision.command` events (AUT-FILE-005,
/// AUT-CMD-004) — keyed by destination/name so started→completed
/// updates the same row.
class ProvisionOp {
  ProvisionOp({required this.kind, required this.key, this.detail = ''});

  /// `file` or `command`.
  final String kind;
  final String key;
  String detail;
  String status = 'started'; // started|completed|failed
}
