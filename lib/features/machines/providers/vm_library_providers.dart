import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/domain/guest_ip.dart';
import 'package:quickgui/features/machines/domain/library_pool.dart';
import 'package:quickgui/features/machines/domain/vom_probe.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:quickgui/features/machines/providers/tracked_backend_provider.dart';
import 'package:quickgui/infrastructure/quickemu/vm_event_log.dart';

class LibraryMachine {
  const LibraryMachine({
    required this.name,
    required this.confPath,
    required this.state,
    required this.values,
    this.pid,
    this.diskBytes,
    this.pool = '',
  });

  final String name;
  final String confPath;
  final String state;
  final Map<String, String?> values;
  final int? pid;
  final int? diskBytes;

  /// STO-04: pool directory that holds this machine's .conf. Empty in
  /// tests that build machines without a pool scan.
  final String pool;

  bool get active => state == 'running' || state == 'paused';
}

/// STO-04: every pool the library scans — the resolved primary working
/// directory plus registered extras. Deduplicated by normalized path.
/// QGUI-P0-062: a pool whose directory cannot be read stays in the
/// list flagged unavailable (see [LibraryPool.available]) instead of
/// dropping out silently.
final libraryPoolsProvider = FutureProvider<List<LibraryPool>>((ref) async {
  final probe = ref.watch(hostProbeProvider);
  final directory = await probe.workingDirectory();
  final primary = directory.isEmpty
      ? ref.watch(workingDirectoryProvider)
      : directory;
  final raw = await ref
      .watch(preferencesRepositoryProvider)
      .getAs<String>(prefExtraLibraryDirs);
  final primaryNorm = p.normalize(primary);
  final pools = <LibraryPool>[];
  for (final path in libraryPoolPaths(primary, parseLibraryDirPref(raw))) {
    // QGUI-P0-062: an unreadable pool is kept in the list flagged
    // unavailable rather than dropped — dropping it would make its
    // machines vanish from the library with no explanation, and a
    // transient mount failure must not look like data loss. The check
    // goes through the probe so this layer keeps no dart:io dependency
    // of its own.
    final available = await probe.directoryExists(path);
    pools.add(
      LibraryPool(
        path: path,
        freeBytes: available ? await probe.freeSpaceBytes(path) : null,
        primary: path == primaryNorm,
        available: available,
      ),
    );
  }
  return pools;
});

/// Resolves which pool directory a named machine lives in — the
/// library's own scan result. Falls back to the primary pool so
/// pre-pool call sites behave exactly as before.
// ignore: specify_nonobvious_property_types
final vmPoolForProvider = FutureProvider.family<String, String>((
  ref,
  vmName,
) async {
  final library = await ref.watch(vmLibraryProvider.future);
  for (final m in library) {
    if (m.name == vmName && m.pool.isNotEmpty) return m.pool;
  }
  final pools = await ref.watch(libraryPoolsProvider.future);
  for (final pool in pools) {
    if (pool.primary) return pool.path;
  }
  if (pools.isEmpty) {
    final String wd = ref.watch(workingDirectoryProvider);
    return wd;
  }
  return pools.first.path;
});

/// Absolute path of the VM conf across every pool — null while the
/// pool list resolves; falls back to the primary pool when the conf
/// does not exist yet (create flows target it by default).
// ignore: specify_nonobvious_property_types
final vmConfPathForProvider = Provider.family<String?, String>((ref, vm) {
  final pools = ref.watch(libraryPoolsProvider).asData?.value;
  if (pools == null || pools.isEmpty) return null;
  for (final pool in pools) {
    final conf = p.join(pool.path, '$vm.conf');
    if (File(conf).existsSync()) return conf;
    final toml = p.join(pool.path, '$vm.toml');
    if (File(toml).existsSync()) return toml;
  }
  for (final pool in pools) {
    if (pool.primary) return p.join(pool.path, '$vm.conf');
  }
  return p.join(pools.first.path, '$vm.conf');
});

