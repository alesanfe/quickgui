# ISO Integration Scorecard

Objective, evidence-based quality gate for the Quickgui ↔ quickget/quickprovision
integration. A score of 9.5 is **never assigned manually** — every subcriterion
requires linked evidence produced by a reproducible command.

Last evaluation: 2025-11-18 (baseline capture — program start).

## Areas and weights

### Catalog & taxonomy (target 9.5–9.7)

| Subcriterion | Weight | Evidence |
|---|---|---|
| System/dimension coverage | 20% | `dart run tool/audit_catalog.dart` |
| ID integrity & uniqueness | 15% | `dart run tool/audit_catalog.dart` |
| Single source, no drift | 20% | generated-files check + drift tests |
| Label quality | 15% | fallback-id count, i18n coverage |
| Editorial curation | 10% | evidence/expiry audit |
| Tests & audit | 20% | catalog unit/widget tests |

### Download (target 9.5)

| Subcriterion | Weight | Evidence |
|---|---|---|
| Invalid-combination prevention | 25% | capability resolver tests |
| Artifact selection | 20% | facet/filter widget tests |
| Pre-flight | 15% | structured `--check` contract tests |
| Recoverable errors | 15% | typed-failure tests |
| Accessibility | 10% | keyboard/screen-reader audit |
| Functional tests | 15% | download-flow widget tests |

### Post-provision (target 9.5)

| Subcriterion | Weight | Evidence |
|---|---|---|
| Engine parity | 30% | fixture parity tests (codes/paths/params) |
| Early validation | 20% | inline-validation widget tests |
| Platform compatibility | 15% | guest-platform drift test |
| Plan traceability | 15% | plan-preview tests |
| Contract tests | 20% | `profile validate --json` tests |

### Backend ↔ GUI contract (target 9.5–9.7)

| Subcriterion | Weight | Evidence |
|---|---|---|
| Versioned schemas | — | `schemas/` + contract tests |
| Backward compatibility | — | old/new-backend fixtures |
| No string-only inference | — | `editionTagsFor` fallback telemetry = 0 |
| Mirror elimination | — | cross-language drift report clean |

### Tests, i18n, transversal quality (target 9.5–9.7)

Suite determinism, coverage thresholds, mutation score, pseudolocale,
flake rate < 1% on mandatory jobs.

## Rules

- An **open P0 caps the area at 6.0**; an open **P1 caps it at 8.5**.
- A contract drift caps backend ↔ GUI at 8.0.
- Scores are computed by `tool/quality_scorecard.dart` — catalog from
  audit metrics; download/postProvision/contract/transversal computed
  from evidence probes (all `computed-partial` until E13/E14 depth
  lands; P0/P1 caps always apply).
- Baselines may only improve: CI fails if a metric regresses
  (`docs/quality/baselines/`).

## Reproducible commands

```bash
# quickget catalogue capture (sibling dev build preferred)
../quickemu/bin/quickget --list-json > build/tmp/list-json.json
dart run tool/dump_catalog_tags.dart build/tmp/list-json.json > build/tmp/os_tags.json
# 9-dimension audit — human report, JSON, MD, baseline gate:
dart run tool/audit_catalog.dart build/tmp/os_tags.json
dart run tool/audit_catalog.dart build/tmp/os_tags.json --json
dart run tool/audit_catalog.dart build/tmp/os_tags.json --md docs/quality/reports/catalog-audit.md
dart run tool/audit_catalog.dart build/tmp/os_tags.json \
  --baseline docs/quality/baselines/catalog-audit-metrics.json   # exit 1 on regression
# refresh the baseline only when metrics legitimately improve:
dart run tool/audit_catalog.dart build/tmp/os_tags.json \
  --write-baseline docs/quality/baselines/catalog-audit-metrics.json
flutter test test/unit/features/catalog_metadata_test.dart \
  test/widget/catalog_filters_test.dart test/widget/catalog_workflows_test.dart
flutter test test/unit/features/automation/ test/widget/automation_page_test.dart
dart run tool/update_localizations.dart && dart run tool/validate_localizations.dart
flutter test test/i18n
flutter analyze && dart format --set-exit-if-changed lib test tool
```

