// Extension members on _ManagerState are part of the same library, but
// `setState` is @protected on State and the analyzer does not treat
// extension code as State instance members. The split is mechanical —
// calls behave exactly as before.
// ignore_for_file: invalid_use_of_protected_member
part of 'manager.dart';

extension on _ManagerState {
  Future<void> _editTags(Iterable<String> machines) async {
    final targets = machines.toList();
    final initialTags = targets.length == 1
        ? ref
              .read(vmTagsProvider.notifier)
              .tagsFor(targets.single)
              .where((tag) => tag != '_favorite')
              .join(', ')
        : '';
    final tags = await _tagEditDialog(initialTags, targets);
    if (tags == null || !mounted) return;
    final notifier = ref.read(vmTagsProvider.notifier);
    try {
      for (final name in targets) {
        await notifier.setTags(
          name,
          {
            ...tags
                .split(',')
                .map((t) => t.trim())
                .where((t) => t.isNotEmpty && t != '_favorite'),
            if (notifier.tagsFor(name).contains('_favorite')) '_favorite',
          }.toList(),
        );
      }
    } catch (_) {
      // Fired via unawaited from the menu — a rejected tag write must
      // not escape to the zone.
    }
  }

  /// S-10.4: drag & drop assignment — replaces the VM's membership
  /// tags with `collection:vm` (or strips them when ungrouped). When
  /// the dragged VM is part of the multi-selection, the whole
  /// selection moves together.
  Future<void> _assignToCollection(String vm, String? collection) async {
    final targets =
        _selectionMode && _selection.contains(vm) && _selection.length > 1
        ? _selection.toList()
        : [vm];
    final notifier = ref.read(vmTagsProvider.notifier);
    try {
      for (final name in targets) {
        await notifier.moveToCollection(name, collection);
      }
    } catch (_) {
      // Drag & drop fires unawaited — a rejected membership write must
      // not escape to the zone.
    }
  }

