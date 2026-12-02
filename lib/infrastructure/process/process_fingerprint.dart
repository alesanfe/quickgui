import 'dart:io';

/// QG-006: identity of a host process — pid plus the two facts that
/// survive pid recycling: the kernel start time (field 22 of
/// `/proc/<pid>/stat`) and the executable the pid actually runs
/// (`/proc/<pid>/exe` basename, falling back to the comm field).
///
/// A pid alone lies: kernels recycle them, and a recycled pid that
/// now hosts an unrelated process would feed foreign counters to the
/// VM samplers — CPU% borrowed from a browser, "idle" measured on a
/// shell. Keeping a fingerprint lets a consumer detect three cases
/// with one call: same process (identical fingerprint), dead pid
/// (unreadable), recycled pid (readable, different fingerprint).
///
/// Off-Linux there is no `/proc`: [read] always returns null, and
/// consumers keep trusting a backend-reported pid without
/// re-resolution — there is no signal to validate against.
class ProcessFingerprint {
  const ProcessFingerprint({
    required this.pid,
    required this.startTime,
    required this.exe,
    required this.cpuJiffies,
  });

  final int pid;

  /// Field 22 of `/proc/<pid>/stat` — jiffies since boot when the
  /// process was created. Two incarnations of one pid differ here.
  final int startTime;

  /// Basename of the `/proc/<pid>/exe` symlink target, or the comm
  /// field when the link cannot be read.
  final String exe;

  /// utime+stime (fields 14–15) — total CPU jiffies consumed.
  final int cpuJiffies;

  /// Test hook: unit tests substitute /proc reads to stage process
  /// identity transitions (pid recycling under a live pid) the kernel
  /// will not produce on demand. Always reset to null after use.
  static ProcessFingerprint? Function(int pid)? debugReadOverride;

  /// Snapshot [pid]'s identity, or null when `/proc` cannot be read
  /// (dead process, permission denied, or non-Linux host).
  static ProcessFingerprint? read(int pid) {
    final override = debugReadOverride;
    if (override != null) return override(pid);
    if (!Platform.isLinux || pid <= 0) return null;
    try {
      final s = File('/proc/$pid/stat').readAsStringSync();
      // comm may contain spaces and parens — everything before the
      // last ')' is field 2; after it come fields 3.., space-split.
      final close = s.lastIndexOf(')');
      final comm = s.substring(s.indexOf('(') + 1, close);
      final f = s.substring(close + 2).split(' ');
      return ProcessFingerprint(
        pid: pid,
        startTime: int.parse(f[19]),
        exe: _exeName(pid) ?? comm,
        cpuJiffies: int.parse(f[11]) + int.parse(f[12]),
      );
    } catch (_) {
      return null;
    }
  }

  static String? _exeName(int pid) {
    try {
      final target = Link('/proc/$pid/exe').targetSync();
      final name = target.split('/').last;
      return name.isEmpty ? null : name;
    } catch (_) {
      return null;
    }
  }

  /// True when [other] is the same live process — identical pid,
  /// start time and executable. A recycled pid fails at least one.
  bool sameIdentityAs(ProcessFingerprint other) =>
      pid == other.pid && startTime == other.startTime && exe == other.exe;

  /// Whether [pid] still hosts the process this fingerprint captured.
  /// False for dead pids and for pids recycled by another process.
  bool get stillValid {
    final now = read(pid);
    return now != null && sameIdentityAs(now);
  }
}
