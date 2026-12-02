# QuickGUI master backlog

Exclusive scope: QuickGUI only. QuickGUI does not download, convert or
validate images itself — it models, presents, controls and explains
those operations and their results without blocking the UI or
collapsing them into one ambiguous state.

Principles: never reduce state to "works/doesn't work"; never block the
UI on long operations; every action yields a persistent result
(identifier, machine, op type, state, progress, start/end, duration,
structured error, evidence, QuickGUI version, backend version,
retry/cancel support).

## QGUI-P0-001 Unified VM model
Stable id independent of display name; editable name; OS; edition and
version; arch; catalog provider; conf path; storage path; firmware;
resources; operational state; compatibility state; verification state;
tags; group; created/modified/last-boot; conf-format version.
Accept: loads with incomplete conf; broken path doesn't block others;
rename keeps id; evolves without breaking old data.

## QGUI-P0-002 Separate machine states
Catalog: listed/deprecated/unavailable/dead-upstream/manual-download/
unsupported/unknown.
Download: not-downloaded/queued/downloading/paused/downloaded/
interrupted/failed/checksum-failed/cancelled.
Preparation: not-prepared/extracting/converting/creating-disk/ready/
missing-media/unsupported-format/preparation-failed.
Runtime: stopped/starting/running/paused/suspending/suspended/resuming/
stopping/force-stopping/crashed/orphaned/unknown.
Verified boot: not-probed/queued/firmware-detected/bootloader-detected/
kernel-detected/installer-detected/login-detected/desktop-detected/
passed/degraded/failed/bios-only/uei-only/no-bootable-device/
kernel-panic/timeout/cancelled.
Automation: visual-only/autoinstall-*/live-clone-*/provision-*.
Accept: "downloaded" ≠ "bootable"; running QEMU ≠ "works"; every state
has a readable description; unknown states render safely.

## QGUI-P0-003 Operations & attempts
Activity + OperationAttempt entities; attempt number; initial/final
state; progress; current phase; structured error; retryable flag;
failure origin (user/config/app/host/network/upstream/backend/guest/
format/cancel); persisted AppFailure; attempt history; retries never
overwrite prior evidence.

## QGUI-P0-004 Unknown-state compatibility
Fallback state; keep raw value; show "unrecognized state"; show producer
version; copyable diagnostics; new backend states never break
deserialization; forward-compat tests; optional local telemetry without
sensitive data.

## QGUI-P0-005 Central observable state
Single source of truth per scope; no divergent copies; separate domain/
nav/form/transient/prefs; widgets never touch fs or spawn processes;
structured change publication; views subscribe to needed slices only;
no global rebuilds; memoized selectors.

## QGUI-P0-006 Subscription & lifecycle control
Cancel listeners/timers/streams on dispose; no updates on unmounted
widgets; no duplicate subscriptions; repeated-navigation and leak tests;
diagnostic subscription counters; closing a dialog cancels or detaches
its operation.

## QGUI-P0-007 Avoid aggressive polling
Prefer backend events; polling as fallback only; backoff; pause when
hidden; don't poll stopped VMs; batch queries; jitter; show last-sync
time; manual refresh; detect backend disconnect.

## QGUI-P0-008 Incremental updates
Update only the affected row; no full-library regen on progress;
preserve scroll/selection/filters; no flicker; throttle progress paints
(~5-10/s); process all events internally; survive thousands of events.

## QGUI-P0-009 Library view
Modes: grid/compact list/detailed list/grouped; remember last mode.
Per-VM minimum: name, OS, arch, runtime state, preparation state, boot
verdict, resources, last used, running activity, main warning, tags.
Quick actions: start/stop/pause/resume/console/edit/clone/delete/open
activity/open files.

## QGUI-P0-010 Search
By name/OS/version/arch/tag/id/path; case+accent normalization; debounce;
match highlighting; explanatory empty state; keyboard clear; search
survives detail navigation.

## QGUI-P0-011 Filters
Running/stopped/suspended/error/activity/prepared/pending-download/
boot-verified/unverified/bios-only/uefi-only/visual-only/autoinstall/
live-clone/upstream-dead/unsupported-format/stale-result/arch/OS/tag/
group. Combinable; active-filter display; per-filter removal; clear-all;
result count; saved views; default view; no contradictory combos.

## QGUI-P0-012 Sorting
Name/created/last-used/state/OS/disk-size/RAM/CPU/last-verification/
error-severity/activity-progress. Stable; survives detail navigation.

