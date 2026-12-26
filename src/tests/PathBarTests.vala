/* The path bar: searching, typing a path with completion, and clicking the breadcrumbs */
string root;

Files.View.Chrome.BreadcrumbsEntry bar () {
    return Harness.find<Files.View.Chrome.BreadcrumbsEntry> (Common.window);
}

Files.View.Chrome.SearchResults results () {
    return Harness.find<Files.View.Chrome.SearchResults> (Common.window);
}

/* The names listed, headers included, without markup */
string listed () {
    var popover = results ();
    if (popover == null || !popover.visible) {
        return "";
    }

    var tree = Harness.find<Gtk.TreeView> (popover);
    var text = new StringBuilder ();
    tree.model.foreach ((model, path, iter) => {
        string name;
        model.get (iter, 0, out name);
        if (name != null) {
            string plain;
            try {
                Pango.parse_markup (name, -1, 0, null, out plain, null);
                text.append (plain);
                text.append_c ('\n');
            } catch (Error e) {
                error (e.message);
            }
        }

        return false;
    });

    return text.str;
}

void start_search (string term) {
    Common.visit (root);
    Harness.spin (300);
    Common.act ("find", new Variant.string (""));
    Harness.spin (300);
    /* With no window manager, focus does not come back to a bar that is still searching */
    if (!(Common.window.get_focus () is Gtk.Entry)) {
        bar ().grab_focus ();
    }

    Harness.wait_until (() => Common.window.get_focus () is Gtk.Entry, "the search entry");
    var entry = (Gtk.Entry) Common.window.get_focus ();
    entry.text = term;
}

void key (uint keyval, Gdk.ModifierType mods = 0) {
    Harness.send_key (Common.window.get_focus () ?? (Gtk.Widget) Common.window, keyval, mods);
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

    key (Gdk.Key.Escape);
    Harness.wait_until (() => listed () == "", "the list closing");
    assert_false (bar ().search_mode);
    assert_false (bar ().hide_breadcrumbs);
}

void test_search_goes_to_result () {
    start_search ("zebra-pen");
    Harness.wait_until (() => "zebra-pen" in listed (), "the folder");
    Harness.spin (400);
    key (Gdk.Key.Down);
    key (Gdk.Key.Up);
    key (Gdk.Key.Return);
    Harness.wait_until (() => Common.here () == Path.build_filename (root, "deep", "zebra-pen"), "the folder");
    Common.wait_loaded ();
}

void test_search_selects_a_file () {
    start_search ("my-zeb");
    Harness.wait_until (() => "my-zebra.txt" in listed (), "the file");
    Harness.spin (400);
    key (Gdk.Key.Return);
    Harness.wait_until (() => Common.here () == Path.build_filename (root, "deep"), "the file's folder");
    Common.wait_loaded ();
    Harness.wait_until (() => Common.selection () == "my-zebra.txt", "the file selected");
}

void test_search_finds_nothing () {
    start_search ("qqqqqq");
    Harness.spin (800);
    assert_cmpstr (listed (), CompareOperator.EQ, "");
    key (Gdk.Key.Escape);
}

void test_type_a_path () {
    Common.visit (root);
    Harness.spin (300);
    Common.act ("edit-path");
    Harness.wait_until (() => Common.window.get_focus () == bar (), "the entry");
    assert_cmpstr (bar ().text, CompareOperator.EQ, root);

    /* Tab takes the completion offered */
    bar ().text = root + "/unrel";
    bar ().set_position (-1);
    /* The folder is read before it can be offered */
    Harness.spin (800);
    key (Gdk.Key.Tab);
    assert_cmpstr (bar ().text, CompareOperator.EQ, root + "/unrelated-folder");

    bar ().activate ();
    Harness.wait_until (() => Common.here () == Path.build_filename (root, "unrelated-folder"), "the folder");
    Common.wait_loaded ();
    Harness.spin (300);

    Common.act ("edit-path");
    Harness.wait_until (() => Common.window.get_focus () == bar (), "the entry");
    key (Gdk.Key.Up, Gdk.ModifierType.CONTROL_MASK);
    assert_cmpstr (bar ().text, CompareOperator.EQ, File.new_for_path (root).get_uri ());
    key (Gdk.Key.Escape);
    Harness.spin (300);
    assert_cmpstr (Common.here (), CompareOperator.EQ, Path.build_filename (root, "unrelated-folder"));
}

void test_breadcrumb_click () {
    var deep = Path.build_filename (root, "deep", "zebra-pen");
    Common.visit (deep);
    Harness.spin (800);
    Common.view ().grab_focus ();
    Harness.spin (300);

    /* The first crumb is the root of the filesystem */
    Harness.click (bar (), Gdk.BUTTON_PRIMARY, 0, 45);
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
    Harness.add (suite, "search-finds-nothing", test_search_finds_nothing, open_searched);
    Harness.add (suite, "type-a-path", test_type_a_path, open_searched);
    Harness.add (suite, "breadcrumb-click", test_breadcrumb_click, open_searched);
    TestSuite.get_root ().add_suite ((owned) suite);
    return Harness.run ();
}
