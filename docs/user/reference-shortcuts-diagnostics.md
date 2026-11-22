# Reference — keyboard shortcuts and diagnostics

## Global shortcuts

| Keys | Action |
|---|---|
| `Ctrl+1..6` | Jump to Home / Machines / Create / Activity / Settings / Diagnostics |
| `F1` | Shortcut help dialog (also in Settings → Keyboard shortcuts) |
| `Ctrl+N` | New machine (Create page) |
| `Ctrl+F` | Focus machine search |
| `Ctrl+R` | Refresh machine list |
| `Esc` | Exit multi-select; close dialogs |

## Diagnostics page

`Ctrl+6` — self-service debugging:

- **Backend status**: quickemu/qemu/spicy versions detected on `PATH`.
- **Doctor**: runs `quickreport` plus app-side checks (stale locks,
  orphaned plans, conf parse errors); each finding offers a repair
  action.
- **Log store**: the session log (`AppLog`) with level filter —
  export it when filing a bug.
- **Performance**: with `QUICKGUI_PERF=1` in the environment, startup
  and frame-timing records appear under the `ui.perf` logger. See
  `docs/testing/performance.md`.

## Typed errors

Failures surface as `AppFailure` with a stable `code` (`VM_NOT_FOUND`,
`LOCK_BUSY`, `CHECKSUM_MISMATCH`, …) and a `retryable` flag. Codes map
to families (`vmNotFound`, `spaceLow`, `timeout`…) — report bugs with
the code + the Diagnostics log export.

**Report a problem** (Help menu) builds a Markdown bundle — what you
were doing, reproduction steps, sanitised diagnostics — with three
exits: **Copy as Markdown**, **Save** to a file, and **Open as GitHub
issue**, which copies the bundle to the clipboard and opens the
pre-filled `quickgui` issue form in the browser (the title travels as
a URL parameter; the body is pasted manually — URLs have length
limits). There is no telemetry endpoint: sharing is always a
conscious action by the user.

## Updates and channels

**Settings → Check for updates** detects how this build was installed
(Flatpak / AppImage / deb/rpm / portable) and offers the matching
action. The dialog's **Stable / Beta** selector chooses the release
channel:

- **Stable** queries GitHub `/releases/latest` — the newest published
  release, skipping prereleases.
- **Beta** scans the releases listing for the newest non-draft entry,
  including `*-rc*`/`*-beta*` builds; the result is labelled
  "(beta)". The choice persists across launches.

Flatpak installs delegate to `flatpak update -y`. Other channels
download the artifact to `<dest>.part`, verify expected size plus the
format signature (ELF/ar/rpm/zip — upstream does not publish
checksums yet), then rename it: a failed download leaves nothing
behind. `.deb`/`.rpm` open in the system installer; AppImages are
made executable; archives and portable builds open their folder.

**Rollback**: there is no in-app downgrade — install the older
release artifact manually from the releases page. For Flatpak,
`flatpak update` itself does not keep older commits visible to
users; the safe downgrade path is reinstalling the previous
package (your VMs and settings live outside the install and are
unaffected).

## quickgui-cli (scripting)

`bin/quickgui_cli.dart` is a headless entry point for app-side data —
run it with `dart run bin/quickgui_cli.dart` from a checkout (or
`dart compile exe` it). It covers library inventory and `.conf`
editing; VM lifecycle (start/stop/snapshots) stays in `quickemu(1)`.

```bash
quickgui-cli [--dir PATH]… [--format json|text] <command>
  list                    # VMs found in the pool dirs
  groups                  # collections from vm tags (<collection>:<label>)
  profiles                # profiles under the data root (* = active)
  profiles copy SRC DST   # migrate a profile (prefs + secrets vault +
                          # app state); 'default' = the base root.
                          # An existing non-empty DST needs --force
                          # (merges: DST-only entries are kept)
  prefs [KEY]             # app preferences: all or one key
  prefs set KEY VALUE     # write a pref (JSON-typed; app must be
                          # closed, or pass --force)
  prefs unset KEY         # remove a pref (same guard)
  show VM                 # dump a VM's conf entries
  config get VM KEY       # read one key
  config set VM KEY VALUE # write one key (atomic, comments preserved)
  config unset VM KEY     # remove a key entirely (≠ empty value)
  vm VM <flags…>          # lifecycle via quickemu: resolves the VM
                          # name to its conf, execs `quickemu --vm
                          # CONF <flags…>` — args and exit code pass
                          # through; $QUICKEMU overrides the binary
  pools                   # resolved search dirs
```

Pool dirs resolve from `--dir` flags, then `$QUICKGUI_DIRS` (a
colon-separated list), then the app's own `workingDirectory` +
`extraLibraryDirs` preferences, then the working directory. The
preferences file is `$QUICKGUI_PREFS` or
`$XDG_DATA_HOME/quickgui/shared_preferences.json`. `--format json`
emits the quickemu v1 response envelope
(`schemaVersion`/`success`/`data`/`errors`), so scripts can share
parsing with the Go tools. Exit codes: 0 ok · 1 operational error ·
64 usage error.

`config` writes and `prefs` writes are atomic (temp + rename) and conf
mutations serialize on `<conf>.lock` (advisory flock), so the CLI and a
running app can't lose each other's edits. `prefs set/unset` refuses to
run while the app is open — its in-memory cache would clobber the
edit — unless you pass `--force`. Values are JSON-coerced
(`prefs set extraLibraryDirs '["/mnt/vms"]'` stores a real list; plain
words stay strings). Every `prefs`/`groups`/`list` honours
`$QUICKGUI_PROFILE` exactly like the app: with it set, prefs resolve
under `$XDG_DATA_HOME/quickgui/profiles/<name>/`.

## Multiple users and profiles

Per-OS-user isolation is automatic — preferences, the secrets vault and
the default library all live under each user's `$XDG_DATA_HOME`
(`~/.local/share/quickgui`), and the OS keyring is per login session.
Credentials never live inside the VM directory, so a pool shared with
group permissions does not leak them to other users.

App-level profiles (one login, several Quickgui setups) work both
inside the app and from the shell. **Settings → Virtual machines →
Profile** shows the active profile and opens a picker: select an
existing profile or create one and Quickgui relaunches itself with
the matching `QUICKGUI_PROFILE` (a window-reload — no live state is
migrated). From the shell the same mechanism is the env var:

```bash
QUICKGUI_PROFILE=work quickgui   # work profile
# → ~/.local/share/quickgui/profiles/work/shared_preferences.json
# → ~/.local/share/quickgui/profiles/work/secrets/
```

A profile gets its own preferences (library directories, tags, theme),
its own secrets vault, and — since the default library is a preference
— its own VM working directory. Profile names are restricted to
`[A-Za-z0-9._-]`; an invalid name falls back to the default profile.
Everything still shares the OS keyring and the quickemu install.
An alternative for full isolation is a different `XDG_DATA_HOME`
root (`XDG_DATA_HOME=~/.quickgui-work quickgui`).

To migrate or duplicate a profile's data (preferences, secrets vault,
saved state) between profiles, use `quickgui-cli profiles copy SRC
DST` — `default` selects the base profile, and copying over an
existing profile requires `--force` and merges instead of wiping it.
Copying from the default profile never copies other profiles inside
it.
