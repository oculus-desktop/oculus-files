using TestSupport;

Files.File info_for (File location) {
    var file = Files.File.get (location);
    file.query_update ();
    return file;
}

/* What another program would read from the clipboard */
string clipboard_text (string mime_type) {
    var clipboard = Gdk.Display.get_default ().get_clipboard ();
    string? result = null;
    var output = new MemoryOutputStream.resizable ();
    clipboard.get_content ().write_mime_type_async.begin (mime_type, output, Priority.DEFAULT, null, (obj, res) => {
        try {
            ((Gdk.ContentProvider) obj).write_mime_type_async.end (res);
            output.write ({ 0 });
            output.close ();
            result = (string) output.steal_data ();
        } catch (Error e) {
            error (e.message);
        }
    });
    wait_until (() => result != null);
    return result;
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
    assert_true (manager.can_paste);
    assert_true (manager.has_file (file));
    assert_false (manager.has_cutted_file (file));
    assert_false (manager.files_linked);
    assert_cmpstr (clipboard_text ("x-special/gnome-copied-files"), CompareOperator.EQ,
                   "copy" + source.get_uri () + "\r\n");
    assert_cmpstr (clipboard_text ("text/plain;charset=utf-8"), CompareOperator.EQ, source.get_path ());
    assert_false (Gdk.Display.get_default ().get_clipboard ().get_formats ().contain_mime_type ("image/png"));

    paste (manager, File.new_for_path (to));
    wait_until (() => FileUtils.test (Path.build_filename (to, "clip.txt"), FileTest.EXISTS));
    assert_true (source.query_exists ());
    // Copied files can be pasted again
    assert_true (manager.can_paste);
}

void test_cut_and_paste () {
    var manager = Files.ClipboardManager.get_for_display ();
    var from = scratch ();
    var to = scratch ();
    var source = write (from, "cut.txt", "cut");
    var file = info_for (source);
    var files = new List<Files.File> ();
    files.append (file);

    var changed = 0;
    var handler = file.changed.connect (() => changed++);
    manager.cut_files (files);
    assert_true (manager.can_paste);
    assert_true (manager.has_cutted_file (file));
    assert_true (manager.has_cutted_file (null));
    assert_true (Marble.FileItemState.CUT in file.get_state ());
    assert_cmpint (changed, CompareOperator.EQ, 1);
    assert_true (clipboard_text ("x-special/gnome-copied-files").has_prefix ("cut"));

    paste (manager, File.new_for_path (to));
    wait_until (() => FileUtils.test (Path.build_filename (to, "cut.txt"), FileTest.EXISTS));
    assert_false (source.query_exists ());
    // They can only be moved once
    assert_false (manager.can_paste);
    assert_false (manager.has_cutted_file (null));
    file.disconnect (handler);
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

void test_image_and_somebody_else () {
    var manager = Files.ClipboardManager.get_for_display ();
    var path = Path.build_filename (scratch (), "picture.png");
    var pixbuf = new Gdk.Pixbuf (Gdk.Colorspace.RGB, false, 8, 8, 8);
    pixbuf.fill (0x336699ffu);
    try {
        pixbuf.save (path, "png");
    } catch (Error e) {
        error (e.message);
    }

    var files = new List<Files.File> ();
    files.append (info_for (File.new_for_path (path)));
    manager.cut_files (files);
    var clipboard = Gdk.Display.get_default ().get_clipboard ();
    assert_true (clipboard.get_formats ().contain_mime_type ("image/png"));

    // Something else is copied: the files are no longer on the clipboard
    clipboard.set_text ("words");
    assert_false (manager.can_paste);
    assert_false (manager.has_cutted_file (null));
}

int main (string[] args) {
    if (!setup (ref args)) {
        return 77;
    }

    // Only a window with the keyboard may put things on a Wayland clipboard
    var window = new Gtk.Window ();
    window.present ();
    wait_until (() => window.is_active);
    spin (200);

    var suite = new TestSuite ("clipboard");
    add (suite, "copy", test_copy_and_paste);
    add (suite, "cut", test_cut_and_paste);
    add (suite, "link", test_link_and_destroyed_file);
    add (suite, "image", test_image_and_somebody_else);
    TestSuite.get_root ().add_suite ((owned) suite);
    return TestSupport.run ();
}