## QGUI-P1-013 Multi-select
Checkboxes + keyboard; select filtered/page/all; safe bulk actions
(start/stop/tag/group/reanalyse/export); disable incompatible; summary;
partial results; one failure doesn't cancel all.

## QGUI-P0-014 Catalog view
OS, version, edition, arch, source, est. size, availability, last-check
date, install method, verified-boot state, autoinstall, live-clone,
required firmware, known limits, manual-download flag.

## QGUI-P0-015 Honest catalog verdicts
verified / verified-with-warnings / available-unverified /
downloadable-not-bootable / bootable-not-automatable /
visual-install-required / temporarily-broken / dead-upstream /
unsupported-format / invalid-catalog-entry / stale-verification.
Accept: "available" ≠ "verified"; visual ≠ error; dead URL ≠ valid;
stale verification flagged; every verdict has accessible explanation.

## QGUI-P0-016 Creation wizard
Steps: origin (catalog/local ISO/disk image/existing/import/template/
clone) → system (OS/version/edition/arch/firmware/install method) →
resources (CPU/RAM/disk/video/net/audio/USB/accel/recommended +
overcommit warnings) → automation (visual/autoinstall/live-clone/
provision profile/secret validation) → review (summary, downloads,
space, transforms, limits, risks, final action).

## QGUI-P0-017 Wizard persistence
Draft per step; survives accidental close; discardable; detects catalog
changes; revalidates before start; no secrets in serialized state;
resume interrupted creation.

## QGUI-P1-018 Resource recommendations
Guest minimums; balanced recommendation; host limits; host reserve;
overcommit warnings; missing-KVM detection + perf impact; never
auto-applied; restore-recommended action.

## QGUI-P0-019 Normal start
Validate conf/media/space/ports/resources; create activity; `starting`
phase; detect PID; confirm backend accepted; → `running`; structured
error on failure; no double-start on double click.

## QGUI-P0-020 Verification boot (distinct from normal start)
Marked as temporary test; max duration; BIOS/UEFI choice; collect
detected firmware/bootloader/kernel/installer/login/desktop milestones;
real-time milestones; cancellable; saves evidence + result; doesn't
overwrite stable verdict until complete; distinguishes guest vs host
failure.

## QGUI-P0-021 Concurrency limits
Limit simultaneous starts; show queue + position; reprioritize; dequeue;
RAM preflight; show block reason; configurable QEMU process cap; safe
defaults; queue wait ≠ error.

## QGUI-P0-022 Stop/shutdown
Distinct actions: ACPI shutdown / guest-agent shutdown / controlled
signal / force-stop / cancel pending shutdown. Show method + timeout;
force only after reasonable grace; data-loss warning; no repeated
dialogs; detect external process exit.

## QGUI-P1-023 Pause/resume/suspend
Pause, resume, suspend-to-disk, restore; incompatibilities; space check;
progress; detect corrupt suspend; discard unrecoverable state; don't
conflate CPU pause with persistent suspend.

## QGUI-P1-024 Console & display
Open/reopen console; connection state; reconnect; keyboard capture +
visible release combo; scaling; fullscreen; clipboard policy; privacy
warnings; screenshots (no auto-save); headless machines.

## QGUI-P0-025 Structured editor
StructuredQuickemu as base model; typed controls for known fields;
preserve unknown options/comments/order; no silent key loss; validate
before persist; diff before destructive changes; explain inherited vs
explicit values.

## QGUI-P0-026 ConfDocument & selective merge
Document + structured representations; detect external concurrent
changes; 3-way compare (loaded/edited/on-disk); auto-merge non-conflicting;
real conflicts listed; resolve per-conflict (local/external/manual);
no overwrite-all-only; backup before resolving.

## QGUI-P0-027 Editor validations
CPU/RAM/disk-exists/firmware/arch/ports/MAC/paths/boot-order/
bootable-media/duplicate-devices/permissions/resource-limits/safe
quoting/backend deps/version compat.

## QGUI-P1-028 Basic/advanced modes
Basic: CPU/RAM/disk/firmware/display/network/audio/shares. Advanced:
machine type, CPU model, extra args, QMP, serial, TPM, Secure Boot,
IOMMU, PCI/USB passthrough, advanced nets, multi-media, boot order,
env vars — with warnings, not unvalidated free text.

