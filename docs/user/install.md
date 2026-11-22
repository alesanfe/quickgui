# Installing Quickgui

Quickgui is a frontend for **Quickemu/Quickget** — the backend that
downloads OS images and runs the VMs. Install the backend first, then
the app. Both are on the same release train but version independently.

> The exact artifact names, signatures and honest support levels live in
> [`docs/release/artifact-support-matrix.md`](../release/artifact-support-matrix.md).
> This page is the *how-to*; that page is the *what/why*.

## 1. Install the Quickemu backend

Pick the format for your host. Quickemu is a hard requirement — Quickgui
preflights for it on launch and shows remediation steps if it is missing.

### Linux (deb — Debian/Ubuntu)

```sh
sudo apt install ./quickemu_*_amd64.deb   # or quickemu_*_arm64.deb
```

Pulls in QEMU, swtpm, spice-gtk, zsync and the rest automatically. Verify:

```sh
quickemu --help && quickget --list | head
```

### Linux (rpm — Fedora/RHEL/openSUSE)

```sh
sudo dnf install ./quickemu-*.rpm    # or zypper install
```

### Linux (tarball — any distro)

```sh
sudo tar -xzf quickemu-*-linux-amd64.tar.gz -C /usr/local
```

You must install the runtime deps yourself (see
`quickemu/docs/supported-platforms.md`): `qemu-system-*`, `swtpm`,
`samba`, `zsync`, `spice-gtk`, `usbutils`, `pciutils`, `procps`,
`util-linux`, `mesa-utils`, `xdg-user-dirs`.

### Linux (Nix)

```sh
nix profile install github:quickemu-project/quickemu
# or: nix run github:quickemu-project/quickemu -- --help
```

### macOS

Homebrew is the recommended path (handles QEMU + swtpm + samba + zsync):

```sh
brew install quickemu        # or the project's tap
# .pkg alternative: download quickemu-*-darwin-*.pkg and double-click
```

Quickemu also ships a `.pkg` convenience installer; it places binaries in
`/usr/local` and prints post-install guidance. See
`quickemu/docs/adr/0016-macos-distribution.md`.

## 2. Install Quickgui

### Linux

- **deb** (Debian/Ubuntu, incl. PPA `ppa:flexiondotorg/quickemu`):
  `sudo apt install ./quickgui_*_amd64.deb`
- **rpm** (Fedora/RHEL/openSUSE): `sudo dnf install ./quickgui-*.rpm`
- **Flatpak**: `flatpak install --user -y flathub io.github.quickemu_project.Quickgui`
  (or build from `flatpak/` — see `flatpak/README.md`). Quickemu must be
  installed on the **host**; the sandbox reaches it via `flatpak-spawn`.
- **AppImage / zip** (portable, any distro): download, `chmod +x`, run.
  No dependency resolution — install GTK3 + the Quickemu backend yourself.

### macOS

Download `quickgui-*-macos-*.dmg`, drag **Quickgui** to Applications.
Unsigned builds show a Gatekeeper prompt — right-click → Open, or see
`docs/macos-signing.md` for the notarized path once Apple secrets exist.

There is **no Windows build** yet — see the Windows feasibility note in
the artifact matrix.

## 3. First run

1. Launch Quickgui. The **Diagnostics → Preflight** panel lists backend
   status; a missing `quickemu`/`qemu`/KVM shows as a blocker with
   copy-paste remediation.
2. Pick an OS from the catalog (~950 via `quickget --list`), choose a
   working directory, and download.
3. Create the VM, then run it — Quickgui drives `quickemu` under the
   hood (serial console, SPICE, snapshots, SSH port forwarding).

## Troubleshooting

- **"Missing virtualization backend"** — install Quickemu (step 1) and
  ensure `quickemu` is on `PATH`. On Flatpak, install it on the host.
- **VM won't start / no KVM** — `/dev/kvm` must exist and be accessible;
  on Linux add your user to the `kvm` group and re-login.
- **Download fails** — run `quickget --check <os>` on the CLI to see the
  resolved URL and any hash mismatch.
- See `docs/user/reference-shortcuts-diagnostics.md` for the full
  diagnostics reference.
