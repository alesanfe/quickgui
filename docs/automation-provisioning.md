# Automation — unattended provisioning from Quickgui

The **Automation** page drives `quickprovision` (sibling of
quickemu/quickget): a declarative TOML profile goes in, a VM is
created, installed, provisioned and verified hands-free, and a typed
evidence bundle comes out. This document covers the profile schema,
the Raw TOML escape hatch, secrets, recovery and version
compatibility.

The wire contract between the engine and this app is versioned and
documented in the quickemu repo:
`quickemu/docs/automation-contract.md` (protocol v1, event catalog,
`run.failed` codes, `list`/`status`/`verify-artifacts`).

## Profile fields

The form covers the common fields; **Edit TOML** exposes the whole
schema. A generated profile looks like:

```toml
[profile]
name = "myvm"
description = "dev box"

[system]
os = "alpine-cloud"        # required — catalog OS id
release = "v3.21"          # required — catalog release
edition = ""               # optional — catalog edition
arch = "amd64"             # amd64|arm64

[machine]
cpus = 2
ram = "4G"
disk_size = "40G"
ssh_port = 0               # 0 = auto
boot = "efi"               # efi|legacy|secure — empty keeps conf default

[identity]
hostname = "myvm"
username = "quickemu"
password_env = "QUICKGUI_AUTOMATION_PASSWORD"  # see Secrets
ssh_key_file = ""
ssh_authorized_keys = ["ssh-ed25519 AAAA… dev@host"]
allow_pw_auth = true       # only meaningful with a password

[locale]
lang = "en_US.UTF-8"
keyboard = "us"
timezone = "UTC"

[automation]
provider = ""              # empty = engine inference; nocloud|serial|answerfile|…
install_timeout_min = 55
ssh_timeout_min = 15
allow_visual_install = false  # hand over to the installer UI on failure

[provision]
packages = ["git", "curl"]
services = ["qemu-guest-agent"]
# files = [ { source = "…", destination = "/etc/…", mode = "0644", owner = "root" } ]
# commands = [ { name = "…", run = "…", as = "root" } ]

[[verify]]
name = "hostname"
run = "hostname"
expect = "myvm"

[finalize]
shutdown = true            # power off when done
snapshot = ""              # optional snapshot name
```

### Validation

`quickprovision` validates syntax **and** semantics before anything
destructive runs: `system.os`/`release` required, `machine.boot` must
be `efi|legacy|secure`, `ssh_port` in range, `password_env` must be a
valid variable name, file destinations/modes/owners and command
names/runs are checked, `[[verify]]` commands must be non-empty.
Hostile input fails closed — the engine never silently "fixes" a
profile into something the user didn't write.

## Raw TOML — full-schema escape hatch

- **Edit TOML** opens the profile as text. Whatever you save there
  becomes the source of truth for the next plan/run — the form keeps
  showing its own values but never overwrites your edit (a
  "TOML modified manually" chip offers to hand control back).
- The engine validates on `plan`/`run`; errors surface with the
  parser's line/column context.
- While editing, the dialog warns (never blocks) on:
  - a literal `password = "…"` — prefer `password_env`;
  - suspicious patterns in commands/files (`rm -rf`, `mkfs`,
    `curl … | sh`, `> /dev/…`, `sudo …`).
- **Regenerate** asks for confirmation and shows a line-level diff
  of what would be lost (secret-looking values are masked), with a
  **Copy diff** action — hand edits are never silently discarded.
- **Profiles are immutable during a run.** Once a run starts, the
  launched TOML cannot change — mutate inputs only between runs.
  Lifecycle verbs are `status`, `cancel`, `resume`.
- **`reconfigure` re-applies provisioning to an installed guest**
  (AUT-MID-002/003) — a scoped post-launch verb, not a mid-run profile
  edit. `quickprovision reconfigure --profile <toml> --vmdir <dir>
  [--run <runId>]` runs only the `provision` + `verify` steps over SSH:
  packages, services, files, commands and checks are re-applied while
  disks, users and the installed OS stay untouched. It is deliberately
  *not* a resume — there is no state.json or ops-journal entry, so
  `list`/`resume` never pick it up; evidence lands in
  `.quickprovision/reconf-<runId>/` (events.jsonl + SHA256SUMS).
  - Target: the newest **completed** run under the VM dir (or the
    `--run` pin); unfinished runs must be resumed, not reconfigured.
    A live sibling run under the same VM dir refuses the operation.
  - Guest state: SSH is probed once — reachable guests go straight to
    `provision`; a powered-off VM is booted through its `.conf`
    (the `port_forwards` entry survives install) and awaited via
    `wait-ssh`; a mid-boot guest only waits. The VM is left running.
  - Auth: the profile's own credentials — `identity.ssh_key_file`
    and/or the resolved `password`/`password_env`. The ephemeral run
    key is deleted at `seal` by design (QP-SEC-003) and is never
    reused.
  - GUI: completed runs and discovered-run rows offer **Re-apply
    provisioning** behind a confirmation dialog; the reconfigure
    stream folds into the same run card (`mode: reconfigure` badge,
    `targetRun` provenance).

## Secrets

- The GUI writes `password_env = "QUICKGUI_AUTOMATION_PASSWORD"` by
  default (the **Password env var** field overrides it — any valid
  shell identifier works, and `resume` honours the name the profile
  declares) — never the password itself. The value travels in the
  child process environment and lives in the session keyring under
  the profile slug.
- On success the keyring entry is cleared; on failure it stays so
  `resume` still resolves `password_env`.
- Passwords must not appear in events, logs, fixtures or the profile
  file — the Raw TOML warning exists to catch regressions.

