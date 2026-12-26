/* The sidebar: bookmarks, storage devices and network places */
string root;
FakeDrive stick_drive;
FakeVolume stick;
uint tailscale_name = 0;
uint tailscale_object = 0;

Sidebar.SidebarWindow sidebar () {
    return Harness.find<Sidebar.SidebarWindow> (Common.window);
}

Sidebar.BookmarkRow? row (string name) {
    var rows = Harness.find_all (sidebar (), typeof (Sidebar.BookmarkRow));
    for (uint i = 0; i < rows.length; i++) {
        var found = (Sidebar.BookmarkRow) rows[i];
        if (found.display_name == name) {
            return found;
        }
    }

    return null;
}

Sidebar.BookmarkRow wait_row (string name) {
    Harness.wait_until (() => row (name) != null, "the row " + name);
    return row (name);
}

void do_action (Gtk.Widget widget, string group, string name) {
    var actions = widget.get_action_group (group);
    assert_nonnull (actions);
    actions.activate_action (name, null);
}

/* Opens a row's context menu and returns it */
Gtk.Menu context_menu (Sidebar.BookmarkRow target) {
    Harness.click (target.get_child (), Gdk.BUTTON_SECONDARY);
    Harness.wait_until (() => Gtk.Menu.get_for_attach_widget (target).length () > 0, "the menu");
    return (Gtk.Menu) Gtk.Menu.get_for_attach_widget (target).last ().data;
}

string menu_labels (Gtk.Menu menu) {
    var labels = new StringBuilder ();
    foreach (unowned var child in menu.get_children ()) {
        unowned var item = child as Gtk.MenuItem;
        if (item != null && !(item is Gtk.SeparatorMenuItem) && item.label != null && item.label != "") {
            labels.append (item.label.replace ("_", ""));
            labels.append_c (';');
        }
    }

    menu.popdown ();
    menu.detach ();
    Harness.spin ();
    return labels.str;
}

void test_bookmarks () {
    var folder = Path.build_filename (root, "projects");
    var uri = File.new_for_path (folder).get_uri ();
    var bookmarks = Files.BookmarkList.get_instance ();
    Common.visit (folder);
    Common.view_action ("common", "bookmark");
    var added = wait_row ("projects");
    assert_cmpstr (added.uri, CompareOperator.EQ, uri);
    assert_true (bookmarks.contains (new Files.Bookmark.from_uri (uri)));
    Common.visit (root);
    do_action (row ("projects"), "bookmark", "open");
    Harness.wait_until (() => Common.here () == folder, "the bookmarked folder");
    Common.wait_loaded ();
    /* The row of the folder shown is selected */
    Harness.wait_until (() => row ("projects").is_selected (), "the selection");

    var labels = menu_labels (context_menu (row ("projects")));
    assert_true ("Remove;" in labels);
    assert_true ("Rename;" in labels);
    assert_true ("Open in New Tab;" in labels);

    /* The Menu key opens the menu too */
    var focused = row ("projects");
    focused.grab_focus ();
    var menus = Gtk.Menu.get_for_attach_widget (focused).length ();
    Harness.send_key (focused, Gdk.Key.Menu);
    Harness.wait_until (() => Gtk.Menu.get_for_attach_widget (focused).length () > menus, "the menu of the key");
    ((Gtk.Menu) Gtk.Menu.get_for_attach_widget (focused).last ().data).popdown ();

    /* Renaming changes the bookmark, not the folder */
    do_action (row ("projects"), "bookmark", "rename");
    var entry = Harness.find<Gtk.Entry> (row ("projects"));
    assert_cmpstr (entry.text, CompareOperator.EQ, "projects");
    entry.text = "Work";
    entry.activate ();
    var renamed = wait_row ("Work");
    assert_cmpstr (renamed.uri, CompareOperator.EQ, uri);
    Harness.wait_until (
        () => Harness.exists (folder) && bookmarks.list.last ().data.custom_name == "Work", "the new name"
    );

    Harness.spin (400);
    do_action (row ("Work"), "bookmark", "remove");
    Harness.wait_until (() => row ("Work") == null, "the removal");
    assert_false (bookmarks.contains (new Files.Bookmark.from_uri (uri)));
    assert_true (Harness.exists (folder));
}