## QGUI-P0-029 Activity view
Categories: downloads/extractions/conversions/creation/starts/stops/
boot-tests/autoinstall/live-clone/provisioning/import/export/validation/
catalog-updates. Columns: name, machine, state, phase, progress,
speed, elapsed, ETA, start, end, attempt, error, available action.

## QGUI-P0-030 Activity filters
Active/queued/completed/failed/cancelled/retryable/non-retryable/by
type/machine/time-range/failure-origin/severity/text. Survive
navigation; correct counts; new items don't lose scroll; user can pause
visual updates without stopping operations.

## QGUI-P0-031 Retries
Retry failed activity → new attempt, prior preserved; revalidate
preconditions; no auto-retry of deterministic errors; transient
identification; attempt cap; incremental backoff; editable params;
show what changes; retry from nearest safe phase; don't redo valid
downloads when a later phase failed.

## QGUI-P0-032 Cancellation
Pending state; incompatible actions disabled; "requested" ≠ "cancelled";
cooperative cancel; escalate termination; clean resources; keep valid
reusable files; drop incomplete temp; no orphans; log cause; test at
every phase boundary.

## QGUI-P1-033 Restart recovery
Detect in-flight activities; query real backend state; reconnect live;
mark vanished as interrupted; detect orphans; offer reconnect/adopt/
terminate/ignore; closing QuickGUI ≠ stopping a VM; restore queue,
filters, selection.

## QGUI-P0-034 Failure taxonomy
validation/configuration/filesystem/permission/network/upstream/
download/checksum/extraction/conversion/unsupported-format/
resource-exhaustion/port-conflict/backend/qemu/firmware/guest/timeout/
cancelled/unknown.

## QGUI-P0-035 Error presentation
Failed op, phase, affected machine, readable explanation, technical
cause, retryable?, recommended action, error id, timestamp, details
access, copy-diagnostic, retry/config buttons. Never: bare "unknown
error", stack-trace-as-message, hidden stderr, exposed secrets, ephemeral
notifications for actionable failures.

## QGUI-P0-036 AppFailure persistence
Persist important failures; redact secrets; link activity/machine/
version; keep cause+context; mark resolved; clear history; configurable
retention; sanitized export.

## QGUI-P0-037 Secret inventory
User passwords, autologin, tokens, SSH keys, VNC/SPICE passwords, repo
credentials, service credentials, provision profile data, sensitive env.

## QGUI-P0-038 Secret redaction
Never in logs/activity/events/errors/clipboard-diagnostics/exports/
visible process args; redact encoded equivalents where reasonable;
decoy-secret tests searching all artifacts.

## QGUI-P0-039 Inputs & paths
Validate paths; no traversal; no writes outside chosen dir; detect
dangerous symlinks; validate machine names; no reserved names; confirm
collisions; no unsanitized shell interpolation; advanced args = untrusted
data; warn on code-exec/host-mount options.

## QGUI-P1-040 Destructive-action protection
Remove-from-library ≠ delete files; show paths + approx size; no symlink
following; keep-disks/keep-conf options; trash when possible; reinforced
confirm for shared disks; detect dependent snapshots/clones; log without
sensitive data.

## QGUI-P1-041 Safe import
Import conf/machine dir/disk image/ISO; preview; detect real format,
collisions, absolute paths, symlinks, traversal; copy-vs-link choice;
no script execution; validate before adding; partial import with
warnings.

## QGUI-P1-042 Safe export
Export conf / conf+disks / template-without-personal-data; secrets
excluded by default; size estimate; space check; cancellable; temp file
+ atomic rename; manifest; checksums; format version; no fake-success.

## QGUI-P1-043 Cloning
Full + linked (if supported); copy conf; new ids; new MACs; resolve
ports; rename; detect shared disks; space estimate; cancellable; clean
incomplete clone; original untouched.

## QGUI-P1-044 Global port registry
Reserved ports; owning machine; service; reservation state; conflicts
with machines + external processes; reserve pre-start; release on end;
reclaim orphans; auto-reassign with preview.

## QGUI-P1-045 Network config
User-net/bridge/socket/isolated nets; TCP+UDP forwards; v4/v6; DNS; MAC;
NIC model; duplicate rules; port validation; public-exposure warning;
privilege explanation.

## QGUI-P1-046 Shared folders
Pick folder; RO/RW; share method; existence; symlinks; sensitive-folder
warning; no accidental home share; show host path + guest dest;
collisions; temporary disable; guest-dependency info.

