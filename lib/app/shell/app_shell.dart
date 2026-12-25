import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';

import 'package:desktop_notifications/desktop_notifications.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

import 'package:quickgui/features/activity/application/download_notification_policy.dart';
import 'package:quickgui/features/diagnostics/application/ports/host_probe.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/shared/layout/app_breakpoints.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/machines/application/structured_action.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/features/notifications/providers/notification_providers.dart';
import 'package:quickgui/app/router/app_router.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/app/telemetry/metrics_sampler.dart';
import 'package:quickgui/features/settings/domain/ui_preferences.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/features/settings/providers/ui_preferences_providers.dart';
import 'package:quickgui/infrastructure/quickemu/vm_event_log.dart';
import 'package:quickgui/infrastructure/tray/app_tray.dart';
import 'package:quickgui/shared/providers/window_visibility_provider.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:quickgui/shared/widgets/dependency_warning.dart';
import 'package:quickgui/shared/widgets/shortcuts_dialog.dart';
import 'package:quickgui/shared/components/atoms/dialog_cancel_button.dart';

/// Persistent application shell: a NavigationRail on wide windows and a
/// NavigationBar on narrow ones, hosting the main sections.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({required this.shell, super.key});

  final StatefulNavigationShell shell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

// WindowListener is a class, not a mixin — the package API requires
// mixing it in anyway (documented pattern).
// ignore: prefer_mixin
class _AppShellState extends ConsumerState<AppShell> with WindowListener {
  // desktop_notifications talks to a Linux session D-Bus; on other
  // platforms constructing the client throws (no UID).
  final NotificationsClient? _notificationsClient = Platform.isLinux
      ? NotificationsClient()
      : null;
  final DownloadNotificationPolicy _notificationPolicy =
      DownloadNotificationPolicy();
  AppTray? _tray;

  /// Whether the system tray actually came up — close-to-tray is only
  /// honoured when it did: hiding the window with no tray to restore
  /// it would strand the app invisible with no way back.
  bool _trayReady = false;

  @override
  void initState() {
    super.initState();
    if (Platform.isLinux || Platform.isMacOS || Platform.isWindows) {
      windowManager.addListener(this);
      unawaited(_setPreventClose(true));
    }
    // QGUI-P1-064 session restore: track the top-level branch so a
    // later launch can reopen where the user was. The router delegate
    // notifies on every navigation — rail taps, in-page context.go
    // calls and deep links alike.
    _routerDelegate = ref.read(appRouterProvider).routerDelegate;
    _routerDelegate?.addListener(_persistRoute);
    // QGUI-P1-074: diagnostic metrics sampling — opt-in and zero-cost
    // when QUICKGUI_PERF is unset, so the call is unconditional.
    MetricsSampler.install(ref);
  }

  /// Saved at initState because dispose() cannot touch ref — the
  /// listener must detach with the same object it attached to.
  GoRouterDelegate? _routerDelegate;

  /// Writes the current top-level branch as the session route.
  /// Skips branches that are not meaningful restore targets (settings,
  /// diagnostics) and never throws — a failed pref write must not
  /// disturb navigation.
  void _persistRoute() {
    try {
      final uri = ref
          .read(appRouterProvider)
          .routeInformationProvider
          .value
          .uri;
      final segs = uri.pathSegments;
      if (segs.isEmpty) return;
      if (!initialViewChoices.contains(segs.first)) return;
      unawaited(
        ref.read(preferencesRepositoryProvider).set(prefLastRoute, segs.first),
      );
    } catch (_) {}
  }

  /// MissingPluginException in tests — the plugin is absent there.
  /// A plain async method (not `Future(...)`) so no Timer is scheduled.
  Future<void> _setPreventClose(bool value) async {
    try {
      await windowManager.setPreventClose(value);
    } catch (_) {}
  }

  @override
  void dispose() {
    _routerDelegate?.removeListener(_persistRoute);
    if (Platform.isLinux || Platform.isMacOS || Platform.isWindows) {
      windowManager.removeListener(this);
      unawaited(_setPreventClose(false));
    }
    unawaited(_tray?.dispose() ?? Future.value());
    _notificationsClient?.close();
    super.dispose();
  }