void test_bookmark_order () {
    var bookmarks = Files.BookmarkList.get_instance ();
    foreach (var name in new string[] { "first", "second" }) {
        bookmarks.insert_uri_at_end (File.new_for_path (Harness.mkdir (root, name)).get_uri ());
    }

    wait_row ("second");
    Harness.spin (400);
    var list = (Sidebar.BookmarkListBox) row ("second").list;
    var first_index = row ("first").get_index ();
    assert_cmpint (row ("second").get_index (), CompareOperator.EQ, first_index + 1);

    /* A row dragged onto the one above takes its place */
    assert_true (list.move_item_after (row ("second"), first_index - 1));
    assert_cmpint (row ("second").get_index (), CompareOperator.EQ, first_index);
    Harness.spin (600);
    assert_cmpint (row ("second").get_index (), CompareOperator.LT, row ("first").get_index ());
    assert_false (list.move_item_after (row ("second"), row ("second").get_index ()));

    /* Built-in places cannot be removed, or dragged above */
    var home = row ("Home");
    assert_true (home.permanent);
    var before = bookmarks.list.length ();
    assert_false (list.remove_item_by_id (home.id));
    assert_cmpuint (bookmarks.list.length (), CompareOperator.EQ, before);
    var labels = menu_labels (context_menu (home));
    assert_false ("Remove;" in labels);
    assert_false ("Rename;" in labels);
}

void test_open_in_tab () {
    var downloads = Path.build_filename (root, "projects");
    Files.BookmarkList.get_instance ().insert_uri_at_end (File.new_for_path (downloads).get_uri (), "Tabbed");
    wait_row ("Tabbed");
    Harness.spin (400);
    var tabs = Harness.find<Hdy.TabView> (Common.window);
    var before = tabs.n_pages;
    do_action (row ("Tabbed"), "bookmark", "open-tab");
    Harness.wait_until (() => tabs.n_pages == before + 1, "the tab");
    Common.wait_loaded ();
    assert_cmpstr (Common.here (), CompareOperator.EQ, downloads);
    Common.act ("tab", new Variant.string ("CLOSE"));
    Harness.wait_until (() => tabs.n_pages == before, "the tab closing");
}

void test_volume () {
    var mounted_at = Path.build_filename (root, "stick");
    Harness.write (mounted_at, "on-the-stick");
    var device = wait_row ("Stick (Kingston)") as Sidebar.VolumeRow;
    assert_nonnull (device);
    assert_false (device.is_mounted);
    assert_true ("Not mounted" in device.tooltip_markup);
    var labels = menu_labels (context_menu (device));
    assert_true ("Mount;" in labels);
    assert_true ("Properties;" in labels);
    assert_false ("Unmount;" in labels);

    /* Opening an unmounted volume mounts it first */
    do_action (device, "bookmark", "open");
    Harness.wait_until (() => Common.here () == mounted_at, "the volume's folder");
    Common.wait_loaded ();
    assert_cmpuint (stick.mounts_asked, CompareOperator.EQ, 1);
    device = (Sidebar.VolumeRow) row ("Stick (Kingston)");
    assert_true (device.is_mounted);
    assert_true (device.can_unmount);
    Harness.wait_until (() => "used of" in device.tooltip_markup, "the free space");

    labels = menu_labels (context_menu (device));
    assert_true ("Unmount;" in labels);
    assert_false ("Mount;" in labels);
    assert_true ("Safely Remove;" in labels);

    do_action (device, "mountable", "properties");
    Harness.wait_until (
        () => Harness.find_toplevel (typeof (Files.View.VolumePropertiesWindow)) != null, "the properties"
    );
    var properties = Harness.find_toplevel (typeof (Files.View.VolumePropertiesWindow));
    Harness.spin (300);
    assert_true ("Stick" in Harness.label_text (properties));
    properties.destroy ();

    var mount = (FakeMount) stick.get_mount ();
    Common.visit (root);
    do_action (device, "mountable", "unmount");
    Harness.wait_until (() => mount.unmounted_by_app, "the unmount");
    Harness.wait_until (() => !((Sidebar.VolumeRow) row ("Stick (Kingston)")).is_mounted, "the row");

    Harness.wait_until (() => !((Sidebar.VolumeRow) row ("Stick (Kingston)")).working, "the unmount ending");
    do_action (row ("Stick (Kingston)"), "mountable", "safely-remove");
    Harness.wait_until (() => stick_drive.stops + stick_drive.ejections > 0, "the drive being stopped");

    /* A volume pulled out leaves the list */
    FakeMonitor.instance.volumes.remove (stick);
    FakeMonitor.instance.volume_removed (stick);
    Harness.wait_until (() => row ("Stick (Kingston)") == null, "the row going");
}