## QGUI-P0-047 Diagnostics centre
Backend state; QuickGUI version; Quickemu version; QEMU version;
firmware; acceleration; host arch/RAM/disk; dependencies; permissions;
configured paths; catalog state; detected QEMU processes; active
activities; port reservations; recent errors.

## QGUI-P0-048 Diagnostic report
Readable + structured; secrets redacted; personal data excluded by
default; preview before export; section selection; timestamps;
correlation ids; sanitized config; relevant logs; recent errors;
sanitized commands; checksums where useful.

## QGUI-P1-049 Boot evidence
Milestone timeline; detected firmware/bootloader/kernel/installer/
login-or-desktop; screenshot; serial log; QMP events; duration; end
cause; tool version; image hash; conf used; auto vs manual evidence
distinction.

## QGUI-P0-050 Responsive breakpoints
Test at 320/480/768/1024/1366/1920 px + 125/150/200% scaling. No
unneeded fixed sizes; no global h-overflow; essential actions never
hidden; tables transform or offer configurable columns; dialogs inside
viewport; usable touch targets; long text wraps.

## QGUI-P0-051 Adaptive navigation
Expanded sidebar wide; compact mid; alternative narrow; library/
catalog/activity/diagnostics/settings always reachable; context kept;
route preserved; no layout jumps.

## QGUI-P0-052 Responsive tables
Column priority; hideable columns; per-row detail view; internal scroll
only when necessary; persistent header; keyboard sorting; state by text
not just color; truncation with full access; configurable density.

## QGUI-P1-053 Texts & localization
No EN-only width math; test ES; +30-50% strings; correct plurals; local
date/size/number formats; no concatenated fragments; RTL-ready; no
visible literals in logic.

## QGUI-P0-054 Keyboard navigation
Logical focus order; visible focus; all actions reachable; Esc closes
dialogs when safe; Enter = primary action; no focus traps; focus restore;
documented + configurable shortcuts; no single-press destructive actions.

## QGUI-P0-055 Screen readers
Accessible labels; correct roles; state descriptions; progress announced
reasonably; field-associated errors; announced dialogs/changes;
decorative icons ignored; functional icons named; correct table headers.

## QGUI-P0-056 Color & contrast
Not color-only; WCAG AA; light/dark/high-contrast themes; daltonism-safe;
visible focus everywhere; labelled charts; error/warn/success differ by
icon AND text.

## QGUI-P1-057 Motion & animation
Reduce-motion respected; no continuous animation; no flashing; limited
transitions; states not animation-dependent; accessible progress;
no indefinite skeletons.

## QGUI-P0-058 Performance budget
First useful window <2 s mid host; local actions <100 ms; filters over
1k machines <200 ms; 1k-item scroll via virtualization; progress paints
~5-10/s; no fs/process work on UI thread.

## QGUI-P0-059 Large library
Test at 100/1k/10k-activity scales; virtualized lists; paged/lazy history;
no full-log loads; thumbnail caps; derived-data caching; correct
invalidation; memory measured across navigation.

## QGUI-P0-060 Large logs
Incremental read; tail; pause-follow; search; level filter; chunks; no
millions of lines rendered; exportable; truncation indicated; secrets
redacted; position preserved on new lines.

## QGUI-P0-061 Versioned schema
Versioned local storage; incremental migrations; no silent destructive
migration; pre-migration backup; restorable on failure; migration
logged; test from every supported version; corrupt-data recovery flow.

## QGUI-P0-062 Filesystem reconciliation
Detect externally added/removed/modified machines; moved disks; broken
symlinks; no duplicates; conflict resolution; no auto-delete on transient
mount failure; "location unavailable" state; relocate action.

## QGUI-P1-063 Backups
QuickGUI config backup; pre-migration/conflict backups; limited
retention; selective restore; integrity validation; secret exclusion;
size+date shown; deletable; no unbounded growth.

## QGUI-P1-064 General preferences
Theme/language/density/initial view/default dir/confirmations/activity
retention/catalog update/close behavior/session restore.

## QGUI-P1-065 Execution preferences
Max simultaneous VMs/downloads/conversions; host RAM reserve; boot/
shutdown timeouts; acceleration; preferred firmware; retry policy;
temp-cleanup policy. Validated: no zero-impossible values, no negatives,
clamped extremes, recommended shown, restore-defaults, dangerous-config
warnings.

