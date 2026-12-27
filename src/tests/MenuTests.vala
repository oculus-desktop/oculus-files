/* The folder view's context menus and keyboard shortcuts, and the dialogs they open */
string root;
uint folders = 0;

/* A fresh folder to work in, shown in the window */
string folder (Files.ViewMode mode = Files.ViewMode.LIST) {
    var path = Harness.mkdir (root, "case%u".printf (++folders));
    Harness.write (path, "alpha.txt", "alpha");
    Harness.write (path, "beta.txt", "beta beta");
    Harness.mkdir (path, "sub");
    Harness.write (Path.build_filename (path, "sub"), "inside", "12345");
    Common.open (path, mode);
    Harness.spin (300);
    return path;
}

const Files.ViewMode[] MODES = { Files.ViewMode.ICON, Files.ViewMode.LIST, Files.ViewMode.MILLER_COLUMNS };

/* A real key, with the view holding the keyboard */
void press (uint key, Gdk.ModifierType mods = 0) {
    Common.view ().focus_view ();
    Harness.wait_until (() => {
        var focus = Common.window.get_focus ();
        return focus != null && focus.is_ancestor (Common.view ());
    }, "the view to have the keyboard");
    Harness.Input.key (key, mods);
    Harness.spin ();
}

Gtk.PopoverMenu? shown_menu () {
    var popovers = Harness.find_all (Common.view (), typeof (Gtk.PopoverMenu));
    for (uint i = 0; i < popovers.length; i++) {
        var popover = (Gtk.PopoverMenu) popovers[i];
        if (popover.has_css_class ("files-context-menu") && popover.visible) {
            return popover;
        }
    }

    return null;
}

/* The view is asked for its menu, as a right click or the Menu key makes it ask */
Gtk.PopoverMenu menu_for (string[] names) {
    Common.view ().unselect_all ();
    Files.File? first = null;
    if (names.length > 0) {
        Common.select (Common.here (), names);
        first = Common.view ().get_selected_files ().data;
    }

    Common.view ().view.context_menu_requested (first, 20, 20);
    Harness.wait_until (() => shown_menu () != null, "the context menu");
    return shown_menu ();
}

bool has (Gtk.PopoverMenu menu, string label) {
    return "\n" + label + "\n" in "\n" + Harness.menu_labels (menu.menu_model);
}

void put_away (Gtk.PopoverMenu menu) {
    menu.popdown ();
    Harness.spin ();
}

T dialog<T> () {
    Harness.wait_until (() => Harness.find_toplevel (typeof (T)) != null, typeof (T).name ());
    Harness.spin (300);
    return (T) Harness.find_toplevel (typeof (T));
}

void test_menu_contents () {
    foreach (var mode in MODES) {
        folder (mode);
        var menu = menu_for ({ "alpha.txt" });
        assert_true (has (menu, "Cut"));
        assert_true (has (menu, "Copy"));
        assert_true (has (menu, "Copy as Link"));
        assert_true (has (menu, "Rename…"));
        assert_true (has (menu, "Add to Bookmarks"));
        assert_true (has (menu, "Properties"));
        assert_false (has (menu, "New"));
        put_away (menu);

        menu = menu_for ({ "sub" });
        assert_true (has (menu, "Open in"));
        assert_true (has (menu, "New Tab"));
        assert_true (has (menu, "New Window"));
        assert_true (has (menu, "Copy"));
        put_away (menu);

        menu = menu_for ({});
        assert_true (has (menu, "New"));
        assert_true (has (menu, "Empty File"));
        assert_true (has (menu, "Sort by"));
        assert_true (has (menu, "Folders Before Files"));
        /* Nothing to paste yet */
        assert_false (has (menu, "Paste"));
        assert_false (has (menu, "Cut"));
        put_away (menu);
    }
}

