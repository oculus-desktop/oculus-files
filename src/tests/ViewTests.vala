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
    return view ().model.get_length ();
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

    }
}

void test_escape () {
    if (!Harness.Input.start ()) {
        return;
    }

    foreach (var mode in MODES) {
        open (root, mode);
        Harness.Input.fill_screen (window);
        select (root, { "two.txt" });
        view ().view.grab_focus ();
        Harness.Input.key (Gdk.Key.Escape);
        Harness.wait_until (() => selection () == "", "Escape to clear the selection");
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

/* With hidden files on from the start, the folders shown inside the open one list theirs too */
void test_hidden_in_subfolders () {
    var settings = new Settings ("io.elementary.files.preferences");
    settings.set_boolean ("show-hiddenfiles", true);
    var dir = Harness.scratch ("hidden-subfolders");
    var child = Harness.mkdir (dir, "child");
    Harness.write (child, ".secret", "hidden");
    open (dir, Files.ViewMode.LIST);
    Harness.wait_until (() => shown () == 1, "the folder to load");
    var item = (Marble.FileItem) view ().model.get_item (0);
    ((Marble.FileList) view ().view).set_expanded (item, true);
    var secret = Files.File.@get (File.new_for_path (Path.build_filename (child, ".secret")));
    Harness.wait_until (() => view ().model.contains (secret), "the hidden file in the expanded folder");
    settings.set_boolean ("show-hiddenfiles", false);
}

/* A change inside a hidden folder tells its parent's views, which must not start listing it */
void test_hidden_stays_hidden () {
    var dir = Harness.scratch ("hidden-changes");
    Harness.write (dir, "one.txt");
    var box = Harness.mkdir (dir, ".box");
    open (dir, Files.ViewMode.ICON);
    Harness.wait_until (() => shown () == 1, "the folder to load");
    Harness.write (box, "new.txt");
    var added = new List<GLib.File> ();
    added.append (File.new_for_path (Path.build_filename (box, "new.txt")));
    Files.Directory.notify_files_added_internally (added);
    Harness.spin ();
    assert_cmpuint (shown (), CompareOperator.EQ, 1);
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
        var normal = (int) view ().zoom_level;
        act ("zoom", new Variant.string ("ZOOM_IN"));
        assert_cmpint ((int) view ().zoom_level, CompareOperator.GT, normal);
        act ("zoom", new Variant.string ("ZOOM_OUT"));
        assert_cmpint ((int) view ().zoom_level, CompareOperator.EQ, normal);
        for (int i = 0; i < 12; i++) {
            act ("zoom", new Variant.string ("ZOOM_OUT"));
        }

        var smallest = (int) view ().zoom_level;
        assert_cmpint (smallest, CompareOperator.LT, normal);
        for (int i = 0; i < 12; i++) {
            act ("zoom", new Variant.string ("ZOOM_IN"));
        }

        assert_cmpint ((int) view ().zoom_level, CompareOperator.GT, normal);
        act ("zoom", new Variant.string ("ZOOM_NORMAL"));
        Harness.spin ();
    }
}

/* File names in the order the view shows them */
string order () {
    view ().select_all ();
    var names = new StringBuilder ();
    foreach (unowned var file in view ().get_selected_files ()) {
        names.append (file.basename + " ");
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
        wait_editor ();
        Harness.find<Marble.EditableLabel> (view ()).cancel ();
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

/* The label appears once the view has scrolled to the file */
void wait_editor () {
    Harness.wait_until (() => view ().renaming && Harness.find<Marble.EditableLabel> (view ()) != null &&
                        (window.get_focus () is Gtk.Text || window.get_focus () is Gtk.TextView),
                        "the name to be edited");
    Harness.spin (100);
}

/* Types a new name into the label being edited and presses Enter */
void type_name (string name) {
    wait_editor ();
    var wrapped = window.get_focus () as Gtk.TextView;
    if (wrapped != null) {
        wrapped.buffer.text = name;
    } else {
        ((Gtk.Editable) window.get_focus ()).text = name;
    }

    Harness.find<Marble.EditableLabel> (view ()).commit ();
    Harness.spin ();
}

/* Keys pressed while a name is being edited are the editor's, not the view's */
void test_rename_keys () {
    if (!Harness.Input.start ()) {
        return;
    }

    foreach (var mode in MODES) {
        var dir = folder ("typing");
        open (dir, mode);
        Harness.Input.fill_screen (window);
        select (dir, { "one.txt" });
        view ().view.grab_focus ();
        Harness.Input.key (Gdk.Key.F2);
        wait_editor ();
        /* The stem is selected: Delete removes it from the name, and the file stays */
        Harness.Input.key (Gdk.Key.Delete);
        Harness.spin (500);
        assert_true (view ().renaming);
        assert_null (Harness.find_toplevel (typeof (Gtk.Dialog)));
        assert_true (Harness.exists (Path.build_filename (dir, "one.txt")));
        Harness.Input.type ("typed");
        Harness.Input.key (Gdk.Key.Return);
        Harness.wait_until (() => Harness.exists (Path.build_filename (dir, "typed.txt")), "the typed name");
        Harness.spin (400);

        select (dir, { "two.txt" });
        view ().view.grab_focus ();
        Harness.Input.key (Gdk.Key.F2);
        wait_editor ();
        Harness.Input.type ("gone");
        Harness.Input.key (Gdk.Key.Escape);
        Harness.wait_until (() => !view ().renaming, "renaming to end");
        Harness.spin (400);
        assert_true (Harness.exists (Path.build_filename (dir, "two.txt")));
    }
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
    wait_editor ();
    Harness.find<Marble.EditableLabel> (view ()).cancel ();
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

/* What the view answers the toolkit while files are dragged over it, and what a drop does */
void test_drag_and_drop () {
    var all = Gdk.DragAction.COPY | Gdk.DragAction.MOVE | Gdk.DragAction.LINK;
    foreach (var mode in MODES) {
        var dir = folder ("dragged");
        var sub = Harness.mkdir (dir, "target");
        var outside = Harness.scratch ("outside");
        open (dir, mode);
        var view = view ();
        view.unselect_all ();
        assert_null (view.view.drag_requested ());

        select (dir, { "two.txt" });
        assert_nonnull (view.view.drag_requested ());

        var target = Files.File.get (File.new_for_path (sub));
        target.ensure_query_info ();
        Files.File? item = null;
        for (uint i = 0; i < view.model.get_n_items (); i++) {
            var file = (Files.File) view.model.get_item (i);
            if (file.basename == "target") {
                item = file;
            }
        }

        assert_nonnull (item);
        /* The view's own files move by default */
        assert_cmpint (view.view.drop_hover (item, all, 1, 1, 0), CompareOperator.EQ, Gdk.DragAction.MOVE);
        assert_cmpint (view.view.drop_hover (item, Gdk.DragAction.COPY, 1, 1, 0), CompareOperator.EQ,
                       Gdk.DragAction.COPY);
        assert_true (item.drop_target);
        assert_cmpint (view.view.drop_hover (item, Gdk.DragAction.MOVE, 1, 1, 0), CompareOperator.EQ,
                       Gdk.DragAction.MOVE);
        assert_cmpint (view.view.drop_hover (item, Gdk.DragAction.ASK, 1, 1, 0), CompareOperator.EQ,
                       Gdk.DragAction.ASK);
        /* Off the folder, the folder shown is what takes the drop */
        view.view.drop_hover (null, all, 1, 1, 0);
        assert_false (item.drop_target);

        /* Onto the folder */
        var value = Value (typeof (Gdk.FileList));
        value.set_boxed (new Gdk.FileList.from_array ({ File.new_for_path (Path.build_filename (dir, "two.txt")) }));
        assert_true (view.view.dropped (item, value, Gdk.DragAction.MOVE, 1, 1, 0));
        Harness.wait_until (() => Harness.exists (Path.build_filename (sub, "two.txt")) &&
                                  !Harness.exists (Path.build_filename (dir, "two.txt")), "the moved file");

        /* From elsewhere onto the folder shown */
        value = Value (typeof (Gdk.FileList));
        value.set_boxed (new Gdk.FileList.from_array ({ File.new_for_path (Harness.write (outside, "brought")) }));
        assert_true (view.view.dropped (null, value, Gdk.DragAction.COPY, 1, 1, 0));
        Harness.wait_until (() => Harness.exists (Path.build_filename (dir, "brought")), "the copied file");
        assert_true (Harness.exists (Path.build_filename (outside, "brought")));
        assert_false (view.view.dropped (null, Value (typeof (string)), Gdk.DragAction.COPY, 1, 1, 0));
        Harness.spin (400);
    }
}

/* A folder held over in the icon view opens */
void test_spring_open () {
    var dir = folder ("sprung");
    var sub = Harness.mkdir (dir, "target");
    open (dir, Files.ViewMode.ICON);
    Files.File? item = null;
    for (uint i = 0; i < view ().model.get_n_items (); i++) {
        var file = (Files.File) view ().model.get_item (i);
        if (file.basename == "target") {
            item = file;
        }
    }

    view ().view.drop_hover (item, Gdk.DragAction.COPY, 1, 1, 0);
    Harness.wait_until (() => Common.here () == sub, "the folder to open");
    wait_loaded ();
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
    Harness.add (suite, "escape-clears", test_escape, make_views, remove_templates);
    Harness.add (suite, "hidden-files", test_hidden_files, make_views, remove_templates);
    Harness.add (suite, "hidden-in-subfolders", test_hidden_in_subfolders, make_views, remove_templates);
    Harness.add (suite, "hidden-stays-hidden", test_hidden_stays_hidden, make_views, remove_templates);
    Harness.add (suite, "empty-folder", test_empty_folder, make_views, remove_templates);
    Harness.add (suite, "outside-changes", test_outside_changes, make_views, remove_templates);
    Harness.add (suite, "reload", test_reload, make_views, remove_templates);
    Harness.add (suite, "folder-deleted", test_folder_deleted, make_views, remove_templates);
    Harness.add (suite, "zoom", test_zoom, make_views, remove_templates);
    Harness.add (suite, "sorting", test_sorting, make_views, remove_templates);
    Harness.add (suite, "copy-paste", test_copy_paste, make_views, remove_templates);
    Harness.add (suite, "new-and-rename", test_new_and_rename, make_views, remove_templates);
    Harness.add (suite, "rename-keys", test_rename_keys, make_views, remove_templates);
    Harness.add (suite, "templates", test_templates, make_views, remove_templates);
    Harness.add (suite, "drag-and-drop", test_drag_and_drop, make_views, remove_templates);
    Harness.add (suite, "spring-open", test_spring_open, make_views, remove_templates);
    Harness.add (suite, "delete", test_delete, make_views, remove_templates);
    TestSuite.get_root ().add_suite ((owned) suite);
    return Harness.run ();
}
