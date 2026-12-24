// ignore_for_file: invalid_use_of_protected_member
part of 'vm_snapshots_view.dart';

extension on _VmSnapshotsViewState {
  Future<void> _run(
    String action, [
    String tag = '',
    List<String>? extra,
  ]) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final results = await ref.read(activityProvider.notifier).run(
        OperationKind.snapshot,
        widget.vm,
        (op) {
          final args = [
            '--vm',
            widget.confPath,
            '--snapshot',
            action,
            if (tag.isNotEmpty) tag,
            ...?extra,
          ];
          return runVmAction(_backend, 'snapshot-$action', args);
        },
      );
      if (!mounted) return;
      showProcessOutputDialog(context, [results]);
      await _load();
    } catch (error) {
      if (mounted) {
        setState(() => _error = presentedFailureMessage(context, error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// SNAP-05: edit `snapshot_auto=` — cadences (hourly/daily/weekly)
  /// each with a retention count, or "off". The backend policy
  /// engine (`snapshot-policy run`) consumes this spec verbatim.
  Future<void> _editPolicy() async {
    final store = ref.read(vmConfigStoreProvider);
    final current = store.read(widget.confPath, 'snapshot_auto') ?? '';
    final periods = <String, TextEditingController>{
      for (final p in const ['hourly', 'daily', 'weekly'])
        p: TextEditingController(),
    };
    final enabled = <String, bool>{for (final p in periods.keys) p: false};
    final defaults = {'hourly': '4', 'daily': '7', 'weekly': '2'};
    for (final tok in current.split(',')) {
      final t = tok.trim();
      if (t.isEmpty) continue;
      final i = t.indexOf(':');
      final name = i >= 0 ? t.substring(0, i) : t;
      if (!periods.containsKey(name)) continue;
      enabled[name] = true;
      periods[name]!.text = i >= 0 ? t.substring(i + 1) : defaults[name]!;
    }
    for (final p in periods.keys) {
      if (periods[p]!.text.isEmpty) periods[p]!.text = defaults[p]!;
    }
    final saved = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setD) => AlertDialog(
          title: Text(context.t('Snapshot policy')),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.t(
                    'Automatic snapshots on the chosen cadences, keeping '
                    'at most N per cadence. Run happens on VM start and '
                    'via "Run retention policy now".',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                for (final p in periods.keys)
                  Row(
                    children: [
                      Expanded(
                        child: DenseCheckboxTile(
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(
                            _VmSnapshotsViewState._periodLabel(context, p),
                          ),
                          value: enabled[p],
                          onChanged: (v) => setD(() => enabled[p] = v ?? false),
                        ),
                      ),
                      SizedBox(
                        width: 110,
                        child: TextField(
                          controller: periods[p],
                          enabled: enabled[p],
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: context.t('Keep'),
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          actions: [
            const DialogCancelButton(),
            TextButton(
              onPressed: () => Navigator.pop(context, 'off'),
              child: Text(context.t('Disable policy')),
            ),
            FilledButton(
              onPressed: () {
                final parts = <String>[
                  for (final p in periods.keys)
                    if (enabled[p]!)
                      '$p:${int.tryParse(periods[p]!.text.trim())?.clamp(1, 99) ?? defaults[p]!}',
                ];
                Navigator.pop(context, parts.isEmpty ? 'off' : parts.join(','));
              },
              child: Text(context.t('Save')),
            ),
          ],
        ),
      ),
    );
    for (final c in periods.values) {
      c.dispose();
    }
    if (saved == null || !mounted) return;
    try {
      store.write(widget.confPath, 'snapshot_auto', saved);
      // .conf is the edit surface — re-migrate so a migrated VM's
      // backend-facing .toml picks the policy up. Resolve first:
      // widget.confPath may still be the relative fallback.
      final confAbs = path.isAbsolute(widget.confPath)
          ? widget.confPath
          : path.join(ref.read(workingDirectoryProvider), widget.confPath);
      await remigrateConfIfNeeded(_backend, confAbs);
    } catch (error) {
      if (mounted) {
        showAppFailureSnackBar(context, error);
      }
      return;
    }
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved == 'off'
              ? context.t('Snapshot policy disabled')
              : context.t('Snapshot policy: {0}', args: [saved]),
        ),
      ),
    );
  }

  Future<void> _policy(String verb) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await runVmAction(_backend, 'snapshot-policy', [
        '--vm',
        widget.confPath,
        '--snapshot-policy',
        verb,
      ]);
      if (!mounted) return;
      showProcessOutputDialog(context, [r]);
      await _load();
    } catch (error) {
      if (mounted) {
        setState(() => _error = presentedFailureMessage(context, error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Extra flags for `snapshot create` — `--memory` takes a live
  /// vmstate snapshot, `--quiesce` freezes the guest fs first and
  /// `--snapshot-desc` registers a description alongside it.
  List<String> get _createExtra => [
    if (_withMemory) '--memory',
    if (_withMemory && _quiesce) '--quiesce',
    if (_descController.text.trim().isNotEmpty) ...[
      '--snapshot-desc',
      _descController.text.trim(),
    ],
  ];

  Future<void> _verify() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _backend.verifySnapshots(widget.confPath);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.t('Snapshots verified'))));
    } catch (error) {
      if (mounted) {
        setState(() => _error = presentedFailureMessage(context, error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Asks for the new tag and renames an external snapshot (S-13).
  /// Internal qcow2 snapshots are refused by quickemu-vm with a clear
  /// error; duplicates/unchanged names are caught before the op.
  Future<void> _renameSnapshot(String tag) async {
    final name = await showValidatedTextDialog<SnapshotTagError>(
      context: context,
      title: context.t('Rename snapshot'),
      label: context.t('New name'),
      confirmLabel: context.t('Rename'),
      initialValue: tag,
      dirty: SnapshotTagInput.dirty,
      message: (context, e) => switch (e) {
        SnapshotTagError.empty => context.t('Required'),
        SnapshotTagError.invalidCharacters => context.t(
          'Use letters, digits, dot, dash, underscore',
        ),
        _ => null,
      },
    );
    if (name == null || !mounted) return;
    final t = name.trim();
    final existing = {
      for (final s in _snapshots ?? const <SnapshotEntry>[]) '${s.name}',
    };
    if (t == tag || existing.contains(t)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.t('Name is unchanged or already used'))),
      );
      return;
    }
    await _run('rename', tag, [t]);
  }

  /// SNAP-07: flatten a snapshot (external overlay chain or internal
  /// qcow2 table) into a standalone VM directory under the working
  /// dir — `quickemu --vm <conf> --snapshot export <tag> <dir>`.
  Future<void> _exportSnapshot(String tag) async {
    var linked = false;
    final name = await showValidatedTextDialog<VmNameError>(
      context: context,
      title: context.t('Export snapshot {0} as a new VM', args: [tag]),
      label: context.t('Virtual machine name'),
      confirmLabel: context.t('Export'),
      initialValue: '${widget.vm}-$tag',
      dirty: VmNameInput.dirty,
      message: (context, e) => context.vmNameError(e),
      description: StatefulBuilder(
        builder: (context, setD) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(
                'Creates an independent VM whose disk contains the snapshot '
                'state. The original machine and snapshot are not modified.',
              ),
            ),
            const SizedBox(height: 8),
            RadioGroup<bool>(
              groupValue: linked,
              onChanged: (v) => setD(() => linked = v ?? false),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RadioListTile<bool>(
                    dense: true,
                    title: Text(context.t('Full clone (independent)')),
                    subtitle: Text(
                      context.t(
                        'Copies all data — no dependency on the source',
                      ),
                    ),
                    value: false,
                  ),
                  RadioListTile<bool>(
                    dense: true,
                    title: Text(context.t('Linked clone (fast)')),
                    subtitle: Text(
                      context.t(
                        'Shares data with the snapshot file — only external snapshots',
                      ),
                    ),
                    value: true,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (name == null || name.isEmpty || !mounted) return;
    // Materialize next to the source VM's pool — with STO-04 pools a
    // pooled VM exports inside its own root, not the primary one.
    final confAbs = path.isAbsolute(widget.confPath)
        ? widget.confPath
        : path.join(ref.read(workingDirectoryProvider), widget.confPath);
    final dest = path.join(path.dirname(confAbs), name.trim());
    await _run('export', tag, [dest, if (linked) '--linked']);
  }

  /// SNAP-02: edit the stored description of a snapshot — external
  /// snapshots and vmstate entries carry it in the registry; the
  /// backend reports a clear error for the qcow2 internal table.
  Future<void> _editDesc(SnapshotEntry s) async {
    final tag = s.name ?? s.tag ?? '';
    if (tag.isEmpty) return;
    final text = await showPlainTextDialog(
      context,
      title: context.t('Snapshot description'),
      hint: context.t('What does this snapshot capture?'),
      initialValue: s.desc ?? '',
      maxLines: 3,
    );
    if (text == null || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      final r = await ref
          .read(activityProvider.notifier)
          .run(
            OperationKind.snapshot,
            widget.vm,
            (op) => runVmAction(_backend, 'snapshot-desc', [
              '--vm',
              widget.confPath,
              '--snapshot',
              'desc',
              tag,
              text,
            ]),
          );
      if (!mounted) return;
      showProcessOutputDialog(context, [r]);
      await _load();
    } catch (error) {
      if (mounted) {
        setState(() => _error = presentedFailureMessage(context, error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// SNAP-04: delete a snapshot and its descendants — children go
  /// first (deepest last) so no node is removed under its child.
  Future<void> _deleteBranch(int idx, int descendants) async {
    final root = _tree[idx];
    final confirmed = await showConfirmDialog(
      context,
      title: context.t(
        'Delete branch at {0}?',
        args: [root.name ?? root.tag ?? '?'],
      ),
      message: context.t(
        'Removes this snapshot and {0} descendant(s). This cannot be undone.',
        args: ['$descendants'],
      ),
      confirmLabel: context.t('Delete'),
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    // Deepest-first so children never outlive their parent.
    final victims = _tree.sublist(idx, idx + descendants + 1)
      ..sort((a, b) => (b.depth ?? 0).compareTo(a.depth ?? 0));
    for (final s in victims) {
      final tag = s.name ?? s.tag;
      if (tag != null) await _run('delete', tag);
      if (!mounted) return;
    }
  }

  Future<void> _confirmAndRun(
    String action,
    String tag, {
    bool hasMemory = false,
  }) async {
    // Applying a snapshot replaces the current disk state and deleting
    // removes it permanently — both need an explicit confirmation.
    if (action == 'apply' || action == 'delete') {
      final isDelete = action == 'delete';
      final confirmed = await showConfirmDialog(
        context,
        title: isDelete
            ? context.t('Delete snapshot {0}', args: [tag])
            : context.t('Apply snapshot {0}', args: [tag]),
        message: isDelete
            ? context.t(
                'The snapshot {0} of {1} will be permanently deleted. This cannot be undone.',
                args: [tag, widget.vm],
              )
            // SNAP-03: applying a RAM snapshot resumes straight
            // into the captured state; a disk-only one does not.
            : hasMemory
            ? context.t(
                'The current state of {0} will be replaced by the snapshot {1}, resuming with its saved RAM. This cannot be undone.',
                args: [widget.vm, tag],
              )
            : context.t(
                'The current disk state of {0} will be replaced by the snapshot {1}. This cannot be undone.',
                args: [widget.vm, tag],
              ),
        confirmLabel: isDelete ? context.t('Delete') : context.t('Apply'),
        destructive: true,
      );
      if (!confirmed) return;
    }
    await _run(action, tag);
  }
}
