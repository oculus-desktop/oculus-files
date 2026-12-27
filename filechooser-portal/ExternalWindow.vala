/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * SPDX-FileCopyrightText: 2021 elementary LLC <https://elementary.io>
 *                         2026 Oculus Desktop
 *
 * Authored by: David Hewitt <davidmhewitt@gmail.com>
 */

/* The window of another app that a dialog belongs to, given to the portal as "x11:XID" or "wayland:HANDLE" */
public class ExternalWindow : GLib.Object {
    private const string X11_PREFIX = "x11:";
    private const string WAYLAND_PREFIX = "wayland:";

    public string handle { get; construct; }

    private ExternalWindow (string handle) {
        Object (handle: handle);
    }

    public static ExternalWindow? from_handle (string handle) {
        if (!handle.has_prefix (X11_PREFIX) && !handle.has_prefix (WAYLAND_PREFIX)) {
            warning ("Unhandled parent window type %s", handle);
            return null;
        }

        return new ExternalWindow (handle);
    }

    /* The child must be on screen already */
    public void set_parent_of (Gdk.Surface child) {
        var wayland = child as Gdk.Wayland.Toplevel;
        if (wayland != null && handle.has_prefix (WAYLAND_PREFIX)) {
            if (!wayland.set_transient_for_exported (handle.substring (WAYLAND_PREFIX.length))) {
                warning ("Failed to set portal window transient for external parent");
            }

            return;
        }

        var x11 = child as Gdk.X11.Surface;
        uint64 xid = 0;
        if (x11 != null && handle.has_prefix (X11_PREFIX) &&
            uint64.try_parse (handle.substring (X11_PREFIX.length), out xid, null, 16)) {

            unowned var display = ((Gdk.X11.Display) child.display).get_xdisplay ();
            display.set_transient_for_hint (x11.get_xid (), (X.Window) xid);
            return;
        }

        warning ("Cannot make the dialog belong to window %s", handle);
    }
}
