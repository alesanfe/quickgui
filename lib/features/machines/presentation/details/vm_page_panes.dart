// Overview and disk panes plus resize/export actions for the VM
// page. Same library, extension on _VmPageState.
part of 'vm_page.dart';

extension on _VmPageState {
  Widget _buildOverview() {
    final store = ref.read(vmConfigStoreProvider);
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        VmHealthCard(
          vm: widget.vmName,
          confPath: _confPath,
          state: _status.state ?? 'unknown',
        ),
        for (final key in _VmPageState._keys)
          Builder(
            builder: (context) {
              final value = store.read(_confPath, key);
              if (value == null || value.isEmpty) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 160,
                      child: Text(
                        key,
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ),
                    Expanded(child: SelectableText(value)),
                  ],
                ),
              );
            },
          ),
        // Backend-declared classification (quickget catalog_tags) —
        // translated chips, distinct from the raw conf dump above.
        Builder(
          builder: (context) {
            final sorted = parseCatalogTags(
              store.read(_confPath, 'catalog_tags'),
            ).toList()..sort();
            if (sorted.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${context.t('Catalog tags')}:',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                  for (final tag in sorted)
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(catalogTagLabel(context, tag)),
                    ),
                ],
              ),
            );
          },
        ),
        // Boot-test evidence (`quickget-vm vom-probe`) — self-hides
        // for machines that were never probed.
        VomProbeTile(vmDir: _vmDirPath()),
      ],
    );
  }

  /// Absolute payload dir `<confDir>/<vmName>` — mirrors the manager's
  /// `_vmDir`, resolving the transitional relative conf path against
  /// the working directory.
  String _vmDirPath() {
    final confDir = p.isAbsolute(_confPath)
        ? p.dirname(_confPath)
        : p.join(ref.read(workingDirectoryProvider), p.dirname(_confPath));
    return p.join(confDir, widget.vmName);
  }

  Widget _buildDisks() {
    final store = ref.read(vmConfigStoreProvider);
    final disk = store.read(_confPath, 'disk_img');
    final file = disk == null || disk.isEmpty ? null : File(disk);
    final stopped = _status.state == 'stopped';
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          context.t('Storage'),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: const Icon(Icons.storage),
            title: Text(disk ?? context.t('No disk configured')),
            subtitle: Text(
              file != null && file.existsSync()
                  ? context.t(
                      'Image file size: {0}. Virtual capacity is configured separately.',
                      args: [formatBytes(file.lengthSync())],
                    )
                  : context.t(
                      'The disk has not been created yet or is unavailable.',
                    ),
            ),
          ),
        ),
        for (final key in ['iso', 'fixed_iso', 'img', 'floppy'])
          if (store.read(_confPath, key) case final value?)
            InfoTile(key, value, icon: Icons.album_outlined),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: stopped && !_busy ? _resize : null,
              icon: const Icon(Icons.expand),
              label: Text(context.t('Expand disk')),
            ),
            OutlinedButton.icon(
              onPressed: stopped && !_busy
                  ? () => _run(['--disk-compact'], confirm: true)
                  : null,
              icon: const Icon(Icons.compress),
              label: Text(context.t('Compact disk')),
            ),
            // STO-13: integrity check / repair (qemu-img check [-r all]).
            OutlinedButton.icon(
              onPressed: stopped && !_busy
                  ? () => _run(['--disk-check'])
                  : null,
              icon: const Icon(Icons.verified_outlined),
              label: Text(context.t('Check disk')),
            ),
            OutlinedButton.icon(
              onPressed: stopped && !_busy
                  ? () => _run(['--disk-repair'], confirm: true)
                  : null,
              icon: const Icon(Icons.build_outlined),
              label: Text(context.t('Repair disk')),
            ),
            OutlinedButton.icon(
              onPressed: () => _run(['--doctor']),
              icon: const Icon(Icons.health_and_safety),
              label: Text(context.t('Check VM')),
            ),
            OutlinedButton.icon(
              onPressed: stopped && !_busy ? _export : null,
              icon: const Icon(Icons.archive_outlined),
              label: Text(context.t('Export / full backup')),
            ),
            OutlinedButton.icon(
              onPressed: () =>
                  ref.read(trackedBackendProvider).openVmFolder(_vmDirPath()),
              icon: const Icon(Icons.folder_open),
              label: Text(context.t('Open VM folder')),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          context.t(
            'Disk maintenance and a consistent full backup require a stopped machine. Snapshots are not independent backups.',
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            title: Text(context.t('Configure storage and removable media')),
            subtitle: Text(
              context.t(
                'Attach ISO and recovery images in Hardware → Boot. Additional disk topologies depend on the installed Quickemu version.',
              ),
            ),
            trailing: const Icon(Icons.info_outline),
          ),
        ),
      ],
    );
  }

  Future<void> _resize() async {
    final controller = TextEditingController();
    final size = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.t('Expand disk')),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(
            labelText: context.t('New capacity (for example 128G)'),
            helperText: context.t(
              'Use a value larger than the existing capacity. Back up important data first.',
            ),
          ),
        ),
        actions: [
          const DialogCancelButton(),
          FilledButton(
            onPressed: () {
              final value = controller.text.trim().toUpperCase();
              if (RegExp(r'^[1-9]\d*[MGT]$').hasMatch(value)) {
                Navigator.pop(context, value);
              }
            },
            child: Text(context.t('Continue')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (size != null && mounted) {
      await _run(['--disk-resize', size], confirm: true);
    }
  }

  Future<void> _export() async {
    final confAbs =
        ref.read(vmConfPathForProvider(widget.vmName)) ??
        p.join(ref.read(workingDirectoryProvider), '${widget.vmName}.conf');
    final archive = File(p.join(p.dirname(confAbs), '${widget.vmName}.tar.gz'));
    if (archive.existsSync()) {
      final overwrite = await showConfirmDialog(
        context,
        title: context.t('Replace existing archive?'),
        message: archive.path,
        confirmLabel: context.t('Replace'),
        destructive: true,
      );
      if (!overwrite || !mounted) return;
    }
    try {
      final result = await ref
          .read(trackedBackendProvider)
          .exportVm(p.withoutExtension(_confPath));
      if (mounted) showProcessOutputDialog(context, [result]);
    } catch (error) {
      if (mounted) {
        showAppFailureSnackBar(context, error);
      }
    }
  }
}
