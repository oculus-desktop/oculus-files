#!/usr/bin/env python3
"""Gives the headless mutter of tests/run.sh a keyboard, without which no window has the focus and nothing may be put on
the clipboard. Creates the file named on the command line once it is there, and stays until killed."""
import sys

from gi.repository import Gio, GLib

NAME = "org.gnome.Mutter.RemoteDesktop"
PATH = "/org/gnome/Mutter/RemoteDesktop"

bus = Gio.bus_get_sync(Gio.BusType.SESSION)


def call(path, iface, method, args=None):
    return bus.call_sync(NAME, path, iface, method, args, None, Gio.DBusCallFlags.NONE, 10000, None)


for attempt in range(60):
    try:
        session = call(PATH, NAME, "CreateSession")[0]
        break
    except GLib.Error:
        if attempt == 59:
            raise
        GLib.usleep(250000)

call(session, NAME + ".Session", "Start")
# The keyboard appears with its first key: Shift, which does nothing by itself
for pressed in (True, False):
    call(session, NAME + ".Session", "NotifyKeyboardKeysym", GLib.Variant("(ub)", (0xffe1, pressed)))

open(sys.argv[1], "w").close()
GLib.MainLoop().run()
