using TestSupport;

Files.Directory load (string path) {
    var dir = Files.Directory.from_gfile (File.new_for_path (path));
    var loaded = false;
    dir.done_loading.connect (() => loaded = true);
    dir.init ();
    wait_until (() => loaded || dir.state == Files.Directory.State.LOADED);
    return dir;
}

Files.File info_for (File location) {
    var file = Files.File.get (location);
    file.query_update ();
    return file;
}

string names (GLib.ListModel model) {
    var result = new StringBuilder ();
    for (uint i = 0; i < model.get_n_items (); i++) {
        result.append (((Files.File) model.get_item (i)).get_display_name ());
        result.append_c (' ');
    }

    return result.str.strip ();
}

void test_files_sort_and_leave () {
    var path = scratch ();
    var b = write (path, "b.txt", "bbbbbbbbbb");
    var a = write (path, "a.txt", "a");
    var sub = File.new_for_path (Path.build_filename (path, "z"));
    DirUtils.create (sub.get_path (), 0700);
    var dir = load (path);

    var model = new Files.ListModel ();
    assert_true (model.is_empty);
    assert_true (model.add_file (info_for (b), dir));
    assert_true (model.add_file (info_for (a), dir));
    assert_true (model.add_file (info_for (sub), dir));
    assert_false (model.add_file (info_for (a), dir));
    assert_cmpuint (model.get_length (), CompareOperator.EQ, 3);
    assert_true (model.get_item_type () == typeof (Files.File));
    // The model itself keeps the order files came in; sorted is what a grid shows
    assert_cmpstr (names (model), CompareOperator.EQ, "b.txt a.txt z");
    assert_cmpstr (names (model.sorted), CompareOperator.EQ, "z a.txt b.txt");

    var changes = 0;
    model.sort_column_changed.connect (() => changes++);
    model.set_sort_column (Files.ListModel.ColumnID.FILENAME, Gtk.SortType.DESCENDING);
    assert_cmpstr (names (model.sorted), CompareOperator.EQ, "z b.txt a.txt");
    model.set_sort_column (Files.ListModel.ColumnID.FILENAME, Gtk.SortType.DESCENDING);
    assert_cmpint (changes, CompareOperator.EQ, 1);

    model.set_sort_column (Files.ListModel.ColumnID.FILENAME, Gtk.SortType.ASCENDING);
    model.set_should_sort_directories_first (false);
    assert_true (model.sort_pending);
    wait_until (() => !model.sort_pending);
    assert_cmpstr (names (model.sorted), CompareOperator.EQ, "a.txt b.txt z");

    model.set_should_sort_directories_first (true);
    wait_until (() => !model.sort_pending);
    model.set_sort_column (Files.ListModel.ColumnID.SIZE, Gtk.SortType.ASCENDING);
    assert_cmpstr (names (model.sorted), CompareOperator.EQ, "z b.txt a.txt");

    Files.ListModel.ColumnID column;
    Gtk.SortType order;
    model.get_sort_column (out column, out order);
    assert_true (column == Files.ListModel.ColumnID.SIZE && order == Gtk.SortType.ASCENDING);

    uint position;
    assert_true (model.find (info_for (a), out position));
    assert_true (model.file_at (position) == info_for (a));
    assert_true (model.contains (info_for (a)));

    assert_true (model.remove_file (info_for (b), dir));
    assert_false (model.remove_file (info_for (b), dir));
    assert_false (model.contains (info_for (b)));
    assert_cmpuint (model.get_length (), CompareOperator.EQ, 2);

    model.clear ();
    assert_true (model.is_empty);
    assert_cmpuint (model.get_length (), CompareOperator.EQ, 0);
}

void test_added_at_once_while_frozen () {
    var path = scratch ();
    var model = new Files.ListModel ();
    var gone_path = write (path, "gone");
    var kept_path = write (path, "kept");
    var dir = load (path);
    var emissions = 0;
    model.items_changed.connect (() => emissions++);

    model.freeze ();
    var gone = info_for (gone_path);
    model.add_file (gone, dir);
    model.add_file (info_for (kept_path), dir);
    model.remove_file (gone, dir);
    assert_cmpuint (model.get_length (), CompareOperator.EQ, 0);
    model.thaw ();

    assert_cmpint (emissions, CompareOperator.EQ, 1);
    assert_cmpstr (names (model), CompareOperator.EQ, "kept");
}

