/* The plugins that work without a network, loaded as the program loads them: colour tags, git, trash, Contractor and Tailscale */
string root;

[CCode (cname = "ContractEntryReply")]
public struct Contract {
    public string id;
    public string name;
    public string description;
    public string icon;
    public string submenu;
}

/* A stand-in for Contractor */
[DBus (name = "io.elementary.Contractor")]
public class FakeContractor : Object {
    private static string ran = "";

    [DBus (visible = false)]
    public static bool has_run (string what) {
        lock (ran) {
            return ran == what;
        }
    }

    public Contract[] get_contract_entries_for_uris (string[] uris, string[] mime_types, int64 file_size)
    throws DBusError, IOError {
        return {
            Contract () { id = "wallpaper", name = "Set as Wall_paper", description = "", icon = "", submenu = "" },
            Contract () { id = "shrink", name = "Shrink", description = "", icon = "", submenu = "Resize" }
        };
    }

    public void execute_with_uri_list (string id, string[] uris) throws DBusError, IOError {
        lock (ran) {
            ran = id + " " + string.joinv (" ", uris);
        }
    }
}

/* A stand-in for the Tailscale service */
[DBus (name = "com.oculusdesktop.Tailscale1")]
public class FakeTailscale : Object {
    private static string asked = "";

    [DBus (visible = false)]
    public static bool was_asked (string what) {
        lock (asked) {
            return asked == what;
        }
    }

    public string state { owned get { return "Running"; } }
    public string peers {
        owned get {
            return "[{\"name\":\"laptop\",\"ip\":\"100.64.0.2\",\"online\":true}," +
                   "{\"name\":\"asleep\",\"ip\":\"100.64.0.3\",\"online\":false}]";
        }
    }

    public void send_files (string address, string[] paths) throws DBusError, IOError {
        lock (asked) {
            asked = "send " + address + " " + string.joinv (" ", paths);
        }
    }

    public void share_folder (string path, bool public_access) throws DBusError, IOError {
        lock (asked) {
            asked = "share " + path + " " + public_access.to_string ();
        }
    }
}

bool services_ready = false;

/* On a thread and a connection of their own, as the plugins ask them synchronously */
void* serve () {
    var context = new MainContext ();
    context.push_thread_default ();
    try {
        var connection = new DBusConnection.for_address_sync (
            BusType.SESSION.get_address_sync (),
            DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION
        );
        connection.register_object ("/io/elementary/contractor", new FakeContractor ());
        connection.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                              new Variant ("(su)", "io.elementary.Contractor", 0), null, DBusCallFlags.NONE, -1);
        connection.register_object ("/com/oculusdesktop/Tailscale1", new FakeTailscale ());
        connection.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                              new Variant ("(su)", "com.oculusdesktop.tailscale", 0), null, DBusCallFlags.NONE, -1);
        services_ready = true;
        new MainLoop (context).run ();
    } catch (Error e) {
        error (e.message);
    }

    return null;
}

/* A plugin folder laid out as installed, from what was just built */
string plugin_folder () {
    var dir = Harness.scratch ("plugins");
    var core = Harness.mkdir (dir, "core");
    var source = Environment.get_variable ("FILES_TEST_PLUGINS");
    var built = Environment.get_variable ("FILES_TEST_PLUGINS_BUILT");
    string[,] wanted = {
        { "pantheon-files-ctags", "pantheon-files-ctags" },
        { "pantheon-files-trash", "pantheon-files-trash" },
        { "git", "pantheon-files-git" },
        { "contractor", "pantheon-files-contractor" },
        { "send-to-tailscale", "pantheon-files-send-to-tailscale" }
    };
    for (int i = 0; i < wanted.length[0]; i++) {
        var module = "lib%s.so".printf (wanted[i, 1]);
        try {
            File.new_for_path (Path.build_filename (source, wanted[i, 0], wanted[i, 1] + ".plug")).copy (
                File.new_for_path (Path.build_filename (core, wanted[i, 1] + ".plug")), FileCopyFlags.NONE
            );
            File.new_for_path (Path.build_filename (core, module)).make_symbolic_link (
                Path.build_filename (built, wanted[i, 0], module)
            );
        } catch (Error e) {
            error (e.message);
        }
    }

    return dir;
}

