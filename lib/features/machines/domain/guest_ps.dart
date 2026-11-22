/// One `ps aux` row, trimmed to what the report shows.
class GuestProcess {
  const GuestProcess({
    required this.user,
    required this.pid,
    required this.cpu,
    required this.mem,
    required this.command,
  });

  final String user;
  final int pid;
  final double cpu;
  final double mem;
  final String command;
}

/// Parses `ps aux --sort=-%cpu` output: a header row then one line per
/// process. Header variants across procps versions are tolerated (with
/// or without the leading `USER` column match), malformed lines are
/// skipped and null is returned when nothing parses — non-Linux guests
/// fall back to raw output upstream.
List<GuestProcess>? parsePsAux(String stdout, {int top = 10}) {
  final lines = stdout.trim().split('\n');
  if (lines.length < 2) return null;
  final procs = <GuestProcess>[];
  for (final line in lines.skip(1)) {
    // USER PID %CPU %MEM VSZ RSS TTY STAT START TIME COMMAND
    final parts = line.trim().split(RegExp(r'\s+'));
    if (parts.length < 11) continue;
    final pid = int.tryParse(parts[1]);
    final cpu = double.tryParse(parts[2]);
    final mem = double.tryParse(parts[3]);
    if (pid == null || cpu == null || mem == null) continue;
    procs.add(
      GuestProcess(
        user: parts[0],
        pid: pid,
        cpu: cpu,
        mem: mem,
        command: parts.sublist(10).join(' '),
      ),
    );
  }
  if (procs.isEmpty) return null;
  return procs.take(top).toList();
}
