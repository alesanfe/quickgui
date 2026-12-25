# AGENTS.md

Quickgui is a Flutter desktop app that fronts Quickemu/Quickget: discover OS
images (~950 via `quickget --list`), download them into a working directory
and manage the resulting VMs (run, stop, SSH, SPICE, snapshots, config).

## Project structure

Layered architecture — presentation widgets only talk to the
`VirtualizationBackend` interface, never to processes directly.

```
lib/
  main.dart                 # Thin entry point: delegates to bootstrap()
  app/                      # app.dart, app_version.dart,
                            #   bootstrap/ (app_bootstrap.dart), localization/
                            #   (supported_locales + QuickguiLocalizationsDelegate),
                            #   router/ (appRoute), theme/
  core/
    errors/                 # Failure
    result/                 # Result/Ok/Err (re-exports Failure)
    logging/                # AppLog
    constants/              # preference_keys.dart
    extensions/             # PreferencesRepositoryX (getAs<T>)
  features/                 # catalog diagnostics downloads home machines settings
    <feature>/domain        # models (no flutter/dart:io)
    <feature>/application   # use cases + ports (virtualization_backend, host_probe,
                            #   preferences_repository)
    <feature>/infrastructure # feature-owned port implementations
    <feature>/presentation  # widgets
    <feature>/providers     # Riverpod providers
  infrastructure/
    process/                # ProcessRunner, SystemProcessRunner, host_process.dart
                            #   (runHost), host_platform.dart
    quickemu/               # quickemu_backend / _process / _parser / _contract
    storage/                # vm_config.dart (VmConfigFileStore)
    settings/               # SharedPreferencesRepository
    networking/             # quickgui_releases.dart (update check)
  shared/
    widgets/                # bytes_formatter.dart
    dialogs/                # validated_text_dialog.dart (showValidatedTextDialog)
    forms/                  # (empty)
    providers/              # (empty)
    models/                 # operation_state.dart, os_icons.dart (loadOsIcons)
assets/                     # images/, icons/quickemu/, translations/ (.po + .pot),
                            #   themes/, resources/ (packaging files)
test/
  unit/ widget/ golden/ contract/ architecture/ backend/ capture/ support/
integration_test/           # device e2e via flutter drive (needs device/host)
flatpak/                    # Flatpak manifest + metainfo + build docs
docs/                       # architecture/, backend-integration/, screenshots/
```

## Development commands

```bash
flutter pub get
flutter analyze             # must stay clean (0 issues)
flutter test                # unit/widget tests
dart format lib test        # format is enforced in CI
flutter run -d linux        # run the app
flutter build linux|macos   # release build
```

## External tool integration

All external commands (quickget, quickemu, quickreport, spicy, ssh-keygen,
`quickget chunkcheck`, tar, xdg-open/open) MUST go through `runHost()`
in `lib/infrastructure/process/host_process.dart` so they escape the Flatpak
sandbox via `flatpak-spawn --host` when needed. Never call
`Process.run`/`Shell().run` with a bare command for these tools.

VM .conf files are key="value" files: accessed through `VmConfigFileStore`
(`lib/infrastructure/storage/vm_config.dart`, implements the
`VmConfigStore` port). Runtime state lives in `<vm>/<vm>.pid`, `<vm>/<vm>.ports`, `<vm>/<vm>.sock`.

## i18n

- Strings are wrapped with `context.t('...')`.
- Translation pipeline (single order, QGU-021): after adding/changing
  `context.t()` strings run `dart run tool/update_localizations.dart`
  (appends new msgids to `quickgui.pot`, `en.po`, `es.po`), then
  `dart run tool/validate_localizations.dart` (orphans, completeness of
  maintained locales, UTF-8), then `flutter test test/i18n` — the
  freshness test fails if a literal msgid never reached the .pot.
  Catalog parsing is shared via `tool/i18n_catalog.dart`.
- Stale .pot entries are kept on purpose so translations are never
  lost; .po entries whose msgid left the .pot are dead weight and
  should be removed.
- Supported locales live in `lib/app/localization/supported_locales.dart`.

## Code conventions

- Dart 3.13+ / Flutter 3.47+; Material 3; `gettext_i18n` for translations.
- Always `dart format` before committing.
- Use `context.mounted`/`mounted` guards after async gaps before touching
  `context` or calling `setState`.
- Destructive actions (delete VM/disk) require explicit confirmation dialogs.
- Conventional Commits: `feat:`, `fix:`, `refactor:`, `chore:`, `docs:`,
  `ci:`, `test:`.
