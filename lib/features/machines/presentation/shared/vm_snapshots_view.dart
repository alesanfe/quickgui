import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';
import 'package:quickgui/features/machines/application/structured_action.dart';
import 'package:quickgui/features/machines/domain/forms/vm_inputs.dart';
import 'package:quickgui/shared/dialogs/validated_text_dialog.dart';
import 'package:quickgui/features/machines/providers/tracked_backend_provider.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/widgets/bytes_formatter.dart';
import 'package:quickgui/shared/widgets/disabled_reason.dart';
import 'package:quickgui/shared/widgets/scroll_dialog.dart';
import 'package:quickgui/features/machines/presentation/shared/process_output_dialog.dart';
import 'package:quickgui/features/machines/presentation/shared/vm_input_messages.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:path/path.dart' as path;

/// 'YYYY-MM-DD HH:MM' from the contract's unix timestamp; '' when
/// the backend did not provide one.
String formatSnapshotDate(dynamic date) {
  if (date is! num) return '';
  final dt = DateTime.fromMillisecondsSinceEpoch((date * 1000).round())
      .toLocal();
  final s = dt.toString();
  return s.length >= 16 ? s.substring(0, 16) : s;
}

/// Snapshot management panel: lists existing snapshots with date and
/// on-disk size, and exposes create/apply/delete/info. Used as a tab in
/// the VM page and wrapped in a dialog by [showSnapshotsDialog].
class VmSnapshotsView extends ConsumerStatefulWidget {
  const VmSnapshotsView({required this.vm, required this.confPath, super.key});

  /// Test seam: golden/capture runs pin this so the date-suffixed tag
  /// hint does not drift with the wall clock. Null → DateTime.now().
  @visibleForTesting
  static DateTime Function()? todayOverride;

  static DateTime _today() => todayOverride?.call() ?? DateTime.now();

  final String vm;
  final String confPath;

  @override
  ConsumerState<VmSnapshotsView> createState() => _VmSnapshotsViewState();
}

class _VmSnapshotsViewState extends ConsumerState<VmSnapshotsView> {
  VirtualizationBackend get _backend => ref.read(trackedBackendProvider);
  List<SnapshotEntry>? _snapshots;
  List<SnapshotEntry> _tree = const [];
  Object? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final snapshots = await _backend.listSnapshots(widget.confPath);
      final tree = await _backend.snapshotTree(widget.confPath);
      if (!mounted) return;
      setState(() {
        _snapshots = snapshots;
        _tree = tree;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  final _tagController = TextEditingController();
  final _descController = TextEditingController();
  bool _withMemory = false;
  bool _quiesce = false;

  @override
  void dispose() {
    _tagController.dispose();
    _descController.dispose();
    super.dispose();
  }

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
      if (mounted) setState(() => _error = error);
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
                        child: CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(_periodLabel(context, p)),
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
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.t('Cancel')),
            ),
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
    store.write(widget.confPath, 'snapshot_auto', saved);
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

  /// Cadence key → localized label. Literal `context.t()` arms keep
  /// the msgids visible to the i18n extractor.
  static String _periodLabel(BuildContext context, String key) => switch (key) {
    'hourly' => context.t('Hourly'),
    'daily' => context.t('Daily'),
    'weekly' => context.t('Weekly'),
    _ => key,
  };

