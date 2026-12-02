/// One parsed `df -kT` row: a mounted filesystem's capacity in bytes.
class GuestFsUsage {
  const GuestFsUsage({
    required this.mount,
    required this.fstype,
    required this.total,
    required this.used,
    required this.avail,
  });
  final String mount;
  final String fstype;
  final int total;
  final int used;
  final int avail;
}

/// Parses `df -kT` output (KiB blocks, type column) into per-mount
/// usage rows. Pseudo filesystems (proc, sysfs, tmpfs, devtmpfs,
/// overlay plumbing) are dropped — the report answers "how full is
/// the guest's real storage". Returns null when nothing parsed so
/// callers fall back to the raw text.
List<GuestFsUsage>? parseDfKT(String stdout) {
  const skipTypes = {
    'proc',
    'sysfs',
    'devtmpfs',
    'tmpfs',
    'devpts',
    'cgroup',
    'cgroup2',
    'overlay',
    'squashfs',
    'autofs',
    'mqueue',
    'hugetlbfs',
    'debugfs',
    'tracefs',
    'securityfs',
    'pstore',
    'bpf',
    'configfs',
    'fusectl',
    'ramfs',
    'efivarfs',
    'nsfs',
  };
  final rows = <GuestFsUsage>[];
  for (final line in stdout.split('\n')) {
    final p = line.trim().split(RegExp(r'\s+'));
    // df -kT: Filesystem Type 1K-blocks Used Available Use% Mounted on.
    // Local devices start with '/' and remote mounts carry a ':' in the
    // source (server:/export, host:6789:/vol, user@host:/share); pseudo
    // filesystems match neither and the header fails the numeric parse.
    if (p.length < 7 || !(p[0].startsWith('/') || p[0].contains(':'))) {
      continue;
    }
    final kb = [for (final s in p.sublist(2, 5)) int.tryParse(s)];
    if (kb.any((v) => v == null)) continue;
    if (skipTypes.contains(p[1])) continue;
    rows.add(
      GuestFsUsage(
        mount: p.sublist(6).join(' '),
        fstype: p[1],
        total: kb[0]! * 1024,
        used: kb[1]! * 1024,
        avail: kb[2]! * 1024,
      ),
    );
  }
  return rows.isEmpty ? null : rows;
}
