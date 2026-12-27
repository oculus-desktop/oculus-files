/* Shared by the program tests: a bus of the test's own, a registered application, cases that clean up after
 * themselves, scratch folders, waiting, and finding widgets. */
namespace Harness {
    public Files.Application app;
    /* Never released: disposing of a TestDBus waits half a minute for the shared connection */
    private TestDBus? bus;
    private GenericArray<string>? scratched;
    private GenericArray<Case>? cases;

    /* Returns false when there is no display or no dbus-daemon, so the caller can skip */
    public bool setup (ref unowned string[] args) {
        Test.init (ref args);
        Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR);
        Test.log_set_fatal_handler (() => { return false; });
        /* A subprocess of a case stays on the bus of the process that started it */
        if (!Test.subprocess () && !start_bus ()) {
            return false;
        }

        if (!Gtk.init_check ()) {
            if (bus != null) {
                bus.stop ();
            }

            return false;
        }

        /* As in the running program, the main thread owns the main context. Otherwise a file operation's thread
         * would take it over while waiting for its dialog, and draw from the wrong thread. */
        assert_true (MainContext.default ().acquire ());

        /* Start from empty folders each run */
        var home = Environment.get_home_dir ();
        assert_true ("home-" in home);
        remove_tree (File.new_for_path (home));
        DirUtils.create_with_parents (Path.build_filename (home, ".local", "share"), 0700);
        DirUtils.create_with_parents (Path.build_filename (home, ".config"), 0700);
        return true;
    }

    /* Up before GTK starts, as the bus's watcher must not inherit its drivers */
    private bool start_bus () {
        if (Environment.find_program_in_path ("dbus-daemon") == null) {
            return false;
        }

        /* up () clears the display */
        var display = Environment.get_variable ("DISPLAY");
        var wayland = Environment.get_variable ("WAYLAND_DISPLAY");
        bus = new TestDBus (TestDBusFlags.NONE);
        bus.up ();
        if (display != null) {
            Environment.set_variable ("DISPLAY", display, true);
        }
        if (wayland != null) {
            Environment.set_variable ("WAYLAND_DISPLAY", wayland, true);
        }
        Environment.set_variable ("DBUS_SYSTEM_BUS_ADDRESS", bus.get_bus_address (), true);
        return true;
    }

    public int run () {
        var result = Test.run ();
        if (bus != null) {
            /* Stopping the bus closes the shared connection, which must not end the process first */
            try {
                Bus.get_sync (BusType.SESSION).exit_on_close = false;
            } catch (IOError e) {
                error (e.message);
            }

            bus.stop ();
        }

        return result;
    }

    private class Case {
        private TestFunc? before;
        private TestFunc body;
        private TestFunc? after;

        public Case (owned TestFunc body, owned TestFunc? before, owned TestFunc? after) {
            this.body = (owned) body;
            this.before = (owned) before;
            this.after = (owned) after;
        }

        public void set_up (void* fixture) {
            scratched = new GenericArray<string> ();
            if (before != null) {
                before ();
            }
        }

        public void run (void* fixture) {
            body ();
        }

        public void tear_down (void* fixture) {
            close_window ();

            if (after != null) {
                after ();
            }

            reset_settings ();
            for (uint i = 0; i < scratched.length; i++) {
                remove_tree (File.new_for_path (scratched[i]));
            }

            scratched = null;
        }
    }

    /* A case with a fixture: `before` builds what it starts with; afterwards the window, bookmarks, settings and
     * scratch folders made for it are gone */
    public void add (TestSuite suite, string name, owned TestFunc body, owned TestFunc? before = null,
                     owned TestFunc? after = null) {
        if (cases == null) {
            cases = new GenericArray<Case> ();
        }

        var test_case = new Case ((owned) body, (owned) before, (owned) after);
        cases.add (test_case);
        suite.add (new TestCase (name, test_case.set_up, test_case.run, test_case.tear_down));
    }

    private void close_window () {
        if (Common.window == null) {
            return;
        }

        var bookmarks = Files.BookmarkList.get_instance ();
        var uris = new GenericArray<string> ();
        foreach (unowned var bookmark in bookmarks.list) {
            uris.add (bookmark.uri);
        }

        for (uint i = 0; i < uris.length; i++) {
            bookmarks.delete_items_with_uri (uris[i]);
        }

        /* Let the views' delayed updates (up to half a second) run before closing: some of them read the window and
         * the slot after they are gone, and crash */
        spin (1000);
        Common.window.quit ();
        Common.window = null;
        spin (300);
    }

    private void reset_settings () {
        foreach (unowned var id in new string[] { "preferences", "icon-view", "list-view", "column-view", "file-chooser" }) {
            var settings = new Settings ("io.elementary.files." + id);
            foreach (unowned var key in settings.settings_schema.list_keys ()) {
                settings.reset (key);
            }
        }
    }

    public void start_application () {
        app = new Files.Application ();
        app.set_flags (app.flags | ApplicationFlags.NON_UNIQUE);
        try {
            app.register ();
        } catch (Error e) {
            error (e.message);
        }

        GLib.Application.set_default (app);
    }

    public void remove_tree (File file) {
        try {
            if (file.query_file_type (FileQueryInfoFlags.NOFOLLOW_SYMLINKS) == FileType.DIRECTORY) {
                var children = file.enumerate_children ("standard::name", FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
                FileInfo? info;
                while ((info = children.next_file ()) != null) {
                    remove_tree (file.get_child (info.get_name ()));
                }
            }

            file.delete ();
        } catch (IOError.NOT_FOUND e) {
            /* Nothing to remove */
        } catch (Error e) {
            warning (e.message);
        }
    }

    public string scratch (string name = "files-test") {
        try {
            var dir = DirUtils.make_tmp ("XXXXXX");
            if (scratched != null) {
                scratched.add (dir);
            }

            var named = Path.build_filename (dir, name);
            DirUtils.create (named, 0700);
            return named;
        } catch (Error e) {
            error (e.message);
        }
    }

    public string write (string dir, string name, string contents = "data") {
        var path = Path.build_filename (dir, name);
        try {
            FileUtils.set_contents (path, contents);
        } catch (Error e) {
            error (e.message);
        }

        return path;
    }

    public string mkdir (string dir, string name) {
        var path = Path.build_filename (dir, name);
        DirUtils.create_with_parents (path, 0700);
        return path;
    }

    public string read (string path) {
        try {
            string contents;
            FileUtils.get_contents (path, out contents);
            return contents;
        } catch (Error e) {
            error (e.message);
        }
    }

    /* A copy is there before it is written, so wait for what it should hold */
    public void wait_contents (string path, string expected) {
        wait_until (() => exists (path) && read (path) == expected, "the contents of " + path);
    }

    public bool exists (string path) {
        return FileUtils.test (path, FileTest.EXISTS);
    }

    /* The first symlink in a folder */
    public string? find_link (string dir) {
        try {
            var folder = Dir.open (dir);
            string? name;
            while ((name = folder.read_name ()) != null) {
                var path = Path.build_filename (dir, name);
                if (FileUtils.test (path, FileTest.IS_SYMLINK)) {
                    return path;
                }
            }
        } catch (Error e) {
            error (e.message);
        }

        return null;
    }

    public delegate bool Condition ();

    /* Iterates the main loop until the condition holds; fails the test after ten seconds */
    public void wait_until (Condition condition, string what = "condition") {
        var deadline = get_monotonic_time () + 10 * TimeSpan.SECOND;
        while (!condition ()) {
            if (get_monotonic_time () > deadline) {
                error ("Timed out waiting for %s", what);
            }

            if (!MainContext.default ().iteration (false)) {
                Thread.usleep (2000);
            }
        }
    }

    public void spin (uint milliseconds = 150) {
        var deadline = get_monotonic_time () + milliseconds * TimeSpan.MILLISECOND;
        while (get_monotonic_time () < deadline) {
            if (!MainContext.default ().iteration (false)) {
                Thread.usleep (2000);
            }
        }
    }

    private void collect_into (Gtk.Widget widget, Type type, GenericArray<unowned Gtk.Widget> found) {
        if (widget.get_type ().is_a (type)) {
            found.add (widget);
        }

        for (var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
            collect_into (child, type, found);
        }
    }

    /* Every descendant of the given type, popovers included, in tree order */
    public GenericArray<unowned Gtk.Widget> find_all (Gtk.Widget root, Type type) {
        var found = new GenericArray<unowned Gtk.Widget> ();
        collect_into (root, type, found);
        return found;
    }

    /* The first one, preferring what is on screen */
    public T? find<T> (Gtk.Widget root) {
        var found = find_all (root, typeof (T));
        for (uint i = 0; i < found.length; i++) {
            if (found[i].get_mapped ()) {
                return (T) found[i];
            }
        }

        return found.length == 0 ? null : (T) found[0];
    }

    public Gtk.Window? find_toplevel (Type type) {
        foreach (unowned var widget in Gtk.Window.list_toplevels ()) {
            if (widget.visible && widget.get_type ().is_a (type)) {
                return (Gtk.Window) widget;
            }
        }

        return null;
    }

    public Gtk.Button? find_button (Gtk.Widget root, string label) {
        var buttons = find_all (root, typeof (Gtk.Button));
        Gtk.Button? hidden = null;
        for (uint i = 0; i < buttons.length; i++) {
            var button = (Gtk.Button) buttons[i];
            if (button.label != null && button.label.replace ("_", "") == label) {
                if (button.get_mapped ()) {
                    return button;
                }

                hidden = button;
            }
        }

        return hidden;
    }

    /* The text of every label on screen under a widget, one per line */
    public string label_text (Gtk.Widget root) {
        var text = new StringBuilder ();
        var labels = find_all (root, typeof (Gtk.Label));
        for (uint i = 0; i < labels.length; i++) {
            if (labels[i].get_mapped ()) {
                text.append (((Gtk.Label) labels[i]).label);
                text.append_c ('\n');
            }
        }

        return text.str;
    }

    /* The label of every item of a menu, in order, submenus and sections included */
    public string menu_labels (MenuModel model) {
        var labels = new StringBuilder ();
        for (int i = 0; i < model.get_n_items (); i++) {
            string label;
            if (model.get_item_attribute (i, Menu.ATTRIBUTE_LABEL, "s", out label)) {
                labels.append (label.replace ("__", "\x01").replace ("_", "").replace ("\x01", "_") + "\n");
            }

            foreach (unowned var link in new string[] { Menu.LINK_SECTION, Menu.LINK_SUBMENU }) {
                var child = model.get_item_link (i, link);
                if (child != null) {
                    labels.append (menu_labels (child));
                }
            }
        }

        return labels.str;
    }

    /* Chooses the item of a popover menu as a click on it would */
    public void choose (Gtk.PopoverMenu popover, string label) {
        string action;
        Variant? target;
        assert_true (find_item (popover.menu_model, label, out action, out target));
        assert_true (popover.activate_action_variant (action, target));
        popover.popdown ();
        spin ();
    }

    private bool find_item (MenuModel model, string wanted, out string action, out Variant? target) {
        action = "";
        target = null;
        for (int i = 0; i < model.get_n_items (); i++) {
            string label;
            if (model.get_item_attribute (i, Menu.ATTRIBUTE_LABEL, "s", out label) &&
                label.replace ("_", "") == wanted &&
                model.get_item_attribute (i, Menu.ATTRIBUTE_ACTION, "s", out action)) {

                target = model.get_item_attribute_value (i, Menu.ATTRIBUTE_TARGET, null);
                return true;
            }

            foreach (unowned var link in new string[] { Menu.LINK_SECTION, Menu.LINK_SUBMENU }) {
                var child = model.get_item_link (i, link);
                if (child != null && find_item (child, wanted, out action, out target)) {
                    return true;
                }
            }
        }

        return false;
    }

    /* Real keys and pointer, from the headless mutter of tests/run.sh, which names its bus here. Nothing else can
     * make events in GTK 4, so cases that need them are skipped where there is no such mutter. */
    public class Input {
        private const string NAME = "org.gnome.Mutter.RemoteDesktop";
        private static DBusConnection? connection;
        private static string session;

        public static bool start () {
            var address = Environment.get_variable ("FILES_TEST_INPUT_BUS");
            if (address == null) {
                Test.skip ("needs real input, which only tests/run.sh provides");
                return false;
            }

            if (connection != null) {
                return true;
            }

            try {
                connection = new DBusConnection.for_address_sync (
                    address,
                    DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION
                );
                connection.exit_on_close = false;
                var reply = connection.call_sync (NAME, "/org/gnome/Mutter/RemoteDesktop", NAME, "CreateSession", null,
                                                  new VariantType ("(o)"), DBusCallFlags.NONE, 10000);
                reply.get ("(o)", out session);
                notify ("Start", null);
            } catch (Error e) {
                error (e.message);
            }

            return true;
        }

        private static void notify (string method, Variant? args) {
            try {
                connection.call_sync (NAME, session, NAME + ".Session", method, args, null, DBusCallFlags.NONE, 10000);
            } catch (Error e) {
                error (e.message);
            }
        }

        public static void key_event (uint keyval, bool pressed) {
            notify ("NotifyKeyboardKeysym", new Variant ("(ub)", keyval, pressed));
            spin (20);
        }

        /* Presses and releases a key, with modifiers held */
        public static void key (uint keyval, Gdk.ModifierType state = 0) {
            uint[] held = {};
            if ((state & Gdk.ModifierType.CONTROL_MASK) != 0) {
                held += Gdk.Key.Control_L;
            }
            if ((state & Gdk.ModifierType.SHIFT_MASK) != 0) {
                held += Gdk.Key.Shift_L;
            }
            if ((state & Gdk.ModifierType.ALT_MASK) != 0) {
                held += Gdk.Key.Alt_L;
            }

            foreach (var modifier in held) {
                key_event (modifier, true);
            }
            key_event (keyval, true);
            key_event (keyval, false);
            foreach (var modifier in held) {
                key_event (modifier, false);
            }
            spin (100);
        }

        public static void type (string text) {
            for (int i = 0; i < text.length; i++) {
                key (text[i]);
            }
        }

        /* A Wayland client is not told where it is, so the window fills the monitor */
        public static void fill_screen (Gtk.Window window) {
            /* Not fullscreen, which would hide the header bar */
            window.maximize ();
            wait_until (() => window.get_width () == 1280 && window.get_height () == 800, "a window filling the screen");
            spin (300);
        }

        /* Moves the pointer to a point of a widget, its middle if x is negative */
        public static void move_to (Gtk.Widget widget, double x = -1, double y = -1) {
            Graphene.Point point = { x < 0 ? widget.get_width () / 2.0f : (float) x,
                                     x < 0 ? widget.get_height () / 2.0f : (float) y };
            Graphene.Point at;
            assert_true (widget.compute_point ((Gtk.Widget) widget.get_root (), point, out at));
            motion (-4000, -4000);
            motion (at.x, at.y);
        }

        public static void motion (double dx, double dy) {
            notify ("NotifyPointerMotionRelative", new Variant ("(dd)", dx, dy));
            spin (60);
        }

        public static void button (uint number, bool pressed) {
            /* BTN_LEFT, BTN_MIDDLE, BTN_RIGHT */
            int code = number == 1 ? 0x110 : number == 2 ? 0x112 : 0x111;
            notify ("NotifyPointerButton", new Variant ("(ib)", code, pressed));
            spin (60);
        }

        public static void click (Gtk.Widget widget, uint number = 1, double x = -1, double y = -1) {
            move_to (widget, x, y);
            button (number, true);
            button (number, false);
            spin (100);
        }
    }
}
