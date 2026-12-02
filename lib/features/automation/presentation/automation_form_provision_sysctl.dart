// ignore_for_file: invalid_use_of_protected_member
part of 'automation_page.dart';

extension on _AutomationPageState {
  Future<void> _editSysctl() async {
    final items = Map<String, String>.of(_sysctl);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(context.t('Kernel parameters (sysctl)')),
          content: SizedBox(
            width: 580,
            height: 420,
            child: Column(
              children: [
                Expanded(
                  child: items.isEmpty
                      ? Center(
                          child: Text(
                            context.t(
                              'No parameters — the guest keeps the '
                              'image defaults',
                            ),
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                        )
                      : ListView(
                          children: [
                            for (final k in items.keys.toList())
                              ListTile(
                                dense: true,
                                leading: const Icon(Icons.tune, size: 18),
                                title: Text(
                                  k,
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 12,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  items[k]!,
                                  style: const TextStyle(fontSize: 11),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: IconButton(
                                  icon: Icon(
                                    Icons.delete_outline,
                                    size: 16,
                                    semanticLabel: context.t('Delete'),
                                  ),
                                  onPressed: () =>
                                      setDlg(() => items.remove(k)),
                                ),
                              ),
                          ],
                        ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    icon: const Icon(Icons.add, size: 16),
                    label: Text(context.t('Add parameter')),
                    onPressed: () async {
                      final e = await _sysctlDialog();
                      if (e != null) setDlg(() => items[e.$1] = e.$2);
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            const DialogCancelButton(result: false),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(context.t('Done')),
            ),
          ],
        ),
      ),
    );
    if (saved == true && mounted) {
      setState(() {
        _sysctl
          ..clear()
          ..addAll(items);
      });
    }
  }

  Future<(String, String)?> _sysctlDialog() async {
    final k = TextEditingController();
    final v = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(context.t('Sysctl parameter')),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _dlgField(
                  k,
                  context.t('Key (e.g. fs.inotify.max_user_watches)'),
                  onChanged: (_) => setDlg(() {}),
                ),
                _dlgField(v, context.t('Value')),
              ],
            ),
          ),
          actions: [
            const DialogCancelButton(result: false),
            FilledButton(
              onPressed:
                  RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_.\-]*$')
                      .hasMatch(k.text.trim())
                  ? () => Navigator.of(ctx).pop(true)
                  : null,
              child: Text(context.t('Save')),
            ),
          ],
        ),
      ),
    );
    final result = ok == true ? (k.text.trim(), v.text.trim()) : null;
    // showDialog's pop future resolves before the exit animation
    // unmounts the fields — dispose on the next frame so the teardown
    // rebuild never reads a dead controller.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in [k, v]) {
        c.dispose();
      }
    });
    return result;
  }
}
