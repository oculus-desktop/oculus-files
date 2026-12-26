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

        if (!Gtk.init_check (ref args)) {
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

        var container = widget as Gtk.Container;
        if (container != null) {
            container.forall ((child) => collect_into (child, type, found));
        }
    }

    /* Every descendant of the given type, in tree order */
    public GenericArray<unowned Gtk.Widget> find_all (Gtk.Widget root, Type type) {
        var found = new GenericArray<unowned Gtk.Widget> ();
        collect_into (root, type, found);
        return found;
    }

    public T? find<T> (Gtk.Widget root) {
        var found = find_all (root, typeof (T));
        return found.length == 0 ? null : (T) found[0];
    }

    public Gtk.Window? find_toplevel (Type type) {
        foreach (unowned var window in Gtk.Window.list_toplevels ()) {
            if (window.visible && window.get_type ().is_a (type)) {
                return window;
            }
        }

        return null;
    }

    public Gtk.Button? find_button (Gtk.Widget root, string label) {
        var buttons = find_all (root, typeof (Gtk.Button));
        for (uint i = 0; i < buttons.length; i++) {
            var button = (Gtk.Button) buttons[i];
            if (button.label != null && button.label.replace ("_", "") == label) {
                return button;
            }
        }

        return null;
    }

    /* The text of every label under a widget, one per line */
    public string label_text (Gtk.Widget root) {
        var text = new StringBuilder ();
        var labels = find_all (root, typeof (Gtk.Label));
        for (uint i = 0; i < labels.length; i++) {
            text.append (((Gtk.Label) labels[i]).label);
            text.append_c ('\n');
        }

        return text.str;
    }

    public void send_key (Gtk.Widget widget, uint keyval, Gdk.ModifierType state = 0) {
        var window = widget.get_toplevel ().get_window ();
        var seat = Gdk.Display.get_default ().get_default_seat ();
        Gdk.KeymapKey[] keys;
        Gdk.Keymap.get_for_display (Gdk.Display.get_default ()).get_entries_for_keyval (keyval, out keys);
        foreach (var type in new Gdk.EventType[] { Gdk.EventType.KEY_PRESS, Gdk.EventType.KEY_RELEASE }) {
            var event = new Gdk.Event (type);
            /* Freeing the event releases the window it names */
            window.@ref ();
            event.key.window = window;
            event.key.send_event = 1;
            event.key.time = Gdk.CURRENT_TIME;
            event.key.state = state;
            event.key.keyval = keyval;
            event.key.hardware_keycode = keys.length > 0 ? (uint16) keys[0].keycode : 0;
            event.set_device (seat.get_keyboard ());
            Gtk.main_do_event (event);
        }
    }

    /* Presses and releases a pointer button over a widget, at (x, y) within it or else in its middle */
    public void click (Gtk.Widget widget, uint button = 1, Gdk.ModifierType state = 0, int x = -1, int y = -1) {
        var window = widget.get_window ();
        Gtk.Allocation allocation;
        widget.get_allocation (out allocation);
        /* A widget without its own window draws into its parent's, offset by its allocation */
        var own = !widget.get_has_window ();
        /* An entry takes the pointer through an input window of its own */
        var inputs = window.get_children_with_user_data (widget);
        if (own && inputs.length () > 0) {
            window = inputs.data;
            own = false;
        }

        double at_x = (x < 0 ? allocation.width / 2 : x) + (own ? allocation.x : 0);
        double at_y = (y < 0 ? allocation.height / 2 : y) + (own ? allocation.y : 0);
        int origin_x, origin_y;
        window.get_origin (out origin_x, out origin_y);
        var seat = Gdk.Display.get_default ().get_default_seat ();
        var time = (uint32) (get_monotonic_time () / 1000);
        foreach (var type in new Gdk.EventType[] { Gdk.EventType.BUTTON_PRESS, Gdk.EventType.BUTTON_RELEASE }) {
            var event = new Gdk.Event (type);
            window.@ref ();
            event.button.window = window;
            event.button.send_event = 1;
            event.button.time = time++;
            event.button.x = at_x;
            event.button.y = at_y;
            event.button.x_root = origin_x + at_x;
            event.button.y_root = origin_y + at_y;
            event.button.button = button;
            event.button.state = state;
            event.set_device (seat.get_pointer ());
            Gtk.main_do_event (event);
        }
    }
}
