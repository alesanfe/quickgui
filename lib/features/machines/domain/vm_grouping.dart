/// Collection grouping for the machine library (QG-032).
///
/// The tag convention `group:name` already exists for organising VMs;
/// the part before the first colon names the collection. `_favorite`
/// and other underscore-prefixed internal tags never name a
/// collection, and a tag that ends at the colon (`"web:"`) is ignored.
library;

/// The collection a VM belongs to, or null when ungrouped.
String? vmCollection(Iterable<String> tags) {
  final sorted = tags.toList()..sort();
  for (final tag in sorted) {
    if (tag.startsWith('_')) continue;
    final colon = tag.indexOf(':');
    if (colon > 0 && colon < tag.length - 1) {
      return tag.substring(0, colon);
    }
  }
  return null;
}

/// Whether [tag] claims collection membership (`path:label`). Any
/// non-underscore tag with a non-empty prefix and suffix counts —
/// there is no reserved `group:` literal.
bool isCollectionTag(String tag) {
  if (tag.startsWith('_')) return false;
  final colon = tag.indexOf(':');
  return colon > 0 && colon < tag.length - 1;
}

/// The collection path a membership tag points at (`a/b:x` → `a/b`).
String? collectionTagPath(String tag) =>
    isCollectionTag(tag) ? tag.substring(0, tag.indexOf(':')) : null;

/// Whether [path] round-trips through the `path:label` tag encoding —
/// the inverse of [collectionTagPath]. A colon would end the path at
/// the first `:` (`a:b:x` parses back as `a`), a leading underscore
/// makes [isCollectionTag] ignore the membership entirely, and empty
/// `/` segments break descendant matching (`a//b`, `/a`, `a/`).
bool isValidCollectionPath(String path) {
  if (path.isEmpty || path.startsWith('_')) return false;
  if (path.contains(':')) return false;
  return path.split('/').every((s) => s.isNotEmpty);
}

/// Tags after moving a VM into [collection] (null → ungrouped). All
/// membership tags are replaced — the list renderer only honours the
/// first sorted one, so leaving extras would produce a phantom
/// assignment. The label part is preserved when the VM already has a
/// tag under [collection]; otherwise the VM name is used as the
/// label (`collection:vm`) so the tag stays self-describing.
List<String> tagsForCollectionMove(
  Iterable<String> tags,
  String? collection,
  String vmName,
) {
  final kept = tags.where((t) => !isCollectionTag(t)).toList();
  if (collection == null) return kept;
  final existing = tags.firstWhere(
    (t) => collectionTagPath(t) == collection,
    orElse: () => '',
  );
  final label = existing.isEmpty
      ? vmName
      : existing.substring(existing.indexOf(':') + 1);
  return [...kept, '$collection:$label'];
}

/// Tags after renaming collection [oldPath] to [newPath]. Descendant
/// paths move with their parent: `a/x:y` → `b/x:y` when `a` → `b`.
/// Labels after the colon are preserved.
List<String> tagsForCollectionRename(
  Iterable<String> tags,
  String oldPath,
  String newPath,
) {
  return [
    for (final tag in tags)
      if (collectionTagPath(tag) case final path?
          when path == oldPath || path.startsWith('$oldPath/'))
        '$newPath${path.substring(oldPath.length)}'
            '${tag.substring(tag.indexOf(':'))}'
      else
        tag,
  ];
}

/// Tags after deleting [path]: strips `path:*` membership and every
/// `path/*:*` descendant membership, leaving other tags untouched.
List<String> tagsForCollectionDelete(Iterable<String> tags, String path) {
  return tags.where((tag) {
    final p = collectionTagPath(tag);
    return p == null || (p != path && !p.startsWith('$path/'));
  }).toList();
}

/// Groups [vms] by collection preserving the input order inside each
/// group. Collections sort alphabetically; ungrouped VMs always come
/// last so ad-hoc machines never hide between named collections.
Map<String?, List<String>> groupMachines(
  Iterable<String> vms,
  Map<String, List<String>> tagsByVm, {
  Set<String> declared = const {},
}) {
  final grouped = <String?, List<String>>{
    for (final name in declared.where((n) => n.isNotEmpty)) name: [],
  };
  for (final vm in vms) {
    final collection = vmCollection(tagsByVm[vm] ?? const <String>{});
    grouped.putIfAbsent(collection, () => []).add(vm);
  }
  final sortedKeys = grouped.keys.toList()
    ..sort((a, b) {
      if (a == null) return 1;
      if (b == null) return -1;
      return a.toLowerCase().compareTo(b.toLowerCase());
    });
  return {for (final key in sortedKeys) key: grouped[key]!};
}
