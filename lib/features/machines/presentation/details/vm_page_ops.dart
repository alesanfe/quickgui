// Backend op-registry and activity sections of the VM page. Same
// library, extension on _VmPageState; the split is mechanical.
// ignore_for_file: invalid_use_of_protected_member
part of 'vm_page.dart';

extension on _VmPageState {
  /// Backend async-operation registry for this VM (`--op-list`) —
  /// distinct from local Activity: these ops live in quickemu itself
  /// and can still be running after the app restarted.
  Widget _buildOps() {
    final allowedOps = _status.allowedOps.map((e) => '$e').toSet();
    final monitorReady = allowedOps.contains('monitor-cmd');
    if (_ops.isEmpty && _events.isEmpty && !monitorReady) {
      return Center(
        child: Text(context.t('No backend operations for this machine.')),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (monitorReady) ...[
          _MonitorConsole(vmName: widget.vmName),
          const Divider(),
        ],
        if (_events.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              context.t('Events'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          for (final e in _events.reversed.take(10))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                '${e.seq} · ${e.type ?? e.event ?? e.raw}',
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
          const Divider(),
        ],
        for (final op in _ops)
          Card(
            child: ListTile(
              leading: Icon(switch (op.state) {
                'completed' || 'succeeded' => Icons.check_circle,
                'failed' => Icons.error_outline,
                'cancelled' => Icons.cancel_outlined,
                _ => Icons.autorenew,
              }),
              title: Text('${op.type ?? op.operationId}'),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${op.state} · ${op.operationId}'),
                  if (op.progress is num && op.progress != 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: LinearProgressIndicator(
                        value: ((op.progress ?? 0) / 100).clamp(0.0, 1.0),
                      ),
                    ),
                ],
              ),
              trailing: op.state == 'running' || op.state == 'queued'
                  ? IconButton(
                      tooltip: context.t('Cancel operation'),
                      icon: labeledIcon(
                        const Icon(Icons.stop_circle_outlined),
                        context.t('Cancel operation'),
                      ),
                      onPressed: () => _cancelOp('${op.operationId}'),
                    )
                  : null,
            ),
          ),
      ],
    );
  }

  Future<void> _cancelOp(String operationId) async {
    try {
      await ref
          .read(backendProvider)
          .cancelOperation(widget.vmName, operationId);
      await _refresh();
    } catch (error) {
      if (mounted) {
        showAppFailureSnackBar(context, error);
      }
    }
  }

  Widget _buildActivity() {
    final ops = ref.watch(activityForProvider(widget.vmName));
    if (ops.isEmpty) {
      return Center(
        child: Text(context.t('No activity recorded for this machine.')),
      );
    }
    final filtered = ops
        .where(
          (entry) => '${entry.kind.name} ${entry.message} ${entry.status.name}'
              .toLowerCase()
              .contains(_logFilter.toLowerCase()),
        )
        .toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    labelText: context.t('Search logs'),
                  ),
                  onChanged: (value) => setState(() => _logFilter = value),
                ),
              ),
              IconButton(
                tooltip: context.t('Copy report'),
                icon: labeledIcon(
                  const Icon(Icons.copy),
                  context.t('Copy report'),
                ),
                onPressed: () => Clipboard.setData(
                  ClipboardData(
                    text: filtered
                        .map(
                          (entry) =>
                              '${entry.completedAt.toIso8601String()} ${entry.kind.name} ${entry.status.name}\n${entry.message}',
                        )
                        .join('\n\n'),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(8),
            itemCount: filtered.length,
            itemBuilder: (context, i) => HistoryEntryTile(entry: filtered[i]),
          ),
        ),
      ],
    );
  }
}