  /// QA-05 backpressure: minimized window → pollers (metrics
  /// sampler) skip their work — a stats poll nobody can see only
  /// costs QMP round-trips. (window_manager 0.2.x exposes no
  /// hide/show events — minimize is the observable hidden state.)
  @override
  void onWindowMinimize() =>
      ref.read(windowHiddenProvider.notifier).apply(hidden: true);

  @override
  void onWindowRestore() =>
      ref.read(windowHiddenProvider.notifier).apply(hidden: false);

  @override
  void onWindowFocus() =>
      ref.read(windowHiddenProvider.notifier).apply(hidden: false);

  /// LIFE-04: intercept window close while VMs run — offer
  /// "suspend to disk & quit" so no guest state is lost, plus the
  /// honest quit/cancel alternatives.
  /// Reentrancy guard for the close flow. Close events can overlap —
  /// a tray Quit arriving while the protection dialog is still open
  /// requests another close, and without the guard each event stacks
  /// its own dialog (or worse, one invocation hides to the tray while
  /// the other is asking whether to suspend). The first invocation
  /// owns the decision; later ones are dropped — the user can simply
  /// close again once it resolves.
  bool _closeInProgress = false;

  @override
  Future<void> onWindowClose() async {
    if (_closeInProgress) return;
    _closeInProgress = true;
    try {
      await _handleWindowClose();
    } finally {
      _closeInProgress = false;
    }
  }

