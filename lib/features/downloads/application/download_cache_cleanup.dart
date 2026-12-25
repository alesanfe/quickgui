import 'dart:io';

import 'package:path/path.dart' as p;

/// QGUI-P1-065 temp cleanup: inspection and pruning of quickget's
/// partial-download staging cache.
///
/// quickget stages downloads as `<sha256(url)>.part` in the cache and
/// resumes them on re-run. A `.part` whose mtime stopped advancing is
/// abandoned — an actively downloading file is written continuously,
/// so age is a perfect liveness signal and no per-download association
/// is needed. The cache itself is already size-bounded by the backend
/// (10 GiB with eviction); what it does not do is reclaim abandoned
/// partials eagerly, which is the gap this utility closes.
///
/// Everything here is best-effort and synchronous: cache entries are
/// few and large, deletion is a metadata operation, and a cache that
/// cannot be read simply yields an empty report — cleanup must never
/// surface as an error in unrelated flows.
class DownloadCacheCleanup {
  /// Resolves the cache root exactly like the backend does:
  /// `$QE_DL_CACHE`, else `$XDG_CACHE_HOME/quickemu/dl`, else
  /// `~/.cache/quickemu/dl`.
  static Directory cacheDir({Map<String, String>? env}) {
    final e = env ?? Platform.environment;
    final override = e['QE_DL_CACHE'];
    if (override != null && override.isNotEmpty) {
      return Directory(override);
    }
    final xdg =
        e['XDG_CACHE_HOME'] ??
        p.join(e['HOME'] ?? e['USERPROFILE'] ?? '', '.cache');
    return Directory(p.join(xdg, 'quickemu', 'dl'));
  }

  /// Counts and sizes the `.part` files in the cache, split by
  /// staleness against [staleAfter].
  static PartialCacheReport scan({
    required Duration staleAfter,
    Map<String, String>? env,
    Directory? dir,
    DateTime? now,
  }) {
    final cache = dir ?? cacheDir(env: env);
    final reference = now ?? DateTime.now();
    var totalBytes = 0;
    var totalCount = 0;
    var staleBytes = 0;
    var staleCount = 0;
    try {
      if (!cache.existsSync()) return PartialCacheReport.empty;
      for (final entity in cache.listSync()) {
        if (entity is! File || !entity.path.endsWith('.part')) continue;
        final size = entity.lengthSync();
        totalBytes += size;
        totalCount++;
        final age = reference.difference(entity.lastModifiedSync());
        if (age >= staleAfter) {
          staleBytes += size;
          staleCount++;
        }
      }
    } catch (_) {
      // A cache that cannot be listed is not a reportable error —
      // partials are opportunistic state, never user data.
    }
    return PartialCacheReport(
      totalBytes: totalBytes,
      totalCount: totalCount,
      staleBytes: staleBytes,
      staleCount: staleCount,
    );
  }

  /// Deletes every `.part` untouched for at least [staleAfter] and
  /// returns the reclaimed bytes. Companion `.meta` files are left in
  /// place — they are tiny and a re-download of the same URL still
  /// benefits from the conditional-GET metadata.
  static int cleanStale({
    required Duration staleAfter,
    Map<String, String>? env,
    Directory? dir,
    DateTime? now,
  }) {
    final cache = dir ?? cacheDir(env: env);
    final reference = now ?? DateTime.now();
    var freed = 0;
    try {
      if (!cache.existsSync()) return 0;
      for (final entity in cache.listSync()) {
        if (entity is! File || !entity.path.endsWith('.part')) continue;
        final age = reference.difference(entity.lastModifiedSync());
        if (age < staleAfter) continue;
        final size = entity.lengthSync();
        try {
          entity.deleteSync();
          freed += size;
        } catch (_) {
          // Locked or racing a resumed download — skip, never fail.
        }
      }
    } catch (_) {}
    return freed;
  }
}

/// Sizes and counts of the partial-download cache, split by staleness.
class PartialCacheReport {
  const PartialCacheReport({
    required this.totalBytes,
    required this.totalCount,
    required this.staleBytes,
    required this.staleCount,
  });

  static const empty = PartialCacheReport(
    totalBytes: 0,
    totalCount: 0,
    staleBytes: 0,
    staleCount: 0,
  );

  final int totalBytes;
  final int totalCount;
  final int staleBytes;
  final int staleCount;
}
