/* The path bar: searching, typing a path with completion, and clicking the breadcrumbs */
string root;

Files.View.Chrome.LocationBar location_bar () {
    return Harness.find<Files.View.Chrome.LocationBar> (Common.window);
}

Marble.NavigationBar bar () {
    return Harness.find<Marble.NavigationBar> (location_bar ());
}

Marble.Breadcrumbs crumbs () {
    return Harness.find<Marble.Breadcrumbs> (location_bar ());
}

/* The names listed, headers included */
string listed () {
    var popover = bar ().suggestions;
    if (!popover.visible) {
        return "";
    }

    var text = new StringBuilder ();
    var labels = Harness.find_all (popover, typeof (Gtk.Label));
    for (uint i = 0; i < labels.length; i++) {
        text.append (((Gtk.Label) labels[i]).get_text ());
        text.append_c ('\n');
    }

    return text.str;
}

Gtk.Text entry () {
    Harness.wait_until (() => Common.window.get_focus () is Gtk.Text, "the entry of the path bar");
    return (Gtk.Text) Common.window.get_focus ();
}

void start_search (string term) {
    Common.visit (root);
    Harness.spin (300);
    Common.act ("find", new Variant.string (""));
    assert_true (location_bar ().editing);
    entry ().text = term;
}

void key (uint keyval, Gdk.ModifierType mods = 0) {
    Harness.Input.key (keyval, mods);
    Harness.spin (200);
}

void test_search_lists_matches () {
    Files.BookmarkList.get_instance ().insert_uri_at_end (
        File.new_for_path (Path.build_filename (root, "deep")).get_uri (), "Zebra crossing"
    );
    start_search ("zebra");
    Harness.wait_until (() => "my-zebra.txt" in listed () && "Zebra crossing" in listed (), "the matches");
    var text = listed ();
    assert_true ("In This Folder" in text);
    assert_true ("zebra.txt" in text);
    assert_true ("Below This Folder" in text);
    assert_true ("Bookmarks" in text);
    assert_false ("unrelated" in text);

    location_bar ().cancel ();
    Harness.wait_until (() => listed () == "", "the list closing");
    assert_false (location_bar ().editing);
}

void test_search_goes_to_result () {
    start_search ("zebra-pen");
    Harness.wait_until (() => "zebra-pen" in listed (), "the folder");
    Harness.spin (400);
    bar ().suggestion_move (1);
    bar ().suggestion_move (-1);
    bar ().suggestion_move (1);
    entry ().activate ();
    Harness.wait_until (() => Common.here () == Path.build_filename (root, "deep", "zebra-pen"), "the folder");
    Common.wait_loaded ();
    assert_false (location_bar ().editing);
}

void test_search_selects_a_file () {
    start_search ("my-zeb");
    Harness.wait_until (() => "my-zebra.txt" in listed (), "the file");
    Harness.spin (400);
    entry ().activate ();
    Harness.wait_until (() => Common.here () == Path.build_filename (root, "deep"), "the file's folder");
    Common.wait_loaded ();
    Harness.wait_until (() => Common.selection () == "my-zebra.txt", "the file selected");
}

/* More matches than are listed, and a term that changes while the folder is still being searched */
void test_search_many () {
    for (int i = 0; i < 14; i++) {
        Harness.write (root, "many-%02d".printf (i));
    }

    start_search ("man");
    entry ().text = "many";
    Harness.wait_until (() => "More Results" in listed (), "the ellipsis");
    assert_true ("many-00" in listed ());
    entry ().text = "many-13";
    Harness.wait_until (() => "many-13" in listed () && !("many-00" in listed ()), "the narrowed list");
    entry ().text = "";
    Harness.wait_until (() => listed () == "", "nothing for no term");
    location_bar ().cancel ();
}

void test_search_finds_nothing () {
    start_search ("qqqqqq");
    Harness.spin (800);
    assert_cmpstr (listed (), CompareOperator.EQ, "");
    location_bar ().cancel ();
}

/* Real keys move through the results and leave */
void test_search_keys () {
    if (!Harness.Input.start ()) {
        return;
    }

    start_search ("zebra");
    Harness.wait_until (() => "my-zebra.txt" in listed (), "the matches");
    Harness.spin (400);
    key (Gdk.Key.Down);
    key (Gdk.Key.Tab);
    key (Gdk.Key.Up);
    key (Gdk.Key.Tab, Gdk.ModifierType.SHIFT_MASK);
    assert_true (location_bar ().editing);
    key (Gdk.Key.Escape);
    Harness.wait_until (() => listed () == "", "the list closing");
    assert_false (location_bar ().editing);

    /* Alt and Return opens the match, not the folder */
    start_search ("qqqqqq");
    Harness.spin (400);
    key (Gdk.Key.Return, Gdk.ModifierType.ALT_MASK);
    assert_cmpstr (Common.here (), CompareOperator.EQ, root);
    location_bar ().cancel ();
}

