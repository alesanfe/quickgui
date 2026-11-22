// Extension members on _ManagerState are part of the same library, but
// `setState` is @protected on State and the analyzer does not treat
// extension code as State instance members. The split is mechanical —
// calls behave exactly as before.
// ignore_for_file: invalid_use_of_protected_member
part of 'manager.dart';

extension on _ManagerState {
  Future<void> _editTags(Iterable<String> machines) async {
    final targets = machines.toList();
    final controller = TextEditingController(
      text: targets.length == 1
          ? ref
                .read(vmTagsProvider.notifier)
                .tagsFor(targets.single)
                .where((tag) => tag != '_favorite')
                .join(', ')
          : '',
    );
    final tags = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.t('Edit tags')),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: context.t('Comma-separated tags'),
            helperText: context.t('Use group:name to organise a collection'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.t('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(context.t('Save')),
          ),
        ],
      ),
    );
    // Left undisposed on purpose: the pop animation still rebuilds
    // the field and a disposed controller would throw.
    if (tags == null || !mounted) return;
    final notifier = ref.read(vmTagsProvider.notifier);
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
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.t('Cancel')),
            ),
            FilledButton(
              style: destructive
                  ? FilledButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.error,
                      foregroundColor: Theme.of(context).colorScheme.onError,
                    )
                  : null,
              onPressed: included.isEmpty
                  ? null
                  : () => Navigator.pop(context, true),
              child: Text(
                destructive ? context.t('Delete') : context.t('Continue'),
              ),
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
        await _backend.createBackup(name);
        return;
      }
      if (action == 'delete') {
        // Fresh plan per VM — the planId proves the file set did
        // not change between preview and execution (QGUI-DELETE-001).
        final plan = await DeleteVm(_backend).plan(name);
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
        if (r == null || r.exitCode != 0) failures.add(name);
        return;
      }
      final result = action == 'export'
          ? await _runVmOpRaw(
              OperationKind.export,
              name,
              () => _backend.exportVm(name),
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
    final planResult = await DeleteVm(_backend).plan(vm);
    var planFiles = switch (planResult) {
      Ok<DeletePlan>(value: final v) when v.files.isNotEmpty => v.files,
      _ => const <String>[],
    };
    final planId = switch (planResult) {
      Ok<DeletePlan>(value: final v) => v.planId,
      _ => null,
    };
    if (planFiles.isEmpty) {
      final paths = <String>[
        _vmConfFiles[vm] ?? '$vm.conf',
        if (Directory(_vmDir(vm)).existsSync())
          ...Directory(_vmDir(vm)).listSync(recursive: true).map((e) => e.path),
      ]..sort();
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

  static const _planOrder = ['conf', 'disk', 'fw', 'other'];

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

  /// Confirmation dialog listing the plan grouped by kind, the freed
  /// space and the two destructive scopes (disk-only vs whole VM).
  void _showDeleteDialog(
    String currentVm,
    Map<String, List<String>> grouped,
    String? planId,
    int freedBytes,
  ) {
    showDialog<String?>(
      context: context,
      builder: (BuildContext context) {
        final error = Theme.of(context).colorScheme.error;
        return AlertDialog(
          title: Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: error),
              const SizedBox(width: 8),
              Flexible(child: Text(context.t('Delete {0}', args: [currentVm]))),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_activeVms.containsKey(currentVm))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: FieldHelp(
                    description: context.t(
                      'This machine is currently running.',
                    ),
                    constraint: context.t(
                      'Stop it first — deleting a running VM can corrupt its disk image.',
                    ),
                  ),
                ),
              Text(
                context.t(
                  'You are about to delete {0}. This cannot be undone. Would you like to delete the disk image but keep the configuration, or delete the whole VM?',
                  args: [currentVm],
                ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 160),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final k in _planOrder)
                        if (grouped.containsKey(k)) ...[
                          if (grouped.length > 1)
                            Text(
                              _planKindLabel(k),
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          for (final f in grouped[k]!)
                            Text(
                              grouped.length > 1 ? '  $f' : f,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                              ),
                            ),
                        ],
                    ],
                  ),
                ),
              ),
              if (freedBytes > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    context.t(
                      'This will free ≈ {0} of disk space.',
                      args: [formatBytes(freedBytes)],
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              const SizedBox(height: 8),
              // Escape hatch: deleting is final, exporting is not —
              // offer the safer path before the destructive choices.
              Text(
                context.t(
                  'Tip: use Export from the machine menu first if you may need a copy later.',
                ),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              child: Text(context.t('Cancel')),
              onPressed: () => Navigator.pop(context, 'cancel'),
            ),
            // Deleting the disk destroys the user's data too — tonal
            // error fill, below the filled "whole VM" in the hierarchy.
            FilledButton.tonal(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.errorContainer,
                foregroundColor: Theme.of(context).colorScheme.onErrorContainer,
              ),
              onPressed: () => Navigator.pop(context, 'disk'),
              child: Text(context.t('Delete disk image')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: () => Navigator.pop(context, 'vm'),
              child: Text(context.t('Delete whole VM')),
            ),
          ],
        );
      },
    ).then((result) async {
      result = result ?? 'cancel';
      if (result != 'cancel') {
        final List<String> command = [
          'quickemu',
          '--vm',
          '$currentVm.conf',
          '--delete-$result',
          // The planId proves the file set did not change since the
          // plan preview — the backend refuses stale plans.
          if (planId != null) ...['--plan-id', planId],
        ];
        final r = await _runVmOp(
          OperationKind.delete,
          currentVm,
          'delete-$result',
          command.sublist(1),
        );
        // Show the backend's own delete report so partial failures and
        // paths needing manual cleanup are visible (QGUI-DELETE-002).
        if (mounted && r != null) {
          _showProcessOutput([r], command: lastVmCommandLine);
        }
        if (mounted) _getVms();
      }
    });
  }

  /// Backend trash (`--trash-list`) — VMs deleted via the structured
  /// path land here and can be restored instead of lost.
  void _showTrash() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) =>
          _TrashDialog(backend: _backend, onRestored: _getVms),
    );
  }
}
