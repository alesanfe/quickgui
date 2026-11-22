# Validation matrix (E14)

Release-candidate gate: every row must be executed on **native** and
**Flatpak** builds before a version is tagged. Record date, build,
result and evidence link per row; a `fail` blocks the release, a
`skip` needs a written reason.

| # | Scenario | Procedure | Native | Flatpak | Evidence |
|---|----------|-----------|--------|---------|----------|
| 1 | Ubuntu compatible | Download `ubuntu` desktop ISO via GUI; boot VM; verify display + network | ☐ | ☐ | |
| 2 | Windows ±swtpm | `windows` ISO; with and without `swtpm` present — TPM path must not crash | ☐ | ☐ | |
| 3 | macOS ±CPU features | `macos` ISO; host with/without required CPU features — warning shown before download when missing | ☐ | ☐ | |
| 4 | SO sin unattended | `ubuntu-server` with unattended install — verify quickget flag path end-to-end | ☐ | ☐ | |
| 5 | cloud-init artifact | Download a cloud-image edition; confirm `.img`/nocloud handling, not ISO path | ☐ | ☐ | |
| 6 | Disco insuficiente | Point working dir at a nearly-full filesystem; download must fail with `DOWNLOAD_NO_SPACE`, not corrupt state | ☐ | ☐ | |
| 7 | Sin red | Disable network mid-download; verify `DOWNLOAD_NETWORK` classification + retry resumes `.part` | ☐ | ☐ | |
| 8 | Checksum incorrecto | Tamper with a staged `.part`/manifest checksum; verify `DOWNLOAD_CHECKSUM_MISMATCH` and no VM config emitted | ☐ | ☐ | |
| 9 | Backend antiguo | Run against quickemu without the v1 envelope / without `--check-json`; verify typed `backendContract`/fallback paths | ☐ | ☐ | |
| 10 | Catálogo corrupto | Feed truncated/invalid `--list-json`; verify catalogue degrades to empty/error state, no crash | ☐ | ☐ | |
| 11 | Multi-version/edition/arch | OS with several releases × editions × arches; verify facet filters, sort order and per-artifact metadata selection | ☐ | ☐ | |
| 12 | Automation plan traceability | Build a provision plan in the UI; confirm every emitted step maps to a declared profile field (no silent drops) | ☐ | ☐ | |
| 13 | i18n spot check | Run UI in `es` locale; confirm facet labels, failure messages and empty states are translated (no raw msgid) | ☐ | ☐ | |
| 14 | A11y spot check | Orca/AT-SPI pass per `docs/accessibility/orca-verification.md`; Tab traversal + live regions on activity/downloads | ☐ | ☐ | |

## Automated coverage already gating these rows

- Rows 6–8: `download_failure_test.dart`, `download_tasks_test.dart`
  (retry→recovered), property HTTP/checksum corpus.
- Row 9: `check_json_parser_test.dart`, contract envelope tests,
  `manifest_validation_test.dart`.
- Row 10: `fuzz_parsers_test.dart`, `resilience/degraded_inputs_test.dart`.
- Row 11: `selection_facets_test.dart`, `catalog_perf_test.dart`.
- Rows 12–13: `automation_page_test.dart` plan assertions,
  `validate_localizations.dart` + `test/i18n`.
- Row 14 automated half: `a11y_guidelines_test.dart`,
  `new_gaps_test.dart` AT-SPI contract, `keyboard_audit_test.dart`.

The manual rows remain because they assert **real backend + real
desktop session** behaviour that fakes cannot prove.

## Executed evidence — 2026-11-19 (dev box, KVM + GNOME Wayland)

Partial runs against the real toolchain — they de-risk rows but do
**not** tick the release-candidate boxes (GUI-driven scenarios and
non-Linux guests remain):

- **Download → verify → conf → KVM boot (alpine-virt 3.24.4)**:
  `quickget --download alpine v3.24` fetched 70 MB with sha256
  "Good!" into `.part`→rename staging; `--create-config` produced a
  valid conf; `quickemu --vm` booted with `accel=kvm`, OVMF pflash,
  virtio-gpu `display="none"`, user-net hostfwd :22225→22; monitor
  reported `VM status: running`, guest CPU ~40%; `--stop` shut down
  cleanly. Covers the backend half of rows 1/6/7/8/10/11.
- **Frame profiling on real GPU** (profile build, `flutter drive
  perf_frame_test`): 439 frames catalogue scroll, jank 2.05%,
  span p50 7.6 ms / p95 14.7 ms — under the 16.6 ms vsync budget.
  Recorded in `docs/testing/performance.md`.