void test_type_a_path () {
    Common.visit (root);
    Common.act ("edit-path");
    assert_cmpstr (entry ().text, CompareOperator.EQ, root);
    assert_false (bar ().searching);

    /* What would complete the name is offered */
    entry ().text = root + "/unrel";
    entry ().set_position (-1);
    Harness.wait_until (() => bar ().completion == "ated-folder", "the completion");
    entry ().text = root + "/unrelated-folder";
    entry ().activate ();
    Harness.wait_until (() => Common.here () == Path.build_filename (root, "unrelated-folder"), "the folder");
    Common.wait_loaded ();
    assert_false (location_bar ().editing);

    /* A path from here */
    Common.act ("edit-path");
    entry ().text = "../deep";
    entry ().activate ();
    Harness.wait_until (() => Common.here () == Path.build_filename (root, "deep"), "the relative folder");
    Common.wait_loaded ();
}

void test_path_keys () {
    if (!Harness.Input.start ()) {
        return;
    }

    var folder = Path.build_filename (root, "unrelated-folder");
    Common.visit (root);
    Common.act ("edit-path");
    entry ().text = root + "/unrel";
    entry ().set_position (-1);
    Harness.wait_until (() => bar ().completion == "ated-folder", "the completion");
    /* Tab takes the completion offered */
    key (Gdk.Key.Tab);
    assert_cmpstr (entry ().text.replace (root, ""), CompareOperator.EQ, "/unrelated-folder");
    key (Gdk.Key.Return);
    Harness.wait_until (() => Common.here () == folder, "the folder");
    Common.wait_loaded ();

    Common.act ("edit-path");
    entry ();
    key (Gdk.Key.Up, Gdk.ModifierType.CONTROL_MASK);
    assert_cmpstr (entry ().text, CompareOperator.EQ, File.new_for_path (root).get_uri ());
    key (Gdk.Key.Down, Gdk.ModifierType.CONTROL_MASK);
    assert_false (location_bar ().editing);
    assert_cmpstr (Common.here (), CompareOperator.EQ, folder);

    Common.act ("edit-path");
    entry ();
    key (Gdk.Key.Escape);
    assert_false (location_bar ().editing);
    assert_cmpstr (Common.here (), CompareOperator.EQ, folder);
}

int crumb_count_after (string uri) {
    location_bar ().set_display_path (uri);
    return crumbs ().n_crumbs;
}

/* Each crumb leads to its own folder, and places with their own name stand for the folders above them */
void test_crumb_paths () {
    var deep = Path.build_filename (root, "deep", "zebra-pen");
    Common.visit (deep);
    var n = crumbs ().n_crumbs;
    assert_cmpint (n, CompareOperator.GT, 2);
    assert_cmpstr (crumbs ().get_crumb (n - 1).name, CompareOperator.EQ, File.new_for_path (deep).get_uri ());
    assert_cmpstr (crumbs ().get_crumb (n - 2).name, CompareOperator.EQ,
                   File.new_for_path (Path.build_filename (root, "deep")).get_uri ());

    assert_cmpint (crumb_count_after ("sftp://server.invalid/a/b"), CompareOperator.GE, 2);
    assert_true (crumbs ().get_crumb (crumbs ().n_crumbs - 1).name.has_suffix ("/a/b"));
    assert_cmpint (crumb_count_after ("trash:///"), CompareOperator.EQ, 1);
    assert_cmpint (crumb_count_after ("recent:///"), CompareOperator.EQ, 1);
    assert_cmpint (crumb_count_after ("file:///"), CompareOperator.EQ, 1);
    /* The home folder shows what the bar can do instead, in the window being used */
    var trail = crumbs ();
    location_bar ().set_display_path (File.new_for_path (Environment.get_home_dir ()).get_uri ());
    assert_cmpint (trail.n_crumbs, CompareOperator.EQ, 1);
    if (Common.window.is_active) {
        assert_null (bar ().content);
    }

    location_bar ().set_display_path ("file:///usr/share");
    assert_true (bar ().content == trail);
}

void test_breadcrumb_signals () {
    var deep = Path.build_filename (root, "deep", "zebra-pen");
    var above = Path.build_filename (root, "deep");
    Common.visit (deep);
    Harness.spin (400);
    var index = crumbs ().n_crumbs - 2;

    var pages = Common.window.tab_view.n_pages;
    crumbs ().middle_clicked (index);
    Harness.wait_until (() => Common.window.tab_view.n_pages == pages + 1, "a tab from a middle click");
    Common.wait_loaded ();
    assert_cmpstr (Common.here (), CompareOperator.EQ, above);
    Common.act ("tab", new Variant.string ("CLOSE"));
    Common.wait_loaded ();
    Harness.spin (400);

    crumbs ().context_menu_requested (index, 5, 5);
    Harness.wait_until (() => crumb_menu () != null, "the menu of the crumb");
    var labels = Harness.menu_labels (crumb_menu ().menu_model);
    assert_true ("Open in New Tab\n" in labels);
    assert_true ("Open in New Window\n" in labels);
    /* The folders beside it */
    assert_true ("unrelated-folder\n" in labels);
    Harness.choose (crumb_menu (), "unrelated-folder");
    Harness.wait_until (() => Common.here () == Path.build_filename (root, "unrelated-folder"), "the sibling");
    Common.wait_loaded ();

    Common.visit (deep);
    Harness.spin (400);
    crumbs ().activated (index, 0);
    Harness.wait_until (() => Common.here () == above, "the crumb");
    Common.wait_loaded ();
}

