import 'dart:async';

import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/domain/guest_ip.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';

import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';

import 'fake_process.dart';

/// Test double for VirtualizationBackend. Tests configure the fields
/// they need; unused members throw UnimplementedError.
class FakeVirtualizationBackend implements VirtualizationBackend {
  bool available = true;
  Map<String, dynamic>? capabilities;
  List<List<String>> catalog = const [];
  List<String> vms = const [];
  Map<String, Map<String, dynamic>> states = const {};
  List<Map<String, dynamic>> snapshots = const [];
  List<String> downloadOutput = const [];
  FakeProcess? downloadProcess;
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
  Future<bool> checkAvailability() async => available;

  @override
  Future<String> version() async => backendVersion;

  @override
  Future<BackendCapabilities?> getCapabilities() async =>
      capabilities == null ? null : BackendCapabilities(capabilities!);

  @override
  Future<List<List<String>>> listOperatingSystems() async => catalog;

  /// QGU-005/006 refresh-timer tests: controllable inventory and
  /// listVms — call counters, an optional gate every call awaits, a
  /// per-call queue, and an injectable error.
  int inventoryCalls = 0;
  Completer<void>? inventoryGate;
  List<VmInventory>? inventoryQueue;
  Exception? inventoryError;
  int listVmsCalls = 0;
  Completer<void>? listVmsGate;
  List<List<String>>? vmsQueue;

  @override
  Future<List<String>> listVirtualMachines() async {
    listVmsCalls++;
    final gate = listVmsGate;
    if (gate != null) await gate.future;
    final q = vmsQueue;
    if (q != null && q.isNotEmpty) return q.removeAt(0);
    return vms;
  }

  @override
  Future<VmInspection> inspectVirtualMachine(String vm) async =>
      states[vm] is Map<String, dynamic>
      ? VmInspection(states[vm]!)
      : VmInspection({'name': vm, 'state': 'stopped'});

  @override
  Future<List<SnapshotEntry>> listSnapshots(String confPath) async => [
    for (final s in snapshots) SnapshotEntry(s),
  ];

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

  @override
  Future<VmJsonReply> runVmJson(
    String command,
    List<String> arguments, {
    Future<void>? cancelSignal,
    void Function(String? operationId)? onMeta,
  }) async {
    jsonCalls.add([command, ...arguments]);
    actionCalls.add(List.of(arguments));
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

  @override
  Future<BackendOpStatus?> operationStatus(
    String target,
    String operationId,
  ) async => operationStates[operationId] is Map<String, dynamic>
      ? BackendOpStatus(operationStates[operationId]!)
      : null;

  @override
  Future<List<OperationEntry>> listOperations(String target) async => [
    for (final e in operationStates.entries)
      OperationEntry({'operationId': e.key, ...e.value}),
  ];

  List<Map<String, dynamic>> trashItems = [];

  @override
  Future<List<TrashEntry>> listTrash() async => [
    for (final i in trashItems) TrashEntry(i),
  ];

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

  @override
  Future<void> verifyBackup(String target, String backupFile) async =>
      verifyCalls.add('backup:$backupFile');

  @override
  Future<void> verifySnapshots(String confPath) async =>
      verifyCalls.add('snapshots:$confPath');

  final List<String> hotplugCalls = [];

  @override
  Future<void> hotplugUsb(
    String confPath,
    String device, {
    bool persist = false,
  }) async => hotplugCalls.add('usb:$device${persist ? ':persist' : ''}');

  @override
  Future<void> hotplugDisk(
    String confPath,
    String diskPath, {
    bool persist = false,
  }) async => hotplugCalls.add('disk:$diskPath${persist ? ':persist' : ''}');

  @override
  Future<void> hotunplug(String confPath, String device) async =>
      hotplugCalls.add('unplug:$device');

  @override
  Future<void> diskCompact(String confPath) async =>
      hotplugCalls.add('compact');

  List<Map<String, dynamic>> snapshotTreeItems = [];

  @override
  Future<List<SnapshotEntry>> snapshotTree(String confPath) async => [
    for (final i in snapshotTreeItems) SnapshotEntry(i),
  ];

  final List<String> moveCalls = [];

  @override
  Future<void> moveVm(String confPath, String destination) async =>
      moveCalls.add('move:$destination');

  @override
  Future<void> renameVm(String confPath, String newName) async =>
      moveCalls.add('rename:$newName');

  Map<String, dynamic>? migrateResult;

  @override
  Future<TomlMigration> migrateConfToToml(String confPath) async =>
      migrateResult == null
      ? TomlMigration({'toml': confPath.replaceAll('.conf', '.toml')})
      : TomlMigration(migrateResult!);

  List<Map<String, dynamic>> vfioDevices = [];

  @override
  Future<List<VfioDevice>> vfioScan() async => [
    for (final d in vfioDevices) VfioDevice(d),
  ];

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
  Future<ProcResult> killVmProcess(String vmName) async =>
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

  @override
  Future<ProcResult> reconcilePortForwards(
    String target,
    List<String> rules,
  ) async => lastActionResult ?? const ProcResult(0, '', '');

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

  @override
  Stream<OperationEntry> watchOperations(String target) =>
      watchControllers[target]?.stream ?? const Stream.empty();

  @override
  Future<VmStats?> vmStats(String target) async => null;

  final reconnectCalls = <String>[];

  @override
  Future<ProcResult> reconnectDisks(String target) async {
    reconnectCalls.add(target);
    return lastActionResult ?? const ProcResult(0, '', '');
  }

  Map<String, dynamic>? guestIp;
  Exception? guestIpError;
  int guestIpCalls = 0;

  @override
  Future<GuestIpInfo?> guestIpInfo(String confPath) async {
    guestIpCalls++;
    if (guestIpError != null) throw guestIpError!;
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

  @override
  Future<GuestExecResult?> guestExec(
    String confPath,
    List<String> argv, {
    bool shell = true,
  }) async =>
      guestExecResult == null ? null : GuestExecResult(guestExecResult!);

  @override
  Future<GuestTransferResult?> guestTransfer(
    String confPath, {
    required bool push,
    required String localPath,
    required String guestPath,
    bool force = false,
  }) async =>
      guestXferResult == null ? null : GuestTransferResult(guestXferResult!);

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

  @override
  Future<ProcResult> sshConfig(String confPath) async =>
      const ProcResult(0, '', '');

  bool offlineTools = false;
  ProcResult offlineListResult = const ProcResult(0, '', '');
  ProcResult offlinePullResult = const ProcResult(0, '', '');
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
    return offlinePullResult;
  }

  final List<(String, String)> profileStarts = [];

  @override
  Future<void> startWithProfile(String target, String profile) async {
    profileStarts.add((target, profile));
  }

  @override
  Future<List<String>> listPlugins() async => const [];
}