  /// Tag editor with live completion: suggestions match the LAST
  /// comma-separated token and come from tags already in use plus a
  /// `collection:vm` form for every known collection (declared or
  /// derived) so assigning to an existing collection never requires
  /// remembering its exact spelling.
  Future<String?> _tagEditDialog(String initialTags, List<String> targets) {
    final known = ref
        .read(allVmTagsProvider)
        .where((t) => !t.startsWith('_'))
        .toList();
    final options = <String>{
      ...known,
      for (final c in {
        for (final t in known) ?collectionTagPath(t),
        ...ref.read(vmCollectionsProvider),
      })
        if (targets.length == 1) '$c:${targets.single}',
    }.toList()..sort();
    final controller = TextEditingController(text: initialTags);
    var query = '';
    return showDialog<String>(
      context: context,
      builder: (context) => DisposeOnUnmount(
        onDispose: [controller.dispose],
        child: StatefulBuilder(
          builder: (context, setDialogState) {
            final used = controller.text
                .split(',')
                .map((t) => t.trim())
                .toSet();
            final suggestions = query.isEmpty
                ? const <String>[]
                : options
                      .where(
                        (o) =>
                            o.toLowerCase().contains(query.toLowerCase()) &&
                            !used.contains(o),
                      )
                      .take(8)
                      .toList();
            void applySuggestion(String tag) {
              final parts = controller.text.split(',');
              parts.removeLast();
              final prefix = parts
                  .map((p) => p.trim())
                  .where((p) => p.isNotEmpty);
              controller.text = [...prefix, tag].join(', ');
              controller.selection = TextSelection.collapsed(
                offset: controller.text.length,
              );
              setDialogState(() => query = '');
            }

            return AlertDialog(
              title: Text(context.t('Edit tags')),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: controller,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: context.t('Comma-separated tags'),
                      helperText: context.t(
                        'Use group:name to organise a collection',
                      ),
                    ),
                    onChanged: (v) =>
                        setDialogState(() => query = v.split(',').last.trim()),
                    onSubmitted: (_) =>
                        Navigator.of(context).pop(controller.text.trim()),
                  ),
                  if (suggestions.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (final s in suggestions)
                              ActionChip(
                                label: Text(s),
                                onPressed: () => applySuggestion(s),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              actions: [
                const DialogCancelButton(),
                TextButton(
                  onPressed: () =>
                      Navigator.pop(context, controller.text.trim()),
                  child: Text(context.t('Save')),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// S-10.5: explicit collection creation — declares the name so an
  /// empty group header renders as a drag & drop target.
  Future<void> _createCollection() async {
    final name = await showPlainTextDialog(
      context,
      title: context.t('New collection'),
      label: context.t('Collection name'),
      helper: context.t('Use a/b for a nested collection'),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    try {
      await ref.read(vmCollectionsProvider.notifier).declare(name.trim());
    } catch (_) {
      // Fired via unawaited from the group menu — a rejected declare
      // must not escape to the zone.
    }
  }

  /// S-10.5: mass retag — every `a:x`/`a/sub:x` membership becomes
  /// `b:x`/`b/sub:x`, labels preserved.
  Future<void> _renameCollection(String collection) async {
    final name = await showPlainTextDialog(
      context,
      title: context.t('Rename collection'),
      label: context.t('Collection name'),
      initialValue: collection,
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    final trimmed = name.trim();
    if (trimmed == collection) return;
    try {
      await ref
          .read(vmTagsProvider.notifier)
          .renameCollection(collection, trimmed);
    } catch (_) {
      // Fired via unawaited from the group menu — a rejected rename
      // must not escape to the zone.
    }
  }

  /// S-10.5: delete a collection — member VMs become ungrouped.
  Future<void> _deleteCollection(String collection) async {
    final confirmed = await showConfirmDialog(
      context,
      title: context.t('Delete collection'),
      message: context.t(
        'Delete "{0}"? Its machines stay, only the grouping is removed.',
        args: [collection],
      ),
      confirmLabel: context.t('Delete'),
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    try {
      await ref.read(vmTagsProvider.notifier).deleteCollection(collection);
    } catch (_) {
      // Fired via unawaited from the group menu — a rejected delete
      // must not escape to the zone.
      return;
    }
    if (!mounted) return;
    setState(() => _collapsedGroups.remove(collection));
  }

  Future<void> _batch(String action) async {
    final names = _selection.toList();
    if (names.isEmpty || _batchBusy) return;
    final included = names.toSet();
    final confirmed = await _batchReview(action, names, included);
    if (confirmed != true || !mounted) return;
    if (action == 'tags') {
      await _editTags(included);
      return;
    }
    setState(() => _batchBusy = true);
    final failures = <String>[];
    try {
      for (final name in included) {
        await _batchRunOne(action, name, failures);
      }
    } finally {
      if (mounted) {
        setState(() => _batchBusy = false);
        _getVms();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              failures.isEmpty
                  ? context.t('Batch operation completed')
                  : context.t(
                      'Some machines failed: {0}',
                      args: [failures.join(', ')],
                    ),
            ),
          ),
        );
      }
    }
  }

  void _confirmDeleteVm(BuildContext context, String currentVm) async {
    // Revalidate right before the destructive plan runs — the VM may
    // have started (or vanished) since the menu was opened (QGUI-X-004).
    if (!await _revalidateVm(currentVm, stateSensitive: true) || !mounted) {
      return;
    }
    final (planFiles, planId) = await _deletePlan(currentVm);
    final grouped = _groupDeletePlan(planFiles);
    final freedBytes = _deletePlanSize(planFiles, currentVm);
    if (!context.mounted) return;
    _showDeleteDialog(currentVm, grouped, planId, freedBytes);
  }

  /// Review dialog for a batch action — per-VM checkboxes,
  /// destructive styling and the warning copy when [action] is
  /// delete.
  Future<bool?> _batchReview(
    String action,
    List<String> names,
    Set<String> included,
  ) {
    final destructive = action == 'delete';
    return showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(context.t('Review batch operation')),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(context.t('Action: {0}', args: [action])),
                  if (destructive)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        context.t(
                          'The selected machines will be deleted '
                          '(moved to trash when the backend supports it). '
                          'This cannot be undone.',
                        ),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  for (final name in names)
                    CheckboxListTile(
                      value: included.contains(name),
                      title: Text(name),
                      subtitle: Text(_vmStates[name] ?? 'stopped'),
                      onChanged: (value) => update(() {
                        if (value == true) {
                          included.add(name);
                        } else {
                          included.remove(name);
                        }
                      }),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            const DialogCancelButton(result: false),
            if (destructive)
              DestructiveButton(
                onPressed: included.isEmpty
                    ? null
                    : () => Navigator.pop(context, true),
                label: context.t('Delete'),
              )
            else
              FilledButton(
                onPressed: included.isEmpty
                    ? null
                    : () => Navigator.pop(context, true),
                child: Text(context.t('Continue')),
              ),
          ],
        ),
      ),
    );
  }

  /// Why [action] cannot run on the current selection (ORG-05) —
  /// null when at least one selected VM is in a compatible state.
  String? _batchActionReason(String action) {
    final states = _selection.map((n) => _vmStates[n] ?? 'stopped');
    return switch (action) {
      'start' when states.every((s) => s == 'running') => context.t(
        'All selected VMs are already running',
      ),
      'stop' || 'pause' when !states.any((s) => s == 'running') => context.t(
        'Requires a running VM in the selection',
      ),
      'resume' when !states.any((s) => s == 'paused') => context.t(
        'Requires a paused VM in the selection',
      ),
      _ => null,
    };
  }

  /// Runs [action] on one VM — revalidates the conf per item so a VM
  /// deleted between selection and execution fails individually
  /// instead of erroring oddly.
  Future<void> _batchRunOne(
    String action,
    String name,
    List<String> failures,
  ) async {
    try {
      final conf = _vmConfFiles[name] ?? '$name.conf';
      if (!File(conf.replaceAll(RegExp(r'\.toml$'), '.conf')).existsSync()) {
        failures.add(name);
        return;
      }
      // ORG-05: skip state-incompatible VMs instead of sending a
      // command that would fail — they are not failures, just
      // not applicable.
      final st = _vmStates[name] ?? 'stopped';
      if (action == 'start' && st == 'running') return;
      if ((action == 'stop' || action == 'pause') && st != 'running') return;
      if (action == 'resume' && st != 'paused') return;
      if (action == 'start') {
        await _startVm(name);
        return;
      }
      if (action == 'backup') {
        await _backend.createBackup(_vmConfStem(name));
        return;
      }
      if (action == 'delete') {
        // Fresh plan per VM — the planId proves the file set did
        // not change between preview and execution (QGUI-DELETE-001).
        final plan = await DeleteVm(_backend).plan(_vmConfStem(name));
        final planId = switch (plan) {
          Ok<DeletePlan>(value: final v) => v.planId,
          _ => null,
        };
        final r = await _runVmOp(OperationKind.delete, name, 'delete-vm', [
          '--vm',
          conf,
          '--delete-vm',
          if (planId != null) ...['--plan-id', planId],
        ]);
        if (r == null || r.exitCode != 0) {
          failures.add(name);
        } else {
          // Scrub the orphaned per-VM artifacts (SSH fields, lock
          // hash, mutes, keyring entry, .thumbnails / askpass files).
          await scrubVmPrefs(_prefs, name);
          scrubVmSideFiles(conf, name);
          await ref
              .read(notificationSettingsProvider.notifier)
              .setVmMuted(name, false);
          // Keyring clear last — a slow/missing secret-tool must not
          // delay the cheap scrubs above.
          await ref
              .read(secretStoreProvider)
              .clearEntry(SecretStore.sshAttrs(name));
        }
        return;
      }
      final result = action == 'export'
          ? await _runVmOpRaw(
              OperationKind.export,
              name,
              () => _backend.exportVm(_vmConfStem(name)),
            )
          : await _runVmOp(
              action == 'stop' ? OperationKind.stop : OperationKind.command,
              name,
              switch (action) {
                'stop' => 'powerdown',
                'pause' => 'pause',
                'resume' => 'resume',
                _ => 'doctor',
              },
              [
                '--vm',
                conf,
                switch (action) {
                  'stop' => '--powerdown',
                  'pause' => '--pause',
                  'resume' => '--resume',
                  _ => '--doctor',
                },
              ],
            );
      if (result == null || result.exitCode != 0) failures.add(name);
    } catch (_) {
      failures.add(name);
    }
  }

  /// Backend delete plan for [vm] — the file list plus the planId
  /// that proves the set did not change between preview and
  /// execution (QGUI-DELETE-001). Backends without a plan still show
  /// exactly what is about to be removed: the .conf plus every file
  /// in the VM folder.
  Future<(List<String>, String?)> _deletePlan(String vm) async {
    final planResult = await DeleteVm(_backend).plan(_vmConfStem(vm));
    var planFiles = switch (planResult) {
      Ok<DeletePlan>(value: final v) when v.files.isNotEmpty => v.files,
      _ => const <String>[],
    };
    final planId = switch (planResult) {
      Ok<DeletePlan>(value: final v) => v.planId,
      _ => null,
    };
    if (planFiles.isEmpty) {
      final paths = <String>[_vmConfFiles[vm] ?? '$vm.conf'];
      try {
        final dir = Directory(_vmDir(vm));
        if (dir.existsSync()) {
          paths.addAll(dir.listSync(recursive: true).map((e) => e.path));
        }
      } catch (_) {
        // Unreadable VM dir — the conf path alone still previews.
      }
      paths.sort();
      planFiles = paths;
    }
    return (planFiles, planId);
  }

  /// File-kind classifier for the delete plan — a flat list of paths
  /// hides that the .conf is the config and disk.qcow2 is the data
  /// (VISTA-036).
  static String _planKind(String f) {
    final l = f.toLowerCase();
    if (l.endsWith('.conf')) return 'conf';
    if (l.endsWith('.qcow2') ||
        l.endsWith('.img') ||
        l.endsWith('.raw') ||
        l.endsWith('.vmdk')) {
      return 'disk';
    }
    if (l.contains('ovmf') || l.contains('vars') || l.contains('efi')) {
      return 'fw';
    }
    return 'other';
  }

  String _planKindLabel(String k) => switch (k) {
    'conf' => context.t('Configuration'),
    'disk' => context.t('Disk'),
    'fw' => context.t('Firmware'),
    _ => context.t('Other files'),
  };

  /// Groups plan paths by file kind, preserving plan order.
  Map<String, List<String>> _groupDeletePlan(List<String> planFiles) {
    final grouped = <String, List<String>>{};
    for (final f in planFiles) {
      grouped.putIfAbsent(_planKind(f), () => []).add(f);
    }
    return grouped;
  }

  /// Quantifies what deletion frees — plan paths may be relative to
  /// the working directory, and a file may vanish between plan and
  /// stat (the confirm stays accurate enough without it).
  int _deletePlanSize(List<String> planFiles, String vm) {
    var freedBytes = 0;
    final vmRoot = path.dirname(_confAbsOf(vm));
    for (final p in planFiles) {
      try {
        final f = File(path.isAbsolute(p) ? p : path.join(vmRoot, p));
        if (f.existsSync()) freedBytes += f.lengthSync();
      } on FileSystemException {
        // Vanished between plan and stat.
      }
    }
    return freedBytes;
  }
}
