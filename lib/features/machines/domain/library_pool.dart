import 'dart:convert';

import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;

/// STO-04: a storage pool is a directory that may contain VM entries
/// (`<name>.conf` siblings + `<name>/` dirs). The primary pool is the
/// configured working directory; extra pools are registered dirs the
/// library also scans. Deliberately dir-shaped: quickemu's model is a
/// working directory, so pools stay thin wrappers over it.
/// Domain type must stay free of flutter/dart:io — equality is
/// by-path so pool lists dedupe naturally.
@immutable
class LibraryPool {
  const LibraryPool({
    required this.path,
    this.freeBytes,
    this.primary = false,
    this.available = true,
  });

  /// Absolute directory the pool scans.
  final String path;

  /// Free space on the pool's filesystem, when probed.
  final int? freeBytes;

  /// True for the configured working directory (creation default).
  final bool primary;

  /// QGUI-P0-062: false when the pool directory cannot be read — an
  /// unmounted removable drive, a network mount that is down, a broken
  /// symlink. The registration is kept and surfaced instead of dropped
  /// silently: the machines are not gone, the location is unavailable,
  /// and a transient mount failure must never look like an empty
  /// library.
  final bool available;

  /// Display name — the directory's basename.
  String get name => p.basename(path);

  @override
  bool operator ==(Object other) => other is LibraryPool && other.path == path;

  @override
  int get hashCode => path.hashCode;
}

/// Decodes the prefExtraLibraryDirs JSON list — a malformed pref
/// degrades to no extras rather than throwing in a scan path.
List<String> parseLibraryDirPref(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    // Materialise eagerly: List.cast is lazy and would throw on first
    // iteration — outside this try, inside the pool scan.
    if (decoded is! List || decoded.any((e) => e is! String)) {
      return const [];
    }
    return decoded.cast<String>();
  } on Object {
    return const [];
  }
}

/// STO-04: the deduplicated, normalized candidate paths the library
/// scans — primary first, extras after. Pure domain: existence checks
/// stay at the call site so this layer keeps no dart:io dependency.
List<String> libraryPoolPaths(String primary, List<String> extras) {
  final seen = <String>{};
  final dirs = <String>[];
  for (final path in [primary, ...extras]) {
    final norm = p.normalize(path);
    if (seen.add(norm)) dirs.add(norm);
  }
  return dirs;
}
