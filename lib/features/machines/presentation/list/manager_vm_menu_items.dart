part of 'manager.dart';

extension on _ManagerState {
  /// Synchronous probe of the suspend artifacts — a stat of two small
  /// paths, cheap enough for menu construction. The completion sidecar
  /// is the backend's own marker: written only after a finished
  /// migrate, so its absence means the image is a partial stream.
  SuspendImageState _suspendImageStateOf(String vm) {
    final dir = _vmDir(vm);
    final image = File(path.join(dir, '$vm.state.gz'));
    if (!image.existsSync()) return SuspendImageState.absent;
    int? bytes;
    try {
      bytes = image.lengthSync();
    } catch (_) {
      bytes = null;
    }
    var metaOk = false;
    try {
      final meta = File(path.join(dir, '$vm.state.gz.meta'));
      if (meta.existsSync()) {
        metaOk = suspendMetaParseable(meta.readAsStringSync());
      }
    } catch (_) {
      metaOk = false;
    }
    return classifySuspendImage(
      imageExists: true,
      imageBytes: bytes,
      metaParseable: metaOk,
    );
  }

  List<PopupMenuEntry<String>> _vmMenuItems(
    BuildContext context,
    String currentVm, {
    required bool active,
    required VmInfo vmInfo,
    required String connectInfo,
    required bool sshy,
    required Color buttonColor,
  }) => [
    ..._vmMenuConfigItems(context, currentVm),
    const PopupMenuDivider(),
    ..._vmMenuOpsItems(context, currentVm, active: active),
    ..._vmMenuHostItems(context, currentVm, active: active),
    const PopupMenuDivider(),
    if (_cap('safeDeletePlan'))
      denseMenuItem(
        context,
        value: 'delete',
        icon: Icons.delete,
        label: context.t('Delete'),
        color: Theme.of(context).colorScheme.error,
      ),
  ];

  List<PopupMenuEntry<String>> _vmMenuConfigItems(
    BuildContext context,
    String currentVm,
  ) => [
    denseMenuItem(
      context,
      value: 'config',
      icon: Icons.settings,
      label: context.t('Edit configuration'),
    ),
    denseMenuItem(
      context,
      value: 'conf-history',
      icon: Icons.manage_history,
      label: context.t('Configuration history'),
    ),
    denseMenuItem(
      context,
      value: 'security',
      icon: Icons.shield_outlined,
      label: context.t('Security (Secure Boot · TPM)'),
    ),
    denseMenuItem(
      context,
      value: _lockedVms.contains(currentVm) ? 'unlock' : 'lock',
      icon: _lockedVms.contains(currentVm)
          ? Icons.lock_open
          : Icons.lock_outline,
      label: _lockedVms.contains(currentVm)
          ? context.t('Unlock (PIN)')
          : context.t('Lock with PIN'),
    ),
    denseMenuItem(
      context,
      value: 'folder',
      icon: Icons.folder_open,
      label: context.t('Open VM folder'),
    ),
    denseMenuItem(
      context,
      value: 'tags',
      icon: Icons.label_outline,
      label: context.t('Edit tags'),
    ),
  ];

