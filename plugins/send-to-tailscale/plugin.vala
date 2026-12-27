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

    public override void context_menu (Files.PluginMenu menu, List<Files.File> gof_files) {
        if (gof_files == null || gof_files.length () == 0) {
            return;
        }

        var devices = online_devices ();
        if (devices == null) {
            return;
        }

        var section = new GLib.Menu ();

        // A single folder can be shared with the tailnet (Tailscale Serve); the sign-off for making it public lives in Settings
        if (gof_files.length () == 1 && gof_files.data.is_directory && gof_files.data.location.get_path () != null) {
            var folder = gof_files.data.location.get_path ();
            section.append (_("Share Over Tailscale"), menu.add_action (share_action (folder)));
            menu.menu.append_section (null, section);
            return;
        }

        string[] paths = get_paths (gof_files);
        if (paths.length == 0) {
            return;
        }

        var submenu = new GLib.Menu ();
        var send_name = menu.add_action (send_action (paths));
        foreach (var device in devices) {
            var item = new GLib.MenuItem (device.label.replace ("_", "__"), null);
            item.set_action_and_target_value (send_name, new Variant.string (device.address));
            submenu.append_item (item);
        }

        if (devices.length == 0) {
            /* Insensitive, as no such action exists */
            submenu.append (_("No Devices Online"), "plugins.tailscale-no-devices");
        }

        section.append_submenu (_("Send to Device…"), submenu);
        menu.menu.append_section (null, section);
    }

    /* Made in methods of their own, so that the actions hold what they act on and not the menu that has them */
    private SimpleAction share_action (string folder) {
        var action = new SimpleAction ("tailscale-share", null);
        action.activate.connect (() => share_folder (folder));
        return action;
    }

    private SimpleAction send_action (string[] paths) {
        var action = new SimpleAction ("tailscale-send", VariantType.STRING);
        /* A copy: the closure does not keep the array passed in, which is gone once the menu is built */
        string[] chosen = paths;
        action.activate.connect ((address) => send (address.get_string (), chosen));
        return action;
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