- Before every commit, decide whether `pubspec.yaml` `version:` should
  move — it is the single source (package.nix, app_version.dart,
  release version-check all read it). The project versions against its
  own upstream line (1.2.x → 2.0.0), never against quickemu's. When it
  moves, keep `flatpak/*.metainfo.xml <releases>` and
  `linux/packaging/debian/changelog` in step.

## Testing

- `flutter analyze` → 0 issues; `flutter test` → all passing.
- Test layout: `test/<kind>/` groups by test kind (unit mirrors `lib/`
  layers, widget = widget tests, backend = real-backend boundary,
  contract/golden/capture/property/performance/security/resilience/
  state_machine/capabilities/architecture = cross-cutting kinds);
  `integration_test/` is the Flutter device-e2e dir — do not confuse the
  two. File names are `<feature>_<aspect>_test.dart`, snake_case; name by
  the subject under test, never by campaign/audit round (`*_bugs`,
  `coverage_boost`, `new_gaps`, `round2` are retired patterns). Bug-
  confirmation regression tests live in `test/unit/safety/`.
- For VM-management changes verify the command actually works against a real
  quickemu install (`quickemu --vm x.conf --status`, etc.) — the sibling repo
  quickemu lives in the same parent directory in this workspace.
- `test/backend/` resolves the newest v1 backend automatically
  (shared helper `test/support/real_backend_probe.dart`): it prefers
  `../quickemu/bin/quickemu` — the sibling dev-tree build — then falls
  back to a PATH `quickemu`, probing each via
  `--capabilities --format json`. `/usr/bin/quickemu` (4.9.9, shell)
  lacks the envelope → clean skips, not failures. No PATH override
  needed: `flutter test` runs the real-backend suites against the dev
  build when the sibling checkout exists.
- The live-VM battery test needs a bootable conf (`BATTERY_CONF` or
  `~/vmboot/alpine-v3.21.conf`); minimal fixture: `guest_os="linux"`,
  `ram="256M"`, `display="none"` + a `disk.qcow2` over ~1.5 MB (sparse
  `truncate -s 2M` is enough — quickemu-launch rejects disks ≤197632*8 B as
  "unused" and demands iso/img).
- Skip reasons must use the canonical `[kind]` taxonomy
  (`test/support/skip_reasons.dart`, enforced by
  `test/support/skip_taxonomy_test.dart`). `QUICKGUI_STRICT_SKIPS=1`
  turns the backend precondition into a hard failure — set it on jobs
  where a real quickemu is expected (e2e-ui.yml does). CI publishes a
  per-suite executed/skipped/failed summary via
  `tool/test_summary.dart` + `--file-reporter json`.

## Platform notes

- `tray_manager` links against AppIndicator on Linux: `flutter build linux`
  needs `libayatana-appindicator3-dev` (or `libappindicator3-dev` on
  distros without Ayatana). Missing → CMake pkg-config error; tray init
  itself is best-effort at runtime (headless/unsupported = no tray, no
  crash). Flatpak builds bundle it in the manifest.
- Linux uses `xdg-open` for folder opening, macOS uses `open`.
- macOS app launches have a minimal PATH — `/opt/homebrew/bin` and
  `/usr/local/bin` are probed explicitly in `main()`.
- The `.conf`-based `display=` setting overrides the UI SPICE toggle at
  launch time.

## Frame profiling on hardware

Widget tests cannot measure real raster — use the drive-based profile run
(requires a display; pops a window briefly):

```bash
PKG_CONFIG_PATH=/tmp/gtksysroot/usr/lib/x86_64-linux-gnu/pkgconfig:/tmp/gtksysroot/usr/share/pkgconfig \
PKG_CONFIG_SYSROOT_DIR=/tmp/gtksysroot \
CXXFLAGS=-Wno-deprecated-declarations CFLAGS=-Wno-deprecated-declarations \
flutter drive --driver=test_driver/integration_test.dart \
  --target=integration_test/perf_frame_test.dart --profile -d linux
# FrameTiming JSON → /tmp/quickgui_perf.json + integration_response_data.json
```

This box has **no `libgtk-3-dev`/`libnotify-dev`/`ayatana` dev packages and
no root**. The recipe: `apt-get install --download-only libgtk-3-dev
libnotify-dev libayatana-appindicator3-dev` into `/tmp/gtkdebs`, `dpkg -x`
each into `/tmp/gtksysroot`, then repoint every broken `lib*.so` symlink
there to `/usr/lib/x86_64-linux-gnu/` (dev symlinks are relative; the
runtime `.so.0` lives in system dirs). ayatana ≥0.5.94 marks
`app_indicator_new` deprecated and tray_manager builds with `-Werror` →
the `-Wno-deprecated-declarations` flag above silences it at the warning
level (CXXFLAGS land before `-Werror`, but a suppressed warning never
fires). Do NOT call `enableFlutterDriverExtension()` in an
`integration_test` file — the binding already registers `ext.flutter.exit`
and the app crashes on startup.

