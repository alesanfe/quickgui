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
          _backend.openVmFolder(currentVm),
          AppLog.vmLifecycle,
          'open folder $currentVm',
        );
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
        await _vmOpShowRefresh(
          currentVm,
          OperationKind.command,
          'suspend',
          '--suspend',
        );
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
          await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(context.t('Offline disk browsing')),
              content: Text(
                context.t(
                  'Needs the libguestfs tools (virt-ls, virt-copy-out) — '
                  'install the libguestfs-tools package and try again.',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(context.t('Close')),
                ),
              ],
            ),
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
  List<PopupMenuEntry<String>> _vmMenuItems(
    BuildContext context,
    String currentVm, {
    required bool active,
    required VmInfo vmInfo,
    required String connectInfo,
    required bool sshy,
    required Color buttonColor,
  }) => [
    PopupMenuItem(
      value: 'config',
      child: ListTile(
        leading: const Icon(Icons.settings),
        title: Text(context.t('Edit configuration')),
        dense: true,
        contentPadding: EdgeInsets.zero,
      ),
    ),
    PopupMenuItem(
      value: 'conf-history',
      child: ListTile(
        leading: const Icon(Icons.manage_history),
        title: Text(context.t('Configuration history')),
        dense: true,
        contentPadding: EdgeInsets.zero,
      ),
    ),
    PopupMenuItem(
      value: 'security',
      child: ListTile(
        leading: const Icon(Icons.shield_outlined),
        title: Text(context.t('Security (Secure Boot · TPM)')),
        dense: true,
        contentPadding: EdgeInsets.zero,
      ),
    ),
    PopupMenuItem(
      value: _lockedVms.contains(currentVm) ? 'unlock' : 'lock',
      child: ListTile(
        leading: Icon(
          _lockedVms.contains(currentVm) ? Icons.lock_open : Icons.lock_outline,
        ),
        title: Text(
          _lockedVms.contains(currentVm)
              ? context.t('Unlock (PIN)')
              : context.t('Lock with PIN'),
        ),
        dense: true,
        contentPadding: EdgeInsets.zero,
      ),
    ),
    PopupMenuItem(
      value: 'folder',
      child: ListTile(
        leading: const Icon(Icons.folder_open),
        title: Text(context.t('Open VM folder')),
        dense: true,
        contentPadding: EdgeInsets.zero,
      ),
    ),
    const PopupMenuDivider(),
    if (_cap('snapshots'))
      PopupMenuItem(
        value: 'snapshot',
        child: ListTile(
          leading: const Icon(Icons.photo_camera),
          title: Text(context.t('Snapshots')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    PopupMenuItem(
      value: 'shared',
      child: ListTile(
        leading: const Icon(Icons.folder_shared),
        title: Text(context.t('Shared folder')),
        dense: true,
        contentPadding: EdgeInsets.zero,
      ),
    ),
    PopupMenuItem(
      value: 'resources',
      child: ListTile(
        leading: const Icon(Icons.memory),
        title: Text(context.t('Resources')),
        dense: true,
        contentPadding: EdgeInsets.zero,
      ),
    ),
    PopupMenuItem(
      value: 'display',
      child: ListTile(
        leading: const Icon(Icons.display_settings),
        title: Text(context.t('Display viewer')),
        dense: true,
        contentPadding: EdgeInsets.zero,
      ),
    ),
    PopupMenuItem(
      value: 'bootnet',
      child: ListTile(
        leading: const Icon(Icons.lan),
        title: Text(context.t('Boot & network')),
        dense: true,
        contentPadding: EdgeInsets.zero,
      ),
    ),
    PopupMenuItem(
      value: 'devices',
      child: ListTile(
        leading: const Icon(Icons.developer_board),
        title: Text(context.t('Devices')),
        dense: true,
        contentPadding: EdgeInsets.zero,
      ),
    ),
    if (_cap('verifiedArchives'))
      PopupMenuItem(
        value: 'verify',
        child: ListTile(
          leading: const Icon(Icons.verified),
          title: Text(context.t('Verify image')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (_vmStates[currentVm] == 'paused' || _vmStates[currentVm] == 'suspended')
      PopupMenuItem(
        value: 'resume',
        child: ListTile(
          leading: const Icon(Icons.play_circle),
          title: Text(context.t('Resume')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      )
    else if (active)
      PopupMenuItem(
        value: 'pause',
        child: ListTile(
          leading: const Icon(Icons.pause),
          title: Text(context.t('Pause')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      )
    else
      // `--resume` errors on a stopped VM ("not running") —
      // offer the real start path instead.
      PopupMenuItem(
        value: 'start',
        child: ListTile(
          leading: const Icon(Icons.play_arrow),
          title: Text(context.t('Start')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (active && _cap('screenshot'))
      PopupMenuItem(
        value: 'screenshot',
        child: ListTile(
          leading: const Icon(Icons.screenshot_monitor),
          title: Text(context.t('Screenshot')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (active && _cap('sendKeys'))
      PopupMenuItem(
        value: 'send-keys',
        child: ListTile(
          leading: const Icon(Icons.keyboard),
          title: Text(context.t('Send Ctrl+Alt+Del')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    // NET-06: push the conf's port_forwards into the live slirp
    // netdev instead of restarting the VM.
    if (active && _cap('monitorCommands'))
      PopupMenuItem(
        value: 'apply-forwards',
        child: ListTile(
          leading: const Icon(Icons.input),
          title: Text(context.t('Apply port forwards')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (active && _cap('monitorCommands'))
      PopupMenuItem(
        value: 'reset',
        child: ListTile(
          leading: const Icon(Icons.restart_alt),
          title: Text(context.t('Reset')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (!active && _cap('profiles'))
      PopupMenuItem(
        value: 'start-profile',
        child: ListTile(
          leading: const Icon(Icons.playlist_play),
          title: Text(context.t('Start with profile')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (!active)
      PopupMenuItem(
        value: 'start-offline',
        child: ListTile(
          leading: const Icon(Icons.wifi_off),
          title: Text(context.t('Start offline (no network)')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (active)
      PopupMenuItem(
        value: 'suspend',
        child: ListTile(
          leading: const Icon(Icons.bedtime),
          title: Text(context.t('Suspend to disk')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (active)
      PopupMenuItem(
        value: 'suspend-ram',
        child: ListTile(
          leading: const Icon(Icons.snooze),
          title: Text(context.t('Suspend to RAM (guest sleep)')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (active)
      PopupMenuItem(
        value: 'wake',
        child: ListTile(
          leading: const Icon(Icons.alarm),
          title: Text(context.t('Wake from guest sleep')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    // NET-10: WoL only makes sense stopped — the backend refuses
    // non-bridge networks and missing macaddr with a clear message.
    if (!active)
      PopupMenuItem(
        value: 'wol',
        child: ListTile(
          leading: const Icon(Icons.podcasts),
          title: Text(context.t('Wake on LAN')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (active)
      PopupMenuItem(
        value: 'guest-agent',
        child: ListTile(
          leading: const Icon(Icons.terminal),
          title: Text(context.t('Guest agent…')),
        ),
      ),
    if (active)
      PopupMenuItem(
        value: 'guest-schedule',
        child: ListTile(
          leading: const Icon(Icons.schedule),
          title: Text(context.t('Scheduled commands…')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (active)
      PopupMenuItem(
        value: 'guest-files',
        child: ListTile(
          leading: const Icon(Icons.folder_open),
          title: Text(context.t('Guest files…')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (!active)
      PopupMenuItem(
        value: 'guest-disk',
        child: ListTile(
          leading: const Icon(Icons.folder_off),
          title: Text(context.t('Browse disk (offline)…')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (active) ...[
      PopupMenuItem(
        value: 'serial-console',
        child: ListTile(
          leading: const Icon(Icons.cable),
          title: Text(context.t('Serial console')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      PopupMenuItem(
        value: 'monitor-console',
        child: ListTile(
          leading: const Icon(Icons.bug_report),
          title: Text(context.t('Monitor console')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    ],
    PopupMenuItem(
      value: 'shortcut',
      child: ListTile(
        leading: const Icon(Icons.shortcut),
        title: Text(context.t('Create desktop shortcut')),
        dense: true,
        contentPadding: EdgeInsets.zero,
      ),
    ),
    PopupMenuItem(
      value: 'remove-shortcut',
      child: ListTile(
        leading: const Icon(Icons.shortcut_outlined),
        title: Text(context.t('Remove desktop shortcut')),
        dense: true,
        contentPadding: EdgeInsets.zero,
      ),
    ),
    if (!active)
      PopupMenuItem(
        value: 'launch-plan',
        child: ListTile(
          leading: const Icon(Icons.preview),
          title: Text(context.t('Preview launch command')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    PopupMenuItem(
      value: 'doctor',
      child: ListTile(
        leading: const Icon(Icons.health_and_safety),
        title: Text(context.t('Check VM')),
        dense: true,
        contentPadding: EdgeInsets.zero,
      ),
    ),
    if (_cap('diskOps'))
      PopupMenuItem(
        value: 'resize',
        child: ListTile(
          leading: const Icon(Icons.expand),
          title: Text(context.t('Resize disk')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (!active)
      PopupMenuItem(
        value: 'template',
        child: ListTile(
          leading: const Icon(Icons.inventory_2_outlined),
          title: Text(
            _isTemplate(currentVm)
                ? context.t('Unmark as template')
                : context.t('Mark as template'),
          ),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (_isTemplate(currentVm) && !active)
      PopupMenuItem(
        value: 'from-template',
        child: ListTile(
          leading: const Icon(Icons.file_copy_outlined),
          title: Text(context.t('New VM from template')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (_cap('clone') && !active)
      PopupMenuItem(
        value: 'clone-lab',
        child: ListTile(
          leading: const Icon(Icons.copy_all),
          title: Text(context.t('Clone lab…')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (_cap('clone'))
      PopupMenuItem(
        value: 'clone',
        child: ListTile(
          leading: const Icon(Icons.content_copy),
          title: Text(context.t('Clone')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (_cap('exportImport'))
      PopupMenuItem(
        value: 'export',
        child: ListTile(
          leading: const Icon(Icons.archive),
          title: Text(context.t('Export')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (_cap('exportImport'))
      PopupMenuItem(
        value: 'ova-export',
        child: ListTile(
          leading: const Icon(Icons.inventory_2_outlined),
          title: Text(context.t('Export as OVA')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (_cap('tomlConfig') && !_vmConfFiles[currentVm]!.endsWith('.toml'))
      PopupMenuItem(
        value: 'migrate-toml',
        child: ListTile(
          leading: const Icon(Icons.transform),
          title: Text(context.t('Migrate to TOML')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    PopupMenuItem(
      value: 'move',
      child: ListTile(
        leading: const Icon(Icons.drive_file_move),
        title: Text(context.t('Move / Rename')),
        dense: true,
        contentPadding: EdgeInsets.zero,
      ),
    ),
    if (_cap('hotplug'))
      PopupMenuItem(
        value: 'hotplug',
        child: ListTile(
          leading: const Icon(Icons.usb),
          title: Text(context.t('Hotplug devices')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    if (_cap('verifiedArchives'))
      PopupMenuItem(
        value: 'backup',
        child: ListTile(
          leading: const Icon(Icons.backup),
          title: Text(context.t('Backups')),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    PopupMenuItem(
      value: 'set-thumbnail',
      child: ListTile(
        leading: const Icon(Icons.image_outlined),
        title: Text(context.t('Custom thumbnail…')),
        dense: true,
        contentPadding: EdgeInsets.zero,
      ),
    ),
    PopupMenuItem(
      value: 'clear-thumbnail',
      child: ListTile(
        leading: const Icon(Icons.hide_image_outlined),
        title: Text(context.t('Reset thumbnail')),
        dense: true,
        contentPadding: EdgeInsets.zero,
      ),
    ),
    PopupMenuItem(
      value: 'notes',
      child: ListTile(
        leading: const Icon(Icons.sticky_note_2_outlined),
        title: Text(context.t('Notes')),
        dense: true,
        contentPadding: EdgeInsets.zero,
      ),
    ),
    PopupMenuItem(
      value: 'settings',
      child: ListTile(
        leading: const Icon(Icons.tune),
        title: Text(context.t('All settings')),
        dense: true,
        contentPadding: EdgeInsets.zero,
      ),
    ),
    const PopupMenuDivider(),
    if (_cap('safeDeletePlan'))
      PopupMenuItem(
        value: 'delete',
        child: ListTile(
          leading: Icon(
            Icons.delete,
            color: Theme.of(context).colorScheme.error,
          ),
          title: Text(
            context.t('Delete'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
  ];
}

extension _VmNotes on _ManagerState {
  /// Per-VM free-text notes (ORG-04) — persisted as `notes=` in the
  /// .conf; quickemu ignores unknown keys so no backend change is
  /// needed. Multi-line dialog, writes only on Save.
  Future<void> _editVmNotes(String vm) async {
    final store = ref.read(vmConfigStoreProvider);
    final conf = _confOf(vm);
    final ctrl = TextEditingController(text: store.read(conf, 'notes') ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.t('Notes — {0}', args: [vm])),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: ctrl,
            maxLines: 6,
            autofocus: true,
            decoration: InputDecoration(
              hintText: context.t('Free-form notes for this machine'),
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.t('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.t('Save')),
          ),
        ],
      ),
    );
    if (saved == true && mounted) {
      store.write(conf, 'notes', ctrl.text.trim());
      _getVms();
    }
  }
}

extension _VmThumbnails on _ManagerState {
  /// ORG-03: user-provided thumbnail — copies the picked image to
  /// `.thumbnails/<vm>.custom.<ext>`; the provider prefers it over
  /// the live PPM frame.
  Future<void> _setVmThumbnail(String vm) async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: context.t('Pick a thumbnail image'),
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
    );
    final src = picked.firstOrNull?.path;
    if (src == null || !mounted) return;
    final dir = Directory(path.join(path.dirname(_confOf(vm)), '.thumbnails'))
      ..createSync(recursive: true);
    // Drop any previous custom override regardless of extension.
    for (final e in dir.listSync()) {
      if (path.basename(e.path).startsWith('$vm.custom.')) e.deleteSync();
    }
    final ext = path.extension(src);
    File(src).copySync(path.join(dir.path, '$vm.custom$ext'));
    ref.invalidate(
      vmThumbnailProvider((
        vm: vm,
        conf: _confOf(vm),
        running: _activeVms.containsKey(vm),
      )),
    );
  }

  /// Remove the custom override — the row falls back to the live
  /// screendump / OS icon.
  Future<void> _clearVmThumbnail(String vm) async {
    final dir = Directory(path.join(path.dirname(_confOf(vm)), '.thumbnails'));
    if (dir.existsSync()) {
      for (final e in dir.listSync()) {
        if (path.basename(e.path).startsWith('$vm.custom.')) e.deleteSync();
      }
    }
    ref.invalidate(
      vmThumbnailProvider((
        vm: vm,
        conf: _confOf(vm),
        running: _activeVms.containsKey(vm),
      )),
    );
  }
}

extension _VmGuestSchedules on _ManagerState {
  /// GUEST-04: manage the scheduled guest commands for [vm] — add a
  /// shell command + interval, toggle entries, delete. Runs via the
  /// QEMU Guest Agent while the VM is up.
  Future<void> _editGuestSchedules(String vm) async {
    final notifier = ref.read(guestSchedulerProvider.notifier);
    await showDialog<void>(
      context: context,
      builder: (context) {
        final cmdCtrl = TextEditingController();
        final minCtrl = TextEditingController(text: '60');
        return StatefulBuilder(
          builder: (context, setDialog) {
            final list = ref.watch(guestSchedulerProvider)[vm] ?? const [];
            return AlertDialog(
              title: Text(context.t('Scheduled commands — {0}', args: [vm])),
              content: SizedBox(
                width: 460,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < list.length; i++)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Switch(
                          value: list[i].enabled,
                          onChanged: (v) => setDialog(() {
                            final next = [...list];
                            next[i] = GuestSchedule(
                              command: next[i].command,
                              intervalMin: next[i].intervalMin,
                              enabled: v,
                              lastRun: next[i].lastRun,
                            );
                            notifier.setSchedules(vm, next);
                          }),
                        ),
                        title: Text(
                          list[i].command,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          context.t(
                            'Every {0} min',
                            args: ['${list[i].intervalMin}'],
                          ),
                        ),
                        trailing: IconButton(
                          tooltip: context.t('Remove scheduled command'),
                          icon: Icon(
                            Icons.delete_outline,
                            size: 18,
                            semanticLabel: context.t(
                              'Remove scheduled command',
                            ),
                          ),
                          onPressed: () => setDialog(() {
                            notifier.setSchedules(vm, [...list]..removeAt(i));
                          }),
                        ),
                      ),
                    const Divider(),
                    TextField(
                      controller: cmdCtrl,
                      decoration: InputDecoration(
                        labelText: context.t('Command (runs in the guest)'),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: minCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: context.t('Interval (minutes)'),
                        isDense: true,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(context.t('Close')),
                ),
                FilledButton(
                  onPressed: () {
                    final cmd = cmdCtrl.text.trim();
                    final min = int.tryParse(minCtrl.text.trim()) ?? 0;
                    if (cmd.isEmpty || min < 1) return;
                    setDialog(() {
                      notifier.setSchedules(vm, [
                        ...list,
                        GuestSchedule(command: cmd, intervalMin: min),
                      ]);
                      cmdCtrl.clear();
                    });
                  },
                  child: Text(context.t('Add')),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
