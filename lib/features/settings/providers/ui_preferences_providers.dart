import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/features/settings/domain/ui_preferences.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

/// Loads and persists [UiPreferences] through the preference store.
class UiPreferencesController extends Notifier<UiPreferences> {
  /// The initial load kicked off by [build] — mutations await it or
  /// they compute from the default state and the in-flight load then
  /// overwrites the change.
  Future<void>? _loaded;

  @override
  UiPreferences build() {
    _loaded = _load();
    return const UiPreferences();
  }

  Future<void> _load() async {
    try {
      await _loadUnsafe();
    } catch (_) {
      // Preference hydration is best-effort — defaults already
      // populated by build(); a corrupt store must not reach the zone.
    }
  }

  Future<void> _loadUnsafe() async {
    final prefs = ref.read(preferencesRepositoryProvider);
    state = UiPreferences(
      refreshIntervalSeconds:
          await prefs.getAs<int>(prefRefreshIntervalSeconds) ?? 5,
      preferredViewer: await prefs.getAs<String>(prefPreferredViewer) ?? '',
      notifyOnDownloadEnd:
          await prefs.getAs<bool>(prefNotifyOnComplete) ?? true,
      confirmRiskyActions:
          await prefs.getAs<bool>(prefConfirmRiskyActions) ?? true,
      advancedConfig: await prefs.getAs<bool>(prefAdvancedConfig) ?? false,
      vmDefaultRam: await prefs.getAs<String>(prefVmDefaultRam) ?? '',
      vmDefaultCpuCores: await prefs.getAs<String>(prefVmDefaultCpuCores) ?? '',
      vmDefaultDiskSize: await prefs.getAs<String>(prefVmDefaultDiskSize) ?? '',
      fontScale: await prefs.getAs<double>(prefFontScale) ?? 1.0,
      highContrast: await prefs.getAs<bool>(prefHighContrast) ?? false,
      liveThumbnails: await prefs.getAs<bool>(prefLiveThumbnails) ?? true,
      idlePauseMinutes: await prefs.getAs<int>(prefIdlePauseMinutes) ?? 0,
      activityRetentionDays:
          await prefs.getAs<int>(prefActivityRetentionDays) ?? 30,
      activityMaxEntries: await prefs.getAs<int>(prefActivityMaxEntries) ?? 100,
    );
  }

  Future<void> _ensureLoaded() async {
    try {
      await _loaded;
    } catch (_) {}
  }

  Future<void> _mutate(UiPreferences Function(UiPreferences) f) async {
    await _ensureLoaded();
    await _save(f(state));
  }

  Future<void> setRefreshIntervalSeconds(int seconds) =>
      _mutate((s) => s.copyWith(refreshIntervalSeconds: seconds));

  Future<void> setPreferredViewer(String viewer) =>
      _mutate((s) => s.copyWith(preferredViewer: viewer));

  Future<void> setNotifyOnDownloadEnd(bool enabled) =>
      _mutate((s) => s.copyWith(notifyOnDownloadEnd: enabled));

  Future<void> setConfirmRiskyActions(bool enabled) =>
      _mutate((s) => s.copyWith(confirmRiskyActions: enabled));

  Future<void> setAdvancedConfig(bool enabled) =>
      _mutate((s) => s.copyWith(advancedConfig: enabled));

  Future<void> setVmDefaultRam(String value) =>
      _mutate((s) => s.copyWith(vmDefaultRam: value.trim()));

  Future<void> setVmDefaultCpuCores(String value) =>
      _mutate((s) => s.copyWith(vmDefaultCpuCores: value.trim()));

  Future<void> setVmDefaultDiskSize(String value) =>
      _mutate((s) => s.copyWith(vmDefaultDiskSize: value.trim()));

  Future<void> setFontScale(double scale) =>
      _mutate((s) => s.copyWith(fontScale: scale.clamp(0.5, 3.0)));

  Future<void> setHighContrast(bool enabled) =>
      _mutate((s) => s.copyWith(highContrast: enabled));

  Future<void> setLiveThumbnails(bool enabled) =>
      _mutate((s) => s.copyWith(liveThumbnails: enabled));

  Future<void> setIdlePauseMinutes(int minutes) =>
      _mutate((s) => s.copyWith(idlePauseMinutes: minutes));

  Future<void> setActivityRetentionDays(int days) =>
      _mutate((s) => s.copyWith(activityRetentionDays: days));

  Future<void> setActivityMaxEntries(int entries) =>
      _mutate((s) => s.copyWith(activityMaxEntries: entries));

  Future<void> _save(UiPreferences next) async {
    state = next;
    final prefs = ref.read(preferencesRepositoryProvider);
    await prefs.set(prefRefreshIntervalSeconds, next.refreshIntervalSeconds);
    await prefs.set(prefPreferredViewer, next.preferredViewer);
    await prefs.set(prefNotifyOnComplete, next.notifyOnDownloadEnd);
    await prefs.set(prefConfirmRiskyActions, next.confirmRiskyActions);
    await prefs.set(prefAdvancedConfig, next.advancedConfig);
    await prefs.set(prefVmDefaultRam, next.vmDefaultRam);
    await prefs.set(prefVmDefaultCpuCores, next.vmDefaultCpuCores);
    await prefs.set(prefVmDefaultDiskSize, next.vmDefaultDiskSize);
    await prefs.set(prefFontScale, next.fontScale);
    await prefs.set(prefHighContrast, next.highContrast);
    await prefs.set(prefLiveThumbnails, next.liveThumbnails);
    await prefs.set(prefIdlePauseMinutes, next.idlePauseMinutes);
    await prefs.set(prefActivityRetentionDays, next.activityRetentionDays);
    await prefs.set(prefActivityMaxEntries, next.activityMaxEntries);
  }
}

/// UI behaviour preferences; defaults until the persisted values load.
final uiPreferencesProvider =
    NotifierProvider<UiPreferencesController, UiPreferences>(
      UiPreferencesController.new,
    );
