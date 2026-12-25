import 'dart:async';

import 'package:path/path.dart' as p;
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/domain/guest_ip.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';

import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';

import 'fake_process.dart';

import 'package:quickgui/features/machines/domain/port_registry.dart';

/// Test double for VirtualizationBackend. Tests configure the fields
/// they need; unused members throw UnimplementedError.
class FakeVirtualizationBackend implements VirtualizationBackend {
  bool available = true;

  /// Thrown by [checkAvailability] — an `Error` (not Exception) so
  /// Riverpod's default retry skips it and the provider lands as a
  /// stable AsyncError instead of looping through AsyncLoading.
  Error? checkError;
  Map<String, dynamic>? capabilities;
  List<List<String>> catalog = const [];
  List<String> vms = const [];
  Map<String, Map<String, dynamic>> states = const {};
  List<Map<String, dynamic>> snapshots = const [];
  List<String> downloadOutput = const [];
  FakeProcess? downloadProcess;

  /// Per-spawn processes consumed in order — takes precedence over
  /// [downloadProcess] when non-empty, so concurrency tests can drive
  /// each download independently.
  List<FakeProcess> downloadProcesses = [];
  Error? downloadError;
  final List<List<String>> downloadCalls = [];

  /// STO-04: the pool directory the last download was pointed at.
  String? lastDownloadDirectory;

  /// STO-04: cwd override the last quickget run was pointed at.
  String? lastQuickgetDirectory;
  ProcResult? lastActionResult;

  /// Arguments of every structured VM call, recorded without the
  /// command name — the shape the old raw-args assertions expect.
  final List<List<String>> actionCalls = [];

  /// Arguments of calls that went through the legacy [runAction]
  /// path only — lets tests prove the structured contract was not
  /// bypassed (unlike [actionCalls], which records both channels).
  final List<List<String>> legacyCalls = [];
  final List<List<String>> quickgetCalls = [];
  final List<String> exportCalls = [];
  final List<String> folderCalls = [];
  String backendVersion = '0.0.0-fake';

  @override
  Future<bool> checkAvailability() async {
    if (checkError != null) throw checkError!;
    return available;
  }

  @override
  Future<String> version() async => backendVersion;

  @override
  Future<BackendCapabilities?> getCapabilities() async =>
      capabilities == null ? null : BackendCapabilities(capabilities!);

  int catalogCalls = 0;

  @override
  Future<List<List<String>>> listOperatingSystems() async {
    catalogCalls++;
    return catalog;
  }

  /// QGU-005/006 refresh-timer tests: controllable inventory and
  /// listVms — call counters, an optional gate every call awaits, a
  /// per-call queue, and an injectable error.
  int inventoryCalls = 0;
  Completer<void>? inventoryGate;
  List<VmInventory>? inventoryQueue;
  Exception? inventoryError;

  /// A stable registry returned by every [listInventory] call — unlike
  /// [inventoryQueue], which is consumed one entry per poll, this stays
  /// constant across the Manager's 5 s refresh ticks.
  VmInventory? inventoryResult;
  int listVmsCalls = 0;
  Completer<void>? listVmsGate;
  List<List<String>>? vmsQueue;
  Exception? listVmsError;

  @override
  Future<List<String>> listVirtualMachines() async {
    listVmsCalls++;
    final error = listVmsError;
    if (error != null) throw error;
    final gate = listVmsGate;
    if (gate != null) await gate.future;
    final q = vmsQueue;
    if (q != null && q.isNotEmpty) return q.removeAt(0);
    return vms;
  }

  /// Conf stems or basenames whose inspection throws — models a
  /// backend spawn failure for one VM without sinking the rest.
  final Set<String> inspectThrows = {};

  @override
  Future<VmInspection> inspectVirtualMachine(String vm) async {
    // Callers pass either a bare name or a pool-resolved conf stem
    // ('/pool/vm') — the real backend stats the conf at that path, so
    // key states by basename like a name lookup would.
    final key = p.basename(vm);
    if (inspectThrows.contains(vm) || inspectThrows.contains(key)) {
      throw StateError('inspect failed for $vm');
    }
    final entry = states[vm] ?? states[key];
    return entry is Map<String, dynamic>
        ? VmInspection(entry)
        : VmInspection({'name': vm, 'state': 'stopped'});
  }

