/// UI behaviour preferences persisted alongside the settings state.
/// Kept out of the freezed model so they can evolve without codegen.
class UiPreferences {
  const UiPreferences({
    this.refreshIntervalSeconds = 5,
    this.preferredViewer = '',
    this.notifyOnDownloadEnd = true,
    this.confirmRiskyActions = true,
    this.advancedConfig = false,
    this.vmDefaultRam = '',
    this.vmDefaultCpuCores = '',
    this.vmDefaultDiskSize = '',
    this.fontScale = 1.0,
    this.highContrast = false,
    this.liveThumbnails = true,
    this.idlePauseMinutes = 0,
    this.activityRetentionDays = 30,
    this.activityMaxEntries = 100,
    this.maxRunningVms = 4,
    this.hostRamReserveMb = 2048,
    this.closeToTray = false,
    this.initialView = 'home',
    this.density = 'comfortable',
    this.restoreSession = false,
    this.bootVerificationTimeoutMinutes = 2,
    this.defaultFirmware = 'auto',
    this.defaultAcceleration = 'auto',
    this.maxConcurrentDownloads = 2,
    this.maxConcurrentConversions = 1,
    this.catalogRefreshPolicy = 'startup',
    this.autoRetryEnabled = false,
    this.autoRetryAttempts = 2,
    this.partialDownloadCleanup = 'keep',
  });

  /// Machines list refresh period (seconds).
  final int refreshIntervalSeconds;

  /// Preferred SPICE viewer ('' = autodetect, 'spicy', 'remote-viewer').
  final String preferredViewer;

  /// Send a desktop notification when a download reaches a terminal
  /// state — finished, cancelled or failed (QG-033: the old name
  /// `notifyOnComplete` lied about the cancelled/failed cases).
  final bool notifyOnDownloadEnd;

  /// Ask before mid-risk actions (reset, force stop, snapshot apply).
  final bool confirmRiskyActions;

  /// Default the VM settings page to the advanced editor.
  final bool advancedConfig;

  /// Default RAM for new machines ('' = quickemu default, e.g. '4G').
  final String vmDefaultRam;

  /// Default vCPU count for new machines ('' = quickemu default).
  final String vmDefaultCpuCores;

  /// Default disk size for new machines ('' = quickemu default).
  final String vmDefaultDiskSize;

  /// Global text scale factor (accessibility zoom).
  final double fontScale;

  /// Black/white high-contrast theme for low vision.
  final bool highContrast;

  /// Live console thumbnails in the machine list.
  final bool liveThumbnails;

  /// Auto-pause running machines idle for this many minutes
  /// (0 = disabled).
  final int idlePauseMinutes;

  /// Days a finished operation stays in Activity history
  /// (0 = keep until the user clears it).
  final int activityRetentionDays;

  /// Hard cap on persisted history entries.
  final int activityMaxEntries;

  /// QGUI-P0-021: maximum simultaneously running QEMU processes
  /// (0 = uncapped). Starts beyond the cap are refused with the
  /// reason shown — queueing silently would read as a hang.
  final int maxRunningVms;

  /// QGUI-P0-021: host memory (MiB) the start gate keeps free after
  /// a new guest's worst-case allocation.
  final int hostRamReserveMb;

  /// QGUI-P1-064: closing the window hides it to the system tray
  /// instead of quitting — honoured only when a tray is present.
  final bool closeToTray;

  /// QGUI-P1-064: page the app opens on — one of [initialViewChoices];
  /// read once at startup, so changes apply to the next launch.
  final String initialView;

  /// QGUI-P1-064: interface density — 'comfortable' or 'compact'.
  final String density;

  /// QGUI-P1-064: reopen the last-open page instead of [initialView].
  final bool restoreSession;

  /// QGUI-P1-065: boot-verification timeout seed (minutes, 1..60).
  final int bootVerificationTimeoutMinutes;

