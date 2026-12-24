# Testing strategy

What each test kind guarantees, and the hard-won platform lessons that
make the suite trustworthy.

## The pyramid, by kind

`test/<kind>/` groups tests by what they prove, not by campaign:

| Kind | Proves |
| --- | --- |
| `unit/` (mirrors `lib/` layers) | domain logic, use cases, parsing, state machines — no Flutter binding |
| `widget/` | presentation behavior against fakes: rendering, interaction, error surfacing |
| `golden/` | pixel-stable rendering of key surfaces (Alchemist, CI mode) |
| `capture/` | reference screenshots; excluded from the standard gate |
| `contract/` | the port contracts — fakes and real implementations pass the same suite |
| `architecture/` | structural invariants: layering, forbidden imports, async-IO guards |
| `backend/` | the real quickemu boundary, versioned and skip-aware |
| `security/`, `resilience/` | hostile input, degraded environments, leak scanning |
| `performance/` | algorithmic budgets on realistic volumes |
| `property/` | fuzz/property checks (e.g. conf parser round-trips) |
| `integration_test/` | device e2e via `flutter drive` |

## Verification gate

Before pushing: `flutter analyze` (0 issues), `dart format
--set-exit-if-changed lib test` (0 changed), `flutter test
--exclude-tags capture` (all green), `flutter test test/i18n` +
`dart run tool/validate_localizations.dart`. Architecture tests are
part of the suite, not optional — they are how past regressions stay
impossible.

## Backend tests and skips

`test/backend/` auto-resolves the newest v1 backend (sibling dev-tree
`quickemu` first, then PATH) and probes capabilities. Backends that
cannot satisfy a suite produce *clean skips*, never failures. Skip
reasons use the canonical `[kind]` taxonomy enforced by the taxonomy
test itself; `QUICKGUI_STRICT_SKIPS=1` turns precondition skips into
hard failures on jobs that expect a real backend.

## Hard-won platform lessons

These are enforced by architecture tests or documented because they
cost days to diagnose. Read them before writing any test that touches
the filesystem, processes or time.

**Real asynchronous IO never drains inside `testWidgets`/FakeAsync.**
`Directory.list()` as a stream, `File.readAsBytes()`, `Process` pipes —
any callback awaiting them leaves the widget tree in perpetual loading
and `pumpAndSettle` spins forever with `transientCallbackCount = 1`.
The fix pattern is synchronous IO in scan paths (`listSync`,
`readAsBytesSync`) — correct by construction because these scans read
small files and directories. The `no_async_scan_io` architecture test
guards the known trap sites.

**Drain process pipes.** Every spawned process in a test must have its
stdout/stderr drained at creation; grandchildren inherit pipes and the
harness dies with `Cannot close sink while adding stream`. Redirect
fixture output to /dev/null.

**Process-group kill syntax.** `kill -TERM -<pid>` requires `--`
before the negative pid with util-linux `/usr/bin/kill`; the bash
builtin accepts the wrong form and hides the bug.

**Finder composition matters.** `find.descendant`/`find.ancestor` must
narrow within the intended widget subtree — app-bar icons and repeated
strings collide across the tree. Prefer unique tooltip/text anchors.

**Order assumptions.** Tests on sorted/history data assert endpoints
and counts, never exact ordering, unless the ordering itself is the
feature under test.

## Fakes as first-class citizens

Every port ships a controllable fake (`FakeVirtualizationBackend`,
`FakeHostProbe`, `FakePreferencesRepository`…). Fakes implement the
full contract including enumeration and error paths — a fake that only
implements the happy path is a lie the suite eventually pays for.
Contract tests run shared scenarios against both real and fake
implementations so the lie cannot drift.