  /// Snapshots-view load failure — `listSnapshots` throws so the
  /// Snapshots tab paints its 'Error: …' centre state.
  Exception? snapshotsError;

  @override
  Future<List<SnapshotEntry>> listSnapshots(String confPath) async {
    if (snapshotsError != null) throw snapshotsError!;
    return [for (final s in snapshots) SnapshotEntry(s)];
  }

  @override
  Future<RunningProc> startDownloadImage(
    String os,
    String release,
    String option, {
    List<String> flags = const [],
    String? workingDirectory,
  }) async {
    downloadCalls.add([os, release, option, ...flags]);
    lastDownloadDirectory = workingDirectory;
    if (downloadError != null) throw downloadError!;
    if (downloadProcesses.isNotEmpty) return downloadProcesses.removeAt(0);
    final process = downloadProcess;
    if (process == null) throw UnimplementedError('no downloadProcess set');
    return process;
  }

  /// Structured-contract calls, recorded as `[command, ...arguments]`.
  final List<List<String>> jsonCalls = [];

  /// Configured per-command `data` payloads for [runVmJson]. When a
  /// command has no entry the fake throws an envelope-absence failure —
  /// tests exercising the structured path must opt in via
  /// [jsonResponses] (or [jsonErrors] for typed failures).
  final Map<String, Map<String, dynamic>> jsonResponses = {};

  /// Per-command typed failures thrown by [runVmJson] before
  /// [jsonResponses] is consulted. The `'*'` key fails every command —
  /// the chaos knob for "the whole backend is down" tests.
  final Map<String, AppFailure> jsonErrors = {};

  /// When set, [runVmJson] throws this object verbatim — the chaos
  /// knob for non-[AppFailure] escapes (parse errors, StateError)
  /// that [jsonErrors] cannot express.
  Object? jsonThrow;

  @override
  Future<VmJsonReply> runVmJson(
    String command,
    List<String> arguments, {
    Future<void>? cancelSignal,
    void Function(String? operationId)? onMeta,
  }) async {
    if (hangRunVmJson) {
      await Completer<void>().future;
    }
    jsonCalls.add([command, ...arguments]);
    actionCalls.add(List.of(arguments));
    final thrown = jsonThrow;
    if (thrown != null) {
      Error.throwWithStackTrace(thrown, StackTrace.current);
    }
    final error = jsonErrors[command] ?? jsonErrors['*'];
    if (error != null) throw error;
    final response = jsonResponses[command];
    if (response == null) {
      throw const AppFailure(
        AppFailureKind.backendContract,
        'EMPTY_RESPONSE',
        'fake backend: no structured envelope configured',
      );
    }
    return VmJsonReply(response);
  }

  /// Per-operationId states returned by [operationStatus] — absent ids
  /// resolve to null like an out-of-registry backend.
  final Map<String, Map<String, dynamic>> operationStates = {};

  /// Targets passed to [operationStatus] — name-keyed calls are
  /// expected to arrive as pool conf stems, not bare names.
  final List<String> opStatusTargets = [];

  @override
  Future<BackendOpStatus?> operationStatus(
    String target,
    String operationId,
  ) async {
    opStatusTargets.add(target);
    return operationStates[operationId] is Map<String, dynamic>
        ? BackendOpStatus(operationStates[operationId]!)
        : null;
  }

  @override
  Future<List<OperationEntry>> listOperations(String target) async => [
    for (final e in operationStates.entries)
      OperationEntry({'operationId': e.key, ...e.value}),
  ];

  List<Map<String, dynamic>> trashItems = [];

  /// Thrown by [listTrash] — drives the trash dialog's whole-content
  /// 'Error: …' branch.
  Exception? trashError;

  @override
  Future<List<TrashEntry>> listTrash() async {
    if (trashError != null) throw trashError!;
    return [for (final i in trashItems) TrashEntry(i)];
  }

  @override
  Future<void> restoreFromTrash(String vm) async =>
      trashItems.removeWhere((i) => i['vm'] == vm || i['name'] == vm);