  Future<void> _handleWindowClose() async {
    // A tray Quit is a real quit even when close-to-tray is enabled —
    // consume the intent first so a cancelled protection dialog never
    // poisons later window closes.
    final forceQuit = _forceQuit;
    _forceQuit = false;
    // QGUI-P1-064 close behaviour: hide to the tray instead of
    // quitting. Without a working tray the preference degrades to the
    // normal close rather than stranding the app invisible.
    final closeToTray = shouldHideToTray(
      preference: ref.read(uiPreferencesProvider).closeToTray,
      trayReady: _trayReady,
      forceQuit: forceQuit,
    );
    if (closeToTray) {
      try {
        await windowManager.hide();
        return;
      } catch (_) {
        // A hide failure falls through to the normal close path —
        // worse to keep the user trapped in a window they asked to
        // close than to quit against the preference.
      }
    }
    final running = await _runningVms();
    if (running.isEmpty || !mounted) {
      await windowManager.destroy();
      return;
    }
    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(
          context.t(
            '{0} machine(s) still running',
            args: ['${running.length}'],
          ),
        ),
        content: Text(
          context.t(
            'Suspend them to disk before quitting, or quit anyway? '
            'Quitting leaves the guests running in the background.',
          ),
        ),
        actions: [
          const DialogCancelButton(result: 'cancel'),
          TextButton(
            onPressed: () => Navigator.pop(context, 'quit'),
            child: Text(context.t('Quit anyway')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'suspend'),
            child: Text(context.t('Suspend & quit')),
          ),
        ],
      ),
    );
    if (!mounted || choice == 'cancel' || choice == null) return;
    if (choice == 'suspend') {
      unawaited(
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            content: Row(
              children: [
                const CircularProgressIndicator(),
                const SizedBox(width: 16),
                Text(context.t('Saving VM state…')),
              ],
            ),
          ),
        ),
      );
      for (final conf in running) {
        try {
          await runVmAction(ref.read(backendProvider), 'suspend', [
            '--vm',
            conf,
            '--suspend',
          ]);
        } catch (_) {
          /* best-effort — the journal records failures */
        }
      }
    }
    await windowManager.destroy();
  }

  /// Set when the tray's Quit entry requests a real exit — the next
  /// window close must run the full protection flow instead of hiding
  /// to the tray it came from.
  bool _forceQuit = false;

  /// Tray Quit means "quit the app", full stop — never a hide. With
  /// machines running the protection dialog needs a visible window, so
  /// it is shown and focused before the close request; with nothing
  /// running the destroy is direct and the window never flashes.
  Future<void> _requestQuitFromTray() async {
    _forceQuit = true;
    try {
      final running = await _runningVms();
      if (running.isEmpty) {
        await windowManager.destroy();
        return;
      }
      try {
        await windowManager.show();
        await windowManager.focus();
      } catch (_) {
        // A window that cannot be shown still deserves the close
        // attempt — the alternative is trapping the user in a quit
        // they asked for.
      }
      await windowManager.close();
    } catch (_) {
      // A failed quit request must not wedge the flag: clear it so a
      // later window close behaves normally.
      _forceQuit = false;
    }
  }

  /// Conf paths of VMs with a live pidfile under any library pool
  /// (`<pool>/<name>/<name>.pid`) — STO-04 pools beyond the primary
  /// working dir count too, and actions need the conf path, not a
  /// bare name the backend cannot resolve outside the primary pool.
  Future<List<String>> _runningVms() async {
    List<String> dirs;
    try {
      dirs = (await ref.read(libraryPoolsProvider.future))
          .map((pool) => pool.path)
          .toList();
    } catch (_) {
      dirs = const [];
    }
    if (dirs.isEmpty) {
      final wd = ref.read(workingDirectoryProvider);
      if (wd.isEmpty) return const [];
      dirs = [wd];
    }
    return await runningVmConfs(dirs, ref.read(hostProbeProvider));
  }

  /// Fires a desktop notification when a download reaches a terminal
  /// state. The activity history is the canonical record — each finished
  /// op appears there exactly once, so dedupe by id and notify only the
  /// new entries. Honours the "notify when downloads finish" preference.
  void _onActivityChanged() {
    final client = _notificationsClient;
    if (client == null) return;
    if (!ref.read(uiPreferencesProvider).notifyOnDownloadEnd) return;
    for (final entry in _notificationPolicy.pending(
      ref.read(activityProvider).history,
    )) {
      final (title, body) = switch (entry.status) {
        OperationStatus.succeeded => (
          context.t('Download finished.'),
          context.t('Download of {0} has completed.', args: [entry.target]),
        ),
        OperationStatus.cancelled => (
          context.t('Download cancelled'),
          context.t('Download of {0} has been canceled.', args: [entry.target]),
        ),
        OperationStatus.failed => (
          context.t('Download failed'),
          context.t('Download of {0} has failed.', args: [entry.target]),
        ),
        _ => (null, null),
      };
      if (title == null || body == null) continue;
      // Notifications are best-effort: a missing session bus
      // (headless/SSH/container) must not break the app. The client
      // reports D-Bus errors through an internal stream, so a guarded
      // zone is needed on top of the try/catch.
      unawaited(
        runZonedGuarded(() async {
          try {
            await client.notify(
              title,
              body: body,
              appName: 'Quickgui',
              expireTimeoutMs: 10000 /* 10 seconds */,
            );
          } catch (_) {}
        }, (_, _) {}),
      );
    }
  }

  /// Fires a desktop notification for backend journal events (QG-080):
  /// VM started/stopped/crashed, operation outcomes, snapshot/backup
  /// Notification title msgid → localized text. Literal `context.t()`
  /// arms keep every msgid visible to the i18n extractor — the policy
  /// produces msgids, it cannot translate them itself.
  static String _notifyTitle(BuildContext context, String msgid) =>
      switch (msgid) {
        'Machine started' => context.t('Machine started'),
        'Machine stopped' => context.t('Machine stopped'),
        'Machine crashed' => context.t('Machine crashed'),
        'Machine paused' => context.t('Machine paused'),
        'Machine resumed' => context.t('Machine resumed'),
        'Machine deleted' => context.t('Machine deleted'),
        'Operation finished' => context.t('Operation finished'),
        'Operation failed' => context.t('Operation failed'),
        'Snapshot finished' => context.t('Snapshot finished'),
        'Backup problem' => context.t('Backup problem'),
        'Guest agent lost' => context.t('Guest agent lost'),
        'Low disk space' => context.t('Low disk space'),
        _ => msgid,
      };

  /// Notification body msgid → localized text (`{0}` args preserved).
  static String _notifyBody(
    BuildContext context,
    String msgid,
    List<String> args,
  ) => switch (msgid) {
    '{0} stopped unexpectedly. Open Activity for details.' => context.t(
      '{0} stopped unexpectedly. Open Activity for details.',
      args: args,
    ),
    'The host is running low on disk space.' => context.t(
      'The host is running low on disk space.',
    ),
    '{0}' => context.t('{0}', args: args),
    _ => context.t(msgid, args: args),
  };

  /// results, guest-agent loss and low disk space. The policy filters
  /// and groups before anything reaches the desktop (QG-081).
  void _onVmEvent(VmEvent event) {
    final client = _notificationsClient;
    if (client == null) return;
    final request = ref
        .read(vmNotificationPolicyProvider)
        .decide(
          event,
          ref.read(notificationSettingsProvider),
          clock.now().millisecondsSinceEpoch,
        );
    if (request == null) return;
    unawaited(
      runZonedGuarded(() async {
        try {
          await client.notify(
            _notifyTitle(context, request.titleKey),
            body: _notifyBody(context, request.bodyKey, request.bodyArgs),
            appName: 'Quickgui',
            expireTimeoutMs: request.urgent ? 30000 : 10000,
          );
        } catch (_) {}
      }, (_, _) {}),
    );
  }

  String? _lastTitle;

  /// WCAG 2.4.2: the window title names the active section so
  /// task-switchers, AT and window lists announce where the user is.
  void _syncWindowTitle(BuildContext context, int selected) {
    final destinations = _destinations(context);
    final label = selected < destinations.length
        ? destinations[selected].label
        : 'Quickgui';
    final title = '$label — Quickgui';
    if (title == _lastTitle) return;
    _lastTitle = title;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(windowManager.setTitle(title));
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Tray labels need a Localizations context, unavailable in initState.
    _tray ??= AppTray(
      onRefresh: () {
        ref.invalidate(vmLibraryProvider);
        ref.invalidate(backendInventoryProvider);
      },
      onQuit: _requestQuitFromTray,
      showLabel: context.t('Show QuickGUI'),
      refreshLabel: context.t('Refresh'),
      quitLabel: context.t('Quit'),
    )..init().then((ready) => _trayReady = ready).ignore();
    // best-effort — failure leaves the app tray-less
  }

  List<({IconData icon, String label, bool badge})> _destinations(
    BuildContext context,
  ) => [
    (icon: Icons.home_outlined, label: context.t('Home'), badge: false),
    (icon: Icons.computer, label: context.t('Machines'), badge: false),
    (icon: Icons.add_circle_outline, label: context.t('Create'), badge: false),
    (icon: Icons.auto_awesome, label: context.t('Automation'), badge: false),
    (icon: Icons.notifications_none, label: context.t('Activity'), badge: true),
    (
      icon: Icons.health_and_safety,
      label: context.t('Diagnostics'),
      badge: false,
    ),
    (icon: Icons.settings, label: context.t('Settings'), badge: false),
  ];

  void _go(int index) => widget.shell.goBranch(
    index,
    initialLocation: index == widget.shell.currentIndex,
  );

  Widget _activityIcon(IconData icon) {
    final running = ref.watch(runningOperationsProvider);
    return Badge.count(
      count: running,
      isLabelVisible: running > 0,
      child: Icon(icon),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(activityProvider, (_, _) => _onActivityChanged());
    ref.listen(vmEventsProvider, (_, next) {
      final event = next.asData?.value;
      if (event != null) _onVmEvent(event);
    });
    final destinations = _destinations(context);
    final selected = widget.shell.currentIndex;
    _syncWindowTitle(context, selected);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = AppBreakpoints.isMediumUp(constraints.maxWidth);
        final expanded = AppBreakpoints.isWide(constraints.maxWidth);
        // Title exposes the section name to semantics/task switchers;
        // _syncWindowTitle mirrors it on the native window chrome.
        final body = Title(
          title: selected < destinations.length
              ? destinations[selected].label
              : 'Quickgui',
          color: Theme.of(context).colorScheme.primary,
          child: Column(
            children: [
              const DependencyWarning(),
              Expanded(child: widget.shell),
            ],
          ),
        );
        // Ctrl+1..N jumps between the sections from anywhere in the
        // app — section keys are not consumed by text fields, so they
        // bubble up to this root-level binding.
        return CallbackShortcuts(
          bindings: {
            for (final (i, _) in destinations.indexed)
              SingleActivator(
                LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i),
                control: true,
              ): () =>
                  _go(i),
            const SingleActivator(LogicalKeyboardKey.f1): () =>
                ShortcutsDialog.show(context),
          },
          child: Scaffold(
            body: wide
                ? Row(
                    children: [
                      NavigationRail(
                        selectedIndex: selected,
                        onDestinationSelected: _go,
                        extended: expanded,
                        labelType: expanded
                            ? NavigationRailLabelType.none
                            : NavigationRailLabelType.all,
                        leading: Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Image.asset(
                            'assets/images/logo_pink.png',
                            height: 48,
                            semanticLabel: 'Quickgui',
                          ),
                        ),
                        destinations: [
                          for (final (_, d) in destinations.indexed)
                            NavigationRailDestination(
                              icon: d.badge
                                  ? _activityIcon(d.icon)
                                  : Icon(d.icon),
                              label: Text(d.label),
                            ),
                        ],
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(child: body),
                    ],
                  )
                : body,
            bottomNavigationBar: wide
                ? null
                : NavigationBar(
                    selectedIndex: selected,
                    onDestinationSelected: _go,
                    destinations: [
                      for (final (_, d) in destinations.indexed)
                        NavigationDestination(
                          icon: d.badge ? _activityIcon(d.icon) : Icon(d.icon),
                          label: d.label,
                        ),
                    ],
                  ),
          ),
        );
      },
    );
  }
}