Gtk.PopoverMenu? crumb_menu () {
    var popovers = Harness.find_all (location_bar (), typeof (Gtk.PopoverMenu));
    for (uint i = 0; i < popovers.length; i++) {
        if (popovers[i].visible) {
            return (Gtk.PopoverMenu) popovers[i];
        }
    }

    return null;
}

void test_breadcrumb_drop () {
    var deep = Path.build_filename (root, "deep", "zebra-pen");
    Common.visit (deep);
    Harness.spin (400);
    var index = crumbs ().n_crumbs - 2;
    var source = File.new_for_path (Path.build_filename (root, "nothing-here"));
    var all = Gdk.DragAction.COPY | Gdk.DragAction.MOVE | Gdk.DragAction.LINK;

    assert_cmpint (crumbs ().drop_hover (index, all, 1, 1, 0), CompareOperator.EQ, Gdk.DragAction.COPY);
    assert_cmpint (crumbs ().drop_hover (index, Gdk.DragAction.MOVE, 1, 1, 0), CompareOperator.EQ,
                   Gdk.DragAction.MOVE);
    assert_cmpint (crumbs ().drop_hover (index, Gdk.DragAction.ASK, 1, 1, 0), CompareOperator.EQ,
                   Gdk.DragAction.ASK);
    /* The root of the filesystem takes nothing */
    if (Posix.getuid () != 0) {
        assert_cmpint (crumbs ().drop_hover (0, all, 1, 1, 0), CompareOperator.EQ, 0);
    }

    var value = Value (typeof (Gdk.FileList));
    value.set_boxed (new Gdk.FileList.from_array ({ source }));
    assert_true (crumbs ().dropped (index, value, Gdk.DragAction.MOVE, 1, 1, 0));
    var moved = Path.build_filename (root, "deep", "nothing-here");
    Harness.wait_until (() => Harness.exists (moved) && !source.query_exists (), "the dropped file");
    assert_false (crumbs ().dropped (index, Value (typeof (string)), Gdk.DragAction.MOVE, 1, 1, 0));
}

void test_breadcrumb_click () {
    if (!Harness.Input.start ()) {
        return;
    }

    var deep = Path.build_filename (root, "deep", "zebra-pen");
    Common.visit (deep);
    Harness.spin (800);
    Harness.Input.fill_screen (Common.window);
    /* The first crumb is the root of the filesystem */
    Harness.Input.click (crumbs (), 1, 12, crumbs ().get_height () / 2);
    Harness.wait_until (() => Common.here () != deep, "the crumb");
    Common.wait_loaded ();
    assert_true (deep.has_prefix (Common.here ()));
}

/* A window on a folder of each case's own, with things to find below it */
void open_searched () {
    root = Harness.scratch ("searched");
    Harness.write (root, "zebra.txt");
    Harness.write (root, "nothing-here");
    Harness.mkdir (root, "unrelated-folder");
    var deep = Harness.mkdir (root, "deep");
    Harness.write (deep, "my-zebra.txt");
    Harness.mkdir (deep, "zebra-pen");
    Common.open (root, Files.ViewMode.LIST);
    Harness.spin (500);
}

int main (string[] args) {
    unowned string[] unowned_args = args;
    if (!Harness.setup (ref unowned_args)) {
        return 77;
    }

    Harness.start_application ();
    var suite = new TestSuite ("pathbar");
    Harness.add (suite, "search-lists-matches", test_search_lists_matches, open_searched);
    Harness.add (suite, "search-goes-to-result", test_search_goes_to_result, open_searched);
    Harness.add (suite, "search-selects-a-file", test_search_selects_a_file, open_searched);
    Harness.add (suite, "search-many", test_search_many, open_searched);
    Harness.add (suite, "search-finds-nothing", test_search_finds_nothing, open_searched);
    Harness.add (suite, "search-keys", test_search_keys, open_searched);
    Harness.add (suite, "type-a-path", test_type_a_path, open_searched);
    Harness.add (suite, "path-keys", test_path_keys, open_searched);
    Harness.add (suite, "crumb-paths", test_crumb_paths, open_searched);
    Harness.add (suite, "breadcrumb-signals", test_breadcrumb_signals, open_searched);
    Harness.add (suite, "breadcrumb-drop", test_breadcrumb_drop, open_searched);
    Harness.add (suite, "breadcrumb-click", test_breadcrumb_click, open_searched);
    TestSuite.get_root ().add_suite ((owned) suite);
    return Harness.run ();
}
