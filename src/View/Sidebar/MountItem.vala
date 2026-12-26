/* DeviceRow.vala
 *
 * Copyright 2021 elementary LLC. <https://elementary.io>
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

/* A volume (mounted or not), a mount without a volume, the file system or a network place */
public class Sidebar.MountItem : Sidebar.BookmarkItem {
    public Volume? volume { get; private set; }
    private Mount? own_mount; // Only without a volume
    public string uuid { get; private set; }

    private double storage_capacity = 0;
    private double storage_free = 0;
    private SimpleActionGroup mountable_actions = new SimpleActionGroup ();
    private SimpleActionGroup volume_actions = new SimpleActionGroup ();

    public Mount? mount {
        owned get {
            return volume != null ? volume.get_mount () : own_mount;
        }
    }

    private Drive? drive {
        owned get {
            return volume != null ? volume.get_drive () : null;
        }
    }

    private bool can_unmount {
        get {
            var current = mount;
            return current != null && current.can_unmount ();
        }
    }

    private bool can_eject {
        get {
            var current = mount;
            var current_drive = drive;
            return current != null && current.can_eject () &&
                   (current_drive == null || current_drive.get_volumes ().length () == 1);
        }
    }

    private bool _working = false;
    public bool working {
        get {
            return _working;
        }

        set {
            _working = value;
            busy = value;
        }
    }

    public MountItem (Category category, string label, string uri, Icon? gicon, string? uuid,
                      Volume? volume, Mount? mount) {
        base (category, label, uri, gicon);
        this.volume = volume;
        this.own_mount = volume == null ? mount : null;
        this.uuid = uuid ?? uri; //uuid fallsback to uri
        pinned = true;
        editable = false;

        if (volume != null && volume.get_mount () == null) {
            set_target (null);
        }

        new_action (mountable_actions, "safely-remove").activate.connect (on_safely_remove);
        new_action (mountable_actions, "eject").activate.connect (on_eject);
        new_action (mountable_actions, "properties").activate.connect (on_properties);
        new_action (mountable_actions, "unmount").activate.connect (on_unmount);
        new_action (mountable_actions, "empty-trash").activate.connect (on_empty_trash);
        new_action (volume_actions, "mount").activate.connect (on_mount);

        update_state ();
    }

    /* The eject button and the usage bar */
    private void update_state () {
        activatable = can_unmount ? new ThemedIcon ("media-eject-symbolic") : null;
        activatable_tooltip = Markup.escape_text (
            (can_eject ? _("Eject '%s'") : _("Unmount '%s'")).printf (name)
        );
        usage = mount != null || uri == Files.ROOT_FS_URI ? used_fraction () : -1;
    }

    private double used_fraction () {
        return storage_capacity > 0 ? (storage_capacity - storage_free) / storage_capacity : -1;
    }

    public void on_mount_added (Mount added) {
        if (volume != null && added == volume.get_mount ()) {
            uri = added.get_default_location ().get_uri ();
            set_target (Files.File.get (added.get_root ()));
            update_state ();
            update_free_space ();
        }
    }

    public void on_volume_unmounted () {
        if (volume != null && volume.get_mount () == null) {
            set_target (null);
            update_state ();
        }
    }

    public override void update_plugin_data (Files.SidebarPluginItem item) {
        base.update_plugin_data (item);
        working = item.show_spinner;
        update_state ();
    }

    public override void open (Files.OpenFlag flag) {
        if (working) {
            return;
        }

        if (volume != null && mount == null) {
            mount_volume.begin (true, flag);
            return;
        }

        base.open (flag);
    }

    public override void action_activated () {
        if (can_eject) {
            eject_mount.begin ();
        } else {
            unmount_mount.begin ();
        }
    }

    private async bool mount_volume (bool open_after = false, Files.OpenFlag flag = Files.OpenFlag.DEFAULT) {
        /* The sidebar may be reloaded, or closed, while the user is asked for a password */
        var list = category;
        working = true;
        yield Files.FileOperations.mount_volume_full (volume);
        var mounted = volume.get_mount ();
        if (mounted != null) {
            uri = mounted.get_default_location ().get_uri ();
            if (volume.get_uuid () == null) {
                uuid = uri;
            }

            set_target (Files.File.get (mounted.get_root ()));
            if (open_after && list.sidebar != null) {
                list.sidebar.path_change_request (uri, flag);
            }
        }

        working = false;
        update_state ();
        update_free_space ();
        return mounted != null;
    }

    private async void unmount_mount () {
        if (!can_unmount || working || permanent) {
            return;
        }

        working = true;
        yield Files.FileOperations.unmount_mount (mount, Files.get_active_window ());
        working = false;
        update_state ();
    }

    private async void eject_mount () {
        if (!can_eject || working || permanent) {
            return;
        }

        working = true;
        yield Files.FileOperations.eject_mount (mount, Files.get_active_window ());
        working = false;
        update_state ();
    }

    private async void safely_remove_drive () {
        var current_drive = drive;
        if (working || current_drive == null) {
            return;
        }

        working = true;
        yield Files.FileOperations.safely_remove_drive (current_drive, Files.get_active_window ());
        working = false;
        update_state ();
    }

    private async void eject_drive () {
        var current_drive = drive;
        if (working || current_drive == null) {
            return;
        }

        working = true;
        yield Files.FileOperations.eject_drive (current_drive, Files.get_active_window ());
        working = false;
        update_state ();
    }

