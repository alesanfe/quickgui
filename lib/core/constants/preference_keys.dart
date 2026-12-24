/// Shared preference keys.
const String prefWorkingDirectory = 'workingDirectory';
const String prefNewlyInstalledVms = 'newlyInstalledVms';
const String prefDownloadHistory = 'downloadHistory';
const String prefActivityHistory = 'activityHistory';
const String prefActiveOperations = 'activeOperations';
const String prefActivityFilters = 'activityFilters';

/// ACT-001: finished-operation history retention — days (0 = keep
/// until cleared) and hard entry cap. Applied by ActivityController on
/// restore and every persist.
const String prefActivityRetentionDays = 'activityRetentionDays';
const String prefActivityMaxEntries = 'activityMaxEntries';
const String prefQuickemuApiToken = 'quickemuApiToken';

/// Remote `quickemu-api` endpoint (`host` or `host:port`, optional
/// http:// prefix) — manages VMs on another machine like
/// virt-manager's qemu+ssh URIs. Plain HTTP + bearer token; the UI
/// copy recommends an SSH tunnel for untrusted networks.
const String prefQuickemuApiEndpoint = 'quickemuApiEndpoint';
const String prefVmTags = 'vmTags';
const String prefVmCollections = 'vmCollections';
const String prefCollapsedGroups = 'collapsedGroups';

/// QGUI-P0-012: library sort key — one of the keys in
/// `vmSortKeys` (domain/vm_sorting.dart). Persisted so the ordering
/// survives detail navigation and restarts.
const String prefVmSort = 'vmSort';

/// JSON map vmName → ISO-8601 timestamp of when the library scan first
/// encountered the machine — the `created` sort key's data source.
/// Backfilled with the conf mtime on first sight so pre-existing
/// machines still order sensibly instead of all sharing one instant.
const String prefVmFirstSeen = 'vmFirstSeen';

/// JSON map vmName → ISO-8601 timestamp of the last boot quickgui
/// initiated successfully — primary source for the `lastused` sort
/// key, with the serial log mtime as backfill for machines booted
/// outside the app.
const String prefVmLastBoot = 'vmLastBoot';

/// QGUI-P0-017: serialized creation-wizard draft (JSON, schema in
/// domain/wizard_draft.dart). Holds no secrets — resource sizes,
/// catalogue codes and the profile id only.
const String prefCreateWizardDraft = 'createWizardDraft';

/// QGUI-P0-021: maximum simultaneously running QEMU processes —
/// int, 0 disables the cap. Defaults to 4 when unset.
const String prefMaxRunningVms = 'maxRunningVms';

/// QGUI-P0-021: host memory (MiB) the start gate keeps free after a
/// new guest's worst-case allocation — int, defaults to 2048.
const String prefHostRamReserveMb = 'hostRamReserveMb';

/// QGUI-P0-052: library view mode — 0 list, 1 cards, 2 grid,
/// 3 table. Persisted so the chosen inventory presentation survives
/// restarts; unknown/out-of-range values fall back to the list.
const String prefVmViewMode = 'vmViewMode';

/// QGUI-P0-052: visible table columns as a JSON string list of ids
/// (`state,os,ram,cpu,disk,firmware,modified`). The name column is
/// not configurable — a table you cannot read machine names from is
/// never the user's intent, only a corruption outcome.
const String prefVmTableColumns = 'vmTableColumns';
const String prefLiveThumbnails = 'liveThumbnails';
const String prefUiFontScale = 'uiFontScale';
const String prefRefreshIntervalSeconds = 'refreshIntervalSeconds';
const String prefPreferredViewer = 'preferredViewer';
const String prefNotifyOnComplete = 'notifyOnComplete';
const String prefVmNotifications = 'vmNotifications';
const String prefVmEventCursors = 'vmEventCursors';
const String prefConfirmRiskyActions = 'confirmRiskyActions';
const String prefVmDefaultRam = 'vmDefaultRam';
const String prefVmDefaultCpuCores = 'vmDefaultCpuCores';
const String prefVmDefaultDiskSize = 'vmDefaultDiskSize';

/// Last update-check outcome text shown under the Settings tile —
/// persisted so a failed check is still visible on the next launch.
const String prefLastUpdateCheck = 'lastUpdateCheck';

/// PLAT-04: release channel for the updater — 'stable' (default,
/// GitHub /latest) or 'beta' (newest non-draft incl. prereleases).
const String prefUpdateChannel = 'updateChannel';
const String prefAdvancedConfig = 'advancedConfig';

/// Whether the first-run onboarding hint has been shown.
const String prefFirstRunHintShown = 'firstRunHintShown';

/// Console: capture the physical keyboard while the console has focus.
const String prefConsoleKeyboardGrab = 'consoleKeyboardGrab';

/// Console: synchronise clipboard between host and guest (RFB cut text).
const String prefConsoleClipboardSync = 'consoleClipboardSync';

/// Console: the user has seen the clipboard-sync privacy warning —
/// enabling sync without the warning requires this acknowledgement
/// exactly once, not on every toggle.
const String prefConsoleClipboardAcked = 'consoleClipboardAcked';

/// Console scale mode prefix — stored per VM as `'$prefConsoleScaleMode<vm>'`.
const String prefConsoleScaleMode = 'consoleScaleMode_';

/// DISP-04: auto-resize the guest display to the console viewport —
/// stored per VM as `'$prefConsoleAutoResize<vm>'` (default off: it
/// needs a guest agent and virtio-gpu xrandr support).
const String prefConsoleAutoResize = 'consoleAutoResize_';

/// DISP-06: guest UI scale — stored per VM as `'$prefConsoleGuestDpi<vm>'`
/// (null/absent = guest-managed; applied via `xrandr --dpi` on connect).
const String prefConsoleGuestDpi = 'consoleGuestDpi_';

/// Seconds to wait after a graceful ACPI powerdown before the VM is
/// force-stopped automatically (VMSTOP-02).
const String prefStopForceTimeoutSec = 'stopForceTimeoutSec';

const String prefVmGuestSchedules = 'vmGuestSchedules';

const String prefIdlePauseMinutes = 'idlePauseMinutes';

const String prefHighContrast = 'highContrast';

const String prefFontScale = 'fontScale';

const String prefOnboardingDone = 'onboardingDone';

/// STO-04: extra storage-pool directories scanned by the library in
/// addition to the primary working directory (JSON-encoded list of
/// absolute paths).
const String prefExtraLibraryDirs = 'extraLibraryDirs';

/// AUT-RUN-004: JSON-encoded list of `vmDir|runId` keys hidden from
/// the automation "runs found" list (hiding never deletes evidence).
const String prefAutomationHiddenRuns = 'automationHiddenRuns';

/// QGUI-P1-064: closing the window hides it to the system tray instead
/// of quitting — the tray menu's Quit remains the real exit. Only
/// honoured when the tray is actually present: hiding a window with no
/// tray to restore it would strand the app.
const String prefCloseToTray = 'closeToTray';

/// QGUI-P1-064: which page the app opens on — one of the values in
/// `initialViewChoices` (domain/ui_preferences.dart). Read once at
/// startup; unknown values fall back to the dashboard.
const String prefInitialView = 'initialView';
