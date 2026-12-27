/* A Files window on a scratch folder, driven through its actions */
using Common;

string root;

/* CI runs the tests as root, which the tabs say */
string tab_title (string name) {
    return Posix.getuid () == 0 ? name + " (as Administrator)" : name;
}

void test_opens_folder () {
    open (root, Files.ViewMode.ICON);

    assert_cmpint (window.tab_view.n_pages, CompareOperator.EQ, 1);
    assert_cmpstr (here (), CompareOperator.EQ, root);
    assert_cmpint (container ().view_mode, CompareOperator.EQ, Files.ViewMode.ICON);
    assert_cmpstr (window.tab_view.selected_page.title, CompareOperator.EQ, tab_title ("project"));
    assert_cmpuint (view ().model.get_length (), CompareOperator.EQ, 3);
}

void test_navigation () {
    open (root, Files.ViewMode.ICON);
    var sub = Path.build_filename (root, "sub");
    window.uri_path_change_request (File.new_for_path (sub).get_uri ());
    Harness.wait_until (() => here () == sub, "sub folder");
    wait_loaded ();
    assert_true (container ().can_go_back);

    act ("back", new Variant.int32 (1));
    Harness.wait_until (() => here () == root, "going back");
    wait_loaded ();
    assert_true (container ().can_go_forward);
    /* The folder left is selected again */
    unowned var selected = container ().view.get_selected_files ();
    assert_cmpuint (selected.length (), CompareOperator.EQ, 1);
    assert_cmpstr (selected.data.basename, CompareOperator.EQ, "sub");

    act ("forward", new Variant.int32 (1));
    Harness.wait_until (() => here () == sub, "going forward");
    wait_loaded ();

    act ("go-to", new Variant.string ("UP"));
    Harness.wait_until (() => here () == root, "going up");
    wait_loaded ();

    act ("go-to", new Variant.string ("HOME"));
    Harness.wait_until (() => here () == Environment.get_home_dir (), "going home");
    wait_loaded ();

    act ("go-to", new Variant.string ("ROOT"));
    Harness.wait_until (() => here () == "/", "going to the root");
    wait_loaded ();

    window.uri_path_change_request (File.new_for_path (root).get_uri ());
    Harness.wait_until (() => here () == root, "returning");
    wait_loaded ();
}

void test_view_modes () {
    open (root, Files.ViewMode.ICON);
    Files.ViewMode[] modes = { Files.ViewMode.LIST, Files.ViewMode.MILLER_COLUMNS, Files.ViewMode.ICON };
    foreach (var mode in modes) {
        act ("view-mode", new Variant.uint32 (mode));
        wait_loaded ();
        assert_cmpint (container ().view_mode, CompareOperator.EQ, mode);
        assert_cmpstr (here (), CompareOperator.EQ, root);
    }

    var settings = new Settings ("io.elementary.files.preferences");
    assert_cmpint (settings.get_enum ("default-viewmode"), CompareOperator.EQ, Files.ViewMode.ICON);
}

