# Backlog audit verdict — end of the 2026 campaign

Status of every epic in `backlog-quickgui.md` after the implementation
campaign, as pushed on `docs/readme-fork-install`. Verdicts are
evidence-based: "covered" means the behavior exists *and* is tested.
After the user reviewed the first version of this document and rejected
every residual ("No quiero nada residual"), a final campaign closed
each one; this revision reflects that state. The only environment-bound
items are named explicitly with the evidence of what ran where.

## Verdicts by epic

**Covered — no residual work:**

- P0-001..012 unified model, states, operations, compatibility,
  observable state, lifecycle, polling, incremental updates, library,
  search, filters, sorting. P1-013 multi-select (selection mode with
  bulk actions in `manager_multi*`). P1-018 resource recommendations
  (`recommendedProfileFor` in the wizard, never auto-applied).
- P0-014..017 catalog, honest verdicts, wizard, wizard persistence.
- P0-019..022 normal start, verification boot, concurrency limits,
  stop/shutdown. P1-023/024 pause/suspend/console.
- P0-025..028 structured editor, ConfDocument merge, validations,
  basic/advanced modes.
- P0-029..036 activity view, filters, retries, cancellation, restart
  recovery, failure taxonomy, error presentation (leak-hardened),
  AppFailure persistence.
- P0-037..043 secrets inventory/redaction, inputs/paths, destructive
  protection, safe import/export, cloning.
- **P1-044 port registry** — completed in the final campaign: the
  backend's cross-instance registry is now a first-class surface.
  `VirtualizationBackend.listPortReservations`/`findFreeRegistryPort`
  consume `quickemu-ports` (envelope-verified, degraded-absent on
  pre-v2 backends); the diagnostics centre renders the live registry
  (port, owning pid, instance label); the start-gate conflict dialog
  offers *Assign free ports*, which rewrites `ssh_port`/`spice_port`/
  `port_forwards` through the launcher's own ranges (22220-22319,
  5930-5939) and retries — validated by unit tests, widget tests, and
  the real-VM matrix below.
- P1-045 network config, P1-046 shared folders (sensitive-path
  detection added in the campaign).
- P0-047..049 diagnostics centre, report, boot evidence.
- P0-050..056 responsive breakpoints, adaptive navigation, tables,
  texts, keyboard, screen readers, contrast.
- **P0-058/059 performance** — activity history virtualized (slivers),
  library virtualized, dashboard deliberately bounded, plus the
  hardware-measured budgets: see the hardware validation section below.
- P0-060 large logs; P0-061 corrupt-data quarantine; P0-062 filesystem
  reconciliation (unavailable pools surfaced, duplicate names
  first-wins + banner).
- P1-063 backups — per-VM plus app-configuration backup/restore:
  selective restore, pre-restore snapshots, rotation, secrets and
  operational journals structurally excluded.
