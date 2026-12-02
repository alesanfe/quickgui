/// Parses `/proc/loadavg`: "0.42 0.36 0.30 2/412 1234" — three load
/// averages plus the running/total process counts. Returns null for
/// anything that does not match so non-Linux guests fall back to raw.
Map<String, String>? parseLoadavg(String stdout) {
  final p = stdout.trim().split(RegExp(r'\s+'));
  if (p.length < 5) return null;
  final loads = [for (final s in p.take(3)) double.tryParse(s)];
  if (loads.any((v) => v == null)) return null;
  final procs = p[3].split('/');
  if (procs.length != 2 ||
      int.tryParse(procs[0]) == null ||
      int.tryParse(procs[1]) == null) {
    return null;
  }
  return {
    '1 min': '${loads[0]}',
    '5 min': '${loads[1]}',
    '15 min': '${loads[2]}',
    'processes': '${procs[0]} running / ${procs[1]} total',
  };
}
