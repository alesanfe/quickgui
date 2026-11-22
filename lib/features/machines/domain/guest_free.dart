/// Parses Linux `free -k` output (KiB) into byte counts keyed by row
/// — Mem total/used/free/available and Swap total/used. Returns null
/// when the output does not look like `free` (Windows guests, missing
/// procps, BSD variants) so callers can fall back to the raw text.
Map<String, int>? parseFreeK(String stdout) {
  final mem = <String, int>{};
  for (final line in stdout.split('\n')) {
    final parts = line.trim().split(RegExp(r'\s+'));
    if (parts.length < 3) continue;
    int? kb(String s) {
      final v = int.tryParse(s);
      return v == null ? null : v * 1024;
    }

    switch (parts[0]) {
      case 'Mem:':
        for (final (i, key) in [
          (1, 'total'),
          (2, 'used'),
          (3, 'free'),
          (6, 'available'),
        ]) {
          if (parts.length > i) {
            final v = kb(parts[i]);
            if (v != null) mem[key] = v;
          }
        }
      case 'Swap:':
        for (final (i, key) in [(1, 'swap-total'), (2, 'swap-used')]) {
          if (parts.length > i) {
            final v = kb(parts[i]);
            if (v != null) mem[key] = v;
          }
        }
    }
  }
  return mem.containsKey('total') ? mem : null;
}
