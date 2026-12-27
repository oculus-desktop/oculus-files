/* The sidebar: bookmarks, storage devices and network places */
string root;
FakeDrive stick_drive;
FakeVolume stick;
uint tailscale_name = 0;
uint tailscale_object = 0;

Sidebar.SidebarWindow sidebar () {
    return Harness.find<Sidebar.SidebarWindow> (Common.window);
}

Marble.SourceList source_list () {
    return Harness.find<Marble.SourceList> (sidebar ());
}

Sidebar.Category category (string name) {
    foreach (var child in source_list ().root.children) {
        if (child.name == name) {
            return (Sidebar.Category) child;
        }
    }

    error ("No category %s", name);
}

Sidebar.BookmarkItem? row (string name) {
    foreach (var child in source_list ().root.children) {
        foreach (var item in ((Sidebar.Category) child).items ()) {
            if (item.name == name) {
                return item;
            }
        }
    }

    return null;
}

Sidebar.MountItem mount_row (string name) {
    return (Sidebar.MountItem) row (name);
}

Sidebar.BookmarkItem wait_row (string name) {
    Harness.wait_until (() => row (name) != null, "the row " + name);
    return row (name);
}

/* What choosing an item of a row's context menu does */
void do_action (Sidebar.BookmarkItem item, string action) {
    item.get_context_menu ();
    assert_true (sidebar ().activate_action_variant (action, null));
}

string menu_labels (Sidebar.BookmarkItem item) {
    return "\n" + Harness.menu_labels (item.get_context_menu ());
}

/* The label of a row on screen */
Gtk.Widget row_widget (string name) {
    var labels = Harness.find_all (sidebar (), typeof (Gtk.Label));
    for (uint i = 0; i < labels.length; i++) {
        if (labels[i].get_mapped () && ((Gtk.Label) labels[i]).label == name) {
            return labels[i];
        }
    }

    error ("No row %s on screen", name);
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
    do_action (row ("projects"), "bookmark.open");
    Harness.wait_until (() => Common.here () == folder, "the bookmarked folder");
    Common.wait_loaded ();
    /* The row of the folder shown is selected */
    Harness.wait_until (() => source_list ().selected == row ("projects"), "the selection");

    var labels = menu_labels (row ("projects"));
    assert_true ("\nRemove\n" in labels);
    assert_true ("\nRename\n" in labels);
    assert_true ("\nOpen in New Tab\n" in labels);
    assert_true ("\nOpen in New Window\n" in labels);

    /* Renaming changes the bookmark, not the folder */
    do_action (row ("projects"), "bookmark.rename");
    Harness.wait_until (() => source_list ().editing, "the name to be edited");
    var entry = Harness.find<Gtk.Entry> (source_list ());
    assert_cmpstr (entry.text, CompareOperator.EQ, "projects");
    entry.text = "Work";
    entry.activate ();
    var renamed = wait_row ("Work");
    assert_cmpstr (renamed.uri, CompareOperator.EQ, uri);
    Harness.wait_until (
        () => Harness.exists (folder) && bookmarks.list.last ().data.custom_name == "Work", "the new name"
    );

    Harness.spin (400);
    do_action (row ("Work"), "bookmark.remove");
    Harness.wait_until (() => row ("Work") == null, "the removal");
    assert_false (bookmarks.contains (new Files.Bookmark.from_uri (uri)));
    assert_true (Harness.exists (folder));
}

