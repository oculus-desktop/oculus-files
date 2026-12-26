/* Shared by the behaviour tests: a bus of the test's own, a registered application, cases that clean up their scratch
 * folders, and waiting. */
[CCode (cname = "g_assert_cmpint", cheader_filename = "glib.h")]
extern void assert_cmpint64 (int64 n1, CompareOperator cmp, int64 n2);

namespace TestSupport {
    public Gtk.Application application;
    /* Never released: disposing of a TestDBus waits half a minute for the shared connection */
    private TestDBus bus;
    private GenericArray<string> scratched;
    private GenericArray<Case> cases;

    /* Returns false when there is no display or no dbus-daemon, so the caller can skip */
    public bool setup (ref unowned string[] args) {
        Test.init (ref args);
        Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
        if (Environment.find_program_in_path ("dbus-daemon") == null) {
            return false;
        }

        /* Up before GTK starts, as the bus's watcher must not inherit its drivers. up () clears the display. */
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

        if (!Gtk.init_check (ref args)) {
            bus.stop ();
            return false;
        }

        try {
            application = new Gtk.Application ("com.oculusdesktop.files.Test", ApplicationFlags.NON_UNIQUE);
            application.register ();
            GLib.Application.set_default (application);
        } catch (Error e) {
            error (e.message);
        }

        return true;
    }

    /* Removed when the case that made it ends */
    public string scratch () {
        try {
            var dir = DirUtils.make_tmp ("files-test-XXXXXX");
            if (scratched != null) {
                scratched.add (dir);
            }

            return dir;
        } catch (Error e) {
            error (e.message);
        }
    }

    private void remove_tree (File file) {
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
            /* The case removed it */
        } catch (Error e) {
            error (e.message);
        }
    }

    private class Case {
        private TestFunc body;

        public Case (owned TestFunc body) {
            this.body = (owned) body;
        }

        public void set_up (void* fixture) {
            scratched = new GenericArray<string> ();
        }

        public void run (void* fixture) {
            body ();
        }

        public void tear_down (void* fixture) {
            for (uint i = 0; i < scratched.length; i++) {
                remove_tree (File.new_for_path (scratched[i]));
            }

            scratched = null;
        }
    }

    /* A case whose scratch folders go with it */
    public void add (TestSuite suite, string name, owned TestFunc body) {
        if (cases == null) {
            cases = new GenericArray<Case> ();
        }

        var test_case = new Case ((owned) body);
        cases.add (test_case);
        suite.add (new TestCase (name, test_case.set_up, test_case.run, test_case.tear_down));
    }

    public int run () {
        var result = Test.run ();
        /* Stopping the bus closes the shared connection, which must not end the process first */
        try {
            Bus.get_sync (BusType.SESSION).exit_on_close = false;
        } catch (IOError e) {
            error (e.message);
        }

        bus.stop ();
        return result;
    }

    public File write (string dir, string name, string contents = "data") {
        var path = Path.build_filename (dir, name);
        try {
            FileUtils.set_contents (path, contents);
        } catch (Error e) {
            error (e.message);
        }

        return File.new_for_path (path);
    }

    public string read (File file) {
        try {
            string contents;
            FileUtils.get_contents (file.get_path (), out contents);
            return contents;
        } catch (Error e) {
            error (e.message);
        }
    }

    public delegate bool Condition ();

    /* Iterates the main loop until the condition holds; fails the test after five seconds */
    public void wait_until (Condition condition) {
        var deadline = get_monotonic_time () + 5 * TimeSpan.SECOND;
        while (!condition ()) {
            assert_cmpint64 (get_monotonic_time (), CompareOperator.LT, deadline);
            if (!MainContext.default ().iteration (false)) {
                Thread.usleep (2000);
            }
        }
    }

    public void spin (uint milliseconds) {
        var deadline = get_monotonic_time () + milliseconds * TimeSpan.MILLISECOND;
        while (get_monotonic_time () < deadline) {
            if (!MainContext.default ().iteration (false)) {
                Thread.usleep (2000);
            }
        }
    }
}
