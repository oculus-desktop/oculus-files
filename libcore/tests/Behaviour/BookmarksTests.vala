/* The sidebar bookmarks against a bookmarks file in a throwaway HOME. */
using TestSupport;

string bookmarks_path;

string saved () {
    string contents = "";
    try {
        FileUtils.get_contents (bookmarks_path, out contents);
    } catch (Error e) {
        // Being rewritten
    }

    return contents;
}

string uris (Files.BookmarkList list) {
    var result = new StringBuilder ();
    foreach (unowned var bookmark in list.list) {
        result.append (Path.get_basename (bookmark.uri));
        result.append_c (' ');
    }

    return result.str.strip ();
}

void test_load_edit_and_save () {
    var base_dir = scratch ();
    var one = File.new_for_path (Path.build_filename (base_dir, "one"));
    var two = File.new_for_path (Path.build_filename (base_dir, "two"));
    var three = File.new_for_path (Path.build_filename (base_dir, "three"));
    DirUtils.create (one.get_path (), 0700);
    DirUtils.create (two.get_path (), 0700);
    DirUtils.create (three.get_path (), 0700);

    DirUtils.create_with_parents (Path.get_dirname (bookmarks_path), 0700);
    try {
        FileUtils.set_contents (bookmarks_path, "%s First\n%s\n".printf (one.get_uri (), two.get_uri ()));
    } catch (Error e) {
        error (e.message);
    }

    var list = Files.BookmarkList.get_instance ();
    var loaded = false;
    list.loaded.connect (() => loaded = true);
    wait_until (() => loaded);
    assert_cmpstr (uris (list), CompareOperator.EQ, "one two");
    assert_cmpstr (list.list.data.custom_name, CompareOperator.EQ, "First");

    list.insert_uri_at_end (three.get_uri (), "Last");
    wait_until (() => "%s Last".printf (three.get_uri ()) in saved ());

    // One bookmark per folder, and none for the root, which the sidebar already has
    list.insert_uri_at_end (three.get_uri (), "Again");
    list.insert_uri_at_end ("file:///");
    assert_cmpstr (uris (list), CompareOperator.EQ, "one two three");

    list.rename_item_with_uri (two.get_uri (), "Second");
    wait_until (() => "%s Second".printf (two.get_uri ()) in saved ());
    // Naming a bookmark after its folder is no custom name at all
    list.rename_item_with_uri (two.get_uri (), "two");
    wait_until (() => !("Second" in saved ()));
    assert_false ("%s two".printf (two.get_uri ()) in saved ());

    list.move_item_uri (three.get_uri (), -2);
    assert_cmpstr (uris (list), CompareOperator.EQ, "three one two");
    wait_until (() => saved ().has_prefix (three.get_uri ()));

    list.delete_items_with_uri (one.get_uri ());
    assert_cmpstr (uris (list), CompareOperator.EQ, "three two");
    wait_until (() => !(one.get_uri () in saved ()));
}

void test_bookmark () {
    var dir = scratch ();
    var folder = new Files.Bookmark.from_uri (File.new_for_path (dir).get_uri (), "Mine");
    assert_cmpstr (folder.custom_name, CompareOperator.EQ, "Mine");
    assert_false (folder.uri_known_not_to_exist ());
    assert_cmpstr (folder.copy ().custom_name, CompareOperator.EQ, "Mine");
    assert_nonnull (folder.get_icon ());
    assert_cmpint (Files.Bookmark.compare_with (folder, folder.copy ()), CompareOperator.EQ, 0);

    var missing = new Files.Bookmark.from_uri (File.new_for_path (dir + "/gone").get_uri ());
    assert_true (missing.uri_known_not_to_exist ());
    assert_cmpint (Files.Bookmark.compare_with (folder, missing), CompareOperator.EQ, 1);

    var remote = new Files.Bookmark.from_uri ("sftp://example.invalid/srv");
    assert_false (remote.uri_known_not_to_exist ());

    var doomed = write (dir, "doomed");
    var bookmark = new Files.Bookmark.from_uri (doomed.get_uri ());
    var deleted = false;
    bookmark.deleted.connect (() => deleted = true);
    spin (100);
    FileUtils.remove (doomed.get_path ());
    wait_until (() => deleted);
}

int main (string[] args) {
    // A HOME for this run alone: bookmarks live under it
    var home = scratch ();
    Environment.set_variable ("HOME", home, true);
    Environment.set_variable ("XDG_CONFIG_HOME", Path.build_filename (home, ".config"), true);
    if (!setup (ref args)) {
        return 77;
    }

    bookmarks_path = Path.build_filename (Environment.get_user_config_dir (), "gtk-3.0", "bookmarks");
    var suite = new TestSuite ("bookmarks");
    add (suite, "list", test_load_edit_and_save);
    add (suite, "bookmark", test_bookmark);
    TestSuite.get_root ().add_suite ((owned) suite);
    return TestSupport.run ();
}