/* Real clicks and keys on rows: opening, a new tab, the menu and renaming */
void test_rows_from_input () {
    if (!Harness.Input.start ()) {
        return;
    }

    var folder = Path.build_filename (root, "projects");
    Files.BookmarkList.get_instance ().insert_uri_at_end (File.new_for_path (folder).get_uri (), "Clicked");
    wait_row ("Clicked");
    Harness.spin (400);
    Harness.Input.fill_screen (Common.window);

    Harness.Input.click (row_widget ("Clicked"));
    Harness.wait_until (() => Common.here () == folder, "the clicked place");
    Common.wait_loaded ();
    Common.visit (root);
    Harness.spin (400);

    var pages = Common.window.tab_view.n_pages;
    Harness.Input.click (row_widget ("Clicked"), 2);
    Harness.wait_until (() => Common.window.tab_view.n_pages == pages + 1, "a tab from a middle click");
    Common.wait_loaded ();
    Common.act ("tab", new Variant.string ("CLOSE"));
    Harness.spin (400);

    Harness.Input.key_event (Gdk.Key.Control_L, true);
    Harness.Input.click (row_widget ("Clicked"));
    Harness.Input.key_event (Gdk.Key.Control_L, false);
    Harness.wait_until (() => Common.window.tab_view.n_pages == pages + 1, "a tab from Ctrl and a click");
    Common.wait_loaded ();
    Common.act ("tab", new Variant.string ("CLOSE"));
    Harness.spin (400);

    Harness.Input.click (row_widget ("Clicked"), 3);
    Harness.wait_until (() => menu_on_screen () != null, "the menu");
    assert_true ("Remove\n" in Harness.menu_labels (menu_on_screen ().menu_model));
    Harness.Input.key (Gdk.Key.Escape);
    Harness.wait_until (() => menu_on_screen () == null, "the menu to go");

    Common.act ("focus-sidebar");
    Harness.spin ();
    assert_true (Common.window.get_focus ().is_ancestor (sidebar ()));
}

Gtk.PopoverMenu? menu_on_screen () {
    var popovers = Harness.find_all (sidebar (), typeof (Gtk.PopoverMenu));
    for (uint i = 0; i < popovers.length; i++) {
        if (popovers[i].visible) {
            return (Gtk.PopoverMenu) popovers[i];
        }
    }

    return null;
}

/* Where a bookmark comes among the saved ones */
int stored (string name) {
    int index = 0;
    foreach (unowned var bookmark in Files.BookmarkList.get_instance ().list) {
        if (bookmark.uri.has_suffix ("/" + name)) {
            return index;
        }

        index++;
    }

    return -1;
}

void add_two_bookmarks () {
    var bookmarks = Files.BookmarkList.get_instance ();
    foreach (var name in new string[] { "first", "second" }) {
        bookmarks.insert_uri_at_end (File.new_for_path (Harness.mkdir (root, name)).get_uri ());
    }

    wait_row ("second");
    Harness.spin (400);
}

void test_bookmark_order () {
    add_two_bookmarks ();
    var list = (Sidebar.BookmarkCategory) category ("Bookmarks");
    var first_index = list.index_of_child (row ("first"));
    assert_cmpint (list.index_of_child (row ("second")), CompareOperator.EQ, first_index + 1);
    assert_true (list.allow_dnd_sorting ());
    assert_false (((Sidebar.Category) category ("Storage")).allow_dnd_sorting ());

    /* What the list does when a row is dragged onto the one above */
    var moved = row ("second");
    list.move_child (moved, first_index);
    list.user_moved_item (moved);
    Harness.wait_until (() => stored ("second") < stored ("first"), "the saved order");
    Harness.spin (600);
    assert_cmpint (list.index_of_child (row ("second")), CompareOperator.LT, list.index_of_child (row ("first")));

    /* Built-in places cannot be removed, renamed or dragged */
    var home = row ("Home");
    assert_true (home.permanent);
    assert_false (home.draggable);
    var before = Files.BookmarkList.get_instance ().list.length ();
    list.remove_bookmark (home);
    assert_nonnull (row ("Home"));
    assert_cmpuint (Files.BookmarkList.get_instance ().list.length (), CompareOperator.EQ, before);
    var labels = menu_labels (home);
    assert_false ("\nRemove\n" in labels);
    assert_false ("\nRename\n" in labels);
}

void test_bookmark_drag () {
    if (!Harness.Input.start ()) {
        return;
    }

    add_two_bookmarks ();
    Harness.Input.fill_screen (Common.window);
    var from = row_widget ("second");
    var onto = row_widget ("first");
    Harness.Input.move_to (from);
    Harness.Input.button (1, true);
    /* Far enough to start a drag, then onto the upper half of the row above */
    Harness.Input.motion (0, -12);
    Graphene.Point point;
    Graphene.Point here;
    assert_true (from.compute_point (Common.window, { from.get_width () / 2.0f, from.get_height () / 2.0f }, out here));
    assert_true (onto.compute_point (Common.window, { onto.get_width () / 2.0f, 2 }, out point));
    Harness.Input.motion (0, point.y - (here.y - 12));
    Harness.Input.motion (0, 1);
    Harness.Input.button (1, false);
    Harness.wait_until (() => stored ("second") < stored ("first"), "the dragged order");
}