void test_copy_and_paste_from_menu () {
    foreach (var mode in MODES) {
        var path = folder (mode);
        Harness.choose (menu_for ({ "alpha.txt" }), "Copy");
        Harness.spin (300);
        var into = Path.build_filename (path, "sub");
        var menu = menu_for ({ "sub" });
        assert_true (has (menu, "Paste into Folder"));
        Harness.choose (menu, "Paste into Folder");
        var copy = Path.build_filename (into, "alpha.txt");
        Harness.wait_until (() => Harness.exists (copy), "the pasted copy");
        Harness.wait_contents (copy, "alpha");
        assert_true (Harness.exists (Path.build_filename (path, "alpha.txt")));
        /* The menu goes with its popover, and the next one is made afresh */
        Harness.wait_until (() => shown_menu () == null, "the menu to go");
    }
}

/* The menu that a real right click or the Menu key brings up is the one for what it was on */
void test_menu_from_input () {
    if (!Harness.Input.start ()) {
        return;
    }

    foreach (var mode in MODES) {
        folder (mode);
        Harness.Input.fill_screen (Common.window);
        Common.select (Common.here (), { "alpha.txt" });
        press (Gdk.Key.Menu);
        Harness.wait_until (() => shown_menu () != null, "the menu from the Menu key");
        assert_true (has (shown_menu (), "Copy"));
        Harness.Input.key (Gdk.Key.Escape);
        Harness.wait_until (() => shown_menu () == null, "the menu to go");

        /* The empty space at the bottom of the view is the folder itself */
        var view = Common.view ().view;
        Harness.Input.click (view, 3, mode == Files.ViewMode.MILLER_COLUMNS ? 40 : view.get_width () / 2,
                             view.get_height () - 20);
        Harness.wait_until (() => shown_menu () != null, "the menu from a right click");
        assert_true (has (shown_menu (), "New"));
        assert_cmpstr (Common.selection (), CompareOperator.EQ, "");
        Harness.Input.key (Gdk.Key.Escape);
        Harness.wait_until (() => shown_menu () == null, "the menu to go");
    }
}

void test_keyboard_clipboard () {
    if (!Harness.Input.start ()) {
        return;
    }

    foreach (var mode in MODES) {
        var path = folder (mode);
        Harness.Input.fill_screen (Common.window);
        Common.select (path, { "beta.txt" });
        press (Gdk.Key.x, Gdk.ModifierType.CONTROL_MASK);
        Harness.spin (300);
        Common.visit (Path.build_filename (path, "sub"));
        Harness.spin (300);
        press (Gdk.Key.v, Gdk.ModifierType.CONTROL_MASK);
        var moved = Path.build_filename (path, "sub", "beta.txt");
        Harness.wait_until (() => Harness.exists (moved), "the moved file");
        Harness.wait_until (() => !Harness.exists (Path.build_filename (path, "beta.txt")), "the original going");

        Common.select (Common.here (), { "inside" });
        press (Gdk.Key.c, Gdk.ModifierType.CONTROL_MASK);
        Harness.spin (300);
        Common.visit (path);
        Harness.spin (300);
        press (Gdk.Key.v, Gdk.ModifierType.CONTROL_MASK);
        Harness.wait_until (() => Harness.exists (Path.build_filename (path, "inside")), "the copy");
        assert_true (Harness.exists (Path.build_filename (path, "sub", "inside")));
        Harness.spin (300);
    }
}

void test_keyboard_navigation () {
    if (!Harness.Input.start ()) {
        return;
    }

    foreach (var mode in MODES) {
        var path = folder (mode);
        Harness.Input.fill_screen (Common.window);
        Common.select (path, { "sub" });
        press (Gdk.Key.Return);
        Harness.wait_until (() => Common.here () == Path.build_filename (path, "sub"), "opening a folder");
        Common.wait_loaded ();

        press (Gdk.Key.Left, Gdk.ModifierType.ALT_MASK);
        Harness.wait_until (() => Common.here () == path, "going back");
        Common.wait_loaded ();

        press (Gdk.Key.End);
        var last = Common.selection ();
        press (Gdk.Key.Home);
        assert_cmpstr (Common.selection (), CompareOperator.NE, last);
        press (Gdk.Key.Escape);
        assert_cmpstr (Common.selection (), CompareOperator.EQ, "");

        press (Gdk.Key.@0, Gdk.ModifierType.CONTROL_MASK);
        var normal = (int) Common.view ().zoom_level;
        press (Gdk.Key.equal, Gdk.ModifierType.CONTROL_MASK);
        assert_cmpint ((int) Common.view ().zoom_level, CompareOperator.GT, normal);
        press (Gdk.Key.minus, Gdk.ModifierType.CONTROL_MASK);
        assert_cmpint ((int) Common.view ().zoom_level, CompareOperator.EQ, normal);

        press (Gdk.Key.N, Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.SHIFT_MASK);
        Harness.wait_until (() => Harness.exists (Path.build_filename (path, "untitled folder")), "the new folder");
        Harness.wait_until (() => Common.view ().renaming, "naming it");
        Harness.Input.key (Gdk.Key.Escape);
        Harness.wait_until (() => !Common.view ().renaming, "naming to end");
        Harness.spin (300);
    }
}

