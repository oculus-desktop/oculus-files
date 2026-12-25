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

public class Sidebar.NetworkListBox : Gtk.Box, Sidebar.SidebarListInterface {
    public Files.SidebarInterface sidebar { get; set construct; }
    public Gtk.ListBox list_box { get; set construct; }

    public NetworkListBox (Files.SidebarInterface sidebar) {
        Object (sidebar: sidebar);
    }

    construct {
        list_box = new Gtk.ListBox () {
            hexpand = true,
            selection_mode = Gtk.SelectionMode.SINGLE
        };

        add (list_box);

        var volume_monitor = VolumeMonitor.@get ();
        volume_monitor.mount_added.connect (bookmark_mount_if_not_shadowed);

        list_box.row_activated.connect ((row) => {
            if (row is BookmarkRow) {
                ((BookmarkRow) row).activated ();
            }
        });

        list_box.row_selected.connect (list_box.select_row);

        list_box.set_sort_func (network_sort_func);

        connect_tailscale ();
    }

    /* Devices on the tailnet, from the oculus-tailscale session service (never started from here). */
    private DBusProxy? tailscale = null;

    private void connect_tailscale () {
        DBusProxy.create_for_bus.begin (
            BusType.SESSION, DBusProxyFlags.DO_NOT_AUTO_START, null,
            "com.oculusdesktop.tailscale", "/com/oculusdesktop/Tailscale1", "com.oculusdesktop.Tailscale1", null,
            (obj, res) => {
                try {
                    tailscale = DBusProxy.create_for_bus.end (res);
                    tailscale.g_properties_changed.connect (() => refresh ());
                    tailscale.notify["g-name-owner"].connect (() => refresh ());
                    refresh ();
                } catch (Error e) {
                    debug ("Tailscale is not available: %s", e.message);
                }
            }
        );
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
                var row = add_bookmark (
                    _("%s (Tailscale)").printf (name),
                    "sftp://%s/".printf (peer.get_string_member ("ip")),
                    new ThemedIcon ("com.oculusdesktop.tailscale"),
                    true,
                    true,
                    null,
                    null
                );

                row.set_tooltip_text (_("Browse the files of %s over Tailscale SSH").printf (name));
            }
        } catch (Error e) {
            warning ("Could not read the Tailscale devices: %s", e.message);
        }
    }

    private int network_sort_func (Gtk.ListBoxRow? row1, Gtk.ListBoxRow? row2) {
        var key1 = row1 != null && (row1 is AbstractMountableRow) ? ((AbstractMountableRow)row1).sort_key : "";
        var key2 = row2 != null && (row2 is AbstractMountableRow) ? ((AbstractMountableRow)row2).sort_key : "";

        return strcmp (key1, key2);
    }

    private BookmarkRow? add_bookmark (string label, string uri, Icon gicon, bool permanent, bool pinned, string? uuid, Mount? mount) {
        Gtk.ListBoxRow? row = null;

        if (!has_uri (uri, out row)) {
            row = new NetworkRow (
                label,
                uri,
                gicon,
                this,
                pinned,
                permanent,
                uuid != null ? uuid : uri, //uuid fallsback to uri
                mount
            );

            list_box.add (row);
        }

        return (BookmarkRow) row;
    }

    public uint32 add_plugin_item (Files.SidebarPluginItem plugin_item) {
        var row = add_bookmark (plugin_item.name,
                                plugin_item.uri,
                                plugin_item.icon,
                                false,
                                true,
                                null,
                                plugin_item.mount);

        row.update_plugin_data (plugin_item);

        return row.id;
        //TODO Create a new class of NetworkPluginRow subclassed from NetworkRow
    }

    private void bookmark_mount_if_not_shadowed (Mount mount) {
        // Network operations fail for administrators, whose window hides this section
        if (mount.is_shadowed () || Files.is_admin ()) {
            return;
        }

        var scheme = Uri.parse_scheme (mount.get_root ().get_uri ());

        /* Some non-native schemes are still local e.g. mtp, ptp, gphoto2.  These are shown in the Device ListBox */
        if (scheme != null && "smb ftp sftp afp dav davs".contains (scheme)) {
                add_bookmark (
                mount.get_name (),
                mount.get_default_location ().get_uri (),
                mount.get_icon (),
                false,
                false,
                mount.get_name (),
                mount
            );
            //Show extra info in tooltip
        }
    }

    public void refresh () {
        clear ();

        if (Files.is_admin ()) { //Network operations fail for administrators
            return;
        }

        var row = add_bookmark (
            _("Entire Network"),
            Files.NETWORK_URI,
            new ThemedIcon (Files.ICON_NETWORK),
            true,
            true,
            null,
            null
        );

        row.set_tooltip_markup (
            Granite.markup_accel_tooltip ({"<Alt>N"}, _("Browse the contents of the network"))
        );

        foreach (unowned Mount mount in VolumeMonitor.@get ().get_mounts ()) {
            bookmark_mount_if_not_shadowed (mount);
        }

        add_tailnet_peers ();
    }

    public void select_uri (string uri) {
        list_box.unselect_all ();

        Gtk.ListBoxRow? row = null;
        if (has_uri (uri, out row)) {
            list_box.select_row (row);
        }
    }
}
