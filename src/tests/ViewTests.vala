/* Selecting, sorting, zooming, hiding and editing files in each of the three views */
using Common;

string root;

const Files.ViewMode[] MODES = { Files.ViewMode.ICON, Files.ViewMode.LIST, Files.ViewMode.MILLER_COLUMNS };

/* A fresh folder for a test that changes files */
string folder (string name) {
    var dir = Harness.scratch (name);
    Harness.write (dir, "one.txt", "1");
    Harness.write (dir, "two.txt", "22");
    Harness.write (dir, "three.log", "333");
    Harness.mkdir (dir, "child");
    Harness.write (dir, ".secret", "hidden");
    return dir;
}

uint shown () {
    return (uint) slot ().displayed_files_count;
}

/* The names listed in the view, which follows changes (the slot only counts them when it loads) */
string listed () {
    view ().select_all ();
    var names = selection ();
    view ().unselect_all ();
    return names;
}

void test_selection () {
    foreach (var mode in MODES) {
        open (root, mode);
        view ().unselect_all ();
        assert_cmpstr (selection (), CompareOperator.EQ, "");

        view_action ("common", "select-all");
        /* Select all is only offered with a selection, so select through the view */
        view ().select_all ();
        assert_cmpstr (selection (), CompareOperator.EQ, "child one.txt three.log two.txt");

        view_action ("selection", "invert-selection");
        assert_cmpstr (selection (), CompareOperator.EQ, "");

        select (root, { "one.txt", "two.txt" });
        assert_cmpstr (selection (), CompareOperator.EQ, "one.txt two.txt");
        view_action ("selection", "invert-selection");
        assert_cmpstr (selection (), CompareOperator.EQ, "child three.log");

        view_action ("common", "select-all");
        Harness.spin ();
        assert_cmpstr (selection (), CompareOperator.EQ, "child one.txt three.log two.txt");
        view_action ("common", "select-all");
        Harness.spin ();
        assert_cmpstr (selection (), CompareOperator.EQ, "");

        select (root, { "two.txt" });
        Harness.send_key (window.get_focus (), Gdk.Key.Escape);
        Harness.spin ();
        assert_cmpstr (selection (), CompareOperator.EQ, "");
    }
}

void test_hidden_files () {
    var settings = new Settings ("io.elementary.files.preferences");
    foreach (var mode in MODES) {
        open (root, mode);
        assert_cmpuint (shown (), CompareOperator.EQ, 4);
        settings.set_boolean ("show-hiddenfiles", true);
        Harness.wait_until (() => shown () == 5, "hidden files to show");
        settings.set_boolean ("show-hiddenfiles", false);
        Harness.wait_until (() => shown () == 4, "hidden files to go");
        Harness.spin ();
    }

    var hidden_only = Harness.scratch ("hidden-only");
    Harness.write (hidden_only, ".one");
    open (hidden_only, Files.ViewMode.LIST);
    var show = Harness.find_button (view (), "Show");
    assert_nonnull (show);
    assert_true (show.visible);
    show.clicked ();
    Harness.wait_until (() => shown () == 1, "hidden files to show");
    show.clicked ();
    Harness.wait_until (() => shown () == 0, "hidden files to go");
}

void test_empty_folder () {
    var empty = Harness.scratch ("empty");
    foreach (var mode in MODES) {
        open (empty, mode);
        Harness.spin (400);
        assert_cmpstr (slot ().get_empty_message (), CompareOperator.EQ, "This Folder does not contain any files");
        assert_true (slot ().get_empty_message () in Harness.label_text (view ()));
    }
}

void test_outside_changes () {
    foreach (var mode in MODES) {
        var dir = folder ("watched");
        open (dir, mode);
        assert_cmpstr (listed (), CompareOperator.EQ, "child one.txt three.log two.txt");
        /* Written through a temporary file which is renamed, as many programs save: only the result is listed */
        Harness.write (dir, "arrived.txt");
        Harness.spin (800);
        assert_cmpstr (listed (), CompareOperator.EQ, "arrived.txt child one.txt three.log two.txt");
        FileUtils.unlink (Path.build_filename (dir, "arrived.txt"));
        FileUtils.unlink (Path.build_filename (dir, "one.txt"));
        Harness.wait_until (() => listed () == "child three.log two.txt", "the files to go");
        DirUtils.remove (Path.build_filename (dir, "child"));
        Harness.wait_until (() => listed () == "three.log two.txt", "the folder to go");
    }
}