## QGUI-P0-066 Unit tests
Models; serialization; unknown states; filters; sorting; validation;
available-actions calc; secret redaction; error interpretation;
migrations; reconciliation; selective merge; conflict resolution;
retries; cancellation.

## QGUI-P0-067 Widget/view tests
Empty/one/large library; error/loading/progress states; indeterminate
progress; retryable vs not; empty filter result; delete dialog; conf
conflict; unknown state; long text; narrow window; high contrast.

## QGUI-P0-068 Integration tests
Real machine load; create; edit; external change; conflict resolve;
start/stop/pause/resume/cancel/retry; restart during activity; backend
reconnect; backend unavailable; import/export/clone/delete.

## QGUI-P0-069 Real-VM test matrix (small canonical set)
Modern Linux UEFI; Linux BIOS; Windows if supported; floppy image; raw
disk image; visual-only ISO; controlled-failure machine; timeout
machine. Verify: start state, running state, console, shutdown, force
stop, error, timeout, cancel, activity persistence, no orphans.

## QGUI-P0-070 Responsiveness tests
Screenshots/checks at 320×568/480×800/768×1024/1024×768/1366×768/
1920×1080 + 125/150/200% scaling: overflow, unreachable controls, cut
text, off-screen dialogs, focus loss, unusable columns, overlapping
buttons.

## QGUI-P0-071 Accessibility tests
Full keyboard nav; state reading; labels; contrast; focus; zoom;
reduce-motion; error messages; progress; icon-only actions; dialogs;
context menus.

## QGUI-P1-072 Adversarial tests
Corrupt conf; truncated JSON; future unknown state; extreme path
length; Unicode name; shell-char name; permission-less dir; full disk;
backend dies mid-op; QEMU dies unexpectedly; network loss; catalog
changes mid-creation; two windows editing one machine; double-click
double-action; close during migration; 10k fast events; multi-GB log;
clock changes.

## QGUI-P1-073 Structured logging
Levels; correlation ids; activity id; machine id; phases; durations;
causes; secret redaction; rotation; retention; export.

## QGUI-P1-074 Local diagnostic metrics
Startup/load/filter/render times; memory; subscription counts; active
ops; events/sec; errors by category; view rebuilds; rendered elements;
managed processes. Never sent externally without consent.

## QGUI-P0-075 Change gates
Fast gate: format, analyzer, affected unit+widget tests, secret check,
generated-resource check, zero new warnings.
Integration gate: persistence, migrations, fake backend, ops+cancel,
responsive smoke, basic a11y.
Full gate: whole suite, real integration, small VM matrix, performance,
leaks, a11y, back-compat, packaging.

## QGUI-P1-076 User manual
Install; first run; add machine; catalog download; from-ISO; start/stop;
edit resources; interpret states; activity; retries; diagnostics;
import/export; recover machine; resolve conflicts; protect secrets.

## QGUI-P1-077 Technical docs
Architecture; domain model; event flow; states; backend contract;
persistence; migrations; errors; security; testing; performance;
extension via providers/states; version compatibility.

## Implementation phases
- F0 stabilization: VM model, Activity/Attempt/AppFailure, unknown
  states, subscription lifecycle, non-blocking ops, secret redaction,
  fast gates.
- F1 library+activity: library, search, filters, sort, activity view +
  filters, cancel, retry, restart recovery.
- F2 reliable config: StructuredQuickemu, ConfDocument, external-change
  detection, selective merge, conflict resolution, full validation,
  basic/advanced modes.
- F3 catalog+creation: catalog view, structured verdicts, wizard,
  draft persistence, resource recommendations, automation profiles,
  final review.
- F4 real VM control: normal start, verification start, concurrency
  limits, op queue, progressive shutdown, safe force, pause/resume,
  console, boot evidence.
- F5 advanced ops: port registry, networks, shares, import, export,
  clone, persistent suspend, backups.
- F6 product excellence: full responsive, a11y, large-library perf,
  diagnostics centre, sanitized reports, local metrics, docs, real-VM
  matrix, release validation.

## First block (recommended order)
QGUI-P0-001 model → P0-002 states → P0-003 attempts → P0-004 unknown
states → P0-005 observable state → P0-006 lifecycle → P0-029 activity
view → P0-030 activity filters → P0-031 retries → P0-032 cancellation.
Second block: library/search/filters/catalog verdicts/controlled start/
concurrency/restart recovery. Third: editor/ConfDocument/merge/
validation/import-export.
