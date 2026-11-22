# Troubleshooting installers & packages

Symptoms → cause → fix, for the quickemu backend and quickgui app
packages. For VM *runtime* problems (won't boot, no display, slow install)
see the provisioning docs in the quickemu repo.

## Quickgui won't find Quickemu

**Symptom:** Diagnostics shows *Missing virtualization backend*; downloads
and VM actions fail.

- `quickemu` must be on `PATH`. Check: `which quickemu quickget`.
- **Flatpak:** the sandbox cannot see host `PATH`. Install Quickemu on
  the host; the app reaches it via `flatpak-spawn --host` (the manifest
  grants `--talk-name=org.freedesktop.Flatpak`). If a custom location is
  used, ensure it is on the host `PATH` or symlinked into
  `/usr/local/bin`.
- **macOS:** GUI apps get a minimal `PATH`. Quickgui probes
  `/opt/homebrew/bin` (Apple Silicon) and `/usr/local/bin` (Intel)
  explicitly; a Homebrew install in either works. A custom prefix needs a
  symlink into one of those.
- **AppImage/zip:** no dependency resolution — install Quickemu + GTK3
  manually.

## Package install failures

- **deb:** `Unable to locate package` / unmet deps → the package `Depends`
  on `qemu-system-*`, `swtpm`, `spice-gtk`, `zsync`, etc. Enable the
  distro's repos (or use the tarball + manual deps). `Recommends:
  quickemu` is weak — it never blocks install.
- **rpm:** `nothing provides` → same; `Recommends: quickemu` is weak and
  non-blocking.
- **Flatpak:** `error: No such ref` → add the Flathub remote first
  (`flatpak remote-add --if-not-exists flathub …`) or build from
  `flatpak/io.github.quickemu_project.Quickgui.yml`.
- **macOS dmg:** *"cannot be opened because the developer cannot be
  verified"* → the build is unsigned/notarized-pending; right-click →
  Open (or see `docs/macos-signing.md`). After notarization this becomes
  a normal double-click open.

## Verification cheatsheet

```sh
quickemu --help          # backend present + runnable
quickget --list | head   # catalogue reachable (~950 OSes)
quickreport              # host diagnostics (qemu, swtpm, GPUs, KVM)
flatpak info io.github.quickemu_project.Quickgui   # flatpak install
rpm -qp --recommends quickgui*.rpm                  # weak quickemu dep
dpkg-deb -f quickgui*.deb Recommends                # weak quickemu dep
```

## Signatures & provenance

Release artifacts carry `SHA256SUMS*`, cosign `.sigstore.json` bundles,
minisign `.minisig` (app-verified on update) and GitHub build-provenance
attestations. Verify before installing:

```sh
sha256sum -c SHA256SUMS          # Linux
cosign verify-blob --bundle f.sigstore.json f
```

If a hash or signature fails, **do not install** — treat it as a
supply-chain event and report it.