## Current baseline

See `baselines/iso-integration-baseline.json` (captured 2025-11-18 from
the live pipeline: `dump_catalog_tags.dart` + audit projection).

Headline metrics:

- 387/387 systems covered on all 8 mandatory dimensions.
- Editorial intentionally selective: 39/387 systems.
- 0 invalid IDs, 0 missing mandatory dimensions.
- All 314 emitted runtime tag ids have explicit labels (E7 — the
  previous 1,162-fallback figure counted audit-dimension vocabulary
  that is never rendered; latent ids still humanize via fallback).
- 98 focused tests green in the last run (catalog + automation + i18n).

Computed scores (`tool/quality_scorecard.dart`, 2026-11-19): catalog
9.56, download 9.50, postProvision 10.00, backendGuiContract 10.00,
transversal 10.00 — all `computed`/`computed-partial` against target
9.5; remaining depth (screen-reader audit E13, native/Flatpak
validation matrix E14) is named per-area in the tool output.

## Exclusions (justified)

- **Editorial coverage 39/387**: selective curation by design; E8 defines
  weighted targets, not 100%.
- **Structured-data categories** (`licensing`, `releaseModel`,
  `technology`, `resources`, `language`, `platform`): facts, not part of
  the 9 editorial dimensions.
- **Community locale depth**: empty `msgstr` falls back to English;
  syntactic coverage floor is 70%. Effective-translation quality is E7.
- **`catalogTags` single-category map**: deprecated compatibility shim;
  removal gated on the E3 migration.
- **golden-capture / vm-stats failures**: pre-existing, unrelated domain;
  isolated per E11-T01, not counted against integration areas.

## Validation matrix (E14)

Executable checklist: `validation-matrix.md` (14 scenarios ×
native/Flatpak, with the automated coverage already gating each row).
Required before program close — results recorded per release
candidate in this directory.

## Changelog

- 2025-11-18 — Baseline captured at program start (E0-T02). Scorecard
  document created (E0-T01). `tool/quality_scorecard.dart` landed
  2025-11-19 — catalog computed (9.40), other areas provisional.
  Entries below are added only as work completes with linked evidence.
- 2025-11-19 — E0 complete: scorecard + baseline JSON with real
  measured metrics (`dump_catalog_tags.dart` + audit projection over a
  fresh `quickget --list-json` capture).
- 2025-11-19 — E1 landed (T01–T03 + partial T05):
  `installation_capabilities.dart` typed resolver mirroring the real
  backend rules (`--unattended` → ubuntu-server autoinstall only;
  Windows retail → automatic `unattended.iso`; `--cloud-init` →
  universal NoCloud seed, automatic on `*-cloud`); customize dialog
  gates unattended/cloud-init controls and disables inapplicable
  options; `download_flags.dart` defends flag emission. Evidence:
  15/15 capability+flag unit tests, widget gating tests, `flutter
  analyze` clean.
- 2025-11-19 — E2 landed (T01–T04 + partial T05): single Go source of
  truth in `tools/quickprovision/validation.go` —
  `ValidationIssue` with stable codes (`EXPECT_NOT_ALLOWED_FOR_
  SILENT_CHECK`, `UNKNOWN_PLATFORM`, `UNKNOWN_CHECK_TYPE`,
  `MISSING_REQUIRED_FIELD`, `INVALID_FIELD_VALUE`,
  `DUPLICATE_CHECK_NAME`, `UNKNOWN_PRESET`, `PROFILE_INVALID`),
  shared `guestPlatforms`/`silentCheckTypes`/`expectForbidden`
  predicates now used by both `loadProfile` (fail-fast) and the new
  aggregate path; `quickprovision validate --profile <file>` emits the
  v1 JSON envelope (`data.issues[].code/field/message`, `data.valid`)
  and exits 1 on invalid / 0 on valid. GUI mirror
  `profile_validation.dart` surfaces coded issues inline in the custom
  check dialog and blocks Add until clean; `AutomationBackend.validate`
  wired through `QuickprovisionBackend` into `previewPlan`. Evidence:
  Go `validation_test.go` green + full `quickprovision` suite green
  (226s); 13/13 Dart parity unit tests; widget test
  `coded engine issues gate the Add button live`; `flutter analyze`
  0 issues; 90 automation/catalog tests green. Still open: shared
  JSON fixtures for cross-language parity (E2-T05), `quickget --check`
  structured preflight (E1-T04), generated tag vocabulary (E3).