void test_reload () {
    foreach (var mode in MODES) {
        var dir = folder ("reloaded");
        open (dir, mode);
        select (dir, { "two.txt" });
        act ("refresh");
        Harness.spin (300);
        wait_loaded ();
        assert_cmpuint (shown (), CompareOperator.EQ, 4);
        assert_cmpstr (selection (), CompareOperator.EQ, "two.txt");
    }
}

/* A tab showing a folder moves up when another tab sees it deleted */
void test_folder_deleted () {
    var parent = Harness.scratch ("parent");
    var doomed = Harness.mkdir (parent, "doomed");
    Harness.write (doomed, "file");
    open (parent, Files.ViewMode.ICON);
    act ("tab", new Variant.string ("TAB"));
    Harness.wait_until (() => window.tab_view.n_pages == 2, "a second tab");
    wait_loaded ();
    visit (doomed);
    Harness.spin (500);
    Harness.remove_tree (File.new_for_path (doomed));
    Harness.wait_until (() => here () == parent, "going up from a deleted folder");
    wait_loaded ();
    act ("tab", new Variant.string ("CLOSE"));
    Harness.wait_until (() => window.tab_view.n_pages == 1, "the tab to close");
    Harness.spin (400);
}

void test_zoom () {
    foreach (var mode in MODES) {
        open (root, mode);
        act ("zoom", new Variant.string ("ZOOM_NORMAL"));
        var normal = view ().icon_size;
        act ("zoom", new Variant.string ("ZOOM_IN"));
        assert_cmpint (view ().icon_size, CompareOperator.GT, normal);
        act ("zoom", new Variant.string ("ZOOM_OUT"));
        assert_cmpint (view ().icon_size, CompareOperator.EQ, normal);
        for (int i = 0; i < 12; i++) {
            act ("zoom", new Variant.string ("ZOOM_OUT"));
        }

        var smallest = view ().icon_size;
        assert_cmpint (smallest, CompareOperator.LT, normal);
        for (int i = 0; i < 12; i++) {
            act ("zoom", new Variant.string ("ZOOM_IN"));
        }

        assert_cmpint (view ().icon_size, CompareOperator.GT, normal);
        act ("zoom", new Variant.string ("ZOOM_NORMAL"));
        Harness.spin ();
    }
}

/* File names in the order the view shows them */
string order () {
    view ().select_all ();
    var names = new StringBuilder ();
    foreach (unowned var file in view ().get_selected_files ()) {
        /* The icon view lists its selection from the bottom up */
        if (container ().view_mode == Files.ViewMode.ICON) {
            names.prepend (file.basename + " ");
        } else {
            names.append (file.basename + " ");
        }
    }

    view ().unselect_all ();
    return names.str.strip ();
}

void test_sorting () {
    var dir = folder ("sorted");
    foreach (var mode in MODES) {
        open (dir, mode);
        view_action ("background", "sort-by", new Variant.string ("name"));
        assert_cmpstr (order (), CompareOperator.EQ, "child one.txt three.log two.txt");
        view_action ("background", "reverse");
        assert_cmpstr (order (), CompareOperator.EQ, "child two.txt three.log one.txt");
        view_action ("background", "reverse");
        view_action ("background", "sort-by", new Variant.string ("size"));
        /* By size the largest comes first */
        assert_cmpstr (order (), CompareOperator.EQ, "child three.log two.txt one.txt");
        view_action ("background", "sort-by", new Variant.string ("name"));

        var settings = new Settings ("io.elementary.files.preferences");
        settings.set_boolean ("sort-directories-first", false);
        Harness.spin ();
        assert_cmpstr (order (), CompareOperator.EQ, "child one.txt three.log two.txt");
        settings.set_boolean ("sort-directories-first", true);
        Harness.spin ();
    }
}