/* Files dragged from a folder view: onto a place, and between places to bookmark them */
void test_file_drops () {
    var projects = Path.build_filename (root, "projects");
    var other = Harness.mkdir (root, "other");
    var dragged = File.new_for_path (Harness.write (other, "note", "n"));
    var bookmarks = Files.BookmarkList.get_instance ();
    bookmarks.insert_uri_at_end (File.new_for_path (projects).get_uri ());
    var target = wait_row ("projects");
    Harness.spin (600);
    target = row ("projects");
    var list = category ("Bookmarks");
    var all = Gdk.DragAction.COPY | Gdk.DragAction.MOVE | Gdk.DragAction.LINK;
    File[] one = { dragged };
    File[] folder = { File.new_for_path (other) };

    /* Onto a place: within a file system a plain drag moves, Ctrl copies, Ctrl+Shift links */
    assert_cmpint (source_list ().files_hover (target, -1, one, all, 1, 1, 0), CompareOperator.EQ,
                   Gdk.DragAction.MOVE);
    assert_cmpint (source_list ().files_hover (target, -1, one, all, 1, 1, Gdk.ModifierType.CONTROL_MASK),
                   CompareOperator.EQ, Gdk.DragAction.COPY);
    assert_cmpint (source_list ().files_hover (target, -1, one, all, 1, 1,
                                               Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.SHIFT_MASK),
                   CompareOperator.EQ, Gdk.DragAction.LINK);
    assert_cmpint (source_list ().files_hover (target, -1, one, all, 1, 1, Gdk.ModifierType.SHIFT_MASK),
                   CompareOperator.EQ, Gdk.DragAction.MOVE);
    /* Alt asks */
    assert_cmpint (source_list ().files_hover (target, -1, one, all | Gdk.DragAction.ASK, 1, 1,
                                               Gdk.ModifierType.ALT_MASK),
                   CompareOperator.EQ, Gdk.DragAction.ASK);
    /* The files are not yet known while the source is still sending them */
    File[] none = {};
    assert_cmpint (source_list ().files_hover (target, -1, none, all, 1, 1, 0), CompareOperator.EQ,
                   Gdk.DragAction.COPY);
    /* A category takes nothing */
    assert_cmpint (source_list ().files_hover (list, -1, one, all, 1, 1, 0), CompareOperator.EQ, 0);

    /* Between places: a new bookmark, among the bookmarks only and once only */
    assert_cmpint (source_list ().files_hover (list, 2, folder, all, 1, 1, 0), CompareOperator.EQ,
                   Gdk.DragAction.LINK);
    assert_cmpint (source_list ().files_hover (category ("Storage"), 1, folder, all, 1, 1, 0),
                   CompareOperator.EQ, 0);
    File[] already = { File.new_for_path (projects) };
    assert_cmpint (source_list ().files_hover (list, 2, already, all, 1, 1, 0), CompareOperator.EQ, 0);
    /* Several files go onto the place above, and there is none above the first */
    File[] two = { dragged, File.new_for_path (Harness.write (other, "second", "s")) };
    assert_cmpint (source_list ().files_hover (list, 0, two, all, 1, 1, 0), CompareOperator.EQ, 0);

    var at = list.index_of_child (target) + 1;
    source_list ().files_inserted (list, at, folder, all, 1, 1, 0);
    Harness.wait_until (() => row ("other") != null, "the new bookmark");
    assert_cmpint (stored ("other"), CompareOperator.GT, stored ("projects"));

    Harness.spin (600);
    target = row ("projects");
    source_list ().files_dropped (target, one, all, 1, 1, 0);
    var moved = Path.build_filename (projects, "note");
    Harness.wait_until (() => Harness.exists (moved) && !dragged.query_exists (), "the dropped file to move");

    at = list.index_of_child (target) + 1;
    File[] second = { two[1] };
    File[] both = { two[1], File.new_for_path (Harness.write (other, "third", "t")) };
    source_list ().files_inserted (list, at, both, all, 1, 1, Gdk.ModifierType.CONTROL_MASK);
    Harness.wait_until (() => Harness.exists (Path.build_filename (projects, "third")), "the copies");
    assert_true (second[0].query_exists ());
    Harness.spin (400);
}

