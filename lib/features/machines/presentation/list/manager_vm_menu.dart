// Menu actions and items for the VM row overflow menu. Split out of
// manager_rows.dart — the cascading menu grew to ~800 lines. Same library
// (`part of`), same extension on _ManagerState: calls behave as before.
part of 'manager.dart';

extension on _ManagerState {
  /// Choices whose execution depends on the VM's live state — these
  /// revalidate before running so a stale menu can never start an
  /// already-running VM or delete one that changed (QGUI-X-004).
  static const _stateDependentChoices = {
    'start',
    'pause',
    'resume',
    'suspend',
    'suspend-ram',
    'wake',
    'reset',
    'send-keys',
    'screenshot',
    'start-offline',
    'start-profile',
    'guest-agent',
    'guest-files',
    'guest-disk',
    'serial-console',
    'monitor-console',
    'verify',
    'export',
    'launch-plan',
    'doctor',
    'shortcut',
    'remove-shortcut',
  };

  /// Dispatches a VmActionsMenu selection for [currentVm].
  Future<void> _vmMenuAction(String currentVm, String choice) async {
    // Never act on the state captured when the menu was rendered:
    // revalidate the conf and, for state-dependent actions, the live
    // state (QGUI-X-004 / QGUI-MENU-103).
    try {
      if (!await _revalidateVm(
            currentVm,
            stateSensitive: _stateDependentChoices.contains(choice),
          ) ||
          !mounted) {
        return;
      }
      // SEC-04: app-level PIN gate — lock/unlock manage their own
      // verification, every other action requires an unlocked VM.
      if (choice != 'lock' && choice != 'unlock') {
        final unlocked = await _ensureUnlocked(currentVm);
        if (!unlocked || !mounted) return;
      }
      await _dispatchMenuAction(currentVm, choice);
    } catch (_) {
      // The menu discards the future returned to onSelected — a
      // throwing action would otherwise escape to the zone as an
      // unhandled async error.
    }
  }

