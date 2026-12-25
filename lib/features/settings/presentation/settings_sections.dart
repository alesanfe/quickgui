// Secondary sections of the settings list — same library, extension
// on _SettingsPageState (same convention as settings_panels.dart).
// ignore_for_file: invalid_use_of_protected_member

part of 'settings_page.dart';

extension on _SettingsPageState {
  (String, List<(String, Widget)>) _appearanceSection() {
    final settings = ref.watch(settingsProvider);
    final settingsCtl = ref.read(settingsProvider.notifier);
    final prefs = ref.watch(uiPreferencesProvider);
    final prefsCtl = ref.read(uiPreferencesProvider.notifier);
    return (
      context.t('Appearance'),
      [
        (
          'density compact comfortable spacing layout',
          ListTile(
            title: Text(context.t('Density')),
            subtitle: Text(
              context.t(
                'Compact fits more rows per screen; comfortable keeps airier spacing',
              ),
            ),
            trailing: DropdownButton<String>(
              value: prefs.density,
              items: [
                DropdownMenuItem(
                  value: 'comfortable',
                  child: _boundedText(context.t('Comfortable')),
                ),
                DropdownMenuItem(
                  value: 'compact',
                  child: _boundedText(context.t('Compact')),
                ),
              ],
              onChanged: (v) {
                if (v != null) prefsCtl.setDensity(v);
              },
            ),
          ),
        ),
        (
          'theme dark mode appearance',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                title: Text(context.t('Theme')),
                subtitle: Text(context.t('Applies immediately')),
              ),
              // SegmentedButton expands to the tile width — it cannot
              // live in ListTile.trailing (full-width assertion), so it
              // sits below the labels aligned with the tile content.
              Padding(
                padding: const EdgeInsets.only(left: 16, bottom: 8),
                child: SegmentedButton<AppThemePreference>(
                  segments: [
                    ButtonSegment(
                      value: AppThemePreference.system,
                      label: Text(context.t('System')),
                    ),
                    ButtonSegment(
                      value: AppThemePreference.light,
                      label: Text(context.t('Light theme')),
                    ),
                    ButtonSegment(
                      value: AppThemePreference.dark,
                      label: Text(context.t('Dark theme')),
                    ),
                  ],
                  selected: {settings.themeMode},
                  onSelectionChanged: (sel) =>
                      settingsCtl.setThemeMode(sel.first),
                ),
              ),
            ],
          ),
        ),
        (
          'language locale idioma',
          ListTile(
            title: Text(context.t('Language')),
            subtitle: Text(context.t('Applies immediately')),
            trailing: DropdownButton<String>(
              value: settings.locale,
              items: supportedLocales
                  .map(
                    (e) => DropdownMenuItem(
                      value: e,
                      // I18N-001: community catalogs only cover the
                      // legacy base-UI subset — label them honestly
                      // instead of implying full support.
                      child: _boundedText(
                        localeTier(e) == LocaleTier.stable
                            ? (localeNames[e] ?? e)
                            : '${localeNames[e] ?? e} '
                                  '(${context.t('experimental')})',
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) settingsCtl.setLocale(v);
              },
            ),
          ),
        ),
      ],
    );
  }

  (String, List<(String, Widget)>) _vmsSection() {
    final prefs = ref.watch(uiPreferencesProvider);
    final prefsCtl = ref.read(uiPreferencesProvider.notifier);
    final workingDir = ref.watch(workingDirectoryProvider);
    final profileNames = ref.watch(profileProvider);
    return (
      context.t('Virtual machines'),
      [
        (
          'profile user account switch profiles',
          ListTile(
            leading: const Icon(Icons.person_outline),
            title: Text(context.t('Profile')),
            subtitle: Text(
              profileNames.active == null
                  ? context.t(
                      'default — separate preferences and secrets per profile',
                    )
                  : '${profileNames.active} — ${context.t('separate preferences and secrets')}',
            ),
            onTap: () => _showProfilePicker(context),
          ),
        ),
        (
          'working directory folder path machines',
          ListTile(
            title: Text(context.t('Working directory')),
            subtitle: Text(
              '$workingDir — ${context.t('Applies to new machines and scans')}',
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
            trailing: TextButton(
              onPressed: () async {
                final wd = ref.read(workingDirectoryProvider.notifier);
                final folder = await FilePicker.getDirectoryPath(
                  dialogTitle: context.t('Pick a folder'),
                );
                if (folder != null && folder.isNotEmpty) {
                  await wd.set(folder);
                }
              },
              child: Text(context.t('Change')),
            ),
          ),
        ),
        (
          'storage pools library directories machines',
          ListTile(
            title: Text(context.t('Storage pools')),
            subtitle: Text(
              context.t(
                'Library directories scanned for machines — extra '
                'pools plus the working directory.',
              ),
            ),
            trailing: TextButton(
              onPressed: () => PoolManagerDialog.show(context),
              child: Text(context.t('Manage')),
            ),
          ),
        ),
        (
          'default ram memory new machines',
          ListTile(
            title: Text(context.t('Default memory')),
            subtitle: Text(
              context.t('Applies to new machines without a profile value'),
            ),
            trailing: TextButton.icon(
              onPressed: () async {
                final v = await showValidatedTextDialog<SizeError>(
                  context: context,
                  title: context.t('Default memory'),
                  label: context.t('RAM (e.g. 4G)'),
                  confirmLabel: context.t('Save'),
                  initialValue: prefs.vmDefaultRam,
                  dirty: SizeInput.dirty,
                  message: (context, e) => context.sizeError(e),
                );
                if (v == null) return;
                await prefsCtl.setVmDefaultRam(v);
              },
              icon: const Icon(Icons.edit_outlined),
              label: Text(
                prefs.vmDefaultRam.isEmpty
                    ? context.t('Auto')
                    : prefs.vmDefaultRam,
              ),
            ),
          ),
        ),
        (
          'default cpu cores vcpu new machines',
          ListTile(
            title: Text(context.t('Default CPU cores')),
            subtitle: Text(
              context.t('Applies to new machines without a profile value'),
            ),
            trailing: TextButton.icon(
              onPressed: () async {
                final v = await showValidatedTextDialog<CpuCoresError>(
                  context: context,
                  title: context.t('Default CPU cores'),
                  label: context.t('Cores'),
                  confirmLabel: context.t('Save'),
                  initialValue: prefs.vmDefaultCpuCores,
                  dirty: CpuCoresInput.dirty,
                  message: (context, e) => context.cpuCoresError(e),
                );
                if (v == null) return;
                await prefsCtl.setVmDefaultCpuCores(v);
              },
              icon: const Icon(Icons.edit_outlined),
              label: Text(
                prefs.vmDefaultCpuCores.isEmpty
                    ? context.t('Auto')
                    : prefs.vmDefaultCpuCores,
              ),
            ),
          ),
        ),
        (
          'default disk size new machines',
          ListTile(
            title: Text(context.t('Default disk size')),
            subtitle: Text(
              context.t('Applies to new machines without a profile value'),
            ),
            trailing: TextButton.icon(
              onPressed: () async {
                final v = await showValidatedTextDialog<SizeError>(
                  context: context,
                  title: context.t('Default disk size'),
                  label: context.t('Disk (e.g. 64G)'),
                  confirmLabel: context.t('Save'),
                  initialValue: prefs.vmDefaultDiskSize,
                  dirty: SizeInput.dirty,
                  message: (context, e) => context.sizeError(e),
                );
                if (v == null) return;
                await prefsCtl.setVmDefaultDiskSize(v);
              },
              icon: const Icon(Icons.edit_outlined),
              label: Text(
                prefs.vmDefaultDiskSize.isEmpty
                    ? context.t('Auto')
                    : prefs.vmDefaultDiskSize,
              ),
            ),
          ),
        ),
        (
          'live thumbnails screenshots machine list',
          ListTile(
            title: Text(context.t('Live thumbnails')),
            subtitle: Text(
              context.t(
                'Console preview in the machine list (refreshed while running)',
              ),
            ),
            trailing: Switch(
              value: prefs.liveThumbnails,
              onChanged: prefsCtl.setLiveThumbnails,
            ),
          ),
        ),
        (
          'refresh interval update frequency poll',
          ListTile(
            title: Text(context.t('Refresh interval')),
            subtitle: Text(
              context.t(
                'How often the machine list is updated — applies immediately',
              ),
            ),
            trailing: DropdownButton<int>(
              value: prefs.refreshIntervalSeconds,
              items: [
                for (final s in const [2, 5, 10, 30])
                  DropdownMenuItem(value: s, child: Text('$s s')),
                // A stored value outside the offered set (older build,
                // hand-edited prefs) still drives the refresh — keep it
                // as an extra item or the dropdown asserts.
                if (!const {
                  2,
                  5,
                  10,
                  30,
                }.contains(prefs.refreshIntervalSeconds))
                  DropdownMenuItem(
                    value: prefs.refreshIntervalSeconds,
                    child: Text('${prefs.refreshIntervalSeconds} s'),
                  ),
              ],
              onChanged: (v) {
                if (v != null) prefsCtl.setRefreshIntervalSeconds(v);
              },
            ),
          ),
        ),
        (
          'maximum running machines concurrent vms limit cap',
          ListTile(
            title: Text(context.t('Maximum running machines')),
            subtitle: Text(
              context.t(
                'Starts beyond this many simultaneous machines are refused — protects the host from overload',
              ),
            ),
            trailing: DropdownButton<int>(
              value: prefs.maxRunningVms,
              items: [
                for (final n in const [1, 2, 4, 6, 8])
                  DropdownMenuItem(value: n, child: Text('$n')),
                DropdownMenuItem(value: 0, child: Text(context.t('No limit'))),
                if (!const {1, 2, 4, 6, 8, 0}.contains(prefs.maxRunningVms))
                  DropdownMenuItem(
                    value: prefs.maxRunningVms,
                    child: Text('${prefs.maxRunningVms}'),
                  ),
              ],
              onChanged: (v) {
                if (v != null) prefsCtl.setMaxRunningVms(v);
              },
            ),
          ),
        ),
        (
          'maximum simultaneous downloads concurrent queue',
          ListTile(
            title: Text(context.t('Maximum simultaneous downloads')),
            subtitle: Text(
              context.t(
                'Downloads beyond the limit queue in the activity centre and start as slots free',
              ),
            ),
            trailing: DropdownButton<int>(
              value: prefs.maxConcurrentDownloads,
              items: [
                for (final n in const [1, 2, 3, 4, 8])
                  DropdownMenuItem(value: n, child: Text('$n')),
                DropdownMenuItem(value: 0, child: Text(context.t('No limit'))),
                if (!const {
                  1,
                  2,
                  3,
                  4,
                  8,
                  0,
                }.contains(prefs.maxConcurrentDownloads))
                  DropdownMenuItem(
                    value: prefs.maxConcurrentDownloads,
                    child: Text('${prefs.maxConcurrentDownloads}'),
                  ),
              ],
              onChanged: (v) {
                if (v != null) prefsCtl.setMaxConcurrentDownloads(v);
              },
            ),
          ),
        ),
        (
          'maximum simultaneous conversions qemu-img disk queue',
          ListTile(
            title: Text(context.t('Maximum simultaneous conversions')),
            subtitle: Text(
              context.t(
                'Disk conversions are CPU and IO heavy — extras queue instead of thrashing the disk',
              ),
            ),
            trailing: DropdownButton<int>(
              value: prefs.maxConcurrentConversions,
              items: [
                for (final n in const [1, 2, 4])
                  DropdownMenuItem(value: n, child: Text('$n')),
                DropdownMenuItem(value: 0, child: Text(context.t('No limit'))),
                if (!const {
                  1,
                  2,
                  4,
                  0,
                }.contains(prefs.maxConcurrentConversions))
                  DropdownMenuItem(
                    value: prefs.maxConcurrentConversions,
                    child: Text('${prefs.maxConcurrentConversions}'),
                  ),
              ],
              onChanged: (v) {
                if (v != null) prefsCtl.setMaxConcurrentConversions(v);
              },
            ),
          ),
        ),
        (
          'automatic retry failed operations attempts network',
          SwitchListTile(
            title: Text(context.t('Automatically retry failures')),
            subtitle: Text(
              context.t(
                'Retries operations whose failure is safe to repeat — downloads, starts, stops. Destructive operations never retry automatically',
              ),
            ),
            value: prefs.autoRetryEnabled,
            onChanged: prefsCtl.setAutoRetryEnabled,
          ),
        ),
        (
          'retry attempts how many times budget',
          ListTile(
            title: Text(context.t('Retry attempts')),
            subtitle: Text(
              context.t(
                'Total attempts per operation including the original run',
              ),
            ),
            trailing: DropdownButton<int>(
              value: prefs.autoRetryAttempts,
              items: [
                for (final n in const [1, 2, 3, 5])
                  DropdownMenuItem(value: n, child: Text('$n')),
                if (!const {1, 2, 3, 5}.contains(prefs.autoRetryAttempts))
                  DropdownMenuItem(
                    value: prefs.autoRetryAttempts,
                    child: Text('${prefs.autoRetryAttempts}'),
                  ),
              ],
              onChanged: (v) {
                if (v != null) prefsCtl.setAutoRetryAttempts(v);
              },
            ),
          ),
        ),
        (
          'catalogue refresh policy update operating systems list',
          ListTile(
            title: Text(context.t('Catalogue updates')),
            subtitle: Text(
              context.t(
                'The operating system list is baked into quickget — refreshing picks up an updated quickget without restarting',
              ),
            ),
            trailing: DropdownButton<String>(
              value: prefs.catalogRefreshPolicy,
              items: [
                DropdownMenuItem(
                  value: 'startup',
                  child: _boundedText(context.t('At startup')),
                ),
                DropdownMenuItem(
                  value: 'daily',
                  child: _boundedText(context.t('Daily')),
                ),
                DropdownMenuItem(
                  value: 'manual',
                  child: _boundedText(context.t('Manual')),
                ),
              ],
              onChanged: (v) {
                if (v != null) prefsCtl.setCatalogRefreshPolicy(v);
              },
            ),
          ),
        ),
        (
          'partial downloads cleanup temporary files cache space',
          ListTile(
            title: Text(context.t('Partial download cleanup')),
            subtitle: Text(
              context.t(
                'Stale removes abandoned partial downloads untouched for a week at startup; keep preserves them for resuming',
              ),
            ),
            trailing: DropdownButton<String>(
              value: prefs.partialDownloadCleanup,
              items: [
                DropdownMenuItem(
                  value: 'keep',
                  child: _boundedText(context.t('Keep')),
                ),
                DropdownMenuItem(
                  value: 'stale',
                  child: _boundedText(context.t('Clean stale')),
                ),
              ],
              onChanged: (v) {
                if (v != null) prefsCtl.setPartialDownloadCleanup(v);
              },
            ),
          ),
        ),
        (
          'boot verification timeout default minutes',
          ListTile(
            title: Text(context.t('Boot verification timeout')),
            subtitle: Text(
              context.t(
                'Default observation window for verification boots — each run can still override it',
              ),
            ),
            trailing: DropdownButton<int>(
              value: prefs.bootVerificationTimeoutMinutes,
              items: [
                for (final m in const [1, 2, 5, 10])
                  DropdownMenuItem(
                    value: m,
                    child: Text(context.t('{0} minutes', args: ['$m'])),
                  ),
                if (!const {
                  1,
                  2,
                  5,
                  10,
                }.contains(prefs.bootVerificationTimeoutMinutes))
                  DropdownMenuItem(
                    value: prefs.bootVerificationTimeoutMinutes,
                    child: Text(
                      context.t(
                        '{0} minutes',
                        args: ['${prefs.bootVerificationTimeoutMinutes}'],
                      ),
                    ),
                  ),
              ],
              onChanged: (v) {
                if (v != null) prefsCtl.setBootVerificationTimeoutMinutes(v);
              },
            ),
          ),
        ),
        (
          'default firmware efi uefi legacy bios new machines',
          ListTile(
            title: Text(context.t('Default firmware')),
            subtitle: Text(
              context.t(
                'Written into newly created machines — overriding the per-OS choice can produce machines that do not boot',
              ),
            ),
            trailing: DropdownButton<String>(
              value: prefs.defaultFirmware,
              items: [
                DropdownMenuItem(
                  value: 'auto',
                  child: _boundedText(context.t('Automatic')),
                ),
                DropdownMenuItem(
                  value: 'efi',
                  child: _boundedText(context.t('EFI (UEFI)')),
                ),
                DropdownMenuItem(
                  value: 'legacy',
                  child: _boundedText(context.t('Legacy BIOS')),
                ),
              ],
              onChanged: (v) {
                if (v != null) prefsCtl.setDefaultFirmware(v);
              },
            ),
          ),
        ),
        (
          'default acceleration kvm tcg emulation new machines',
          ListTile(
            title: Text(context.t('Default acceleration')),
            subtitle: Text(
              context.t(
                'Written into newly created machines — kvm is fast where supported; tcg always works but is much slower',
              ),
            ),
            trailing: DropdownButton<String>(
              value: prefs.defaultAcceleration,
              items: [
                DropdownMenuItem(
                  value: 'auto',
                  child: _boundedText(context.t('Automatic')),
                ),
                DropdownMenuItem(
                  value: 'kvm',
                  child: _boundedText(context.t('KVM')),
                ),
                DropdownMenuItem(
                  value: 'tcg',
                  child: _boundedText(context.t('TCG')),
                ),
              ],
              onChanged: (v) {
                if (v != null) prefsCtl.setDefaultAcceleration(v);
              },
            ),
          ),
        ),
        (
          'host memory reserve ram keep free start',
          ListTile(
            title: Text(context.t('Host memory reserve')),
            subtitle: Text(
              context.t(
                'Memory the host keeps free when a machine starts — the start is refused if it would not fit',
              ),
            ),
            trailing: DropdownButton<int>(
              value: prefs.hostRamReserveMb,
              items: [
                for (final mb in const [1024, 2048, 4096, 8192])
                  DropdownMenuItem(value: mb, child: Text('$mb MiB')),
                if (!const {
                  1024,
                  2048,
                  4096,
                  8192,
                }.contains(prefs.hostRamReserveMb))
                  DropdownMenuItem(
                    value: prefs.hostRamReserveMb,
                    child: Text('${prefs.hostRamReserveMb} MiB'),
                  ),
              ],
              onChanged: (v) {
                if (v != null) prefsCtl.setHostRamReserveMb(v);
              },
            ),
          ),
        ),
        (
          'text font size scale accessibility zoom',
          ListTile(
            title: Text(context.t('Text scale')),
            subtitle: Text(
              context.t('Scales all text in the app — applies immediately'),
            ),
            trailing: DropdownButton<double>(
              value: prefs.fontScale,
              items: [
                for (final (v, label) in [
                  (0.8, '80%'),
                  (1.0, '100%'),
                  (1.25, '125%'),
                  (1.5, '150%'),
                  (2.0, '200%'),
                ])
                  DropdownMenuItem(value: v, child: _boundedText(label)),
                if (!const [0.8, 1.0, 1.25, 1.5, 2.0].contains(prefs.fontScale))
                  DropdownMenuItem(
                    value: prefs.fontScale,
                    child: _boundedText('${(prefs.fontScale * 100).round()}%'),
                  ),
              ],
              onChanged: (v) {
                if (v != null) prefsCtl.setFontScale(v);
              },
            ),
          ),
        ),
        (
          'contrast accessibility vision dark theme',
          SwitchListTile(
            title: Text(context.t('High contrast theme')),
            subtitle: Text(context.t('Black/white colours for low vision')),
            value: prefs.highContrast,
            onChanged: prefsCtl.setHighContrast,
          ),
        ),
        (
          'preferred display viewer spicy remote-viewer console',
          ListTile(
            title: Text(context.t('Preferred display viewer')),
            subtitle: Text(
              context.t(
                'Used to open the console of running machines — applies on next connect',
              ),
            ),
            trailing: DropdownButton<String>(
              value: prefs.preferredViewer,
              items: [
                for (final (v, label) in [
                  ('', context.t('Automatic')),
                  ('spicy', 'spicy'),
                  ('remote-viewer', 'remote-viewer'),
                  ('none', 'none'),
                ])
                  DropdownMenuItem(value: v, child: _boundedText(label)),
                // A custom viewer command is functional even when it is
                // not one of the known names — surface it instead of
                // asserting or silently resetting the pref.
                if (!const {
                  '',
                  'spicy',
                  'remote-viewer',
                  'none',
                }.contains(prefs.preferredViewer))
                  DropdownMenuItem(
                    value: prefs.preferredViewer,
                    child: _boundedText(prefs.preferredViewer),
                  ),
              ],
              onChanged: (v) {
                if (v != null) prefsCtl.setPreferredViewer(v);
              },
            ),
          ),
        ),
        (
          'advanced configuration keys expert',
          SwitchListTile(
            title: Text(context.t('Advanced configuration mode')),
            subtitle: Text(
              context.t(
                'Show every configuration key in the VM settings page — applies on next open',
              ),
            ),
            value: prefs.advancedConfig,
            onChanged: prefsCtl.setAdvancedConfig,
          ),
        ),
      ],
    );
  }

  (String, List<(String, Widget)>) _quickemuSection() {
    return (
      context.t('Quickemu'),
      [
        (
          'backend version quickemu installation compatibility',
          ListTile(
            leading: const Icon(Icons.terminal),
            title: Text(context.t('Backend version')),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.t(
                    'Detected Quickemu installation — tap to check compatibility',
                  ),
                ),
                if (_lastCompatCheck != null)
                  Text(
                    _lastCompatCheck!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
              ],
            ),
            trailing: ref
                .watch(backendVersionProvider)
                .when(
                  data: (v) => Text(v.isEmpty ? context.t('Not found') : v),
                  loading: () => const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  error: (_, _) => Text(context.t('Unknown')),
                ),
            onTap: _checkBackendCompat,
          ),
        ),
        (
          'remote api endpoint host token daemon machine virt-manager',
          ListTile(
            leading: const Icon(Icons.cloud_outlined),
            title: Text(context.t('Remote API')),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.t(
                    'Manage VMs on another host via quickemu-api — endpoint and token',
                  ),
                ),
                FutureBuilder<String?>(
                  future: ref
                      .read(preferencesRepositoryProvider)
                      .getAs<String>(prefQuickemuApiEndpoint),
                  builder: (context, snap) => Text(
                    (snap.data?.isNotEmpty ?? false)
                        ? snap.data!
                        : context.t('Not configured'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                ref
                    .watch(apiServiceProvider)
                    .when(
                      data: (d) => Text(
                        d.probe.detail,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: switch (d.probe.status) {
                            ApiServiceStatus.ready => Colors.green,
                            ApiServiceStatus.unavailable => Theme.of(
                              context,
                            ).disabledColor,
                            _ => Colors.orange,
                          },
                        ),
                      ),
                      loading: () => const SizedBox.shrink(),
                      error: (_, _) => const SizedBox.shrink(),
                    ),
              ],
            ),
            onTap: _editRemoteApi,
          ),
        ),
        (
          'ai cli api keys gemini claude devin secrets provision guest tools',
          ListTile(
            leading: const Icon(Icons.key_outlined),
            title: Text(context.t('AI CLI API keys')),
            subtitle: Text(
              context.t(
                'Gemini, Claude and Devin keys — stored in the keyring and injected into provision runs that declare them',
              ),
            ),
            onTap: _editCliApiKeys,
          ),
        ),
        (
          'managed networks qenet hostonly dhcp subnet',
          ListTile(
            leading: const Icon(Icons.hub_outlined),
            title: Text(context.t('Managed networks')),
            subtitle: Text(
              context.t(
                'Private host-only networks with DHCP (qenet) — create, destroy and health check',
              ),
            ),
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => const ManagedNetworksDialog(),
            ),
          ),
        ),
        (
          'diagnostics integration tools compatibility',
          ListTile(
            leading: const Icon(Icons.handyman_outlined),
            title: Text(context.t('Diagnostics')),
            // User-facing wording, not internal jargon (QGUI-SET-001).
            subtitle: Text(
              context.t(
                'Quickemu integration, required tools and compatibility status',
              ),
            ),
            onTap: () => context.go('/diagnostics'),
          ),
        ),
      ],
    );
  }

  (String, List<(String, Widget)>) _behaviourSection() {
    final prefs = ref.watch(uiPreferencesProvider);
    final prefsCtl = ref.read(uiPreferencesProvider.notifier);
    return (
      context.t('Behaviour'),
      [
        (
          'notify downloads finish notification',
          SwitchListTile(
            title: Text(context.t('Notify when a download ends')),
            subtitle: Text(
              context.t('Finished, cancelled or failed — applies immediately'),
            ),
            value: prefs.notifyOnDownloadEnd,
            onChanged: prefsCtl.setNotifyOnDownloadEnd,
          ),
        ),
        (
          'autostart launch login boot startup session',
          SwitchListTile(
            title: Text(context.t('Launch Quickgui at login')),
            subtitle: Text(
              context.t('Adds an autostart entry for the current user'),
            ),
            value: _autostartOn,
            onChanged: (v) async {
              await _autostart.setEnabled(v);
              if (!mounted) return;
              setState(() {});
            },
          ),
        ),
        (
          'confirm risky actions delete stop reset',
          SwitchListTile(
            title: Text(context.t('Confirm risky actions')),
            subtitle: Text(
              context.t(
                'Ask before resetting machines, forcing stops or applying snapshots. Deleting always asks.',
              ),
            ),
            value: prefs.confirmRiskyActions,
            onChanged: prefsCtl.setConfirmRiskyActions,
          ),
        ),
        (
          'close window tray minimize quit behaviour',
          SwitchListTile(
            title: Text(context.t('Close to the system tray')),
            subtitle: Text(
              context.t(
                'Closing the window hides it instead of quitting — the '
                'tray menu Quit remains the real exit. Applies only '
                'when a tray is available',
              ),
            ),
            value: prefs.closeToTray,
            onChanged: prefsCtl.setCloseToTray,
          ),
        ),
        (
          'restore session reopen last page where left off',
          SwitchListTile(
            title: Text(context.t('Restore session')),
            subtitle: Text(
              context.t(
                'Reopen the page that was open when the app closed — overrides the initial view',
              ),
            ),
            value: prefs.restoreSession,
            onChanged: prefsCtl.setRestoreSession,
          ),
        ),
        (
          'initial view startup page home machines launch',
          ListTile(
            title: Text(context.t('Initial view')),
            subtitle: Text(
              context.t('Page the app opens on — switches now and at launch'),
            ),
            trailing: DropdownButton<String>(
              value: prefs.initialView,
              items: [
                for (final (v, label) in [
                  ('home', context.t('Home')),
                  ('machines', context.t('Machines')),
                  ('create', context.t('Create')),
                  ('activity', context.t('Activity')),
                ])
                  DropdownMenuItem(value: v, child: _boundedText(label)),
              ],
              onChanged: (v) {
                if (v == null) return;
                prefsCtl.setInitialView(v);
                // The choice applies immediately, not just at the next
                // launch: the shell navigates to the picked view, which
                // doubles as a preview of what every launch will open.
                // Standalone presentations of this page (no shell
                // router above) simply keep the persisted preference.
                GoRouter.maybeOf(context)?.go('/$v');
              },
            ),
          ),
        ),
        (
          'activity history retention operations log keep',
          ListTile(
            title: Text(context.t('Activity history retention')),
            subtitle: Text(
              context.t(
                'Finished operations older than this are removed — including unresolved failures',
              ),
            ),
            trailing: DropdownButton<int>(
              value: prefs.activityRetentionDays,
              items: [
                for (final (v, label) in [
                  (0, context.t('Until cleared')),
                  (7, '7 days'),
                  (30, '30 days'),
                  (90, '90 days'),
                ])
                  DropdownMenuItem(value: v, child: _boundedText(label)),
                if (!const {0, 7, 30, 90}.contains(prefs.activityRetentionDays))
                  DropdownMenuItem(
                    value: prefs.activityRetentionDays,
                    child: _boundedText('${prefs.activityRetentionDays} days'),
                  ),
              ],
              onChanged: (v) {
                if (v == null) return;
                prefsCtl.setActivityRetentionDays(v);
                ref
                    .read(activityProvider.notifier)
                    .configureRetention(
                      days: v,
                      maxEntries: prefs.activityMaxEntries,
                    );
              },
            ),
          ),
        ),
        (
          'activity history limit entries maximum',
          ListTile(
            title: Text(context.t('Activity history limit')),
            subtitle: Text(
              context.t('Maximum finished operations kept in history'),
            ),
            trailing: DropdownButton<int>(
              value: prefs.activityMaxEntries,
              items: [
                for (final v in const [50, 100, 200, 500])
                  DropdownMenuItem(value: v, child: Text('$v')),
                if (!const {
                  50,
                  100,
                  200,
                  500,
                }.contains(prefs.activityMaxEntries))
                  DropdownMenuItem(
                    value: prefs.activityMaxEntries,
                    child: Text('${prefs.activityMaxEntries}'),
                  ),
              ],
              onChanged: (v) {
                if (v == null) return;
                prefsCtl.setActivityMaxEntries(v);
                ref
                    .read(activityProvider.notifier)
                    .configureRetention(
                      days: prefs.activityRetentionDays,
                      maxEntries: v,
                    );
              },
            ),
          ),
        ),
        (
          'idle pause suspend inactivity automatic battery',
          ListTile(
            title: Text(context.t('Auto-pause idle machines')),
            subtitle: Text(
              context.t(
                'Pauses running machines after this many minutes below ~1% CPU — Disabled by default',
              ),
            ),
            trailing: DropdownButton<int>(
              value: prefs.idlePauseMinutes,
              items: [
                for (final (v, label) in [
                  (0, context.t('Disabled')),
                  (15, '15 min'),
                  (30, '30 min'),
                  (60, '60 min'),
                ])
                  DropdownMenuItem(value: v, child: _boundedText(label)),
                if (!const {0, 15, 30, 60}.contains(prefs.idlePauseMinutes))
                  DropdownMenuItem(
                    value: prefs.idlePauseMinutes,
                    child: _boundedText('${prefs.idlePauseMinutes} min'),
                  ),
              ],
              onChanged: (v) {
                if (v != null) prefsCtl.setIdlePauseMinutes(v);
              },
            ),
          ),
        ),
      ],
    );
  }

  (String, List<(String, Widget)>) _aboutSection() {
    return (
      context.t('About'),
      [
        (
          'quickgui version about',
          ListTile(
            title: Text(context.t('Quickgui')),
            subtitle: Text(
              context.t(
                'Version {0} — Powered by Quickemu',
                args: [
                  AppVersion.packageInfo?.version ??
                      ref.read(hostProbeProvider).appVersion,
                ],
              ),
            ),
          ),
        ),
        (
          'check updates release upgrade',
          ListTile(
            leading: const Icon(Icons.system_update),
            title: Text(context.t('Check for updates')),
            subtitle: _lastUpdateCheck == null ? null : Text(_lastUpdateCheck!),
            onTap: _checkUpdates,
          ),
        ),
        (
          'quickemu report system diagnostics',
          ListTile(
            leading: const Icon(Icons.monitor_heart),
            title: Text(context.t('Quickemu report')),
            subtitle: Text(
              context.t('System diagnostics to attach to bug reports'),
            ),
            onTap: _showReport,
          ),
        ),
        (
          'keyboard shortcuts hotkeys',
          ListTile(
            leading: const Icon(Icons.keyboard),
            title: Text(context.t('Keyboard shortcuts')),
            subtitle: Text(context.t('View every shortcut the app offers')),
            onTap: () => ShortcutsDialog.show(context),
          ),
        ),
      ],
    );
  }
}
