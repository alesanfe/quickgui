// Sub-menu handlers of the VM overflow menu (reset/export/profile/
// display/shared) — split out of manager_vm_menu.dart. Same library,
// same extension on _ManagerState.
part of 'manager.dart';

extension on _ManagerState {
  /// After `renameVm`/`moveVm` the backend only moves files — the
  /// per-VM state keyed off the old name/path must follow or the VM
  /// silently loses its tags, lock, SSH fields, mute and keyring
  /// password while the old name orphans everything.
  Future<void> _migrateVmState(
    String oldVm,
    String oldConf,
    String newVm,
    String newConf,
  ) async {
    // Fired unawaited from the move/rename callbacks — a prefs or
    // keyring failure must not escape the zone; the file move itself
    // already succeeded.
    try {
      if (newVm != oldVm) {
        await migrateVmPrefs(_prefs, oldVm, newVm);
        final muted = ref.read(notificationSettingsProvider).mutedVms;
        if (muted.contains(oldVm)) {
          final ctl = ref.read(notificationSettingsProvider.notifier);
          await ctl.setVmMuted(newVm, true);
          await ctl.setVmMuted(oldVm, false);
        }
        final secrets = ref.read(secretStoreProvider);
        final saved = await secrets.lookupEntry(SecretStore.sshAttrs(oldVm));
        if (saved != null) {
          await secrets.storeEntry(
            'Quickgui SSH password for $newVm',
            SecretStore.sshAttrs(newVm),
            saved,
          );
          await secrets.clearEntry(SecretStore.sshAttrs(oldVm));
        }
      }
      migrateVmSideFiles(oldConf, newConf, oldVm, newVm);
    } catch (_) {
      // Best-effort state migration — see comment above.
    }
  }

  Future<void> _vmMenuReset(String currentVm) async {
    // QEMU monitor `system_reset` — equivalent to pressing
    // the reset button: abrupt reboot, unsaved guest state
    // may be lost, so confirm first.
    final confirm = await showConfirmDialog(
      context,
      title: context.t('Reset {0}?', args: [currentVm]),
      message: context.t(
        'The virtual machine reboots immediately. Unsaved guest state may be lost.',
      ),
      confirmLabel: context.t('Reset'),
      destructive: true,
    );
    if (!confirm) return;
    final resetResult = await _runVmOp(
      OperationKind.command,
      currentVm,
      'monitor-cmd',
      [
        '--vm',
        _vmConfFiles[currentVm] ?? '$currentVm.conf',
        '--monitor-cmd',
        'system_reset',
      ],
    );
    if (!context.mounted || resetResult == null) return;
    _showProcessOutput([resetResult], command: lastVmCommandLine);
  }

  Future<void> _vmMenuExport(String currentVm) async {
    // Export writes <vm>.tar.gz in the working directory —
    // confirm before overwriting an existing archive.
    if (File(
      path.join(path.dirname(_confAbsOf(currentVm)), '$currentVm.tar.gz'),
    ).existsSync()) {
      final overwrite = await showConfirmDialog(
        context,
        title: context.t('Replace {0}?', args: ['$currentVm.tar.gz']),
        message: context.t('The file already exists and will be overwritten.'),
        confirmLabel: context.t('Replace'),
        destructive: true,
      );
      if (!overwrite) return;
    }
    final r = await _runVmOpRaw(
      OperationKind.export,
      currentVm,
      () => _backend.exportVm(_vmConfStem(currentVm)),
    );
    if (!context.mounted || r == null) return;
    _showProcessOutput([r]);
  }

  /// STO-12: OVA export — same overwrite guard as the tar.gz export;
  /// the backend streams .ovf + .mf + streamOptimized vmdk.
  Future<void> _vmMenuOvaExport(String currentVm) async {
    if (File(path.join(path.dirname(_confAbsOf(currentVm)), '$currentVm.ova'))
        .existsSync()) {
      final overwrite = await showConfirmDialog(
        context,
        title: context.t('Replace {0}?', args: ['$currentVm.ova']),
        message: context.t('The file already exists and will be overwritten.'),
        confirmLabel: context.t('Replace'),
        destructive: true,
      );
      if (!overwrite) return;
    }
    final out = path.join(
      path.dirname(_confAbsOf(currentVm)),
      '$currentVm.ova',
    );
    final r = await _runVmOp(OperationKind.export, currentVm, 'ova-export', [
      '--vm',
      _confOf(currentVm),
      '--ova-export',
      out,
    ]);
    if (!context.mounted || r == null) return;
    _showProcessOutput([r]);
  }

  Future<void> _vmMenuStartProfile(String currentVm) async {
    final profileId = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.t('Start with profile')),
        children: [
          for (final p in vmProfiles)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, p.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.name),
                    if (p.description.isNotEmpty)
                      Text(
                        p.description,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
    if (profileId == null || !context.mounted) return;
    await _runVmOpRaw(
      OperationKind.start,
      currentVm,
      () => _backend.startWithProfile(_vmConfStem(currentVm), profileId),
    );
    _getVms();
  }

