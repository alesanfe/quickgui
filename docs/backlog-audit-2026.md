# Backlog audit verdict — end of the 2026 campaign

Status of every epic in `backlog-quickgui.md` after the implementation
campaign, as pushed on `docs/readme-fork-install`. Verdicts are
evidence-based: "covered" means the behavior exists *and* is tested;
each entry names the honest residual where one exists.

## Verdicts by epic

**Covered — no residual work identified:**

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
- P1-045 network config, P1-046 shared folders (sensitive-path
  detection added in the campaign).
- P0-047..049 diagnostics centre, report, boot evidence.
- P0-050..056 responsive breakpoints, adaptive navigation, tables,
  texts, keyboard, screen readers, contrast.
- P0-060 large logs; P0-061 corrupt-data quarantine; P0-062 filesystem
  reconciliation (unavailable pools surfaced, duplicate names
  first-wins + banner).
- P1-063 backups — extended in the campaign with app-configuration
  backup/restore: selective restore, pre-restore snapshots, rotation.
- P1-076 user manual — gaps closed with the activity/recovery howto.
- P1-077 technical docs — domain model, persistence, testing and
  security guides written in the campaign.
- P0-066/067/070/071 test matrices — unit/widget/responsive/a11y
  coverage demonstrated by the ~2500-test suite.

**Covered with a deliberate, documented residual:**

- **P1-044 port registry** — preflight conflict detection in the start
  gate (ssh/spice/port-forwards, cross-VM and external-process).
  Residual: consuming the backend's global registry surface for
  cross-instance coordination — marginal while quickemu itself
  reserves/releases per-launch.
- **P0-058/059 performance** — virtualization of the activity history
  shipped; the library view is virtualized; the dashboard is
  deliberately bounded. Residual: hardware-measured budgets
  (frame profiling recipe exists in AGENTS.md).
- **P1-064/065 preferences** — close-to-tray and initial view added in
  the campaign; validation/clamping existed. Residual items
  deliberately not built: compact-density spacing (font scale covers
  the readability need), catalog-update policy (no catalog-update
  infrastructure exists to govern), session restore (route
  serialization cost outweighs value in a launcher), global boot
  timeout (per-run configurable already), global firmware/acceleration
  defaults (per-machine override exists; quickemu auto-selects well),
  retry policy (contradicts the deliberate manual-retry design),
  download/conversion caps (no queue infrastructure — separate
  feature), temp-file cleanup (quickget `.part` resume makes keeping
  them correct).
- **P1-072 adversarial** — matrix audited; clock-skew and event-burst
  cells added in the campaign. Residual: permission-less-dir and
  full-disk cells are covered at preflight level rather than by
  fault-injection harnesses.
- **P1-073/074 logging/metrics** — structured records with operation
  correlation, rotation, redaction, export; opt-in PerfReporter for
  startup/frame timing. Residual: the letter's full telemetry surface
  (memory, subscription counts, events/sec) — marginal diagnostic
  value for a local app; the actionable signals are already exported.
- **P0-068/069 integration/real-VM matrix** — backend contract suites,
  battery test, e2e-ui workflow exist and are skip-aware. Residual:
  the canonical hardware matrix runs in CI e2e, not locally.

**Not implemented — conscious scope decisions:** no whole epic stands
unimplemented. Individual sub-letters inside otherwise-covered epics
may still be partial — the audit worked at epic granularity with
spot-checks, not letter-by-letter certification — but nothing examined
during the campaign surfaced a wholly absent feature beyond the
residuals named above.

## Campaign engineering artifacts

Beyond features, the campaign hardened the project itself:

- Architecture guards that make past regressions impossible: no
  async-IO in scan paths (the fake-async trap), error-leak shape
  scanning, layered-import enforcement.
- The skip taxonomy with `QUICKGUI_STRICT_SKIPS` and per-suite
  executed/skipped/failed CI summaries.
- The Docker-based verification workflow for Windows hosts, documented
  in AGENTS.md with the daemon-recovery recipe.

## What a future round should prioritize

1. Hardware-measured performance budgets (the recipe exists; it needs
   a Linux box with a display).
2. Download queue with concurrency caps, if multi-image batch
   workflows become a real user need.
3. The backend port-registry surface, if multi-instance quickgui
   becomes a real deployment shape.
