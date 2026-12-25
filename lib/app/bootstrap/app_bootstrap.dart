import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:quickgui/app/app.dart';
import 'package:quickgui/app/app_version.dart';
import 'package:quickgui/app/router/app_router.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/features/downloads/application/download_cache_cleanup.dart';
import 'package:quickgui/features/settings/domain/ui_preferences.dart';
import 'package:quickgui/app/localization/supported_locales.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/catalog/application/load_catalog.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/settings/application/load_settings.dart';
import 'package:quickgui/features/settings/domain/settings_state.dart';
import 'package:quickgui/features/settings/providers/settings_providers.dart';
import 'package:quickgui/core/result/result.dart';
import 'package:quickgui/app/bootstrap/perf_reporter.dart';
import 'package:quickgui/features/settings/application/ports/preferences_repository.dart';
import 'package:quickgui/infrastructure/app_paths.dart';
import 'package:quickgui/core/logging/file_log_sink.dart';
import 'package:quickgui/core/logging/app_logging.dart';
import 'package:quickgui/infrastructure/settings/json_preferences_repository.dart';
import 'package:quickgui/infrastructure/settings/shared_preferences_repository.dart';
import 'package:quickgui/infrastructure/process/host_process.dart';
import 'package:quickgui/infrastructure/process/system_process_runner.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_backend.dart';
import 'package:quickgui/features/catalog/infrastructure/os_icon_assets.dart';

/// Boots the app: window setup, backend probing, catalogue/icons preload,
/// persisted settings load and finally `runApp` with all DI overrides.
Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  PerfReporter.install();

  // OBS-1801: persist structured logs under the app-data dir so they
  // survive restarts. Best-effort — a read-only home disables file
  // logging silently inside FileLogSink.
  LogStore.sink = FileLogSink(
    File(p.join(appDataDir(), 'logs', 'quickgui.log')),
  ).add;

  // Only a minimum size is enforced; the window stays resizable so lists,
  // dialogs and the config editor can use larger screens.
  await windowManager.ensureInitialized();
  final windowOptions = WindowOptions(
    minimumSize: Platform.isMacOS
        ? const Size(692 + 2, 580 + 30)
        : const Size(692, 580),
  );
  await windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.show();
    await windowManager.focus();
  });

  var foundQuickGet = await runHost('which', ['quickget']);
  // Apps launched from Finder/desktop environments have a minimal PATH that
  // usually excludes the Homebrew prefixes, so check them explicitly.
  if (foundQuickGet.exitCode != 0) {
    for (final dir in ['/opt/homebrew/bin', '/usr/local/bin']) {
      if (File('$dir/quickget').existsSync()) {
        Platform.environment['PATH'] =
            '$dir:${Platform.environment['PATH'] ?? ''}';
        foundQuickGet = await runHost('which', ['quickget']);
        break;
      }
    }
  }
  // quickget and quickemu ship together; check both in case of a broken
  // or partial installation.
  final backend = QuickemuBackend(SystemProcessRunner());
  final foundQuickemu = await runHost('which', ['quickemu']);
  Future<List<OperatingSystem>>? osCatalogue;
  var osIcons = const <String, String>{};
  if (foundQuickGet.exitCode == 0 && foundQuickemu.exitCode == 0) {
    osCatalogue = loadOperatingSystems(backend);
    osIcons = await loadOsIcons();
    try {
      AppVersion.packageInfo = await PackageInfo.fromPlatform();
    } catch (e) {
      debugPrint('Warning: Could not get package info: $e');
    }
  }

  // Load persisted settings before the first frame so theme and locale
  // are correct immediately (no FutureBuilder flash in App).
  // PLAT-06: with QUICKGUI_PROFILE set the prefs live under
  // profiles/<name>/ — the plugin cannot be redirected at runtime,
  // so a file-backed repository reads the same JSON layout there.
  final profile = Platform.environment['QUICKGUI_PROFILE'];
  final prefs = (profile != null && profile.isNotEmpty)
      ? JsonFilePreferencesRepository(
          File(p.join(appDataDir(), 'shared_preferences.json')),
        )
      : SharedPreferencesRepository() as PreferencesRepository;
  final loaded = await LoadSettings(
    prefs,
    supportedLocales: supportedLocales,
    systemLocale: Platform.localeName,
  )();
  final initialSettings = switch (loaded) {
    Ok(:final value) => value,
    _ => const SettingsState(),
  };
  // QGUI-P1-064: the initial view is read once here — the router
  // needs it synchronously, and a changed preference applies to the
  // next launch, which the settings tile says honestly. Session
  // restore wins over the static initial view when enabled — that is
  // precisely what the user asked it to do.
  // QGUI-P1-065 temp cleanup: stale partial downloads are pruned at
  // startup when the policy asks for it. Fire-and-forget — the scan
  // is small (cache entries are few) and startup must not wait on it.
  if ((await prefs.get(prefPartialDownloadCleanup)) == 'stale') {
    unawaited(
      Future(
        () => DownloadCacheCleanup.cleanStale(
          staleAfter: const Duration(days: 7),
        ),
      ),
    );
  }

  final initialView = resolveStartupView(
    configured: await prefs.get(prefInitialView),
    restoreEnabled: (await prefs.getAs<bool>(prefRestoreSession)) ?? false,
    lastRoute: await prefs.get(prefLastRoute),
  );
  runApp(
    ProviderScope(
      overrides: [
        backendProvider.overrideWith(
          (ref) => QuickemuBackend(
            SystemProcessRunner(),
            workingDirectory: () => ref.read(workingDirectoryProvider),
          ),
        ),
        catalogueSeedProvider.overrideWithValue(osCatalogue),
        osIconsProvider.overrideWithValue(osIcons),
        preferencesRepositoryProvider.overrideWithValue(prefs),
        initialViewProvider.overrideWithValue(initialView),
        initialSettingsProvider.overrideWithValue(initialSettings),
      ],
      child: const App(),
    ),
  );
}