  List<PopupMenuEntry<String>> _vmMenuOpsItems(
    BuildContext context,
    String currentVm, {
    required bool active,
  }) => [
    if (_cap('snapshots'))
      denseMenuItem(
        context,
        value: 'snapshot',
        icon: Icons.photo_camera,
        label: context.t('Snapshots'),
      ),
    denseMenuItem(
      context,
      value: 'shared',
      icon: Icons.folder_shared,
      label: context.t('Shared folder'),
    ),
    denseMenuItem(
      context,
      value: 'resources',
      icon: Icons.memory,
      label: context.t('Resources'),
    ),
    denseMenuItem(
      context,
      value: 'display',
      icon: Icons.display_settings,
      label: context.t('Display viewer'),
    ),
    denseMenuItem(
      context,
      value: 'bootnet',
      icon: Icons.lan,
      label: context.t('Boot & network'),
    ),
    denseMenuItem(
      context,
      value: 'devices',
      icon: Icons.developer_board,
      label: context.t('Devices'),
    ),
    if (_cap('verifiedArchives'))
      denseMenuItem(
        context,
        value: 'verify',
        icon: Icons.verified,
        label: context.t('Verify image'),
      ),
    if (_vmStates[currentVm] == 'paused' || _vmStates[currentVm] == 'suspended')
      denseMenuItem(
        context,
        value: 'resume',
        icon: Icons.play_circle,
        label: context.t('Resume'),
      )
    else if (active)
      denseMenuItem(
        context,
        value: 'pause',
        icon: Icons.pause,
        label: context.t('Pause'),
      )
    else
      // `--resume` errors on a stopped VM ("not running") —
      // offer the real start path instead.
      denseMenuItem(
        context,
        value: 'start',
        icon: Icons.play_arrow,
        label: context.t('Start'),
      ),
    if (active && _cap('screenshot'))
      denseMenuItem(
        context,
        value: 'screenshot',
        icon: Icons.screenshot_monitor,
        label: context.t('Screenshot'),
      ),
    if (active && _cap('sendKeys'))
      denseMenuItem(
        context,
        value: 'send-keys',
        icon: Icons.keyboard,
        label: context.t('Send Ctrl+Alt+Del'),
      ),
    // NET-06: push the conf's port_forwards into the live slirp
    // netdev instead of restarting the VM.
    if (active && _cap('monitorCommands'))
      denseMenuItem(
        context,
        value: 'apply-forwards',
        icon: Icons.input,
        label: context.t('Apply port forwards'),
      ),
    if (active && _cap('monitorCommands'))
      denseMenuItem(
        context,
        value: 'reset',
        icon: Icons.restart_alt,
        label: context.t('Reset'),
      ),
    if (!active && _cap('profiles'))
      denseMenuItem(
        context,
        value: 'start-profile',
        icon: Icons.playlist_play,
        label: context.t('Start with profile'),
      ),
    if (!active)
      denseMenuItem(
        context,
        value: 'start-offline',
        icon: Icons.wifi_off,
        label: context.t('Start offline (no network)'),
      ),
    if (active)
      denseMenuItem(
        context,
        value: 'suspend',
        icon: Icons.bedtime,
        label: context.t('Suspend to disk'),
      ),
    if (active)
      denseMenuItem(
        context,
        value: 'suspend-ram',
        icon: Icons.snooze,
        label: context.t('Suspend to RAM (guest sleep)'),
      ),
    if (active)
      denseMenuItem(
        context,
        value: 'wake',
        icon: Icons.alarm,
        label: context.t('Wake from guest sleep'),
      ),
    // QGUI-P1-023: a suspend image on disk can always be discarded —
    // most urgently when corrupt (an interrupted migrate left no
    // completion sidecar, so the resume it advertises can never boot).
    if (_suspendImageStateOf(currentVm) != SuspendImageState.absent)
      denseMenuItem(
        context,
        value: 'discard-suspend',
        icon: Icons.delete_sweep,
        label: context.t('Discard suspended state…'),
      ),
    // NET-10: WoL only makes sense stopped — the backend refuses
    // non-bridge networks and missing macaddr with a clear message.
    if (!active)
      denseMenuItem(
        context,
        value: 'wol',
        icon: Icons.podcasts,
        label: context.t('Wake on LAN'),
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
      denseMenuItem(
        context,
        value: 'guest-schedule',
        icon: Icons.schedule,
        label: context.t('Scheduled commands…'),
      ),
    if (active)
      denseMenuItem(
        context,
        value: 'guest-files',
        icon: Icons.folder_open,
        label: context.t('Guest files…'),
      ),
    if (!active)
      denseMenuItem(
        context,
        value: 'guest-disk',
        icon: Icons.folder_off,
        label: context.t('Browse disk (offline)…'),
      ),
    if (active) ...[
      denseMenuItem(
        context,
        value: 'serial-console',
        icon: Icons.cable,
        label: context.t('Serial console'),
      ),
      denseMenuItem(
        context,
        value: 'monitor-console',
        icon: Icons.bug_report,
        label: context.t('Monitor console'),
      ),
    ],
  ];

  List<PopupMenuEntry<String>> _vmMenuHostItems(
    BuildContext context,
    String currentVm, {
    required bool active,
  }) => [
    denseMenuItem(
      context,
      value: 'shortcut',
      icon: Icons.shortcut,
      label: context.t('Create desktop shortcut'),
    ),
    denseMenuItem(
      context,
      value: 'remove-shortcut',
      icon: Icons.shortcut_outlined,
      label: context.t('Remove desktop shortcut'),
    ),
    if (!active)
      denseMenuItem(
        context,
        value: 'launch-plan',
        icon: Icons.preview,
        label: context.t('Preview launch command'),
      ),
    denseMenuItem(
      context,
      value: 'doctor',
      icon: Icons.health_and_safety,
      label: context.t('Check VM'),
    ),
    if (_cap('diskOps'))
      denseMenuItem(
        context,
        value: 'resize',
        icon: Icons.expand,
        label: context.t('Resize disk'),
      ),
    if (_cap('diskOps') && !active && _isLuksVm(currentVm))
      denseMenuItem(
        context,
        value: 'luks-rekey',
        icon: Icons.key,
        label: context.t('Rotate disk encryption key'),
      ),
    if (!active)
      denseMenuItem(
        context,
        value: 'template',
        icon: Icons.inventory_2_outlined,
        label: _isTemplate(currentVm)
            ? context.t('Unmark as template')
            : context.t('Mark as template'),
      ),
    if (_isTemplate(currentVm) && !active)
      denseMenuItem(
        context,
        value: 'from-template',
        icon: Icons.file_copy_outlined,
        label: context.t('New VM from template'),
      ),
    if (_cap('clone') && !active)
      denseMenuItem(
        context,
        value: 'clone-lab',
        icon: Icons.copy_all,
        label: context.t('Clone lab…'),
      ),
    if (_cap('clone'))
      denseMenuItem(
        context,
        value: 'clone',
        icon: Icons.content_copy,
        label: context.t('Clone'),
      ),
    if (_cap('exportImport'))
      denseMenuItem(
        context,
        value: 'export',
        icon: Icons.archive,
        label: context.t('Export'),
      ),
    if (_cap('exportImport'))
      denseMenuItem(
        context,
        value: 'ova-export',
        icon: Icons.inventory_2_outlined,
        label: context.t('Export as OVA'),
      ),
    if (_cap('tomlConfig') && !_confOf(currentVm).endsWith('.toml'))
      denseMenuItem(
        context,
        value: 'migrate-toml',
        icon: Icons.transform,
        label: context.t('Migrate to TOML'),
      ),
    denseMenuItem(
      context,
      value: 'move',
      icon: Icons.drive_file_move,
      label: context.t('Move / Rename'),
    ),
    if (_cap('hotplug'))
      denseMenuItem(
        context,
        value: 'hotplug',
        icon: Icons.usb,
        label: context.t('Hotplug devices'),
      ),
    if (_cap('verifiedArchives'))
      denseMenuItem(
        context,
        value: 'backup',
        icon: Icons.backup,
        label: context.t('Backups'),
      ),
    denseMenuItem(
      context,
      value: 'set-thumbnail',
      icon: Icons.image_outlined,
      label: context.t('Custom thumbnail…'),
    ),
    denseMenuItem(
      context,
      value: 'clear-thumbnail',
      icon: Icons.hide_image_outlined,
      label: context.t('Reset thumbnail'),
    ),
    denseMenuItem(
      context,
      value: 'notes',
      icon: Icons.sticky_note_2_outlined,
      label: context.t('Notes'),
    ),
    denseMenuItem(
      context,
      value: 'settings',
      icon: Icons.tune,
      label: context.t('All settings'),
    ),
  ];
}
