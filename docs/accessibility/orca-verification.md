# Orca / AT-SPI verification protocol

How to verify QuickGUI with a real assistive-technology stack on Linux.
Flutter desktop exposes semantics over AT-SPI (`libatk`), so Orca is the
reference screen reader. The semantic contract itself is pinned by
`test/widget/new_gaps_test.dart` (group `AT-SPI contract`) — this document
covers the interactive pass that tests cannot perform.

## Prerequisites

```bash
sudo apt install orca at-spi2-core accerciser
# accerciser = AT-SPI tree inspector (optional but recommended)
```

Run the app from a normal GNOME/Wayland or X11 session — not headless:

```bash
flutter run -d linux
# or the release bundle:
build/linux/x64/release/bundle/quickgui
```

## What the app must emit

The widget tests pin these semantics — Orca should announce the same:

| Surface | Semantics | Expected Orca speech |
|---|---|---|
| VM state chips (list + details) | `Semantics(liveRegion: true)` + label | state change spoken without focus ("running") |
| Operation/download progress | live region + `label` with percent | progress announced on update |
| Icon-only buttons | tooltip → `SemanticsFlag.isButton` + label | "button: refresh" etc. |
| Text fields | `isTextField` + `labelText` | field purpose on focus |
| Navigation destinations | selected/enabled flags | current section announced |
| Console record button | toggle state + "Record console to GIF"/"Stop recording (N frames)" | state + frame count on toggle |
| Guest file browser | mode toggle ("Read-only"/"Write mode") + per-row actions | mode and action labels |
| Batch toolbar | disabled actions speak their `DisabledReason` ("Requires a running VM in the selection") | reason, not silence |
| Hotplug USB picker | list of devices + "Likely webcam" badge | device name + vendor:product + badge |
| Problem-report dialog | two-step flow; preview is `SelectableText` | step contents readable |

## Scripted pass (~15 min)

1. **Launch**: press `orca_key+H` twice for Orca tutorial if unfamiliar.
2. **Navigation**: `Ctrl+1..6` cycles Home/Machines/Create/Activity/
   Settings/Diagnostics. Orca must announce each landing section.
3. **Machines list**: Tab into the list, arrow over rows — each row
   announces name + state (live region fires on state change; start a VM
   to verify).
4. **Buttons**: Tab across the details pane actions — every control must
   speak a purpose, never "unlabeled button".
5. **Create wizard**: `Ctrl+N`, tab through the form — every field
   announces its label; invalid input announces the error text.
6. **Console**: open Console on a running VM — the frame announces
   "Live console"; the stopped state announces the offline message.
7. **F1**: shortcut dialog opens; `Esc` closes it.
8. **Accerciser cross-check** (optional): inspect the AT-SPI tree —
   roles (`push-button`, `text`, `list-item`) and names should match the
   table above.

## Known environment gaps

- WSLg is not a valid AT testbed: AT-SPI over WSL requires a Windows-side
  bridge. Run the pass on a real GNOME session (bare metal or VM).
- Flutter/Linux semantics are complete but AT events (live-region
  announcements) depend on `at-spi2-atk` being present in the session —
  standard on GNOME, verify with `accerciser` if announcements don't fire.

## Automated AT-SPI verification — DONE (2026-10-28, re-run 2026-11-01)

`tool/atspi_check.sh` runs the release binary inside a private
`dbus-run-session` with the real accessibility stack
(`at-spi-bus-launcher` + `at-spi2-registryd`) and walks the exposed
tree with `pyatspi` — the same client library Orca consumes.

Latest measured result (release build, Wayland session):

```
APP: quickgui | nodes: 55
  button                   8  (7 labelled)
  panel nav destinations   7  — "Inicio\nPestaña N de 7" … "Ajustes\nPestaña 7 de 7"
nav sections found: all 7 sections (es locale)
RESULT: PASS
```

