import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:quickgui/infrastructure/process/host_platform.dart'
    as host_platform;
import 'package:quickgui/infrastructure/process/host_process.dart';
import 'package:quickgui/features/diagnostics/application/ports/host_probe.dart';
import 'package:quickgui/app/app_version.dart';
import 'package:quickgui/features/settings/application/ports/preferences_repository.dart';
import 'package:quickgui/core/constants/preference_keys.dart';

/// Signature of a host command runner (`exe`, `args`) -> result.
typedef HostRun = Future<ProcessResult> Function(String exe, List<String> args);

/// Real host probe. Tool and disk checks go through [runHost] so they
/// also work from inside the Flatpak sandbox.
class SystemHostProbe implements HostProbe {
  SystemHostProbe(this._prefs, {HostRun? run}) : _run = run ?? runHost;
  final PreferencesRepository _prefs;
  final HostRun _run;

  @override
  Future<bool> hasTool(String name) async =>
      (await _run('which', [name])).exitCode == 0;

  @override
  Future<bool> hasKvm() async =>
      Platform.isMacOS || File('/dev/kvm').existsSync();

  @override
  Future<String> workingDirectory() async {
    final v = await _prefs.get(prefWorkingDirectory);
    return v is String && v.isNotEmpty
        ? v
        : host_platform.fallbackWorkingDirectory();
  }

  @override
  Future<int?> freeSpaceBytes(String directory) async {
    final r = await _run('df', ['-Pk', directory]);
    if (r.exitCode != 0) return null;
    final lines = '${r.stdout}'.trim().split('\n');
    if (lines.length < 2) return null;
    final cols = lines.last.split(RegExp(r'\s+'));
    final kb = cols.length > 3 ? int.tryParse(cols[3]) : null;
    return kb == null ? null : kb * 1024;
  }

  @override
  Future<({int? ramBytes, int cpuCount})> hostResources() async {
    final cpus = Platform.numberOfProcessors;
    int? mem;
    if (Platform.isLinux) {
      try {
        final line = File('/proc/meminfo')
            .readAsLinesSync()
            .firstWhere((l) => l.startsWith('MemTotal:'));
        final kb = int.tryParse(line.split(RegExp(r'\s+'))[1]);
        mem = kb == null ? null : kb * 1024;
      } catch (_) {
        mem = null;
      }
    } else if (Platform.isMacOS) {
      final r = await _run('sysctl', ['-n', 'hw.memsize']);
      mem = int.tryParse('${r.stdout}'.trim());
    }
    return (ramBytes: mem, cpuCount: cpus);
  }

