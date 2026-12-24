part of 'manager.dart';

/// Dialog listing the backend trash (`--trash-list`) with per-VM
/// restore via `--trash-restore`.
class _TrashDialog extends StatefulWidget {
  const _TrashDialog({required this.backend, required this.onRestored});
  final VirtualizationBackend backend;
  final VoidCallback onRestored;

  @override
  State<_TrashDialog> createState() => _TrashDialogState();
}

class _TrashDialogState extends State<_TrashDialog> {
  List<TrashEntry> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await widget.backend.listTrash();
      if (mounted) {
        setState(() {
          _items = items;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = presentedFailureMessage(context, e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _restore(String vm) async {
    try {
      await widget.backend.restoreFromTrash(vm);
      widget.onRestored();
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = presentedFailureMessage(context, e));
    }
  }

  Future<void> _emptyTrash() async {
    final confirmed = await showConfirmDialog(
      context,
      title: context.t('Empty trash?'),
      message: context.t(
        'All machines in the trash will be deleted permanently. This cannot be undone.',
      ),
      confirmLabel: context.t('Empty trash'),
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    try {
      await widget.backend.emptyTrash();
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = presentedFailureMessage(context, e));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.t('Trash')),
    content: SizedBox(
      width: 420,
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Text('${context.t('Error')}: $_error')
          : _items.isEmpty
          ? Text(context.t('The trash is empty.'))
          : ListView(
              shrinkWrap: true,
              children: [
                for (final item in _items)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.restore),
                    title: Text(item.name ?? item.vm ?? '?'),
                    subtitle: item.deletedAt != null
                        ? Text(
                            DateTime.tryParse('${item.deletedAt}') != null
                                ? formatOperationAbsolute(
                                    context,
                                    DateTime.parse('${item.deletedAt}'),
                                  )
                                : '${item.deletedAt}',
                          )
                        : null,
                    trailing: TextButton(
                      onPressed: () => _restore('${item.name ?? item.vm}'),
                      child: Text(context.t('Restore')),
                    ),
                  ),
              ],
            ),
    ),
    actions: [
      if (_items.isNotEmpty)
        TextButton.icon(
          onPressed: _emptyTrash,
          icon: const Icon(Icons.delete_forever),
          label: Text(context.t('Empty trash')),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.t('Close')),
      ),
    ],
  );
}

/// Verified-archive backups for a VM (`--backup-list` / `--backup` /
/// `--backup-restore` / `--backup-prune`).
class _BackupsDialog extends StatefulWidget {
  const _BackupsDialog({
    required this.backend,
    required this.vm,
    required this.confPath,
    required this.onChanged,
  });
  final VirtualizationBackend backend;
  final String vm;
  final String confPath;
  final VoidCallback onChanged;

  @override
  State<_BackupsDialog> createState() => _BackupsDialogState();
}

class _BackupsDialogState extends State<_BackupsDialog> {
  List<BackupEntry> _items = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  /// Name-keyed backend calls append `.conf` — pass the pool-resolved
  /// conf stem so pooled VMs resolve outside the primary dir (STO-04).
  String get _target => path.withoutExtension(widget.confPath);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await widget.backend.listBackups(_target);
      if (mounted) {
        setState(() {
          _items = items;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = presentedFailureMessage(context, e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      widget.onChanged();
    } catch (e) {
      if (mounted) _error = presentedFailureMessage(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.t('Backups for {0}', args: [widget.vm])),
    content: SizedBox(
      width: 460,
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_error != null) Text('${context.t('Error')}: $_error'),
                if (_items.isEmpty)
                  Text(context.t('No backups for this machine.'))
                else
                  ListView(
                    shrinkWrap: true,
                    children: [
                      for (final b in _items)
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.archive),
                          title: Text(
                            b.file ?? b.name ?? '?',
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                            ),
                          ),
                          subtitle: b.size != null ? Text('${b.size}') : null,
                          trailing: Wrap(
                            spacing: 4,
                            children: [
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _run(
                                        () => widget.backend.verifyBackup(
                                          _target,
                                          '${b.file ?? b.name}',
                                        ),
                                      ),
                                child: Text(context.t('Verify')),
                              ),
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _run(
                                        () => widget.backend.restoreBackup(
                                          _target,
                                          '${b.file ?? b.name}',
                                        ),
                                      ),
                                child: Text(context.t('Restore')),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
              ],
            ),
    ),
    actions: [
      TextButton.icon(
        onPressed: _busy
            ? null
            : () => _run(() => widget.backend.createBackup(_target)),
        icon: const Icon(Icons.add),
        label: Text(context.t('Create backup')),
      ),
      TextButton.icon(
        onPressed: _busy
            ? null
            : () => _run(() => widget.backend.pruneBackups(_target)),
        icon: const Icon(Icons.delete_sweep),
        label: Text(context.t('Prune old')),
      ),
      PopupMenuButton<String>(
        enabled: !_busy,
        icon: const Icon(Icons.more_vert),
        tooltip: context.t('Incremental backups'),
        onSelected: (verb) => _run(() async {
          final r = await runVmActionOrLegacy(widget.backend, verb, [
            '--vm',
            widget.confPath,
            '--$verb',
          ]);
          if (!context.mounted) return;
          showProcessOutputDialog(context, [r]);
        }),
        itemBuilder: (context) => [
          PopupMenuItem(
            value: 'backup-incr',
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.add_task),
              title: Text(context.t('Create incremental')),
              subtitle: Text(context.t('Requires a running VM')),
            ),
          ),
          PopupMenuItem(
            value: 'backup-incr-list',
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.list_alt),
              title: Text(context.t('List increments')),
            ),
          ),
        ],
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.t('Close')),
      ),
    ],
  );
}