    private async void show_properties () {
        if (working) {
            return;
        }

        var list = category;
        /* Mount the device if possible, show the dialog after we're done */
        if (volume != null && mount == null && !yield mount_volume ()) {
            return;
        }

        var current = mount;
        if (list.sidebar != null && (current != null || uri == Files.ROOT_FS_URI)) {
            var root = current != null ? current.get_root () : File.new_for_uri ("file:///");
            Files.Stubs.show_volume_properties (list.sidebar, root, volume, drive);
        }
    }

    private void on_safely_remove () {
        safely_remove_drive.begin ();
    }

    private void on_eject () {
        eject_drive.begin ();
    }

    private void on_properties () {
        show_properties.begin ();
    }

    private void on_unmount () {
        unmount_mount.begin ();
    }

    private void on_empty_trash () {
        var current = mount;
        if (parent != null && current != null) {
            Files.FileOperations.empty_trash_for_mount (category.sidebar, current);
        }
    }

    private void on_mount () {
        mount_volume.begin ();
    }

    protected override void insert_actions () {
        base.insert_actions ();
        category.sidebar.insert_action_group ("mountable", mountable_actions);
        category.sidebar.insert_action_group ("volume", volume_actions);
    }

    protected override void add_extra_menu_items (GLib.Menu menu) {
        // Do not add items for a volume that is in the middle of being mounted or unmounted
        if (working) {
            return;
        }

        var current = mount;
        if (current != null) {
            var menu_section = new GLib.Menu ();

            if (Files.FileOperations.has_trash_files (current)) {
                // FIXME: any way to make destructive?
                menu_section.append (_("Permanently Delete Trash on this Mount"), "mountable.empty-trash");
            }

            if (current.can_unmount ()) {
                menu_section.append (_("_Unmount"), "mountable.unmount");
            }

            menu.append_section (null, menu_section);
        }

        var properties_section = new GLib.Menu ();
        properties_section.append (_("Properties"), "mountable.properties"); // This will mount if necessary
        menu.append_section (null, properties_section);

        var current_drive = drive;
        if (current_drive == null) {
            return;
        }

        if (current == null) {
            menu.append (_("Mount"), "volume.mount");
        }

        var drive_section = new GLib.Menu ();
        var drive_sort_key = current_drive.get_sort_key ();
        if (drive_sort_key != null && drive_sort_key.contains ("hotplug")) {
            drive_section.append (_("Safely Remove"), "mountable.safely-remove");
        } else if (current == null && current_drive.can_eject ()) {
            // Do we need different text for USB sticks and optical drives?
            drive_section.append (_("Eject Media"), "mountable.eject");
        }

        menu.append_section (null, drive_section);
    }

    public void update_free_space () {
        load_free_space.begin ();
    }

    private async void load_free_space () {
        var current = mount;
        File? root = current != null ? current.get_root () : null;
        if (volume == null && root == null) {
            root = File.new_for_uri ("file:///");
        }

        storage_capacity = 0;
        storage_free = 0;
        if (root != null) {
            yield query_space (root);
        }

        var text = uri != ""
            ? Files.FileUtils.sanitize_path (uri, null, false)
            : _("%s (%s)").printf (name, _("Not mounted"));
        text = Markup.escape_text (text);

        if (storage_capacity > 0) {
            var used_string = _("%s free").printf (format_size ((uint64) storage_free));
            var size_string = _("%s used of %s").printf (
                format_size ((uint64) (storage_capacity - storage_free)),
                format_size ((uint64) storage_capacity)
            );

            text += "\n%s\n<span weight=\"600\" size=\"smaller\" alpha=\"75%\">%s</span>".printf (
                Markup.escape_text (used_string), Markup.escape_text (size_string)
            );
        }

        tooltip = text;
        usage = used_fraction ();
    }

    private async void query_space (File root) {
        string? scheme = Uri.parse_scheme (uri);
        if (scheme == null || "sftp davs".contains (scheme)) {
            return; /* Cannot get info from these protocols */
        }

        if ("smb afp".contains (scheme)) {
            /* Check network is functional */
            if (!GLib.NetworkMonitor.get_default ().get_network_available ()) {
                return;
            }
        }

        GLib.FileInfo info;
        try {
            info = yield root.query_filesystem_info_async ("filesystem::*");

            /* Oculus Desktop: on a bootc/composefs image "/" is a tiny read-only overlay that always reports
             * 100% full. Report the filesystem holding the user's data (the home directory) instead.
             * Removal condition: upstream handles read-only composefs/overlay roots. */
            if (root.get_path () == "/") {
                var fs_type = info.get_attribute_string (FileAttribute.FILESYSTEM_TYPE);
                if (fs_type == "overlay" || fs_type == "composefs") {
                    var home = File.new_for_path (Environment.get_home_dir ());
                    info = yield home.query_filesystem_info_async ("filesystem::*");
                }
            }
        } catch (GLib.Error error) {
            warning ("Error querying filesystem info for '%s': %s", root.get_uri (), error.message);
            return;
        }

        if (info.has_attribute (FileAttribute.FILESYSTEM_SIZE)) {
            storage_capacity = (double) info.get_attribute_uint64 (FileAttribute.FILESYSTEM_SIZE);
        }

        if (info.has_attribute (FileAttribute.FILESYSTEM_FREE)) {
            storage_free = (double) info.get_attribute_uint64 (FileAttribute.FILESYSTEM_FREE);
        }
    }
}
