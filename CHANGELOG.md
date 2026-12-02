# Changelog

All notable changes to this fork are documented here. The project follows
[Conventional Commits](https://www.conventionalcommits.org/).

## [2.0.0] - 2026-12-02

Stabilization release on the quickemu contract-v1 backend — the pending
major that collects the full rewrite plus the pre-release audit.

### Highlights

- Layered architecture (`features/` + `core/` + `shared/`) with
  machine-checked boundaries: no Flutter/`dart:io` in domain, ports
  between application and infrastructure, process spawns confined to
  the `runHost` boundary, secrets reachable only through providers.
- State via Riverpod, models via Freezed; settings migrated to typed
  preferences with a tri-state theme (system/light/dark).
- VM manager: multi-select batch operations, snapshots UI, guest file
  browser, hotplug/monitor cards, VNC console with input forwarding,
  session recording (GIF) and per-VM monitors.
- Automation: quickprovision profiles end-to-end — form → TOML → plan →
  run, with event-vocabulary contract tests against the real binary.
- Catalog: ~950 OS images with facets, grouping and curated families;
  downloads via quickget with progress and cancellation.
- i18n via gettext catalogs (~20 locales), activity journal,
  notifications and a diagnostics page.
- Test estate: unit/widget/contract/architecture/capabilities/golden/
  capture/integration lanes, real-backend contract tests, seeded
  property tests, skip taxonomy and a documented flakiness policy.

### Fixed

- 58 defects fixed across the audit campaign, including console
  auto-resize drops, GIF recording corruption on mid-capture
  resolution changes, `virt-copy-out` argument injection via `--`
  separator, and raw exception text leaking into snackbars.

### Breaking

- Requires a quickemu build speaking the v1 JSON envelope
  (`--format json`, `--capabilities`); the legacy shell backend is
  no longer supported.
- Stored `darkMode` preference migrates to the tri-state theme
  preference on first load.

## [Unreleased]

### Added

- feat: add send-keys, doctor and disk-resize VM actions
- feat: creation wizard, screenshots, drag-and-drop import and i18n pot
- feat: pause/resume/clone/export actions, VM settings, sorting and profiles
- feat: use quickget --list-json and badge driver-assisted VMs
- feat: full quickemu integration pass
- feat: deeper quickemu integration across the board
- feat: surface quickemu snapshots and warn when swtpm is missing
- feat: declutter VM rows with overflow menu and add page transitions
- feat: UX improvements from interface review
- feat: add Flatpak manifest and metainfo
- feat: import a pre-downloaded disk image from the home page
- feat: add expandable terminal output view to the download page
- feat: support more terminals and show quickemu console output
- feat: add 'Forget host key' button to the SSH connection dialog
- feat: make authors and project links clickable in the drawer menu
- feat: track newly installed VMs in prefs
- feat: add label for newly installed vms
- feat: added scroll controller in forms to make OS/Version/options lists scrollable
- feat: added scroll controller in forms to make OS/Version/options lists scrollable


### Fixed

- fix: require both quickget and quickemu in PATH; guard SSH button
- fix: warn on unmet macOS CPU requirements and fix working dir fallback
- fix: allow Flutter >=3.47.2 instead of an exact version pin
- fix: make downloader menu scrollable so bottom buttons are not cropped
- fix: search Homebrew prefixes when quickget is not in PATH
- fix: disable SPICE connect button when the VM reports no SPICE port
- fix: remove duplicate path dependency in pubspec.yaml


### Other

- style: dart format the recently touched files
- chore: regenerate pubspec.lock for flutter >=3.47.2
- po: add Indonesian translation
- docs: fix macOS build output path in README
- docs: restore trailing newline in CONTRIBUTING.md
- Merge branch 'pr-325'
- Merge branch 'pr-275'
- Merge branch 'pr-266'
- Merge branch 'pr-224'
- Merge branch 'pr-303'
- Merge branch 'pr-305'
- Merge branch 'pr-327'
- Merge branch 'pr-317'
- Merge branch 'pr-322'
- Merge branch 'pr-320'
- Merge branch 'pr-318'
- Merge branch 'pr-324'
- Merge branch 'pr-307'
- flake.lock: Update
- Changed "Desenvolvido com" to "Alimentado por"
- Capitalize "o"
- Update pt_PT.po
- build!: update Flutter desktop compatibility
- build(deps): bump DeterminateSystems/flake-checker-action from 12 to 13
- build(deps): bump flutter_distributor from 0.6.6 to 0.6.8
