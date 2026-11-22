import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/features/settings/domain/ui_preferences.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

/// Loads and persists [UiPreferences] through the preference store.
class UiPreferencesController extends Notifier<UiPreferences> {
  @override
  UiPreferences build() {
    unawaited(_load());
    return const UiPreferences();
  }

  Future<void> _load() async {
    final prefs = ref.read(preferencesRepositoryProvider);
    state = UiPreferences(
      refreshIntervalSeconds:
          await prefs.getAs<int>(prefRefreshIntervalSeconds) ?? 5,
      preferredViewer: await prefs.getAs<String>(prefPreferredViewer) ?? '',
      notifyOnComplete: await prefs.getAs<bool>(prefNotifyOnComplete) ?? true,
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

  Future<void> setRefreshIntervalSeconds(int seconds) =>
      _save(state.copyWith(refreshIntervalSeconds: seconds));

  Future<void> setPreferredViewer(String viewer) =>
      _save(state.copyWith(preferredViewer: viewer));

  Future<void> setNotifyOnComplete(bool enabled) =>
      _save(state.copyWith(notifyOnComplete: enabled));

  Future<void> setConfirmRiskyActions(bool enabled) =>
      _save(state.copyWith(confirmRiskyActions: enabled));

  Future<void> setAdvancedConfig(bool enabled) =>
      _save(state.copyWith(advancedConfig: enabled));

  Future<void> setVmDefaultRam(String value) =>
      _save(state.copyWith(vmDefaultRam: value.trim()));

  Future<void> setVmDefaultCpuCores(String value) =>
      _save(state.copyWith(vmDefaultCpuCores: value.trim()));

  Future<void> setVmDefaultDiskSize(String value) =>
      _save(state.copyWith(vmDefaultDiskSize: value.trim()));

  Future<void> setFontScale(double scale) =>
      _save(state.copyWith(fontScale: scale.clamp(0.5, 3.0)));

  Future<void> setHighContrast(bool enabled) =>
      _save(state.copyWith(highContrast: enabled));

  Future<void> setLiveThumbnails(bool enabled) =>
      _save(state.copyWith(liveThumbnails: enabled));

  Future<void> setIdlePauseMinutes(int minutes) =>
      _save(state.copyWith(idlePauseMinutes: minutes));

  Future<void> setActivityRetentionDays(int days) =>
      _save(state.copyWith(activityRetentionDays: days));

  Future<void> setActivityMaxEntries(int entries) =>
      _save(state.copyWith(activityMaxEntries: entries));

  Future<void> _save(UiPreferences next) async {
    state = next;
    final prefs = ref.read(preferencesRepositoryProvider);
    await prefs.set(prefRefreshIntervalSeconds, next.refreshIntervalSeconds);
    await prefs.set(prefPreferredViewer, next.preferredViewer);
    await prefs.set(prefNotifyOnComplete, next.notifyOnComplete);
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
