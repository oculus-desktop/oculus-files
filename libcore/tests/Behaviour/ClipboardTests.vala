using TestSupport;

Files.File info_for (File location) {
    var file = Files.File.get (location);
    file.query_update ();
    return file;
}

string clipboard_text (string target) {
    var clipboard = Gtk.Clipboard.get_default (Gdk.Display.get_default ());
    var data = clipboard.wait_for_contents (Gdk.Atom.intern (target, false));
    assert_nonnull (data);
    return ((string) data.get_data ()).substring (0, data.get_length ());
}

void paste (Files.ClipboardManager manager, File dest) {
    var done = false;
    manager.paste_files.begin (dest, null, (obj, res) => {
        manager.paste_files.end (res);
        done = true;
    });
    wait_until (() => done);
    spin (100);
}

void test_copy_and_paste () {
    var manager = Files.ClipboardManager.get_for_display ();
    assert_true (manager == Files.ClipboardManager.get_for_display ());

    var from = scratch ();
    var to = scratch ();
    var source = write (from, "clip.txt", "clip");
    var file = info_for (source);
    var files = new List<Files.File> ();
    files.append (file);

    manager.copy_files (files);
    wait_until (() => manager.can_paste);
    assert_true (manager.has_file (file));
    assert_false (manager.has_cutted_file (file));
    assert_false (manager.files_linked);
    assert_true (clipboard_text ("x-special/gnome-copied-files").has_prefix ("copy"));
    assert_true ("clip.txt" in clipboard_text ("UTF8_STRING"));

    paste (manager, File.new_for_path (to));
    wait_until (() => FileUtils.test (Path.build_filename (to, "clip.txt"), FileTest.EXISTS));
    assert_true (source.query_exists ());
}

void test_cut_and_paste () {
    var manager = Files.ClipboardManager.get_for_display ();
    var from = scratch ();
    var to = scratch ();
    var source = write (from, "cut.txt", "cut");
    var file = info_for (source);
    var files = new List<Files.File> ();
    files.append (file);

    manager.cut_files (files);
    wait_until (() => manager.can_paste);
    assert_true (manager.has_cutted_file (file));
    assert_true (manager.has_cutted_file (null));
    assert_true (clipboard_text ("x-special/gnome-copied-files").has_prefix ("cut"));

    paste (manager, File.new_for_path (to));
    wait_until (() => FileUtils.test (Path.build_filename (to, "cut.txt"), FileTest.EXISTS));
    assert_false (source.query_exists ());
}

void test_link_and_destroyed_file () {
    var manager = Files.ClipboardManager.get_for_display ();
    var file = info_for (write (scratch (), "link.txt"));
    var files = new List<Files.File> ();
    files.append (file);

    manager.copy_link_files (files);
    assert_true (manager.files_linked);
    assert_true (clipboard_text ("x-special/gnome-copied-files").has_prefix ("link"));

    // A file that goes away is no longer offered
    file.destroy ();
    assert_false (manager.has_file (file));
}

int main (string[] args) {
    if (!setup (ref args)) {
        return 77;
    }

    var suite = new TestSuite ("clipboard");
    add (suite, "copy", test_copy_and_paste);
    add (suite, "cut", test_cut_and_paste);
    add (suite, "link", test_link_and_destroyed_file);
    TestSuite.get_root ().add_suite ((owned) suite);
    return TestSupport.run ();
}
