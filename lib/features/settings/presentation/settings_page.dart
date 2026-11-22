import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:quickgui/app/app_version.dart';
import 'package:quickgui/features/machines/domain/forms/vm_inputs.dart';
import 'package:quickgui/features/settings/providers/profile_providers.dart';
import 'package:quickgui/shared/dialogs/validated_text_dialog.dart';
import 'package:quickgui/app/localization/supported_locales.dart';
import 'package:quickgui/features/diagnostics/domain/diagnostics_report.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/infrastructure/quickemu/api/quickemu_api_client.dart';
import 'package:quickgui/features/activity/presentation/operation_tile.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/notifications/domain/vm_event_notification.dart';
import 'package:quickgui/features/notifications/providers/notification_providers.dart';
import 'package:quickgui/features/machines/presentation/shared/vm_input_messages.dart';
import 'package:quickgui/features/settings/domain/settings_state.dart';
import 'package:quickgui/features/settings/domain/ui_preferences.dart';
import 'package:quickgui/features/settings/infrastructure/app_autostart.dart';
import 'package:quickgui/features/settings/presentation/managed_networks_dialog.dart';
import 'package:quickgui/features/settings/providers/settings_providers.dart';
import 'package:quickgui/features/settings/providers/ui_preferences_providers.dart';
import 'package:quickgui/features/settings/providers/update_check_providers.dart';
import 'package:quickgui/infrastructure/networking/quickgui_releases.dart';
import 'package:quickgui/infrastructure/networking/update_install.dart';
import 'package:quickgui/infrastructure/process/host_process.dart';
import 'package:quickgui/infrastructure/secrets/secret_store.dart';
import 'package:quickgui/features/automation/domain/dev_purposes.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/features/machines/presentation/shared/pool_manager_dialog.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:quickgui/shared/widgets/scroll_dialog.dart';
import 'package:quickgui/shared/components/molecules/copy_chip.dart';
import 'package:quickgui/shared/components/atoms/section_header.dart';
import 'package:quickgui/shared/widgets/shortcuts_dialog.dart';

part 'settings_panels.dart';
part 'settings_report.dart';
part 'settings_updates.dart';

