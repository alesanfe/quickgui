# Flakiness policy

A test is **flaky** when it can fail without any production-code change:
ordering dependence, wall-clock reads, unpumped async work, host
environment leakage, or layout that only sometimes fits. Flaky tests
are bugs in the test suite — they erode trust in the gate and hide
real regressions. This document is the contract for handling them.

## Determinism rules (enforced by review + architecture tests)

- **No wall-clock dependence.** Inject `clock.now()` / `withClock`;
  never compare against `DateTime.now()` in assertions.
- **No real sleeps.** `Future.delayed`/`sleep` in tests is a smell —
  drive time with `tester.pump`, `tester.pumpAndSettle`, `fakeAsync`,
  or completer gates (`FakePreferencesRepository.setGate`,
  `guestExecGate` on `FakeVirtualizationBackend`).
- **No unseeded randomness.** Property tests use the seeded
  generators in `test/support/property_testing.dart`; widget fixtures
  use fixed data.
- **Hermetic filesystem.** Anything that writes goes under the
  sandboxed capture/golden dirs (`QUICKGUI_CAPTURE_DIR`,
  `QUICKGUI_GOLDEN_DIR`) — never assume `/tmp` has room (it is a small
  tmpfs on dev boxes; CI runners differ).
- **No network, no real processes** outside the declared fakes —
  `FakeProcessRunner`/`FakeHostProbe`/`FakeVirtualizationBackend` are
  strict: unconfigured calls throw rather than silently pass.
- **Fixed surfaces.** Tests that depend on layout set
  `tester.view.physicalSize`/`devicePixelRatio` explicitly and
  `addTearDown(tester.view.reset)`.
- **Scroll-then-act needs a fully-visible target.**
  `scrollUntilVisible` stops when the widget is *built*, not when it
  is *tappable* — a half-clipped button at the viewport edge makes
  `tap()` derive an off-screen offset. Follow with
  `ensureVisible` + `pumpAndSettle` (see the settings update-picker
  test for the pattern).

## When a test flakes

1. **Reproduce** — run the single file 3–5 times
   (`flutter test <file> --plain-name '<name>'`); concurrency and
   machine load change timing, so also try the full suite once.
2. **Fix the root cause in the same change.** Almost always a missing
   pump/gate, a leaked timer, or an unpumped `runAsync` drain. Do not
   paper over with retries or longer sleeps.
3. **Never `markTestSkipped` to silence a flake.** Skips must carry a
   canonical `[kind]` reason via `skipReason(...)`
   (`test/support/skip_reasons.dart`, enforced by
   `skip_taxonomy_test.dart`) and every call must be followed by
   `return`/`fail`/`throw` (enforced by
   `test/architecture/no_raw_error_interpolation_test.dart`). A skip
   without a taxonomy reason is itself a test failure.
4. **Quarantine only with a tracking issue.** If a flake cannot be
   fixed immediately, skip it with the reason kind that matches
   (`[env]` for host-dependent, `[fixture]` for missing fixtures) and
   reference the issue in the reason string. `QUICKGUI_STRICT_SKIPS=1`
   turns every skip into a failure on runners that must not lose
   coverage.

## Detection

- `tool/test_summary.dart` reports executed/skipped/failed per suite —
  a suite whose pass count drifts between runs is the flake signal.
- CI publishes the per-suite summary as an artifact on every run;
  compare consecutive runs after merging.
- The `capture` tag suite is excluded from the fast lane by design —
  screenshot captures are review artifacts (see the capture policy in
  `README.md`), not a flake source for the gate.

## Precedents in this repo

- Guest-exec races in console tests → `guestExecGate` completer.
- Resize debounce dropping requests → re-arm instead of dedup
  (Bug 58, `vm_console_page.dart`).
- Half-clipped settings button → `ensureVisible` + `pumpAndSettle`.
- `/tmp` tmpfs quota under capture load → `QUICKGUI_CAPTURE_DIR`
  relocation, documented in `README.md`.
- Golden files racing a shared fixture dir → every golden test file
  owns a DISTINCT sandbox (`/tmp/qg_golden_<surface>`): `flutter test`
  runs files in parallel isolates and the filesystem is shared, so two
  files resetting the same path overwrite each other's fixtures
  mid-render (7 % pixel diffs on otherwise-green goldens).
  `Directory.current` labels embed the sandbox path in the pixels, so
  a file's golden is only self-consistent if its path never changes.