final vmLibraryProvider = FutureProvider<List<LibraryMachine>>((ref) async {
  final backend = ref.watch(backendProvider);
  final store = ref.watch(vmConfigStoreProvider);
  final probe = ref.watch(hostProbeProvider);
  final pools = await ref.watch(libraryPoolsProvider.future);
  if (pools.isEmpty) return [];
  final timer = Timer(const Duration(seconds: 10), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  const confKeys = [
    'guest_os',
    'ram',
    'cpu_cores',
    'disk_size',
    'disk_img',
    'boot',
    'network',
    'display',
    'viewer',
    'ssh_port',
    'spice_port',
    'iso',
    'public_dir',
    // NET-04: internal-segment membership is computed from confs —
    // extra_nics may also carry internal:<seg> rows. Same file pass,
    // no extra reads.
    'extra_nics',
  ];
  final confs = <(String, File)>[]; // (pool root, conf file)
  for (final pool in pools) {
    // QGUI-P0-062: an unavailable pool is surfaced in the pool list —
    // there is nothing to scan in it, and attempting the listing
    // would only error-tolerate what the flag already knows.
    if (!pool.available) continue;
    // libraryPoolsProvider resolves once — a pool deleted afterwards
    // stays in the list until prefs change. Its machines simply drop
    // out of the library; an unlistable dir must not sink the scan.
    // listSync instead of the async stream: the sync call also works
    // inside testWidgets/FakeAsync, where real async IO never gets
    // drained — the stream version leaves this provider in perpetual
    // loading there (the rest of the scan is sync IO for the same
    // reason, mirroring the manager's own scanner).
    try {
      for (final entry in Directory(pool.path).listSync(followLinks: false)) {
        if (entry is File && entry.path.endsWith('.conf')) {
          confs.add((pool.path, entry));
        }
      }
    } on FileSystemException {
      // Pool removed or unreadable since the pool list resolved.
    }
  }

  Future<LibraryMachine?> inspect((String, File) entry) async {
    final (poolPath, confFile) = entry;
    // One file pass for every needed key — read() re-reads the conf
    // per key, which cost 13 file reads per VM per refresh.
    final values = store.readKeys(confFile.path, confKeys);
    if (values['guest_os'] == null) return null;
    final name = p.basenameWithoutExtension(confFile.path);
    final status = await backend.inspectVirtualMachine(
      p.withoutExtension(confFile.path),
    );
    var state = status.state ?? 'stopped';
    final pidFile = File(p.join(poolPath, name, '$name.pid'));
    int? vmPid = status.pid;
    if (pidFile.existsSync()) {
      vmPid ??= int.tryParse(pidFile.readAsStringSync().trim());
      // Identity-aware liveness: bare isPidAlive trusts pid reuse —
      // a crashed VM's recycled pid (a browser, a shell) would keep
      // the machine looking 'running' forever, and every action on
      // it then fails or, worse, the close flow protects a phantom.
      if (vmPid != null && !await probe.isVmProcess(vmPid, name)) {
        state = 'stale';
      }
    }
    final disk = values['disk_img'];
    final diskFile = disk == null
        ? null
        : File(p.isAbsolute(disk) ? disk : p.join(poolPath, disk));
    return LibraryMachine(
      name: name,
      confPath: confFile.path,
      state: state,
      values: values,
      pid: vmPid,
      diskBytes: diskFile != null && diskFile.existsSync()
          ? diskFile.lengthSync()
          : null,
      pool: poolPath,
    );
  }

  // One uninspectable VM (backend spawn failure, torn pid file) must
  // not reject the whole batch — a single bad entry hides every VM.
  Future<LibraryMachine?> inspectSafely((String, File) e) async {
    try {
      return await inspect(e);
    } catch (_) {
      return null;
    }
  }

  // Each machine costs a backend spawn — run them concurrently but
  // bound the fan-out so a large library can't fork-bomb the host.
  final machines = <LibraryMachine>[];
  final seenNames = <String>{};
  for (var i = 0; i < confs.length; i += 8) {
    final end = i + 8 > confs.length ? confs.length : i + 8;
    for (final machine in (await Future.wait(
      confs.sublist(i, end).map(inspectSafely),
    )).nonNulls) {
      // QGUI-P0-062: the same machine name in two pools resolves to
      // the first pool — the same precedence vmConfPathForProvider
      // and the manager scan apply, so every surface agrees on which
      // conf a name means. The shadowed copy is not lost data: it
      // surfaces through shadowedLibraryVmsProvider with its pools.
      // (Chunk order preserves pool order, so first-seen here is the
      // earliest pool.)
      if (!seenNames.add(machine.name)) continue;
      machines.add(machine);
    }
  }
  machines.sort((a, b) => a.name.compareTo(b.name));
  return machines;
});

/// QGUI-P0-062 — machine names claimed in more than one pool. Every
/// surface resolves a duplicated name to the first pool (primary
/// first), so copies in later pools are unreachable by name: they do
/// not appear in the library, cannot be started and cannot be edited
/// — without this surface they would be invisible data the user never
/// learns about. One entry per shadowed copy. The scan mirrors the
/// library's validity rule (a conf without guest_os is not a machine)
/// so a broken copy in an earlier pool neither hides a valid later
/// one nor invents a phantom conflict; it stays cheap by reading one
/// key per file instead of running per-machine backend inspections.
final shadowedLibraryVmsProvider =
    FutureProvider<
      List<({String name, String winningPool, String shadowedPool})>
    >((ref) async {
      final store = ref.watch(vmConfigStoreProvider);
      final pools = await ref.watch(libraryPoolsProvider.future);
      final winner = <String, String>{}; // name → pool that owns it
      final shadowed =
          <({String name, String winningPool, String shadowedPool})>[];
      for (final pool in pools) {
        if (!pool.available) continue;
        final List<FileSystemEntity> entries;
        try {
          entries = Directory(pool.path).listSync(followLinks: false);
        } on FileSystemException {
          continue;
        }
        for (final entry in entries) {
          if (entry is! File || !entry.path.endsWith('.conf')) continue;
          final name = p.basenameWithoutExtension(entry.path);
          // Only a VALID copy can claim or be shadowed — the library
          // scan drops confs without a guest_os before they count as
          // machines, and this surface must agree with it exactly.
          final guestOs = store.readKeys(entry.path, const [
            'guest_os',
          ])['guest_os'];
          if (guestOs == null || guestOs.isEmpty) continue;
          final owner = winner[name];
          if (owner == null) {
            winner[name] = pool.path;
          } else {
            shadowed.add((
              name: name,
              winningPool: owner,
              shadowedPool: pool.path,
            ));
          }
        }
      }
      return shadowed;
    });

/// Newest mtime inside a VM directory — the "Last used" figure shown by
/// the details pane. Lives here so the directory scan stays off the
/// widget build path and refreshes with the library's 10s poll.
// ignore: specify_nonobvious_property_types
final vmLastUsedProvider = FutureProvider.family<DateTime?, String>((
  ref,
  vmDir,
) async {
  ref.watch(vmLibraryProvider);
  final dir = Directory(vmDir);
  if (!dir.existsSync()) return null;
  DateTime? newest;
  for (final entity in dir.listSync()) {
    try {
      final mtime = entity.statSync().modified;
      if (newest == null || mtime.isAfter(newest)) newest = mtime;
    } on FileSystemException {
      // Entry vanished mid-listing — skip it.
    }
  }
  return newest;
});

/// Boot-probe verdict for a VM directory — `<vmDir>/.vom-probe.json`,
/// written by `quickget-vm vom-probe`. Null means "no test on record";
/// a corrupt file degrades the same way rather than surfacing an
/// error, since the report is evidence, not configuration. Refreshes
/// with the library poll like [vmLastUsedProvider].
// ignore: specify_nonobvious_property_types
final vmProbeReportProvider = FutureProvider.family<VomProbeReport?, String>((
  ref,
  vmDir,
) async {
  ref.watch(vmLibraryProvider);
  final file = File(p.join(vmDir, '.vom-probe.json'));
  if (!file.existsSync()) return null;
  try {
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map<String, dynamic>) return null;
    return vomProbeReportFromMap(decoded);
  } catch (_) {
    return null;
  }
});