void test_properties () {
    var path = folder ();
    var file = Path.build_filename (path, "alpha.txt");
    FileUtils.chmod (file, 0644);
    Common.select (path, { "alpha.txt" });
    Common.view_action ("common", "properties");
    var properties = dialog<Files.View.PropertiesWindow> ();
    var text = Harness.label_text (properties);
    assert_true ("5 bytes" in text);

    /* The permissions are on the other page */
    var stack = Harness.find<Gtk.Stack> (properties);
    stack.visible_child = stack.get_last_child ();
    Harness.spin ();

    /* The permission buttons change the file's mode */
    var rows = Harness.find_all (properties, typeof (PermissionButton));
    assert_cmpuint (rows.length, CompareOperator.EQ, 3);
    Gtk.ToggleButton? others_write = null;
    for (uint i = 0; i < rows.length; i++) {
        var permission = (PermissionButton) rows[i];
        if (permission.permission_type == Permissions.Type.OTHER) {
            others_write = permission.btn_write;
        }
    }

    assert_nonnull (others_write);
    assert_false (others_write.active);
    others_write.active = true;
    Harness.wait_until (() => mode_of (file) == 0646, "the permission");
    others_write.active = false;
    Harness.wait_until (() => mode_of (file) == 0644, "the permission going");

    /* And the number can be typed instead */
    Gtk.Entry? name = null;
    Gtk.Entry? code = null;
    var entries = Harness.find_all (properties, typeof (Gtk.Entry));
    for (uint i = 0; i < entries.length; i++) {
        var entry = (Gtk.Entry) entries[i];
        if (entry.text == "alpha.txt") {
            name = entry;
        } else if (entry.text == "644") {
            code = entry;
        }
    }

    assert_nonnull (name);
    assert_nonnull (code);
    code.text = "600";
    Harness.wait_until (() => mode_of (file) == 0600, "the typed permission");

    stack.visible_child = stack.get_first_child ();
    name.grab_focus ();
    name.text = "gamma.txt";
    name.activate ();
    /* Leaving the entry before the rename has finished does not rename the old file a second time */
    code.grab_focus ();
    Harness.wait_until (() => Harness.exists (Path.build_filename (path, "gamma.txt")), "the rename");
    assert_false (Harness.exists (file));
    Harness.spin (500);
    assert_null (Harness.find_toplevel (typeof (Granite.MessageDialog)));
    properties.destroy ();
}

uint mode_of (string path) {
    Posix.Stat info;
    assert_cmpint (Posix.stat (path, out info), CompareOperator.EQ, 0);
    return (uint) (info.st_mode & 0777);
}

void test_properties_of_several () {
    var path = folder ();
    /* A folder's own size counts too and depends on the filesystem, so the total may be in bytes or in kB.
     * The long names make it kB on filesystems that would report only a few bytes for the folder. */
    for (int i = 0; i < 12; i++) {
        try {
            FileUtils.set_contents (Path.build_filename (path, "sub", string.nfill (200, (char) ('a' + i))), "");
        } catch (FileError e) {
            error (e.message);
        }
    }

    Common.select (path, { "alpha.txt", "sub" });
    Common.view_action ("common", "properties");
    var properties = dialog<Files.View.PropertiesWindow> ();
    Harness.wait_until (() => has_size (properties), "the size");
    var text = Harness.label_text (properties);
    assert_true ("2 selected items (1 folder, 1 file)" in text);
    properties.destroy ();

    /* The folder shown has its own properties */
    Common.view ().unselect_all ();
    Common.view_action ("common", "properties");
    properties = dialog<Files.View.PropertiesWindow> ();
    Harness.wait_until (() => has_size (properties), "the size");
    assert_true (Path.get_basename (path) in entry_texts (properties) + Harness.label_text (properties));
    properties.destroy ();
}