void test_tabs () {
    open (root, Files.ViewMode.ICON);
    act ("tab", new Variant.string ("NEW"));
    Harness.wait_until (() => window.tab_view.n_pages == 2, "a new tab");
    wait_loaded ();
    assert_cmpstr (here (), CompareOperator.EQ, Environment.get_home_dir ());

    act ("tab", new Variant.string ("PREVIOUS"));
    assert_cmpstr (here (), CompareOperator.EQ, root);
    act ("tab", new Variant.string ("NEXT"));
    assert_cmpstr (here (), CompareOperator.EQ, Environment.get_home_dir ());

    act ("tab", new Variant.string ("CLOSE"));
    Harness.wait_until (() => window.tab_view.n_pages == 1, "the tab to close");
    assert_cmpstr (here (), CompareOperator.EQ, root);

    act ("tab", new Variant.string ("TAB"));
    Harness.wait_until (() => window.tab_view.n_pages == 2, "a duplicate tab");
    wait_loaded ();
    assert_cmpstr (here (), CompareOperator.EQ, root);

    /* Folders with the same name get told apart */
    var other = Harness.mkdir (Path.build_filename (root, "sub"), "project");
    window.uri_path_change_request (File.new_for_path (other).get_uri ());
    Harness.wait_until (() => here () == other, "the other project folder");
    wait_loaded ();
    var first = window.tab_view.get_nth_page (0).title;
    var second = window.tab_view.get_nth_page (1).title;
    assert_cmpstr (first, CompareOperator.NE, second);
    assert_true (first.contains ("project"));
    assert_true (second.contains ("project"));

    act ("tab", new Variant.string ("CLOSE"));
    Harness.wait_until (() => window.tab_view.n_pages == 1, "the tab to close");
    /* A closed tab can be brought back */
    act ("tabhistory-restore", new Variant.string (File.new_for_path (other).get_uri ()));
    Harness.wait_until (() => window.tab_view.n_pages == 2, "the closed tab to return");
    wait_loaded ();
    assert_cmpstr (here (), CompareOperator.EQ, other);

    /* The tab menu acts on the tab it was opened on */
    window.tab_view.setup_menu (window.tab_view.get_nth_page (0));
    act ("tabmenu-duplicate");
    Harness.wait_until (() => window.tab_view.n_pages == 3, "duplicating from the tab menu");
    wait_loaded ();
    assert_cmpstr (here (), CompareOperator.EQ, root);
    window.tab_view.setup_menu (window.tab_view.get_nth_page (0));
    act ("tabmenu-close-others");
    Harness.wait_until (() => window.tab_view.n_pages == 1, "closing the other tabs");
    assert_cmpstr (here (), CompareOperator.EQ, root);
    act ("tab", new Variant.string ("NEW"));
    Harness.wait_until (() => window.tab_view.n_pages == 2, "a new tab");
    wait_loaded ();
    window.tab_view.setup_menu (window.tab_view.get_nth_page (0));
    act ("tabmenu-close-end");
    Harness.wait_until (() => window.tab_view.n_pages == 1, "closing tabs to the right");
    assert_cmpstr (here (), CompareOperator.EQ, root);
    Harness.spin ();
}

/* Keys must work in the folder gone to, without anything having been clicked first */
void test_focus_follows () {
    var other = Harness.mkdir (root, "sub2");
    Harness.write (other, "inside");
    foreach (var mode in new Files.ViewMode[] { Files.ViewMode.ICON, Files.ViewMode.LIST, Files.ViewMode.MILLER_COLUMNS }) {
        open (root, mode);
        foreach (var path in new string[] { other, root }) {
            visit (path);
            Harness.wait_until (() => {
                var focus = window.get_focus ();
                return focus != null && focus.is_ancestor (view ());
            }, "the view of %s to have the keyboard".printf (path));
        }
    }
}

/* Closes the window with work still waiting in its views, then lets all of it come due */
void close_window_now () {
    window.quit ();
    window = null;
    Harness.spin (800);
}

void test_close_while_busy () {
    foreach (var mode in new Files.ViewMode[] { Files.ViewMode.ICON, Files.ViewMode.LIST, Files.ViewMode.MILLER_COLUMNS }) {
        foreach (var delay in new uint[] { 0, 150 }) {
            window = new Files.View.Window (Harness.app);
            window.open_tabs.begin ({ File.new_for_path (root) }, mode, false);
            Harness.wait_until (() => window.tab_view.n_pages == 1, "the tab");
            Harness.spin (delay);
            close_window_now ();
        }

        foreach (var delay in new uint[] { 0, 120 }) {
            open (root, mode);
            select (root, { "alpha.txt" });
            view_action ("selection", "rename");
            Harness.spin (delay);
            close_window_now ();
        }

        foreach (var delay in new uint[] { 30 }) {
            open (root, mode);
            Harness.write (root, "gamma%u.txt".printf (delay), "g");
            Harness.spin (delay);
            close_window_now ();
            Harness.write (root, "delta%u.txt".printf (delay), "d");
            Harness.spin (400);
        }
    }
}

/* A folder of each case's own to open */
void make_project () {
    root = Harness.scratch ("project");
    Harness.write (root, "alpha.txt", "alpha");
    Harness.write (root, "beta.txt", "beta");
    Harness.mkdir (root, "sub");
}

void main_window_tests () {
    var suite = new TestSuite ("window");
    Harness.add (suite, "opens-folder", test_opens_folder, make_project);
    Harness.add (suite, "navigation", test_navigation, make_project);
    Harness.add (suite, "focus-follows", test_focus_follows, make_project);
    Harness.add (suite, "view-modes", test_view_modes, make_project);
    Harness.add (suite, "tabs", test_tabs, make_project);
    Harness.add (suite, "close-while-busy", test_close_while_busy, make_project);
    TestSuite.get_root ().add_suite ((owned) suite);
}

int main (string[] args) {
    unowned string[] unowned_args = args;
    if (!Harness.setup (ref unowned_args)) {
        return 77;
    }

    Harness.start_application ();
    main_window_tests ();
    return Harness.run ();
}