  @override
  Future<void> emptyTrash() async => trashItems.clear();

  List<Map<String, dynamic>> backupItems = [];

  @override
  Future<List<BackupEntry>> listBackups(String target) async => [
    for (final i in backupItems) BackupEntry(i),
  ];

  @override
  Future<void> createBackup(String target) async => backupItems.add({
    'file': '$target-${DateTime.now().microsecondsSinceEpoch}.tar.gz',
    'vm': target,
  });

  @override
  Future<void> restoreBackup(String target, String backupFile) async {}

  @override
  Future<void> pruneBackups(String target, {int keep = 5}) async =>
      backupItems.removeRange(0, (backupItems.length - keep).clamp(0, 1 << 30));

  final List<String> verifyCalls = [];

  /// Thrown by [verifyBackup] — drives the backups dialog's inline
  /// 'Error: …' branch. Object so StateError-style throws stay legal.
  Exception? backupError;

  @override
  Future<void> verifyBackup(String target, String backupFile) async {
    if (backupError != null) throw backupError!;
    verifyCalls.add('backup:$backupFile');
  }

  @override
  Future<void> verifySnapshots(String confPath) async =>
      verifyCalls.add('snapshots:$confPath');

  final List<String> hotplugCalls = [];

  /// Thrown by [hotplugUsb]/[hotplugDisk]/[hotunplug] — the hotplug
  /// dialog's inline 'Error: …' branch.
  Exception? hotplugError;

  @override
  Future<void> hotplugUsb(
    String confPath,
    String device, {
    bool persist = false,
  }) async {
    if (hotplugError != null) throw hotplugError!;
    hotplugCalls.add('usb:$device${persist ? ':persist' : ''}');
  }

  @override
  Future<void> hotplugDisk(
    String confPath,
    String diskPath, {
    bool persist = false,
  }) async => hotplugCalls.add('disk:$diskPath${persist ? ':persist' : ''}');

  @override
  Future<void> hotunplug(String confPath, String device) async {
    if (hotplugError != null) throw hotplugError!;
    hotplugCalls.add('unplug:$device');
  }

  @override
  Future<void> diskCompact(String confPath) async {
    if (hotplugError != null) throw hotplugError!;
    hotplugCalls.add('compact');
  }

  List<Map<String, dynamic>> snapshotTreeItems = [];

  @override
  Future<List<SnapshotEntry>> snapshotTree(String confPath) async => [
    for (final i in snapshotTreeItems) SnapshotEntry(i),
  ];

  final List<String> moveCalls = [];

  /// Thrown by [moveVm]/[renameVm] — the Move/Rename dialog's inline
  /// 'Error: …' branch.
  Exception? moveError;

  @override
  Future<void> moveVm(String confPath, String destination) async {
    if (moveError != null) throw moveError!;
    moveCalls.add('move:$destination');
  }

  @override
  Future<void> renameVm(String confPath, String newName) async {
    if (moveError != null) throw moveError!;
    moveCalls.add('rename:$newName');
  }

  Map<String, dynamic>? migrateResult;

  @override
  Future<TomlMigration> migrateConfToToml(String confPath) async =>
      migrateResult == null
      ? TomlMigration({'toml': confPath.replaceAll('.conf', '.toml')})
      : TomlMigration(migrateResult!);

  List<Map<String, dynamic>> vfioDevices = [];

  /// Diagnostics 'VFIO scan' failure — `vfioScan` throws so the
  /// section paints its 'Error' InfoTile.
  Exception? vfioError;

  @override
  Future<List<VfioDevice>> vfioScan() async {
    if (vfioError != null) throw vfioError!;
    return [for (final d in vfioDevices) VfioDevice(d)];
  }

  Map<String, dynamic>? hostInfoResponse;

  @override
  Future<HostInfo?> hostInfo() async =>
      hostInfoResponse == null ? null : HostInfo(hostInfoResponse!);

  List<Map<String, dynamic>> eventRecords = [];

  @override
  Future<List<JournalEvent>> readEvents(
    String target, {
    int cursor = 0,
  }) async => [
    for (final e in eventRecords)
      if ((e['seq'] as int? ?? 0) > cursor) JournalEvent(e),
  ];