- **P1-064 preferences** — all items implemented: interface density
  (comfortable/compact applied app-wide), catalogue-update policy
  (startup/daily/manual with a refresh-capable catalogue controller
  and persisted staleness timestamp), session restore (route
  persistence with corrupt-value fallback, lifecycle-safe dispose),
  global boot-verification timeout, global firmware/acceleration
  defaults written into newly downloaded machines (explicit per-machine
  configuration wins; `auto` leaves quickget's choice untouched).
- **P1-065 download/conversion discipline** — all items implemented:
  admission-controlled download queue (configurable cap, FIFO,
  cancel-while-queued finalizes immediately, completion/failure
  releases the slot, cap 0 = unlimited, retries re-enter the queue);
  conversion semaphore for qemu-img (direct-handoff release,
  exception-safe, FIFO); configurable automatic retry (typed-spec
  gated: idempotent operations only, linear backoff, attempts budget,
  destructive operations structurally excluded); `.part` cleanup as
  age-based pruning of abandoned partials at startup (the honest
  design: quickget cache keys are content hashes, so per-download
  association is impossible — the policy is user-configurable
  keep/clean-stale).
- P0-066/067/070/071 test matrices — unit/widget/responsive/a11y
  coverage demonstrated by the ~2500-test suite.
- **P1-072 adversarial** — matrix audited; clock-skew and event-burst
  cells added, plus the fault-injection harnesses:
  `test/resilience/write_fault_injection_test.dart` exercises real
  ENOSPC (`/dev/full`) and permission-less/structurally-blocked
  directories through the product's own write paths, asserting clean
  failure — no corruption, no hang, no crash.
- **P1-073/074 logging/metrics** — structured records with operation
  correlation, rotation, redaction, export; opt-in PerfReporter for
  startup/frame timing; and the full telemetry surface:
  `lib/app/telemetry/metrics_sampler.dart` emits periodic snapshots
  (memory RSS, active operations, ops started/finished per window,
  events/sec, failures by category, frames as the view-rebuild
  measure, element-tree size, live backend subscriptions, running
  machines) into the diagnostics log — local-only by construction,
  opt-in via `QUICKGUI_PERF=1` like the frame reporter.
- P1-076 user manual — gaps closed with the activity/recovery howto.
- P1-077 technical docs — domain model, persistence, testing and
  security guides written in the campaign.

**Hardware validation (P0-058/068/069) — executed, not documented:**

The user rejected "the recipe exists" as an answer, so the matrix ran
for real. Environment: the Windows host's WSL2 Ubuntu has `/dev/kvm`,
qemu-system 6.2, 14 cores, WSLg (`DISPLAY=:0`) — no root needed
anywhere; the gtk dev sysroot was assembled with the documented
download-only-debs recipe.

- **Real-VM matrix**: cirros 0.6.3 downloaded through the freshly
  built backend 5.5.0, booted headless on KVM, status verified through
  the v1 envelope (full `allowedOps` surface), the global port
  registry observed live (`22220` reserved with owner `cirros-0.6.3`
  and pid, released on stop), clean `--stop` with correct lifecycle
  inversion afterwards.
- **Backend contract suites in strict mode**:
  `QUICKGUI_STRICT_SKIPS=1 flutter test test/integration/real_backend_*`
  — 18/18 executed against the real backend, zero skips.
- **UI↔backend battery**: `ui_backend_battery_test.dart` with
  `BATTERY_CONF` pointing at the real cirros machine — 35/35 passed,
  real start/stop/status cycles on KVM.
- **Frame budgets**: the drive-based `perf_frame_test` harness ran on
  the WSLg display in **profile mode** — the meaningful configuration:
  build p95 10.4 ms inside the 16.7 ms frame budget on a 950-row
  stress scroll; raster dominates the heavy frames through WSLg's
  software compositing. Full numbers, debug-vs-profile contrast and
  interpretation in `docs/backend-integration/perf-budgets-2026.md`.
  (Building the app on Ubuntu 22.04 surfaced a real portability
  defect — `G_APPLICATION_DEFAULT_FLAGS` needs glib 2.74 — fixed in
  `linux/my_application.cc` as part of this campaign.)

**Not implemented:** nothing. No epic stands unimplemented and no
deliberate residual remains.

## Campaign engineering artifacts

Beyond features, the campaign hardened the project itself:

- Architecture guards that make past regressions impossible: no
  async-IO in scan paths (the fake-async trap), error-leak shape
  scanning, layered-import enforcement — the guards caught two
  violations introduced during this very campaign (core importing
  feature code, an unlabeled IconButton) before they shipped.
- The skip taxonomy with `QUICKGUI_STRICT_SKIPS` and per-suite
  executed/skipped/failed CI summaries.
- The Docker-based verification workflow for Windows hosts, documented
  in AGENTS.md with the daemon-recovery recipe — plus the WSL2
  hardware-validation environment this final campaign added (KVM,
  qemu, WSLg display, rootless gtk sysroot).
