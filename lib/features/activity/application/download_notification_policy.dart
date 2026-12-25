import 'package:quickgui/features/activity/domain/app_operation.dart';

/// Decides which finished download operations still need a desktop
/// notification. History entries each appear exactly once, so dedupe is
/// by operation id (falling back to target@completedAt for records
/// written before ids existed). The seen-set is bounded so long
/// sessions cannot grow it without limit.
class DownloadNotificationPolicy {
  final Set<String> _notifiedOps = {};

  /// Download entries in [history] not yet notified — marked as seen.
  List<OperationHistoryEntry> pending(List<OperationHistoryEntry> history) {
    final pending = <OperationHistoryEntry>[];
    for (final entry in history) {
      if (entry.kind != OperationKind.download) continue;
      final key = entry.id ?? '${entry.target}@${entry.completedAt}';
      if (_notifiedOps.add(key)) pending.add(entry);
    }
    if (_notifiedOps.length > 200) {
      // Evict oldest-first (the set is insertion-ordered) down to a
      // horizon that still covers the whole history — wiping the set
      // used to re-notify every terminal download in one storm on the
      // next poll. The activity retention cap (default 100 entries)
      // stays below the horizon, so no live-history entry can ever
      // fall out of the seen-set.
      final excess = _notifiedOps.length - 150;
      final kept = _notifiedOps.skip(excess).toList();
      _notifiedOps
        ..clear()
        ..addAll(kept);
    }
    return pending;
  }
}
