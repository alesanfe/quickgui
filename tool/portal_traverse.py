#!/usr/bin/env python3
"""End-to-end real keyboard traversal test on GNOME Wayland.

Creates an xdg-desktop-portal RemoteDesktop session (one-time consent
dialog), injects real Tab key presses through NotifyKeyboardKeycode —
the same evdev-level input path a physical keyboard takes — while an
AT-SPI listener records every 'object:state-changed:focused' event.
Prints the focus chain a screen reader would announce.

Usage: PYTHONPATH=<pyatspi> python3 tool/portal_traverse.py [presses]
"""
import sys
import threading
import time

import dbus
import pyatspi  # noqa: E402

BUS = "org.freedesktop.portal.Desktop"
PATH = "/org/freedesktop/portal/desktop"
IFACE = "org.freedesktop.portal.RemoteDesktop"
REQ_IFACE = "org.freedesktop.portal.Request"

PRESS = int(sys.argv[1]) if len(sys.argv) > 1 else 14
EVDEV_TAB = 15

FOCUS_EVENTS = []
LOCK = threading.Lock()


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
            FOCUS_EVENTS.append(
                (str(event.type), getattr(event, "detail1", None),
                 describe(event.source)))
    except Exception:
        pass


def drain():
    with LOCK:
        out, FOCUS_EVENTS[:] = list(FOCUS_EVENTS), []
    return out


def wait_response(bus, request_path, timeout=180):
    got = []

    def cb(*args, **kwargs):
        got.append(args)

    bus.add_signal_receiver(
        cb, signal_name="Response", dbus_interface=REQ_IFACE,
        path=request_path)
    deadline = time.time() + timeout
    while not got and time.time() < deadline:
        bus.read_write(timeout=0.5)
    return got[0] if got else None


def session_obj(bus, handle):
    sid = handle.rsplit("/", 1)[-1]
    return bus.get_object(BUS, f"/org/freedesktop/portal/session/{sid}")


def find_app():
    desktop = pyatspi.Registry.getDesktop(0)
    for i in range(desktop.childCount):
        a = desktop.getChildAtIndex(i)
        if a is not None and "quickgui" in (a.name or "").lower():
            return a
    return None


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

    bus = dbus.SessionBus()
    portal = bus.get_object(BUS, PATH)

    path = portal.CreateSession(
        dbus.Dictionary({"handle_token": "qg1"}, signature="sv"),
        dbus_interface=IFACE)
    handle = str(path)
    print("session:", handle)

    sobj = session_obj(bus, handle)
    req = sobj.SelectDevices(
        handle,
        dbus.Dictionary(
            {"types": dbus.Array(["keyboard"], signature="s"),
             "persist_mode": dbus.UInt32(0),
             "handle_token": "qg2"},
            signature="sv"),
        dbus_interface=IFACE)
    resp = wait_response(bus, str(req))
    print("select_devices:", resp)
    if not resp or resp[0] != 0:
        print("FAIL: device selection denied")
        sys.exit(2)

    req = sobj.Start(
        handle, "",
        dbus.Dictionary({"handle_token": "qg3"}, signature="sv"),
        dbus_interface=IFACE)
    resp = wait_response(bus, str(req))
    print("start:", resp)
    if not resp or resp[0] != 0:
        print("FAIL: session start denied")
        sys.exit(2)
    print("portal session ACTIVE — consent granted")

    pyatspi.Registry.registerEventListener(
        on_event, "object:state-changed:focused")
    threading.Thread(target=pyatspi.Registry.start, daemon=True).start()
    time.sleep(0.5)
    drain()

    gained = []
    for i in range(PRESS):
        sobj.NotifyKeyboardKeycode(
            handle,
            dbus.Dictionary({"mods": dbus.UInt32(0)}, signature="sv"),
            dbus.UInt32(EVDEV_TAB), dbus.UInt32(1),
            dbus_interface=IFACE)
        time.sleep(0.06)
        sobj.NotifyKeyboardKeycode(
            handle,
            dbus.Dictionary({"mods": dbus.UInt32(0)}, signature="sv"),
            dbus.UInt32(EVDEV_TAB), dbus.UInt32(0),
            dbus_interface=IFACE)
        time.sleep(0.7)
        for t, gain, desc in drain():
            mark = "+" if gain == 1 else ("-" if gain == 0 else "?")
            print(f"Tab {i + 1:>2} {mark} {desc}")
            if gain == 1:
                gained.append(desc)

    print("\nfocus gains (%d):" % len(gained))
    for s in gained:
        print("  +", s)
    if not gained:
        print("FAIL: no focus transitions — injection did not traverse")
        sys.exit(3)


if __name__ == "__main__":
    main()
