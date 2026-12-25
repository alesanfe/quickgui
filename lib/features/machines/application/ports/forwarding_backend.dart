import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/domain/guest_ip.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';
import 'package:quickgui/features/machines/domain/port_registry.dart';

/// Base class for [VirtualizationBackend] decorators: forwards every
/// call to [inner], so wrappers only override the methods where they
/// add behaviour. `_TrackedBackend` (activity tracking) and
/// `ApiRoutingBackend` (daemon routing) use it.
abstract class ForwardingVirtualizationBackend
    implements VirtualizationBackend {
  const ForwardingVirtualizationBackend(this.inner);

  /// The backend every non-overridden call delegates to.
  final VirtualizationBackend inner;

  @override
  Future<bool> checkAvailability() => inner.checkAvailability();
  @override
  Future<String> version() => inner.version();
  @override
  Future<BackendCapabilities?> getCapabilities() => inner.getCapabilities();
  @override
  Future<List<List<String>>> listOperatingSystems() =>
      inner.listOperatingSystems();
  @override
  Future<List<String>> listVirtualMachines() => inner.listVirtualMachines();
  @override
  Future<VmInspection> inspectVirtualMachine(String vm) =>
      inner.inspectVirtualMachine(vm);
  @override
  Future<List<SnapshotEntry>> listSnapshots(String confPath) =>
      inner.listSnapshots(confPath);
  @override
  Future<RunningProc> startDownloadImage(
    String os,
    String release,
    String option, {
    List<String> flags = const [],
    String? workingDirectory,
  }) => inner.startDownloadImage(
    os,
    release,
    option,
    flags: flags,
    workingDirectory: workingDirectory,
  );
  @override
  Future<ProcResult> runAction(List<String> arguments) =>
      inner.runAction(arguments);
  @override
  Future<VmJsonReply> runVmJson(
    String command,
    List<String> arguments, {
    Future<void>? cancelSignal,
    void Function(String? operationId)? onMeta,
  }) => inner.runVmJson(
    command,
    arguments,
    cancelSignal: cancelSignal,
    onMeta: onMeta,
  );
  @override
  Future<BackendOpStatus?> operationStatus(String target, String operationId) =>
      inner.operationStatus(target, operationId);
  @override
  Future<List<TrashEntry>> listTrash() => inner.listTrash();
  @override
  Future<void> restoreFromTrash(String vm) => inner.restoreFromTrash(vm);
  @override
  Future<void> emptyTrash() => inner.emptyTrash();
  @override
  Future<List<BackupEntry>> listBackups(String target) =>
      inner.listBackups(target);
  @override
  Future<void> createBackup(String target) => inner.createBackup(target);
  @override
  Future<void> restoreBackup(String target, String backupFile) =>
      inner.restoreBackup(target, backupFile);
  @override
  Future<void> pruneBackups(String target, {int keep = 5}) =>
      inner.pruneBackups(target, keep: keep);
  @override
  Future<void> verifyBackup(String target, String backupFile) =>
      inner.verifyBackup(target, backupFile);
  @override
  Future<List<SnapshotEntry>> snapshotTree(String confPath) =>
      inner.snapshotTree(confPath);
  @override
  Future<void> verifySnapshots(String confPath) =>
      inner.verifySnapshots(confPath);
  @override
  Future<void> hotplugUsb(
    String confPath,
    String device, {
    bool persist = false,
  }) => inner.hotplugUsb(confPath, device, persist: persist);
  @override
  Future<void> hotplugDisk(
    String confPath,
    String diskPath, {
    bool persist = false,
  }) => inner.hotplugDisk(confPath, diskPath, persist: persist);
  @override
  Future<void> hotunplug(String confPath, String device) =>
      inner.hotunplug(confPath, device);
  @override
  Future<void> diskCompact(String confPath) => inner.diskCompact(confPath);
  @override
  Future<List<VfioDevice>> vfioScan() => inner.vfioScan();
  @override
  Future<void> moveVm(String confPath, String destination) =>
      inner.moveVm(confPath, destination);
  @override
  Future<void> renameVm(String confPath, String newName) =>
      inner.renameVm(confPath, newName);
  @override
  Future<TomlMigration> migrateConfToToml(String confPath) =>
      inner.migrateConfToToml(confPath);
  @override
  Future<HostInfo?> hostInfo() => inner.hostInfo();
  @override
  Future<List<OperationEntry>> listOperations(String target) =>
      inner.listOperations(target);
  @override
  Future<void> cancelOperation(String target, String operationId) =>
      inner.cancelOperation(target, operationId);
  @override
  Future<List<JournalEvent>> readEvents(String target, {int cursor = 0}) =>
      inner.readEvents(target, cursor: cursor);
  @override
  Future<ProcResult> runQuickget(
    List<String> arguments, {
    String? workingDirectory,
  }) => inner.runQuickget(arguments, workingDirectory: workingDirectory);
  @override
  Future<ProcResult> exportVm(String vmName) => inner.exportVm(vmName);
  @override
  Future<ProcResult> verifyImage(String isoPath) => inner.verifyImage(isoPath);
  @override
  Future<ProcResult> killVmProcess(String vmName, {String? confPath}) =>
      inner.killVmProcess(vmName, confPath: confPath);
  @override
  Future<ProcResult> openVmFolder(String vmName) => inner.openVmFolder(vmName);
  @override
  Future<ProcResult> launchSpiceViewer(
    String spicePort, {
    String viewer = 'spicy',
    bool fullscreen = false,
  }) => inner.launchSpiceViewer(
    spicePort,
    viewer: viewer,
    fullscreen: fullscreen,
  );
  @override
  Future<ProcResult> forgetSshHostKey(String sshPort) =>
      inner.forgetSshHostKey(sshPort);
  @override
  Future<ProcResult> connectSsh({
    required String terminalEmulator,
    required String user,
    required String sshPort,
    String? host,
    String? identityFile,
    String? askpassScript,
  }) => inner.connectSsh(
    terminalEmulator: terminalEmulator,
    user: user,
    sshPort: sshPort,
    host: host,
    identityFile: identityFile,
    askpassScript: askpassScript,
  );
  @override
  Future<ProcResult> probeSsh({
    required String user,
    required String sshPort,
    String? host,
    String? identityFile,
    String? askpassScript,
  }) => inner.probeSsh(
    user: user,
    sshPort: sshPort,
    host: host,
    identityFile: identityFile,
    askpassScript: askpassScript,
  );
  @override
  Future<ProcResult> reconcilePortForwards(String target, List<String> rules) =>
      inner.reconcilePortForwards(target, rules);
  @override
  Future<ProcResult> diagnosticsReport() => inner.diagnosticsReport();
  @override
  Future<ProcResult> convertDiskImage(String inputPath, String outputPath) =>
      inner.convertDiskImage(inputPath, outputPath);
  @override
  Stream<OperationEntry> watchOperations(String target) =>
      inner.watchOperations(target);
  @override
  Future<ProcResult> monitorCommand(String target, String command) =>
      inner.monitorCommand(target, command);
  @override
  Future<VmStats?> vmStats(String target) => inner.vmStats(target);

  @override
  Future<ProcResult> reconnectDisks(String target) =>
      inner.reconnectDisks(target);
  @override
  Future<GuestIpInfo?> guestIpInfo(String confPath) =>
      inner.guestIpInfo(confPath);
  @override
  Future<GuestPing?> guestPing(String confPath) => inner.guestPing(confPath);
  @override
  Future<GuestInfo?> guestInfo(String confPath) => inner.guestInfo(confPath);
  @override
  Future<GuestExecResult?> guestExec(
    String confPath,
    List<String> argv, {
    bool shell = false,
  }) => inner.guestExec(confPath, argv, shell: shell);
  @override
  Future<GuestTransferResult?> guestTransfer(
    String confPath, {
    required bool push,
    required String localPath,
    required String guestPath,
    bool force = false,
  }) => inner.guestTransfer(
    confPath,
    push: push,
    localPath: localPath,
    guestPath: guestPath,
    force: force,
  );
  @override
  Future<ProcResult> guestPower(String confPath, String action) =>
      inner.guestPower(confPath, action);
  @override
  Future<GuestFsFreezeResult?> guestFsFreeze(String confPath, String sub) =>
      inner.guestFsFreeze(confPath, sub);
  @override
  Future<ProcResult> launchVmToolInTerminal(
    String terminalEmulator,
    String tool,
    String confPath,
  ) => inner.launchVmToolInTerminal(terminalEmulator, tool, confPath);
  @override
  Future<ProcResult> sshConfig(String confPath) => inner.sshConfig(confPath);
  @override
  Future<bool> offlineDiskToolsAvailable() => inner.offlineDiskToolsAvailable();
  @override
  Future<ProcResult> offlineDiskPartitions(String diskPath) =>
      inner.offlineDiskPartitions(diskPath);
  @override
  Future<ProcResult> offlineDiskList(
    String diskPath,
    String dir, {
    String? device,
  }) => inner.offlineDiskList(diskPath, dir, device: device);
  @override
  Future<ProcResult> offlineDiskPull(
    String diskPath,
    String guestPath,
    String destDir, {
    String? device,
  }) => inner.offlineDiskPull(diskPath, guestPath, destDir, device: device);
  @override
  Future<VmInventory> listInventory() => inner.listInventory();
  @override
  Future<void> linkedClone(String target, String destination) =>
      inner.linkedClone(target, destination);
  @override
  Future<void> startWithProfile(String target, String profile) =>
      inner.startWithProfile(target, profile);
  @override
  Future<List<String>> listPlugins() => inner.listPlugins();

  @override
  Future<PortRegistryState> listPortReservations() =>
      inner.listPortReservations();

  @override
  Future<int?> findFreeRegistryPort({required int lo, required int hi}) =>
      inner.findFreeRegistryPort(lo: lo, hi: hi);
}
