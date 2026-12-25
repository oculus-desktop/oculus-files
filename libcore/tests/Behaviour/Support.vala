/* Shared by the behaviour tests: a registered application, scratch folders and waiting. */
[CCode (cname = "g_assert_cmpint", cheader_filename = "glib.h")]
extern void assert_cmpint64 (int64 n1, CompareOperator cmp, int64 n2);

namespace TestSupport {
    public Gtk.Application application;

    /* Returns false when there is no display, so the caller can skip */
    public bool setup (ref unowned string[] args) {
        Test.init (ref args);
        Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
        if (!Gtk.init_check (ref args)) {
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

    public string scratch () {
        try {
            return DirUtils.make_tmp ("files-test-XXXXXX");
        } catch (Error e) {
            error (e.message);
        }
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
