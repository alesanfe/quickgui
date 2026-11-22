#!/usr/bin/env python3
"""Real keyboard traversal audit for quickgui.

Sends real Tab key presses (xdotool/XTEST into the X11 client, or
AT-SPI generateKeyboardEvent) while an AT-SPI event listener records
every 'object:state-changed:focused' transition — the exact event
stream a screen reader turns into speech. Prints the focus chain.

Usage:
  PYTHONPATH=<pyatspi> python3 tool/tab_traverse.py [presses] [--via xdotool|atspi]
"""
import os
import subprocess
import sys
import threading
import time

import pyatspi  # noqa: E402

args = [a for a in sys.argv[1:] if not a.startswith("--")]
VIA = "auto"
if "--via" in sys.argv:
    VIA = sys.argv[sys.argv.index("--via") + 1]
PRESS = int(args[0]) if args else 14

XDO_ENV = dict(os.environ)
if "LD_LIBRARY_PATH" not in XDO_ENV:
    XDO_ENV["LD_LIBRARY_PATH"] = "/tmp/xdosys/usr/lib/x86_64-linux-gnu"

FOCUS_EVENTS = []
FOCUS_LOCK = threading.Lock()


def xdotool(*cmd):
    return subprocess.run(
        ["xdotool", *cmd], env=XDO_ENV,
        capture_output=True, text=True, timeout=10)


def activate_window():
    wins = xdotool("search", "--name", "Quickgui").stdout.split()
    for w in wins:
        geo = xdotool("getwindowgeometry", w).stdout
        if "x10" not in geo.split("Geometry:")[-1]:
            xdotool("windowactivate", "--sync", w)
            xdotool("windowfocus", w)
            return w
    return None


def send_tab(via):
    if via == "xdotool":
        return xdotool("key", "Tab").returncode == 0
    pyatspi.Registry.generateKeyboardEvent(
        0, "Tab", pyatspi.KEY_PRESSRELEASE)
    return True


def describe(node):
    try:
        role = node.getRoleName()
    except Exception:
        role = "?"
    try:
        name = (node.name or "").replace("\n", " / ")[:80]
    except Exception:
        name = ""
    return f"{role}: {name}" if name else role


def on_event(event):
    try:
        t = str(event.type)
        if "focused" not in t:
            return
        src = event.source
        # detail1: 1 = state added (gained), 0 = removed (lost)
        gain = getattr(event, "detail1", None)
        with FOCUS_LOCK:
            FOCUS_EVENTS.append((t, gain, describe(src)))
    except Exception:
        pass


def drain():
    with FOCUS_LOCK:
        out, FOCUS_EVENTS[:] = list(FOCUS_EVENTS), []
    return out


def find_app():
    desktop = pyatspi.Registry.getDesktop(0)
    for i in range(desktop.childCount):
        a = desktop.getChildAtIndex(i)
        if a is not None and "quickgui" in (a.name or "").lower():
            return a
    return None


def walk(node, depth, out):
    if depth > 16 or node is None:
        return
    out.append(node)
    try:
        n = node.childCount
    except Exception:
        n = 0
    for i in range(min(n, 60)):
        try:
            walk(node.getChildAtIndex(i), depth + 1, out)
        except Exception:
            pass


def focused_nodes(app):
    nodes = []
    walk(app, 0, nodes)
    out = []
    for n in nodes:
        try:
            if n.getState().contains(pyatspi.STATE_FOCUSED):
                out.append(describe(n))
        except Exception:
            pass
    return out


def main():
    app = None
    for _ in range(60):
        app = find_app()
        if app is not None:
            break
        time.sleep(0.5)
    if app is None:
        print("FAIL: quickgui not on AT-SPI bus")
        sys.exit(1)

    pyatspi.Registry.registerEventListener(
        on_event, "object:state-changed:focused")
    threading.Thread(target=pyatspi.Registry.start, daemon=True).start()
    time.sleep(0.5)

    via = VIA
    if via == "auto":
        via = "xdotool" if activate_window() else "atspi"
    elif via == "xdotool" and not activate_window():
        print("FAIL: no Quickgui X11 window for xdotool")
        sys.exit(1)
    time.sleep(1.0)

    print(f"via={via}")
    print("tree focus:", focused_nodes(app) or ["<none>"])
    drain()

    gained = []
    for i in range(PRESS):
        if not send_tab(via):
            print(f"Tab {i + 1}: injection failed")
            break
        time.sleep(0.8)
        evs = drain()
        for t, gain, desc in evs:
            mark = "+" if gain == 1 else ("-" if gain == 0 else "?")
            print(f"Tab {i + 1:>2} {mark} {t}: {desc}")
            if gain == 1:
                gained.append(desc)

    print("\nfocus gains (%d):" % len(gained))
    for s in gained:
        print("  +", s)
    if not gained:
        print("FAIL: no focus-gain events — keys did not traverse the app")
        sys.exit(2)


if __name__ == "__main__":
    main()
