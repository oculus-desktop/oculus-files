/* DeviceListBox.vala
 *
 * Copyright 2020 elementary, Inc (https://elementary.io)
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

/* Drives without an accessible volume are not listed */
public class Sidebar.DeviceCategory : Sidebar.Category {
    // Used to determine first level sort order.
    private const string SORT_VOLUMELESS_MOUNT = "0";
    private const string SORT_VOLUME = "1";

    private VolumeMonitor volume_monitor;

    public DeviceCategory (SidebarWindow sidebar) {
        /// TRANSLATORS: Generic term for collection of storage devices, mount points, etc.
        base (sidebar, _("Storage"), _("Internal and connected storage devices"));

        volume_monitor = VolumeMonitor.@get ();
        volume_monitor.volume_added.connect (on_volume_added);
        volume_monitor.volume_removed.connect (on_volume_removed);
        volume_monitor.mount_added.connect (on_mount_added);
        volume_monitor.mount_removed.connect (on_mount_removed);
    }

    public override void refresh () {
        remove_all ();

        var root = new MountItem (
            this, _("File System"), Files.ROOT_FS_URI,
            new ThemedIcon.with_default_fallbacks (Files.ICON_FILESYSTEM), null, null, null
        );
        root.permanent = true;
        root.tooltip = Granite.markup_accel_tooltip ({"<Alt>slash"}, _("View the root of the local filesystem"));
        add (root);
        root.update_free_space ();

        foreach (var volume in volume_monitor.get_volumes ()) {
            add_volume (volume);
        }

        foreach (var mount in volume_monitor.get_mounts ()) {
            add_mount_without_volume (mount);
        }
    }

    /* Update all items without recreating them. */
    public void refresh_info () {
        foreach (var item in items ()) {
            ((MountItem) item).update_free_space ();
        }
    }

    private void on_volume_added (Volume volume) {
        if (sidebar != null) {
            add_volume (volume);
        }
    }

    private void on_volume_removed (Volume volume) {
        foreach (var item in items ()) {
            if (((MountItem) item).volume == volume && !item.permanent) {
                sidebar.forget_items ();
                remove (item);
            }
        }
    }

    private void on_mount_added (Mount mount) {
        if (sidebar == null) {
            return;
        }

        foreach (var item in items ()) {
            ((MountItem) item).on_mount_added (mount);
        }

        add_mount_without_volume (mount);
    }

    private void on_mount_removed (Mount mount) {
        foreach (var item in items ()) {
            var place = (MountItem) item;
            if (place.volume != null) {
                place.on_volume_unmounted ();
            } else if (place.mount == mount && !place.permanent) {
                sidebar.forget_items ();
                remove (place);
            }
        }
    }

    private void add_volume (Volume volume) {
        var mount = volume.get_mount ();
        var activation_root = volume.get_activation_root ();
        var drive = volume.get_drive ();

        var label = volume.get_name ();
        var drive_name = drive != null ? drive.get_name () : null;

        var key = (drive != null ? drive.get_sort_key () : null) ?? "";
        key += volume.get_identifier (VolumeIdentifier.UNIX_DEVICE) ?? "";
        key += volume.get_sort_key () ?? "";
        if (key == "") {
            key = SORT_VOLUME + label;
        }

        add_device (
            label,
            drive_name != null && drive_name != "" ? _("%s (%s)").printf (label, drive_name) : label,
            mount != null ? mount.get_default_location ().get_uri () : "",
            Files.get_cloud_icon (activation_root != null ? activation_root.get_uri () : null, volume.get_icon ()),
            volume.get_uuid (),
            key,
            volume,
            null
        );
    }

    private void add_mount_without_volume (Mount mount) {
        if (mount.is_shadowed () ||
            !mount.get_root ().is_native () ||
            mount.get_volume () != null) {

            return;
        }

        var uuid = mount.get_uuid ();
        var path = mount.get_default_location ().get_uri ();
        if (uuid == null || uuid == "") {
            uuid = path;
        }

        var shown = _("%s (%s)").printf (mount.get_name (), _("Bind mount"));
        add_device (
            mount.get_name (),
            shown,
            path,
            Files.get_cloud_icon (mount.get_root ().get_uri (), mount.get_icon ()),
            uuid,
            (mount.get_sort_key () ?? SORT_VOLUMELESS_MOUNT) + shown,
            null,
            mount
        );
    }

    private void add_device (string label, string shown, string uri, Icon gicon, string? uuid, string key,
                             Volume? volume, Mount? mount) {
        var searched = uuid ?? uri;
        MountItem? existing = null;
        foreach (var item in items ()) {
            if (((MountItem) item).uuid == searched) {
                existing = (MountItem) item;
                break;
            }
        }

        //Could be a bind mount with the same uuid
        if (existing != null && existing.custom_name == label) {
            return;
        }

        var added = new MountItem (this, shown, uri, gicon, uuid, volume, mount);
        //Ensure bind mount matches permanence of uuid
        added.permanent = existing != null && existing.permanent;
        added.sort_key = key;
        add (added);
        added.update_free_space ();
    }
}
