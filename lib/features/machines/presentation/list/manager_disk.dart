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

  /// quickemu LUKS encryption is a random hex keyfile beside the
  /// system disk (`disk.qcow2.key`) — there is no passphrase UX at
  /// all. Detection scans for any `*.qcow2.key` sidecar rather than
  /// only the default name so conf-overridden disk names count too;
  /// a directory that cannot be listed simply reads as unencrypted
  /// (the backend refuses non-LUKS rekeys with NOT_LUKS anyway, so
  /// a false negative is the safe direction).
  bool _isLuksVm(String vm) {
    try {
      return Directory(_vmDir(vm))
          .listSync()
          .any((e) => e is File && e.path.endsWith('.qcow2.key'));
    } on FileSystemException {
      return false;
    }
  }

  Future<void> _rekeyLuksDisk(BuildContext context, String currentVm) async {
    final confirmed = await showConfirmDialog(
      context,
      title: context.t('Rotate encryption key?'),
      message: context.t(
        'The system disk of {0} is encrypted with a random key file. '
        'Rotation rewrites the whole disk under a fresh random key — '
        'it needs temporary free space, can take a long time, and the '
        'machine must stay stopped until it finishes.',
        args: [currentVm],
      ),
      confirmLabel: context.t('Rotate key'),
    );
    if (!confirmed || !mounted) return;
    final r = await _runVmOp(OperationKind.command, currentVm, 'luks-rekey', [
      '--vm',
      _vmConfFiles[currentVm] ?? '$currentVm.conf',
      '--luks-rekey',
    ]);
    if (!mounted || r == null) return;
    _showProcessOutput([r], command: lastVmCommandLine);
  }
}