  /// QGUI-P1-065: firmware for newly created machines — 'auto',
  /// 'efi' or 'legacy'.
  final String defaultFirmware;

  /// QGUI-P1-065: acceleration for newly created machines — 'auto',
  /// 'kvm' or 'tcg'.
  final String defaultAcceleration;

  /// QGUI-P1-065: maximum simultaneous downloads (0 = unlimited).
  final int maxConcurrentDownloads;

  /// QGUI-P1-065: maximum simultaneous conversions (0 = unlimited).
  final int maxConcurrentConversions;

  /// QGUI-P1-064: 'startup' | 'daily' | 'manual'.
  final String catalogRefreshPolicy;

  /// QGUI-P1-065: automatically retry retryable failures.
  final bool autoRetryEnabled;

  /// QGUI-P1-065: total attempts per operation under auto-retry.
  final int autoRetryAttempts;

  /// QGUI-P1-065: `.part` handling on cancel — 'keep' or 'delete'.
  final String partialDownloadCleanup;

  UiPreferences copyWith({
    int? refreshIntervalSeconds,
    String? preferredViewer,
    bool? notifyOnDownloadEnd,
    bool? confirmRiskyActions,
    bool? advancedConfig,
    String? vmDefaultRam,
    String? vmDefaultCpuCores,
    String? vmDefaultDiskSize,
    double? fontScale,
    bool? highContrast,
    bool? liveThumbnails,
    int? idlePauseMinutes,
    int? activityRetentionDays,
    int? activityMaxEntries,
    int? maxRunningVms,
    int? hostRamReserveMb,
    bool? closeToTray,
    String? initialView,
    String? density,
    bool? restoreSession,
    int? bootVerificationTimeoutMinutes,
    String? defaultFirmware,
    String? defaultAcceleration,
    int? maxConcurrentDownloads,
    int? maxConcurrentConversions,
    String? catalogRefreshPolicy,
    bool? autoRetryEnabled,
    int? autoRetryAttempts,
    String? partialDownloadCleanup,
  }) => UiPreferences(
    refreshIntervalSeconds:
        refreshIntervalSeconds ?? this.refreshIntervalSeconds,
    preferredViewer: preferredViewer ?? this.preferredViewer,
    notifyOnDownloadEnd: notifyOnDownloadEnd ?? this.notifyOnDownloadEnd,
    confirmRiskyActions: confirmRiskyActions ?? this.confirmRiskyActions,
    advancedConfig: advancedConfig ?? this.advancedConfig,
    vmDefaultRam: vmDefaultRam ?? this.vmDefaultRam,
    vmDefaultCpuCores: vmDefaultCpuCores ?? this.vmDefaultCpuCores,
    vmDefaultDiskSize: vmDefaultDiskSize ?? this.vmDefaultDiskSize,
    fontScale: fontScale ?? this.fontScale,
    highContrast: highContrast ?? this.highContrast,
    liveThumbnails: liveThumbnails ?? this.liveThumbnails,
    idlePauseMinutes: idlePauseMinutes ?? this.idlePauseMinutes,
    activityRetentionDays: activityRetentionDays ?? this.activityRetentionDays,
    activityMaxEntries: activityMaxEntries ?? this.activityMaxEntries,
    maxRunningVms: maxRunningVms ?? this.maxRunningVms,
    hostRamReserveMb: hostRamReserveMb ?? this.hostRamReserveMb,
    closeToTray: closeToTray ?? this.closeToTray,
    initialView: initialView ?? this.initialView,
    density: density ?? this.density,
    restoreSession: restoreSession ?? this.restoreSession,
    bootVerificationTimeoutMinutes:
        bootVerificationTimeoutMinutes ?? this.bootVerificationTimeoutMinutes,
    defaultFirmware: defaultFirmware ?? this.defaultFirmware,
    defaultAcceleration: defaultAcceleration ?? this.defaultAcceleration,
    maxConcurrentDownloads:
        maxConcurrentDownloads ?? this.maxConcurrentDownloads,
    maxConcurrentConversions:
        maxConcurrentConversions ?? this.maxConcurrentConversions,
    catalogRefreshPolicy: catalogRefreshPolicy ?? this.catalogRefreshPolicy,
    autoRetryEnabled: autoRetryEnabled ?? this.autoRetryEnabled,
    autoRetryAttempts: autoRetryAttempts ?? this.autoRetryAttempts,
    partialDownloadCleanup:
        partialDownloadCleanup ?? this.partialDownloadCleanup,
  );
}