void test_open_in_tab () {
    var downloads = Path.build_filename (root, "projects");
    Files.BookmarkList.get_instance ().insert_uri_at_end (File.new_for_path (downloads).get_uri (), "Tabbed");
    wait_row ("Tabbed");
    Harness.spin (400);
    var tabs = Common.window.tab_view;
    var before = tabs.n_pages;
    do_action (row ("Tabbed"), "bookmark.open-tab");
    Harness.wait_until (() => tabs.n_pages == before + 1, "the tab");
    Common.wait_loaded ();
    assert_cmpstr (Common.here (), CompareOperator.EQ, downloads);
    Common.act ("tab", new Variant.string ("CLOSE"));
    Harness.wait_until (() => tabs.n_pages == before, "the tab closing");
}

void test_volume () {
    var mounted_at = Path.build_filename (root, "stick");
    Harness.write (mounted_at, "on-the-stick");
    wait_row ("Stick (Kingston)");
    var device = mount_row ("Stick (Kingston)");
    assert_null (device.mount);
    assert_null (device.activatable);
    assert_cmpfloat (device.usage, CompareOperator.LT, 0);
    Harness.wait_until (() => "Not mounted" in device.tooltip, "the tooltip");
    var labels = menu_labels (device);
    assert_true ("\nMount\n" in labels);
    assert_true ("\nProperties\n" in labels);
    assert_false ("\nUnmount\n" in labels);

    /* Opening an unmounted volume mounts it first */
    do_action (device, "bookmark.open");
    Harness.wait_until (() => Common.here () == mounted_at, "the volume's folder");
    Common.wait_loaded ();
    assert_cmpuint (stick.mounts_asked, CompareOperator.EQ, 1);
    device = mount_row ("Stick (Kingston)");
    assert_nonnull (device.mount);
    assert_nonnull (device.activatable);
    assert_nonnull (device.volume);
    Harness.wait_until (() => "used of" in device.tooltip, "the free space");
    assert_cmpfloat (device.usage, CompareOperator.GE, 0);

    labels = menu_labels (device);
    assert_true ("\nUnmount\n" in labels);
    assert_false ("\nMount\n" in labels);
    assert_true ("\nSafely Remove\n" in labels);

    do_action (device, "mountable.properties");
    Harness.wait_until (
        () => Harness.find_toplevel (typeof (Files.View.VolumePropertiesWindow)) != null, "the properties"
    );
    var properties = Harness.find_toplevel (typeof (Files.View.VolumePropertiesWindow));
    Harness.spin (300);
    assert_cmpstr (properties.title, CompareOperator.EQ, "Disk Properties");
    var text = Harness.label_text (properties);
    assert_true ("Stick" in text);
    properties.destroy ();

    var mount = (FakeMount) stick.get_mount ();
    Common.visit (root);
    do_action (device, "mountable.unmount");
    Harness.wait_until (() => mount.unmounted_by_app, "the unmount");
    Harness.wait_until (() => mount_row ("Stick (Kingston)").mount == null, "the row");

    Harness.wait_until (() => !mount_row ("Stick (Kingston)").working, "the unmount ending");
    do_action (row ("Stick (Kingston)"), "mountable.safely-remove");
    Harness.wait_until (() => stick_drive.stops + stick_drive.ejections > 0, "the drive being stopped");

    /* A volume pulled out leaves the list */
    FakeMonitor.instance.volumes.remove (stick);
    FakeMonitor.instance.volume_removed (stick);
    Harness.wait_until (() => row ("Stick (Kingston)") == null, "the row going");
}

void test_mount_volume_from_menu () {
    wait_row ("Stick (Kingston)");
    do_action (row ("Stick (Kingston)"), "volume.mount");
    Harness.wait_until (() => stick.get_mount () != null, "the mount");
    Harness.wait_until (() => mount_row ("Stick (Kingston)").mount != null &&
                              !mount_row ("Stick (Kingston)").working, "the row");
    /* Mounting from the menu does not leave the folder shown */
    assert_cmpstr (Common.here (), CompareOperator.EQ, root);
}

