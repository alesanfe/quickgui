/// Parses Linux `free -k` output (KiB) into byte counts keyed by row
/// — Mem total/used/free/available and Swap total/used. Returns null
/// when the output does not look like `free` (Windows guests, missing
/// procps, BSD variants) so callers can fall back to the raw text.
Map<String, int>? parseFreeK(String stdout) {
  // Column layout comes from the header row when present: old
  // procps/busybox print "… shared buffers cached" where new ones
  // print "… shared buff/cache available" — both Mem rows have six
  // values, so only the header tells index 6 apart.
  // -1 = header present but has no 'available' column; null = no
  // header seen (keep the historical index-6 guess).
  int? availableCol;
  for (final line in stdout.split('\n')) {
    final p = line.trim().split(RegExp(r'\s+'));
    if (p.isNotEmpty && p.first == 'total') {
      final idx = p.indexOf('available');
      // Header column i lands at parts index i+1 on the Mem: row
      // ('Mem:' occupies slot 0 like 'total' does on the header).
      availableCol = idx < 0 ? -1 : idx + 1;
      break;
    }
  }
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
        for (final (i, key) in [(1, 'total'), (2, 'used'), (3, 'free')]) {
          if (parts.length > i) {
            final v = kb(parts[i]);
            if (v != null) mem[key] = v;
          }
        }
        // No header → keep the historical index-6 guess; a header
        // without 'available' (-1) suppresses the column entirely.
        final availIdx = availableCol ?? 6;
        if (availIdx >= 0 && parts.length > availIdx) {
          final v = kb(parts[availIdx]);
          if (v != null) mem['available'] = v;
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
