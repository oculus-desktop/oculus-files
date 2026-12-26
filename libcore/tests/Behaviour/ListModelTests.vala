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

string names (Files.ListModel model, Gtk.TreeIter? parent = null) {
    var result = new StringBuilder ();
    Gtk.TreeIter iter;
    if (model.iter_children (out iter, parent)) {
        do {
            string name;
            model.get (iter, Files.ListModel.ColumnID.FILENAME, out name);
            result.append (name == "" ? "-" : name);
            result.append_c (' ');
        } while (model.iter_next (ref iter));
    }

    return result.str.strip ();
}

void test_rows_sort_and_leave () {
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

    model.set_sorting_on ();
    model.set_sort_column_id (Files.ListModel.ColumnID.FILENAME, Gtk.SortType.DESCENDING);
    model.set_sort_column_id (Files.ListModel.ColumnID.FILENAME, Gtk.SortType.ASCENDING);
    assert_cmpstr (names (model), CompareOperator.EQ, "z a.txt b.txt");

    model.set_should_sort_directories_first (false);
    assert_true (model.sort_pending);
    wait_until (() => !model.sort_pending);
    assert_cmpstr (names (model), CompareOperator.EQ, "a.txt b.txt z");

    model.set_sort_column_id (Files.ListModel.ColumnID.SIZE, Gtk.SortType.ASCENDING);
    assert_cmpstr (names (model), CompareOperator.EQ, "z b.txt a.txt");

    var tree_path = model.get_path_for_first_file (info_for (b));
    assert_true (model.file_for_path (tree_path) == info_for (b));
    assert_null (model.get_path_for_first_file (null));

    assert_true (model.remove_file (info_for (b), dir));
    assert_false (model.remove_file (info_for (b), dir));
    assert_cmpuint (model.get_length (), CompareOperator.EQ, 2);

    model.clear ();
    assert_true (model.is_empty);
    assert_cmpuint (model.get_length (), CompareOperator.EQ, 0);
}

void test_columns () {
    var path = scratch ();
    var file = info_for (write (path, "c.txt", "12345"));
    var model = new Files.ListModel ();
    model.add_file (file, load (path));

    Gtk.TreeIter iter;
    assert_true (model.get_iter_first (out iter));
    assert_true (model.file_for_iter (iter) == file);

    string name, size, type, modified, color;
    model.get (iter,
               Files.ListModel.ColumnID.FILENAME, out name,
               Files.ListModel.ColumnID.SIZE, out size,
               Files.ListModel.ColumnID.TYPE, out type,
               Files.ListModel.ColumnID.MODIFIED, out modified,
               Files.ListModel.ColumnID.COLOR, out color);
    assert_cmpstr (name, CompareOperator.EQ, "c.txt");
    assert_cmpstr (size, CompareOperator.EQ, "5 bytes");
    assert_cmpstr (type, CompareOperator.EQ, file.formated_type);
    assert_cmpstr (modified, CompareOperator.EQ, file.formated_modified);
    assert_null (color);

    file.color = 2;
    var changed_rows = 0;
    model.row_changed.connect (() => changed_rows++);
    model.file_changed (file, load (path));
    assert_cmpint (changed_rows, CompareOperator.GE, 1);
    model.get (iter, Files.ListModel.ColumnID.COLOR, out color);
    assert_cmpstr (color, CompareOperator.EQ, Files.Preferences.TAGS_COLORS[2]);

    Gdk.Pixbuf? pixbuf;
    model.icon_size = 32;
    model.get (iter, Files.ListModel.ColumnID.PIXBUF, out pixbuf);
    assert_nonnull (pixbuf);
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
    var dir = load (path);

    var model = new Files.ListModel ();
    model.add_file (info_for (File.new_for_path (sub)), dir);

    Gtk.TreeIter parent;
    assert_true (model.get_iter_first (out parent));
    // A placeholder keeps the expander there before anything is loaded
    assert_cmpstr (names (model, parent), CompareOperator.EQ, "-");

    Files.Directory subdir;
    assert_true (model.get_subdirectory (model.get_path (parent), out subdir));
    var loaded = false;
    subdir.done_loading.connect (() => loaded = true);
    subdir.init ();
    wait_until (() => loaded);
    model.load_subdirectory (subdir);
    assert_cmpstr (names (model, parent), CompareOperator.EQ, "shown");

    var unloaded = 0;
    model.subdirectory_unloaded.connect (() => unloaded++);
    assert_true (model.unload_subdirectory (parent));
    assert_cmpint (unloaded, CompareOperator.EQ, 1);
    assert_cmpstr (names (model, parent), CompareOperator.EQ, "-");
}

int main (string[] args) {
    if (!setup (ref args)) {
        return 77;
    }

    var suite = new TestSuite ("list-model");
    add (suite, "sort", test_rows_sort_and_leave);
    add (suite, "columns", test_columns);
    add (suite, "filter", test_filter_hides_files);
    add (suite, "subfolder", test_subfolder_loads_and_unloads);
    TestSuite.get_root ().add_suite ((owned) suite);
    return TestSupport.run ();
}