void test_copy_paste () {
    var clipboard = Harness.app.get_clipboard_manager ();
    foreach (var mode in MODES) {
        var dir = folder ("copying");
        open (dir, mode);
        select (dir, { "one.txt" });
        view_action ("common", "copy");
        Harness.wait_until (() => clipboard.can_paste, "the clipboard");
        assert_true (clipboard.has_file (Files.File.get_by_uri (
            File.new_for_path (Path.build_filename (dir, "one.txt")).get_uri ()
        )));

        /* Into the selected folder */
        select (dir, { "child" });
        view_action ("common", "paste-into");
        var copy = Path.build_filename (dir, "child", "one.txt");
        Harness.wait_until (() => Harness.exists (copy), "the pasted copy");
        Harness.wait_contents (copy, "1");

        /* Cut moves */
        select (dir, { "two.txt" });
        view_action ("selection", "cut");
        Harness.spin ();
        visit (Path.build_filename (dir, "child"));
        view_action ("common", "paste");
        var moved = Path.build_filename (dir, "child", "two.txt");
        Harness.wait_until (() => Harness.exists (moved), "the moved file");
        Harness.wait_until (() => !Harness.exists (Path.build_filename (dir, "two.txt")), "the original to go");

        /* Links */
        visit (dir);
        select (dir, { "three.log" });
        view_action ("common", "copy-link");
        Harness.spin ();
        visit (Path.build_filename (dir, "child"));
        view_action ("common", "paste");
        Harness.wait_until (
            () => Harness.find_link (Path.build_filename (dir, "child")) != null, "the pasted link"
        );
        assert_cmpstr (FileUtils.read_link (Harness.find_link (Path.build_filename (dir, "child"))), CompareOperator.EQ, Path.build_filename (dir, "three.log"));
        Harness.spin (400);
    }
}

uint entries (string dir) {
    uint count = 0;
    try {
        var folder = Dir.open (dir);
        while (folder.read_name () != null) {
            count++;
        }
    } catch (Error e) {
        error (e.message);
    }

    return count;
}

void test_new_and_rename () {
    foreach (var mode in MODES) {
        var dir = folder ("renaming");
        open (dir, mode);
        view_action ("background", "new", new Variant.string ("FOLDER"));
        var made = Path.build_filename (dir, "untitled folder");
        Harness.wait_until (() => Harness.exists (made) && view ().renaming, "a folder to name");
        type_name ("music");
        var named = Path.build_filename (dir, "music");
        Harness.wait_until (() => Harness.exists (named), "the folder to be named");
        assert_false (Harness.exists (made));
        Harness.wait_until (() => !view ().renaming, "renaming to end");
        Harness.spin (400);

        view_action ("background", "new", new Variant.string ("FILE"));
        Harness.wait_until (() => Harness.find<Files.AbstractEditableLabel> (view ()) != null, "a file to name");
        Harness.spin (100);
        Harness.send_key (window.get_focus (), Gdk.Key.Escape);
        Harness.wait_until (() => !view ().renaming, "renaming to end");
        Harness.spin (400);
        /* The new file keeps the name it was given */
        assert_cmpuint (entries (dir), CompareOperator.EQ, 7);

        select (dir, { "one.txt" });
        view_action ("selection", "rename");
        Harness.wait_until (() => view ().renaming, "renaming");
        type_name ("uno.txt");
        Harness.wait_until (() => Harness.exists (Path.build_filename (dir, "uno.txt")), "the new name");
        assert_cmpstr (Harness.read (Path.build_filename (dir, "uno.txt")), CompareOperator.EQ, "1");
        Harness.spin (400);

        /* Ctrl+Z gives it the old name again */
        act ("undo");
        Harness.wait_until (() => Harness.exists (Path.build_filename (dir, "one.txt")), "undo");
        Harness.spin (400);
        act ("redo");
        Harness.wait_until (() => Harness.exists (Path.build_filename (dir, "uno.txt")), "redo");
        Harness.spin (400);
    }
}

