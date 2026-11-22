# Release governance — platform policy, DoD & acceptance

How quickgui + quickemu decide what to ship, what "done" means, and the
checklist a release must pass. Companion to
[`artifact-support-matrix.md`](artifact-support-matrix.md) (what exists)
and [`BACKEND_COMPATIBILITY.md`](../backend-integration/BACKEND_COMPATIBILITY.md)
(the quickgui↔quickemu contract).

## Platform support policy

A format earns a **supported** tier only after the *exact published
artifact* is installed on a clean host and smoke-tested — "built in CI"
is not support. Tiers:

| Tier | Meaning | Examples today |
|---|---|---|
| **install-tested** | CI installs the real artifact + smoke-tests | quickemu `.deb`, tarballs |
| **build-only** | CI produces + signs; install not exercised | quickgui `.deb`/`.rpm`/`.AppImage`/`.zip`/`.dmg`, quickemu Nix |
| **portable** | no package manager; user owns deps | AppImage, ZIP, DMG, tarballs |
| **unsupported** | documented spike, not shipped | Windows (ADR-0002), macOS `.pkg` pending runner |

**Rules**

- A weak dep (`Recommends`/`suggests`) must **never** make a package
  uninstallable — the app preflights and degrades instead.
- Every published artifact gets `SHA256SUMS*`, cosign `.sigstore.json`,
  minisign `.minisig` (app-verified) and a provenance attestation.
- No artifact is published for a platform whose backend does not exist
  (Windows stays out until a backend path lands).

## Definition of Done (per change)

- [ ] `flutter analyze` → 0 issues; `flutter test` → green; `dart format` clean.
- [ ] Go: `go run ./tools/dev check` green for touched modules.
- [ ] Packaging changes verified against the *real built artifact*
      (install/smoke), not just "it compiles."
- [ ] New `context.t()` strings → `update_localizations` + `validate_localizations` + es.po filled.
- [ ] Deterministic tests: no dependence on host backend/PATH/preflight state (use fakes/`t.Setenv`).
- [ ] Conventional Commits; version bumped only when the contract surface changes.
- [ ] Docs updated: artifact matrix, install/troubleshooting, ADR if a decision changed.

## Release acceptance checklist

Before a tag is cut:

- [ ] `version-check` passes (pubspec↔tag, `QEVersion`↔tag).
- [ ] Every target artifact builds, signs (cosign + minisign) and uploads.
- [ ] `verify-release` passes: SHA256SUMS well-formed, signature coverage complete, spot-check hash OK.
- [ ] quickemu `.deb` installs + `--help`/`--doctor` clean on a container.
- [ ] quickgui `.deb` install-smoke + `Recommends: quickemu` gate passes.
- [ ] Diagnostics/preflight render correctly with backend present **and** absent.
- [ ] No P0/P1 known debt masked by aggregate scoring — per-provider/per-format results reported individually.

## Known debt register (do not lose track)

| Item | Status | Reactivation |
|---|---|---|
| Apple codesign/notarize | scaffolded, needs `APPLE_*` secrets | configure secrets → step activates |
| macOS `.pkg` real build | scripts+CI ready, unverified | first macOS runner run |
| quickemu `.pkg` signing | gated on `APPLE_SIGNING_IDENTITY` | same |
| Windows anything | deferred (ADR-0002) | Windows/WSL2 backend exists |
| Nix eval/build | flake outputs added, not built | `nix flake check` on a Nix host |
| Flatpak e2e | manifest valid; no flatpak-builder run | flatpak-builder + runtime |
