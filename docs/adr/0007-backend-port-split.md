# ADR-0007: Splitting the VirtualizationBackend port

Status: proposed
Date: 2026-12-23

## Context

`VirtualizationBackend` (`lib/features/machines/application/ports/`)
has grown into a 67-method interface covering every backend capability:
lifecycle, snapshots, backups, trash, hotplug, guest-agent verbs,
offline disks, networking, diagnostics, inventory, plugins, launchers.

The cost is not abstract. Every implementer must write ~66 overrides:

| Implementer | overrides | lines |
|---|---:|---:|
| `QuickemuBackend` (real) | 66 | split across 5 part files |
| `FakeVirtualizationBackend` (test) | 66 | 705 |
| `api_routing_backend_provider` (remote) | 66 | 421 |
| `forwarding_backend` (base wrapper) | 66 | 277 |

Adding one backend capability touches all four files plus tests, and
most implementers only care about a fraction of the surface — the fake
implements backup/restore verbs that half the widget tests never use.

## Decision (proposed)

Split the port into cohesive sub-ports, composed — not inherited — by
the backend facade. Proposed boundaries, ordered by cohesion:

1. **VmLifecyclePort** — availability/version/capabilities, list/inspect,
   start/stop/pause/resume/kill, runAction/runVmJson, operationStatus.
2. **SnapshotBackupPort** — snapshots (list/tree/verify), trash,
   backups (list/create/restore/prune/verify).
3. **GuestAgentPort** — guestIp/ping/info/exec/transfer/power/fsfreeze.
4. **StoragePort** — hotplug disks/USB, diskCompact, offline disk
   browse/pull, move/rename, migrateConf, convertDiskImage, linkedClone.
5. **NetworkConsolePort** — connectSsh/probeSsh/sshConfig, SPICE launch,
   port forwards, monitorCommand, vmStats, events, terminal tools.
6. **CatalogProvisionPort** — listOperatingSystems, startDownloadImage,
   runQuickget, exportVm, verifyImage, plugins, profiles.

`VirtualizationBackend` remains as a **facade interface extending the
sub-ports**, so existing call sites compile unchanged during migration;
`QuickemuBackend` implements the facade. Consumers migrate to depending
on the narrowest port they actually use (`x.use(YPort)` injection).

## Consequences

Positive: fakes shrink to the port under test; wrappers forward only
their domain; the remote API backend can implement ports incrementally;
capability gating becomes per-port and self-documenting.

Cost: one mechanical migration across ~600 test files; until consumers
migrate off the facade the duplication persists. **This is not a blind
one-shot refactor** — it needs the full suite green at every step, so it
must proceed in slices (one port per PR) with CI validation, in the
order listed above (lifecycle first — it is the only universally-used
port).

Rejected alternatives: (a) keep the god-interface — the override
duplication keeps growing; (b) split without a facade — forces a
big-bang migration of every call site at once.