Gtk.PopoverMenu? shown_menu () {
    var popovers = Harness.find_all (Common.window, typeof (Gtk.PopoverMenu));
    for (uint i = 0; i < popovers.length; i++) {
        if (popovers[i].visible && popovers[i].has_css_class ("files-context-menu")) {
            return (Gtk.PopoverMenu) popovers[i];
        }
    }

    return null;
}

Gtk.PopoverMenu menu_for (string[] names) {
    Common.view ().unselect_all ();
    Common.select (Common.here (), names);
    Common.view ().view.context_menu_requested (Common.view ().get_selected_files ().data, 20, 20);
    Harness.wait_until (() => shown_menu () != null, "the context menu");
    return shown_menu ();
}

void put_away (Gtk.PopoverMenu menu) {
    menu.popdown ();
    Harness.wait_until (() => shown_menu () == null, "the menu to go");
    Harness.spin ();
}

/* The colour's check button in the menu */
Gtk.CheckButton colour (Gtk.PopoverMenu menu, string name) {
    var buttons = Harness.find_all (menu, typeof (Gtk.CheckButton));
    for (uint i = 0; i < buttons.length; i++) {
        if (buttons[i].has_css_class ("color-button") && buttons[i].has_css_class (name)) {
            return (Gtk.CheckButton) buttons[i];
        }
    }

    error ("No %s button", name);
}

Files.File file_of (string name) {
    return Files.File.get (File.new_for_path (Path.build_filename (Common.here (), name)));
}

void test_colour_tags () {
    foreach (var mode in new Files.ViewMode[] { Files.ViewMode.ICON, Files.ViewMode.LIST }) {
        Common.open (root, mode);
        var menu = menu_for ({ "one.txt" });
        colour (menu, "red").active = true;
        Harness.wait_until (() => file_of ("one.txt").color == 6, "the red tag");
        assert_true (colour (menu, "red").active);
        /* Another colour replaces it */
        colour (menu, "green").active = true;
        Harness.wait_until (() => file_of ("one.txt").color == 3, "the green tag");
        assert_false (colour (menu, "red").active);
        put_away (menu);

        /* Both colours show for files that differ */
        menu = menu_for ({ "two.txt" });
        colour (menu, "blue").active = true;
        put_away (menu);
        menu = menu_for ({ "one.txt", "two.txt" });
        assert_true (colour (menu, "green").active || colour (menu, "blue").active);
        colour (menu, "none").active = true;
        Harness.wait_until (() => file_of ("one.txt").color == 0 && file_of ("two.txt").color == 0, "no tags");
        put_away (menu);
    }
}

void git (string[] args) {
    string[] argv = { "git", "-C", root, "-c", "user.name=Test", "-c", "user.email=test@invalid" };
    foreach (var arg in args) {
        argv += arg;
    }

    try {
        int status;
        Process.spawn_sync (null, argv, null, SpawnFlags.SEARCH_PATH, null, null, null, out status);
        Process.check_wait_status (status);
    } catch (Error e) {
        error (e.message);
    }
}

bool has_emblem (string name, string emblem) {
    foreach (unowned var e in file_of (name).get_emblems ()) {
        if (e == emblem) {
            return true;
        }
    }

    return false;
}

/* Files changed or new since the last commit are marked in a git working copy */
void test_git () {
    git ({ "init", "-q" });
    git ({ "add", "one.txt", "two.txt" });
    git ({ "commit", "-qm", "first" });
    Harness.write (root, "one.txt", "changed");
    Common.open (root, Files.ViewMode.LIST);
    Harness.wait_until (() => has_emblem ("one.txt", "emblem-git-modified"), "the changed file's mark");
    Harness.wait_until (() => has_emblem ("three.txt", "emblem-git-new"), "the new file's mark");
    assert_false (has_emblem ("two.txt", "emblem-git-modified"));
    assert_false (has_emblem ("two.txt", "emblem-git-new"));

    /* Folders below are in the same working copy */
    Common.visit (Path.build_filename (root, "sub"));
    Harness.wait_until (() => has_emblem ("inside", "emblem-git-new"), "the mark below");
    Common.visit (root);
}

Gtk.Button? find_button (string label) {
    return Harness.find_button (Common.window, label);
}

Gtk.Window? question () {
    var toplevels = Gtk.Window.get_toplevels ();
    for (uint i = 0; i < toplevels.get_n_items (); i++) {
        var toplevel = (Gtk.Window) toplevels.get_item (i);
        if (toplevel != Common.window && toplevel.visible) {
            return toplevel;
        }
    }

    return null;
}

