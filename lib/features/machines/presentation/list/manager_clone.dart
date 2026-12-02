part of 'manager.dart';

extension on _ManagerState {
  /// `--migrate-conf`: writes `<vm>.toml` next to the `.conf`; the
  /// scanner then prefers the TOML so every backend call uses it.
  Future<void> _migrateToToml(String vm) async {
    final confPath = _vmConfFiles[vm] ?? '$vm.conf';
    try {
      await _backend.migrateConfToToml(confPath);
      _getVms();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.t('Migrated to TOML'))));
      }
    } catch (e) {
      if (mounted) {
        showAppFailureSnackBar(context, e);
      }
    }
  }

  void _cloneVm(BuildContext context, String currentVm) async {
    // QGUI-CLONE-001/002: the two clone modes have different titles and
    // consequences — a full copy is independent but duplicates the disk;
    // a linked clone is instant and space-efficient but its disk reads
    // from the source image, which must not be moved or deleted.
    final running = _activeVms.containsKey(currentVm);
    // A full clone duplicates the whole VM directory — measure the
    // source once so the dialog can show the real space requirement
    // and block when the host cannot hold the copy. STO-04: the source
    // may sit in any pool — resolve its root from the conf map instead
    // of assuming the primary directory.
    final workingDir = ref.read(workingDirectoryProvider);
    final confPath = _vmConfFiles[currentVm];
    final sourcePool = confPath != null && path.isAbsolute(confPath)
        ? path.dirname(confPath)
        : workingDir;
    var sourceBytes = 0;
    final sourceDir = Directory(path.join(sourcePool, currentVm));
    // Backing files a linked clone will depend on — the real disk
    // names, not a hardcoded disk.qcow2 (VISTA-037).
    final backing = <String>[];
    try {
      if (sourceDir.existsSync()) {
        for (final entity in sourceDir.listSync(recursive: true)) {
          if (entity is File) {
            sourceBytes += entity.lengthSync();
            if (entity.path.endsWith('.qcow2') ||
                entity.path.endsWith('.img') ||
                entity.path.endsWith('.raw')) {
              backing.add(path.basename(entity.path));
            }
          }
        }
      }
    } catch (_) {
      // An unreadable source dir only degrades the size estimate —
      // the clone itself still gets the backend's own checks.
    }
    final backingDesc = backing.isEmpty
        ? context.t('the source disk')
        : backing.map((b) => '$currentVm/$b').join(', ');
    int? freeBytes;
    try {
      freeBytes = await _probe.freeSpaceBytes(sourcePool);
    } catch (_) {
      freeBytes = null;
    }
    if (!context.mounted) return;
    List<LibraryPool> pools;
    try {
      pools = await ref.read(libraryPoolsProvider.future);
    } catch (_) {
      pools = const [];
    }
    if (!context.mounted) return;
    final choice = await _showCloneDialog(
      context,
      currentVm: currentVm,
      running: running,
      sourceBytes: sourceBytes,
      freeBytes: freeBytes,
      backingDesc: backingDesc,
      pools: pools,
      defaultTarget: sourcePool,
    );
    if (choice == null || !mounted) return;
    final (name, linked, targetPool) = choice;
    if (name.isEmpty) return;
    // CLONE-01: re-validate at commit time — the list may have changed
    // while the dialog was open (import, external tool, another clone).
    if (!context.mounted) return;
    if (_currentVms.contains(name)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.t('A machine named {0} already exists', args: [name]),
          ),
        ),
      );
      return;
    }
    if (linked) {
      try {
        await _runVmOpRaw(
          OperationKind.clone,
          currentVm,
          () => _backend.linkedClone(_vmConfStem(currentVm), name),
        );
      } catch (e) {
        if (!mounted) return;
        _showProcessOutput([ProcResult(1, '', '$e')]);
        return;
      }
      if (!mounted) return;
      _getVms();
      return;
    }
    final r = await _runVmOp(OperationKind.clone, currentVm, 'clone', [
      '--vm',
      _vmConfFiles[currentVm] ?? '$currentVm.conf',
      '--clone',
      name,
      // STO-04: cross-pool clone — same-pool stays the historical
      // sibling behaviour with no extra flag.
      if (targetPool != sourcePool) ...['--into', targetPool],
    ]);
    if (!mounted || r == null) return;
    _showProcessOutput([r], command: lastVmCommandLine);
    _getVms();
  }
}

extension _VmCloneLab on _ManagerState {
  /// LIFE-05: mass linked-clone — a lab of N VMs from one source.
  /// Always linked clones: N full copies of a multi-GB disk is a
  /// footgun; linked clones are instant and share the backing image.
  Future<void> _cloneLab(String source) async {
    final nameCtrl = TextEditingController(text: '$source-lab');
    final countCtrl = TextEditingController(text: '3');
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => DisposeOnUnmount(
        onDispose: [nameCtrl.dispose, countCtrl.dispose],
        child: AlertDialog(
          title: Text(context.t('Clone lab — {0}', args: [source])),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: context.t('Name prefix'),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: countCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: context.t('How many clones'),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  context.t(
                    'Creates {0}-1 … {0}-N as linked clones sharing the source disk image.',
                    args: [nameCtrl.text],
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.t('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(context.t('Clone')),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final prefix = nameCtrl.text.trim();
    final count = int.tryParse(countCtrl.text.trim()) ?? 0;
    if (prefix.isEmpty || count < 1 || count > 50) return;
    for (var i = 1; i <= count; i++) {
      if (!mounted) return;
      final name = '$prefix-$i';
      if (_currentVms.contains(name)) continue; // skip collisions
      try {
        await _runVmOpRaw(
          OperationKind.clone,
          source,
          () => _backend.linkedClone(_vmConfStem(source), name),
        );
      } catch (e) {
        if (!mounted) return;
        _showProcessOutput([ProcResult(1, '', '$e')]);
        return;
      }
    }
    if (mounted) _getVms();
  }
}
