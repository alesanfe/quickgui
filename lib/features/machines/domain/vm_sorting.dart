/// QGUI-P0-012 — library sorting keys and comparators. Pure domain
/// logic: no flutter, no dart:io — the presentation layer supplies
/// lookups so the comparator never touches the filesystem itself.
///
/// Ordering contract: every key falls back to a case-insensitive name
/// comparison on ties, so the result is deterministic even though
/// `List.sort` is not stable. Machines missing the sorted value
/// (no `ram` key in the conf, no stat captured) sort last within
/// their tie group rather than first — absent data must never look
/// like the biggest machine in the library.
library;

/// Sort keys understood by the library chrome. `name` is the default;
/// `running` keeps the historical "running first" behaviour.
const vmSortKeys = <String>[
  'name',
  'running',
  'os',
  'ram',
  'cpu',
  'disk',
  'modified',
  'created',
  'lastused',
  'verified',
];

/// Parses a quickemu size value (`ram="4G"`, `disk_size="64G"`,
/// `ram="512M"`, or a bare number in MiB) into mebibytes. Returns null
/// for absent or unparseable input — callers treat null as "unknown",
/// never as zero.
int? parseSizeMb(String? raw) {
  if (raw == null) return null;
  final m = RegExp(r'^\s*(\d+(?:\.\d+)?)\s*([KMGTkmgt]?)I?B?\s*$')
      .firstMatch(raw);
  if (m == null) return null;
  final value = double.tryParse(m.group(1)!);
  if (value == null) return null;
  final factor = switch (m.group(2)!.toUpperCase()) {
    'K' => 1 / 1024,
    '' || 'M' => 1.0,
    'G' => 1024.0,
    'T' => 1024.0 * 1024.0,
    _ => 1.0,
  };
  return (value * factor).round();
}

/// Parses `cpu_cores="4"` — null when absent or not a positive integer.
int? parseCpuCores(String? raw) {
  if (raw == null) return null;
  final cores = int.tryParse(raw.trim());
  return cores != null && cores > 0 ? cores : null;
}

int _nullsLast(num? a, num? b) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return a.compareTo(b);
}

/// Sorts [vms] in place by [key] (one of [vmSortKeys]; unknown values
/// fall back to name order). Lookups:
///
/// - [isRunning]: runtime state for the `running` key
/// - [confOf]: the conf key/value map per machine (guest_os, ram,
///   cpu_cores, disk_size)
/// - [modifiedOf]: conf-file mtime per machine, newest first for the
///   `modified` key — the closest available proxy for recent activity
///   (birth time is not portable across Linux filesystems).
void sortVmNames(
  List<String> vms,
  String key, {
  required bool Function(String vm) isRunning,
  required Map<String, String?> Function(String vm) confOf,
  required DateTime? Function(String vm) modifiedOf,
  DateTime? Function(String vm)? createdOf,
  DateTime? Function(String vm)? lastUsedOf,
  DateTime? Function(String vm)? verifiedOf,
}) {
  DateTime? never(String vm) => null;
  final created = createdOf ?? never;
  final lastUsed = lastUsedOf ?? never;
  final verified = verifiedOf ?? never;
  int byName(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
  int primary(String a, String b) => switch (key) {
    'running' => (isRunning(b) ? 1 : 0) - (isRunning(a) ? 1 : 0),
    'os' => (confOf(a)['guest_os'] ?? '').toLowerCase().compareTo(
      (confOf(b)['guest_os'] ?? '').toLowerCase(),
    ),
    'ram' => _nullsLast(
      parseSizeMb(confOf(a)['ram']),
      parseSizeMb(confOf(b)['ram']),
    ),
    'cpu' => _nullsLast(
      parseCpuCores(confOf(a)['cpu_cores']),
      parseCpuCores(confOf(b)['cpu_cores']),
    ),
    'disk' => _nullsLast(
      parseSizeMb(confOf(a)['disk_size']),
      parseSizeMb(confOf(b)['disk_size']),
    ),
    'modified' => _modifiedCompare(modifiedOf(a), modifiedOf(b)),
    'created' => _modifiedCompare(created(a), created(b)),
    'lastused' => _modifiedCompare(lastUsed(a), lastUsed(b)),
    'verified' => _modifiedCompare(verified(a), verified(b)),
    _ => 0,
  };
  vms.sort((a, b) {
    final p = primary(a, b);
    return p != 0 ? p : byName(a, b);
  });
}

/// Newest-first for mtimes; a machine whose mtime is unknown sorts
/// last. Two machines in the same second fall through to the name
/// tie-breaker in [sortVmNames].
int _modifiedCompare(DateTime? a, DateTime? b) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return b.compareTo(a);
}