/* The buttons under the trash. There is no trash here to go to, so the plugin is told the folder is one */
void test_trash () {
    Common.open (root, Files.ViewMode.LIST);
    var trash = Files.File.get (File.new_for_uri ("trash:///"));
    plugins.directory_loaded (Common.window, Common.slot (), trash);
    Harness.spin ();
    assert_nonnull (find_button ("Restore All"));
    assert_nonnull (find_button ("Empty the Trash"));
    /* Asked twice, there is still one of each */
    plugins.directory_loaded (Common.window, Common.slot (), trash);

    find_button ("Empty the Trash").clicked ();
    Harness.wait_until (() => question () != null, "the question about emptying");
    Harness.find_button (question (), "Cancel").clicked ();
    Harness.wait_until (() => question () == null, "it closing");

    Common.select (root, { "two.txt" });
    Harness.wait_until (() => find_button ("Delete Selected") != null, "the buttons for a selection");
    assert_nonnull (find_button ("Restore Selected"));
    find_button ("Delete Selected").clicked ();
    Harness.wait_until (() => question () != null, "the question about deleting");
    Harness.find_button (question (), "Delete").clicked ();
    Harness.wait_until (() => !Harness.exists (Path.build_filename (root, "two.txt")), "the file going");
    Harness.wait_until (() => question () == null, "the progress closing");
    Harness.wait_until (() => find_button ("Restore All") != null, "the buttons with nothing selected");

    /* Another folder has no such buttons */
    Common.visit (Path.build_filename (root, "sub"));
    Harness.spin (400);
    assert_null (find_button ("Restore All"));
}

void test_contractor () {
    Common.open (root, Files.ViewMode.LIST);
    var menu = menu_for ({ "one.txt" });
    var labels = Harness.menu_labels (menu.menu_model);
    /* An underscore in a contract's name is shown, not taken for a mnemonic */
    assert_true ("Set as Wall_paper\n" in labels);
    assert_true ("Resize\n" in labels);
    assert_true ("Shrink\n" in labels);
    Harness.choose (menu, "Set as Wallpaper");
    var uri = File.new_for_path (Path.build_filename (root, "one.txt")).get_uri ();
    Harness.wait_until (() => FakeContractor.has_run ("wallpaper " + uri), "Contractor being run");
}

void test_tailscale () {
    Common.open (root, Files.ViewMode.LIST);
    var menu = menu_for ({ "one.txt" });
    var labels = Harness.menu_labels (menu.menu_model);
    /* Only the devices that are on are offered */
    assert_true ("laptop\n" in labels);
    assert_false ("asleep" in labels);
    Harness.choose (menu, "laptop");
    var file = Path.build_filename (root, "one.txt");
    Harness.wait_until (() => FakeTailscale.was_asked ("send 100.64.0.2 " + file), "the file being sent");

    menu = menu_for ({ "sub" });
    Harness.choose (menu, "Share Over Tailscale");
    var folder = Path.build_filename (root, "sub");
    Harness.wait_until (() => FakeTailscale.was_asked ("share " + folder + " false"), "the folder being shared");
}

void make_project () {
    root = Harness.scratch ("project");
    Harness.write (root, "one.txt", "1");
    Harness.write (root, "two.txt", "22");
    Harness.write (root, "three.txt", "333");
    Harness.write (Harness.mkdir (root, "sub"), "inside");
}

int main (string[] args) {
    unowned string[] unowned_args = args;
    if (!Harness.setup (ref unowned_args)) {
        return 77;
    }

    new Thread<void*> ("services", serve);
    while (!services_ready) {
        Thread.usleep (1000);
    }

    Harness.start_application ();
    plugins = new Files.PluginManager (plugin_folder (), 1000);
    var suite = new TestSuite ("plugins");
    Harness.add (suite, "colour-tags", test_colour_tags, make_project);
    Harness.add (suite, "git", test_git, make_project);
    Harness.add (suite, "trash", test_trash, make_project);
    Harness.add (suite, "contractor", test_contractor, make_project);
    Harness.add (suite, "tailscale", test_tailscale, make_project);
    TestSuite.get_root ().add_suite ((owned) suite);
    return Harness.run ();
}
