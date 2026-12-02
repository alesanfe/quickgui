import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/core/logging/app_logging.dart';
import 'package:quickgui/features/machines/domain/vm_grouping.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

/// User-defined grouping tags per VM. Persisted as a JSON map
/// `{ "vm-name": ["tag", ...] }` under [prefVmTags].
class VmTagsController extends Notifier<Map<String, List<String>>> {
  /// The initial load kicked off by [build] — mutations await it or
  /// they compute from the empty map and persist an incomplete one
  /// before the loaded entries merge back in.
  Future<void>? _loaded;

  @override
  Map<String, List<String>> build() {
    _loaded = _load();
    unawaitedLogged(_loaded, AppLog.preferences, 'load vm tags');
    return const {};
  }

  Future<void> _ensureLoaded() async {
    try {
      await _loaded;
    } catch (_) {}
  }

  Future<void> _load() async {
    final raw = await ref
        .read(preferencesRepositoryProvider)
        .getAs<String>(prefVmTags);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        if (!ref.mounted) return;
        state = {
          for (final e in decoded.entries)
            if (e.value is List)
              '${e.key}': [for (final t in e.value as List) '$t'],
          ...state,
        };
      }
    } catch (_) {
      // Corrupted pref: start empty rather than crash the app.
    }
  }

  /// All tags in use across VMs, sorted.
  List<String> get allTags =>
      {for (final tags in state.values) ...tags}.toList()..sort();

  List<String> tagsFor(String vm) => state[vm] ?? const [];

  /// Atomic read-modify-write for one VM's tag list: the snapshot,
  /// [compute] and the state write run in a single synchronous section
  /// after the load await — callers that computed from `tagsFor` before
  /// delegating let two overlapping mutations snapshot the same base
  /// and the later write silently drops the earlier one.
  Future<void> _mutateTags(
    String vm,
    List<String> Function(List<String> current) compute,
  ) async {
    await _ensureLoaded();
    final next = Map<String, List<String>>.of(state);
    final current = next[vm] ?? const <String>[];
    final tags = compute(current);
    // No-op mutations skip the persist — identical JSON rewrites are
    // pure churn (the rename/delete loops hit most VMs unchanged).
    if (_listEquals(tags, current)) return;
    if (tags.isEmpty) {
      next.remove(vm);
    } else {
      next[vm] = List.unmodifiable(tags);
    }
    state = next;
    await ref
        .read(preferencesRepositoryProvider)
        .set(prefVmTags, jsonEncode(next));
  }

  Future<void> setTags(String vm, List<String> tags) =>
      _mutateTags(vm, (_) => tags);

  Future<void> addTag(String vm, String tag) => _mutateTags(
    vm,
    (current) => current.contains(tag) ? current : [...current, tag],
  );

  Future<void> removeTag(String vm, String tag) =>
      _mutateTags(vm, (current) => current.where((t) => t != tag).toList());

  /// Move [vm] into [collection] (null → ungrouped), replacing all
  /// membership tags — the renderer honours only the first sorted
  /// collection tag, so extras would shadow the move.
  Future<void> moveToCollection(String vm, String? collection) {
    // An invalid path would produce a `path:label` tag the renderer
    // parses as a different collection (or ignores) — refuse rather
    // than silently misplace the VM.
    if (collection != null && !isValidCollectionPath(collection)) {
      return Future.value();
    }
    return _mutateTags(
      vm,
      (current) => tagsForCollectionMove(current, collection, vm),
    );
  }

  /// Rename collection [oldPath] → [newPath] across every VM's tags
  /// (descendants move too: `a/x:y` → `b/x:y`).
  Future<void> renameCollection(String oldPath, String newPath) async {
    await _ensureLoaded();
    // Guard before touching tags: an invalid target would rewrite
    // every membership into a path the renderer cannot honour while
    // the declared set stayed behind.
    if (!isValidCollectionPath(newPath)) return;
    for (final vm in state.keys.toList()) {
      await _mutateTags(
        vm,
        (current) => tagsForCollectionRename(current, oldPath, newPath),
      );
    }
    if (!ref.mounted) return;
    await ref.read(vmCollectionsProvider.notifier).rename(oldPath, newPath);
  }

  /// Delete [path]: strips `path:*` + descendant membership from all
  /// VMs and removes it (and children) from the declared set.
  Future<void> deleteCollection(String path) async {
    await _ensureLoaded();
    for (final vm in state.keys.toList()) {
      await _mutateTags(
        vm,
        (current) => tagsForCollectionDelete(current, path),
      );
    }
    // The persist above spans an await — the provider may be gone by
    // the time it resolves, and ref.read on a dead ref throws.
    if (!ref.mounted) return;
    await ref.read(vmCollectionsProvider.notifier).undeclare(path);
  }

  bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    final sa = Set.of(a);
    final sb = Set.of(b);
    return sa.length == sb.length && sa.containsAll(sb);
  }
}

