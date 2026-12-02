// ignore_for_file: invalid_use_of_protected_member
part of 'vm_snapshots_view.dart';

extension on _VmSnapshotsViewState {
  /// Snapshot tree block — parent/child relations as indented
  /// monospace rows, only when the backend reported a tree.
  Widget _treeSection() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.t('Snapshot tree'),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          for (var i = 0; i < _tree.length; i++)
            Builder(
              builder: (context) {
                final node = _tree[i];
                final depth = node.depth?.toInt() ?? 0;
                // SNAP-04: descendants = following nodes with greater
                // depth until one at same-or-shallower level ends it.
                var descendants = 0;
                for (var j = i + 1; j < _tree.length; j++) {
                  if ((_tree[j].depth?.toInt() ?? 0) <= depth) break;
                  descendants++;
                }
                return Padding(
                  padding: EdgeInsets.only(left: 12.0 * depth, top: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          "${depth > 0 ? '└─ ' : ''}${node.name ?? node.tag ?? node.raw}",
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                          ),
                        ),
                      ),
                      if (descendants > 0)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: context.t(
                            'Delete branch ({0} snapshots)',
                            args: ['${descendants + 1}'],
                          ),
                          icon: Icon(
                            Icons.delete_sweep_outlined,
                            size: 16,
                            color: Theme.of(context).colorScheme.error,
                            semanticLabel: context.t(
                              'Delete branch ({0} snapshots)',
                              args: ['${descendants + 1}'],
                            ),
                          ),
                          onPressed: () => _deleteBranch(i, descendants),
                        ),
                    ],
                  ),
                );
              },
            ),
          const Divider(),
        ],
      ),
    );
  }

  /// The "New snapshot" section — tag field, memory/quiesce options
  /// and the create button with its disabled reason (QGUI-UX-002).
  List<Widget> _createSection(String tag) {
    return [
      Text(
        context.t('New snapshot'),
        style: Theme.of(context).textTheme.titleSmall,
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: TextField(
          controller: _tagController,
          decoration: InputDecoration(
            labelText: context.t('Snapshot tag'),
            // Floating label keeps the hint visible at rest — a
            // resting label sits where the hint would render.
            floatingLabelBehavior: FloatingLabelBehavior.always,
            // A date-suffixed suggestion tags are searchable and
            // sortable (VISTA-036) — e.g. before-upgrade-2026-11-03.
            hintText: context.t(
              'e.g. before-upgrade-{0}',
              args: [
                VmSnapshotsView._today().toIso8601String().substring(0, 10),
              ],
            ),
          ),
          onChanged: (_) => setState(() {}),
        ),
      ),
      Row(
        children: [
          Expanded(
            child: DenseCheckboxTile(
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(context.t('Include memory')),
              subtitle: Text(context.t('Captures the running state')),
              value: _withMemory,
              onChanged: (v) => setState(() => _withMemory = v ?? false),
            ),
          ),
          Expanded(
            // Quiesce explained inline rather than left ambiguous
            // (QGUI-SNAP-004): the dependency on Include memory and
            // the guest-agent requirement are visible text.
            child: DenseCheckboxTile(
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(context.t('Quiesce filesystem')),
              subtitle: Text(
                _withMemory
                    ? context.t(
                        'Pauses guest writes for a consistent snapshot (needs qemu-guest-agent)',
                      )
                    : context.t('Enable Include memory first'),
              ),
              value: _quiesce,
              onChanged: _withMemory
                  ? (v) => setState(() => _quiesce = v ?? false)
                  : null,
            ),
          ),
        ],
      ),
      if (_withMemory)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            // SNAP-03: size estimate uses the configured ram= value —
            // honest approximation, not a probe of live usage.
            context.t(
              'A memory snapshot also stores the guest RAM (≈{0} for '
              'this machine) on top of the disk state, and restores to '
              'a running VM.',
              args: [
                ref.read(vmConfigStoreProvider).read(widget.confPath, 'ram') ??
                    context.t('the configured RAM'),
              ],
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      TextField(
        controller: _descController,
        decoration: InputDecoration(
          labelText: context.t('Description'),
          isDense: true,
          helperText: context.t('Stored with external and memory snapshots'),
        ),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: tag.isEmpty
              ? DisabledReason(
                  reason: context.t('Enter a snapshot tag first'),
                  child: FilledButton.icon(
                    icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                    onPressed: null,
                    label: Text(context.t('Create snapshot')),
                  ),
                )
              : FilledButton.icon(
                  icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                  onPressed: _busy
                      ? null
                      : () => _run('create', tag, _createExtra),
                  label: Text(context.t('Create snapshot')),
                ),
        ),
      ),
    ];
  }

  /// "Existing snapshots" header — total memory-state size, refresh
  /// and the More menu with the uncommon global actions (SNAP-002/003).
  Widget _existingHeader(int totalStateSize) {
    return Row(
      children: [
        Expanded(
          child: Text(
            totalStateSize > 0
                ? '${context.t('Existing snapshots')} · ${formatBytes(totalStateSize)}'
                : context.t('Existing snapshots'),
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        LabeledIconButton(
          icon: Icons.refresh,
          label: context.t('Refresh'),
          onPressed: _busy ? null : _load,
        ),
        PopupMenuButton<String>(
          tooltip: context.t('More snapshot actions'),
          icon: const Icon(Icons.more_vert),
          enabled: !_busy,
          onSelected: (v) => switch (v) {
            'info' => _run('info'),
            'verify' => _verify(),
            'policy-edit' => _editPolicy(),
            'policy-status' => _policy('status'),
            'policy-run' => _policy('run'),
            _ => null,
          },
          itemBuilder: (context) => [
            denseMenuItem(
              context,
              value: 'policy-edit',
              icon: Icons.edit_calendar_outlined,
              label: context.t('Configure snapshot policy…'),
            ),
            denseMenuItem(
              context,
              value: 'info',
              icon: Icons.info_outline,
              label: context.t('Snapshot backend info'),
            ),
            denseMenuItem(
              context,
              value: 'verify',
              icon: Icons.verified_outlined,
              label: context.t('Verify all snapshots'),
            ),
            denseMenuItem(
              context,
              value: 'policy-status',
              icon: Icons.policy_outlined,
              label: context.t('Snapshot policy status'),
            ),
            denseMenuItem(
              context,
              value: 'policy-run',
              icon: Icons.playlist_play,
              label: context.t('Run retention policy now'),
            ),
          ],
        ),
      ],
    );
  }

  /// Snapshot list states — loading, empty (with explanation) and the
  /// per-snapshot cards carrying their own actions (QGUI-SNAP-001).
  /// Snapshot cards (or the loading/empty placeholder) as plain list
  /// children — the view's single ListView owns the scrolling so the
  /// fixed sections above can never squeeze this block into an
  /// overflow at large text scales.
  List<Widget> _snapshotTiles(List<SnapshotEntry>? snapshots) {
    if (snapshots == null) {
      return const [
        Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (snapshots.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: Text(
              context.t(
                'No snapshots yet. Snapshots capture the disk state so you can roll back later.',
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ];
    }
    return [
      for (final s in snapshots)
        Card(
          child: ListTile(
            // SNAP-03: a snapshot with vm-state holds RAM too — show
            // a distinct icon so a disk-only snapshot is never
            // presented as if it captured running state.
            leading: Icon(
              (s.vmStateSize ?? 0) > 0 ? Icons.memory : Icons.history,
            ),
            title: Text('${s.name}'),
            subtitle: Text(
              [
                formatSnapshotDate(s.date),
                if ((s.vmStateSize ?? 0) > 0)
                  context.t(
                    'RAM state {0}',
                    args: [formatBytes(s.vmStateSize!.toInt())],
                  )
                else
                  context.t('Disk only'),
                if (s.desc != null && s.desc!.isNotEmpty) s.desc!,
              ].where((e) => e.isNotEmpty).join(' · '),
            ),
            trailing: _busy
                ? null
                : Wrap(
                    spacing: 4,
                    children: [
                      TextButton(
                        onPressed: () => _confirmAndRun(
                          'apply',
                          '${s.name}',
                          hasMemory: (s.vmStateSize ?? 0) > 0,
                        ),
                        child: Text(context.t('Apply')),
                      ),
                      LabeledIconButton(
                        icon: Icons.notes,
                        label: context.t('Edit description'),
                        onPressed: () => _editDesc(s),
                      ),
                      LabeledIconButton(
                        icon: Icons.ios_share,
                        label: context.t('Export as new VM'),
                        onPressed: () => _exportSnapshot('${s.name}'),
                      ),
                      LabeledIconButton(
                        icon: Icons.drive_file_rename_outline,
                        label: context.t('Rename snapshot'),
                        onPressed: () => _renameSnapshot('${s.name}'),
                      ),
                      IconButton(
                        tooltip: context.t('Delete snapshot'),
                        icon: Icon(
                          Icons.delete_outline,
                          color: Theme.of(context).colorScheme.error,
                          semanticLabel: context.t('Delete snapshot'),
                        ),
                        onPressed: () => _confirmAndRun('delete', '${s.name}'),
                      ),
                    ],
                  ),
          ),
        ),
    ];
  }
}