void test_mount_without_volume () {
    var folder = Harness.mkdir (root, "shared");
    var mount = new FakeMount ("Shared", File.new_for_path (folder));
    mount.ejectable = true;
    FakeMonitor.instance.add_mount (mount);
    wait_row ("Shared (Bind mount)");
    var bind = mount_row ("Shared (Bind mount)");
    do_action (bind, "bookmark.open");
    Harness.wait_until (() => Common.here () == folder, "the mount");
    Common.wait_loaded ();
    Common.visit (root);

    bind = mount_row ("Shared (Bind mount)");
    assert_nonnull (bind.activatable);
    assert_cmpstr (bind.activatable_tooltip, CompareOperator.EQ, "Eject &apos;Shared (Bind mount)&apos;");
    /* The eject button */
    bind.action_activated ();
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
    wait_row ("files on server (sftp)");
    var place = row ("files on server (sftp)");
    assert_cmpstr (place.uri, CompareOperator.EQ, "sftp://server.invalid/");
    assert_true ("\nUnmount\n" in menu_labels (place));
    do_action (place, "mountable.unmount");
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
    if (Posix.getuid () == 0) {
        Test.skip ("An administrator's window offers no network places");
        return;
    }

    var chosen = false;
    var actions = new SimpleActionGroup ();
    var sync = new SimpleAction ("sync", null);
    sync.activate.connect (() => { chosen = true; });
    actions.add_action (sync);
    var menu = new GLib.Menu ();
    menu.append ("Synchronise", "cloud.sync");
    var item = new Files.SidebarPluginItem () {
        name = "Cloud drive",
        uri = File.new_for_path (root).get_uri (),
        icon = new ThemedIcon ("folder-remote"),
        show_spinner = false,
        action_group = actions,
        action_group_namespace = "cloud",
        menu_model = menu
    };

    var id = sidebar ().add_network_plugin_item (item);
    assert_cmpuint (id, CompareOperator.GT, 0);
    wait_row ("Cloud drive");
    var added = mount_row ("Cloud drive");
    assert_true ("\nSynchronise\n" in menu_labels (added));
    do_action (added, "cloud.sync");
    assert_true (chosen);

    item.name = "Cloud drive (syncing)";
    item.show_spinner = true;
    assert_true (sidebar ().update_plugin_item (item, id));
    assert_cmpstr (added.custom_name, CompareOperator.EQ, "Cloud drive (syncing)");
    assert_true (added.working);
    assert_true (added.busy);
    /* Nothing happens to a place that is busy */
    added.open (Files.OpenFlag.DEFAULT);
    assert_false (sidebar ().update_plugin_item (item, 0));
}

void test_sections () {
    var settings = new Settings ("io.elementary.files.preferences");
    var bookmarks = category ("Bookmarks");
    assert_true (bookmarks.expanded);
    bookmarks.expanded = false;
    assert_false (settings.get_boolean ("sidebar-cat-personal-expander"));
    bookmarks.expanded = true;
    assert_true (settings.get_boolean ("sidebar-cat-personal-expander"));
    settings.set_boolean ("sidebar-cat-devices-expander", false);
    assert_false (category ("Storage").expanded);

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
    Harness.add (suite, "rows-from-input", test_rows_from_input, open_places, remove_places);
    Harness.add (suite, "bookmark-order", test_bookmark_order, open_places, remove_places);
    Harness.add (suite, "bookmark-drag", test_bookmark_drag, open_places, remove_places);
    Harness.add (suite, "file-drops", test_file_drops, open_places, remove_places);
    Harness.add (suite, "open-in-tab", test_open_in_tab, open_places, remove_places);
    Harness.add (suite, "volume", test_volume, open_places, remove_places);
    Harness.add (suite, "mount-from-menu", test_mount_volume_from_menu, open_places, remove_places);
    Harness.add (suite, "mount-without-volume", test_mount_without_volume, open_places, remove_places);
    Harness.add (suite, "network-mount", test_network_mount, open_places, remove_places);
    Harness.add (suite, "tailscale", test_tailscale, open_places, remove_places);
    Harness.add (suite, "plugin-items", test_plugin_items, open_places, remove_places);
    Harness.add (suite, "sections", test_sections, open_places, remove_places);
    TestSuite.get_root ().add_suite ((owned) suite);
    return Harness.run ();
}