void test_mount_without_volume () {
    var folder = Harness.mkdir (root, "shared");
    var mount = new FakeMount ("Shared", File.new_for_path (folder));
    mount.ejectable = true;
    FakeMonitor.instance.add_mount (mount);
    var bind = wait_row ("Shared (Bind mount)") as Sidebar.AbstractMountableRow;
    assert_true (bind.can_eject);
    do_action (bind, "bookmark", "open");
    Harness.wait_until (() => Common.here () == folder, "the mount");
    Common.wait_loaded ();
    Common.visit (root);

    var eject = Harness.find<Gtk.Button> (bind);
    assert_nonnull (eject);
    assert_cmpstr (eject.tooltip_text, CompareOperator.EQ, "Eject 'Shared (Bind mount)'");
    eject.clicked ();
    Harness.wait_until (() => mount.ejected_by_app, "the eject");
    Harness.wait_until (() => row ("Shared (Bind mount)") == null, "the row going");
}

void test_network_mount () {
    /* An administrator's window offers no network places */
    var mount = new FakeMount ("files on server", File.new_for_uri ("sftp://server.invalid/"));
    if (Posix.getuid () == 0) {
        assert_null (row ("Entire Network"));
        // Nor one that appears later
        FakeMonitor.instance.add_mount (mount);
        Harness.spin (300);
        assert_null (row ("files on server (sftp)"));
        return;
    }

    FakeMonitor.instance.add_mount (mount);
    var place = wait_row ("files on server (sftp)") as Sidebar.NetworkRow;
    assert_nonnull (place);
    assert_cmpstr (place.uri, CompareOperator.EQ, "sftp://server.invalid/");
    assert_true ("Unmount;" in menu_labels (context_menu (place)));
    do_action (place, "mountable", "unmount");
    Harness.wait_until (() => mount.unmounted_by_app, "the unmount");
    Harness.wait_until (() => row ("files on server (sftp)") == null, "the row going");
    assert_nonnull (row ("Entire Network"));
}

[DBus (name = "com.oculusdesktop.Tailscale1")]
public class FakeTailscale : Object {
    public string state { get; set; default = "Running"; }
    public string peers {
        owned get {
            return "[{\"name\":\"laptop\",\"ip\":\"100.64.0.2\",\"online\":true}," +
                   "{\"name\":\"asleep\",\"ip\":\"100.64.0.3\",\"online\":false}]";
        }
    }
}

void test_tailscale () {
    if (Posix.getuid () == 0) {
        Test.skip ("An administrator's window offers no network places");
        return;
    }

    try {
        var bus = Bus.get_sync (BusType.SESSION);
        var service = new FakeTailscale ();
        tailscale_object = bus.register_object ("/com/oculusdesktop/Tailscale1", service);
        tailscale_name = Bus.own_name_on_connection (bus, "com.oculusdesktop.tailscale", BusNameOwnerFlags.NONE);

        /* Only the peers that are on are offered */
        var peer = wait_row ("laptop (Tailscale)");
        assert_cmpstr (peer.uri, CompareOperator.EQ, "sftp://100.64.0.2/");
        assert_null (row ("asleep (Tailscale)"));

        service.state = "Stopped";
        var changed = new VariantBuilder (VariantType.VARDICT);
        changed.add ("{sv}", "State", new Variant.string (service.state));
        bus.emit_signal (
            null, "/com/oculusdesktop/Tailscale1", "org.freedesktop.DBus.Properties", "PropertiesChanged",
            new Variant ("(sa{sv}as)", "com.oculusdesktop.Tailscale1", changed, null)
        );
        Harness.wait_until (() => row ("laptop (Tailscale)") == null, "the peer going");
    } catch (Error e) {
        error (e.message);
    }
}

