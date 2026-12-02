part of 'quickemu_backend.dart';

/// Live-VM mutation ops: hotplug, disk housekeeping, vfio inventory
/// and the conf-path move/rename/migrate verbs.
mixin _BackendVmOps {
  StructuredQuickemu get _structured;

  Future<void> hotplugUsb(
    String confPath,
    String device, {
    bool persist = false,
  }) async {
    await _structured.run('hotplug', [
      '--vm',
      confPath,
      '--hotplug-usb',
      device,
      if (persist) '--persist',
    ]);
  }

  Future<void> hotplugDisk(
    String confPath,
    String diskPath, {
    bool persist = false,
  }) async {
    await _structured.run('hotplug', [
      '--vm',
      confPath,
      '--hotplug-disk',
      diskPath,
      if (persist) '--persist',
    ]);
  }

  Future<void> hotunplug(String confPath, String device) async {
    await _structured.run('hotunplug', [
      '--vm',
      confPath,
      '--hotunplug',
      device,
    ]);
  }

  Future<void> diskCompact(String confPath) async {
    await _structured.run('disk-compact', ['--vm', confPath, '--disk-compact']);
  }

  Future<List<VfioDevice>> vfioScan() async {
    final response = await _structured.run('vfio-scan', ['--vfio-scan']);
    final items = response.dataMap?['devices'] ?? response.dataMap?['gpus'];
    return items is List
        ? [
            for (final i in items)
              if (i is Map) VfioDevice(Map<String, dynamic>.from(i)),
          ]
        : const [];
  }

  Future<void> moveVm(String confPath, String destination) async {
    await _structured.run('move', ['--vm', confPath, '--move', destination]);
  }

  Future<void> renameVm(String confPath, String newName) async {
    await _structured.run('rename', ['--vm', confPath, '--rename', newName]);
  }

  Future<TomlMigration> migrateConfToToml(String confPath) async {
    final response = await _structured.run('migrate-conf', [
      '--vm',
      confPath,
      '--migrate-conf',
    ]);
    return TomlMigration(response.dataMap ?? const {});
  }
}
