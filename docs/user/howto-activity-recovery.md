# How-to — activity, retries, states and recovery

Day-two operations: reading machine states, following work in the
Activity page, retrying what failed and recovering machines that end
up in trouble.

## Machine states

The state chip in the machine list comes from live evidence — the
backend inventory plus a `kill -0` probe of the recorded process — not
from what the app remembers asking for.

| State | Meaning | What to do |
| --- | --- | --- |
| **Running** | The QEMU process is alive. | Open the console, pause, or stop. |
| **Paused** | QEMU is frozen (`stop` in the monitor) — RAM stays allocated. | Resume from the machine menu. |
| **Stopped** | No process, clean state. | Start it. |
| **Stale** | A pid file exists but the process is gone — the VM crashed or was killed outside the app. | Nothing to clean up manually: the next start reuses the machine normally. Treat it as "stopped, but investigate why it died" — the serial log in the console keeps the last output. |
| **Unknown** | The backend reported a state this app version does not understand. | Read the machine details — the raw value is preserved there. Actions that need a known state disable themselves rather than guessing. |

## The Activity page

`Ctrl+4` — every operation the app runs (downloads, starts, stops,
snapshots, clones, backups) appears here as it happens, with live
progress where the backend reports it.

- **Cancel** a running operation from its tile. Cancelling is a
  request, not a kill switch: the operation moves through a
  *cancelling* state and finishes cleaning up before it reports
  cancelled.
- **Pause visual updates** freezes the screen while operations keep
  running underneath — the banner counts what landed while frozen, so
  nothing completes silently.
- **Filters** combine: status tabs, operation kind, target machine,
  failure origin and free text. *Clear filters* resets all of them.
- **Export history** writes the visible history as JSON — the support
  bundle asks for exactly this file.

### Retries

A failed operation that can be re-run safely shows a **Retry** action.
Retry re-dispatches the same parameters as a new operation — the
original failure stays in the history as evidence. **Retry all** in
the History header re-runs every retryable failure at once;
destructive operations (delete, force-stop) never join bulk retries
and always ask for their own confirmation again.

Some failures are deliberately not retryable — when the cause is
something the user must change first (a full disk, a missing file,
a port conflict), the retry would fail the same way. The failure
message says what to fix; after fixing, start the operation again
from its original place.

## Recovering machines

**The machine vanished from the list.** Nothing was deleted — the
library only removes entries for confirmed user deletions. The usual
cause is a storage pool that cannot be read (unmounted drive, network
share down): a banner names the unavailable pool and the machines
reappear by themselves when the location can be read again.

**Two machines with the same name.** A name is resolved to the first
pool everywhere in the app, so a copy in a later pool is unreachable —
a banner names the duplicated machines. Rename or move one copy
(machine menu → *Move/rename*) and both become usable.

**The conf was edited outside the app.** The next save from the
settings page detects the external change instead of silently
overwriting it: you can reload the disk version (discarding your
edits), overwrite it with yours, or merge — picking the winning value
key by key.

**Corrupt or torn state.** The app treats unreadable evidence as "no
data" rather than crashing: a torn pid file reads as stopped, an
unparseable conf key degrades its own feature. If the conf itself is
damaged, the settings page shows the raw file so you can repair it,
and the automatic `.bak` copies next to the conf keep the last working
versions.

## Backing up the app configuration

**Settings → Backup and restore** carries your configuration between
machines and protects it against mistakes.

- **Export settings** writes a portable JSON file with every
  preference — credentials (the remote-API token) and the operational
  histories are never included, so the file is safe to store and
  share.
- **Import settings** reads a backup back. Nothing applies blindly:
  a preview lists exactly which settings would change, with the
  current and incoming values, and you untick anything you want to
  keep as it is. Restoring never deletes keys the backup does not
  mention, and a backup written by a newer QuickGUI version is
  refused with an explanation rather than half-applied.
- **Automatic backups**: before any restore writes a single key, the
  current configuration is snapshotted into the app data directory —
  a restore you regret is itself restorable. The newest five
  snapshots are kept and older ones pruned automatically; each entry
  shows its date and size and can be deleted by hand.

## Protecting secrets

- Shared folders expose host paths to the guest — the settings page
  warns when you pick your whole home directory or a system path, and
  symlinks that escape the chosen folder are called out.
- Failure messages and exported diagnostics pass through redaction:
  host paths, usernames and hostnames are masked in what you share.
  Review the export preview before sending it anywhere — redaction is
  thorough, but you are the last filter.
- Passwords and keys you type into machine configuration stay in the
  machine's own conf file — they are not copied into the app's
  settings, backups of the app configuration or history exports.
