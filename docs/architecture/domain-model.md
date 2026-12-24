# Domain model and event flow

The concepts the whole app shares, where they live and how information
moves between them.

## Machines

`VmStatus` (`features/machines/domain/vm_status.dart`) is deliberately
small: `running`, `stopped`, `paused`, `stale`, `unknown`.

- **`stale`** means evidence without a process: a pid file exists but
  the process is gone (crash, external kill). The UI treats it as
  stopped-with-a-history, never as an error in itself.
- **`unknown`** is the forward-compatibility valve: a backend newer
  than the app can report states this build does not understand. The
  raw wire value is preserved in details, and state-dependent actions
  disable themselves instead of guessing. Nothing in the app may
  throw on an unrecognized state string — `VmStatus.fromWire` maps
  anything unexpected to `unknown` by construction.

Machine state is **evidence-derived, not remembered**: the manager
combines the backend inventory with a live `kill -0` probe of the
recorded pid (through the `HostProbe` port), so a machine quickgui
never started still shows correctly, and a machine killed outside the
app stops being "running" on the next scan.

## Operations and the activity journal

Every unit of work the app performs — downloads, starts, stops,
snapshots, clones, backups, restores — is an `AppOperation`
(`features/activity/domain/app_operation.dart`) in the activity
journal. The journal is the single source of truth for "what is
happening"; presentation surfaces observe it, they do not track
their own version of events.

Lifecycle states: `running` → `cancelling` → terminal (`finished` /
`failed` / `cancelled`). Cancellation is always a *request*: the
operation transitions to `cancelling` and cleans up before reporting
cancelled, so no half-terminated processes leak.

**Retry descriptors**: failures that are safe to re-run carry the
structured parameters of the original dispatch. Retrying creates a
*new* operation — the failure stays in history as evidence.
Destructive operations never join bulk retries. Some failures are
deliberately not retryable: when the cause is something the user must
change first (full disk, missing file, port conflict), an automatic
retry would fail identically, so the UI points at the cause instead.

**Reconciliation on restart**: operations in flight when the app
closed are reconciled against reality at startup rather than blindly
resumed or silently dropped.

**Retention**: the journal is bounded by days and by a hard entry cap
(user-configurable), applied on restore and on every persist — the
store can never grow without limit, and therefore the activity view
never needs to handle unbounded data.

## Event flow

```
user action ──► use case (application/) ──► port call
                                               │
             activity journal ◄── progress ◄── backend process
                   │                             (quickemu/quickget)
                   ▼
        presentation watches providers
```

- Widgets never spawn processes; they invoke use cases that go through
  the `VirtualizationBackend`/`HostProbe`/`VmConfigStore` ports.
- Progress events flow from backend stdout/structured envelopes into
  the journal; widgets rebuild from provider state.
- External change is first-class input: the VM scan re-reads the
  filesystem on a timer and the conf editor fingerprint-detects
  outside edits, because the machine files do not belong to the app
  alone.

## The conf document

VM configuration is parsed into a `ConfDocument` that preserves key
order and unknown keys — writing back never drops what the app does
not understand, which is what makes coexistence with hand-editing and
quickemu upgrades safe. Saves detect external modification through a
fingerprint taken at load; on conflict the user chooses reload
(theirs), overwrite (yours) or a per-key merge.

## Ports as the extension seam

Everything environmental sits behind a port in
`features/*/application/ports/`:

| Port | Production | Test |
| --- | --- | --- |
| `VirtualizationBackend` | quickemu process wrapper | `FakeVirtualizationBackend` |
| `HostProbe` | system probes (memory, ports, processes) | `FakeHostProbe` with knobs |
| `VmConfigStore` | atomic conf file writes | in-memory/temp-dir fakes |
| `PreferencesRepository` | shared_preferences / JSON file | `FakePreferencesRepository` |

New behavior that needs the environment adds a method to the port and
a knob to the fake — never a conditional on `Platform` or a test-only
code path in production code.