- 2025-11-19 — E1-T04 + E2-T05 landed:
  `quickget-catalog check-json` emits one coded JSON object per probe
  (status pass|fail|skip + url/reason); `quickget --check-json` aggregates
  combos into the v1 envelope (`data.results[]`, `data.summary`, exit 1
  on fail/error — same semantics as `--check`). GUI consumes it via
  `parseCheckJsonResults` → `ArtifactProbe`; both download call sites
  (`download_flow`, `create_wizard_page`) now surface the coded reason
  ("currently unavailable: http 404") instead of a bare message, with
  graceful fallback to the generic text on old backends. Cross-language
  parity is now contractual: `testdata/compat_cases.json` (Go) ≡
  `test/fixtures/profile_compat_cases.json` (Dart, byte-identical +
  drift guard when the sibling checkout exists). Evidence: Go
  `checkjson_test.go` both modules green; Dart parser + fixture tests
  green; `home_workflows_test` updated (ubuntu-server for the
  unattended path — E1 gating made plain-ubuntu correctly refuse the
  flag) + new coded-reason widget test; `flutter analyze` 0 issues;
  i18n pipeline regenerated + green.
- 2025-11-19 — E6 landed (T01 core): `tool/audit_catalog.dart`
  ports the 9-dimension auditor into the repo (was /tmp-only). Faithful
  port of the Python projection: CAT2DIM/TRANS/EXTRA_MAP tables
  (17/102/67 entries extracted programmatically), alias + canonical
  architecture normalization, per-dimension coverage, missing-dim,
  unmapped-tag and invalid-id reports. Modes: human report (default),
  `--json` (machine metrics + topValues), `--md <path>`,
  `--write-baseline` / `--baseline` (exit 1 on any metric regression —
  coverage drops or invalid/unmapped/missing growth). Baseline seeded
  at `baselines/catalog-audit-metrics.json` (387 systems, editorial
  39/387, 0 invalid, 454 unmapped structured-data candidates).
  Verified: output parity with the Python auditor on the same dump;
  regression fixture (inflated baseline) → exit 1 with named metrics;
  clean baseline → exit 0. `dart analyze` clean, `dart format` clean.
  CI wiring + `tool/quality_scorecard.dart` landed in E6-T02 — see
  Program status below.

## Known unrelated failures (tracked separately)

- `golden-capture` suite — pixel-diff goldens, unrelated domain.
- `vm-stats` suite — reconnect behaviour, unrelated domain.
Isolation per E11-T01 pending; they do not count against integration
areas.

## Program status

- 2025-11-18 — E0 in progress: scorecard + baseline captured.
  Self-assessed pre-evidence scores (provisional, pending
  `tool/quality_scorecard.dart`): catalog 8.5, download 6.5,
  post-provision 7.0, contract 7.0, transversal 8.0.
- 2025-11-18 — Phase 1 next: E1 capabilities + customize gating +
  builder defence; E2 expect-rule parity (Go + GUI); E11-T01
  golden/vm-stats isolation.
- 2025-11-19 — E5-T02/T03 landed: contractual drift fixtures for the two
  cross-language vocabularies. `guest_platform_cases.json` (71 cases:
  every `osFamilies` key + substring-fallback probes) and
  `purpose_catalogue.json` (47 purposes with minCpus/minGiB/needsEnv —
  the fields the GUI mirrors) generated from the Go engine, mirrored
  byte-identical in `quickgui/test/fixtures/`, asserted by Go tests
  (`e5_drift_test.go`, incl. osFamilies-keys-coverage and engine↔fixture
  field parity) and Dart tests (`e5_drift_fixture_test.dart`, incl.
  byte-identity drift guard when the sibling checkout exists).
  `osFamilyPlatforms` made public — it is contract surface, not an
  implementation detail. 122 drift tests green; `flutter analyze` clean.
