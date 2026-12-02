# Testing strategy

Layered suites under `test/` — pick the cheapest layer that proves the
contract you are changing. The cross-repo operational reference
(commands for every lane, env vars, skip taxonomy, provisioning gate)
is `../quickemu/docs/guides/testing.md`. Flaky-test handling is in
[`flakiness.md`](flakiness.md).

| Suite | Layer | Backend | Cost |
|---|---|---|---|
| `unit/` | domain/application/infrastructure logic | fakes | fast |
| `widget/` | widget behaviour | fakes | medium |
| `contract/` | v1 JSON contract vs fixtures + sibling quickemu schemas | fakes + real files | fast |
| `architecture/` | layering/process rules (no `dart:io` in domain, `runHost` only) | static analysis of sources | fast |
| `capabilities/` | capability manifest ↔ backend surface drift | reads quickemu checkout | fast |
| `i18n/` | .pot/.po freshness + orphan detection | static | fast |
| `state_machine/` | VM status wire→model boundaries | fakes | fast |
| `security/`, `resilience/`, `smoke/` | hostile inputs, degraded IO, boot sequence | fakes + loopback HTTP | fast |
| `performance/` | distributions + scaling guardrails (`QUICKGUI_PERF`-free, always on) | fakes | medium |
| `flows/` | multi-screen journeys with fake backend | fakes | medium |
| `cli/` | Dart CLI entry points | fakes | fast |
| `property/` | seeded property tests — total orders, classification, parser fuzz, serialization round-trips | in-repo generators (`test/support/property_testing.dart`) | fast |
| `golden/` | Alchemist visual goldens | fakes | medium |
| `capture/` | 81-scenario screenshot matrix → `test/capture/out/` | fakes | **~4 min** |
| `integration/` | real quickemu binary (dev-tree `../quickemu/bin` preferred) | **real backend** | slow |
| `integration_test/` | device e2e — app boot + shell nav (Ctrl+1..7) + provider-level backend contract through the app's own `ProviderScope` | real app + backend | CI only |

Measured lane costs (summed per-file spans, `tool/test_summary.dart`):
`test/widget` ≈126 s across 26 suites, `test/unit` ≈14 s across 71 —
widget tests dominate the fast lane; `capture` adds ~4 min and is
excluded from it via the `capture` tag.

## Commands

```sh
flutter test --exclude-tags 'capture||golden'   # fast lane (CI gate)
flutter test --tags capture                      # screenshot matrix only
flutter test --update-goldens test/golden        # regenerate goldens (CI mode)
flutter test test/backend                        # real-backend battery
flutter test -d linux integration_test/          # device e2e (xvfb/CI)
# On a real Wayland/X11 session `flutter test -d linux` can fail with
# "log reader stopped unexpectedly" (flutter_tools device quirk); the
# supported desktop path is flutter drive per file:
flutter drive --driver=test_driver/integration_test.dart \
  --target=integration_test/app_navigation_test.dart -d linux
flutter test --file-reporter json:report.json    # any lane → machine report
dart run tool/test_summary.dart report.json      # per-suite + per-category summary
```

`dart_test.yaml` declares the `capture` (and `golden`) tags; CI runs the
fast lane with `--exclude-tags` and a dedicated xvfb job
(`.github/workflows/e2e-ui.yml`) runs captures, widget e2e and device
navigation e2e. `QUICKGUI_STRICT_SKIPS=1` turns every skip into a
failure — use it on runners that must not silently lose coverage.

### Screenshot-capture policy (QGU-033/036)

- `test/capture/interface_capture_test.dart` renders the fixed
  81-scenario matrix (screens × light/dark × three sizes/text scales)
  into `test/capture/out/` — both dirs are gitignored, so captures are
  review artifacts, not regression goldens.
- Captures must stay hermetic: update-check and diagnostics use fakes,
  never host network. Size, pixel ratio, fonts, locale, timezone and
  animations are pinned by the harness.
- **Updating captures:** run `flutter test --tags capture`, then review
  every changed PNG in `out/` visually (`git diff --no-index` against
  the previous run or an image diff tool) and record the cause in the
  commit message — a capture diff without a stated reason is a red flag.
- `test/capture/failures/` and `test/golden/failures/` hold per-run
  diff artifacts written on mismatch; they are gitignored, safe to
  delete between runs, and must never be committed or treated as
  pending evidence.
- Goldens (`test/golden/`, Alchemist) are the visual *regression* gate
  on the Linux CI lane; platform font rasterization differs, so
  `--update-goldens` is a deliberate, reviewed action — never a
  reflex to make CI green.
- Both suites stage a fixed VM-fixture directory that `Directory.current`
  points at so rendered path labels stay deterministic. They default to
  `/tmp/qg_capture_vms` / `/tmp/qg_golden_vms`; on hosts where `/tmp`
  is a small or pressured tmpfs, relocate with `QUICKGUI_CAPTURE_DIR`
  and `QUICKGUI_GOLDEN_DIR` (e.g. `$HOME/.cache/qg_golden_vms`) and
  regenerate the affected goldens/captures under the same override —
  the path string is part of the rendered pixels.

