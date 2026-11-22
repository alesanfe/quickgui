#!/usr/bin/env python3
"""Live keyboard-traversal verification for Quickgui on GNOME Wayland.

All synthetic injection paths are blocked by design on this session
(XTEST swallowed by XWayland, uinput root-only, xdg-desktop-portal
RemoteDesktop crashes upstream, Mutter exposes no session interfaces).
The only real keyboard source is the physical keyboard — this harness
records AT-SPI object:state-changed:focused events while a human
presses Tab, then asserts the focus chain moved through real controls.

Usage: PYTHONPATH=<pyatspi> python3 tool/live_traverse.py [seconds]
"""
import sys
import threading
import time

import pyatspi

DURATION = int(sys.argv[1]) if len(sys.argv) > 1 else 90

FOCUS = []
LOCK = threading.Lock()
STOP = False


def describe(node):
    try:
        role = node.getRoleName()
    except Exception:
        role = "?"
    try:
        name = (node.name or "").replace("\n", " / ")[:90]
    except Exception:
        name = ""
    return f"{role}: {name}" if name else role


def on_event(event):
    try:
        if "focused" not in str(event.type):
            return
        with LOCK:
            FOCUS.append((time.time(), getattr(event, "detail1", None),
                          describe(event.source)))
    except Exception:
        pass


def find_app():
    desktop = pyatspi.Registry.getDesktop(0)
    for i in range(desktop.childCount):
        a = desktop.getChildAtIndex(i)
        if a is not None and "quickgui" in (a.name or "").lower():
            return a
    return None


def main():
    global STOP
    app = None
    for _ in range(40):
        app = find_app()
        if app is not None:
            break
        time.sleep(0.5)
    if app is None:
        print("FAIL: quickgui not on AT-SPI bus")
        sys.exit(1)
    print(f"app: {app.name} — listening {DURATION}s for focus events")
    print(">>> FOCUS THE QUICKGUI WINDOW, THEN PRESS TAB ~12 TIMES <<<")
    print(">>> (Shift+Tab to go backwards; Enter/Esc when done) <<<")

    pyatspi.Registry.registerEventListener(
        on_event, "object:state-changed:focused")
    listener = threading.Thread(target=pyatspi.Registry.start, daemon=True)
    listener.start()

    start = time.time()
    time.sleep(DURATION)
    _report(start)


def _report(start):
    with LOCK:
        events = list(FOCUS)

    print(f"\nraw focus events: {len(events)}")
    gained = []
    for ts, gain, desc in events:
        if gain == 1:
            gained.append((ts - start, desc))
            print(f"  +{ts - start:6.1f}s {desc}")
    # Dedup consecutive identical gains (AT-SPI can double-report).
    chain = []
    for _, d in gained:
        if not chain or chain[-1] != d:
            chain.append(d)

    print(f"\nfocus chain ({len(chain)} distinct stops):")
    for i, d in enumerate(chain, 1):
        print(f"  {i:>2}. {d}")

    ok = len(chain) >= 4
    print("\nRESULT:", "PASS" if ok else "FAIL",
          f"({len(chain)} stops)")
    sys.exit(0 if ok else 3)


if __name__ == "__main__":
    main()
