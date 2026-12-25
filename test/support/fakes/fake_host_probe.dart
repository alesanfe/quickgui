import 'package:quickgui/features/diagnostics/application/ports/host_probe.dart';

class FakeHostProbe implements HostProbe {
  Set<String> tools = {'quickemu', 'quickget', 'quickreport', 'qemu-img'};
  bool kvm = true;
  String dir = '/home/tester/vms';
  int? free = 50 * 1024 * 1024 * 1024;

  @override
  Future<bool> hasTool(String name) async => tools.contains(name);
  @override
  Future<bool> hasKvm() async => kvm;
  @override
  Future<String> workingDirectory() async => dir;
  @override
  Future<int?> freeSpaceBytes(String directory) async => free;
  @override
  String get homeDirectory => '/home/tester';
  @override
  String get appVersion => '2.0.0';

  bool writable = true;
  String? terminal;
  String fallbackDir = '/home/tester';
  List<String> missingMacos = const [];

  /// Per-path writability denials — STO-04 pool targets re-probe the
  /// chosen directory, so a capture can fail only the extra pool while
  /// the primary stays writable.
  Set<String> unwritableDirs = const {};

  @override
  Future<bool> canWriteToDirectory(String path) async =>
      writable && !unwritableDirs.contains(path);

  /// Per-path existence denials — QGUI-P0-062 pool availability. The
  /// default is true everywhere: harnesses use fake paths that never
  /// exist on the real filesystem, so a real check would flag every
  /// pool unavailable in every fixture. Tests that exercise the
  /// unavailable-pool surface name the missing dirs explicitly.
  Set<String> missingDirs = const {};

  @override
  Future<bool> directoryExists(String path) async =>
      !missingDirs.contains(path);
  @override
  String get fallbackWorkingDirectory => fallbackDir;
  @override
  Future<String?> terminalEmulator() async => terminal;
  @override
  Future<List<String>> missingMacosRequirements(String release) async =>
      missingMacos;

  Set<int> alivePids = const {};
  Set<int> sshPorts = const {};
  int? memoryBytes = 16 * 1024 * 1024 * 1024;
  int cpuCores = 8;

  @override
  Future<({int? ramBytes, int cpuCount})> hostResources() async =>
      (ramBytes: memoryBytes, cpuCount: cpuCores);

  /// Separate knob from [memoryBytes]: total ram feeds resource
  /// recommendations, available memory feeds the start gate — tests
  /// need to vary them independently (a host with 16G total and 1G
  /// free is precisely the preflight scenario).
  int? availableMemoryBytes = 12 * 1024 * 1024 * 1024;

  @override
  Future<int?> hostAvailableMemoryBytes() async => availableMemoryBytes;

  @override
  Future<bool> isPidAlive(int pid) async => alivePids.contains(pid);

  /// Pids that belong to something other than the VM they are
  /// attributed to — the pid-reuse fixture: alive, but a foreign
  /// process. Anything not listed here and alive counts as the VM's
  /// own qemu, mirroring the real probe's heuristic match.
  Set<int> foreignPids = const {};

  @override
  Future<bool> isVmProcess(int pid, String vmName) async =>
      alivePids.contains(pid) && !foreignPids.contains(pid);
  @override
  Future<bool> isSshAlive(int port) async => sshPorts.contains(port);

  /// QGUI-P1-044 start-gate knob: ports where something foreign
  /// listens — the gate must block starts whose conf claims them.
  Set<int> occupiedTcpPorts = const {};

  @override
  Future<bool> isTcpPortOccupied(int port) async =>
      occupiedTcpPorts.contains(port);

  List<({String vendorId, String productId, String label})> usb = const [];
  List<({String pciAddress, String label})> gpus = const [];
  bool iommu = true;
  Map<String, int> diskUsage = const {};

  Set<String> busyUsb = const {};

  @override
  Future<List<({String vendorId, String productId, String label})>>
  usbDevices() async => usb;
  @override
  Future<Set<String>> usbBusyIds() async => busyUsb;
  @override
  Future<List<({String pciAddress, String label})>> gpuDevices() async => gpus;
  @override
  Future<bool> iommuAvailable() async => iommu;
  @override
  Future<int?> diskImageUsageBytes(String path) async => diskUsage[path];

  String session = 'x11';
  Map<String, dynamic> sessionEnv = const {};

  @override
  String get sessionType => session;

  @override
  Map<String, dynamic> sessionEnvironment() => sessionEnv;
}
