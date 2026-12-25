import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/domain/guest_ip.dart';
import 'package:quickgui/features/machines/domain/port_registry.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/infrastructure/process/process_runner.dart';
import 'package:quickgui/infrastructure/process/process_termination.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_contract.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_parser.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_process.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_response.dart';
import 'package:quickgui/infrastructure/quickemu/structured_quickemu.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/core/telemetry/legacy_telemetry.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';
import 'package:quickgui/infrastructure/process/running_proc.dart';

part 'quickemu_backend_data.dart';
part 'quickemu_backend_guest.dart';
part 'quickemu_backend_launch.dart';
part 'quickemu_backend_ops.dart';
part 'quickemu_backend_vmops.dart';

/// VirtualizationBackend backed by the quickemu/quickget executables.
/// Uses the structured CLI contract (--capabilities, --format json)
/// when present and degrades gracefully on older versions.
///
/// The interface surface is wide enough that the method groups live
/// in sibling part files: [_BackendDataOps] (trash/backups/snapshots/
/// events), [_BackendVmOps] (hotplug/disks/vfio/conf ops),
/// [_BackendGuestOps] (QGA guest verbs), [_BackendOps] (op registry,
/// stats, inventory, clone, monitor) and [_BackendLaunchOps] (export,
/// kill, SPICE, SSH, terminal tools, image convert). Mixins declare
/// the shared members they need as abstract getters, satisfied by the
/// fields below — no duplication, one public surface.
class QuickemuBackend
    with
        _BackendDataOps,
        _BackendVmOps,
        _BackendGuestOps,
        _BackendOps,
        _BackendLaunchOps
    implements VirtualizationBackend {
  QuickemuBackend(ProcessRunner runner, {String Function()? workingDirectory})
    : _wd = workingDirectory,
      _runner = WorkingDirectoryRunner(runner, workingDirectory),
      _process = QuickemuProcess(
        WorkingDirectoryRunner(runner, workingDirectory),
      ),
      _structured = StructuredQuickemu(
        QuickemuProcess(WorkingDirectoryRunner(runner, workingDirectory)),
      );

  @override
  final String Function()? _wd;
  @override
  final ProcessRunner _runner;
  @override
  final QuickemuProcess _process;
  @override
  final StructuredQuickemu _structured;

  @override
  Future<bool> checkAvailability() async {
    final get = await _process.quickget(['--version']);
    final emu = await _process.quickemu(['--version']);
    return get.exitCode == 0 && emu.exitCode == 0;
  }

  @override
  Future<BackendCapabilities?> getCapabilities() async {
    final r = await _process.quickemu(capabilitiesArgs);
    if (r.exitCode != 0) return null;
    final response = _structured.resolve('capabilities', r);
    final map = response.dataMap;
    return map == null ? null : BackendCapabilities(map);
  }

  @override
  Future<List<List<String>>> listOperatingSystems() async {
    final json = await _process.quickget(['--list-json']);
    if (json.exitCode == 0) {
      final parsed = parseOsCatalogueJson('${json.stdout}');
      if (parsed != null) return parsed;
      // exit 0 with an unreadable payload: the backend claims the
      // structured contract but emitted garbage. Masking that with the
      // CSV fallback would hide backend corruption — surface it as a
      // typed contract failure instead (ADR-0001).
      final stdout = '${json.stdout}';
      throw AppFailure(
        AppFailureKind.backendContract,
        'MALFORMED_CATALOGUE_JSON',
        'The backend returned a corrupt OS catalogue.',
        technical: 'quickget --list-json exit=0 stdoutBytes=${stdout.length}',
      );
    }
    // Pre-envelope backend: the documented legacy fallback — recorded
    // so the diagnostics screen surfaces the degradation instead of
    // it happening silently.
    LegacyTelemetry.record('list-json', 'exit-${json.exitCode}');
    final csv = await _process.quickget(['--list-csv']);
    return parseOsCatalogueCsv('${csv.stdout}');
  }

  @override
  Future<List<String>> listVirtualMachines() async {
    // Structured path (quickemu --list-vms --format json); the conf
    // scan below is the documented legacy fallback for backends that
    // cannot answer at all — recorded in LegacyTelemetry when used.
    final r = await _process.quickemu([...listVmsArgs, ...formatJsonArgs]);
    if (r.exitCode == 0) {
      final response = _structured.resolve('list-vms', r);
      final vms = response.dataMap?['vms'];
      if (vms is List) {
        return [
          for (final v in vms)
            if (v is Map && v['name'] is String)
              v['name'] as String
            else if (v is String)
              v,
        ];
      }
      // The envelope parsed but the `vms` payload is missing or the
      // wrong shape. Degrading to the conf scan is the deliberate
      // resilience policy for malformed payload shapes — record it so
      // the degradation is visible in diagnostics, never silent.
      LegacyTelemetry.record(
        'list-vms',
        'bad-data-shape:${response.data.runtimeType}',
      );
    } else {
      LegacyTelemetry.record('list-vms', 'exit-${r.exitCode}');
    }
    // The conf scan falls back to the process cwd only when no
    // working directory was injected (bootstrap-time probes).
    final root = _wd?.call() ?? Directory.current.path;
    if (root.isEmpty || !Directory(root).existsSync()) {
      return const [];
    }
    return Directory(root)
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.conf'))
        // Strip only the trailing suffix — replaceAll would also eat
        // '.conf' occurrences inside the name itself.
        .map((f) => p.basenameWithoutExtension(f.path))
        .toList();
  }

  @override
  Future<VmInspection> inspectVirtualMachine(String vm) async {
    final r = await _process.quickemu([
      '--vm',
      '$vm.conf',
      '--status',
      ...formatJsonArgs,
    ]);
    final response = _structured.resolve('status', r, vm: vm);
    final map = response.dataMap;
    if (map == null) {
      throw AppFailure(
        AppFailureKind.backendContract,
        'UNEXPECTED_DATA',
        'The backend returned data in an unexpected shape.',
        technical: 'command=status data=${response.data.runtimeType}',
      );
    }
    return VmInspection(map);
  }

  @override
  Future<List<SnapshotEntry>> listSnapshots(String confPath) async {
    final r = await _process.quickemu([
      '--vm',
      confPath,
      '--snapshot',
      'list',
      ...formatJsonArgs,
    ]);
    final response = _structured.resolve('snapshot-list', r);
    final snaps = response.dataList;
    if (snaps == null) return const [];
    return [
      for (final s in snaps)
        if (s is Map<String, dynamic>) SnapshotEntry(s),
    ];
  }

  @override
  Future<RunningProc> startDownloadImage(
    String os,
    String release,
    String option, {
    List<String> flags = const [],
    String? workingDirectory,
  }) async => SystemRunningProc(
    await _process.startQuickget([
      os,
      release,
      if (option.isNotEmpty) option,
      ...flags,
    ], workingDirectory: workingDirectory),
    // startQuickget wraps in setsid exactly when group kill is
    // supported — the two sides must always agree.
    groupLeader: groupKillSupported,
  );

  @override
  Future<VmJsonReply> runVmJson(
    String command,
    List<String> arguments, {
    Future<void>? cancelSignal,
    void Function(String? operationId)? onMeta,
  }) async {
    final response = await _structured.run(
      command,
      arguments,
      cancelSignal: cancelSignal,
    );
    onMeta?.call(response.operationId);
    final data = response.dataMap;
    if (data == null) {
      throw AppFailure(
        AppFailureKind.backendContract,
        'UNEXPECTED_DATA',
        'The backend returned data in an unexpected shape.',
        technical: 'command=$command data=${response.data.runtimeType}',
      );
    }
    return VmJsonReply(data);
  }

  @override
  Future<BackendOpStatus?> operationStatus(
    String target,
    String operationId,
  ) async {
    try {
      final response = await _structured.run('op-status', [
        '--vm',
        '$target.conf',
        '--op-status',
        operationId,
      ]);
      final map = response.dataMap;
      return map == null ? null : BackendOpStatus(map);
    } on AppFailure catch (e) {
      // Registry absent or op unknown — caller falls back to heuristics.
      if (e.code == 'OPERATION_NOT_FOUND') {
        return null;
      }
      rethrow;
    }
  }

  @override
  Future<HostInfo?> hostInfo() async {
    final response = await _structured.run('host-info', ['--host-info']);
    final map = response.dataMap;
    return map == null ? null : HostInfo(map);
  }

  @override
  Future<ProcResult> runQuickget(
    List<String> arguments, {
    String? workingDirectory,
  }) => _proc(_process.quickget(arguments, workingDirectory: workingDirectory));

  @override
  Future<ProcResult> diagnosticsReport() => _proc(_process.quickreport());

  @override
  Future<ProcResult> runAction(List<String> arguments) =>
      _proc(_process.quickemu(arguments));

  @override
  Future<String> version() async {
    final result = await _process.quickemu(['--version']);
    return result.exitCode == 0 ? '${result.stdout}'.trim() : '';
  }

  /// Plugins installed on PATH (`--plugins` -> space-separated names).
  @override
  Future<List<String>> listPlugins() async {
    final response = await _structured.run('plugins', ['--plugins']);
    final items = response.dataMap?['plugins'] ?? response.data;
    if (items is List) return items.map((e) => '$e').toList();
    return const [];
  }

  String? _registryDir;

  /// Resolves the registry directory exactly as quickemu-launch does:
  /// `QE_PORT_REGISTRY` wins, otherwise `<tmpdir>/quickemu-<uid>/ports`.
  /// The uid probe runs once per backend instance.
  Future<String?> _resolveRegistryDir() async {
    if (_registryDir != null) {
      return _registryDir!.isEmpty ? null : _registryDir;
    }
    try {
      final env = Platform.environment['QE_PORT_REGISTRY'];
      if (env != null && env.isNotEmpty) {
        _registryDir = env;
        return env;
      }
      final uidResult = await _runner.run('id', [
        '-u',
      ], timeout: const Duration(seconds: 5));
      if (uidResult.exitCode != 0) {
        _registryDir = '';
        return null;
      }
      // The launcher uses os.TempDir() — /tmp on every Linux host
      // quickemu supports; TMPDIR is honoured when set.
      final tmp = Platform.environment['TMPDIR'] ?? '/tmp';
      return _registryDir = p.join(
        tmp,
        'quickemu-${(uidResult.stdout as String).trim()}',
        'ports',
      );
    } catch (_) {
      _registryDir = '';
      return null;
    }
  }

  @override
  Future<PortRegistryState> listPortReservations() async {
    try {
      final reg = await _resolveRegistryDir();
      if (reg == null) return const PortRegistryState(supported: false);
      final r = await _process.quickemuPorts(['list', '--registry', reg]);
      // dart:io's ProcessResult types stdout as dynamic — pin it.
      final stdout = r.stdout as String;
      if (r.exitCode != 0) {
        // Spawn failure (pre-v2 backend without the tool) or a locked
        // registry — both degrade to feature-absent, never an error.
        return const PortRegistryState(supported: false);
      }
      final decoded = jsonDecode(stdout);
      if (decoded is! Map) {
        return const PortRegistryState(supported: false);
      }
      final data = decoded['data'];
      if (data is! Map) {
        return const PortRegistryState(supported: true);
      }
      final reservations = <PortReservation>[];
      for (final row in (data['reservations'] as List?) ?? const []) {
        if (row is! Map) continue;
        final port = int.tryParse('${row['port']}');
        if (port == null) continue;
        // Owner record: `<pid> <timestamp> <instance> [lease]`. Best-
        // effort parse — a partial record still surfaces the port.
        final ownerFields = '${row['owner'] ?? ''}'.split(RegExp(r'\s+'));
        reservations.add(
          PortReservation(
            port: port,
            pid: int.tryParse(ownerFields.first),
            instance: ownerFields.length > 2 ? ownerFields[2] : '',
          ),
        );
      }
      final ranges = <PortRangeReservation>[];
      for (final row in (data['ranges'] as List?) ?? const []) {
        if (row is! Map) continue;
        final lo = int.tryParse('${row['lo']}');
        final hi = int.tryParse('${row['hi']}');
        if (lo == null || hi == null) continue;
        ranges.add(
          PortRangeReservation(
            lo: lo,
            hi: hi,
            owner: '${row['owner'] ?? ''}',
            note: '${row['note'] ?? ''}',
          ),
        );
      }
      return PortRegistryState(
        supported: true,
        reservations: reservations,
        ranges: ranges,
      );
    } catch (_) {
      return const PortRegistryState(supported: false);
    }
  }

  @override
  Future<int?> findFreeRegistryPort({required int lo, required int hi}) async {
    try {
      final reg = await _resolveRegistryDir();
      if (reg == null) return null;
      final r = await _process.quickemuPorts([
        'find',
        '--registry',
        reg,
        '--lo',
        '$lo',
        '--hi',
        '$hi',
      ]);
      if (r.exitCode != 0) return null;
      // `find` is the one registry subcommand that prints a bare
      // integer instead of the v1 envelope — the port is the output.
      return int.tryParse((r.stdout as String).trim());
    } catch (_) {
      return null;
    }
  }
}

/// Wraps an infra `ProcessResult` into the domain `ProcResult` —
/// the port boundary must not expose dart:io types.
Future<ProcResult> _proc(Future<ProcessResult> r) async {
  final x = await r;
  return ProcResult(x.exitCode, x.stdout, x.stderr);
}