- **AT-SPI + real Orca speech on GNOME Wayland**: `atspi_check.sh`
  harness fixed (no more double `at-spi2-registryd` → no hang);
  `atspi_walk.py` PASS (8/8 labelled buttons, 7/7 localized nav
  tabs); `orca_drive.py` 7/7 nav `Tap` actions; Orca 50.x `--debug-file`
  captured **all 7 section titles as speech** ('Inicio — Quickgui' …
  'Ajustes — Quickgui') with the window holding real WM focus.
  Details in `docs/accessibility/orca-verification.md`.
- **E2E navigation on the real display** (`flutter drive`, debug
  build, real backend): `app_navigation_test.dart` boots the app and
  drives all 7 shell destinations via the app's own Ctrl+1..7
  shortcuts with per-page arrival polling — 2/2 green. Keyboard
  events chosen over rail taps because the live binding forwards
  real pointer events and synthetic taps can race them (`!locked`).
- **Checksum-mismatch path, live backend**: `quickget-vm fetch
  --url … --sha256 <wrong>` → download completes, `Checking … with
  sha256sum... ERROR!`, `.part` removed, exit 1 (3 mirror retries);
  correct hash → `Good!` + `Downloaded`, exit 0. GUI classifier maps
  the `doesn't match` line to `DOWNLOAD_CHECKSUM_MISMATCH`
  (retryable). Row 8's backend half proven end-to-end.
- **`--check-json` unknown-OS contract fixed**: the global
  `os_supported` prose gate used to exit before the envelope —
  `quickget --check-json bogus-os` now emits
  `{status:"error", reason:"unknown os"}` + exit 1. Verified live;
  `osGateExempt` + `TestOSGateExemptsCheckJSON` pin it.
- **Contract drift caught by this lane**: `provision.desktop`
  event + stale `quickprovision` binary — see scorecard changelog.
- **Row 14 — physical Tab traversal, live GNOME session**:
  `tool/live_traverse.py` + human keyboard → **75 distinct AT-SPI
  focus stops** over a full Tab/Shift+Tab wraparound, all carrying
  localized role+name (the strings Orca announces). All synthetic
  injection paths verified blocked by Wayland's input security model
  (XTEST swallowed, uinput root-only, portal RemoteDesktop crashes
  upstream, no wlroots virtual-keyboard) — the physical keyboard is
  the only real source and was used. Details + re-run recipe in
  `docs/accessibility/orca-verification.md`.
- **Row 7 — no network, live backend** (`unshare -Urn`):
  `quickget --check alpine` → clean DNS failure; `--download` →
  exit 1 `url resolution failed`, zero `.part` litter;
  `--list-json` unaffected (embedded catalog). GUI classifier maps
  curl `no space`/`resolve host` output to typed codes.
- **Row 6 — real ENOSPC** (`unshare -Urm` + 8 MB tmpfs cwd):
  download wrote `.part` until `no space left on device`, retried,
  exited 1 — `download_failure.dart` `_spaceRe` maps the message to
  `DOWNLOAD_NO_SPACE` (non-retryable).
- **Row 9 — old backend**: `/usr/bin/quickemu` 4.9.9 + `/usr/bin/quickget`
  confirmed live — `--format` unsupported → probe rejects (no v1
  envelope) → clean skip path per `real_backend_probe` contract.
- **Row 10 — corrupt/malformed backend output**: covered by
  `quickemu_backend_test.dart` (133 tests incl. malformed envelopes)
  + `degraded_inputs_test.dart`; catalog is `go:embed` so it cannot
  be corrupted externally — the malformed-`--list-json` surface is
  what the parser tests exercise.
- **Row 5 — cloud-init artifact, real image**: `debian-cloud 13
  nocloud` qcow2 (390 MB, sha512 "Good!") → `mkconf --cloud-init`
  produced `seed.iso` (NoCloud, 2.1 MB) + `user-data`/`meta-data`
  (real cloud-config: user, sudo, SSH key, hostname) and
  `seed="…/seed.iso"` in the conf. Verified end-to-end.
