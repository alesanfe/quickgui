#!/usr/bin/env python3
"""Tab traversal via XTEST (xdotool) against the X11 quickgui window,
recording AT-SPI object:state-changed:focused events.

Usage: PYTHONPATH=<pyatspi> LD_LIBRARY_PATH=<libxdo> DISPLAY=:0 \
       python3 tool/x11_traverse.py [presses]
"""
import os
import subprocess
import sys
import threading
import time

import pyatspi

XDOTOOL = os.environ.get("XDOTOOL", "xdotool")
WIN = None
PRESS = int(sys.argv[1]) if len(sys.argv) > 1 else 14

FOCUS = []
LOCK = threading.Lock()


def xdotool(*args):
    env = dict(os.environ)
    env["LD_LIBRARY_PATH"] = "/tmp/libxdo/usr/lib/x86_64-linux-gnu"
    return subprocess.run([XDOTOOL, *args], env=env,
                          capture_output=True, text=True, timeout=10)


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
        if "focused" not in str(event.type):
            return
        with LOCK:
            FOCUS.append((getattr(event, "detail1", None),
                          describe(event.source)))
    except Exception:
        pass


def drain():
    with LOCK:
        out, FOCUS[:] = list(FOCUS), []
    return out


def find_win():
    out = xdotool("search", "--name", "uickgui").stdout.split()
    return out[-1] if out else None


def main():
    global WIN
    WIN = find_win()
    if not WIN:
        print("FAIL: no quickgui X11 window")
        sys.exit(1)
    print("window:", WIN)

    # Activate + give it real X input focus.
    xdotool("windowactivate", "--sync", WIN)
    xdotool("windowfocus", WIN)
    time.sleep(1.0)

    pyatspi.Registry.registerEventListener(
        on_event, "object:state-changed:focused")
    threading.Thread(target=pyatspi.Registry.start, daemon=True).start()
    time.sleep(0.5)
    drain()

    gained = []
    for i in range(PRESS):
        xdotool("key", "--window", WIN, "Tab")
        time.sleep(0.7)
        for gain, desc in drain():
            mark = "+" if gain == 1 else ("-" if gain == 0 else "?")
            print(f"Tab {i + 1:>2} {mark} {desc}")
            if gain == 1:
                gained.append(desc)

    print("\nfocus gains (%d):" % len(gained))
    for s in gained:
        print("  +", s)
    if not gained:
        print("FAIL: no focus transitions")
        sys.exit(3)


if __name__ == "__main__":
    main()