/// Full settings section: appearance, language and application
/// behaviour (refresh interval, preferred viewer, notifications,
/// confirmations, advanced configuration mode).
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  /// QGUI-SET-002: settings are searchable by name and synonym — the
  /// page structure is data-driven so a query can hide non-matching
  /// tiles without touching their behaviour.
  String _search = '';

  /// Outcome of the last update check, shown under the tile (VISTA-036).
  String? _lastUpdateCheck;
  final _searchFocus = FocusNode(debugLabel: 'settings-search');

  @override
  void initState() {
    super.initState();
    // The last check outcome survives restarts — a failed check stays
    // visible on the tile instead of vanishing on relaunch (VISTA-037).
    ref
        .read(preferencesRepositoryProvider)
        .getAs<String>(prefLastUpdateCheck)
        .then((v) {
          if (v != null && v.isNotEmpty && mounted) {
            setState(() => _lastUpdateCheck = v);
          }
        });
  }

  /// Outcome of the last tap-to-verify on the Backend version row —
  /// kept visible so the result survives the result dialog closing.
  String? _lastCompatCheck;

  /// PLAT-03: freedesktop autostart entry — the file's existence is
  /// the truth, refreshed each build cheaply (one stat call).
  bool get _autostartOn => const AppAutostart().isEnabled;

  /// Remote-management settings: the quickemu-api endpoint on another
  /// host plus the bearer token. Saving re-probes the service so the
  /// tile subtitle reflects the new target immediately.
  Future<void> _editRemoteApi() async {
    final prefs = ref.read(preferencesRepositoryProvider);
    final endpoint = TextEditingController(
      text: await prefs.getAs<String>(prefQuickemuApiEndpoint) ?? '',
    );
    final token = TextEditingController(
      text: await prefs.getAs<String>(prefQuickemuApiToken) ?? '',
    );
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.t('Remote API')),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: endpoint,
                decoration: InputDecoration(
                  labelText: ctx.t('Endpoint (host[:port])'),
                  hintText: '10.0.0.5:8490',
                  helperText: ctx.t(
                    'Run `quickemu-api --listen 0.0.0.0:8490 --token …` on the host, '
                    'or tunnel it: ssh -L 8490:127.0.0.1:8490 host',
                  ),
                  helperMaxLines: 3,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: token,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: ctx.t('Bearer token (optional)'),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.t('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.t('Save')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await prefs.set(prefQuickemuApiEndpoint, endpoint.text.trim());
    await prefs.set(prefQuickemuApiToken, token.text.trim());
    ref.invalidate(apiServiceProvider);
  }

  /// API keys for CLIs installed into guests by quickprovision — the
  /// keys live in the keyring (encrypted-file fallback when headless),
  /// are injected only into runs whose profile declares the var in
  /// `provision.env`, and never land in a TOML, argv or prefs file.
  /// Fields stay empty on screen: a "configured" mark is the only
  /// evidence a value exists — typing replaces, the clear icon deletes.
  Future<void> _editCliApiKeys() async {
    // Vars the VM-purpose catalogue (purposes.go needsEnv) can
    // declare — each labelled by the role that consumes it. The
    // runner only injects a var when the profile's provision.env
    // names it, so an unused key never reaches a guest.
    final vars = <(String, String)>{
      for (final p in devPurposes)
        for (final v in p.needsEnv) (v, p.id),
    }.toList()..sort((a, b) => a.$1.compareTo(b.$1));
    final store = SecretStore();
    final configured = <String, bool>{
      for (final (v, _) in vars)
        v: await store
            .lookupEntry(SecretStore.cliVarAttrs(v))
            .then((s) => s != null && s.isNotEmpty),
    };
    final controllers = {for (final (v, _) in vars) v: TextEditingController()};
    final cleared = <String>{};
    if (!mounted) return;
    final backend = await store.backend();
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(ctx.t('AI CLI API keys')),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  backend == SecretBackend.keyring
                      ? ctx.t(
                          'Stored in the system keyring — injected into provision runs that declare the variable.',
                        )
                      : backend == SecretBackend.file
                      ? ctx.t(
                          'Stored in the encrypted local vault — injected into provision runs that declare the variable.',
                        )
                      : ctx.t(
                          'No keyring or encrypted vault available — keys cannot be saved on this host.',
                        ),
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                for (final (v, label) in vars)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: controllers[v],
                            obscureText: true,
                            enabled: backend != SecretBackend.none,
                            decoration: InputDecoration(
                              labelText: label,
                              hintText: v,
                              helperText: cleared.contains(v)
                                  ? ctx.t('Will be removed')
                                  : (configured[v] ?? false)
                                  ? ctx.t('Configured — type to replace')
                                  : ctx.t('Not set'),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: ctx.t('Clear'),
                          icon: Icon(
                            Icons.delete_outline,
                            semanticLabel: ctx.t('Clear'),
                          ),
                          onPressed: backend == SecretBackend.none
                              ? null
                              : () => setState(() {
                                  controllers[v]!.clear();
                                  cleared.add(v);
                                }),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(ctx.t('Cancel')),
            ),
            FilledButton(
              onPressed: backend == SecretBackend.none
                  ? null
                  : () => Navigator.of(ctx).pop(true),
              child: Text(ctx.t('Save')),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    for (final (v, _) in vars) {
      final text = controllers[v]!.text.trim();
      if (cleared.contains(v)) {
        await store.clearEntry(SecretStore.cliVarAttrs(v));
      } else if (text.isNotEmpty) {
        await store.storeEntry(
          'Quickgui CLI key $v',
          SecretStore.cliVarAttrs(v),
          text,
        );
      }
    }
  }

  /// PLAT-06 in-app profile picker: lists on-disk profiles and a
  /// create row, then delegates to [profileSwitchProvider] — the real
  /// implementation relaunches the app with the env var set.
  Future<void> _showProfilePicker(BuildContext context) async {
    final profile = ref.read(profileProvider);
    final picked = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(dialogContext.t('Switch profile')),
        children: [
          for (final name in <String?>[null, ...profile.names])
            ListTile(
              title: Text(name ?? dialogContext.t('Default profile')),
              subtitle: name == null
                  ? Text(dialogContext.t('Shared data root'))
                  : null,
              trailing: name == profile.active ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(dialogContext, name),
            ),
          const Divider(),
          SimpleDialogOption(
            onPressed: () async {
              final name = await showValidatedTextDialog<SnapshotTagError>(
                context: dialogContext,
                title: dialogContext.t('New profile'),
                label: dialogContext.t('Profile name'),
                confirmLabel: dialogContext.t('Create'),
                initialValue: '',
                // Same [A-Za-z0-9._-]+ rule the env resolver enforces.
                dirty: SnapshotTagInput.dirty,
                message: (c, e) => switch (e) {
                  SnapshotTagError.empty => c.t('Required'),
                  _ => c.t('Letters, digits, dot, dash, underscore only'),
                },
              );
              if (name != null && dialogContext.mounted) {
                Navigator.pop(dialogContext, name);
              }
            },
            child: Row(
              children: [
                const Icon(Icons.add),
                const SizedBox(width: 12),
                Text(dialogContext.t('New profile…')),
              ],
            ),
          ),
        ],
      ),
    );
    if (picked == profile.active || !mounted) return;
    if (picked != null && !RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(picked)) {
      return; // validated dialog should prevent this — belt & braces
    }
    await ref.read(profileSwitchProvider)(picked);
  }

  @override
  void dispose() {
    _searchFocus.dispose();
    super.dispose();
  }

  (String, List<(String, Widget)>) _appearanceSection() {
    final settings = ref.watch(settingsProvider);
    final settingsCtl = ref.read(settingsProvider.notifier);
    return (
      context.t('Appearance'),
      [
        (
          'dark mode theme appearance',
          SwitchListTile(
            title: Text(context.t('Use dark mode')),
            subtitle: Text(context.t('Applies immediately')),
            value: settings.darkMode,
            onChanged: (v) => settingsCtl.setDarkMode(enabled: v),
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
                final folder = await FilePicker.getDirectoryPath(
                  dialogTitle: context.t('Pick a folder'),
                );
                if (folder != null && folder.isNotEmpty) {
                  await ref.read(workingDirectoryProvider.notifier).set(folder);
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
            trailing: TextButton(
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
              child: Text(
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
            trailing: TextButton(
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
              child: Text(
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
            trailing: TextButton(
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
              child: Text(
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
              ],
              onChanged: (v) {
                if (v != null) prefsCtl.setRefreshIntervalSeconds(v);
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
              ],
              onChanged: (v) {
                if (v != null) prefsCtl.setIdlePauseMinutes(v);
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
            title: Text(context.t('Notify when downloads finish')),
            subtitle: Text(context.t('Applies immediately')),
            value: prefs.notifyOnComplete,
            onChanged: prefsCtl.setNotifyOnComplete,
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
              await const AppAutostart().setEnabled(v);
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
            title: const Text('Quickgui'),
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
            onTap: _showReport,
          ),
        ),
        (
          'keyboard shortcuts hotkeys',
          ListTile(
            leading: const Icon(Icons.keyboard),
            title: Text(context.t('Keyboard shortcuts')),
            onTap: () => ShortcutsDialog.show(context),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);

    final prefs = ref.watch(uiPreferencesProvider);

    // Sections as (header, restore scope, [(search keywords, tile)]) —
    // a header stays hidden when none of its tiles match the query.
    // UX-006: scoped sections get a per-section restore button.
    final sections = <(String, _SettingsScope?, List<(String, Widget)>)>[
      for (final (section, scope) in [
        (_appearanceSection(), _SettingsScope.appearance),
        (_vmsSection(), _SettingsScope.vms),
        (_quickemuSection(), null),
        (_behaviourSection(), _SettingsScope.behaviour),
        (_aboutSection(), null),
      ])
        (section.$1, scope, section.$2),
    ];
    final query = _search.trim().toLowerCase();
    return Scaffold(
      appBar: AppBar(
        title: Text(context.t('Settings')),
        actions: [
          // SET-101: granular restore — a preview lists exactly which
          // settings differ from defaults before anything is reset.
          IconButton(
            tooltip: context.t('Restore defaults'),
            icon: Icon(
              Icons.restore,
              semanticLabel: context.t('Restore defaults'),
            ),
            onPressed: () => _restoreDefaults(settings, prefs),
          ),
        ],
      ),
      body: CallbackShortcuts(
        // Keyboard parity: Ctrl+F jumps straight to the search field.
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyF, control: true):
              _searchFocus.requestFocus,
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              focusNode: _searchFocus,
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search),
                hintText: context.t('Search settings'),
                border: const OutlineInputBorder(),
                suffixIcon: _search.isEmpty
                    ? null
                    : IconButton(
                        tooltip: context.t('Clear search'),
                        icon: Icon(
                          Icons.clear,
                          semanticLabel: context.t('Clear search'),
                        ),
                        onPressed: () => setState(() => _search = ''),
                      ),
              ),
              onChanged: (v) => setState(() => _search = v),
            ),
            const SizedBox(height: 8),
            for (final (header, scope, items) in sections)
              if (query.isEmpty ||
                  items.any((e) => e.$1.toLowerCase().contains(query))) ...[
                Row(
                  children: [
                    Expanded(child: SectionHeader(header)),
                    if (scope != null)
                      IconButton(
                        tooltip: context.t(
                          'Restore {0} defaults',
                          args: [header],
                        ),
                        icon: Icon(
                          Icons.restore,
                          size: 18,
                          semanticLabel: context.t(
                            'Restore {0} defaults',
                            args: [header],
                          ),
                        ),
                        onPressed: () =>
                            _restoreDefaults(settings, prefs, scope: scope),
                      ),
                  ],
                ),
                for (final (keywords, item) in items)
                  if (query.isEmpty || keywords.toLowerCase().contains(query))
                    item,
                const Divider(),
              ],
            _vmNotificationSection(context),
            Padding(
              padding: const EdgeInsets.all(16),
              child: RichText(
                textAlign: TextAlign.center,
                text: TextSpan(
                  // Not DefaultTextStyle.of(context): this context is the
                  // page's own element, above the Scaffold's Material, so
                  // it resolves the WidgetsApp fallback style (48px
                  // monospace) instead of the body style.
                  style: Theme.of(context).textTheme.bodySmall,
                  children: [
                    const TextSpan(
                      text: 'Authors\n',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    _link('Yannick Mauray', 'https://github.com/ymauray'),
                    const TextSpan(text: ', '),
                    _link('Mark Johnson', 'https://github.com/marxjohnson'),
                    const TextSpan(text: ', '),
                    _link('Martin Wimpress', 'https://wimpysworld.io'),
                    const TextSpan(text: ', '),
                    _link(
                      'Alejandro Santiago Félix (@alesanfe)',
                      'https://github.com/alesanfe',
                    ),
                    TextSpan(text: '\n© 2021 - ${DateTime.now().year} '),
                    _link(
                      'Quickemu Project',
                      'https://github.com/quickemu-project',
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