  final List<String> cancelledOperations = [];

  @override
  Future<void> cancelOperation(String target, String operationId) async {
    cancelledOperations.add(operationId);
    final op = operationStates[operationId];
    if (op != null) op['state'] = 'cancelled';
  }

  @override
  Future<ProcResult> monitorCommand(String target, String command) async =>
      lastActionResult ?? const ProcResult(0, '', '');

  @override
  Future<ProcResult> runAction(List<String> arguments) async {
    actionCalls.add(List.of(arguments));
    legacyCalls.add(List.of(arguments));
    return lastActionResult ?? const ProcResult(0, '', '');
  }

  @override
  Future<ProcResult> runQuickget(
    List<String> arguments, {
    String? workingDirectory,
  }) async {
    quickgetCalls.add(List.of(arguments));
    lastQuickgetDirectory = workingDirectory;
    return lastActionResult ?? const ProcResult(0, '', '');
  }

  @override
  Future<ProcResult> exportVm(String vmName) async {
    exportCalls.add(vmName);
    return lastActionResult ?? const ProcResult(0, '', '');
  }

  @override
  Future<ProcResult> verifyImage(String isoPath) async =>
      lastActionResult ?? const ProcResult(0, '', '');

  @override
  Future<ProcResult> killVmProcess(String vmName, {String? confPath}) async =>
      lastActionResult ?? const ProcResult(0, '', '');

  @override
  Future<ProcResult> openVmFolder(String vmName) async {
    folderCalls.add(vmName);
    return lastActionResult ?? const ProcResult(0, '', '');
  }

  @override
  Future<ProcResult> launchSpiceViewer(
    String spicePort, {
    String viewer = 'spicy',
    bool fullscreen = false,
  }) async => lastActionResult ?? const ProcResult(0, '', '');

  @override
  Future<ProcResult> forgetSshHostKey(String sshPort) async =>
      lastActionResult ?? const ProcResult(0, '', '');

  String? lastSshTarget;

  @override
  Future<ProcResult> connectSsh({
    required String terminalEmulator,
    required String user,
    required String sshPort,
    String? host,
    String? identityFile,
    String? askpassScript,
  }) async {
    lastSshTarget =
        '${user.isEmpty ? '' : '$user@'}${host ?? 'localhost'}:$sshPort';
    return lastActionResult ?? const ProcResult(0, '', '');
  }

  ProcResult Function()? probeSshResult;

  @override
  Future<ProcResult> probeSsh({
    required String user,
    required String sshPort,
    String? host,
    String? identityFile,
    String? askpassScript,
  }) async =>
      probeSshResult?.call() ?? lastActionResult ?? const ProcResult(0, '', '');

  /// Rules received by the last reconcilePortForwards call — the
  /// NET-06 regression pin: the menu once split the raw array payload
  /// on whitespace and the monitor received `("h:g` garbage tokens.
  List<String>? lastReconcileRules;

  @override
  Future<ProcResult> reconcilePortForwards(
    String target,
    List<String> rules,
  ) async {
    lastReconcileRules = rules;
    return lastActionResult ?? const ProcResult(0, '', '');
  }

  @override
  Future<ProcResult> diagnosticsReport() async =>
      lastActionResult ?? const ProcResult(0, '', '');

  final List<List<String>> convertCalls = [];

  @override
  Future<ProcResult> convertDiskImage(
    String inputPath,
    String outputPath,
  ) async {
    convertCalls.add([inputPath, outputPath]);
    return lastActionResult ?? const ProcResult(0, '', '');
  }

  /// ACT-002 test hook: per-target broadcast controllers — each
  /// `watchOperations` call listens on the target's stream (or an
  /// immediately-empty stream when absent). Broadcast so the
  /// controller's bounded auto-resubscribe can re-listen.
  final Map<String, StreamController<OperationEntry>> watchControllers = {};

  /// Targets passed to [watchOperations] — recorded like
  /// [opStatusTargets] for name→pool-stem assertions.
  final List<String> watchTargets = [];

  @override
  Stream<OperationEntry> watchOperations(String target) {
    watchTargets.add(target);
    return watchControllers[target]?.stream ?? const Stream.empty();
  }

