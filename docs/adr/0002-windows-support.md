# ADR 0002: Windows support — deferred, backend-bound

## Status: accepted (decision: do not ship a Windows build yet)

## Context

The installer backlog asks whether quickgui should ship a Windows
artifact. Auditing the code shows the app is not merely "Flutter + a
bit of path handling" — it is a thin orchestration layer over the
**quickemu** backend, and that backend is Unix-only.

Concrete couplings found:

- **Backend tools are Unix binaries.** quickgui shells out to
  `quickemu`, `quickget`, `quickreport`, `spicy` (SPICE display),
  `ssh`/`scp`/`sftp`/`ssh-keygen` (guest access), `swtpm`, `qemu-img`
  and `quickemu-net`. None of these exist as the expected CLI on
  Windows.
- **`.conf` VM configs are bash-sourced** `key="value"` files
  (`lib/infrastructure/storage/vm_config.dart` documents them as
  "bash-sourced assignments"). quickemu parses them with shell
  semantics — not a portable format.
- **Process model assumes a POSIX host.** `runHost`/`hostWrap` route
  through `flatpak-spawn --host` when sandboxed; `commandAvailable`
  uses `which`; folder opening uses `xdg-open`; file ops use `chmod`,
  `tar`, `openssl`, `sysctl`. Only two files reference `isWindows`
  (tray + shell guards) — Windows is effectively unhandled.
- **The backend itself is Unix-scoped.** quickemu drives
  `qemu-system-*`, `swtpm`, `spice-gtk`, serial consoles and `.conf`
  files — all documented Linux/macOS host targets. There is no
  quickemu-for-Windows to point a Windows GUI at.

Shipping a Windows quickgui today would produce an installer whose
every meaningful action fails — worse than no artifact.

## Decision

**Do not build a Windows quickgui now.** Windows stays a documented
spike, not a shipped format (mirrors the note already in
`docs/release/artifact-support-matrix.md`). Revisit only when a viable
backend path exists. Candidate paths, in order of feasibility:

1. **WSL2 backend (most viable).** A Windows quickgui could shell out
   to `wsl.exe` and drive the *Linux* quickemu inside WSL2. Reuses the
   entire existing backend; the GUI work is a `wsl.exe`-aware
   `runHost`/`hostWrap` + path translation (`\\wsl$\` ↔ `/mnt/`). Still
   a real project (process model, file sharing, display forwarding).
2. **Full quickemu Windows port.** Requires solving swtpm/SPICE/QEMU
   process management on Windows first (QEMU-WIN-1101..1103) — large,
   uncertain, and blocked on the same hardware/CI constraints.
3. **Remote backend.** Out of scope — that is a different product
   (remote VM manager), not quickgui.

## Consequences

- No `windows/` Flutter scaffold, MSI/NSIS/MSIX, or Windows CI job is
  created — doing so would ship a non-functional artifact.
- `QEMU-WIN-*` / `GUI-WIN-*` backlog items remain parked; their
  reactivation condition is "a working Windows or WSL2 backend exists."
- The portable-contract docs keep stating **no Windows artifact** so
  users are not misled.
- If WSL2 proves acceptable, the cheapest first step is a spike that
  wraps `runHost`/`hostWrap` to prefix `wsl.exe --cd <dir>` and maps
  working-directory paths — no backend rewrite needed.
