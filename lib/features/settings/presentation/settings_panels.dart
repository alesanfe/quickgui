// Secondary settings sections: VM notifications, update check and
// diagnostics report. Same library, extension on _SettingsPageState.
// ignore_for_file: invalid_use_of_protected_member
part of 'settings_page.dart';

/// UX-006: restore scope for a settings section — a null scope means
/// the app-bar global restore.
enum _SettingsScope { appearance, vms, behaviour }

extension on _SettingsPageState {
  Widget _vmNotificationSection(BuildContext context) {
    final notif = ref.watch(notificationSettingsProvider);
    final notifCtl = ref.read(notificationSettingsProvider.notifier);
    final muted = notif.mutedNow(DateTime.now().millisecondsSinceEpoch);
    final kindLabels = {
      NotificationEventKind.vmStarted: context.t('Machine started'),
      NotificationEventKind.vmStopped: context.t('Machine stopped'),
      NotificationEventKind.vmCrashed: context.t('Machine crashed'),
      NotificationEventKind.vmPausedResumed: context.t(
        'Machine paused or resumed',
      ),
      NotificationEventKind.vmDeleted: context.t('Machine deleted'),
      NotificationEventKind.opCompleted: context.t('Operation finished'),
      NotificationEventKind.opFailed: context.t('Operation failed'),
      NotificationEventKind.snapshot: context.t('Snapshot finished'),
      NotificationEventKind.backup: context.t('Backup problem'),
      NotificationEventKind.qga: context.t('Guest agent lost'),
      NotificationEventKind.lowDisk: context.t('Low disk space'),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          title: Text(context.t('Notify about machine events')),
          subtitle: Text(
            context.t('Starts, stops, crashes and operation results'),
          ),
          value: notif.enabled,
          onChanged: notifCtl.setEnabled,
        ),
        if (notif.enabled) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(context.t('Event types')),
              children: [
                for (final kind in NotificationEventKind.values)
                  SwitchListTile(
                    dense: true,
                    title: Text(kindLabels[kind] ?? kind.name),
                    value: notif.kindEnabled(kind),
                    onChanged: (v) => notifCtl.setKind(kind, v),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(context.t('Muted machines')),
              children: [
                for (final vm
                    in ref
                            .watch(vmLibraryProvider)
                            .asData
                            ?.value
                            .map((m) => m.name)
                            .toList() ??
                        const <String>[])
                  SwitchListTile(
                    dense: true,
                    title: Text(vm),
                    value: notif.mutedVms.contains(vm),
                    onChanged: (v) => notifCtl.setVmMuted(vm, v),
                  ),
              ],
            ),
          ),
          ListTile(
            leading: const Icon(Icons.do_not_disturb_on_outlined),
            title: Text(
              muted
                  ? context.t('Notifications silenced')
                  : context.t('Silence notifications for an hour'),
            ),
            trailing: muted
                ? TextButton(
                    onPressed: notifCtl.unmute,
                    child: Text(context.t('Unmute')),
                  )
                : null,
            onTap: muted
                ? null
                : () => notifCtl.muteFor(const Duration(hours: 1)),
          ),
        ],
      ],
    );
  }

  /// UX-006: which slice of settings a restore covers. Sections
  /// without a scope (Quickemu, About) hold no resettable prefs —
  /// a null scope is the app-bar global restore.
  ///
  /// SET-101: shows the diff from defaults before resetting — nothing
  /// is restored silently.
  Future<void> _restoreDefaults(
    SettingsState settings,
    UiPreferences prefs, {
    _SettingsScope? scope,
  }) async {
    const defaults = UiPreferences();
    final systemLocale = SettingsState.normalizeLocale(
      Platform.localeName,
      supportedLocales,
    );
    final settingsCtl = ref.read(settingsProvider.notifier);
    final prefsCtl = ref.read(uiPreferencesProvider.notifier);
    // (scope, label, current-value display, apply). Only non-default
    // entries are listed — the dialog previews exactly what changes.
    final entries = <(_SettingsScope, String, String, Future<void> Function())>[
      if (settings.darkMode)
        (
          _SettingsScope.appearance,
          context.t('Use dark mode'),
          context.t('Enabled'),
          () async => settingsCtl.setDarkMode(enabled: false),
        ),
      if (settings.locale != systemLocale)
        (
          _SettingsScope.appearance,
          context.t('Language'),
          localeNames[settings.locale] ?? settings.locale,
          () async => settingsCtl.setLocale(systemLocale),
        ),
      if (prefs.vmDefaultRam != defaults.vmDefaultRam)
        (
          _SettingsScope.vms,
          context.t('Default memory'),
          prefs.vmDefaultRam,
          () => prefsCtl.setVmDefaultRam(defaults.vmDefaultRam),
        ),
      if (prefs.vmDefaultCpuCores != defaults.vmDefaultCpuCores)
        (
          _SettingsScope.vms,
          context.t('Default CPU cores'),
          prefs.vmDefaultCpuCores,
          () => prefsCtl.setVmDefaultCpuCores(defaults.vmDefaultCpuCores),
        ),
      if (prefs.vmDefaultDiskSize != defaults.vmDefaultDiskSize)
        (
          _SettingsScope.vms,
          context.t('Default disk size'),
          prefs.vmDefaultDiskSize,
          () => prefsCtl.setVmDefaultDiskSize(defaults.vmDefaultDiskSize),
        ),
      if (prefs.liveThumbnails != defaults.liveThumbnails)
        (
          _SettingsScope.vms,
          context.t('Live thumbnails'),
          context.t('Disabled'),
          () => prefsCtl.setLiveThumbnails(defaults.liveThumbnails),
        ),
      if (prefs.refreshIntervalSeconds != defaults.refreshIntervalSeconds)
        (
          _SettingsScope.vms,
          context.t('Refresh interval'),
          '${prefs.refreshIntervalSeconds} s',
          () => prefsCtl.setRefreshIntervalSeconds(
            defaults.refreshIntervalSeconds,
          ),
        ),
      if (prefs.idlePauseMinutes != defaults.idlePauseMinutes)
        (
          _SettingsScope.vms,
          context.t('Auto-pause idle machines'),
          '${prefs.idlePauseMinutes} min',
          () => prefsCtl.setIdlePauseMinutes(defaults.idlePauseMinutes),
        ),
      if (prefs.fontScale != defaults.fontScale)
        (
          _SettingsScope.vms,
          context.t('Text scale'),
          '${prefs.fontScale}x',
          () => prefsCtl.setFontScale(defaults.fontScale),
        ),
      if (prefs.highContrast != defaults.highContrast)
        (
          _SettingsScope.vms,
          context.t('High contrast theme'),
          context.t('Enabled'),
          () => prefsCtl.setHighContrast(defaults.highContrast),
        ),
      if (prefs.preferredViewer != defaults.preferredViewer)
        (
          _SettingsScope.vms,
          context.t('Preferred display viewer'),
          prefs.preferredViewer,
          () => prefsCtl.setPreferredViewer(defaults.preferredViewer),
        ),
      if (prefs.advancedConfig != defaults.advancedConfig)
        (
          _SettingsScope.vms,
          context.t('Advanced configuration mode'),
          context.t('Enabled'),
          () => prefsCtl.setAdvancedConfig(defaults.advancedConfig),
        ),
      if (!prefs.notifyOnComplete)
        (
          _SettingsScope.behaviour,
          context.t('Notify when downloads finish'),
          context.t('Disabled'),
          () => prefsCtl.setNotifyOnComplete(defaults.notifyOnComplete),
        ),
      if (!prefs.confirmRiskyActions)
        (
          _SettingsScope.behaviour,
          context.t('Confirm risky actions'),
          context.t('Disabled'),
          () => prefsCtl.setConfirmRiskyActions(defaults.confirmRiskyActions),
        ),
      if (prefs.activityRetentionDays != defaults.activityRetentionDays)
        (
          _SettingsScope.behaviour,
          context.t('Activity history retention'),
          prefs.activityRetentionDays == 0
              ? context.t('Until cleared')
              : '${prefs.activityRetentionDays} days',
          () async {
            await prefsCtl.setActivityRetentionDays(
              defaults.activityRetentionDays,
            );
            ref
                .read(activityProvider.notifier)
                .configureRetention(
                  days: defaults.activityRetentionDays,
                  maxEntries: prefs.activityMaxEntries,
                );
          },
        ),
      if (prefs.activityMaxEntries != defaults.activityMaxEntries)
        (
          _SettingsScope.behaviour,
          context.t('Activity history limit'),
          '${prefs.activityMaxEntries}',
          () async {
            await prefsCtl.setActivityMaxEntries(defaults.activityMaxEntries);
            ref
                .read(activityProvider.notifier)
                .configureRetention(
                  days: prefs.activityRetentionDays,
                  maxEntries: defaults.activityMaxEntries,
                );
          },
        ),
    ];
    final changes = [
      for (final e in entries)
        if (scope == null || e.$1 == scope) (e.$2, e.$3, e.$4),
    ];
    final sectionName = switch (scope) {
      _SettingsScope.appearance => context.t('Appearance'),
      _SettingsScope.vms => context.t('Virtual machines'),
      _SettingsScope.behaviour => context.t('Behaviour'),
      null => context.t('Settings'),
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => QDialog(
        title: scope == null
            ? context.t('Restore defaults')
            : context.t('Restore {0} defaults', args: [sectionName]),
        width: 420,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.t('Cancel')),
          ),
          FilledButton(
            onPressed: changes.isEmpty
                ? null
                : () => Navigator.of(context).pop(true),
            child: Text(context.t('Restore')),
          ),
        ],
        child: changes.isEmpty
            ? Text(context.t('Everything is already at its default value.'))
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.t('These settings will return to their defaults:'),
                  ),
                  const SizedBox(height: 8),
                  for (final (name, current, _) in changes)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text('• $name — $current'),
                    ),
                ],
              ),
      ),
    );
    if (confirmed != true || !mounted) return;
    for (final (_, _, apply) in changes) {
      await apply();
    }
  }

  /// On-demand compatibility check for the Backend version row —
  /// reports the negotiated contract schema and whether this build
  /// supports it, instead of leaving the version as a passive label.
  Future<void> _checkBackendCompat() async {
    final caps = await ref.read(backendCapabilitiesProvider.future);
    if (!mounted) return;
    final schema = caps?.schemaVersion;
    final compatible = schema == DiagnosticsReport.supportedContractVersion;
    setState(() {
      _lastCompatCheck = schema == null
          ? context.t('Last check: no contract schema')
          : compatible
          ? context.t(
              'Last check: contract {0} — compatible',
              args: ['$schema'],
            )
          : context.t(
              'Last check: contract {0} — incompatible',
              args: ['$schema'],
            );
    });
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.t('Backend compatibility')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              schema == null
                  ? context.t(
                      'The backend does not report a contract schema — this build requires the v1 JSON contract, so VM operations will fail until quickemu is updated.',
                    )
                  : compatible
                  ? context.t(
                      'Contract schema {0} — fully supported by this build.',
                      args: ['$schema'],
                    )
                  : context.t(
                      'Contract schema {0} is not supported by this build (expected {1}). Update quickemu or Quickgui.',
                      args: [
                        '$schema',
                        '${DiagnosticsReport.supportedContractVersion}',
                      ],
                    ),
            ),
            const SizedBox(height: 12),
            Text(
              context.t('Diagnostics has the full tool and feature matrix.'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              context.go('/diagnostics');
            },
            child: Text(context.t('Open diagnostics')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.t('OK')),
          ),
        ],
      ),
    );
  }

  TextSpan _link(String text, String url) => TextSpan(
    text: text,
    style: TextStyle(
      color: Theme.of(context).colorScheme.primary,
      decoration: TextDecoration.underline,
    ),
    recognizer: TapGestureRecognizer()..onTap = () => launchUrl(Uri.parse(url)),
  );

  /// QGUI-UPD-001/002/101: the result dialog keeps its own state — a
  /// failed check offers Retry without leaving the dialog, errors are
  /// classified (connection vs service vs unexpected response) and the
  /// last check timestamp stays visible.
  Future<void> _checkUpdates() async {
    var checking = true;
    var latest = '';
    String? error;
    String? errorDetail;
    DateTime? checkedAt;
    var notes = '';
    var assets = const <ReleaseAsset>[];
    var updating = false;
    double? downloadProgress;
    String? updateStatus;
    var isPrerelease = false;
    final current = ref.read(hostProbeProvider).appVersion;
    final channel = ref.read(installChannelProvider);
    // PLAT-04: release channel — stable hits /latest (GitHub skips
    // prereleases there); beta scans the newest non-draft entry.
    var updateChannel =
        await ref
            .read(preferencesRepositoryProvider)
            .getAs<String>(prefUpdateChannel) ??
        'stable';
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          Future<void> check() async {
            setState(() => checking = true);
            final r = await ref.read(latestReleaseProvider)(
              includePrerelease: updateChannel == 'beta',
            );
            if (context.mounted) {
              setState(() {
                latest = r.version;
                error = r.errorKind;
                errorDetail = r.errorDetail;
                notes = r.notes;
                assets = r.assets;
                isPrerelease = r.prerelease;
                checkedAt = DateTime.now();
                checking = false;
              });
            }
          }

          /// Downloads the channel-matching artifact with size+magic
          /// verification, or delegates to `flatpak update` — never
          /// touches the running install (PLAT-04).
          Future<void> startUpdate() async {
            if (channel == InstallChannel.flatpak) {
              setState(() {
                updating = true;
                updateStatus = null;
              });
              final res = await runHost('flatpak', [
                'update',
                '-y',
                'io.github.quickemu_project.Quickgui',
              ]);
              if (!context.mounted) return;
              setState(() {
                updating = false;
                updateStatus = res.exitCode == 0
                    ? context.t(
                        'Update installed — restart the app to run the new version.',
                      )
                    : context.t(
                        'Update failed (exit {0}): {1}',
                        args: [
                          '${res.exitCode}',
                          '${res.stderr}${res.stdout}'.trim(),
                        ],
                      );
              });
              return;
            }
            final asset = pickAssetForChannel(assets, channel);
            if (asset == null) {
              setState(() {
                updateStatus = context.t(
                  'No downloadable package for this install method — use the releases page.',
                );
              });
              return;
            }
            final dir = await FilePicker.getDirectoryPath(
              dialogTitle: context.t('Choose download folder'),
            );
            if (dir == null || dir.isEmpty) return;
            final path = p.join(dir, asset.name);
            setState(() {
              updating = true;
              downloadProgress = 0;
              updateStatus = null;
            });
            // Signed-by-release checksums when upstream publishes them:
            // the SHA256SUMS manifest pins the artifact digest; absent
            // or unreachable it degrades to size+magic (stated as-is).
            final checksums = await fetchReleaseChecksums(assets);
            final failure = await downloadReleaseAsset(
              asset,
              path,
              channel,
              expectedSha256: checksums.sums[asset.name],
              onProgress: (received, total) {
                if (context.mounted && total > 0) {
                  setState(() => downloadProgress = received / total);
                }
              },
            );
            if (!context.mounted) return;
            if (failure != null) {
              setState(() {
                updating = false;
                downloadProgress = null;
                updateStatus = switch (failure) {
                  'mismatch' => context.t(
                    'Download failed verification — the file was discarded.',
                  ),
                  'connection' => context.t(
                    'Download failed — check your internet connection.',
                  ),
                  _ => context.t('Download failed — try again later.'),
                };
              });
              return;
            }
            if (channel == InstallChannel.appimage) {
              await runHost('chmod', ['+x', path]);
            }
            // Hand the verified artifact to the OS: .deb/.rpm open in
            // the system installer, archives and AppImages land in a
            // file-manager window.
            final openTarget =
                (channel == InstallChannel.deb || channel == InstallChannel.rpm)
                ? path
                : p.dirname(path);
            await runHost('xdg-open', [openTarget]);
            if (!context.mounted) return;
            setState(() {
              updating = false;
              downloadProgress = null;
              updateStatus = checksums.signed
                  ? context.t(
                      'Saved and verified (signed manifest) — the installer or folder has been opened.',
                    )
                  : context.t(
                      'Saved and verified — the installer or folder has been opened.',
                    );
            });
          }

          if (checking && latest.isEmpty && error == null) {
            // First frame — kick the initial request.
            Future.microtask(check);
          }
          final errorText = _updateErrorText(context, error);
          final updateAvailable = latest.isNotEmpty && latest != current;
          return QDialog(
            title: context.t('Check for updates'),
            width: 420,
            actions: [
              if (!checking && error != null && !updating)
                TextButton.icon(
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(context.t('Retry')),
                  onPressed: check,
                ),
              // Any failure (or a successful-but-old check) can still
              // be resolved by hand on the public releases page.
              if (!checking && (error != null || latest.isNotEmpty))
                TextButton(
                  onPressed: () => launchUrl(
                    Uri.parse(
                      'https://github.com/quickemu-project/quickgui/releases',
                    ),
                  ),
                  child: Text(context.t('Open releases page')),
                ),
              if (!checking && updateAvailable && !updating)
                TextButton.icon(
                  icon: const Icon(Icons.system_update_alt, size: 18),
                  label: Text(
                    channel == InstallChannel.flatpak
                        ? context.t('Update via Flatpak')
                        : context.t('Download update'),
                  ),
                  onPressed: startUpdate,
                ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.t('Dismiss')),
              ),
            ],
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(
                      value: 'stable',
                      label: Text(context.t('Stable')),
                    ),
                    ButtonSegment(
                      value: 'beta',
                      label: Text(context.t('Beta')),
                    ),
                  ],
                  selected: {updateChannel},
                  onSelectionChanged: updating
                      ? null
                      : (sel) {
                          setState(() => updateChannel = sel.first);
                          unawaited(
                            ref
                                .read(preferencesRepositoryProvider)
                                .set(prefUpdateChannel, sel.first),
                          );
                          check();
                        },
                ),
                const SizedBox(height: 8),
                if (checking)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else
                  _updateResultBody(
                    context,
                    errorText,
                    errorDetail,
                    checkedAt,
                    current,
                    latest,
                    notes,
                    updateAvailable,
                    updating,
                    downloadProgress,
                    updateStatus,
                    isPrerelease,
                  ),
              ],
            ),
          );
        },
      ),
    );
    // Persist the outcome on the tile itself so reopening Settings
    // shows what the last check found without re-running it (VISTA-036).
    if (!mounted) return;
    if (checkedAt != null) {
      setState(() {
        _lastUpdateCheck = switch ((error, latest)) {
          (final String e, _) => context.t(
            'Last check failed — {0}',
            args: [e],
          ),
          (_, final String v) when v.isNotEmpty && v != current => context.t(
            'Last check: {0} available',
            args: [v],
          ),
          _ => context.t('Last check: up to date'),
        };
      });
      // Persisted across launches so a failed/out-of-date check is still
      // reported on the tile after relaunch (VISTA-037).
      unawaited(
        ref
            .read(preferencesRepositoryProvider)
            .set(prefLastUpdateCheck, _lastUpdateCheck),
      );
    }
  }

  /// Localised explanation for each update-check failure kind.
  String _updateErrorText(BuildContext context, String? error) {
    return switch (error) {
      'connection' => context.t(
        'Could not reach the update service — check your internet connection.',
      ),
      'timeout' => context.t(
        'The update service did not respond in time — try again later.',
      ),
      'tls' => context.t(
        'The update service failed the security check — do not retry on an untrusted network.',
      ),
      'service' => context.t(
        'The update service is temporarily unavailable (HTTP error).',
      ),
      'rejected' => context.t(
        'The update service rejected the request — retrying later may not help; check the releases page.',
      ),
      'response' => context.t(
        'The update service returned an unexpected response.',
      ),
      'unknown' => context.t('The update check failed unexpectedly.'),
      _ => '',
    };
  }

  /// Post-check result body — error text or installed/latest pair,
  /// the raw error detail, and the relative last-checked label (an
  /// absolute timestamp would make capture tests non-deterministic).
  Widget _updateResultBody(
    BuildContext context,
    String errorText,
    String? errorDetail,
    DateTime? checkedAt,
    String current,
    String latest,
    String notes,
    bool updateAvailable,
    bool updating,
    double? downloadProgress,
    String? updateStatus,
    bool prerelease,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          errorText.isNotEmpty
              ? errorText
              : prerelease
              ? context.t(
                  'Installed: {0}\nLatest: {1} (beta)',
                  args: [current, latest],
                )
              : context.t(
                  'Installed: {0}\nLatest: {1}',
                  args: [current, latest],
                ),
        ),
        if (errorDetail != null && errorDetail.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: SelectableText(
              errorDetail,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (updateAvailable && notes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 140),
              child: SingleChildScrollView(
                child: SelectableText(
                  notes,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
          ),
        if (updating)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: LinearProgressIndicator(value: downloadProgress),
          ),
        if (updateStatus != null && updateStatus.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              updateStatus,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (checkedAt != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              context.t(
                'Last checked: {0}',
                args: [formatOperationAgo(context, checkedAt)],
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  Future<void> _showReport() async {
    final proc = await ref.read(backendProvider).diagnosticsReport();
    if (!mounted) return;
    final report = '${proc.stdout}${proc.stderr}'.trim();
    showDialog<void>(
      context: context,
      // QGUI-SYSDIAG-001/002: monospace at the 12px repo floor, explicit
      // copy action, fixed action bar via the shared dialog shell.
      builder: (context) => QDialog(
        title: context.t('Quickemu report'),
        width: 720,
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.copy, size: 18),
            label: Text(context.t('Copy')),
            onPressed: () async {
              await copyTextToClipboard(context, report);
            },
          ),
          TextButton.icon(
            icon: const Icon(Icons.save_alt, size: 18),
            label: Text(context.t('Save report')),
            onPressed: () async {
              final uri = await FilePicker.saveFile(
                dialogTitle: context.t('Save Quickemu report'),
                fileName: 'quickemu-report.txt',
                bytes: utf8.encode('$report\n'),
              );
              final path = uri?.toFilePath();
              if (path == null || path.isEmpty) return;
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(context.t('Report saved'))),
                );
              }
            },
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.t('Dismiss')),
          ),
        ],
        // Sections collapse routine output so failures surface first;
        // a block containing a failing line stays expanded (VISTA-036).
        child: _reportBlocks(context, report),
      ),
    );
  }

  /// Split the report into blocks separated by blank lines; each block
  /// is a collapsible section. Without a clear block structure the
  /// report renders flat, as before.
  Widget _reportBlocks(BuildContext context, String report) {
    const mono = TextStyle(fontFamily: 'monospace', fontSize: 12);
    final blocks = <List<String>>[[]];
    for (final line in report.split('\n')) {
      if (line.trim().isEmpty) {
        blocks.add([]);
      } else {
        blocks.last.add(line);
      }
    }
    final nonEmpty = blocks.where((b) => b.isNotEmpty).toList();
    // No usable block structure (or a single block) — flat render.
    if (nonEmpty.length < 2) {
      return SelectableText.rich(
        TextSpan(children: _reportSpans(context, report), style: mono),
      );
    }
    final fail = RegExp(
      'fail|error|not found|missing|cannot|denied|unavailable',
      caseSensitive: false,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final block in nonEmpty)
          if (block.length == 1)
            SelectableText.rich(
              TextSpan(
                children: _reportSpans(context, block.first),
                style: mono,
              ),
            )
          else
            Theme(
              data: Theme.of(context)
                  .copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(left: 12, bottom: 8),
                dense: true,
                visualDensity: VisualDensity.compact,
                initiallyExpanded: block.any(fail.hasMatch),
                title: Text(
                  block.first,
                  style: mono.copyWith(fontWeight: FontWeight.w600),
                ),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SelectableText.rich(
                      TextSpan(
                        children: _reportSpans(
                          context,
                          block.skip(1).join('\n'),
                        ),
                        style: mono,
                      ),
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  /// Failure-looking lines render in the error colour, warnings in the
  /// warning colour; everything else stays default.
  List<InlineSpan> _reportSpans(BuildContext context, String report) {
    final scheme = Theme.of(context).colorScheme;
    final fail = RegExp(
      'fail|error|not found|missing|cannot|denied|unavailable',
      caseSensitive: false,
    );
    final warn = RegExp('warn|deprecat', caseSensitive: false);
    return [
      for (final line in report.split('\n'))
        TextSpan(
          text: '$line\n',
          style: fail.hasMatch(line)
              ? TextStyle(color: scheme.error, fontWeight: FontWeight.w600)
              : warn.hasMatch(line)
              ? TextStyle(color: scheme.tertiary)
              : null,
        ),
    ];
  }

  /// DropdownButton sizes its button to the widest item's intrinsic
  /// width; unbounded labels get clipped on narrow layouts, which trips
  /// the debug semantics assertion (`!semantics.parentDataDirty`).
  Widget _boundedText(String label) => ConstrainedBox(
    // VISTA-027 V-200-3: scale the bound with the text scaler — a fixed
    // 120px clips "Automatic" to "Autom…" at 200%.
    constraints: BoxConstraints(
      maxWidth: 120 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 2),
    ),
    child: Text(label, overflow: TextOverflow.ellipsis),
  );
}

/// Managed qenet networks panel (NET-02/NET-03): lists `quickemu-net
/// ls` rows and offers create / destroy / doctor via the host tool.
/// Missing tool degrades to a hint — the launcher auto-provisions
/// nets anyway.
class ManagedNetworksDialog extends StatefulWidget {
  const ManagedNetworksDialog({super.key});

  @override
  State<ManagedNetworksDialog> createState() => _ManagedNetworksDialogState();
}

class _ManagedNetworksDialogState extends State<ManagedNetworksDialog> {
  List<String> _rows = const [];
  String? _notice;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _run(List<String> args) async {
    setState(() => _busy = true);
    final r = await runHost('quickemu-net', args);
    if (!mounted) return;
    final out = '${r.stdout}${r.stderr}'.trim();
    setState(
      () => _notice = r.exitCode == 0 ? (out.isEmpty ? null : out) : out,
    );
    await _refresh();
  }

  Future<void> _refresh() async {
    final probe = await commandAvailable('quickemu-net');
    if (!mounted) return;
    if (!probe) {
      setState(() {
        _rows = const [];
        _busy = false;
        _notice = context.t(
          'quickemu-net not found — managed networks are created automatically on first use',
        );
      });
      return;
    }
    final r = await runHost('quickemu-net', ['ls']);
    if (!mounted) return;
    setState(() {
      _rows = '${r.stdout}'.trim().isEmpty
          ? const []
          : '${r.stdout}'.trim().split('\n');
      _busy = false;
    });
  }

  Future<void> _create() async {
    final nameCtl = TextEditingController();
    final subnetCtl = TextEditingController();
    String? nameErr;
    String? subnetErr;
    final created = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) {
          String? checkName(String v) {
            final t = v.trim();
            if (t.isEmpty) return c.t('Name is required');
            if (!RegExp(r'^[a-zA-Z0-9_-]{1,32}$').hasMatch(t)) {
              return c.t('Letters, digits, - and _ only');
            }
            return null;
          }

          String? checkSubnet(String v) {
            final t = v.trim();
            if (t.isEmpty) return null;
            return RegExp(r'^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}/\d{1,2}$')
                    .hasMatch(t)
                ? null
                : c.t('Use a.b.c.d/nn');
          }

          final valid =
              checkName(nameCtl.text) == null &&
              checkSubnet(subnetCtl.text) == null;
          return AlertDialog(
            title: Text(c.t('New managed network')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtl,
                  autofocus: true,
                  onChanged: (v) => setD(() => nameErr = checkName(v)),
                  decoration: InputDecoration(
                    labelText: c.t('Network name'),
                    errorText: nameErr,
                  ),
                ),
                TextField(
                  controller: subnetCtl,
                  onChanged: (v) => setD(() => subnetErr = checkSubnet(v)),
                  onSubmitted: (_) {
                    if (valid) Navigator.pop(c, true);
                  },
                  decoration: InputDecoration(
                    labelText: c.t('Subnet (optional)'),
                    hintText: '10.99.0.0/24',
                    errorText: subnetErr,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: Text(c.t('Cancel')),
              ),
              FilledButton(
                onPressed: valid ? () => Navigator.pop(c, true) : null,
                child: Text(c.t('Create')),
              ),
            ],
          );
        },
      ),
    );
    if (created != true || !mounted) return;
    final args = ['create', nameCtl.text.trim()];
    if (subnetCtl.text.trim().isNotEmpty) {
      args.addAll(['--subnet', subnetCtl.text.trim()]);
    }
    await _run(args);
  }

  Future<void> _destroy(String row) async {
    final name = row.split(':').first;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(context.t('Destroy network?')),
        content: Text(
          context.t('This removes "{0}" and its DHCP leases.', args: [name]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(context.t('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(context.t('Destroy')),
          ),
        ],
      ),
    );
    if (ok == true) await _run(['destroy', name]);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.t('Managed networks')),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (_rows.isEmpty && !_busy && _notice == null)
              Text(context.t('No managed networks')),
            for (final row in _rows)
              ListTile(
                dense: true,
                leading: const Icon(Icons.hub_outlined),
                title: Text(row.split(':').first),
                subtitle: Text(row.substring(row.indexOf(':') + 1).trim()),
                trailing: IconButton(
                  icon: Icon(
                    Icons.delete_outline,
                    semanticLabel: context.t('Destroy network'),
                  ),
                  tooltip: context.t('Destroy network'),
                  onPressed: _busy ? null : () => _destroy(row),
                ),
              ),
            if (_notice != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _notice!,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          icon: const Icon(Icons.health_and_safety_outlined),
          label: Text(context.t('Health check')),
          onPressed: _busy ? null : () => _run(['doctor']),
        ),
        TextButton.icon(
          icon: const Icon(Icons.add),
          label: Text(context.t('New network')),
          onPressed: _busy ? null : _create,
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.t('Close')),
        ),
      ],
    );
  }
}
