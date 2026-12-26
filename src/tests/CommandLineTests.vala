/* The program's command line. Each run is a subprocess: an application registers and runs once in a process. */

/* Runs the program in this process with the given arguments; only a subprocess may do this */
int run (Files.Application app, string[] args) {
    string[] argv = { "com.oculusdesktop.files" };
    foreach (var arg in args) {
        argv += arg;
    }

    return app.run (argv);
}

/* An administrator must have come through pkexec */
void as_allowed_user () {
    Environment.set_variable ("PKEXEC_UID", "1000", true);
}

/* Quits once the check has passed */
void quit_when (Files.Application app, owned Harness.Condition check) {
    var deadline = get_monotonic_time () + 20 * TimeSpan.SECOND;
    Timeout.add (50, () => {
        if (check ()) {
            app.quit ();
            return Source.REMOVE;
        }

        assert_true (get_monotonic_time () < deadline);
        return Source.CONTINUE;
    });
}

void test_version () {
    if (Test.subprocess ()) {
        assert_cmpint (run (new Files.Application (), { "--version" }), CompareOperator.EQ, 0);
        return;
    }

    Test.trap_subprocess (null, 0, 0);
    Test.trap_assert_passed ();
    Test.trap_assert_stdout ("*com.oculusdesktop.files *");
}

void test_sudo_refused () {
    if (Posix.getuid () != 0) {
        Test.skip ("Only an administrator is turned away");
        return;
    }

    if (Test.subprocess ()) {
        Environment.unset_variable ("PKEXEC_UID");
        assert_cmpint (run (new Files.Application (), {}), CompareOperator.EQ, 1);
        return;
    }

    Test.trap_subprocess (null, 0, 0);
    Test.trap_assert_passed ();
    Test.trap_assert_stderr ("*using sudo is not possible*");
}

void test_quit_with_uris () {
    if (Test.subprocess ()) {
        as_allowed_user ();
        assert_cmpint (run (new Files.Application (), { "--quit", "/" }), CompareOperator.EQ, 1);
        return;
    }

    Test.trap_subprocess (null, 0, 0);
    Test.trap_assert_passed ();
    Test.trap_assert_stderr ("*--quit cannot be used with URIs.*");
}

void test_quit_with_nothing_running () {
    if (Test.subprocess ()) {
        as_allowed_user ();
        var app = new Files.Application ();
        assert_cmpint (run (app, { "--quit" }), CompareOperator.EQ, 0);
        assert_cmpuint (app.get_windows ().length (), CompareOperator.EQ, 0);
        return;
    }

    Test.trap_subprocess (null, 0, 0);
    Test.trap_assert_passed ();
}

const int N_FOLDERS = 48;

void test_opens_locations () {
    if (Test.subprocess ()) {
        as_allowed_user ();
        var folder = Harness.scratch ("opened");
        /* Enough that their details do not arrive in the order they were asked for */
        string[] args = { "--new-window" };
        for (int i = 0; i < N_FOLDERS; i++) {
            args += "folder-%02d".printf (i);
            Harness.mkdir (folder, args[i + 1]);
        }

        Environment.set_current_dir (folder);
        var app = new Files.Application ();
        /* Relative to the folder the program was started in */
        quit_when (app, () => {
            var window = app.active_window as Files.View.Window;
            if (window == null || window.tab_view.n_pages < N_FOLDERS) {
                return false;
            }

            for (int i = 0; i < window.tab_view.n_pages; i++) {
                var tab = (Files.View.ViewContainer) window.tab_view.get_nth_page (i).child;
                if (tab.location == null || tab.is_loading) {
                    return false;
                }

                assert_cmpstr (tab.location.get_path (), CompareOperator.EQ, Path.build_filename (folder, args[i + 1]));
            }

            return true;
        });
        assert_cmpint (run (app, args), CompareOperator.EQ, 0);
        return;
    }

    Test.trap_subprocess (null, 60 * 1000 * 1000, 0);
    Test.trap_assert_passed ();
}

void test_serves_dialogs () {
    if (Test.subprocess ()) {
        as_allowed_user ();
        var app = new Files.Application ();
        var served = false;
        Bus.watch_name (
            BusType.SESSION, Files.FileChooserPortal.BUS_NAME, BusNameWatcherFlags.NONE,
            () => { served = true; }, null
        );
        quit_when (app, () => served);
        assert_cmpint (run (app, { "--portal", "--replace" }), CompareOperator.EQ, 0);
        assert_true (served);
        /* A dialog process opens no file manager window and needs no quit action */
        assert_false (app.has_action ("quit"));
        return;
    }

    Test.trap_subprocess (null, 60 * 1000 * 1000, 0);
    Test.trap_assert_passed ();
}

int main (string[] args) {
    unowned string[] unowned_args = args;
    if (!Harness.setup (ref unowned_args)) {
        return 77;
    }

    Test.add_func ("/command-line/version", test_version);
    Test.add_func ("/command-line/sudo-refused", test_sudo_refused);
    Test.add_func ("/command-line/quit-with-uris", test_quit_with_uris);
    Test.add_func ("/command-line/quit-with-nothing-running", test_quit_with_nothing_running);
    Test.add_func ("/command-line/opens-locations", test_opens_locations);
    Test.add_func ("/command-line/serves-dialogs", test_serves_dialogs);
    return Harness.run ();
}