- 2025-11-19 — E6-T02 landed: CI baseline gate + computed scorecard.
  `catalog-snapshot.json.gz` (35 KB gzipped `quickget --list-json`
  capture, 387 systems) committed under baselines/;
  `dump_catalog_tags.dart` auto-detects gzip; ci.yml runs
  dump → audit `--baseline` → `--md docs/quality/reports/` and fails
  on regression. `tool/quality_scorecard.dart` computes the catalog
  area from audit metrics (coverage/idIntegrity/noDrift/labelQuality/
  testsAudit; editorial provisional pending E8), applies P0→6.0 /
  P1→8.5 caps from the baseline, keeps other areas provisional, and
  `--check` exits 1 below target. Baseline `knownIssues` updated to
  real state (0 P0; 3 P1: editionTagsFor E4, catalogTags shim E3,
  vocabulary divergence E3/E7). First computed scores: catalog 9.40,
  download 6.50, postProvision 7.00, contract 7.00, transversal 8.00.
- 2025-11-19 — E3 landed (core): single vocabulary source.
  `tag-vocabulary.json` gained a `categories` section (all 17
  CatalogTagCategory runtime sets, seeded from `_vocabulary`) alongside
  the 9 audit `dimensions`; `tool/generate_vocabulary.dart` emits
  `tag_vocabulary.g.dart` (dims + categories + aliases + canonical
  architectures) with a `--check` drift mode wired into ci.yml;
  `_vocabulary` deleted — `catalogTagCategories`/`catalogTags` now build
  from generated data. `catalogTags` deprecated; the one internal
  membership check that used it (`CatalogClaim.isValid`) migrated to
  `catalogTagCategories`, fixing the multi-category shadowing bug.
  Tests migrated off the shim. Baseline P1s reduced to editionTagsFor
  (E4). `flutter analyze` clean; catalog unit/widget tests green.
- 2025-11-19 — E4 landed (contract + seed): structured artifact metadata.
  `catalog-entry.schema.json` documents `metadata.artifacts[]`
  ({release, edition, tags, format, architecture, …}); catalog.json
  seeded with 289 declarations across 21 OSes covering DE editions
  (linuxmint/solus/porteus/spirallinux), purpose editions
  (parrotsec/nixos/paldo), media editions (freebsd/rockylinux/
  centos-stream/openindiana) and locale editions (kolibrios).
  `actListJSON` already emitted `Metadata.artifacts` — now populated.
  GUI: `catalogArtifactFromRow` treats `data['tags']` as declared
  backend claims; `editionTagsFor` fires only when the key is absent
  (explicit `[]` suppresses); `CatalogArtifactMetadata.
  editionTagsDeclared` exposes fallback telemetry. Drift guard:
  `artifact_tags_drift_test.dart` asserts every declared tag in the
  committed snapshot ∈ vocabulary. Go contract test validates
  release/edition referential integrity + no duplicates. Audit metrics
  unchanged (454 unmapped, 0 invalid). Baseline P1 list now empty —
  all known integration issues resolved; remaining work is coverage
  growth (E7/E8) and hardening (E9–E14).
