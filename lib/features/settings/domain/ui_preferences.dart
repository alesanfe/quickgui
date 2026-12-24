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
