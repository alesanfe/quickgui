# How-to — console, SPICE and snapshots

## Embedded console vs external SPICE

| | Embedded console | External viewer (`spicy`) |
|---|---|---|
| Display | VNC live stream when the VM publishes one, QEMU `screendump` (~2 s poll) otherwise | Real-time SPICE video |
| Input | Full keyboard/mouse over VNC (with grab and `Ctrl+Alt+G` release); `sendkey` chords + typed text in screendump mode | Full keyboard/mouse/pointer grab |
| Audio/USB | — | Yes |
| Requires | nothing extra | `spice-gtk` / `spicy` installed |

Use the embedded console for headless troubleshooting (grub menus,
rescue shells). Use SPICE for daily driving.

## Send special keys in the embedded console

Chord chips send common combinations (`Ctrl+Alt+Del`, `Ctrl+Alt+F1..F7`,
`Alt+Tab`). The text field maps each typed character to a QEMU
`sendkey` event — US layout assumed, same as `quickemu --type`.

## Snapshots

From **Machines** → select VM → **Snapshots**:

- **Create**: names a snapshot (internal qcow2 snapshot, instant).
- **Apply**: reverts the disk to the snapshot — destructive to current
  state; the dialog confirms first.
- **Delete**: frees the qcow2 blocks on next commit.
- **Verify**: re-checks the snapshot metadata.
- **External snapshots** (qcow2 backing chains) are listed and can be
  committed (`--disk-resize-commit` flow) from the same menu.

Snapshot a VM while it is stopped for a consistent disk, or while
running if you also want live state — internal snapshots store RAM
state when the VM is running.

## SSH connections and credential profiles

The SSH button (running VM with a detected sshd) opens a connect
dialog that remembers, per machine:

- **Username** and the last **target** — the forwarded localhost port
  or a bridged guest address reported by the agent.
- **Identity file** — appended to ssh as `-i`, browsable.
- **Password** — optional, and only when the desktop keyring is
  available (GNOME Keyring / KWallet via `secret-tool`). The password
  never sits in a config file or on a command line: a per-VM
  `SSH_ASKPASS` helper reads it from the keyring when ssh prompts.

**Test** probes the endpoint non-interactively — BatchMode when no
password is stored, a single keyring-fed prompt otherwise — and reports
whether the connection and credential were accepted. **Clear stored
password** removes the keyring entry. The dialog also offers copying
the raw ssh command, writing a `~/.ssh/config` stanza, forgetting a
stale host key and opening SFTP in the terminal.

When the host has no usable keyring (headless session, Flatpak
without the portal), saved passwords fall back to an encrypted vault
under `~/.local/share/quickgui/secrets` — openssl AES-256, key kept
at mode 0600. The dialog labels which store is in use.

## Guest file access

- **Running VM** → **Guest files…** browses the filesystem through
  the guest agent and pulls files or directories out (batch
  selection, recursive pull, overwrite prompts, cancellable). An
  opt-in write mode adds upload/mkdir/rename/delete.
- **Stopped VM** → **Browse disk (offline)…** reads the primary disk
  with libguestfs (`virt-ls`, `virt-copy-out`) — read-only by
  construction, the image is never mounted writable. Disks with
  several filesystems or LVM get a partition picker. Requires the
  distro's `libguestfs-tools` package; when missing, the menu entry
  explains what to install.

## Console modes

The console picks the best channel available, in order:

1. **VNC streaming** — when the VM runs with `display="vnc"` **or
   `display="spice+vnc"`**, QuickGUI connects a built-in RFB client
   (`lib/infrastructure/vnc/rfb_client.dart`) to `127.0.0.1:5900+N` and
   streams the live framebuffer with real pointer and keyboard input.
   Quickemu publishes the endpoint as `vnc,PORT,HOST` in
   `<vm>.ports`. `spice+vnc` serves both protocols on the same console:
   the embedded VNC view works in-app while `spicy` keeps full SPICE
   features (audio, USB redirection, shared clipboard).
2. **Screendump polling** — otherwise the console polls QEMU
   `screendump` (~2 s): enough for rescue work, GRUB menus and OS
   installers, still one-way for input via `sendkey` chords. A
   **view-only banner** says so in the console itself: the mouse does
   nothing in this mode and typed input goes through the text field
   below the display. The banner dismisses for the session.

For full interaction (audio, USB, clipboard) use **Open external
viewer** — `spicy`/SPICE remains the most complete path.

## Clipboard policy and screenshots

Two directions, two rules:

- **Host → guest** (paste button) types your host clipboard into the
  guest — available whenever the machine runs (it uses the same
  `sendkey` path as the type field, so it works even in view-only
  screendump mode) and always asks first when the text spans several
  lines. It is an explicit action, so it needs no opt-in.
- **Guest → host** (clipboard sync toggle) is **off by default** and
  the first enable shows exactly what you are accepting: while sync
  is on, software inside the guest can replace your host clipboard
  at any moment — whatever you copied is silently lost. The consent
  is remembered; disabling never asks. Avoid copying passwords or
  sensitive data while sync is enabled.

The **screenshot button** encodes the current framebuffer to PNG in
memory and asks where to save it — nothing is written anywhere until
you pick a destination (unlike `quickemu --screenshot`, which drops a
timestamped file into the VM directory whether you want it or not).
Recording to GIF/video follows the same save-picker rule, or the
rotating `<vm>/recordings/` folder when you choose it explicitly.

## Encrypted remote SPICE (TLS)

Local SPICE runs over a unix socket and needs no encryption. When the
endpoint is TCP — **SPICE/display access** set to `remote` or an
explicit bind address — turn on **SPICE TLS encryption** in
Settings → Network (`spice_tls="on"`).

On the next start the launcher generates a private CA plus a CA-signed
server certificate under `<vm>/tls` (directory `0700`, private keys
`0600`) and marks every SPICE channel for TLS, so display, input and
audio streams are all encrypted — not just the handshake channel. A
complete existing set is kept, so the VM keeps a stable identity
across restarts; delete `<vm>/tls` to rotate. Connect with:

```
spicy --host <host> --port <port> \
  --spice-ca-file <vm>/tls/ca-cert.pem
```

The launch output prints the exact command. The toggle is ignored —
with a notice — on the default local unix-socket endpoint, and a VM
that cannot prepare its TLS material refuses to boot rather than
silently serving a plaintext endpoint.

The **Security** view of a VM shows the effective state (disabled /
ignored on unix socket / pending / active) with the certificate's
expiry date — red when expired — plus a "Copy connect command"
action. **Regenerate certificates** there deletes `<vm>/tls` after
confirmation; because the CA is per-VM, destroying the material both
rotates and revokes (no external CRL), and the next launch mints a
fresh pair.

## Guest display scaling

The console scale menu controls how the framebuffer maps to the
window (fit, stretch, native, integer, devicePixels for 1:1 physical
pixels, manual zoom). Two guest-side knobs complement it:

- **Guest DPI…** — picks a DPI (96–192, or "Match host" = 96 × the
  host's devicePixelRatio) applied through the agent as
  `xrandr --dpi` and remembered per VM.
- **Monitor setup…** — on multi-head guests, lists the connected X11
  outputs and offers per-output *Set primary* and *scale*
  (`xrandr --scale`) without touching the global DPI. Wayland guests
  manage monitors themselves, so the dialog says so instead of
  listing nothing.