/// Actual disk usage of a qcow2 (`qemu-img info --output=json`), memoized
/// per resolved path — a `FutureBuilder` holding the call inline would
/// respawn qemu-img on every parent rebuild.
// ignore: specify_nonobvious_property_types
final diskUsageProvider = FutureProvider.family<int?, String>((ref, path) {
  return ref.watch(hostProbeProvider).diskImageUsageBytes(path);
});

final hostFreeSpaceProvider = FutureProvider<int?>((ref) async {
  final probe = ref.watch(hostProbeProvider);
  return await probe.freeSpaceBytes(await probe.workingDirectory());
});

/// Timestamp of the last successful free-space reading — the dashboard
/// surfaces it so the figure is not mistaken for live data.
final hostFreeSpaceCheckedAtProvider = Provider<DateTime?>((ref) {
  final free = ref.watch(hostFreeSpaceProvider);
  return free.hasValue ? clock.now() : null;
});

/// Guest network addresses via QGA for the VM at `confPath` (QG-050) —
/// one query per open details page, refreshed by journal events rather
/// than by polling: `vm.started`/`qga.*` events invalidate it.
// ignore: specify_nonobvious_property_types
final guestIpProvider = FutureProvider.family<GuestIpInfo, String>((
  ref,
  confPath,
) async {
  try {
    final data = await ref.watch(trackedBackendProvider).guestIpInfo(confPath);
    if (data == null) {
      return const GuestIpInfo(status: GuestIpStatus.unsupported);
    }
    return data;
  } on AppFailure catch (e) {
    if (GuestIpInfo.agentMissingCodes.contains(e.code)) {
      return const GuestIpInfo(status: GuestIpStatus.agentMissing);
    }
    rethrow;
  }
});

