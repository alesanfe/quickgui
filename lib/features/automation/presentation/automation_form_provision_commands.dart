// ignore_for_file: invalid_use_of_protected_member
part of 'automation_page.dart';

extension on _AutomationPageState {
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
                                                  (p) =>
                                                      platformLabel(context, p),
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
                          label: Text(platformLabel(ctx, pl)),
                          selected: platforms.contains(pl),
                          visualDensity: VisualDensity.compact,
                          onSelected: (v) => setDlg(
                            () => v ? platforms.add(pl) : platforms.remove(pl),
                          ),
                        ),
                    ],
                  ),
                  DenseCheckboxTile(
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
              const DialogCancelButton(result: false),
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
    // showDialog's pop future resolves before the exit animation
    // unmounts the fields — dispose on the next frame so the teardown
    // rebuild never reads a dead controller.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in [name, run, asUser]) {
        c.dispose();
      }
    });
    return result;
  }

  /// Structured editor for `[[provision.users]]` — extra guest
  /// accounts with optional groups/shell/sudoers and one
  /// authorized_keys line each.
}