/* What the views ask a file for, and hear about */
void test_file_as_an_item () {
    var path = scratch ();
    var file = info_for (write (path, "c.txt", "12345"));
    var folder_path = Path.build_filename (path, "folder");
    DirUtils.create (folder_path, 0700);
    var folder = info_for (File.new_for_path (folder_path));
    var hidden = info_for (write (path, ".secret"));
    Marble.FileItem item = file;
    var model = new Files.ListModel ();
    var dir = load (path);
    model.add_file (file, dir);
    // The thumbnailer has had its say
    file.thumbstate = Files.File.ThumbState.NONE;
    folder.thumbstate = Files.File.ThumbState.NONE;

    assert_cmpstr (item.get_display_name (), CompareOperator.EQ, "c.txt");
    assert_cmpstr (file.format_size, CompareOperator.EQ, "5 bytes");
    assert_null (item.get_thumbnail (64, 1));
    assert_true (item.get_icon ().equal (file.icon));
    assert_cmpint (item.get_state (), CompareOperator.EQ, Marble.FileItemState.NONE);
    assert_true (Marble.FileItemState.FOLDER in folder.get_state ());
    assert_true (Marble.FileItemState.HIDDEN in hidden.get_state ());
    assert_cmpstr (((ThemedIcon) folder.get_open_icon ()).get_names ()[0], CompareOperator.EQ, "folder-open");

    var changed = 0;
    item.changed.connect (() => changed++);
    Gdk.RGBA color;
    assert_false (item.get_color_tag (out color));
    file.color = 2;
    assert_true (item.get_color_tag (out color));
    Gdk.RGBA expected = {};
    expected.parse (Files.Preferences.TAGS_COLORS[2]);
    assert_true (color.equal (expected));
    assert_cmpint (changed, CompareOperator.GE, 1);

    file.add_emblem ("emblem-symbolic-link");
    var emblems = item.get_emblems ();
    assert_cmpstr (emblems[emblems.length - 1], CompareOperator.EQ, "emblem-symbolic-link");

    folder.drop_target = true;
    assert_true (Marble.FileItemState.DROP_TARGET in folder.get_state ());
    assert_cmpstr (((ThemedIcon) folder.get_icon ()).get_names ()[0], CompareOperator.EQ, "folder-drag-accept");
    folder.drop_target = false;

    model.folders_only = true;
    assert_true (Marble.FileItemState.UNAVAILABLE in file.get_state ());
    model.folders_only = false;
    assert_false (Marble.FileItemState.UNAVAILABLE in file.get_state ());

    var heard = changed;
    model.file_changed (file, dir);
    assert_cmpint (changed, CompareOperator.EQ, heard + 1);
    var resorted = false;
    model.resorted.connect (() => resorted = true);
    wait_until (() => resorted);
}

void test_thumbnail () {
    var path = scratch ();
    var pixbuf = new Gdk.Pixbuf (Gdk.Colorspace.RGB, false, 8, 200, 100);
    pixbuf.fill (0x336699ffu);
    var thumbnail = Path.build_filename (path, "thumb.png");
    var file = info_for (write (path, "picture.png"));
    try {
        pixbuf.save (thumbnail, "png");
    } catch (Error e) {
        error (e.message);
    }

    file.thumbnail_path = thumbnail;
    file.thumbstate = Files.File.ThumbState.LOADING;
    assert_null (file.get_thumbnail (64, 1));
    assert_cmpstr (((ThemedIcon) file.get_icon ()).get_names ()[0], CompareOperator.EQ, "image-loading");

    file.thumbstate = Files.File.ThumbState.READY;
    var paintable = file.get_thumbnail (64, 2);
    assert_nonnull (paintable);
    assert_cmpint (paintable.get_intrinsic_width (), CompareOperator.EQ, 128);
    assert_true (file.get_thumbnail (64, 2) == paintable);
}

void test_filter_hides_files () {
    var path = scratch ();
    var model = new Files.ListModel ();
    model.set_visible_func ((file) => file.basename.has_suffix (".png"));
    var txt = write (path, "x.txt");
    var png = write (path, "x.png");
    var dir = load (path);
    assert_false (model.add_file (info_for (txt), dir));
    assert_true (model.add_file (info_for (png), dir));
    assert_cmpstr (names (model), CompareOperator.EQ, "x.png");
}

void test_subfolder_loads_and_unloads () {
    var path = scratch ();
    var sub = Path.build_filename (path, "sub");
    DirUtils.create (sub, 0700);
    write (sub, "shown");
    write (sub, ".hidden");
    var inner = Path.build_filename (sub, "inner");
    DirUtils.create (inner, 0700);
    var dir = load (path);

    var model = new Files.ListModel ();
    var folder = info_for (File.new_for_path (sub));
    model.add_file (folder, dir);

    // Empty until the folder is loaded, and files that turn up before that wait for it
    var children = model.get_children (folder);
    assert_cmpuint (children.get_n_items (), CompareOperator.EQ, 0);

    var subdir = Files.Directory.from_file (folder);
    var loaded = false;
    subdir.done_loading.connect (() => loaded = true);
    subdir.init ();
    wait_until (() => loaded);
    assert_false (model.add_file (info_for (File.new_for_path (Path.build_filename (sub, "shown"))), subdir));
    model.load_subdirectory (subdir);
    model.load_subdirectory (subdir);
    assert_cmpuint (children.get_n_items (), CompareOperator.EQ, 2);

    // A file is not a folder
    var shown = info_for (File.new_for_path (Path.build_filename (sub, "shown")));
    assert_null (model.get_children (shown));
    assert_false (model.add_file (shown, subdir));
    assert_true (model.remove_file (shown, subdir));
    assert_cmpstr (names (children), CompareOperator.EQ, "inner");
    assert_true (model.add_file (shown, subdir));
    assert_cmpuint (model.get_length (), CompareOperator.EQ, 1);

    var unloaded = 0;
    model.subdirectory_unloaded.connect (() => unloaded++);
    assert_true (model.unload_subdirectory (folder));
    assert_cmpint (unloaded, CompareOperator.EQ, 1);
    assert_cmpuint (children.get_n_items (), CompareOperator.EQ, 0);
    assert_false (model.contains (shown));

    model.load_subdirectory (subdir);
    assert_true (model.remove_file (folder, dir));
    assert_false (model.contains (shown));
    assert_true (model.is_empty);
}

int main (string[] args) {
    if (!setup (ref args)) {
        return 77;
    }

    var suite = new TestSuite ("list-model");
    add (suite, "sort", test_files_sort_and_leave);
    add (suite, "freeze", test_added_at_once_while_frozen);
    add (suite, "item", test_file_as_an_item);
    add (suite, "thumbnail", test_thumbnail);
    add (suite, "filter", test_filter_hides_files);
    add (suite, "subfolder", test_subfolder_loads_and_unloads);
    TestSuite.get_root ().add_suite ((owned) suite);
    return TestSupport.run ();
}
