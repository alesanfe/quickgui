#!/usr/bin/env python3
"""Real keyboard injection into the GNOME Wayland session via the
xdg-desktop-portal RemoteDesktop interface — the same path
GNOME Remote Desktop / Sunshine / RustDesk use. One-time consent
dialog on first Start().

Subcommands:
  session          create+select+start a keyboard session, print handle
  key <kc> <state>  NotifyKeyboardKeycode (state 1=press 0=release)
  keysym <sym> <state> [mods]  NotifyKeyboardKeysym
  tab [n]          press+release Tab n times (evdev kc 15)
"""
import sys
import time

import dbus

BUS = "org.freedesktop.portal.Desktop"
PATH = "/org/freedesktop/portal/desktop"
IFACE = "org.freedesktop.portal.RemoteDesktop"
SESSION_PATH = "/org/freedesktop/portal/session"


def portal():
    bus = dbus.SessionBus()
    return bus, bus.get_object(BUS, PATH)


def wait_response(bus, request_path, timeout=120):
    """Wait for org.freedesktop.portal.Request::Response on request_path."""
    got = []

    def cb(*args, **kwargs):
        got.append(args)

    bus.add_signal_receiver(
        cb, signal_name="Response",
        dbus_interface="org.freedesktop.portal.Request",
        path=request_path)
    deadline = time.time() + timeout
    while not got and time.time() < deadline:
        bus.read_write(timeout=0.5)
    return got[0] if got else None


def create_session():
    bus, obj = portal()
    path = obj.CreateSession(
        dbus.Dictionary({}, signature="sv"),
        dbus_interface=IFACE)
    handle = str(path)
    print("session:", handle)
    return bus, handle


def select_devices(bus, handle):
    session_obj = bus.get_object(BUS, SESSION_PATH + handle.replace("/", "."))
    # Session objects live under /org/freedesktop/portal/session/<id>
    sid = handle.rsplit("/", 1)[-1]
    session_obj = bus.get_object(
        BUS, f"/org/freedesktop/portal/session/{sid}")
    req = session_obj.SelectDevices(
        handle,
        dbus.Dictionary(
            {"types": dbus.Array(["keyboard"], signature="s"),
             "persist_mode": dbus.UInt32(0),
             "restore_token": ""},
            signature="sv"),
        dbus_interface=IFACE)
    resp = wait_response(bus, str(req))
    print("select:", resp[1] if resp else "TIMEOUT")
    return resp is not None and resp[0] == 0


def start(bus, handle):
    sid = handle.rsplit("/", 1)[-1]
    session_obj = bus.get_object(
        BUS, f"/org/freedesktop/portal/session/{sid}")
    req = session_obj.Start(
        handle, "", dbus.Dictionary({}, signature="sv"),
        dbus_interface=IFACE)
    resp = wait_response(bus, str(req))
    print("start:", resp)
    return resp is not None and resp[0] == 0


def notify_keycode(bus, handle, keycode, state, modifiers=0):
    sid = handle.rsplit("/", 1)[-1]
    session_obj = bus.get_object(
        BUS, f"/org/freedesktop/portal/session/{sid}")
    session_obj.NotifyKeyboardKeycode(
        handle,
        dbus.Dictionary({"mods": dbus.UInt32(modifiers)}, signature="sv"),
        dbus.UInt32(keycode), dbus.UInt32(state),
        dbus_interface=IFACE)


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "session"
    bus, obj = portal()

    if cmd == "session":
        # Full handshake; keep the bus alive briefly so the session
        # stays usable by sibling invocations? Sessions persist while
        # the app lives — print the handle for later calls.
        path = obj.CreateSession(
            dbus.Dictionary({}, signature="sv"), dbus_interface=IFACE)
        handle = str(path)
        print("SESSION_HANDLE=" + handle)
        sid = handle.rsplit("/", 1)[-1]
        session_obj = bus.get_object(
            BUS, f"/org/freedesktop/portal/session/{sid}")
        req = session_obj.SelectDevices(
            handle,
            dbus.Dictionary(
                {"types": dbus.Array(["keyboard"], signature="s"),
                 "persist_mode": dbus.UInt32(0)},
                signature="sv"),
            dbus_interface=IFACE)
        resp = wait_response(bus, str(req))
        print("select:", resp)
        req = session_obj.Start(
            handle, "", dbus.Dictionary({}, signature="sv"),
            dbus_interface=IFACE)
        resp = wait_response(bus, str(req))
        print("start:", resp)
        if resp and resp[0] == 0:
            print("READY")
        return

    # Commands needing an active session: read handle from env/file.
    handle = open("/tmp/portal_session").read().strip()
    sid = handle.rsplit("/", 1)[-1]
    session_obj = bus.get_object(
        BUS, f"/org/freedesktop/portal/session/{sid}")

    if cmd == "key":
        notify_keycode(bus, handle, int(sys.argv[2]), int(sys.argv[3]))
    elif cmd == "keysym":
        mods = int(sys.argv[4]) if len(sys.argv) > 4 else 0
        session_obj.NotifyKeyboardKeysym(
            handle,
            dbus.Dictionary({"mods": dbus.UInt32(mods)}, signature="sv"),
            dbus.String(sys.argv[2]), dbus.UInt32(int(sys.argv[3])),
            dbus_interface=IFACE)
    elif cmd == "tab":
        n = int(sys.argv[2]) if len(sys.argv) > 2 else 1
        for _ in range(n):
            notify_keycode(bus, handle, 15, 1)
            time.sleep(0.05)
            notify_keycode(bus, handle, 15, 0)
            time.sleep(0.25)


if __name__ == "__main__":
    main()