/// Pool dir holding [vm]'s runtime dir — prefers the pool where the
/// event journal actually exists (a VM moved between pools leaves the
/// freshest journal with the live entry), then any pool containing
/// `<pool>/<vm>/`, then the primary pool, then the first pool, then
/// the working dir. Resolving via [libraryPoolsProvider] keeps this
/// off the heavy [vmLibraryProvider] scan — a journal path lookup must
/// not spawn backend inspections.
String poolDirForVm(
  List<LibraryPool> pools,
  String vm,
  String fallbackWorkingDir,
) {
  String? dirMatch;
  for (final pool in pools) {
    final vmDir = p.join(pool.path, vm);
    if (File(p.join(vmDir, '$vm.events.jsonl')).existsSync()) {
      return pool.path;
    }
    dirMatch ??= Directory(vmDir).existsSync() ? pool.path : null;
  }
  if (dirMatch != null) return dirMatch;
  for (final pool in pools) {
    if (pool.primary) return pool.path;
  }
  return pools.isEmpty ? fallbackWorkingDir : pools.first.path;
}

/// Issue events (crashes, failed ops) in the last 24 h for the
/// health card (QG-041) — one-shot read, no journal tail.
// ignore: specify_nonobvious_property_types
final vmRecentIssuesProvider = FutureProvider.family<int, String>((
  ref,
  vm,
) async {
  // STO-04: the journal lives under `<pool>/<vm>/`, not necessarily
  // the primary working dir.
  final pools = await ref.watch(libraryPoolsProvider.future);
  final pool = poolDirForVm(pools, vm, ref.watch(workingDirectoryProvider));
  return await VmEventLog(p.join(pool, vm, '$vm.events.jsonl'))
      .recentIssueCount(const Duration(hours: 24));
});

/// Live journal for one VM (`<vm>/<vm>.events.jsonl`) — replays from
/// the journal start, then tails appends. State-changing events and
/// gaps invalidate the library so the UI reacts without polling the
/// backend for every card (QG-022/QG-023).
// ignore: specify_nonobvious_property_types
final vmEventJournalProvider = StreamProvider.family<VmEvent, String>((
  ref,
  vm,
) async* {
  // STO-04: read (not watch) the pool list once — this provider
  // invalidates vmLibraryProvider on state-changing events, and a
  // watched pool dep would restart the stream and replay the journal.
  final pools = await ref.read(libraryPoolsProvider.future);
  final pool = poolDirForVm(pools, vm, ref.read(workingDirectoryProvider));
  final log = VmEventLog(p.join(pool, vm, '$vm.events.jsonl'));
  await for (final event in log.watch()) {
    if (event is VmEventGap || event.changesState) {
      ref.invalidate(vmLibraryProvider);
    }
    yield event;
  }
});