/// Scans each pool dir for `<name>/<name>.pid` files whose pid is
/// alive and returns the matching `<pool>/<name>.conf` paths. A dir
/// without a sibling `.conf` is not a VM entry and is skipped.
/// Quit-path decision shared by the window close handler and
/// unit-tested directly: hide to the tray only when the user asked
/// for it AND the tray exists AND this close is not a tray-initiated
/// real quit. The force-quit case matters because a bare destroy
/// would bypass the running-machines protection dialog entirely.
bool shouldHideToTray({
  required bool preference,
  required bool trayReady,
  required bool forceQuit,
}) => preference && trayReady && !forceQuit;

Future<List<String>> runningVmConfs(
  Iterable<String> poolDirs,
  HostProbe probe,
) async {
  final out = <String>[];
  for (final dir in poolDirs) {
    // Pools were existence-checked when resolved, but this scan runs
    // at window-close — a library dir removed mid-session must not
    // throw out of onWindowClose and strand the window open.
    final List<FileSystemEntity> entries;
    try {
      entries = Directory(dir).listSync();
    } on FileSystemException {
      continue;
    }
    for (final e in entries) {
      if (e is! Directory) continue;
      final name = p.basename(e.path);
      final pidFile = File('${e.path}/$name.pid');
      if (!pidFile.existsSync()) continue;
      // A torn/unreadable pidfile (permissions, a directory named
      // *.pid) must not abort the close-time scan either.
      final int? pid;
      try {
        pid = int.tryParse(pidFile.readAsStringSync().trim());
      } on FileSystemException {
        continue;
      }
      // Identity, not just liveness: a recycled pid running someone
      // else's process must not hold the close-protection dialog
      // hostage for a VM that is long dead.
      if (pid == null || !await probe.isVmProcess(pid, name)) continue;
      final conf = p.join(dir, '$name.conf');
      if (File(conf).existsSync()) out.add(conf);
    }
  }
  return out;
}