  /// Per-target canned [VmStats] for [vmStats]; an absent target
  /// reports null (stopped/unknown VM).
  final Map<String, VmStats> vmStatsByTarget = {};

  @override
  Future<VmStats?> vmStats(String target) async {
    // `target` is a conf stem (name or absolute path minus `.conf`) —
    // the real backend stats `<target>.conf`. Tests key stats by bare
    // name, stem, or full conf path; try each spelling.
    for (final key in [
      target,
      '$target.conf',
      p.basename(target),
      '${p.basename(target)}.conf',
      p.basenameWithoutExtension(target),
    ]) {
      final v = vmStatsByTarget[key];
      if (v != null) return v;
    }
    return null;
  }

  final reconnectCalls = <String>[];
  ProcResult reconnectResult = const ProcResult(0, '', '');

  @override
  Future<ProcResult> reconnectDisks(String target) async {
    reconnectCalls.add(target);
    return lastActionResult ?? reconnectResult;
  }

  Map<String, dynamic>? guestIp;
  // Object, not Exception — Riverpod retries providers that fail with
  // an Exception, so error-state captures must throw an Error subtype.
  Object? guestIpError;
  int guestIpCalls = 0;

  @override
  Future<GuestIpInfo?> guestIpInfo(String confPath) async {
    guestIpCalls++;
    if (guestIpError != null) {
      // Callers may seed an Error subtype (StateError): those skip
      // Riverpod's default provider retry, unlike Exceptions.
      throw guestIpError!; // ignore: only_throw_errors
    }
    return guestIp == null ? null : GuestIpInfo.parse(guestIp!);
  }

  @override
  Future<VmInventory> listInventory() async {
    inventoryCalls++;
    final gate = inventoryGate;
    if (gate != null) await gate.future;
    if (inventoryError != null) throw inventoryError!;
    final q = inventoryQueue;
    if (q != null && q.isNotEmpty) return q.removeAt(0);
    final r = inventoryResult;
    if (r != null) return r;
    return const VmInventory({});
  }

  @override
  Future<void> linkedClone(String target, String destination) async {}

  Map<String, dynamic>? guestPingResult;
  Map<String, dynamic>? guestInfoResult;
  Map<String, dynamic>? guestExecResult;
  Map<String, dynamic>? guestXferResult;
  Map<String, dynamic>? guestFreezeResult;
  ProcResult guestPowerResult = const ProcResult(0, '', '');
  final List<String> guestPowerCalls = [];

  @override
  Future<GuestPing?> guestPing(String confPath) async =>
      guestPingResult == null ? null : GuestPing(guestPingResult!);

  @override
  Future<GuestInfo?> guestInfo(String confPath) async =>
      guestInfoResult == null ? null : GuestInfo(guestInfoResult!);

  /// Recorded guestExec calls — (confPath, argv, shell).
  final List<(String, List<String>, bool)> guestExecCalls = [];

  /// When set, guestExec parks on this future after recording the call —
  /// keeps an exec (e.g. console auto-resize) in flight until the test
  /// completes it, exercising the _resizeInFlight dedup path.
  Future<void>? guestExecGate;

  @override
  Future<GuestExecResult?> guestExec(
    String confPath,
    List<String> argv, {
    bool shell = false,
  }) async {
    guestExecCalls.add((confPath, argv, shell));
    final gate = guestExecGate;
    if (gate != null) await gate;
    return guestExecResult == null ? null : GuestExecResult(guestExecResult!);
  }

  /// Leading [guestTransfer] calls that throw — feeds the pull
  /// 'Saved N, failed: M' snackbar path.
  int guestXferThrow = 0;

  /// Per-call delay — keeps a pull in flight long enough for its
  /// progress row and Cancel button to render before resolving.
  Duration? guestXferDelay;

  /// When true, [runVmJson] awaits a never-completing future — keeps
  /// a batch/lifecycle op in flight so the Manager's busy toolbar
  /// renders. A pending Completer avoids both the FakeAsync
  /// pending-timer teardown check and any real timer firing later.
  bool hangRunVmJson = false;

