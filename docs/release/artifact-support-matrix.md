# Artifact & support matrix

Every artifact quickgui and quickemu publish, what it is, how it is
signed/verified, which host dependencies it declares, and — most
importantly — the **honest support level**. "Built in CI" is not the
same as "supported": a format only earns a supported tier once the
exact published artifact has been installed in a clean environment,
launched, and its upgrade/uninstall path exercised.

Legend for **Verification**:

- **install-tested** — CI or manual run installs the real artifact on a
  clean host and smoke-tests it.
- **build-only** — CI produces and signs the artifact; install/launch is
  not exercised in CI.
- **portable** — no package manager; prerequisites are the user's
  responsibility (see *Portable artifacts* below).

## quickgui artifacts

Published by `.github/workflows/release.yml` to the GitHub Release for
each `vX.Y.Z` tag. All artifacts get `SHA256SUMS*`, a cosign keyless
`.sigstore.json` bundle, a GitHub build-provenance attestation, and —
when `QUICKGUI_MINISIGN_KEY` is configured — a `.minisig` detached
signature the app itself verifies on update.

| Artifact | Platform / arch | Package manager | Declared deps | Verification | Notes |
|---|---|---|---|---|---|
| `quickgui-*-linux.deb` | Linux x64, arm64 | dpkg/apt | `Depends: zenity`; `Recommends: quickemu` | build-only | Recommends pulls quickemu when available; app must still preflight when absent. |
| `quickgui-*-linux.rpm` | Linux x64, arm64 | dnf/yum/zypper | `Requires: zenity`; `Recommends: quickemu` (weak, via spec_macros) | build-only | `Recommends` is a weak dep — never blocks install if quickemu is not in repos. |
| `quickgui-*-linux.AppImage` | Linux x64, arm64 | none (portable) | none declared | portable | Needs FUSE or `--appimage-extract-and-run`; no dep resolution. |
| `quickgui-*-linux.zip` | Linux x64, arm64 | none (portable) | none declared | portable | Raw bundle; user must satisfy GTK/quickemu deps manually. |
| `quickgui-*-linux-arm64.*` | Linux arm64 | as above | as above | as above | Same formats, `-linux-arm64` suffix to avoid x64 collisions. |
| `quickgui-*-macos-x64.dmg` | macOS Intel | none (drag to Applications) | none declared | portable | Unsigned — Gatekeeper warns; right-click → Open. |
| `quickgui-*-macos-arm64.dmg` | macOS Apple Silicon | none | none declared | portable | Same as x64. |
| PPA `quickgui` | Ubuntu (x64) | apt | `Recommends: quickemu` (debian/control) | build-only | Source package built via `linux/packaging/debian/`; published by `publish-ppa-x64`. |
| FlakeHub `quickemu-project/quickgui` | NixOS / nix | nix | declared in flake | build-only | `DeterminateSystems/flakehub-push`; see repo `flake.nix`. |
| Flatpak `io.github.quickemu_project.Quickgui` | Linux (x64, arm64) | flatpak | sandboxed; calls quickemu/quickget on host | build-only | `flatpak/*.yml`; runtime `org.freedesktop.Platform//24.08`. |

There is **no Windows artifact**. quickemu is Unix-centric (QEMU
process model, serial/SSH, `.conf` files, shell-outs to `qemu-system-*`,
`swtpm`, `spice-gtk`); a Windows GUI without a working backend would be
misleading, so Windows stays an architecture spike (see
*Windows feasibility* below), not a shipped format.

## quickemu artifacts

Published by `.github/workflows/release.yml`. quickemu is the backend
quickgui shells out to; it is a hard runtime requirement.

| Artifact | Platform / arch | Package manager | Declared deps | Verification | Notes |
|---|---|---|---|---|---|
| `quickemu-*-linux-amd64.tar.gz` | Linux x64 | none (tarball) | documented in packaging/debian/control | install-tested (CI smoke `--help`) | Raw Go binaries; `sudo tar -C /usr/local`. |
| `quickemu-*-linux-arm64.tar.gz` | Linux arm64 | none | as above | install-tested | Same. |
| `quickemu-*-darwin-amd64.tar.gz` | macOS Intel | none | as above | install-tested | Same. |
| `quickemu-*-darwin-arm64.tar.gz` | macOS Apple Silicon | none | as above | install-tested | Same. |
| `quickemu_*_amd64.deb` | Debian/Ubuntu x64 | dpkg/apt | qemu-system-*, swtpm, spice-gtk, usbutils, etc. | install-tested (`apt-get install` + `--help`) | `packaging/debian/control`. |
| `quickemu_*_arm64.deb` | Debian/Ubuntu arm64 | dpkg/apt | as above | install-tested | Same. |
| Nix `quickemu` (`.#quickemu`) | NixOS / nix (all supported systems) | nix | `qemu_full`, `swtpm` | build-only (`nix build`) | `packaging/nix/package.nix` + `flake.nix`. |

Not yet produced: RPM, Arch/pacman, macOS `.pkg`, Homebrew formula,
Windows (any). See *Roadmap / parked* below.

## Portable artifacts (AppImage, .zip, .dmg, raw tarballs)

These formats have **no package manager** to resolve dependencies, so
the app must detect missing prerequisites itself and fail with an
actionable message rather than a generic runtime error. Required
preflight checks (implemented in `PREFLIGHT-1201/1203`):