## State, models and UI stack (learned)

- State: Riverpod only (`package:provider` removed). Settings live in
  `features/settings/providers/settings_providers.dart`; `bootstrap()` loads them
  with `LoadSettings` and overrides `initialSettingsProvider` /
  `preferencesRepositoryProvider` in `ProviderScope`.
- DI surface: feature `providers/` dirs expose `backendProvider`,
  `osCatalogueProvider` and `osIconsProvider`; `bootstrap()` constructs the
  backend once and overrides them. Preferences go through
  `preferencesRepositoryProvider` (`getAs<T>`/`set`), not the old
  `PreferencesMixin`.
- Models: Freezed + json_serializable. After editing a `@freezed` class run
  `dart run build_runner build --delete-conflicting-outputs`.
  Freezed 3.2.x + Dart 3.13 emits invalid `final` params for collection
  fields; use `@Freezed(makeCollectionsUnmodifiable: false)` on such models.
- Theme: `flex_color_scheme` is pinned to 8.4.x — 9.x targets the standalone
  `material_ui` package whose `ThemeData` is not the built-in Material one.
- Forms: Formz inputs in `features/machines/domain/forms/vm_inputs.dart`;
  single-field dialogs use `showValidatedTextDialog`.
- Tests that pump widgets using `context.t` must use
  `test/support/harness/test_app.dart` and `pumpAndSettle()` first.
- Goldens (Alchemist, CI mode only): `flutter test --update-goldens test/golden`.

## Verification in this workspace (Windows + Docker)

- `dart`/`flutter` do not exist on the host: everything runs in the
  `quickgui-ci` container with the repo mounted at `/src`. The mount's
  `.dart_tool` breaks permissions — copy first: `cp -r /src /tmp/w && cd /tmp/w`.
- Full verification before push: `flutter analyze` (0 issues),
  `dart format --set-exit-if-changed lib test` (0 changed),
  `flutter test --exclude-tags capture` (all green) and
  `flutter test test/i18n` + `dart run tool/validate_localizations.dart`.
- Long runs go in a named detached container
  (`docker run -d --name qgverify ...` + `docker cp qgverify:/tmp/verify.log`),
  not interactive shells — the Docker Desktop daemon is unstable under
  load and recycles shells; never run two verifications in parallel
  (timing-sensitive tests flake from starvation).
- Copying files back from the container: `docker cp` directly onto a
  repo path silently fails to overwrite about half the time (Windows
  path translation) — the file timestamp updates but the content stays
  stale. The reliable route is `docker cp` to a temp path outside the
  repo first, then `cp` into place, and verify content with grep/diff
  before trusting it.
- Tests with real processes: drain stdout/stderr of every process at
  creation and redirect fixture output to /dev/null — grandchildren
  inherit the pipes and the harness dies with
  `Cannot close sink while adding stream` on close.
- `kill -TERM -<pid>` (process group) requires `--` before the negative
  pid: util-linux `/usr/bin/kill` without `--` kills the caller itself;
  the bash builtin accepts the wrong form and hides the bug in
  interactive testing.
- Small-file IO in feature code (presentation/application/providers)
  MUST use the sync `File` variants — enforced by
  `test/architecture/no_async_small_file_io_test.dart` with an
  `asyncfile:deliberate` opt-out for genuine exceptions (the
  async-only file_picker XFile reads). Async small-file IO never
  drains inside FakeAsync, which makes the path a widget-test dead
  zone — untestable by construction, which is exactly where defects
  hide. Atomic user-data writes go through
  `lib/core/io/atomic_file_io.dart` (stage-verify-rename) — never a
  bare write to the final path for confs, vaults, backups or evidence.
- Real async IO streams never drain inside `testWidgets`/FakeAsync —
  `await for` over `Directory.list()` in a provider scan path leaves
  the provider in perpetual loading, and every `pumpAndSettle` in a
  widget test that mounts the shell times out (the loading UI animates
  forever). Use `listSync` in scan paths (as the manager's own scanner
  already does); the symptom is `pumpAndSettle timed out` with
  `transientCallbackCount` stuck at 1. Diagnose with a manual pump loop
  printing `binding.hasScheduledFrame`/`transientCallbackCount`, and
  compare against a `git archive HEAD` pristine tree — not a clone,
  which the mount's ownership blocks.
- Docker Desktop recovery: when overlay2 starts failing with
  `read-only file system` and the engine then refuses to boot
  (`wsl-bootstrap ... mkfs: exit status 1`), a full `wsl --shutdown`
  plus Docker Desktop restart brought the daemon back with images
  intact — try it before any destructive data reset.
