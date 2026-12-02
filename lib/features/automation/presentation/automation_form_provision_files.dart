// ignore_for_file: invalid_use_of_protected_member
part of 'automation_page.dart';

extension on _AutomationPageState {
  Future<void> _editFiles() async {
    final items = List<ProvisionFile>.of(_files);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(context.t('Files to copy into the guest')),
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
                              'No files — the guest gets packages, '
                              'services and commands only',
                            ),
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                        )
                      : ListView(
                          children: [
                            for (var i = 0; i < items.length; i++)
                              ListTile(
                                dense: true,
                                leading: const Icon(
                                  Icons.insert_drive_file_outlined,
                                  size: 18,
                                ),
                                title: Text(
                                  items[i].destination.isEmpty
                                      ? '…'
                                      : items[i].destination,
                                ),
                                subtitle: Text(
                                  '${items[i].source}'
                                  '${items[i].mode.isNotEmpty ? ' · ${items[i].mode}' : ''}'
                                  '${items[i].owner.isNotEmpty ? ' · ${items[i].owner}' : ''}',
                                  style: const TextStyle(fontSize: 11),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    // AUT-FILE-002: reveal the host
                                    // source in the file manager —
                                    // catches wrong-path mistakes
                                    // before the run does.
                                    if (items[i].source.isNotEmpty)
                                      IconButton(
                                        icon: Icon(
                                          Icons.folder_open,
                                          size: 16,
                                          semanticLabel: context.t(
                                            'Reveal source',
                                          ),
                                        ),
                                        tooltip: context.t('Reveal source'),
                                        onPressed: () => runHost('xdg-open', [
                                          File(items[i].source).parent.path,
                                        ]),
                                      ),
                                    // AUT-FILE-001: explicit reorder —
                                    // upload order matters when files
                                    // overwrite each other.
                                    LabeledIconButton(
                                      icon: Icons.arrow_upward,
                                      label: context.t('Move up'),
                                      iconSize: 16,
                                      onPressed: i == 0
                                          ? null
                                          : () => setDlg(() {
                                              final f = items.removeAt(i);
                                              items.insert(i - 1, f);
                                            }),
                                    ),
                                    LabeledIconButton(
                                      icon: Icons.arrow_downward,
                                      label: context.t('Move down'),
                                      iconSize: 16,
                                      onPressed: i == items.length - 1
                                          ? null
                                          : () => setDlg(() {
                                              final f = items.removeAt(i);
                                              items.insert(i + 1, f);
                                            }),
                                    ),
                                    IconButton(
                                      icon: Icon(
                                        Icons.edit,
                                        size: 16,
                                        semanticLabel: context.t('Edit'),
                                      ),
                                      onPressed: () async {
                                        final f = await _fileDialog(items[i]);
                                        if (f != null) {
                                          setDlg(() => items[i] = f);
                                        }
                                      },
                                    ),
                                    IconButton(
                                      icon: Icon(
                                        Icons.delete_outline,
                                        size: 16,
                                        semanticLabel: context.t('Delete'),
                                      ),
                                      onPressed: () =>
                                          setDlg(() => items.removeAt(i)),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    icon: const Icon(Icons.add, size: 16),
                    label: Text(context.t('Add file')),
                    onPressed: () async {
                      final f = await _fileDialog(null);
                      if (f != null) setDlg(() => items.add(f));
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
        _files
          ..clear()
          ..addAll(items);
      });
      // AUT-FILE-002: warn early about sources that don't exist on
      // this host or destinations that aren't guest-absolute — the
      // engine would fail the run at provision time otherwise.
      final missing = [
        for (final f in items)
          if (!File(f.source).existsSync()) f.source,
      ];
      final badDest = [
        for (final f in items)
          if (!f.destination.startsWith('/')) f.destination,
      ];
      if (missing.isNotEmpty || badDest.isNotEmpty) {
        final parts = <String>[
          if (missing.isNotEmpty)
            context.t('missing host files: {0}', args: [missing.join(', ')]),
          if (badDest.isNotEmpty)
            context.t(
              'non-absolute guest paths: {0}',
              args: [badDest.join(', ')],
            ),
        ];
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(parts.join(' · '))));
      }
    }
  }

  Future<ProvisionFile?> _fileDialog(ProvisionFile? existing) async {
    final source = TextEditingController(text: existing?.source ?? '');
    final dest = TextEditingController(text: existing?.destination ?? '');
    final mode = TextEditingController(text: existing?.mode ?? '0644');
    final owner = TextEditingController(text: existing?.owner ?? 'root');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.t('Provision file')),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // AUT-FILE-002: native picker — a typo'd host path
              // surfaces in the dialog, not at provision time.
              PathPickerField(
                controller: source,
                label: context.t('Host path (source)'),
                isDirectory: false,
                allowEmpty: false,
              ),
              _dlgField(dest, context.t('Guest path (absolute)')),
              Row(
                children: [
                  Expanded(child: _dlgField(mode, context.t('Mode'))),
                  const SizedBox(width: 8),
                  Expanded(child: _dlgField(owner, context.t('Owner'))),
                ],
              ),
            ],
          ),
        ),
        actions: [
          const DialogCancelButton(result: false),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(context.t('Save')),
          ),
        ],
      ),
    );
    final result = ok == true && source.text.trim().isNotEmpty
        ? ProvisionFile(
            source: source.text.trim(),
            destination: dest.text.trim(),
            mode: mode.text.trim(),
            owner: owner.text.trim(),
          )
        : null;
    // showDialog's pop future resolves before the exit animation
    // unmounts the fields — dispose on the next frame so the teardown
    // rebuild never reads a dead controller.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in [source, dest, mode, owner]) {
        c.dispose();
      }
    });
    return result;
  }

  /// AUT-CMD-001: structured editor for `[[provision.commands]]` —
  /// named guest commands run over SSH after provisioning.
}
