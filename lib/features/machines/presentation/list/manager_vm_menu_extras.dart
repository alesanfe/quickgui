// Per-VM metadata editors reachable from the row overflow menu:
// notes, thumbnail and guest-agent schedules. Split out of
// manager_vm_menu.dart — same library, named extensions on
// _ManagerState.
part of 'manager.dart';

/// Picked-thumbnail ceiling — thumbnails render as 256px rows, so
/// anything past a few dozen MB can only be a mislabelled binary.
const int _thumbnailMaxBytes = 32 * 1024 * 1024;

extension _VmNotes on _ManagerState {
  /// Per-VM free-text notes (ORG-04) — persisted as `notes=` in the
  /// .conf; quickemu ignores unknown keys so no backend change is
  /// needed. Multi-line dialog, writes only on Save.
  Future<void> _editVmNotes(String vm) async {
    final store = ref.read(vmConfigStoreProvider);
    final conf = _confOf(vm);
    final text = await showPlainTextDialog(
      context,
      title: context.t('Notes — {0}', args: [vm]),
      hint: context.t('Free-form notes for this machine'),
      initialValue: store.read(conf, 'notes') ?? '',
      maxLines: 6,
      outlined: true,
    );
    if (text != null && mounted) {
      store.write(conf, 'notes', text);
      // The store writes the .conf edit surface — re-migrate so a
      // migrated VM's backend-facing .toml picks the notes up.
      await remigrateConfIfNeeded(_backend, _confAbsOf(vm));
      _getVms();
    }
  }
}

extension _VmThumbnails on _ManagerState {
  /// ORG-03: user-provided thumbnail — copies the picked image to
  /// `.thumbnails/<vm>.custom.<ext>`; the provider prefers it over
  /// the live PPM frame.
  Future<void> _setVmThumbnail(String vm) async {
    final String? src;
    try {
      final picked = await FilePicker.pickFiles(
        dialogTitle: context.t('Pick a thumbnail image'),
        allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
      );
      src = picked.firstOrNull?.path;
    } catch (_) {
      return;
    }
    if (src == null || !mounted) return;
    // Extension filtering is name-only — a binary renamed .png would
    // be copied and re-read on every row build. Cap the pick and the
    // copy so a huge/corrupt image cannot pin the thumbnail provider.
    final source = File(src);
    int size;
    try {
      size = source.existsSync() ? source.lengthSync() : -1;
    } catch (_) {
      size = -1;
    }
    if (size < 0 || size > _thumbnailMaxBytes) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            size < 0
                ? context.t('The picked file no longer exists')
                : context.t('Thumbnail images must be 32 MB or smaller'),
          ),
        ),
      );
      return;
    }
    final ext = path.extension(src);
    try {
      final dir = Directory(path.join(path.dirname(_confOf(vm)), '.thumbnails'))
        ..createSync(recursive: true);
      // Drop any previous custom override regardless of extension.
      for (final e in dir.listSync()) {
        if (path.basename(e.path).startsWith('$vm.custom.')) e.deleteSync();
      }
      source.copySync(path.join(dir.path, '$vm.custom$ext'));
    } catch (_) {
      return; // vanished or unwritable — leave nothing behind.
    }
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
    try {
      final dir = Directory(
        path.join(path.dirname(_confOf(vm)), '.thumbnails'),
      );
      if (dir.existsSync()) {
        for (final e in dir.listSync()) {
          if (path.basename(e.path).startsWith('$vm.custom.')) {
            e.deleteSync();
          }
        }
      }
    } catch (_) {
      return;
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
        return DisposeOnUnmount(
          onDispose: [cmdCtrl.dispose, minCtrl.dispose],
          child: StatefulBuilder(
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
          ),
        );
      },
    );
  }
}
