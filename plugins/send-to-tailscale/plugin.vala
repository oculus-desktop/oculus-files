/*
* Copyright 2026 Oculus Desktop
*
* This program is free software; you can redistribute it and/or
* modify it under the terms of the GNU General Public
* License as published by the Free Software Foundation; either
* version 3 of the License, or (at your option) any later version.
*
* This program is distributed in the hope that it will be useful,
* but WITHOUT ANY WARRANTY; without even the implied warranty of
* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
* General Public License for more details.
*/

/* "Send to" a device on your tailnet, through the oculus-tailscale session service (Taildrop). */
public class Files.Plugins.SendToTailscale : Files.Plugins.Base {
    private const string BUS_NAME = "com.oculusdesktop.tailscale";
    private const string OBJECT_PATH = "/com/oculusdesktop/Tailscale1";
    private const string INTERFACE = "com.oculusdesktop.Tailscale1";

    private DBusConnection? bus = null;

    public override void context_menu (Gtk.Widget widget, List<Files.File> gof_files) {
        if (gof_files == null || gof_files.length () == 0) {
            return;
        }

        var devices = online_devices ();
        if (devices == null) {
            return;
        }

        var menu = (Gtk.Menu) widget;

        // A single folder can be shared with the tailnet (Tailscale Serve); the sign-off for making it public lives in Settings
        if (gof_files.length () == 1 && gof_files.data.is_directory && gof_files.data.location.get_path () != null) {
            var folder = gof_files.data.location.get_path ();
            var separator = new Gtk.SeparatorMenuItem ();
            var share_item = new Gtk.MenuItem.with_label (_("Share Over Tailscale"));
            share_item.activate.connect (() => share_folder (folder));
            menu.append (separator);
            menu.append (share_item);
            menu.show_all ();
            plugins.menuitem_references.add (separator);
            plugins.menuitem_references.add (share_item);
            return;
        }

        string[] paths = get_paths (gof_files);
        if (paths.length == 0) {
            return;
        }

        var submenu = new Gtk.Menu ();
        foreach (var device in devices) {
            var item = new Gtk.MenuItem.with_label (device.label);
            var address = device.address;
            item.activate.connect (() => send (address, paths));
            submenu.append (item);
        }

        if (devices.length == 0) {
            var none = new Gtk.MenuItem.with_label (_("No Devices Online")) {
                sensitive = false
            };
            submenu.append (none);
        }

        var separator = new Gtk.SeparatorMenuItem ();
        var send_item = new Gtk.MenuItem.with_label (_("Send to Device…")) {
            submenu = submenu
        };

        menu.append (separator);
        menu.append (send_item);
        menu.show_all ();

        plugins.menuitem_references.add (separator);
        plugins.menuitem_references.add (send_item);
    }

    private class Device {
        public string label;
        public string address;

        public Device (string label, string address) {
            this.label = label;
            this.address = address;
        }
    }

    /* The online devices of the tailnet, or null when Tailscale is off, signed out or the service is not running. */
    private Device[]? online_devices () {
        try {
            if (bus == null) {
                bus = Bus.get_sync (BusType.SESSION);
            }

            // NO_AUTO_START: right-clicking a file must never wait for, or launch, the service.
            if (get_property_string ("State") != "Running") {
                return null;
            }

            var parser = new Json.Parser ();
            parser.load_from_data (get_property_string ("Peers"));

            Device[] devices = {};
            foreach (var element in parser.get_root ().get_array ().get_elements ()) {
                var peer = element.get_object ();
                if (peer.get_boolean_member ("online") && peer.get_string_member ("ip") != "") {
                    devices += new Device (peer.get_string_member ("name"), peer.get_string_member ("ip"));
                }
            }
            return devices;
        } catch (Error e) {
            debug ("Tailscale is not available: %s", e.message);
            return null;
        }
    }

    private string get_property_string (string name) throws Error {
        var reply = bus.call_sync (
            BUS_NAME, OBJECT_PATH, "org.freedesktop.DBus.Properties", "Get",
            new Variant ("(ss)", INTERFACE, name), new VariantType ("(v)"),
            DBusCallFlags.NO_AUTO_START, 300, null
        );
        Variant boxed;
        reply.get ("(v)", out boxed);
        return boxed.get_string ();
    }

    private void send (string address, string[] paths) {
        bus.call.begin (
            BUS_NAME, OBJECT_PATH, INTERFACE, "SendFiles",
            new Variant ("(s^as)", address, paths), null,
            DBusCallFlags.NONE, -1, null,
            (obj, res) => {
                try {
                    bus.call.end (res);
                } catch (Error e) {
                    // The service shows its own notification for a failed transfer
                    warning ("Could not send files over Tailscale: %s", e.message);
                }
            }
        );
    }

    private void share_folder (string path) {
        bus.call.begin (
            BUS_NAME, OBJECT_PATH, INTERFACE, "ShareFolder",
            new Variant ("(sb)", path, false), null,
            DBusCallFlags.NONE, -1, null,
            (obj, res) => {
                try {
                    bus.call.end (res);
                } catch (Error e) {
                    warning ("Could not share the folder over Tailscale: %s", e.message);
                }
            }
        );
    }

    private static string[] get_paths (List<Files.File> files) {
        string[] paths = {};

        foreach (unowned Files.File file in files) {
            if (file.location == null || file.is_directory || !file.is_readable ()) {
                continue;
            }

            GLib.File location = file.location;
            if (location.get_uri_scheme () == "recent") {
                location = GLib.File.new_for_uri (file.get_display_target_uri ());
            }

            var path = location.get_path ();
            if (path != null) {
                paths += path;
            }
        }

        return paths;
    }
}

public Files.Plugins.Base module_init () {
    return new Files.Plugins.SendToTailscale ();
}
