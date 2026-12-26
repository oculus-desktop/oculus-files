/* NetworkListBox.vala
 *
 * Copyright 2020 elementary LLC. <https://elementary.io>
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston,
 * MA 02110-1301, USA.
 *
 * Authors : Jeremy Wootten <jeremywootten@gmail.com>
 */

public class Sidebar.NetworkCategory : Sidebar.Category {
    /* Devices on the tailnet, from the oculus-tailscale session service (never started from here). */
    private DBusProxy? tailscale = null;

    public NetworkCategory (SidebarWindow sidebar) {
        base (sidebar, _("Network"), _("Devices and places available via a network"));
        visible = !Files.is_admin ();

        var volume_monitor = VolumeMonitor.@get ();
        volume_monitor.mount_added.connect (on_mount_added);
        volume_monitor.mount_removed.connect (on_mount_removed);

        connect_tailscale.begin ();
    }

    private async void connect_tailscale () {
        try {
            tailscale = yield new DBusProxy.for_bus (
                BusType.SESSION, DBusProxyFlags.DO_NOT_AUTO_START, null,
                "com.oculusdesktop.tailscale", "/com/oculusdesktop/Tailscale1", "com.oculusdesktop.Tailscale1", null
            );
            tailscale.g_properties_changed.connect (on_tailscale_changed);
            tailscale.notify["g-name-owner"].connect (on_tailscale_changed);
            on_tailscale_changed ();
        } catch (Error e) {
            debug ("Tailscale is not available: %s", e.message);
        }
    }

    private void on_tailscale_changed () {
        if (sidebar != null) {
            refresh ();
            sidebar.select_current ();
        }
    }

    private void add_tailnet_peers () {
        if (tailscale == null) {
            return;
        }

        var state = tailscale.get_cached_property ("State");
        var peers = tailscale.get_cached_property ("Peers");
        if (state == null || peers == null || state.get_string () != "Running") {
            return;
        }

        try {
            var parser = new Json.Parser ();
            parser.load_from_data (peers.get_string ());
            foreach (var element in parser.get_root ().get_array ().get_elements ()) {
                var peer = element.get_object ();
                if (!peer.get_boolean_member ("online") || peer.get_string_member ("ip") == "") {
                    continue;
                }

                var name = peer.get_string_member ("name");
                var item = add_place (
                    _("%s (Tailscale)").printf (name),
                    "sftp://%s/".printf (peer.get_string_member ("ip")),
                    new ThemedIcon ("com.oculusdesktop.tailscale"),
                    null
                );
                item.permanent = true;
                item.tooltip = Markup.escape_text (_("Browse the files of %s over Tailscale SSH").printf (name));
            }
        } catch (Error e) {
            warning ("Could not read the Tailscale devices: %s", e.message);
        }
    }

    /* The place for uri, adding it if there is none yet */
    private MountItem add_place (string label, string uri, Icon? gicon, Mount? mount) {
        var existing = find_uri (uri);
        if (existing != null) {
            return (MountItem) existing;
        }

        var shown = label;
        var key = ""; // Places without a mount keep the order they were added in
        if (mount != null) {
            string scheme, hostname;
            try {
                var connectable = NetworkAddress.parse_uri (uri, 0);
                scheme = connectable.scheme;
                hostname = connectable.hostname;
            } catch (Error e) {
                scheme = Uri.parse_scheme (uri) ?? "";
                hostname = "";
            }

            if (scheme != "") {
                shown = _("%s (%s)").printf (label, scheme);
            }

            key = hostname + scheme + label;
        }

        var item = new MountItem (this, shown, uri, gicon, mount != null ? mount.get_name () : null, null, mount);
        item.sort_key = key;
        add (item);
        if (mount != null) {
            item.update_free_space ();
        }

        return item;
    }

    public uint32 add_plugin_item (Files.SidebarPluginItem plugin_item) {
        var item = add_place (plugin_item.name, plugin_item.uri ?? "", plugin_item.icon, plugin_item.mount);
        item.update_plugin_data (plugin_item);
        return item.id;
    }

    public MountItem? find_id (uint32 id) {
        foreach (var item in items ()) {
            if (item.id == id) {
                return (MountItem) item;
            }
        }

        return null;
    }

    private void on_mount_added (Mount mount) {
        // Network operations fail for administrators, whose window hides this section
        if (sidebar == null || mount.is_shadowed () || Files.is_admin ()) {
            return;
        }

        var scheme = Uri.parse_scheme (mount.get_root ().get_uri ());

        /* Some non-native schemes are still local e.g. mtp, ptp, gphoto2.  These are shown under Storage */
        if (scheme != null && "smb ftp sftp afp dav davs".contains (scheme)) {
            add_place (mount.get_name (), mount.get_default_location ().get_uri (), mount.get_icon (), mount);
        }
    }

    private void on_mount_removed (Mount removed) {
        foreach (var item in items ()) {
            if (((MountItem) item).mount == removed && !item.permanent) {
                sidebar.forget_items ();
                remove (item);
            }
        }
    }

    public override void refresh () {
        remove_all ();

        if (Files.is_admin ()) { //Network operations fail for administrators
            return;
        }

        var entire = add_place (_("Entire Network"), Files.NETWORK_URI, new ThemedIcon (Files.ICON_NETWORK), null);
        entire.permanent = true;
        entire.tooltip = Granite.markup_accel_tooltip ({"<Alt>N"}, _("Browse the contents of the network"));

        foreach (unowned Mount mount in VolumeMonitor.@get ().get_mounts ()) {
            on_mount_added (mount);
        }

        add_tailnet_peers ();
    }
}