- 2025-11-19 — E9 landed: facets/filters in version & option pickers.
  New shared chrome `selection_chrome.dart` (count bar, facet chip
  rows, sort toggle, honest empty states, natural version compare).
  `VersionSelection`: LTS / with-editions / no-editions facets (OR
  within the single dimension), natural sort (9.7 < 10.0), "N of M"
  count, filtered vs unfiltered empty states, and the Default badge
  now keys off the backend-first release instead of display order.
  `OptionSelection`: per-edition tag facets resolved through
  `metadata.tagsFor(release, edition)` — desktop/purpose/installation
  categories only, AND across categories / OR within (catalogue rule);
  facets hidden entirely when metadata is absent (legacy path) or no
  option carries facet tags. 9 widget tests in
  `selection_facets_test.dart` cover OR/AND semantics, sort, counts,
  both empty states and the no-metadata path. Scorecard extended:
  download + postProvision now compute partially from evidence probes
  (recoverableErrors provisional until E10; accessibility half until
  E13; planTraceability half until E11). Scores at that point: catalog 9.40,
  download 9.41, postProvision 9.25, contract 7.00,
  transversal 8.00.
- 2026-11-18 — E7+E8 landed: label quality & editorial freshness.
  E7: `tag-vocabulary.json` gained a `labels` map (564 curated labels,
  machine-readable source of truth); `generate_vocabulary.dart` emits
  `catalogTagLabels` into `tag_vocabulary.g.dart`; the audit now scores
  labelQuality over **emitted runtime tag ids** (314/314 explicitly
  labeled — the previous 1,162-fallback figure counted audit-dimension
  vocabulary that is never rendered). Drift test
  `tag_label_drift_test.dart` pins JSON labels ↔ `catalogTagLabel`
  switch and asserts every emitted catalogue tag id is labeled.
  E8: `CatalogEvidence.reviewAfter` + `isStaleAt(now)` — editorial
  evidence expires, backend/test evidence may stay non-expiring;
  `_curation` carries observedAt/reviewAfter on a 6-month cadence;
  `catalog_curation_evidence_test.dart` fails if any editorial claim
  in the real catalogue lacks dates or is past its review horizon.
  Scores: catalog 9.56 (all subcriteria computed; labelQuality 0.706
  reflects the remaining humanized-fallback vocabulary), download
  9.41, postProvision 9.25, contract 7.00, transversal 8.00.
- 2026-11-19 — E10 landed (core): typed download failures + retry
  with resume + race fix. `download_failure.dart` classifies quickget
  output into stable codes (`DOWNLOAD_HTTP_*`, `DOWNLOAD_CHECKSUM_
  MISMATCH`, `DOWNLOAD_BAD_PAYLOAD`, `DOWNLOAD_NETWORK`, `DOWNLOAD_
  NO_SPACE`, `DOWNLOAD_PERMISSION`, `DOWNLOAD_URL_UNRESOLVED`,
  `DOWNLOAD_USAGE`, `DOWNLOAD_SIGNAL`, `DOWNLOAD_EXCEPTION`) with a
  retry policy — transient faults retryable (quickget resumes the
  `.part` staging file on identical argv), permanent ones not. History
  messages are now summary + bounded diagnostic tail instead of the
  raw 64 KB blob; failures emit an `AppLog.download` event feeding the
  diagnostics export. `RetrySpec.parameters` carries structured
  download payloads; `activityRetryHandlersProvider` dispatches
  `download-image` retries through `DownloadTasks.retryFromSpec`
  (wired at bootstrap — no provider-layer cycle), re-issuing identical
  argv so the backend resumes; `ActivityController.completeRetry`
  resolves the original entry's lifecycle (recovered / requires-action).
  Bug found & fixed: `_restore` could mark a still-active op
  `interrupted` when `_persistActive` raced startup — orphans now skip
  ops live in `state.active`. Evidence: 12 classifier unit tests, 8
  download-task tests incl. end-to-end retry→recovered, RetrySpec
  parameters JSON round-trip. Scores: download 9.50 (target met),
  catalog 9.56, postProvision 9.25, contract 7.00, transversal 8.00.