## Test doubles — when to use which

All doubles live in `test/support/fakes/` and are verified by
`fakes_self_test.dart` (each fake must respond exactly as configured).

- **`FakeVirtualizationBackend`** — the default for anything touching
  `VirtualizationBackend`. Configure `jsonResponses`/`jsonErrors` for
  structured calls: an unconfigured `runVmJson` throws
  `backendContract` rather than inventing an envelope, and `'*'` in
  `jsonErrors` simulates a fully-down backend. `lastActionResult`
  feeds the legacy `ProcResult` methods; leave it null-safe by
  configuring it when the path under test calls them.
- **`FakeProcessRunner`** — strict: an executable with no
  `results[exe]` entry throws `StateError`. Configure every binary the
  code may spawn. Its `start()` spawns a real trivial `echo` (a
  `dart:io` `Process` cannot be faked) — prefer `FakeProcess` for
  stream-level control.
- **`FakeProcess`** — controllable `RunningProc`: `emitOut`/`emitErr`
  push chunks synchronously, `finish(code)` completes the exit code,
  `kill()` simulates SIGKILL (-9).
- **`FakeHostProbe`** — host capability probe; set only the fields the
  scenario needs (`tools`, `kvm`, `memoryBytes`, `usb`, …).
- **`FakePreferencesRepository`** — in-memory prefs; `getAs<T>` throws
  `TypeError` on a wrong-typed value, matching the real repository's
  strictness.

**When the real backend is mandatory:** contract drift, lifecycle
transitions against a live VM, argv the app actually spawns, and any
claim about quickemu behaviour — those belong in `test/backend/`
behind `quickemuIntegrationSkip()` (never a bare skip string).

## Traceability map (QGU-041)

Feature → protecting suites. The backend-capability half of this map
is machine-checked by `test/capabilities/manifest_validation_test.dart`
(manifest ↔ `VirtualizationBackend` port ↔ declared test surfaces);
this table covers the app-level half.

| Feature / risk | Cheapest proof | Deeper proof |
|---|---|---|
| `machines` domain (conf store, status, locks) | `unit/features/machines`, `state_machine/` | `integration/` real CLI battery |
| `machines` UI (manager, dialogs, menus) | `widget/manager_workflows`, `widget/dialogs_coverage` | `capture/` + `golden/` scenarios |
| `catalog` (950-OS list, selection, versions) | `unit/features/catalog_test`, `widget/os_selection_scale` | `capture/` os/version scenarios |
| `create` wizard (VM creation flow) | `widget/create_wizard_test` | `flows/` journeys, `integration_test/` device |
| `downloads` (quickget progress, tasks) | `unit/features/downloads` | `integration/` with real quickget |
| `diagnostics` (host probe, report) | `unit/features/diagnostics` | `capture/` diagnostics scenario |
| `settings` + preferences | `unit/features/settings`, `unit/providers` | `widget/` settings page tests |
| `activity`/`notifications` (journal, events) | `unit/features/activity`, `unit/features/notifications` | `flows/` + `integration/` events |
| `automation` page | `unit/features/automation`, `widget/automation_page` | — |
| v1 JSON contract | `contract/`, `unit/infrastructure/quickemu`, `property/fuzz_parsers_test.dart` | `integration/` + sibling `schemas/v1` |
| Download failure taxonomy + retry policy | `unit/features/downloads`, `property/domain_properties_test.dart` | mutation campaign `docs/testing/mutation.md` |
| Version/option ordering + facet semantics | `widget/selection_facets_test.dart`, `property/domain_properties_test.dart` | mutation campaign (tiebreak mutant) |
| Serialization contracts (history, retry spec, envelope) | `property/serialization_properties_test.dart` | mutation campaign (envelope/vm_config) |
| Process/argv boundary (injection, quoting) | `unit/infrastructure/quickemu/argv_boundary` | `security/` hostile inputs |
| i18n catalogs | `i18n/`, `unit/po_integrity` | — |
| Architecture rules (layers, `runHost`, no `dart:io` in domain) | `architecture/` | — |
| Degraded inputs (UTF-8, truncation, types) | `resilience/`, `unit/` degraded suites | `integration/` boundary cases |
| Performance/scaling | `performance/` (fan-out ≤8, linear 30→60) | — |
| App boot under degraded prefs/backend | `smoke/app_smoke` | `integration_test/` startup journeys |
| Critical user journeys end-to-end | `flows/` (fake backend) | `integration_test/` device e2e (CI/xvfb) |

**Known honest gaps:** device e2e (`integration_test/`) only runs on a
graphical runner; live-VM lifecycle beyond the battery conf needs KVM;
`.po` translations for `cy/gd/oc/tr` are orphan stubs pending
translators.
