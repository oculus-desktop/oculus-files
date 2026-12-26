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

Gtk.Widget focused () {
    Common.view ().grab_focus ();
    Harness.spin ();
    return Common.window.get_focus ();
}

void press (uint key, Gdk.ModifierType mods = 0) {
    Harness.send_key (focused (), key, mods);
    Harness.spin ();
}

Gtk.Menu? shown_menu () {
    foreach (unowned var toplevel in Gtk.Window.list_toplevels ()) {
        if (!toplevel.visible) {
            continue;
        }

        var menu = Harness.find<Gtk.Menu> (toplevel);
        if (menu != null && menu.visible) {
            return menu;
        }
    }

    return null;
}

Gtk.Menu menu_for (string[] names) {
    if (names.length > 0) {
        Common.select (Common.here (), names);
    } else {
        Common.view ().unselect_all ();
    }

    press (Gdk.Key.Menu);
    Harness.wait_until (() => shown_menu () != null, "the context menu");
    return shown_menu ();
}

Gtk.MenuItem? item (Gtk.Menu menu, string label) {
    foreach (unowned var child in menu.get_children ()) {
        unowned var found = child as Gtk.MenuItem;
        if (found == null) {
            continue;
        }

        /* An item holds its name, and may hold its shortcut too */
        var named = found.label != null && found.label.replace ("_", "") == label;
        var labels = Harness.find_all (found, typeof (Gtk.Label));
        for (uint i = 0; i < labels.length; i++) {
            named = named || ((Gtk.Label) labels[i]).label.replace ("_", "") == label;
        }

        if (named) {
            return found;
        }
    }

    return null;
}

void put_away (Gtk.Menu menu) {
    menu.popdown ();
    Harness.spin ();
}

void choose (Gtk.Menu menu, string label) {
    var chosen = item (menu, label);
    assert_nonnull (chosen);
    chosen.activate ();
    put_away (menu);
}

T dialog<T> () {
    Harness.wait_until (() => Harness.find_toplevel (typeof (T)) != null, typeof (T).name ());
    Harness.spin (300);
    return (T) Harness.find_toplevel (typeof (T));
}

void test_menu_contents () {
    folder ();
    var menu = menu_for ({ "alpha.txt" });
    assert_nonnull (item (menu, "Cut"));
    assert_nonnull (item (menu, "Copy"));
    assert_nonnull (item (menu, "Properties"));
    assert_null (item (menu, "New"));
    put_away (menu);

    menu = menu_for ({ "sub" });
    assert_nonnull (item (menu, "Open in"));
    assert_nonnull (item (menu, "Copy"));
    put_away (menu);

    menu = menu_for ({});
    assert_nonnull (item (menu, "New"));
    assert_nonnull (item (menu, "Sort by"));
    /* Nothing to paste yet */
    assert_null (item (menu, "Paste"));
    assert_null (item (menu, "Cut"));
    put_away (menu);
}

void test_copy_and_paste_from_menu () {
    var path = folder ();
    choose (menu_for ({ "alpha.txt" }), "Copy");
    Harness.spin (300);
    var into = Path.build_filename (path, "sub");
    var menu = menu_for ({ "sub" });
    var paste = item (menu, "Paste into Folder");
    if (paste == null) {
        paste = item (menu, "Paste");
    }

    assert_nonnull (paste);
    paste.activate ();
    put_away (menu);
    var copy = Path.build_filename (into, "alpha.txt");
    Harness.wait_until (() => Harness.exists (copy), "the pasted copy");
    Harness.wait_contents (copy, "alpha");
    assert_true (Harness.exists (Path.build_filename (path, "alpha.txt")));
}

void test_keyboard_clipboard () {
    var path = folder ();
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
}

void test_keyboard_navigation () {
    var path = folder ();
    Common.select (path, { "sub" });
    press (Gdk.Key.Return);
    Harness.wait_until (() => Common.here () == Path.build_filename (path, "sub"), "opening a folder");
    Common.wait_loaded ();
    Harness.spin (300);

    press (Gdk.Key.Left, Gdk.ModifierType.MOD1_MASK);
    Harness.wait_until (() => Common.here () == path, "going back");
    Common.wait_loaded ();
    Harness.spin (300);

    press (Gdk.Key.End);
    var last = Common.selection ();
    press (Gdk.Key.Home);
    assert_cmpstr (Common.selection (), CompareOperator.NE, last);
    press (Gdk.Key.Escape);
    assert_cmpstr (Common.selection (), CompareOperator.EQ, "");

    var normal = Common.view ().icon_size;
    press (Gdk.Key.plus, Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.MOD1_MASK);
    press (Gdk.Key.equal, Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.MOD1_MASK);
    press (Gdk.Key.minus, Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.MOD1_MASK);
    assert_cmpint (Common.view ().icon_size, CompareOperator.GE, normal);

    press (Gdk.Key.N, Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.SHIFT_MASK);
    Harness.wait_until (() => Harness.exists (Path.build_filename (path, "untitled folder")), "the new folder");
    Harness.wait_until (() => Harness.find<Files.AbstractEditableLabel> (Common.window) != null, "naming it");
    Harness.spin ();
    Harness.send_key (Common.window.get_focus (), Gdk.Key.Escape);
    Harness.spin (300);
}

void test_properties () {
    var path = folder ();
    var file = Path.build_filename (path, "alpha.txt");
    FileUtils.chmod (file, 0644);
    Common.select (path, { "alpha.txt" });
    press (Gdk.Key.Return, Gdk.ModifierType.MOD1_MASK);
    var properties = dialog<Files.View.PropertiesWindow> ();
    var text = Harness.label_text (properties);
    assert_true ("5 bytes" in text);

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

    name.text = "gamma.txt";
    name.activate ();
    /* Leaving the entry before the rename has finished does not rename the old file a second time */
    code.grab_focus ();
    Harness.wait_until (() => Harness.exists (Path.build_filename (path, "gamma.txt")), "the rename");
    assert_false (Harness.exists (file));
    var settled = false;
    Timeout.add (500, () => { settled = true; return Source.REMOVE; });
    Harness.wait_until (() => settled, "any second rename");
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
    press (Gdk.Key.F2);
    var renamer = dialog<Files.RenamerDialog> ();
    var apply = Harness.find_button (renamer, "Rename");
    assert_nonnull (apply);

    /* Replace the name with one of our own, which gets numbered */
    var radios = Harness.find_all (renamer, typeof (Gtk.RadioButton));
    for (uint i = 0; i < radios.length; i++) {
        var radio = (Gtk.RadioButton) radios[i];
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
    renamer.get_action_group ("renamer").activate_action ("add-number", new Variant.uint32 (Files.RenamePosition.SUFFIX));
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
    Harness.add (suite, "keyboard-clipboard", test_keyboard_clipboard, make_menus);
    Harness.add (suite, "keyboard-navigation", test_keyboard_navigation, make_menus);
    Harness.add (suite, "properties", test_properties, make_menus);
    Harness.add (suite, "properties-of-several", test_properties_of_several, make_menus);
    Harness.add (suite, "bulk-rename", test_bulk_rename, make_menus);
    TestSuite.get_root ().add_suite ((owned) suite);
    return Harness.run ();
}