/* Types a new name into the label being edited and presses Enter */
void type_name (string name) {
    /* The label appears once the view has scrolled to the file */
    Harness.wait_until (() => Harness.find<Files.AbstractEditableLabel> (view ()) != null, "the name to be edited");
    Harness.spin (100);
    var label = Harness.find<Files.AbstractEditableLabel> (view ());
    var text_view = window.get_focus () as Gtk.TextView;
    if (text_view != null) {
        text_view.buffer.text = name;
    } else {
        label.set_text (name);
    }

    Harness.send_key (window.get_focus (), Gdk.Key.Return);
    Harness.spin ();
}

void test_templates () {
    /* "New from template" copies the template into the folder and asks for its name */
    var templates = Harness.mkdir (Environment.get_home_dir (), "Templates");
    var template = Harness.write (templates, "letter.odt", "Dear");
    var dir = Harness.scratch ("from-template");
    open (dir, Files.ViewMode.ICON);
    view_action ("background", "create-from", new Variant.string (template));
    var made = Path.build_filename (dir, "Untitled letter.odt");
    Harness.wait_until (() => Harness.exists (made), "the file from the template");
    Harness.wait_contents (made, "Dear");
    Harness.wait_until (() => Harness.find<Files.AbstractEditableLabel> (view ()) != null, "naming it");
    Harness.spin (100);
    Harness.send_key (window.get_focus (), Gdk.Key.Escape);
    Harness.spin (400);
}

void test_delete () {
    foreach (var mode in MODES) {
        var dir = folder ("deleting");
        open (dir, mode);
        select (dir, { "one.txt", "two.txt" });
        view_action ("selection", "delete");
        confirm ("Delete");
        Harness.wait_until (() => listed () == "child three.log", "the files to go");
        assert_false (Harness.exists (Path.build_filename (dir, "one.txt")));
        assert_false (Harness.exists (Path.build_filename (dir, "two.txt")));
        assert_true (Harness.exists (Path.build_filename (dir, "three.log")));

        /* Declining keeps the file */
        select (dir, { "three.log" });
        view_action ("selection", "delete");
        confirm ("Cancel");
        Harness.spin (400);
        assert_true (Harness.exists (Path.build_filename (dir, "three.log")));
    }
}

/* Answers the dialog that asks before deleting */
void confirm (string label) {
    Harness.wait_until (() => Harness.find_toplevel (typeof (Gtk.Dialog)) != null, "a dialog");
    var dialog = Harness.find_toplevel (typeof (Gtk.Dialog));
    var button = Harness.find_button (dialog, label);
    assert_nonnull (button);
    button.clicked ();
    Harness.wait_until (() => Harness.find_toplevel (typeof (Gtk.Dialog)) == null, "the dialog to close");
}

void make_views () {
    root = folder ("views");
}

void remove_templates () {
    Harness.remove_tree (File.new_for_path (Path.build_filename (Environment.get_home_dir (), "Templates")));
}

int main (string[] args) {
    unowned string[] unowned_args = args;
    if (!Harness.setup (ref unowned_args)) {
        return 77;
    }

    Harness.start_application ();
    var suite = new TestSuite ("view");
    Harness.add (suite, "selection", test_selection, make_views, remove_templates);
    Harness.add (suite, "hidden-files", test_hidden_files, make_views, remove_templates);
    Harness.add (suite, "empty-folder", test_empty_folder, make_views, remove_templates);
    Harness.add (suite, "outside-changes", test_outside_changes, make_views, remove_templates);
    Harness.add (suite, "reload", test_reload, make_views, remove_templates);
    Harness.add (suite, "folder-deleted", test_folder_deleted, make_views, remove_templates);
    Harness.add (suite, "zoom", test_zoom, make_views, remove_templates);
    Harness.add (suite, "sorting", test_sorting, make_views, remove_templates);
    Harness.add (suite, "copy-paste", test_copy_paste, make_views, remove_templates);
    Harness.add (suite, "new-and-rename", test_new_and_rename, make_views, remove_templates);
    Harness.add (suite, "templates", test_templates, make_views, remove_templates);
    Harness.add (suite, "delete", test_delete, make_views, remove_templates);
    TestSuite.get_root ().add_suite ((owned) suite);
    return Harness.run ();
}
