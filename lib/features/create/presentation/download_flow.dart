// Download flow: start request, error surfacing and the customize
// dialog. Same library, extension on _DownloadControlsState.
// ignore_for_file: invalid_use_of_protected_member
part of 'download_controls.dart';

extension on _DownloadControlsState {
  /// Guarded entry — the flow below awaits prefs/probes/backend calls
  /// that can throw; fired unawaited from the download button, a
  /// failure must surface as a dialog, not a zone escape.
  Future<void> _startDownload(BuildContext context) async {
    try {
      await _startDownloadFlow(context);
    } catch (e) {
      if (context.mounted) {
        await showPresentedFailureDialog(context, e);
      }
    }
  }

  Future<void> _startDownloadFlow(BuildContext context) async {
    final workingDirectory = await ref
        .read(preferencesRepositoryProvider)
        .getAs<String>(prefWorkingDirectory);
    final String dir = workingDirectory ?? ref.read(workingDirectoryProvider);
    final writable = await ref.read(hostProbeProvider).canWriteToDirectory(dir);
    if (!context.mounted) return;
    if (!writable) {
      await _showError(
        context,
        context.t(
          'Could not write to the working directory. Please check the permissions.',
        ),
      );
      return;
    }
    // Warn when the host CPU does not meet the requirements
    // of the selected macOS release.
    if (_selectedOperatingSystem?.code == 'macos') {
      final missing = await ref
          .read(hostProbeProvider)
          .missingMacosRequirements(_selectedVersion!.version);
      if (missing.isNotEmpty) {
        if (!context.mounted) return;
        await _showError(
          context,
          context.t(
            'macOS {0} requires a CPU with {1} support.',
            args: [
              _selectedVersion!.version,
              missing
                  .map((f) => f.toUpperCase().replaceAll('_', ' '))
                  .join(' and '),
            ],
          ),
        );
        return;
      }
    }
    // Windows guests need a TPM emulator (swtpm) when the
    // generated config enables TPM/Secure Boot.
    if ((_selectedOperatingSystem?.code ?? '').startsWith('windows')) {
      if (!await ref.read(hostProbeProvider).hasTool('swtpm')) {
        if (!context.mounted) return;
        await _showError(
          context,
          context.t(
            'swtpm was not found in your PATH. Windows guests require a TPM 2.0 emulator. Please install swtpm and try again.',
          ),
        );
        return;
      }
    }
    // Free-space check: warn below ~16 GB so a 20 GB download does not
    // fail halfway through.
    final free = await ref.read(hostProbeProvider).freeSpaceBytes(dir);
    if (!context.mounted) return;
    if (free != null && free < _lowSpaceBytes) {
      final proceed = await _lowSpaceWarning(context, free);
      if (!proceed) return;
      if (!context.mounted) return;
    }
    // Verify the image is still downloadable before
    // starting the download page. Show progress on the
    // button — the check does a network round-trip. --check-json
    // carries the coded reason (and integrity state) so the error
    // can say WHY instead of a generic "unavailable".
    setState(() => _checking = true);
    final check = await ref.read(backendProvider).runQuickget([
      '--check-json',
      _selectedOperatingSystem!.code,
      _selectedVersion!.version,
      if (_selectedOption != null && _selectedOption!.option.isNotEmpty)
        _selectedOption!.option,
    ]);
    if (mounted) setState(() => _checking = false);
    if (!context.mounted) return;
    if (check.exitCode != 0) {
      final probes = parseCheckJsonResults('${check.stdout}');
      final reason = probes == null
          ? null
          : firstBlockingReason(probes) ??
                (probes.isNotEmpty && probes.first.reason.isNotEmpty
                    ? probes.first.reason
                    : null);
      await _showError(
        context,
        reason == null || reason.isEmpty
            ? context.t('The selected image is currently unavailable.')
            : context.t(
                'The selected image is currently unavailable: {0}',
                args: [reason],
              ),
      );
      return;
    }
    final pools = await ref.read(libraryPoolsProvider.future);
    if (!context.mounted) return;
    final custom = await _customizeDialog(context, dir, pools);
    if (!context.mounted || custom == null) return;
    // STO-04: a non-primary pool target re-runs the writability and
    // headroom checks against it before quickget spawns.
    if (custom.directory != dir) {
      final targetWritable = await ref
          .read(hostProbeProvider)
          .canWriteToDirectory(custom.directory);
      if (!context.mounted) return;
      if (!targetWritable) {
        await _showError(
          context,
          context.t(
            'Could not write to the selected pool. Please check the permissions.',
          ),
        );
        return;
      }
      final targetFree = await ref
          .read(hostProbeProvider)
          .freeSpaceBytes(custom.directory);
      if (!context.mounted) return;
      if (targetFree != null && targetFree < _lowSpaceBytes) {
        final proceed = await _lowSpaceWarning(context, targetFree);
        if (!proceed) return;
        if (!context.mounted) return;
      }
    }
    // Non-blocking: the download runs in the activity centre so the user
    // can keep working (progress, cancel, per-VM history all live there).
    ref
        .read(downloadTasksProvider)
        .start(
          os: _selectedOperatingSystem!.code,
          release: _selectedVersion!.version,
          edition: _selectedOption?.option ?? '',
          configuration: custom.conf,
          flags: custom.flags,
          directory: custom.directory,
        );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.t('Download started — track it in Activity')),
      ),
    );
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go('/activity');
    } else {
      Navigator.of(
        context,
        rootNavigator: true,
      ).push(appRoute<void>(const ActivityPage()));
    }
  }

  Future<bool> _lowSpaceWarning(BuildContext context, int free) {
    return showConfirmDialog(
      context,
      title: context.t('Low disk space'),
      message: context.t(
        'Only {0} is free in the working directory. Large guests may fail to download or run out of disk space.',
        args: [formatBytes(free)],
      ),
      confirmLabel: context.t('Continue anyway'),
    );
  }

  Future<void> _showError(BuildContext context, String message) {
    return showMessageDialog(
      context,
      title: context.t('Error'),
      message: message,
    );
  }

  /// Optional pre-download customisation: a profile preset plus RAM /
  /// CPU / disk overrides written to the generated .conf afterwards,
  /// quickget flags (`--unattended`, `--cloud-init`) for the download
  /// itself, and — STO-04 — which storage pool the VM lands in.
  Future<({Map<String, String> conf, List<String> flags, String directory})?>
  _customizeDialog(
    BuildContext context,
    String workingDirectory,
    List<LibraryPool> pools,
  ) {
    var targetDirectory = workingDirectory;
    // Prefill with the recommended resources for the OS family.
    final recommended = recommendedProfileFor(
      _selectedOperatingSystem?.code ?? '',
      release: _selectedVersion?.version,
    );
    var ram = SizeInput.pure(
      recommended.ram.isEmpty ? '4G' : recommended.ram,
      true,
    );
    var cores = CpuCoresInput.pure(recommended.cpuCores);
    var disk = SizeInput.pure(
      recommended.diskSize.isEmpty ? '64G' : recommended.diskSize,
      true,
    );
    var profile = recommended;
    // Installation mode replaces three overlapping checkboxes —
    // --unattended and --disable-unattended can never be combined.
    var installMode = 'default'; // default | unattended | manual
    var cloudInit = false;
    var minimumTrust = '';
    var arch = 'amd64';
    return showDialog<
      ({Map<String, String> conf, List<String> flags, String directory})
    >(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          final valid = Formz.validate([ram, cores, disk]);
          void applyProfile(VmProfile p) {
            profile = p;
            if (p.id != 'custom') {
              ram = SizeInput.pure(p.ram.isEmpty ? '4G' : p.ram, true);
              cores = CpuCoresInput.pure(p.cpuCores);
              disk = SizeInput.pure(
                p.diskSize.isEmpty ? '64G' : p.diskSize,
                true,
              );
            }
          }

          final icons = ref.read(osIconsProvider);
          return AlertDialog(
            title: Text(context.t('Customise VM (optional)')),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Recap the pending download — OS identity, version
                    // and destination in one glanceable header.
                    Row(
                      children: [
                        OsIcon(
                          code: _selectedOperatingSystem!.code,
                          icons: icons,
                          size: 28,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${_selectedOperatingSystem!.name} ${_selectedVersion!.version}${(_selectedOption?.option ?? '').isNotEmpty ? ' (${_selectedOption!.option})' : ''}',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              if (pools.length <= 1)
                                Text(
                                  context.t(
                                    'Destination: {0}',
                                    args: [targetDirectory],
                                  ),
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (pools.length > 1)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: DropdownButtonFormField<String>(
                          initialValue: targetDirectory,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: context.t('Destination pool'),
                            isDense: true,
                          ),
                          items: [
                            for (final pool in pools)
                              DropdownMenuItem(
                                value: pool.path,
                                child: Text(
                                  pool.freeBytes == null
                                      ? '${pool.name} — ${pool.path}'
                                      : '${pool.name} — ${pool.path} (${formatBytes(pool.freeBytes!)} ${context.t('free')})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            // The working directory is not necessarily a
                            // declared pool — without the extra item the
                            // initialValue is not among items and the
                            // dropdown asserts.
                            if (!pools.any((p) => p.path == targetDirectory))
                              DropdownMenuItem(
                                value: targetDirectory,
                                child: Text(
                                  targetDirectory,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setState(() => targetDirectory = v);
                            }
                          },
                        ),
                      ),
                    // Museum metadata recap — only curator editions carry
                    // detail; plain catalogues render a SizedBox.shrink.
                    MuseumMetadataCard(
                      detail: _selectedOption?.detail,
                      slug: _selectedOption?.option ?? '',
                    ),
                    const Divider(height: 24),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 3,
                          child: DropdownButtonFormField<String>(
                            initialValue: profile.id,
                            decoration: InputDecoration(
                              labelText: context.t('Profile'),
                              isDense: true,
                            ),
                            items: [
                              for (final p in vmProfiles)
                                DropdownMenuItem(
                                  value: p.id,
                                  child: Text(p.name),
                                ),
                            ],
                            onChanged: (id) {
                              if (id == null) return;
                              setState(
                                () => applyProfile(
                                  vmProfiles.firstWhere(
                                    (p) => p.id == id,
                                    orElse: () => profile,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: DropdownButtonFormField<String>(
                            initialValue: arch,
                            decoration: InputDecoration(
                              labelText: context.t('Architecture'),
                              isDense: true,
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'amd64',
                                child: Text('amd64'),
                              ),
                              DropdownMenuItem(
                                value: 'arm64',
                                child: Text('arm64'),
                              ),
                            ],
                            onChanged: (v) =>
                                setState(() => arch = v ?? 'amd64'),
                          ),
                        ),
                      ],
                    ),
                    if (profile.description.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 2),
                        child: Text(
                          profile.description,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            key: ValueKey('ram-${profile.id}'),
                            initialValue: ram.value,
                            onChanged: (v) =>
                                setState(() => ram = SizeInput.dirty(v, true)),
                            decoration: InputDecoration(
                              labelText: context.t('RAM'),
                              isDense: true,
                              errorText: context.sizeError(ram.displayError),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextFormField(
                            key: ValueKey('cores-${profile.id}'),
                            initialValue: cores.value,
                            onChanged: (v) =>
                                setState(() => cores = CpuCoresInput.dirty(v)),
                            decoration: InputDecoration(
                              labelText: context.t('CPU'),
                              isDense: true,
                              errorText: context.cpuCoresError(
                                cores.displayError,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextFormField(
                            key: ValueKey('disk-${profile.id}'),
                            initialValue: disk.value,
                            onChanged: (v) =>
                                setState(() => disk = SizeInput.dirty(v, true)),
                            decoration: InputDecoration(
                              labelText: context.t('Disk'),
                              isDense: true,
                              errorText: context.sizeError(disk.displayError),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 24),
                    Text(
                      context.t('Installation'),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    RadioGroup<String>(
                      groupValue: installMode,
                      onChanged: (v) =>
                          setState(() => installMode = v ?? 'default'),
                      child: Column(
                        children: [
                          RadioListTile<String>(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            value: 'default',
                            title: Text(context.t('Catalog default')),
                            subtitle: Text(
                              context.t(
                                'Whatever the image preset ships — the safe choice',
                              ),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                          RadioListTile<String>(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            value: 'unattended',
                            title: Text(context.t('Unattended install')),
                            subtitle: Text(
                              context.t(
                                'quickget prepares an unattended installation (--unattended)',
                              ),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                          RadioListTile<String>(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            value: 'manual',
                            title: Text(context.t('Manual install')),
                            subtitle: Text(
                              context.t(
                                'Skip any unattended preset — you drive the installer (--disable-unattended)',
                              ),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 16),
                      child: DenseCheckboxTile(
                        title: Text(context.t('Include cloud-init seed')),
                        subtitle: Text(
                          context.t(
                            'quickget builds a cloud-init seed image (--cloud-init)',
                          ),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        value: cloudInit,
                        onChanged: installMode == 'manual'
                            ? null
                            : (v) => setState(() => cloudInit = v ?? false),
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: minimumTrust,
                      decoration: InputDecoration(
                        labelText: context.t('Minimum source trust'),
                        isDense: true,
                        helperText: context.t(
                          'Sources below the chosen level (A-E) are rejected',
                        ),
                      ),
                      items: [
                        DropdownMenuItem(
                          value: '',
                          child: Text(context.t('Default (all)')),
                        ),
                        for (final lvl in const ['A', 'B', 'C', 'D', 'E'])
                          DropdownMenuItem(value: lvl, child: Text(lvl)),
                      ],
                      onChanged: (v) => setState(() => minimumTrust = v ?? ''),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              const DialogCancelButton(),
              FilledButton.icon(
                icon: const Icon(Icons.download, size: 18),
                onPressed: valid
                    ? () => Navigator.of(context).pop((
                        directory: targetDirectory,
                        conf: {
                          if (ram.value.trim().isNotEmpty)
                            'ram': ram.value.trim().toUpperCase(),
                          if (cores.value.trim().isNotEmpty)
                            'cpu_cores': cores.value.trim(),
                          if (disk.value.trim().isNotEmpty)
                            'disk_size': disk.value.trim().toUpperCase(),
                          ...profile.extraConf,
                        },
                        flags: [
                          if (arch != 'amd64') ...['--arch', arch],
                          if (installMode == 'unattended') '--unattended',
                          if (installMode == 'manual') '--disable-unattended',
                          if (cloudInit && installMode != 'manual')
                            '--cloud-init',
                          if (minimumTrust.isNotEmpty) ...[
                            '--minimum-trust',
                            minimumTrust,
                          ],
                        ],
                      ))
                    : null,
                label: Text(context.t('Download')),
              ),
            ],
          );
        },
      ),
    );
  }
}