/// Pages the initial-view preference may open on — the shell branches
/// a user would plausibly call "where I left off working". Anything
/// else (corrupt or hand-edited prefs) falls back to the dashboard.
const initialViewChoices = ['home', 'machines', 'create', 'activity'];

/// Validated initial view — corrupt values degrade to the dashboard
/// instead of routing nowhere (QGUI-P1-065's validated-preference
/// requirement).
String normalizeInitialView(Object? raw) =>
    raw is String && initialViewChoices.contains(raw) ? raw : 'home';

/// Startup-view resolution: restore-session wins only when a valid
/// route was actually persisted — a fresh install, a wiped store or a
/// session that never navigated must fall back to the configured
/// initial view, not silently to the dashboard.
String resolveStartupView({
  required Object? configured,
  required bool restoreEnabled,
  required Object? lastRoute,
}) {
  if (restoreEnabled &&
      lastRoute is String &&
      initialViewChoices.contains(lastRoute)) {
    return lastRoute;
  }
  return normalizeInitialView(configured);
}

/// Validated density — anything unknown is comfortable, the
/// least-surprise default.
String normalizeDensity(Object? raw) =>
    raw == 'compact' ? 'compact' : 'comfortable';

/// Validated firmware preference — the three honest states; anything
/// else means "let the backend decide", which is always safe.
String normalizeFirmware(Object? raw) =>
    raw is String && (raw == 'efi' || raw == 'legacy') ? raw : 'auto';

/// Validated acceleration preference — same contract as firmware.
String normalizeAcceleration(Object? raw) =>
    raw is String && (raw == 'kvm' || raw == 'tcg') ? raw : 'auto';

/// Validated boot timeout in minutes, clamped into the range the
/// per-run dialog can represent sensibly.
int normalizeBootTimeoutMinutes(Object? raw) {
  final v = raw is int ? raw : 2;
  return v < 1 ? 1 : (v > 60 ? 60 : v);
}

/// Validated download cap — 1..8 or 0 for unlimited; corrupt values
/// fall back to the default of two.
int normalizeMaxConcurrentDownloads(Object? raw) {
  if (raw is! int) return 2;
  if (raw == 0) return 0;
  return raw < 1 ? 1 : (raw > 8 ? 8 : raw);
}

/// Validated auto-retry attempts, clamped 1..5.
int normalizeAutoRetryAttempts(Object? raw) {
  final v = raw is int ? raw : 2;
  return v < 1 ? 1 : (v > 5 ? 5 : v);
}

/// Validated partial-download cleanup policy.
String normalizePartialDownloadCleanup(Object? raw) =>
    raw == 'stale' ? 'stale' : 'keep';

/// Validated conversion cap — 1..4 or 0 for unlimited; corrupt values
/// fall back to one-at-a-time, the disk-friendly default.
int normalizeMaxConcurrentConversions(Object? raw) {
  if (raw is! int) return 1;
  if (raw == 0) return 0;
  return raw < 1 ? 1 : (raw > 4 ? 4 : raw);
}

/// Validated catalogue policy — anything unknown is startup.
String normalizeCatalogRefreshPolicy(Object? raw) {
  const valid = {'startup', 'daily', 'manual'};
  return raw is String && valid.contains(raw) ? raw : 'startup';
}
