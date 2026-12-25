// History persistence + failure-dedupe helpers for the activity
// controller — same library (`part of` activity_providers),
// extension on ActivityController. Only private members live here:
// extension members are not visible to other libraries.
// `state`/`ref` are restricted on Notifier — extension code is not
// an instance member to the analyzer.
// ignore_for_file: invalid_use_of_visible_for_testing_member
// ignore_for_file: invalid_use_of_protected_member
part of 'activity_providers.dart';

extension on ActivityController {
  /// Merges [newEntry] into an identical recent history entry when one
  /// exists — same kind/target/status/failureCode within the dedupe
  /// window — bumping its counter and timestamp. Returns the merged
  /// history, or null when [newEntry] is unique (QG-013).
  List<OperationHistoryEntry>? _mergeDuplicateFailure(
    List<OperationHistoryEntry> history,
    OperationHistoryEntry newEntry,
  ) {
    if (newEntry.status != OperationStatus.failed) return null;
    // Retry attempts are distinct events — never merge them away, the
    // attempt lineage (retryOf) must stay visible (QG-015).
    if (newEntry.retryOf != null) return null;
    for (var i = 0; i < history.length && i < 10; i++) {
      final e = history[i];
      if (!e.sameFailureAs(newEntry)) continue;
      if (newEntry.completedAt.difference(e.completedAt).inMinutes.abs() > 5) {
        continue;
      }
      final merged = [...history];
      merged[i] = e.copyWith(
        occurrences: e.occurrences + 1,
        completedAt: newEntry.completedAt,
      );
      return merged;
    }
    return null;
  }

  Future<void> _persist() async {
    // Wait out the initial restore: writing mid-gap would persist a
    // state missing the restored entries, and the restore's own pref
    // writes would then clobber this one anyway.
    await _ensureLoaded();
    final prefs = ref.read(preferencesRepositoryProvider);
    await prefs.set(prefActivityHistory, [
      for (final e in _boundedHistory(state.history)) jsonEncode(e.toJson()),
    ]);
    await _persistActive();
  }

  Future<void> _persistActive() async {
    await _ensureLoaded();
    final prefs = ref.read(preferencesRepositoryProvider);
    final now = clock.now();
    await prefs.set(prefActiveOperations, [
      for (final o in state.active)
        jsonEncode(
          OperationHistoryEntry(
            // The lineage and the backend operation id must survive
            // the restart: reconcile() resolves orphans through the
            // backend's async-operation registry, and dropping the id
            // here used to strand every in-flight op as 'interrupted'
            // even when the backend knew it completed minutes later.
            id: o.id,
            kind: o.kind,
            target: o.target,
            startedAt: o.startedAt,
            completedAt: now,
            status: OperationStatus.interrupted,
            retryOf: o.retryOf,
            backendOperationId: o.backendOperationId,
          ).toJson(),
        ),
    ]);
  }
}