  /// `--snapshot-policy <verb>` — retention engine status / manual
  /// run. `units` would install systemd timers, so it stays out.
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
      if (mounted) setState(() => _error = error);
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
    final existing = {for (final s in _snapshots ?? const []) '${s.name}'};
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
    final ctrl = TextEditingController(text: s.desc ?? '');
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.t('Snapshot description')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          decoration: InputDecoration(
            hintText: context.t('What does this snapshot capture?'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.t('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, ctrl.text.trim()),
            child: Text(context.t('Save')),
          ),
        ],
      ),
    );
    ctrl.dispose();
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
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// SNAP-04: delete a snapshot and its descendants — children go
  /// first (deepest last) so no node is removed under its child.
  Future<void> _deleteBranch(int idx, int descendants) async {
    final root = _tree[idx];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          context.t(
            'Delete branch at {0}?',
            args: [root.name ?? root.tag ?? '?'],
          ),
        ),
        content: Text(
          context.t(
            'Removes this snapshot and {0} descendant(s). This cannot be undone.',
            args: ['$descendants'],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.t('Cancel')),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.t('Delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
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
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            isDelete
                ? context.t('Delete snapshot {0}', args: [tag])
                : context.t('Apply snapshot {0}', args: [tag]),
          ),
          content: Text(
            isDelete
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
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(context.t('Cancel')),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: () => Navigator.of(context).pop(true),
              child: isDelete
                  ? Text(context.t('Delete'))
                  : Text(context.t('Apply')),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    await _run(action, tag);
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Center(child: Text('${context.t('Error')}: $_error'));
    }
    final snapshots = _snapshots;
    final tag = _tagController.text.trim();
    // Total memory-state footprint across snapshots — snapshots with
    // live RAM images grow fast, so the sum belongs in the header,
    // not only per row.
    final totalStateSize = [
      for (final s in snapshots ?? const <SnapshotEntry>[])
        if (s.vmStateSize != null) s.vmStateSize!.toInt(),
    ].fold<int>(0, (a, b) => a + b);
    return Column(
      // mainAxisSize.min lets the dialog shrink to content when the
      // snapshot list is empty; when rows exist the Expanded below
      // still claims the bounded height.
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_tree.isNotEmpty) _treeSection(),
        // Global create section (QGUI-SNAP-001): the tag field and
        // its options belong to "create a new snapshot" — per-snapshot
        // actions live on each list card instead.
        ..._createSection(tag),
        // Global actions on the list header; uncommon ones live under
        // More so a single primary action stays obvious (SNAP-002/003).
        _existingHeader(totalStateSize),
        _snapshotList(snapshots),
      ],
    );
  }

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
            child: CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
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
            child: CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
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
        IconButton(
          tooltip: context.t('Refresh'),
          icon: Icon(Icons.refresh, semanticLabel: context.t('Refresh')),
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
            PopupMenuItem(
              value: 'policy-edit',
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.edit_calendar_outlined),
                title: Text(context.t('Configure snapshot policy…')),
                contentPadding: EdgeInsets.zero,
              ),
            ),
            PopupMenuItem(
              value: 'info',
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.info_outline),
                title: Text(context.t('Snapshot backend info')),
                contentPadding: EdgeInsets.zero,
              ),
            ),
            PopupMenuItem(
              value: 'verify',
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.verified_outlined),
                title: Text(context.t('Verify all snapshots')),
                contentPadding: EdgeInsets.zero,
              ),
            ),
            PopupMenuItem(
              value: 'policy-status',
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.policy_outlined),
                title: Text(context.t('Snapshot policy status')),
                contentPadding: EdgeInsets.zero,
              ),
            ),
            PopupMenuItem(
              value: 'policy-run',
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.playlist_play),
                title: Text(context.t('Run retention policy now')),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Snapshot list states — loading, empty (with explanation) and the
  /// per-snapshot cards carrying their own actions (QGUI-SNAP-001).
  Widget _snapshotList(List<SnapshotEntry>? snapshots) {
    if (snapshots == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (snapshots.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Text(
            context.t(
              'No snapshots yet. Snapshots capture the disk state so you can roll back later.',
            ),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return Expanded(
      child: ListView(
        children: [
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
                          IconButton(
                            tooltip: context.t('Edit description'),
                            icon: Icon(
                              Icons.notes,
                              semanticLabel: context.t('Edit description'),
                            ),
                            onPressed: () => _editDesc(s),
                          ),
                          IconButton(
                            tooltip: context.t('Export as new VM'),
                            icon: Icon(
                              Icons.ios_share,
                              semanticLabel: context.t('Export as new VM'),
                            ),
                            onPressed: () => _exportSnapshot('${s.name}'),
                          ),
                          IconButton(
                            tooltip: context.t('Rename snapshot'),
                            icon: Icon(
                              Icons.drive_file_rename_outline,
                              semanticLabel: context.t('Rename snapshot'),
                            ),
                            onPressed: () => _renameSnapshot('${s.name}'),
                          ),
                          IconButton(
                            tooltip: context.t('Delete snapshot'),
                            icon: Icon(
                              Icons.delete_outline,
                              color: Theme.of(context).colorScheme.error,
                              semanticLabel: context.t('Delete snapshot'),
                            ),
                            onPressed: () =>
                                _confirmAndRun('delete', '${s.name}'),
                          ),
                        ],
                      ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Legacy dialog wrapper used from the machine row menu — the shared
/// [QDialog] shell keeps header and Close always visible (QGUI-UX-003).
Future<void> showSnapshotsDialog(
  BuildContext context, {
  required String vm,
  required String confPath,
}) {
  return QDialog.show<void>(
    context,
    title: context.t('Snapshots {0}', args: [vm]),
    width: 720,
    // The view scrolls internally via its own Expanded ListView; bound
    // its height so the dialog shell stays stable.
    child: SizedBox(
      height: (MediaQuery.sizeOf(context).height * 0.6).clamp(260.0, 560.0),
      child: VmSnapshotsView(vm: vm, confPath: confPath),
    ),
    actions: [
      FilledButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.t('Close')),
      ),
    ],
  );
}
