// ignore_for_file: invalid_use_of_protected_member
part of 'automation_page.dart';

extension on _AutomationPageState {
  Future<void> _editUsers() async {
    final items = List<ProvisionUser>.of(_users);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(context.t('Extra guest users')),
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
                              'No extra users — only the identity '
                              'account above is created',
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
                                  Icons.person_outline,
                                  size: 18,
                                ),
                                title: Text(items[i].name),
                                subtitle: Text(
                                  [
                                    if (items[i].shell.isNotEmpty)
                                      items[i].shell,
                                    if (items[i].groups.isNotEmpty)
                                      items[i].groups.join(','),
                                    if (items[i].sudo) 'sudo',
                                    if (items[i].key.isNotEmpty)
                                      context.t('ssh key'),
                                  ].join(' · '),
                                  style: const TextStyle(fontSize: 11),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: Icon(
                                        Icons.edit,
                                        size: 16,
                                        semanticLabel: context.t('Edit'),
                                      ),
                                      onPressed: () async {
                                        final u = await _userDialog(items[i]);
                                        if (u != null) {
                                          setDlg(() => items[i] = u);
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
                    label: Text(context.t('Add user')),
                    onPressed: () async {
                      final u = await _userDialog(null);
                      if (u != null) setDlg(() => items.add(u));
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
        _users
          ..clear()
          ..addAll(items);
      });
    }
  }

  Future<ProvisionUser?> _userDialog(ProvisionUser? existing) async {
    final name = TextEditingController(text: existing?.name ?? '');
    final shell = TextEditingController(text: existing?.shell ?? '');
    final groups = TextEditingController(
      text: existing?.groups.join(', ') ?? '',
    );
    final key = TextEditingController(text: existing?.key ?? '');
    var sudo = existing?.sudo ?? false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(context.t('Guest user')),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _dlgField(name, context.t('Username (POSIX account name)')),
                _dlgField(
                  shell,
                  context.t('Shell (absolute path, empty = default)'),
                ),
                _dlgField(
                  groups,
                  context.t('Supplementary groups (comma separated)'),
                ),
                _dlgField(
                  key,
                  context.t('SSH authorized key (ssh-ed25519 AAAA…)'),
                ),
                DenseCheckboxTile(
                  title: Text(context.t('Passwordless sudo')),
                  subtitle: Text(
                    context.t('Adds a sudoers.d NOPASSWD entry'),
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  value: sudo,
                  onChanged: (v) => setDlg(() => sudo = v ?? false),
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
      ),
    );
    final uname = name.text.trim();
    final result = ok == true && uname.isNotEmpty
        ? ProvisionUser(
            name: uname,
            shell: shell.text.trim(),
            groups: [
              for (final g in groups.text.split(','))
                if (g.trim().isNotEmpty) g.trim(),
            ],
            sudo: sudo,
            key: key.text.trim(),
          )
        : null;
    // showDialog's pop future resolves before the exit animation
    // unmounts the fields — dispose on the next frame so the teardown
    // rebuild never reads a dead controller.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in [name, shell, groups, key]) {
        c.dispose();
      }
    });
    return result;
  }

  /// Structured editor for `[provision.sysctl]` — key=value rows
  /// persisted to /etc/sysctl.d/99-quickprovision.conf.
}