void test_plugin_items () {
    var item = new Files.SidebarPluginItem () {
        name = "Cloud drive",
        uri = File.new_for_path (root).get_uri (),
        icon = new ThemedIcon ("folder-remote"),
        show_spinner = false
    };
    if (Posix.getuid () == 0) {
        Test.skip ("An administrator's window offers no network places");
        return;
    }

    var id = sidebar ().add_network_plugin_item (item);
    assert_cmpuint (id, CompareOperator.GT, 0);
    var added = wait_row ("Cloud drive");

    item.name = "Cloud drive (syncing)";
    item.show_spinner = true;
    assert_true (sidebar ().update_plugin_item (item, id));
    assert_cmpstr (added.custom_name, CompareOperator.EQ, "Cloud drive (syncing)");
    assert_true (((Sidebar.AbstractMountableRow) added).working);
    assert_false (sidebar ().update_plugin_item (item, 0));
}

void test_sections () {
    var settings = new Settings ("io.elementary.files.preferences");
    var toggles = Harness.find_all (sidebar (), typeof (Gtk.ToggleButton));
    var bookmarks = (Gtk.ToggleButton) toggles[0];
    assert_true (bookmarks.active);
    bookmarks.active = false;
    assert_false (settings.get_boolean ("sidebar-cat-personal-expander"));
    var revealer = Harness.find<Gtk.Revealer> (sidebar ());
    assert_false (revealer.reveal_child);
    bookmarks.active = true;
    assert_true (revealer.reveal_child);

    Common.act ("focus-sidebar");
    Harness.spin ();
    assert_true (Common.window.get_focus ().is_ancestor (sidebar ()));
}

/* A window over a folder of each case's own, with one unmounted stick plugged in */
void open_places () {
    root = Harness.scratch ("places");
    Harness.mkdir (root, "projects");
    stick_drive = new FakeDrive ("Kingston");
    stick_drive.sort_order = "01hotplug";
    stick = new FakeVolume ("Stick", File.new_for_path (Harness.mkdir (root, "stick")), stick_drive);
    stick_drive.volumes.add (stick);
    FakeMonitor.instance.drives.add (stick_drive);
    FakeMonitor.instance.volumes.add (stick);

    Common.open (root, Files.ViewMode.ICON);
    /* The bookmarks are read in the background, and the sidebar is filled a moment later */
    Harness.wait_until (() => row ("Home") != null, "the sidebar");
    Harness.spin (1000);
}

/* Unplugs what the case's monitor still has, and takes the fake Tailscale off the bus */
void remove_places () {
    unowned var devices = FakeMonitor.instance;
    devices.mounts.remove_range (0, devices.mounts.length);
    devices.volumes.remove_range (0, devices.volumes.length);
    devices.drives.remove_range (0, devices.drives.length);
    if (tailscale_name != 0) {
        Bus.unown_name (tailscale_name);
        tailscale_name = 0;
    }

    if (tailscale_object != 0) {
        try {
            Bus.get_sync (BusType.SESSION).unregister_object (tailscale_object);
        } catch (IOError e) {
            error (e.message);
        }

        tailscale_object = 0;
    }
}

int main (string[] args) {
    unowned string[] unowned_args = args;
    var monitor = FakeMonitor.install ();
    if (!Harness.setup (ref unowned_args)) {
        return 77;
    }

    assert_nonnull (monitor);
    Harness.start_application ();
    var suite = new TestSuite ("sidebar");
    Harness.add (suite, "bookmarks", test_bookmarks, open_places, remove_places);
    Harness.add (suite, "bookmark-order", test_bookmark_order, open_places, remove_places);
    Harness.add (suite, "open-in-tab", test_open_in_tab, open_places, remove_places);
    Harness.add (suite, "volume", test_volume, open_places, remove_places);
    Harness.add (suite, "mount-without-volume", test_mount_without_volume, open_places, remove_places);
    Harness.add (suite, "network-mount", test_network_mount, open_places, remove_places);
    Harness.add (suite, "tailscale", test_tailscale, open_places, remove_places);
    Harness.add (suite, "plugin-items", test_plugin_items, open_places, remove_places);
    Harness.add (suite, "sections", test_sections, open_places, remove_places);
    TestSuite.get_root ().add_suite ((owned) suite);
    return Harness.run ();
}
