# Hardware validation — pid identity, journal re-arm & download-failure contract (2026-12-25)

End-to-end validation of two defect fixes against a real qemu/KVM VM
and real Linux inotify in WSL2 — not mocks. The harnesses are
ephemeral by design; what this document preserves is the evidence.

## Defect: state detection trusted bare pid liveness

`HostProbe.isVmProcess(pid, vmName)` matches the qemu argv invariant
(state-dir paths / `process=<vm>`). Validated against a live cirros
0.6.3 qemu booted through KVM in WSL2 — the exact probe commands the
production implementation runs:

| Check | Result | Evidence |
| --- | --- | --- |
| live qemu detected as its own VM | pass | `ps -p <pid> -o command=` carries `-name cirros-0.6.3,process=cirros-0.6.3,debug-threads=on` |
| same pid attributed to a wrong VM name | foreign | no match — the cross-VM protection holds |
| nonexistent pid | dead | `ps` exits non-zero |
| foreign process (sleep) attributed the VM | foreign | no qemu argv fragments |
| state-dir paths in argv | present | pidfile, `.s/agent` socket and disk paths all carry `/cirros-0.6.3/` — the invariant is doubly backed, not just by `process=` |
| after `kill -9` | dead | full lifecycle detection flips correctly |

The host environment added unplanned realism: a pre-existing
archlinux qemu already occupied the cirros SPICE/SSH ports (5930 /
22220) — the same conflict class the port registry addresses — and
stale `.s/` socket files made qemu die silently until cleaned. Both
are production-environment truths the validation surfacing honestly
encountered.

## Defect: journal tail blind when the VM dir appears after listen

Exercised the production `VmEventLog.watch()` itself (verbatim copy
of `lib/infrastructure/quickemu/vm_event_log.dart`, only imports
retargeted) on real inotify inside WSL2, not a reimplementation:

| Scenario | Fixed code | Original pre-fix code |
| --- | --- | --- |
| A: dir created 300 ms after listen, journal written 50 ms later (before the watch could arm) | **event arrives** — post-arm drain covers the handoff | blind — nothing ever arrives |
| A2: live appends after arming | stream | blind (never armed) |
| B: dir creation and journal write in adjacent syscalls (race window) | **nothing lost** (seqs 1,2) | blind |
| C: pre-existing dir (common case) | replay + live tail unchanged | same |
| D: cancellation on never-created dir | completes cleanly | same |

The original-code column is the red check: the harness discriminates
exactly the scenarios the fix addresses, so the passing column is
meaningful evidence rather than a rigged fixture.

Scenario B is additionally pinned as a permanent regression test
(`test/unit/infrastructure/vm_event_log_test.dart` —
"same-instant dir creation and journal write lose nothing"); the
others were already covered there.

## Environment notes for reproduction

- WSL2 Ubuntu, `/dev/kvm` working, qemu-system-x86_64 from distro
  packages. TCG emulation is viable but saturates the WSL VM badly
  enough to wedge the `wsl` relay — use KVM.
- The cirros launch script needed its SPICE/SSH ports remapped
  around the pre-existing archlinux VM, and stale `.s/` sockets
  removed — qemu exits silently when the chardev socket path is
  already bound.
- Detached processes do not reliably survive across separate `wsl`
  invocations (session teardown races); the validation harness runs
  launch → validate → kill inside one autonomous script.

## Download-failure classifier contract audit

`classifyDownloadFailure`'s patterns were written to mirror quickget's
messages; this audit checked them against the actual source of truth —
`~/quickemu/tools/quickget-vm` in WSL (`fetch.go`, `cache.go`,
`main.go`) — and through the production classifier itself:

- `download failed: HTTP %d` (fetch.go:246), checksum `doesn't match`
  (fetch.go:406), `is not an ISO 9660 image` (cache.go:275),
  `get: url resolution failed` (main.go:416), `unsupported URL scheme`
  (fetch.go:32) — all confirmed verbatim against source, all 13
  contract checks pass through the real classifier.
- **Gap found and fixed**: the real binary's `ERROR! <os> is not a
  supported OS.` (captured verbatim from quickget 5.3.0) fell through
  to the generic retryable `DOWNLOAD_FAILED` — a permanent condition
  burning retry budget. Now classified `DOWNLOAD_UNSUPPORTED_OS`,
  non-retryable, with a corpus regression entry.