- **quickemu / quickget** on `PATH` (or a configured location).
- **QEMU** (`qemu-system-*`, `qemu-img`) — required to actually boot VMs.
- **KVM** access (`/dev/kvm`) where hardware acceleration is expected.
- **GTK 3** runtime libs for the Flutter Linux bundle.
- On **macOS**, probe both Homebrew prefixes — `/opt/homebrew/bin`
  (Apple Silicon) and `/usr/local/bin` (Intel) — because Finder-launched
  apps get a minimal `PATH`.

## Runtime dependency reference (DOC-1702)

Every host prerequisite, what needs it, and how each artifact format
satisfies it. Package-managed formats resolve these automatically;
portable formats rely on the in-app preflight (`Setup / dependencies`
in Diagnostics) to detect and explain gaps.

| Dependency | Needed by | Debian/Ubuntu | Fedora/RHEL | Arch | openSUSE | NixOS | macOS | Portable (AppImage/zip/dmg) |
|---|---|---|---|---|---|---|---|---|
| `quickemu` + `quickget` | quickgui (backend) | `apt install quickemu` (PPA/repo) | `dnf install quickemu` | `pacman -S quickemu` | `zypper install quickemu` | `nixpkgs#quickemu` | `brew install quickemu` | manual install + preflight |
| `qemu-system-*`, `qemu-img` | quickemu (VM engine) | `qemu-system-x86`, `qemu-utils` | `qemu-system-x86`, `qemu-img` | `qemu-system-x86`, `qemu-img` | `qemu-x86`, `qemu-img` | `qemu_kvm`, `qemu-utils` | `brew install qemu` | manual + preflight |
| `swtpm` | quickemu (TPM — Win/macOS guests) | `apt install swtpm` | `dnf install swtpm` | `pacman -S swtpm` | `zypper install swtpm` | `nixpkgs#swtpm` | `brew install swtpm` | manual + preflight |
| `spice-gtk` / `spicy` | quickemu (console viewer) | `spice-client-gtk3` | `spice-gtk` | `spice-gtk` | `spice-gtk` | `spice-gtk` | `brew install spicegtk` | optional |
| `zsync` | quickemu (diff downloads) | `apt install zsync` | `dnf install zsync` | `pacman -S zsync` | `zypper install zsync` | `nixpkgs#zsync` | `brew install zsync` | optional |
| `socat` | quickemu (QMP/net probes) | `apt install socat` | `dnf install socat` | `pacman -S socat` | `zypper install socat` | `nixpkgs#socat` | `brew install socat` | optional |
| `zenity` | quickgui (native dialogs) | `apt install zenity` | `dnf install zenity` | `pacman -S zenity` | `zypper install zenity` | `nixpkgs#zenity` | n/a (AppKit) | bundled/NA |
| GTK 3 runtime | quickgui Linux app | `libgtk-3-0` | `gtk3` | `gtk3` | `gtk3` | `gtk3` | n/a | preflight check |
| KVM (`/dev/kvm`) | quickemu (HW accel) | enable VT-x + `kvm` group | same | same | same | same | n/a (Hypervisor.framework) | preflight check |

Notes:

- `quickget` ships **inside** the `quickemu` package/binary — there is
  no separate package to install.
- On **macOS**, GUI apps launched from Finder get a minimal `PATH`;
  the preflight probes `/opt/homebrew/bin` (Apple Silicon) and
  `/usr/local/bin` (Intel) explicitly and reports "found but not on
  PATH" as a fixable degraded state.
- `Recommends:`/`Suggests:` are **weak** deps: they pull the backend
  when available but never block installation — absence is expected and
  handled by the preflight, not by the package manager.

## Windows feasibility (parked — SPIKE/ARCH)

Windows is intentionally **not** shipped yet. Three candidate backends,
none validated:

1. **WSL2 backend** — run quickemu inside WSL2, quickgui on Windows
   talks to it. Closest to a working path; needs a WSL2 detection +
   interop layer.
2. **Remote backend** — quickgui already has a remote-hypervisor
   abstraction (`docs/architecture/remote-hypervisors.md`); a Windows
   client could drive a remote Linux quickemu over SSH/API.
3. **Native port** — port quickemu's Unix assumptions (process model,
   serial, QEMU flags) to Windows/QEMU-w64. Largest effort.

Reactivation condition: a chosen backend path with a working
quickemu-equivalent on Windows/WSL2, then an experimental Flutter
Windows scaffold (ZIP first, MSI/NSIS/MSIX only after smoke tests).

## Roadmap / parked formats

| Format | Repo | State | Blocker / reactivation |
|---|---|---|---|
| quickemu `.rpm` | quickemu | parked (P2) | No RPM in any configured repo for quickgui→quickemu dep; revisit once an RPM repo exists. |
| quickemu Arch/pacman | quickemu | parked (P3) | AUR/packaging decision pending. |
| quickemu macOS `.pkg` / Homebrew | quickemu | parked (P2) | Decide `.pkg` vs cask vs formula; Homebrew is the likely macOS route. |
| quickgui Windows (ZIP/MSI/NSIS/MSIX) | quickgui | parked (SPIKE) | Needs a backend path — see Windows feasibility. |
| quickgui universal macOS DMG | quickgui | parked (P3) | x64+arm64 legs already ship separately; universal is cosmetic. |

## Related docs

- `docs/backend-integration/quickemu.md` — the runtime contract.
- `docs/release/README.md` — signing-key provisioning.
- quickemu `docs/` — host deps and CLI contract.
- `docs/capability_matrix.md` — feature coverage (generated).

*Last audited against release workflows on the commit that added this
file; re-audit when a new artifact or platform lands.*