/* Whether a label shows a size, as format_size () writes one */
bool has_size (Gtk.Widget widget) {
    return Regex.match_simple ("[0-9].(bytes|kB)", Harness.label_text (widget));
}

string entry_texts (Gtk.Widget widget) {
    var text = new StringBuilder ();
    var entries = Harness.find_all (widget, typeof (Gtk.Entry));
    for (uint i = 0; i < entries.length; i++) {
        text.append (((Gtk.Entry) entries[i]).text);
        text.append_c ('\n');
    }

    return text.str;
}

void test_bulk_rename () {
    var path = folder ();
    Common.select (path, { "alpha.txt", "beta.txt" });
    Common.view_action ("selection", "rename");
    var renamer = dialog<Files.RenamerDialog> ();
    var apply = Harness.find_button (renamer, "Rename");
    assert_nonnull (apply);

    /* Replace the name with one of our own, which gets numbered */
    var radios = Harness.find_all (renamer, typeof (Gtk.ToggleButton));
    for (uint i = 0; i < radios.length; i++) {
        var radio = (Gtk.ToggleButton) radios[i];
        if (radio.label == "Replace") {
            radio.active = true;
        }
    }

    Gtk.Entry? basename = null;
    var entries = Harness.find_all (renamer, typeof (Gtk.Entry));
    for (uint i = 0; i < entries.length; i++) {
        var entry = (Gtk.Entry) entries[i];
        if (entry.placeholder_text == "New basename") {
            basename = entry;
        }
    }

    assert_nonnull (basename);
    basename.text = "photo";
    assert_true (renamer.activate_action_variant ("renamer.add-number",
                                                  new Variant.uint32 (Files.RenamePosition.SUFFIX)));
    Harness.spin (600);
    assert_true (apply.sensitive);
    apply.clicked ();
    Harness.wait_until (() => Harness.find_toplevel (typeof (Files.RenamerDialog)) == null, "the dialog closing");
    Harness.wait_until (
        () => !Harness.exists (Path.build_filename (path, "alpha.txt")) &&
              !Harness.exists (Path.build_filename (path, "beta.txt")),
        "the renames"
    );
    Harness.spin (300);
    var renamed = new Gee.ArrayList<string> ();
    try {
        var dir = Dir.open (path);
        string? name;
        while ((name = dir.read_name ()) != null) {
            if (name != "sub") {
                renamed.add (name);
            }
        }
    } catch (Error e) {
        error (e.message);
    }

    assert_cmpint (renamed.size, CompareOperator.EQ, 2);
    foreach (var name in renamed) {
        assert_true (name.has_prefix ("photo"));
        assert_true (name.has_suffix (".txt"));
    }
}

void make_menus () {
    root = Harness.scratch ("menus");
}

int main (string[] args) {
    unowned string[] unowned_args = args;
    if (!Harness.setup (ref unowned_args)) {
        return 77;
    }

    Harness.start_application ();
    var suite = new TestSuite ("menu");
    Harness.add (suite, "contents", test_menu_contents, make_menus);
    Harness.add (suite, "copy-and-paste", test_copy_and_paste_from_menu, make_menus);
    Harness.add (suite, "from-input", test_menu_from_input, make_menus);
    Harness.add (suite, "keyboard-clipboard", test_keyboard_clipboard, make_menus);
    Harness.add (suite, "keyboard-navigation", test_keyboard_navigation, make_menus);
    Harness.add (suite, "properties", test_properties, make_menus);
    Harness.add (suite, "properties-of-several", test_properties_of_several, make_menus);
    Harness.add (suite, "bulk-rename", test_bulk_rename, make_menus);
    TestSuite.get_root ().add_suite ((owned) suite);
    return Harness.run ();
}