  Future<void> _vmMenuDisplay(String currentVm) async {
    // Viewer selector marks binaries the host probe did not find
    // (QGUI-VIEW-002) and explains when the change takes effect.
    // 'Automatic' is resolved against the real host probe so the
    // user sees which concrete viewer it will pick (QGUI-VIEW-101).
    final viewerLabel = context.t('Viewer');
    // The dialog shell already appends the VM name to the title.
    final viewerTitle = context.t('Display viewer');
    final available = <String, bool>{};
    for (final v in const ['spicy', 'remote-viewer']) {
      available[v] = await _probe.hasTool(v);
    }
    if (!mounted) return;
    // 'Automatic' prefers the viewer remembered from the last
    // explicit choice (prefPreferredViewer) when it is installed —
    // the helper names whichever it will actually pick (VISTA-037).
    final preferred = ref.read(uiPreferencesProvider).preferredViewer;
    final resolved = available[preferred] == true
        ? preferred
        : available.entries.where((e) => e.value).map((e) => e.key).firstOrNull;
    final viewerHelper = resolved == null
        ? context.t(
            'No supported viewer (spicy, remote-viewer) was found on this host — install one, for example: sudo apt install spice-client-gtk3. Tools marked "not installed" will fail at launch; check Diagnostics.',
          )
        : resolved == preferred
        ? context.t(
            'Automatic resolves to {0} — your preferred viewer. The change applies on the next start; tools marked "not installed" will fail at launch — check Diagnostics.',
            args: [resolved],
          )
        : context.t(
            'Automatic resolves to {0} on this host. The change applies on the next start; tools marked "not installed" will fail at launch — check Diagnostics.',
            args: [resolved],
          );
    await _editVmConfValues(
      currentVm,
      {'viewer': viewerLabel},
      title: viewerTitle,
      helpers: {'viewer': viewerHelper},
      fieldBuilders: {
        'viewer': (context, controller, _) => ViewerSelector(
          controller: controller,
          label: viewerLabel,
          available: available,
        ),
      },
    );
    // Remember the last explicit choice globally — 'Automatic' on
    // other VMs then resolves to the viewer that worked most
    // recently instead of alphabetical first-found (VISTA-036).
    if (mounted) {
      final confPath = path.join(
        ref.read(workingDirectoryProvider),
        (_vmConfFiles[currentVm] ?? '$currentVm.conf').replaceAll(
          RegExp(r'\.toml$'),
          '.conf',
        ),
      );
      final file = File(confPath);
      if (file.existsSync()) {
        // Last-wins like the rest of the conf readers: bash `source`
        // honours the LAST `viewer=` line, so firstMatch would read a
        // shadowed value on duplicated keys.
        final m = RegExp(
          '^viewer="(.*)"',
          multiLine: true,
        ).allMatches(file.readAsStringSync()).lastOrNull;
        final chosen = m?.group(1)?.trim() ?? '';
        if (chosen.isNotEmpty && chosen != 'auto') {
          await ref
              .read(uiPreferencesProvider.notifier)
              .setPreferredViewer(chosen);
        }
      }
    }
  }

  /// 'shared' — structured editor for public_dir / share_pairs /
  /// guest-to-host inboxes (QGUI-SHARE-101/103).
  void _vmMenuShared(String currentVm) {
    _editVmConfValues(
      currentVm,
      {
        'public_dir': context.t('Host directory to share'),
        'share_dirs': context.t('Extra shared directories'),
        'share_tags': context.t('Mount tags'),
        'share_in_dirs': context.t('Guest-to-host inbox directories'),
      },
      title: context.t('Shared folder'),
      helpers: {
        'public_dir': context.t(
          'Exposed to the guest as a network/shared folder. The guest needs the matching driver or mount helper, and changes apply on the next start. Prefer read-only data — guests can modify these files. Avoid sharing your whole home directory or credential folders.',
        ),
        'share_dirs': context.t(
          'Optional extra directories shared via virtiofs (quickemu 5.0+). The guest mounts each share by its tag, for example: sudo mount -t virtiofs <tag> /mnt',
        ),
        'share_in_dirs': context.t(
          'Space-separated directories the guest can write into (inboxes). Leave empty unless a workflow needs guest-to-host transfers.',
        ),
      },
      fieldBuilders: {
        'public_dir': (context, controller, _) => PathPickerField(
          controller: controller,
          label: context.t('Host directory to share'),
        ),
        // Paired rows: every extra directory gets its mount tag in
        // the same row instead of a second ordered list, and the
        // editor validates that the paths exist on the host.
        'share_dirs': (context, _, all) => SharedDirsEditor(
          dirsController: all['share_dirs']!,
          tagsController: all['share_tags']!,
        ),
        'share_tags': (_, _, _) => const SizedBox.shrink(),
        // Inbox dirs have no tags — one validated row per path
        // with Browse, instead of a space-separated free-text list.
        'share_in_dirs': (context, controller, _) => DirListEditor(
          controller: controller,
          label: context.t('Guest-to-host inbox directories'),
        ),
      },
      // share_dirs ↔ share_tags pair positionally upstream, so the
      // counts must match exactly — the row editor only flags a
      // missing tag visually and Save must not write the hole.
      validateValues: (values) {
        int count(String? raw) => (raw ?? '')
            .trim()
            .split(RegExp(r'\s+'))
            .where((s) => s.isNotEmpty)
            .length;
        return count(values['share_dirs']) != count(values['share_tags'])
            ? context.t('Every shared directory needs a mount tag')
            : null;
      },
    );
  }
}