  @override
  Future<GuestTransferResult?> guestTransfer(
    String confPath, {
    required bool push,
    required String localPath,
    required String guestPath,
    bool force = false,
  }) async {
    if (guestXferDelay != null) {
      await Future<void>.delayed(guestXferDelay!);
    }
    if (guestXferThrow > 0) {
      guestXferThrow--;
      throw StateError('guestTransfer failed');
    }
    return guestXferResult == null
        ? null
        : GuestTransferResult(guestXferResult!);
  }

  @override
  Future<ProcResult> guestPower(String confPath, String action) async {
    guestPowerCalls.add(action);
    return guestPowerResult;
  }

  @override
  Future<GuestFsFreezeResult?> guestFsFreeze(
    String confPath,
    String sub,
  ) async => guestFreezeResult == null
      ? null
      : GuestFsFreezeResult(guestFreezeResult!);

  @override
  Future<ProcResult> launchVmToolInTerminal(
    String terminalEmulator,
    String tool,
    String confPath,
  ) async => const ProcResult(0, '', '');

  ProcResult sshConfigResult = const ProcResult(0, '', '');

  @override
  Future<ProcResult> sshConfig(String confPath) async => sshConfigResult;

  bool offlineTools = false;
  ProcResult offlineListResult = const ProcResult(0, '', '');
  ProcResult offlinePullResult = const ProcResult(0, '', '');

  /// Per-call results consumed before [offlinePullResult] — feeds the
  /// extract 'Saved N, failed: M' snackbar path.
  final List<ProcResult> offlinePullResults = [];
  ProcResult offlinePartitionsResult = const ProcResult(0, '', '');
  final List<(String, String, String?)> offlineListCalls = [];
  final List<(String, String, String, String?)> offlinePullCalls = [];

  @override
  Future<bool> offlineDiskToolsAvailable() async => offlineTools;

  @override
  Future<ProcResult> offlineDiskPartitions(String diskPath) async =>
      offlinePartitionsResult;

  @override
  Future<ProcResult> offlineDiskList(
    String diskPath,
    String dir, {
    String? device,
  }) async {
    offlineListCalls.add((diskPath, dir, device));
    return offlineListResult;
  }

  @override
  Future<ProcResult> offlineDiskPull(
    String diskPath,
    String guestPath,
    String destDir, {
    String? device,
  }) async {
    offlinePullCalls.add((diskPath, guestPath, destDir, device));
    if (offlinePullResults.isNotEmpty) return offlinePullResults.removeAt(0);
    return offlinePullResult;
  }

  final List<(String, String)> profileStarts = [];

  @override
  Future<void> startWithProfile(String target, String profile) async {
    profileStarts.add((target, profile));
  }

  /// Installed plugins reported by `--plugins` (`296_plugin_run`).
  List<String> plugins = const [];

  @override
  Future<List<String>> listPlugins() async => plugins;

  /// Registry surface (QGUI-P1-044) — tests set the state the tool
  /// would have reported; default is a supported-but-empty registry.
  PortRegistryState portRegistry = const PortRegistryState(supported: true);
  final List<(int, int)> findFreePortCalls = [];
  int? nextFreePort;

  @override
  Future<PortRegistryState> listPortReservations() async => portRegistry;

  /// When non-null, [findFreeRegistryPort] computes realistically: the
  /// first port in [lo, hi] absent from this set — what the real probe
  /// returns when these ports are bound or reserved. [nextFreePort]
  /// is ignored in this mode.
  Set<int>? occupiedPorts;

  @override
  Future<int?> findFreeRegistryPort({required int lo, required int hi}) async {
    findFreePortCalls.add((lo, hi));
    final occupied = occupiedPorts;
    if (occupied != null) {
      for (var candidate = lo; candidate <= hi; candidate++) {
        if (!occupied.contains(candidate)) return candidate;
      }
      return null;
    }
    final fixed = nextFreePort;
    // A fixed probe below the scanned floor is not a port the real
    // tool would return for this range — report exhaustion instead of
    // looping the caller on an impossible candidate.
    if (fixed != null && (fixed < lo || fixed > hi)) return null;
    return fixed;
  }
}