Note: shell nav destinations appeared only after upgrading to
`go_router 18.0.2` — earlier releases had the shell chrome dropped
from the semantics tree by the route's `ModalBarrier`
(upstream flutter/flutter#135656, fixed in go_router 18.0.2).

## Scripted Orca pass — DONE (2026-11-01)

Real Orca 50.3 (Ubuntu 26.04, AT-SPI 2.60.4) ran against the release
binary inside the same private `dbus-run-session` harness, and
`tool/orca_drive.py` activated every nav destination through its AT-SPI
`Tap` action — the same semantic interface a real AT client uses.
Speech was captured with `orca --debug-file`:

```
SPEECH OUTPUT: 'Lector de pantalla activado.'
SPEECH OUTPUT: 'Inicio — Quickgui'
SPEECH OUTPUT: 'Máquinas — Quickgui'
SPEECH OUTPUT: 'Crear — Quickgui'
SPEECH OUTPUT: 'Automatización — Quickgui'
SPEECH OUTPUT: 'Actividad — Quickgui'
SPEECH OUTPUT: 'Diagnóstico — Quickgui'
```

Observed: every section switch updates the localized window title
(WCAG 2.4.2) and Orca announces it immediately — verified for 6 of 7
sections in this capture (the last `Tap` ran ~1 s before shutdown;
the mechanism is identical). Live-region announcements and form-error
speech still deserve a manual spot-check on a fully logged-in GNOME
session — synthetic key injection is unavailable inside the private
bus, so Tab-order traversal was exercised via AT-SPI actions rather
than physical keys.

What remains genuinely manual: physical keyboard traversal
(Tab/arrows) audible on the user's own session, braille output, and
AT event timing under a logged-in compositor.

## Re-run on the live GNOME session — 2026-11-19 (post-E14 build)

The private `dbus-run-session` harness in `tool/atspi_check.sh` was
fixed the same day: it no longer double-starts `at-spi2-registryd`
(`at-spi-bus-launcher --launch-immediately` already spawns it — the
second instance raced it for the bus name and left clients on an
empty registry, which is what hung the script) and it now kills the
session helpers + app explicitly under a `timeout` ceiling. Verified:
`bash tool/atspi_check.sh` → `RESULT: PASS`, exit 0, ~40 s.

On the **real session stack** (`at-spi-bus-launcher` +
`at-spi2-registryd --use-gnome-session`, running since session start),
Orca 50.x ran with `--debug-file` while the release build held real
WM focus (newest window on GNOME Wayland takes focus natively — no
synthetic input needed). `tool/orca_drive.py` then activated every nav
destination through its AT-SPI `Tap` action. Captured speech:

```
11:30:30  Speak 'Inicio — Quickgui'          (window appeared)
11:30:54  Speak 'Máquinas — Quickgui'
11:30:55  Speak 'Crear — Quickgui'
11:30:57  Speak 'Automatización — Quickgui'
11:30:58  Speak 'Actividad — Quickgui'
11:31:00  Speak 'Diagnóstico — Quickgui'
11:31:02  Speak 'Ajustes — Quickgui'
```

**All 7 section titles announced by real Orca speech** — the earlier
"needs real WM focus" gap is closed: AT-SPI `Tap` actions change the
window title (WCAG 2.4.2) and Orca announces it because the window
genuinely holds keyboard focus.

```bash
# pyatspi extracted without root: apt-get download python3-pyatspi
#   && dpkg -x python3-pyatspi_*.deb /tmp/pyatspi
./build/linux/x64/release/bundle/quickgui &   # takes WM focus
orca --debug-file=/tmp/orca.log &             # screen reader
AT_SPI_BUS_ADDRESS=unix:path=/run/user/$UID/at-spi/bus \
PYTHONPATH=/tmp/pyatspi/usr/lib/python3/dist-packages \
  python3 tool/orca_drive.py                  # 7/7 nav Tap actions
grep 'SPEECH: Speak' /tmp/orca.log            # speech evidence
```

## Physical keyboard Tab traversal — 2026-11-19 (live session)

Every synthetic injection path was tried and is blocked by GNOME
Wayland's input security model (verified, not assumed): XTEST/xdotool
swallowed by XWayland (0 events even inside `xev`), AT-SPI
`generateKeyboardEvent` is a no-op without a virtual-input protocol,
`/dev/uinput` is root-only, `xdg-desktop-portal` RemoteDesktop crashes
upstream (1.21.1 `session->token` assert), Mutter's RemoteDesktop
session objects never export their interfaces, and Mutter implements
no wlroots virtual-keyboard protocol. The only real keyboard source is
the physical keyboard — so the verification was run live:

`tool/live_traverse.py` registers an AT-SPI
`object:state-changed:focused` listener (harness proven against a
zenary control first — 5 events captured), then a human pressed Tab on
the focused release build while Orca 50.x ran.

Result — **PASS, 75 distinct focus stops** (153 raw events):

```
+209s  button: Actualizar
+229s  button: Crear una máquina
+229s  button: Importar una imagen de disco
+230s  panel: 0 / Máquinas
+230s  panel: 0 / En ejecución
+230s  panel: 0 / Advertencias
+230s  panel: 158.0 GB / Espacio libre en disco / ...
+230s  button: Diagnóstico
+231s  button: Crea tu primera máquina
+231s  button: Ver todo
+231s  panel: Automatización / Pestaña 4 de 7
+231s  panel: Inicio / Pestaña 1 de 7
+231s  panel: Máquinas / Pestaña 2 de 7
+231s  panel: Crear / Pestaña 3 de 7
+232s  panel: Actividad / Pestaña 5 de 7
+232s  panel: Diagnóstico / Pestaña 6 de 7
+232s  panel: Ajustes / Pestaña 7 de 7
   ... cycle repeats through content, then Shift+Tab reverses
   (+242s: Ajustes → Diagnóstico → Actividad → Crear → Máquinas
   → Inicio → Automatización — clean backward order)
```

Every stop carries a localized role+name — the same strings Orca
announces — and Tab wraps the whole window (content → nav rail →
content) while Shift+Tab walks it backwards. WCAG 2.1.1 Keyboard and
2.4.3 Focus Order are now verified on the live compositor, not just in
widget tests.

```bash
# Re-run (needs a human at the keyboard for ~30 s):
gtk-launch quickgui-test            # or run the release bundle
orca &                              # optional: captures speech too
PYTHONPATH=/tmp/pyatspi/usr/lib/python3/dist-packages \
  python3 tool/live_traverse.py 150  # press Tab ~12× while it listens
```

What remains genuinely manual: braille output (no braille device or
brltty display exists on this host — the AT-SPI semantic tree it would
consume is the same one verified above) and live-region spot-checks on
a running VM (needs a booted guest).

## Sign-off template

```
Date / session / Orca version:
App version / channel:
[ ] Sections announce on Ctrl+1..6
[ ] VM state changes announced (live region)
[ ] All buttons labelled
[ ] Form fields labelled + errors announced
[ ] Dialogs announce title; Esc closes
[ ] Console frame announces state
Findings:
```