## Runs, discovery and recovery

- **In-session runs** stream JSONL events into the run card:
  steps, progress, per-file/per-command provisioning outcomes
  (`provision.file`/`provision.command`), structured
  `run.diagnostics` on failure (serial tail, seed/HTTP tail,
  screenshots — each marked when truncated), verify results with
  their `expect`/`matched` verdict, the typed `artifacts` manifest,
  and run provenance — the profile's SHA-256 and declared origin
  (`gui`, shown next to the status chip).
- **Runs found on this machine** lists `.quickprovision` state under
  every VM folder in the working directory — CLI, batch and
  prov-e2e runs included. Inspection is read-only; the list
  re-scans every 30 s and decorates each row with the ops-journal
  verdict (`journal:<state>`) and declared origin when the engine
  recorded them. **Resume** on an external run is disabled while
  another run is in flight.
- **Poll run status** queries the ops journal via the `opId`
  persisted in `state.json` — the engine's verdict independent of
  any live stream, so it answers "still alive?" even after a GUI
  restart.
- **Resume** re-enters at the first incomplete step with the same
  run id, keypair and SSH port; `events.jsonl` continues its `seq`
  numbering (no restart at 1). Only unfinished runs are resumable.
  The engine refuses (`RESUME_LIVE`) while the owning runner still
  looks alive — ops-journal `workerPid` verified against `/proc`,
  plus `state.json` freshness for pre-journal runs; `--force`
  overrides for edge cases.
- **Cancel** flags the ops-journal entry; the runner aborts at the
  next step boundary and tears down its own QEMU. Killing the GUI
  does not kill the run — it keeps going headless.
- **Visual fallback** (`automation.allow_visual_install = true`):
  when the *unattended install itself* fails — `launch-install` or
  `await-install` — the engine emits a `VISUAL_FALLBACK` warning,
  tears down that VM, drops the unattended provider's boot wiring
  (kernel/initrd/boot_args/seed keys — but keeps `iso=`/`fixed_iso=`
  attached) and re-runs `prepare`+`launch` on the visual provider on
  the same acquired image. The user then drives the installer in the
  VM window and the run ends at `run.completed` — **no**
  provision/verify/seal on that path. `plan` surfaces the contract
  as a warning so it is never a surprise. Failures outside the
  install phase (resolve, prepare, wait-ssh, …) never fall back.

### Evidence and integrity

Every run produces an artifacts dir: `events.jsonl`, `serial.log`,
`http.log`, `SHA256SUMS`, `summary.txt`, `state.json`,
`screen-*.ppm`. The Evidence section lists them typed (log /
screenshot / checksums / summary) with sizes and SHA-256 prefixes,
and opens files only through safe paths (no traversal, host
`xdg-open`). **Verify integrity** re-hashes every file against
`SHA256SUMS` (`quickprovision verify-artifacts`) and reports
`ok` / `missing` / `mismatch` / `invalid-path` per file — a tampered
manifest cannot point the checker outside the artifact dir.
`sealed` means the key material was scrubbed after a successful run.
Screenshot artifacts also get an in-app **Preview** — the PPM is
decoded natively (bounded dimensions, corrupt headers rejected)
with `Open` kept as the external escape hatch.

## Compatibility

| Quickgui \ quickprovision | legacy (no `protocol` event) | contract v1 |
|---|---|---|
| current                   | works — treated as v0       | full contract |
| older                     | works                       | ignores unknown events, keeps folding known ones |

- Unknown JSONL events are ignored by design; new `data` keys are
  always optional.
- `verify-artifacts`/`list`-`opId` need a recent engine — the GUI
  degrades to "unavailable" rather than failing.
- Legacy profiles without the newer fields still run; new fields
  (`machine.boot`, `allow_visual_install`, `allow_pw_auth`) have
  safe defaults.

## Known limitations

- **Start-gate scope**: the concurrency cap and RAM preflight
  (QGUI-P0-021) govern starts initiated by quickgui itself — the
  manager, the details page, the post-download button and the
  wizard's start-after-download. An automation run boots its VM
  *inside* the `quickprovision` engine's own process tree: the GUI
  spawns the engine as a black box and cannot intercept starts it
  does not perform, so a provisioning run can exceed the configured
  simultaneous-start cap. Hardening this is a cross-repo decision —
  either the engine enforces the cap itself, or the contract grows a
  "request start" round-trip so the GUI stays the admission point.

## Retention policy (AUT-SEC-004)

- **Profiles** (`automation-profiles/*.toml`, mode 0600) persist until
  deleted — they contain no secrets (`password_env` only).
- **Run artifacts** (`<vm>/.quickprovision/<runId>/`) persist with the
  VM: `events.jsonl`, `serial.log`, `http.log`, `SHA256SUMS`,
  `summary.txt`, `screen-*.ppm`. Sealed runs scrub key material.
- **Secrets** live only in the session keyring (per profile slug) and
  the child process environment — cleared after a successful seal,
  kept after failure so `resume` can resolve `password_env`.
- **Nothing is auto-deleted**: evidence of a failed run is never
  removed by the GUI. Prune `<vm>/.quickprovision/` manually when
  discarding a VM (`quickemu --delete-vm` removes the whole dir).
- The in-app PPM preview decodes in memory only — no temporary
  PNG/converted files are ever written.

## Where things live

- Generated profiles: `<workDir>/automation-profiles/<slug>.toml`
  (mode 0600).
- Run state + artifacts: `<vmDir>/.quickprovision/<runId>/`
  (`state.json`, `events.jsonl`, `artifacts/`).
- Ops journal: `<vmDir>/ops/` — shared with `quickemu --status`.