/// Explicitly declared collections (may be empty). Persisted as a
/// JSON list under [prefVmCollections]; derived collections (from
/// `group:*` tags) merge with these at render time.
class VmCollectionsController extends Notifier<Set<String>> {
  /// The initial load kicked off by [build] — mutations await it or
  /// they compute from the empty set and persist an incomplete one.
  Future<void>? _loaded;

  @override
  Set<String> build() {
    _loaded = _load();
    unawaitedLogged(_loaded, AppLog.preferences, 'load vm collections');
    return const {};
  }

  Future<void> _ensureLoaded() async {
    try {
      await _loaded;
    } catch (_) {}
  }

  Future<void> _load() async {
    final raw = await ref
        .read(preferencesRepositoryProvider)
        .getAs<String>(prefVmCollections);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        if (!ref.mounted) return;
        // Drop legacy names that cannot round-trip through the
        // `path:label` tag encoding — they can never hold members.
        state = {
          ...state,
          for (final e in decoded)
            if (isValidCollectionPath('$e')) '$e',
        };
      }
    } catch (_) {
      // Corrupted pref: start empty rather than crash the app.
    }
  }

  Future<void> _persist(Set<String> next) {
    state = next;
    final list = next.toList()..sort();
    return ref
        .read(preferencesRepositoryProvider)
        .set(prefVmCollections, jsonEncode(list));
  }

  Future<void> declare(String name) async {
    await _ensureLoaded();
    final trimmed = name.trim();
    if (trimmed.isEmpty ||
        state.contains(trimmed) ||
        !isValidCollectionPath(trimmed)) {
      return;
    }
    await _persist({...state, trimmed});
  }

  Future<void> undeclare(String name) async {
    await _ensureLoaded();
    await _persist(
      state.where((n) => n != name && !n.startsWith('$name/')).toSet(),
    );
  }

  /// Rename [oldPath] → [newPath] including descendants (`a/x` → `b/x`).
  Future<void> rename(String oldPath, String newPath) async {
    await _ensureLoaded();
    if (!isValidCollectionPath(newPath)) return;
    await _persist({
      for (final n in state)
        if (n == oldPath)
          newPath
        else if (n.startsWith('$oldPath/'))
          '$newPath${n.substring(oldPath.length)}'
        else
          n,
    });
  }
}

/// Declared collection names — merged with tag-derived collections
/// when the machine list groups VMs.
final vmCollectionsProvider =
    NotifierProvider<VmCollectionsController, Set<String>>(
      VmCollectionsController.new,
    );

/// VM name → tags map.
final vmTagsProvider =
    NotifierProvider<VmTagsController, Map<String, List<String>>>(
      VmTagsController.new,
    );

/// Sorted set of every tag in use (for the filter chips row).
/// Watches the state map — `.notifier` alone is stable and would
/// leave this provider serving the first computation forever.
final allVmTagsProvider = Provider<List<String>>((ref) {
  ref.watch(vmTagsProvider);
  return ref.read(vmTagsProvider.notifier).allTags;
});