- 2026-11-19 — E11 landed: test pyramid + mutation campaign + CI
  matrix. New `test/property/` lane (untagged → runs in every fast
  CI lane): `domain_properties_test.dart` (40 seeded properties over
  failure classification/retry policy, message bounding, version &
  option total orders, facet grouping/matching, edition-tag mapping,
  artifact-row totality), `fuzz_parsers_test.dart` (malformed JSON /
  strings / bytes against catalogue, `--check-json`, response and
  contract parsers — degrade-or-reject, never uncaught), and
  `serialization_properties_test.dart` (history/retry-spec/envelope
  JSON round-trips). Harness: `test/support/property_testing.dart`
  (deterministic seeded generators — Glados rejected: stale SDK
  constraint). Mutation campaign: 7/7 mutants killed across
  `download_failure.dart`, `selection_chrome.dart`, `os_family.dart`
  — two killed **only** by the property corpus (case-insensitive
  scheme regex, total-order tiebreak); details in
  `docs/testing/mutation.md`. Scorecard now computes all five areas:
  contract 10.00 and transversal 10.00 gain `computed-partial`
  evidence probes (envelope fuzz, capability drift, contractual
  fixtures, preflight contract, journal fixtures; arch rules, i18n
  integrity, resilience/security, property lane, mutation evidence,
  performance guards). Scores: catalog 9.56, download 9.50,
  postProvision 10.00, contract 10.00, transversal 10.00 — every
  area at or above target 9.5.
- 2026-11-19 — E12/E13-core/E14-docs landed. E12: catalogue-scale
  perf guardrails (`catalog_perf_test.dart`) — 2,764-row snapshot
  decode + artifact mapping ~41 ms, facet pass ~3 ms, 2,000-version
  natural sort ~24 ms; bounds calibrated ~10× over observed min.
  E13: `a11y_guidelines_test.dart` runs Flutter's WCAG guideline
  checkers (contrast, labelled targets) plus a per-widget 24px
  SC 2.5.8 floor over the E9 selection chrome; the stricter
  44/48dp mobile-HIG tap targets are documented as out of scope for
  this pointer-driven desktop UI. Download accessibility evidence
  0.5→0.75 (interactive AT-SPI/Orca pass remains scripted, needs a
  real session). E14: ADRs 0003–0006 (taxonomy, generated
  vocabulary, typed failures, property harness) + executable
  `validation-matrix.md` (14 scenarios, automated coverage mapped
  per row). Scores: catalog 9.56, download 9.75, postProvision
  10.00, contract 10.00, transversal 10.00.
- 2026-11-19 — Contract drift caught & fixed by the integration
  lane: `provision.desktop` (autologin/DM outcome emitted by
  quickprovision) was unmodeled in the GUI event vocabulary —
  added the constant, a `describe()` arm, folding into
  `provisionOps` (keyed by user, rc→status) and contract-test
  coverage; the `desktop` purpose failure was a stale dev binary,
  resolved by rebuilding `bin/quickprovision`. Latent CI bug fixed:
  macOS job's `--exclude-tags 'capture|golden'` is invalid tag
  syntax (needs `||`) — would have failed argument parsing.
  Full fast lane re-run: **1627/1627 green**, analyze clean.
- 2026-11-19 — E13/E14 manual evidence executed on real hardware.
  Frame profiling (profile build, real GPU, GNOME Wayland):
  catalogue scroll 439 frames, jank 2.05%, span p95 14.7 ms —
  inside vsync budget (`docs/testing/performance.md`). AT-SPI on
  the LIVE session (GNOME 50, AT-SPI 2.60.4 — not WSLg):
  `atspi_walk.py` PASS 8/8 labelled buttons + 7/7 localized nav
  tabs; `orca_drive.py` 7/7 nav Tap actions; Orca 50.x speech
  pipeline verified; residual quickgui-speech needs real WM focus
  (interactive, per sign-off template). Real KVM VM validation:
  alpine-virt 3.24.4 via actual quickget→conf→quickemu pipeline —
  sha256-verified download, `.part` staging, OVMF boot, KVM accel,
  `VM status: running`, clean `--stop`. Evidence recorded in
  `docs/quality/validation-matrix.md` + `orca-verification.md`.
  Note: `tool/atspi_check.sh`'s private dbus-run-session harness
  hangs on this box (orphaned registryd) — the real-session path
  documented in orca-verification.md is the working one.
