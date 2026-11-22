// Structured provision editors (files/commands/users/sysctl) for the automation page.
// Same library (`part of` automation_page), extension on
// _AutomationPageState — split out of automation_form.dart.
// ignore_for_file: invalid_use_of_protected_member
part of 'automation_page.dart';

extension on _AutomationPageState {
  /// AUT-FILE-001: structured editor for `[[provision.files]]` —
  /// host→guest file staging. Rows edit in a small dialog; the list
  /// lands in the generated TOML verbatim.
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
                                    IconButton(
                                      icon: Icon(
                                        Icons.arrow_upward,
                                        size: 16,
                                        semanticLabel: context.t('Move up'),
                                      ),
                                      tooltip: context.t('Move up'),
                                      onPressed: i == 0
                                          ? null
                                          : () => setDlg(() {
                                              final f = items.removeAt(i);
                                              items.insert(i - 1, f);
                                            }),
                                    ),
                                    IconButton(
                                      icon: Icon(
                                        Icons.arrow_downward,
                                        size: 16,
                                        semanticLabel: context.t('Move down'),
                                      ),
                                      tooltip: context.t('Move down'),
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
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(context.t('Cancel')),
            ),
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
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.t('Cancel')),
          ),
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
    for (final c in [source, dest, mode, owner]) {
      c.dispose();
    }
    return result;
  }

  /// AUT-CMD-001: structured editor for `[[provision.commands]]` —
  /// named guest commands run over SSH after provisioning.
  Future<void> _editCommands() async {
    final items = List<ProvisionCommand>.of(_commands);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(context.t('Provisioning commands')),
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
                              'No commands — provisioning stops at packages/services/files',
                            ),
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                        )
                      : ListView(
                          children: [
                            for (var i = 0; i < items.length; i++)
                              ListTile(
                                dense: true,
                                leading: const Icon(Icons.terminal, size: 18),
                                title: Text(items[i].name),
                                subtitle: Text(
                                  '${items[i].run}'
                                  '${items[i].asUser.isNotEmpty ? ' · as ${items[i].asUser}' : ''}'
                                  '${items[i].platforms.isNotEmpty ? ' · ${items[i].platforms.join(',')}' : ''}',
                                  style: const TextStyle(fontSize: 11),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_os case final OperatingSystem os
                                        when !platformsCompatible(
                                          os.code,
                                          items[i].platforms,
                                        ))
                                      Tooltip(
                                        message: context.t(
                                          'Guest families: {0} — not applicable to {1}',
                                          args: [
                                            items[i].platforms
                                                .map(
                                                  (p) => _platformLabel(
                                                    context,
                                                    p,
                                                  ),
                                                )
                                                .join(', '),
                                            os.name,
                                          ],
                                        ),
                                        child: Icon(
                                          Icons.warning_amber,
                                          size: 16,
                                          color: Theme.of(ctx)
                                              .colorScheme
                                              .error,
                                        ),
                                      ),
                                    IconButton(
                                      icon: Icon(
                                        Icons.edit,
                                        size: 16,
                                        semanticLabel: context.t('Edit'),
                                      ),
                                      onPressed: () async {
                                        final c = await _commandDialog(
                                          items[i],
                                        );
                                        if (c != null) {
                                          setDlg(() => items[i] = c);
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
                    label: Text(context.t('Add command')),
                    onPressed: () async {
                      final c = await _commandDialog(null);
                      if (c != null) setDlg(() => items.add(c));
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(context.t('Cancel')),
            ),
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
        _commands
          ..clear()
          ..addAll(items);
      });
    }
  }

  /// AUT-CMD-003: same risky-pattern scan the TOML editor applies —
  /// warns while typing, never blocks (the engine still runs the
  /// command verbatim).
  static const _riskyCommandPatterns = [
    'rm -rf',
    'mkfs',
    'dd if=',
    '> /dev/',
    '| sh',
    '| bash',
    'sudo ',
  ];

  Future<ProvisionCommand?> _commandDialog(ProvisionCommand? existing) async {
    final name = TextEditingController(text: existing?.name ?? '');
    final run = TextEditingController(text: existing?.run ?? '');
    final asUser = TextEditingController(text: existing?.asUser ?? '');
    var reboot = existing?.reboot ?? false;
    final platforms = {...?existing?.platforms};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final risky = [
            for (final p in _riskyCommandPatterns)
              if (run.text.contains(p)) p,
          ];
          return AlertDialog(
            title: Text(context.t('Provisioning command')),
            content: SizedBox(
              width: 520,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _dlgField(name, context.t('Name (event/log identity)')),
                  _dlgField(
                    run,
                    context.t('Command (runs in the guest)'),
                    maxLines: 3,
                    onChanged: (_) => setDlg(() {}),
                  ),
                  if (risky.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Icon(
                            Icons.warning_amber,
                            size: 14,
                            color: Theme.of(ctx).colorScheme.error,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              context.t(
                                'Risky pattern(s): {0}',
                                args: [risky.join(', ')],
                              ),
                              style: Theme.of(ctx).textTheme.bodySmall
                                  ?.copyWith(
                                    color: Theme.of(ctx).colorScheme.error,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  _dlgField(
                    asUser,
                    context.t('Run as (account name — empty = SSH user)'),
                  ),
                  // Guest families — the engine's platforms[] gate,
                  // picked from the catalogue family tags. Empty
                  // runs on every guest.
                  Text(
                    context.t('Guest families (empty = all)'),
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final pl in guestPlatformIds)
                        FilterChip(
                          label: Text(_platformLabel(ctx, pl)),
                          selected: platforms.contains(pl),
                          visualDensity: VisualDensity.compact,
                          onSelected: (v) => setDlg(
                            () => v ? platforms.add(pl) : platforms.remove(pl),
                          ),
                        ),
                    ],
                  ),
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(context.t('Reboot after this command')),
                    subtitle: Text(
                      context.t(
                        'Kernel/init changes — the engine reboots the '
                        'guest and re-dials SSH before continuing',
                      ),
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                    value: reboot,
                    onChanged: (v) => setDlg(() => reboot = v ?? false),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(context.t('Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(context.t('Save')),
              ),
            ],
          );
        },
      ),
    );
    final result =
        ok == true && name.text.trim().isNotEmpty && run.text.trim().isNotEmpty
        ? ProvisionCommand(
            name: name.text.trim(),
            run: run.text.trim(),
            asUser: asUser.text.trim(),
            reboot: reboot,
            platforms: platforms.toList(),
          )
        : null;
    for (final c in [name, run, asUser]) {
      c.dispose();
    }
    return result;
  }

  /// Structured editor for `[[provision.users]]` — extra guest
  /// accounts with optional groups/shell/sudoers and one
  /// authorized_keys line each.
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
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(context.t('Cancel')),
            ),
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
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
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
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(context.t('Cancel')),
            ),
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
    for (final c in [name, shell, groups, key]) {
      c.dispose();
    }
    return result;
  }

  /// Structured editor for `[provision.sysctl]` — key=value rows
  /// persisted to /etc/sysctl.d/99-quickprovision.conf.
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
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(context.t('Cancel')),
            ),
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
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(context.t('Cancel')),
            ),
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
    for (final c in [k, v]) {
      c.dispose();
    }
    return result;
  }
}
