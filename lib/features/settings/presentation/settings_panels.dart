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
    final muted = notif.mutedNow(clock.now().millisecondsSinceEpoch);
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
    // Read before the dialog/loop — the applies below may still be
    // running after this page unmounts, and State.ref asserts then.
    final activityCtl = ref.read(activityProvider.notifier);
    // (scope, label, current-value display, apply). Only non-default
    // entries are listed — the dialog previews exactly what changes.
    final entries = <(_SettingsScope, String, String, Future<void> Function())>[
      if (settings.themeMode != AppThemePreference.system)
        (
          _SettingsScope.appearance,
          context.t('Theme'),
          switch (settings.themeMode) {
            AppThemePreference.light => context.t('Light theme'),
            AppThemePreference.dark => context.t('Dark theme'),
            AppThemePreference.system => context.t('System'),
          },
          () async => settingsCtl.setThemeMode(AppThemePreference.system),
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
      if (prefs.maxRunningVms != defaults.maxRunningVms)
        (
          _SettingsScope.vms,
          context.t('Maximum running machines'),
          prefs.maxRunningVms == 0
              ? context.t('No limit')
              : '${prefs.maxRunningVms}',
          () => prefsCtl.setMaxRunningVms(defaults.maxRunningVms),
        ),
      if (prefs.hostRamReserveMb != defaults.hostRamReserveMb)
        (
          _SettingsScope.vms,
          context.t('Host memory reserve'),
          '${prefs.hostRamReserveMb} MiB',
          () => prefsCtl.setHostRamReserveMb(defaults.hostRamReserveMb),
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
      if (prefs.closeToTray != defaults.closeToTray)
        (
          _SettingsScope.behaviour,
          context.t('Close to the system tray'),
          context.t('Enabled'),
          () => prefsCtl.setCloseToTray(defaults.closeToTray),
        ),
      if (prefs.initialView != defaults.initialView)
        (
          _SettingsScope.behaviour,
          context.t('Initial view'),
          prefs.initialView,
          () => prefsCtl.setInitialView(defaults.initialView),
        ),
      if (prefs.restoreSession != defaults.restoreSession)
        (
          _SettingsScope.behaviour,
          context.t('Restore session'),
          context.t('Enabled'),
          () => prefsCtl.setRestoreSession(defaults.restoreSession),
        ),
      if (prefs.bootVerificationTimeoutMinutes !=
          defaults.bootVerificationTimeoutMinutes)
        (
          _SettingsScope.behaviour,
          context.t('Boot verification timeout'),
          '${prefs.bootVerificationTimeoutMinutes}',
          () => prefsCtl.setBootVerificationTimeoutMinutes(
            defaults.bootVerificationTimeoutMinutes,
          ),
        ),
      if (prefs.defaultFirmware != defaults.defaultFirmware)
        (
          _SettingsScope.vms,
          context.t('Default firmware'),
          prefs.defaultFirmware,
          () => prefsCtl.setDefaultFirmware(defaults.defaultFirmware),
        ),
      if (prefs.defaultAcceleration != defaults.defaultAcceleration)
        (
          _SettingsScope.vms,
          context.t('Default acceleration'),
          prefs.defaultAcceleration,
          () => prefsCtl.setDefaultAcceleration(defaults.defaultAcceleration),
        ),
      if (prefs.maxConcurrentDownloads != defaults.maxConcurrentDownloads)
        (
          _SettingsScope.behaviour,
          context.t('Maximum simultaneous downloads'),
          '${prefs.maxConcurrentDownloads}',
          () => prefsCtl.setMaxConcurrentDownloads(
            defaults.maxConcurrentDownloads,
          ),
        ),
      if (prefs.maxConcurrentConversions != defaults.maxConcurrentConversions)
        (
          _SettingsScope.behaviour,
          context.t('Maximum simultaneous conversions'),
          '${prefs.maxConcurrentConversions}',
          () => prefsCtl.setMaxConcurrentConversions(
            defaults.maxConcurrentConversions,
          ),
        ),
      if (prefs.autoRetryEnabled != defaults.autoRetryEnabled)
        (
          _SettingsScope.behaviour,
          context.t('Automatically retry failures'),
          context.t('Enabled'),
          () => prefsCtl.setAutoRetryEnabled(defaults.autoRetryEnabled),
        ),
      if (prefs.autoRetryAttempts != defaults.autoRetryAttempts)
        (
          _SettingsScope.behaviour,
          context.t('Retry attempts'),
          '${prefs.autoRetryAttempts}',
          () => prefsCtl.setAutoRetryAttempts(defaults.autoRetryAttempts),
        ),
      if (prefs.partialDownloadCleanup != defaults.partialDownloadCleanup)
        (
          _SettingsScope.behaviour,
          context.t('Partial download cleanup'),
          prefs.partialDownloadCleanup,
          () => prefsCtl.setPartialDownloadCleanup(
            defaults.partialDownloadCleanup,
          ),
        ),
      if (prefs.catalogRefreshPolicy != defaults.catalogRefreshPolicy)
        (
          _SettingsScope.behaviour,
          context.t('Catalogue updates'),
          prefs.catalogRefreshPolicy,
          () => prefsCtl.setCatalogRefreshPolicy(defaults.catalogRefreshPolicy),
        ),
      if (prefs.density != defaults.density)
        (
          _SettingsScope.appearance,
          context.t('Density'),
          prefs.density,
          () => prefsCtl.setDensity(defaults.density),
        ),
      if (!prefs.notifyOnDownloadEnd)
        (
          _SettingsScope.behaviour,
          context.t('Notify when a download ends'),
          context.t('Disabled'),
          () => prefsCtl.setNotifyOnDownloadEnd(defaults.notifyOnDownloadEnd),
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
            activityCtl.configureRetention(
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
            activityCtl.configureRetention(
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
          const DialogCancelButton(result: false),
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
    BackendCapabilities? caps;
    try {
      caps = await ref.read(backendCapabilitiesProvider.future);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.t('Could not check Quickemu'))),
      );
      return;
    }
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
}