  /// Dispatch body for [_vmMenuAction] — kept separate so the caller
  /// can guard every case at once.
  Future<void> _dispatchMenuAction(String currentVm, String choice) async {
    switch (choice) {
      case 'migrate-toml':
        _migrateToToml(currentVm);
      case 'move':
        final pools = await ref.read(libraryPoolsProvider.future);
        if (!context.mounted) return;
        _vmDialog(
          (dialogContext) => _MoveRenameDialog(
            backend: _backend,
            vm: currentVm,
            confPath: _confOf(currentVm),
            onChanged: _getVms,
            onMoved: (dir) => unawaited(
              _migrateVmState(
                currentVm,
                _confOf(currentVm),
                currentVm,
                path.join(dir, '$currentVm.conf'),
              ),
            ),
            onRenamed: (name) => unawaited(
              _migrateVmState(
                currentVm,
                _confOf(currentVm),
                name,
                path.join(path.dirname(_confOf(currentVm)), '$name.conf'),
              ),
            ),
            pools: pools,
          ),
        );
      case 'hotplug':
        _vmDialog(
          (dialogContext) => _HotplugDialog(
            backend: _backend,
            vm: currentVm,
            confPath: _confOf(currentVm),
            detectUsbDevices: _probe.usbDevices,
            usbBusyIds: _probe.usbBusyIds,
          ),
        );
      case 'backup':
        _vmDialog(
          (dialogContext) => _BackupsDialog(
            backend: _backend,
            vm: currentVm,
            confPath: _confOf(currentVm),
            onChanged: _getVms,
          ),
        );
      case 'config':
        _vmDialog(
          (context) => VmConfigEditorDialog(
            vmName: currentVm,
            confPath: _confOf(currentVm),
          ),
        );
      case 'conf-history':
        _showConfHistory(currentVm);
      case 'security':
        // SEC-01/02: status panel (effective SB/TPM, swtpm probe); the
        // editable toggles live in the boot&firmware settings section
        // reachable from inside the panel.
        _vmDialog(
          (context) => VmSecurityView(
            vmName: currentVm,
            confPath: _confOf(currentVm),
            onEdit: () => _openVmSettings(currentVm, 'boot'),
          ),
        );
      case 'lock':
        await _lockVm(currentVm);
      case 'unlock':
        await _unlockVm(currentVm);
      case 'folder':
        unawaitedLogged(
          _backend.openVmFolder(_vmDir(currentVm)),
          AppLog.vmLifecycle,
          'open folder $currentVm',
        );
      case 'tags':
        await _editTags([currentVm]);
      case 'snapshot':
        // Same surface as the details pane: the full
        // snapshots view (tree, sizes, live-create options,
        // policy, verify) instead of the legacy mini-dialog.
        showSnapshotsDialog(
          context,
          vm: currentVm,
          confPath: _confOf(currentVm),
        );
      case 'shared':
        // Structured model (QGUI-SHARE-101/103): primary share via
        // public_dir, optional extra 9p shares (share_dirs/share_tags
        // pair) and guest→host inboxes, each with its own explanation.
        _vmMenuShared(currentVm);
      case 'resources':
        _openVmSettings(currentVm, 'resources');
      case 'display':
        _vmMenuDisplay(currentVm);
      case 'bootnet':
        _openVmSettings(currentVm, 'boot,network');
      case 'devices':
        _openVmSettings(currentVm, 'devices');
      case 'pause':
        await _vmConfOp(currentVm, 'pause', '--pause');
      case 'start':
        _startVm(currentVm);
      case 'resume':
        await _vmConfOp(currentVm, 'resume', '--resume');
      case 'screenshot':
        await _vmShowCmd(currentVm, 'screenshot', ['--screenshot']);
      case 'send-keys':
        await _vmShowCmd(currentVm, 'send-keys', [
          '--send-keys',
          'ctrl-alt-delete',
        ]);
      case 'start-profile':
        _vmMenuStartProfile(currentVm);
      case 'start-offline':
        await _vmOpShowRefresh(
          currentVm,
          OperationKind.start,
          'start',
          '--offline',
        );
      case 'suspend':
        if (!await _suspendSpaceCheck(currentVm)) return;
        if (!mounted) return;
        await _suspendWithProgress(currentVm);
      case 'discard-suspend':
        await _discardSuspendImage(currentVm);
      case 'suspend-ram':
      case 'wake':
        // LIFE-09: guest S3 sleep via the QEMU monitor (RAM stays
        // live, unlike --suspend which migrates state to disk).
        final cmd = choice == 'wake' ? 'system_wakeup' : 'system_suspend';
        final r = await _runVmOp(
          OperationKind.command,
          currentVm,
          'monitor-cmd',
          ['--vm', _confOf(currentVm), '--monitor-cmd', cmd],
        );
        if (!mounted || r == null) return;
        _showProcessOutput([r], command: lastVmCommandLine);
      case 'wol':
        // NET-10: magic packet to the guest MAC — backend refuses
        // non-bridge networks / missing macaddr and reports why.
        final r = await _runVmOp(OperationKind.command, currentVm, 'wol', [
          '--vm',
          _confOf(currentVm),
        ]);
        if (!mounted || r == null) return;
        _showProcessOutput([r], command: lastVmCommandLine);
      case 'guest-schedule':
        await _editGuestSchedules(currentVm);
      case 'guest-agent':
        await showDialog<void>(
          context: context,
          builder: (context) => _GuestAgentDialog(
            backend: _backend,
            vm: currentVm,
            confPath: _confOf(currentVm),
            // GUEST-08: the metrics verbs branch on the guest OS —
            // Windows guests get PowerShell/CSV queries instead of
            // the Linux procps commands.
            guestOs:
                ref
                    .read(vmConfigStoreProvider)
                    .read(_confOf(currentVm), 'guest_os') ??
                '',
          ),
        );
        _getVms();
      case 'guest-files':
        await showDialog<void>(
          context: context,
          builder: (context) => _GuestFilesDialog(
            backend: _backend,
            vm: currentVm,
            confPath: _confOf(currentVm),
          ),
        );
      case 'guest-disk':
        // GUEST-03: browse a stopped VM's disk read-only through
        // libguestfs — the entry degrades to an install hint when
        // virt-ls/virt-copy-out are not on the host.
        if (!await _backend.offlineDiskToolsAvailable()) {
          if (!mounted) return;
          await showMessageDialog(
            context,
            title: context.t('Offline disk browsing'),
            message: context.t(
              'Needs the libguestfs tools (virt-ls, virt-copy-out) — '
              'install the libguestfs-tools package and try again.',
            ),
            buttonLabel: context.t('Close'),
          );
          return;
        }
        // disk_img resolves against the VM dir like the launcher does
        // (QGUI-M-005); the default name is disk.qcow2.
        final diskKey =
            ref
                .read(vmConfigStoreProvider)
                .read(_confOf(currentVm), 'disk_img') ??
            'disk.qcow2';
        final diskPath = path.isAbsolute(diskKey)
            ? diskKey
            : path.join(_vmDir(currentVm), diskKey);
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (context) => _OfflineDiskDialog(
            backend: _backend,
            vm: currentVm,
            diskPath: diskPath,
          ),
        );
      case 'serial-console':
        // DISP-10: embedded console with persisted, searchable
        // scrollback — needs serial="socket" (the launcher default).
        await showSerialConsoleDialog(
          context,
          vmName: currentVm,
          vmDir: _vmDir(currentVm),
        );
      case 'monitor-console':
        await _vmConsole(currentVm, choice);
      case 'shortcut':
        await _vmShowCmd(currentVm, 'shortcut', ['--shortcut']);
      case 'remove-shortcut':
        await _vmShowCmd(currentVm, 'shortcut-delete', ['--delete-shortcut']);
      case 'launch-plan':
        // `--echo` resolves the conf and prints the assembled
        // QEMU invocation (vm.plan envelope) without booting.
        await _vmShowCmd(currentVm, 'plan', ['--echo']);
      case 'apply-forwards':
        await _vmApplyForwards(currentVm);
      case 'reset':
        _vmMenuReset(currentVm);
      case 'doctor':
        await _vmShowCmd(currentVm, 'doctor', ['--doctor']);
      case 'resize':
        _resizeVmDisk(context, currentVm);
      case 'luks-rekey':
        await _rekeyLuksDisk(context, currentVm);
      case 'template':
        final tags = ref.read(vmTagsProvider.notifier);
        unawaitedLogged(
          _isTemplate(currentVm)
              ? tags.removeTag(currentVm, '_template')
              : tags.addTag(currentVm, '_template'),
          AppLog.preferences,
          'toggle template $currentVm',
        );
      case 'from-template':
        _cloneVm(context, currentVm);
      case 'clone':
        _cloneVm(context, currentVm);
      case 'clone-lab':
        await _cloneLab(currentVm);
      case 'export':
        _vmMenuExport(currentVm);
      case 'ova-export':
        _vmMenuOvaExport(currentVm);
      case 'notes':
        await _editVmNotes(currentVm);
      case 'set-thumbnail':
        await _setVmThumbnail(currentVm);
      case 'clear-thumbnail':
        await _clearVmThumbnail(currentVm);
      case 'settings':
        // Same surface as the details pane Configure button:
        // the sectioned settings page when a router exists,
        // the compact dialog only as a no-router fallback.
        if (GoRouter.maybeOf(context) != null) {
          context.push('/machines/${Uri.encodeComponent(currentVm)}/settings');
        } else {
          _editVmSettings(currentVm);
        }
      case 'verify':
        await _vmVerify(currentVm);
      case 'delete':
        _confirmDeleteVm(context, currentVm);
    }
  }

  /// Conf path for [vm] with the conventional fallback name.
  String _confOf(String vm) => _vmConfFiles[vm] ?? '$vm.conf';

  /// Conf stem (path without `.conf`) for the name-keyed backend calls —
  /// [StartVm]/[StopVm]/[DeleteVm.plan] append `.conf` themselves, so
  /// they need the pool-resolved path *minus* the suffix (STO-04).
  String _vmConfStem(String vm) => path.withoutExtension(_confOf(vm));

  /// Absolute conf path — resolves the bare-name fallback against the
  /// primary pool; scanned VMs already carry their pool's absolute
  /// path (STO-04).
  String _confAbsOf(String vm) {
    final c = _confOf(vm);
    return path.isAbsolute(c)
        ? c
        : path.join(ref.read(workingDirectoryProvider), c);
  }

  /// Absolute VM directory — the conf's pool dir + the VM name.
  String _vmDir(String vm) => path.join(path.dirname(_confAbsOf(vm)), vm);

  /// Runs a `quickemu-vm` subcommand with `--vm <conf> [args]` and
  /// shows its process output.
  Future<void> _vmShowCmd(String vm, String op, List<String> args) async {
    final r = await _runCmd(op, ['--vm', _confOf(vm), ...args]);
    if (!context.mounted) return;
    _showProcessOutput([r], command: lastVmCommandLine);
  }

  /// Journal-wrapped VM command that takes a single flag.
  Future<void> _vmConfOp(String vm, String op, String flag) =>
      _runVmOp(OperationKind.command, vm, op, ['--vm', _confOf(vm), flag]);

  /// NET-06: reconciles the conf's `port_forwards` with the running
  /// VM's slirp netdev — adds missing tcp+udp rule pairs and removes
  /// stale user rules (the launcher's SSH forward is preserved).
  /// The report names what was applied, already active, removed or
  /// failed; nothing is shown as live that isn't.
  Future<void> _vmApplyForwards(String vm) async {
    final raw =
        ref.read(vmConfigStoreProvider).read(_confOf(vm), 'port_forwards') ??
        '';
    final rules = raw.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    // monitorCommand derives `<target>.conf` — stripping the suffix
    // keeps pooled (absolute) conf paths working.
    final target = _confOf(vm).replaceAll(RegExp(r'\.conf$'), '');
    final pendingNote = context.t(
      'Pending until restart — saved port_forwards apply at the next launch.',
    );
    final r = await _backend.reconcilePortForwards(target, rules);
    if (!context.mounted) return;
    // NET-06: a backend that cannot hot-reload (non-slirp netdev,
    // dead monitor) is told plainly — the conf rules stay pending and
    // take effect at the next launch.
    final note = r.exitCode == 0
        ? r
        : ProcResult(r.exitCode, '${r.stdout}', '${r.stderr}\n$pendingNote');
    _showProcessOutput([note], command: 'port forwards (live)');
  }

  /// Journal-wrapped op whose result is shown, then the VM list is
  /// refreshed (start-offline, suspend).
  Future<void> _vmOpShowRefresh(
    String vm,
    OperationKind kind,
    String op,
    String flag,
  ) async {
    final r = await _runVmOp(kind, vm, op, ['--vm', _confOf(vm), flag]);
    if (!context.mounted || r == null) return;
    _showProcessOutput([r], command: lastVmCommandLine);
    _getVms();
  }

  /// QGUI-P1-023 space preflight: the suspend image is gzip-compressed
  /// vmstate — worst case the guest's whole RAM. Below that bound the
  /// migrate can run the volume out of space mid-stream (the backend
  /// then cleans the partial image and the VM stays up, but the
  /// suspend is lost), so warn with the same escape the download flow
  /// uses. Returns false when the user aborts.
  Future<bool> _suspendSpaceCheck(String vm) async {
    final ramRaw = ref.read(vmConfigStoreProvider).read(_confOf(vm), 'ram');
    final ramMb = parseSizeMb(ramRaw);
    if (ramMb == null || ramMb <= 0) return true;
    final free = await _probe.freeSpaceBytes(_vmDir(vm));
    if (!mounted || free == null) return true;
    final needed = ramMb * 1024 * 1024;
    if (free >= needed) return true;
    return await showConfirmDialog(
      context,
      title: context.t('Low disk space for suspend'),
      message: context.t(
        'Suspending {0} writes its memory to disk — up to {1} in the worst case, but only {2} is free. A failed suspend keeps the machine running but the state is lost.',
        args: [vm, formatBytes(needed), formatBytes(free)],
      ),
      confirmLabel: context.t('Suspend anyway'),
    );
  }

  /// QGUI-P1-023 progress: the migrate can stream gigabytes — without
  /// feedback the activity tile sits indeterminate for minutes. The
  /// image grows monotonically as gzip flushes, so poll its size and
  /// surface bytes-written as the operation line. The bar stays
  /// indeterminate on purpose: compression makes input-side progress
  /// unobservable from outside, and a fake percentage is worse than
  /// none.
  Future<void> _suspendWithProgress(String vm) async {
    final activity = ref.read(activityProvider.notifier);
    if (activity.isBusyOn(vm)) {
      _operationBusySnack(vm);
      return;
    }
    lastVmCommandLine = 'quickemu --vm ${_confOf(vm)} --suspend';
    final imagePath = path.join(_vmDir(vm), '$vm.state.gz');
    try {
      final r = await activity.run<ProcResult>(OperationKind.command, vm, (
        op,
      ) async {
        final timer = Timer.periodic(const Duration(seconds: 2), (_) {
          int bytes;
          try {
            bytes = File(imagePath).lengthSync();
          } catch (_) {
            return; // not flushed yet — or already cleaned up.
          }
          if (bytes > 0) {
            activity.update(
              op,
              OperationState.running(
                line: context.t(
                  '{0} written to the state image',
                  args: [formatBytes(bytes)],
                ),
              ),
            );
          }
        });
        try {
          return await runVmAction(_backend, 'suspend', [
            '--vm',
            _confOf(vm),
            '--suspend',
          ]);
        } finally {
          timer.cancel();
        }
      });
      if (!context.mounted) return;
      _showProcessOutput([r], command: lastVmCommandLine);
      _getVms();
    } catch (_) {
      // activity.run already recorded the failure in the journal.
    }
  }

  /// QGUI-P1-023: delete the suspend image + sidecar after explicit
  /// confirmation. The dialog says WHICH state the image is in — a
  /// valid one discards a bootable snapshot of the guest; a corrupt
  /// one was never resumable, so the discard loses nothing but stops
  /// the VM advertising a restore that cannot work.
  Future<void> _discardSuspendImage(String vm) async {
    final state = _suspendImageStateOf(vm);
    if (state == SuspendImageState.absent) return;
    final corrupt = state == SuspendImageState.corrupt;
    final confirmed = await showConfirmDialog(
      context,
      title: context.t('Discard suspended state?'),
      message: corrupt
          ? context.t(
              'The suspend image of {0} is incomplete — an interrupted suspend that can never resume. Discarding it loses nothing usable.',
              args: [vm],
            )
          : context.t(
              'The suspend image of {0} looks complete. Discarding it deletes the saved memory state — the machine will cold-boot next time.',
              args: [vm],
            ),
      confirmLabel: context.t('Discard'),
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    final dir = _vmDir(vm);
    for (final f in [
      File(path.join(dir, '$vm.state.gz')),
      File(path.join(dir, '$vm.state.gz.meta')),
    ]) {
      try {
        if (f.existsSync()) await f.delete();
      } catch (_) {
        // A vanished or locked artifact is not worth a crash — the
        // refresh below shows whatever remains.
      }
    }
    _getVms();
  }

  /// Interactive telnet attach — needs a real TTY, so it launches
  /// inside the configured terminal emulator rather than a captive
  /// pipe.
  Future<void> _vmConsole(String vm, String tool) async {
    final r = await _backend.launchVmToolInTerminal(
      _terminalEmulator ?? 'xterm',
      tool,
      _confOf(vm),
    );
    if (!context.mounted) return;
    _showProcessOutput([r]);
  }

  /// ISO verification through the journal — reads the conf's `iso`
  /// key, verifies the image and shows the result.
  Future<void> _vmVerify(String vm) async {
    final iso = ref.read(vmConfigStoreProvider).read(_confOf(vm), 'iso');
    if (iso == null) return;
    final r = await _runVmOpRaw(
      OperationKind.verify,
      vm,
      () => _backend.verifyImage(iso),
    );
    if (!context.mounted || r == null) return;
    _showProcessOutput([r]);
  }

  /// Shows a VM dialog with the page context.
  void _vmDialog(Widget Function(BuildContext) builder) =>
      showDialog<void>(context: context, builder: builder);

  /// SEC-05: readable audit of .conf changes — the per-write
  /// `<conf>.audit.log` trail plus the rotating .bak backups.
  void _showConfHistory(String vm) {
    final conf = _confAbsOf(vm);
    final lines = VmConfigFileStore.auditLines(conf);
    final backups = VmConfigFileStore.listBackups(conf);
    _vmDialog(
      (context) => QDialog(
        title: context.t('Configuration history — {0}', args: [vm]),
        width: 640,
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.t('Close')),
          ),
        ],
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (lines.isEmpty)
              Text(
                context.t(
                  'No recorded changes yet — every configuration write '
                  'is logged here with its previous value.',
                ),
              )
            else
              for (final l in lines.reversed.take(200))
                Text(
                  l,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
            if (backups.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                context.t(
                  '{0} backup(s) kept — restore from Edit configuration.',
                  args: ['${backups.length}'],
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// PopupMenuEntry list for the row's VmActionsMenu.
}
