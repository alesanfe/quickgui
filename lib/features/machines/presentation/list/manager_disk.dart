// Extension members on _ManagerState are part of the same library, but
// `setState` is @protected on State and the analyzer does not treat
// extension code as State instance members. The split is mechanical —
// calls behave exactly as before.
part of 'manager.dart';

extension on _ManagerState {
  void _resizeVmDisk(BuildContext context, String currentVm) async {
    final currentSize = _vmDetails[currentVm]?['disk_size'];
    if (currentSize == null || currentSize.isEmpty) return;
    // Probe free space before opening the dialog so the safe growth
    // range and the post-resize remainder can be shown live. A probe
    // failure degrades to "unknown" — the backend re-checks anyway.
    int? freeBytes;
    try {
      freeBytes = await _probe.freeSpaceBytes(
        ref.read(workingDirectoryProvider),
      );
    } catch (_) {
      freeBytes = null;
    }
    if (!context.mounted) return;
    final size = await _showResizeDiskDialog(
      context,
      currentVm: currentVm,
      currentSize: currentSize,
      freeBytes: freeBytes,
    );
    if (size == null || size.isEmpty || !mounted) return;
    final r = await _runVmOp(OperationKind.resize, currentVm, 'disk-resize', [
      '--vm',
      _vmConfFiles[currentVm] ?? '$currentVm.conf',
      '--disk-resize',
      size,
    ]);
    if (!mounted || r == null) return;
    _showProcessOutput([r], command: lastVmCommandLine);
  }
}
