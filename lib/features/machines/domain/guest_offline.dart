/// GUEST-03: one entry of a `virt-ls -l` listing inside a stopped
/// VM's disk. [isDir] drives navigation, [isLink] marks symlinks
/// (libguestfs does not resolve them for display).
class OfflineEntry {
  const OfflineEntry(this.name, {required this.isDir, required this.isLink});
  final String name;
  final bool isDir;
  final bool isLink;
}

/// Parses `virt-ls -l` output — `ls -l`-style rows:
///   drwxr-xr-x 2 root root 4096 Mar 18  2022 etc
///   lrwxrwxrwx 1 root root    7 ... bin -> usr/bin
/// Returns null when the output doesn't look like a listing (error
/// text, empty), so callers can show raw stderr instead.
List<OfflineEntry>? parseVirtLs(String out) {
  final entries = <OfflineEntry>[];
  for (final raw in out.split('\n')) {
    final line = raw.trimRight();
    if (line.isEmpty) continue;
    final m = RegExp(
      r'^([bcdlps-])[rwxstST-]{9}\s+\d+\s+\S+\s+\S+\s+\d+\s+'
      r'\S+\s+\S+\s+\S+\s+(.+)$',
    ).firstMatch(line);
    // Skip headers/blank fragments ("total 52"); a wholly
    // non-listing output resolves to null below.
    if (m == null) continue;
    var name = m.group(2)!;
    final link = m.group(1) == 'l';
    // `name -> target` — keep the link's own name only.
    if (link) {
      final arrow = name.indexOf(' -> ');
      if (arrow > 0) name = name.substring(0, arrow);
    }
    if (name == '.' || name == '..') continue;
    entries.add(OfflineEntry(name, isDir: m.group(1) == 'd', isLink: link));
  }
  return entries.isEmpty ? null : entries;
}
