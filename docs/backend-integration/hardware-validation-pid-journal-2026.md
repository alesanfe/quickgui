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

## HMP monitor contract validation (2026-12-25)

The monitor-output parsers were validated against real QEMU output
captured in WSL2 (qemu-system-x86_64 6.2, frozen CPU `-S`, unix-socket
monitor — the guest never needs to boot for HMP contracts).

### `info usernet` — `_parseHostForwards` regex CONFIRMED correct

Real output with quickemu-style netdev:

```
Hub -1 (n1):
  Protocol[State]    FD  Source Address  Port   Dest. Address  Port RecvQ SendQ
  TCP[HOST_FORWARD]  13               *  2222       10.0.2.15    22     0     0
```

The regex's five-column shape (FD, source, host-port, dest, guest-port)
matches — including the `*` wildcard source address.

### `info status` — priority order CONFIRMED correct

Real output is `VM status: paused (prelaunch)` — BOTH tokens present.
The parser checks 'prelaunch' before 'paused', the only correct order.

### `info block` — DEFECT FOUND AND FIXED (STO-03)

Real output for a quickemu x86 cdrom launch (`-drive media=cdrom,index=2`,
no `id=` — per `tools/quickemu-launch/boot.go`):

```
ide2-cd0 (#block198): /path/rancheros.iso (raw, read-only)
    Attached to:      /machine/unattached/device[18]
    Removable device: not locked, tray closed
```

**The word 'cdrom' appears in NO line.** The parser scanned for
'cdrom'/'media=cdrom' lines — it matched nothing, fell back to `cd0`,
and hot eject/replace hit a nonexistent device on every x86 VM.
Worse, the capture fixtures encoded `ide1-cd0 (#block392): virtio
cdrom media=cdrom tray=closed` — a fabricated shape no QEMU emits —
so the test suite validated the parser against fiction while the
feature was broken in production. The fix parses the device NAME
(`cd<N>` / `<bus>-cd<N>` — QEMU's universal cd-device naming), the
fixtures now carry the real captured shape, and a regression test
drives the menu against the hardware-captured output.

Lesson generalizing beyond this fix: **any parser of external-tool
output whose only evidence is its own test fixtures is unverified
until checked against the tool's real output** — the fixture and the
parser share one author and one assumption.
