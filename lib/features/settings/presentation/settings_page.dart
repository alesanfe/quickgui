import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';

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
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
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
import 'package:quickgui/shared/providers/secret_store_provider.dart';
import 'package:quickgui/features/machines/presentation/shared/pool_manager_dialog.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:quickgui/shared/widgets/scroll_dialog.dart';
import 'package:quickgui/shared/components/molecules/copy_chip.dart';
import 'package:quickgui/shared/components/atoms/section_header.dart';
import 'package:quickgui/shared/widgets/shortcuts_dialog.dart';
import 'package:quickgui/shared/components/molecules/filter_search_field.dart';
import 'package:quickgui/shared/components/atoms/labeled_icon_button.dart';
import 'package:quickgui/shared/components/atoms/dialog_cancel_button.dart';
import 'package:quickgui/core/result/result.dart';
import 'package:quickgui/features/settings/application/settings_backup_usecases.dart';
import 'package:quickgui/features/settings/application/load_settings.dart';
import 'package:quickgui/features/settings/domain/settings_backup.dart';
import 'package:quickgui/shared/widgets/bytes_formatter.dart';

part 'settings_panels.dart';
part 'settings_sections.dart';
part 'settings_report.dart';
part 'settings_updates.dart';
part 'settings_backup_panel.dart';

/// Full settings section: appearance, language and application
/// behaviour (refresh interval, preferred viewer, notifications,
/// confirmations, advanced configuration mode).
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key, this.autostart});

  /// PLAT-03: autostart backend — injectable so tests can gate the
  /// async toggle without touching the real `~/.config/autostart`.
  final AppAutostart? autostart;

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
  AppAutostart get _autostart => widget.autostart ?? const AppAutostart();
  bool get _autostartOn => _autostart.isEnabled;

  /// Remote-management settings: the quickemu-api endpoint on another
  /// host plus the bearer token. Saving re-probes the service so the
  /// tile subtitle reflects the new target immediately.
  Future<void> _editRemoteApi() async {
    final prefs = ref.read(preferencesRepositoryProvider);
    final endpoint = TextEditingController(
      text: await prefs.getAs<String>(prefQuickemuApiEndpoint) ?? '',
    );
    final token = TextEditingController(
      text: await ref.read(apiTokenStoreProvider).read() ?? '',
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
    await ref.read(apiTokenStoreProvider).write(token.text);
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
    final store = ref.read(secretStoreProvider);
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
            // ~25 key rows exceed any normal dialog height — the list
            // must scroll rather than overflow the flex.
            child: SingleChildScrollView(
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
                          LabeledIconButton(
                            icon: Icons.delete_outline,
                            label: ctx.t('Clear'),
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
        (_backupSection(), null),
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
          LabeledIconButton(
            icon: Icons.restore,
            label: context.t('Restore defaults'),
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
            FilterSearchField(
              focusNode: _searchFocus,
              hint: context.t('Search settings'),
              outlined: true,
              value: _search,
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
                    TextSpan(text: '\n© 2021 - ${clock.now().year} '),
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