- **Row 4 — ubuntu-server `--unattended`, real 4 GB ISO, FULL E2E
  PASS**: `quickget ubuntu-server 24.04 --unattended` downloaded
  `ubuntu-24.04.5-live-server-amd64.iso` (4.08 GB, sha256 "Good!")
  into `ubuntu-server-24.04/`; the conf gained `seed=`, `kernel=`,
  `initrd=` and `boot_args="autoinstall ds=nocloud console=ttyS0"`; the
  VM dir holds `vmlinuz`+`initrd` extracted from the real casper
  payload, `user-data` with the `autoinstall:` section (identity,
  SSH, `user-data.write_files` sudoers), `meta-data` and a cidata
  `seed.iso`. The real installer booted under KVM, ran the whole
  subiquity/curtin flow unattended (serial log captured end-to-end),
  rebooted, and the **installed system booted to a login prompt with
  working SSH**. Verified inside the guest over SSH:
  `/etc/sudoers.d/alesanfe` exists `root:root 0440` containing
  `alesanfe ALL=(ALL) NOPASSWD:ALL`, `sudo -n true` succeeds
  (passwordless sudo live), hostname `ubuntu-server-24-04`, user
  `alesanfe`, cloud-init `disabled` after first boot (expected —
  subiquity self-disables via `CLOUDINIT_DISABLE_AFTER_INSTALL`).
  Four real bugs were found and fixed proving this row:
  `--unattended` was silently ignored on the `customPipeline` path
  (`getUbuntu` returns before the generic tail that runs
  `genUbuntuAutoinstall` — new `finishUbuntu` helper mirrors it);
  `genSeedISO` overwrote the autoinstall `user-data` with the
  stock cloud-init template (`seedOptions.userDataVerbatim` embeds
  it untouched); **`late-commands` sudoers never persisted** —
  subiquity runs them via `sh -c` in its own mount context where
  `/target` writes do not reach the installed filesystem (serial
  showed `finish:` yet `debugfs /dev/vda2` proved the file absent) —
  replaced by `autoinstall.user-data.write_files`, which subiquity
  merges into the first-boot cloud-init `userdata_raw` ("None"
  datasource) and which demonstrably wrote the file with correct
  owner/mode; and **the install ISO cdrom landed on `ide0-cd0` while
  an empty `ide2-cd0` raced for guest `/dev/sr0`** — casper reported
  "No medium found" until the ISO was moved to `index=2`
  (`quickemu-launch/boot.go`, same slot kolibrios/reactos/windows
  already use). `boot_args` gained `console=ttyS0` so the headless
  install is observable on the serial socket. Post-install boot
  still needs an installed-system conf (the install conf forces
  `-kernel/-initrd` → every reset re-enters the installer); that is
  a documented manual step, not an implementation gap.
- **`--check-json` live matrix**: `ubuntu-server` releases → `pass`
  (live-server ISO URLs); `windows` editions → `skip` ("windows check
  not supported" — by design); `macos` → `pass` (recovery DMGs);
  `debian-cloud` → `pass` (genericcloud/nocloud qcow2).
- **Real bug found & fixed by this lane**: `quickget-vm getUbuntu`
  never `MkdirAll`'d the VM dir after the `customPipeline` dispatch
  moved ahead of the generic mkdir (regression from the Go
  refactor) — `quickget --download ubuntu-server 24.04` failed with
  `open ubuntu-server-24.04/….part: no such file or directory`.
  Fixed in `tools/quickget-vm/ubuntu.go`; verified live (dir created,
  download resumes via `.part`).
- **Real bugs found & fixed by the unattended lane** (row 4 above):
  `--unattended` dropped on `customPipeline` OSes and the autoinstall
  `user-data` clobbered by the stock seed template — both in
  `tools/quickget-vm` (`ubuntu.go` `finishUbuntu`,
  `seedOptions.userDataVerbatim`).
- **Port-registry race, fixed**: `quickemu-ports reserve` ran
  Stat→WriteFile under the mkdir lock — atomic in practice, but the
  write itself was not create-exclusive (`O_TRUNC` could clobber a
  winner's record if the lock were ever bypassed). Now
  `O_CREATE|O_EXCL` — first creator wins, losers get `PORT_TAKEN`.
  `TestFSMatrixConcurrentReserve` exposed a second, subtler issue:
  it reserved with dead pid 4242, so every fresh record was
  legitimately stale and the next contender's `pruneStale` reaped it
  — all 4 racers "won". Test now reserves with the live test pid;
  3× deterministic PASS.
- **qelib socket-path test made deterministic**:
  `TestSockBindShortAndFixed` asserted the 107-byte sun_path budget
  against `t.TempDir()`, whose depth follows `TMPDIR` — a deep
  TMPDIR (`~/.tmp-qespec`) produced a 108-byte path and flaked.
  Now uses a fixed representative deep workdir; the >107 boundary
  for genuinely deeper dirs remains the launcher's `sockPreflight`
  fail-fast (actionable error, by design).
- **Upstream availability, not implementation**: the all-OS download
  e2e logs (not fails) per-image errors — `ubuntustudio@daily-live`
  is absent upstream at times and `bosslinux` resolves to
  SourceForge mirrors throttled to ~40–150 KB/s (all mirrors
  equally; a 3 GB ISO cannot fit the e2e window). `--check` PASSes
  for both; the failures are mirror/catalogue reality.
- **Module-mode dependency closure**: `tools/qelib` declares
  `renameio/v2` (used by `atomicwrite_unix.go`); every module that
  requires qelib now builds `GOWORK=off` clean — verified across
  all `tools/*/go.mod` consumers.