  @override
  Future<int?> hostAvailableMemoryBytes() async {
    if (Platform.isLinux) {
      // MemAvailable is the kernel's own estimate of what can be
      // allocated without swapping — present since 3.14, and strictly
      // more honest than MemFree (reclaimable page cache counts).
      try {
        final line = File('/proc/meminfo')
            .readAsLinesSync()
            .firstWhere((l) => l.startsWith('MemAvailable:'));
        final kb = int.tryParse(line.split(RegExp(r'\s+'))[1]);
        return kb == null ? null : kb * 1024;
      } catch (_) {
        return null;
      }
    }
    if (Platform.isMacOS) {
      // vm_stat pages are 4K on x86, 16K on arm64 — read the page
      // size rather than assuming. Free+inactive is the standard
      // "available" approximation; purgeable would refine it but the
      // gate only needs an honest floor.
      try {
        final pageSizeR = await _run('sysctl', ['-n', 'hw.pagesize']);
        final pageSize = int.tryParse('${pageSizeR.stdout}'.trim());
        final vmStat = await _run('vm_stat', []);
        if (pageSize == null) return null;
        var pages = 0;
        for (final line in '${vmStat.stdout}'.split('\n')) {
          final m = RegExp(r'^Pages (?:free|inactive):\s+(\d+)')
              .firstMatch(line.trim());
          if (m != null) pages += int.tryParse(m.group(1)!) ?? 0;
        }
        return pages == 0 ? null : pages * pageSize;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  @override
  String get homeDirectory => Platform.environment['HOME'] ?? '';

  @override
  String get appVersion => AppVersion.packageInfo?.version ?? 'unknown';

  @override
  Future<bool> canWriteToDirectory(String path) async =>
      host_platform.isWritableDirectory(path);

  @override
  Future<bool> directoryExists(String path) async =>
      Directory(path).existsSync();

  @override
  String get fallbackWorkingDirectory =>
      host_platform.fallbackWorkingDirectory();

  @override
  Future<String?> terminalEmulator() async {
    // Prefer the distribution's x-terminal-emulator alternative when it
    // resolves to a supported emulator.
    final which = await _run('which', ['x-terminal-emulator']);
    final candidate = '${which.stdout}'.trim();
    if (which.exitCode == 0 && candidate.isNotEmpty) {
      final resolved = await _run('readlink', ['-f', candidate]);
      final target = resolved.exitCode == 0
          ? '${resolved.stdout}'.trim()
          : candidate;
      final name = p.basenameWithoutExtension(target);
      return _supportedTerminalEmulators.contains(name) ? name : null;
    }
    for (final terminal in _supportedTerminalEmulators) {
      if (await hasTool(terminal)) return terminal;
    }
    return null;
  }

  @override
  Future<bool> isPidAlive(int pid) async =>
      (await _run('kill', ['-0', '$pid'])).exitCode == 0;

  @override
  Future<bool> isVmProcess(int pid, String vmName) async {
    if (Platform.isWindows) {
      // No cheap cmdline probe on Windows — plain liveness, exactly
      // the behaviour callers had before this check existed.
      return isPidAlive(pid);
    }
    // `ps` runs through the host runner, so the Flatpak sandbox does
    // not blind the probe (its own /proc shows only the sandbox).
    // A dead pid is a non-zero exit — one spawn answers liveness AND
    // identity. `command=` prints the full argv with no header on
    // both procps (Linux) and BSD ps (macOS).
    final r = await _run('ps', ['-p', '$pid', '-o', 'command=']);
    if (r.exitCode != 0) return false;
    final cmdline = '${r.stdout}';
    if (cmdline.trim().isEmpty) {
      // The command line is hidden (kernel thread, permissions) —
      // fall back to liveness rather than invent a negative.
      return true;
    }
    // quickemu's qemu always carries the machine's state dir in argv
    // (monitor/serial sockets, the pidfile) or a process=<vm> name —
    // the same invariant the kill path relies on. A live process
    // whose argv matches neither is a recycled pid, not this VM.
    return cmdline.contains('/$vmName/') ||
        cmdline.contains('process=$vmName,') ||
        cmdline.trim().endsWith('process=$vmName');
  }

  @override
  Future<bool> isTcpPortOccupied(int port) async {
    Socket? socket;
    try {
      // A completed connect is the whole answer — no banner wait, no
      // protocol expectation. Localhost refuses fast when nothing
      // listens, so the timeout only guards pathological filters.
      socket = await Socket.connect(
        'localhost',
        port,
        timeout: const Duration(seconds: 2),
      );
      unawaited(socket.done.catchError((Object _) {}));
      return true;
    } catch (_) {
      return false;
    } finally {
      socket?.destroy();
    }
  }

  @override
  Future<bool> isSshAlive(int port) async {
    Socket? socket;
    try {
      // Both the connect and the banner read are time-bounded — a port
      // that answers TCP but never sends an SSH banner (a stale forward
      // or any other silent service) would otherwise hang every row's
      // probe forever.
      socket = await Socket.connect(
        'localhost',
        port,
        timeout: const Duration(seconds: 3),
      );
      // done completes with the socket's stored error on a broken
      // pipe; consume it so it cannot escape the zone unhandled.
      unawaited(socket.done.catchError((Object _) {}));
      // TCP segmentation can split the banner anywhere — 'SSH-' may
      // straddle two packets, so the match runs on the text
      // accumulated across chunks, not per chunk.
      final banner = StringBuffer();
      return await socket
          .any((chunk) {
            banner.write(utf8.decode(chunk, allowMalformed: true));
            return banner.toString().contains('SSH');
          })
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      return false;
    } finally {
      socket?.destroy();
    }
  }

  @override
  Future<List<String>> missingMacosRequirements(String release) async {
    final flags = await _hostCpuFlags();
    if (flags.isEmpty) {
      // CPU flags could not be detected; do not block the user.
      return const [];
    }
    return (requirements[release] ?? const ['sse4_1'])
        .where((flag) => !flags.contains(flag))
        .toList();
  }

  static final _lsusbLine = RegExp(
    r'Bus\s+\S+\s+Device\s+\S+:\s+ID\s+([0-9a-fA-F]{4}):([0-9a-fA-F]{4})\s*(.*)',
  );

  @override
  Future<List<({String vendorId, String productId, String label})>>
  usbDevices() async {
    try {
      final r = await _run('lsusb', const []);
      if (r.exitCode != 0) return const [];
      return [
        for (final line in '${r.stdout}'.split('\n'))
          if (_lsusbLine.firstMatch(line) case final m?)
            (vendorId: m[1]!, productId: m[2]!, label: m[3]!.trim()),
      ];
    } catch (_) {
      return const [];
    }
  }

  static final _qemuUsbHost = RegExp(
    'vendorid=0x([0-9a-fA-F]+),productid=0x([0-9a-fA-F]+)',
  );

  @override
  Future<Set<String>> usbBusyIds() async {
    // No shell needed: /proc/*/cmdline of qemu-system-* processes shows
    // every `-device usb-host,vendorid=0x…,productid=0x…` claim.
    final busy = <String>{};
    try {
      final proc = Directory('/proc');
      if (!proc.existsSync()) return busy;
      for (final entry in proc.listSync()) {
        final pid = int.tryParse(entry.uri.pathSegments.last);
        if (pid == null) continue;
        try {
          final cmd = File('${entry.path}/cmdline')
              .readAsStringSync()
              .replaceAll('\x00', ' ');
          if (!cmd.contains('qemu-system')) continue;
          for (final m in _qemuUsbHost.allMatches(cmd)) {
            busy.add('${m[1]!.toLowerCase()}:${m[2]!.toLowerCase()}');
          }
        } catch (_) {}
      }
    } catch (_) {}
    return busy;
  }

  // Display + network controllers are both vfio-pci candidates — the
  // launcher binds gpu_passthrough BDFs class-agnostically (NET-11), so
  // NICs are offered tagged so users can tell a NIC from a GPU.
  static final _lspciGpuLine = RegExp(
    r'^([0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-7])\s+'
    r'(?:(VGA|3D|Display)|(Ethernet|Network))[^:]*:\s*(.*)',
  );

  static final _lspciDriverLine = RegExp(r'Kernel driver in use:\s*(\S+)');

  @override
  Future<List<({String pciAddress, String label})>> gpuDevices() async {
    try {
      // -k adds a "Kernel driver in use:" line under each device —
      // NET-11: a NIC still bound to its host driver is flagged so
      // the picker warns before dropping host connectivity.
      final r = await _run('lspci', ['-nnk']);
      if (r.exitCode != 0) return const [];
      final out = <({String pciAddress, String label})>[];
      var lastIsNic = false;
      final deviceLine = RegExp(r'^[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-7] ');
      for (final line in '${r.stdout}'.split('\n')) {
        if (_lspciGpuLine.firstMatch(line) case final m?) {
          lastIsNic = m[2] == null;
          out.add((
            pciAddress: '0000:${m[1]!}',
            label: m[2] != null ? m[4]!.trim() : '[NIC] ${m[4]!.trim()}',
          ));
          continue;
        }
        if (deviceLine.hasMatch(line)) lastIsNic = false;
        final dm = _lspciDriverLine.firstMatch(line);
        if (lastIsNic && dm != null) {
          lastIsNic = false;
          final drv = dm[1]!;
          if (drv != 'vfio-pci') {
            final last = out.removeLast();
            out.add((
              pciAddress: last.pciAddress,
              label: '${last.label} · in use: $drv',
            ));
          }
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<bool> iommuAvailable() async {
    try {
      final r = await _run('sh', [
        '-c',
        'ls -d /sys/kernel/iommu_groups/* >/dev/null 2>&1',
      ]);
      return r.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<int?> diskImageUsageBytes(String path) async {
    try {
      final r = await _run('qemu-img', ['info', '--output=json', path]);
      if (r.exitCode == 0) {
        final decoded = jsonDecode('${r.stdout}');
        if (decoded is Map && decoded['actual-size'] is int) {
          return decoded['actual-size'] as int;
        }
      }
    } catch (_) {
      // qemu-img absent or the file is not a valid image — fall back
      // to the apparent file length below.
    }
    try {
      final f = File(path);
      return f.existsSync() ? f.lengthSync() : null;
    } catch (_) {
      return null;
    }
  }

  @override
  String get sessionType => host_platform.HostPlatform.sessionType;

  @override
  Map<String, dynamic> sessionEnvironment() => {
    'session_type': host_platform.HostPlatform.sessionType,
    'wayland_display':
        (Platform.environment['WAYLAND_DISPLAY'] ?? '').isNotEmpty,
    'x11_display': (Platform.environment['DISPLAY'] ?? '').isNotEmpty,
    'gdk_backend': Platform.environment['GDK_BACKEND'] ?? 'auto',
    'flatpak': host_platform.HostPlatform.isFlatpak,
  };
}

/// Terminal emulators quickgui knows how to pass a command to.
final _supportedTerminalEmulators = [
  if (Platform.isMacOS) 'osascript',
  'alacritty',
  'cool-retro-term',
  'foot',
  'gnome-terminal',
  'guake',
  'kgx',
  'kitty',
  'mate-terminal',
  'konsole',
  'lxterm',
  'lxterminal',
  'pterm',
  'sakura',
  'terminator',
  'tilix',
  'uxterm',
  'uxrvt',
  'wezterm',
  'xfce4-terminal',
  'xrvt',
];

/// CPU feature requirements for each macOS release, mirroring quickemu.
const requirements = {
  'ventura': ['sse4_2', 'avx2'],
  'sonoma': ['sse4_2', 'avx2'],
  'sequoia': ['sse4_2', 'avx2'],
  'tahoe': ['sse4_2', 'avx2'],
  'catalina': ['sse4_2'],
  'big-sur': ['sse4_2'],
  'monterey': ['sse4_2'],
};

/// Host CPU flags, lower-cased and normalised (e.g. "SSE4.2" -> "sse4_2").
Future<Set<String>> _hostCpuFlags() async {
  final flags = <String>{};
  try {
    if (Platform.isMacOS) {
      for (final key in [
        'machdep.cpu.features',
        'machdep.cpu.leaf7_features',
      ]) {
        // Deliberately not runHost(): Flatpak only exists on Linux, so
        // on macOS there is no sandbox to escape and sysctl must run
        // in-process (flatpak-spawn does not exist there).
        final result = await Process.run('sysctl', ['-n', key]);
        flags.addAll(
          '${result.stdout}'
              .toLowerCase()
              .split(RegExp(r'\s+'))
              .map((f) => f.replaceAll('.', '_')),
        );
      }
    } else {
      flags.addAll(
        File('/proc/cpuinfo')
            .readAsStringSync()
            .toLowerCase()
            .split(RegExp(r'\s+')),
      );
    }
  } catch (_) {
    // Could not determine CPU flags; leave the set empty.
  }
  return flags;
}
