/* Real copies, moves and deletions in a scratch folder, answering the dialogs they raise. */
using TestSupport;

Gtk.Window window;

/* What the next dialog is answered with, and what the dialogs seen so far said */
int dialog_answer;
string[] dialog_texts;

bool answer_dialogs () {
    foreach (unowned Gtk.Window toplevel in Gtk.Window.list_toplevels ()) {
        var dialog = toplevel as Granite.MessageDialog;
        // Answer once it has filled itself in, which a person could not beat
        if (dialog != null && dialog.visible && dialog.primary_text != "") {
            dialog_texts += dialog.primary_text;
            dialog.response (dialog_answer);
            dialog.hide ();
        }
    }

    return Source.CONTINUE;
}

void expect_dialog (int answer) {
    dialog_answer = answer;
    dialog_texts = {};
}

void transfer (File source, File dest_dir, Gdk.DragAction action) {
    var files = new List<File> ();
    files.append (source);
    var done = false;
    Files.FileOperations.copy_move_link.begin (files, dest_dir, action, window, null, (obj, res) => {
        try {
            Files.FileOperations.copy_move_link.end (res);
        } catch (Error e) {
            assert_true (e is IOError.CANCELLED);
        }

        done = true;
    });
    wait_until (() => done);
    spin (50);
}

void delete_file (File file) {
    var files = new List<File> ();
    files.append (file);
    var done = false;
    Files.FileOperations.@delete.begin (files, window, false, null, (obj, res) => {
        try {
            Files.FileOperations.@delete.end (res);
        } catch (Error e) {
            assert_true (e is IOError.CANCELLED);
        }

        done = true;
    });
    wait_until (() => done);
    spin (50);
}

bool undo () {
    var done = false;
    var result = false;
    Files.UndoManager.instance ().undo.begin (window, null, (obj, res) => {
        try {
            result = Files.UndoManager.instance ().undo.end (res);
        } catch (Error e) {
            error (e.message);
        }

        done = true;
    });
    wait_until (() => done);
    spin (50);
    return result;
}

bool redo () {
    var done = false;
    var result = false;
    Files.UndoManager.instance ().redo.begin (window, null, (obj, res) => {
        try {
            result = Files.UndoManager.instance ().redo.end (res);
        } catch (Error e) {
            error (e.message);
        }

        done = true;
    });
    wait_until (() => done);
    spin (50);
    return result;
}

void test_copy_then_undo_and_redo () {
    var from = scratch ();
    var to = scratch ();
    var source = write (from, "a.txt", "hello");
    var copy = File.new_for_path (Path.build_filename (to, "a.txt"));

    transfer (source, File.new_for_path (to), Gdk.DragAction.COPY);
    assert_cmpstr (read (copy), CompareOperator.EQ, "hello");
    assert_true (source.query_exists ());

    var manager = Files.UndoManager.instance ();
    assert_cmpstr (manager.get_next_undo_description (), CompareOperator.EQ, "Undo Copy");
    assert_false (manager.can_redo ());

    assert_true (undo ());
    assert_false (copy.query_exists ());
    assert_true (source.query_exists ());
    assert_cmpstr (manager.get_next_redo_description (), CompareOperator.EQ, "Redo Copy");

    assert_true (redo ());
    assert_cmpstr (read (copy), CompareOperator.EQ, "hello");
}

void test_copy_folder () {
    var from = scratch ();
    var to = scratch ();
    var folder = Path.build_filename (from, "folder");
    DirUtils.create (folder, 0700);
    DirUtils.create (Path.build_filename (folder, "inner"), 0700);
    write (folder, "one", "1");
    write (Path.build_filename (folder, "inner"), "two", "2");

    transfer (File.new_for_path (folder), File.new_for_path (to), Gdk.DragAction.COPY);
    assert_cmpstr (read (File.new_for_path (Path.build_filename (to, "folder", "one"))), CompareOperator.EQ, "1");
    assert_cmpstr (read (File.new_for_path (Path.build_filename (to, "folder", "inner", "two"))),
                   CompareOperator.EQ, "2");

    // Copying beside itself makes a duplicate under another name
    transfer (File.new_for_path (folder), File.new_for_path (from), Gdk.DragAction.COPY);
    assert_true (FileUtils.test (Path.build_filename (from, "folder (copy)", "inner", "two"), FileTest.EXISTS));
}

void test_move_and_undo () {
    var from = scratch ();
    var to = scratch ();
    var source = write (from, "m.txt", "moved");
    var target = File.new_for_path (Path.build_filename (to, "m.txt"));

    transfer (source, File.new_for_path (to), Gdk.DragAction.MOVE);
    assert_false (source.query_exists ());
    assert_cmpstr (read (target), CompareOperator.EQ, "moved");

    undo ();
    assert_true (source.query_exists ());
    assert_false (target.query_exists ());

    redo ();
    assert_false (source.query_exists ());
    assert_true (target.query_exists ());
}

void test_link_and_undo () {
    var from = scratch ();
    var to = scratch ();
    var source = write (from, "l.txt", "linked");

    transfer (source, File.new_for_path (to), Gdk.DragAction.LINK);
    var links = 0;
    try {
        var dir = Dir.open (to);
        string? name;
        while ((name = dir.read_name ()) != null) {
            assert_true (FileUtils.test (Path.build_filename (to, name), FileTest.IS_SYMLINK));
            links++;
        }
    } catch (Error e) {
        error (e.message);
    }

    assert_cmpint (links, CompareOperator.EQ, 1);
    undo ();
    assert_false (FileUtils.test (Path.build_filename (to, "Link to l.txt"), FileTest.EXISTS));
    assert_true (source.query_exists ());
}

void conflict (int response, out File source, out File target) {
    var from = scratch ();
    var to = scratch ();
    source = write (from, "same.txt", "new contents");
    target = write (to, "same.txt", "old");
    expect_dialog (response);
    transfer (source, File.new_for_path (to), Gdk.DragAction.COPY);
    assert_cmpint (dialog_texts.length, CompareOperator.EQ, 1);
    assert_cmpstr (dialog_texts[0], CompareOperator.EQ, "Replace file \"same.txt\"?");
}

void test_conflict_replace () {
    File source, target;
    conflict (Files.FileConflictDialog.ResponseType.REPLACE, out source, out target);
    assert_cmpstr (read (target), CompareOperator.EQ, "new contents");
}

void test_conflict_skip () {
    File source, target;
    conflict (Files.FileConflictDialog.ResponseType.SKIP, out source, out target);
    assert_cmpstr (read (target), CompareOperator.EQ, "old");
}

void test_conflict_cancel () {
    File source, target;
    conflict (Gtk.ResponseType.CANCEL, out source, out target);
    assert_cmpstr (read (target), CompareOperator.EQ, "old");
}

/* Closing the dialog before it has read the files must not leave it being filled in later */
void test_conflict_closed_early () {
    var from = scratch ();
    var to = scratch ();
    var source = write (from, "early.txt", "new contents");
    var target = write (to, "early.txt", "old");

    expect_dialog (Gtk.ResponseType.CANCEL);
    var dialog = new Files.FileConflictDialog (window, source, target, File.new_for_path (to));
    dialog.destroy ();
    dialog = null;
    wait_until (() => Files.File.get (source).info != null && Files.File.get (target).info != null);
    spin (200);
}

void test_delete_asks_first () {
    var dir = scratch ();
    var file = write (dir, "doomed");

    expect_dialog (0); // Cancel
    delete_file (file);
    assert_cmpint (dialog_texts.length, CompareOperator.EQ, 1);
    assert_cmpstr (dialog_texts[0], CompareOperator.EQ, "Permanently delete “doomed”?");
    assert_true (file.query_exists ());

    expect_dialog (1); // Delete
    delete_file (file);
    assert_false (file.query_exists ());
}

void test_delete_folder () {
    var dir = scratch ();
    var folder = Path.build_filename (dir, "tree");
    DirUtils.create (folder, 0700);
    write (folder, "leaf");

    expect_dialog (1);
    delete_file (File.new_for_path (folder));
    assert_false (FileUtils.test (folder, FileTest.EXISTS));
}

void test_new_folder_and_file () {
    var dir = scratch ();
    File? folder = null;
    var done = false;
    Files.FileOperations.new_folder.begin (window, File.new_for_path (dir), null, (obj, res) => {
        try {
            folder = Files.FileOperations.new_folder.end (res);
        } catch (Error e) {
            error (e.message);
        }

        done = true;
    });
    wait_until (() => done);
    spin (50);
    assert_true (folder.query_file_type (FileQueryInfoFlags.NONE) == FileType.DIRECTORY);

    undo ();
    assert_false (folder.query_exists ());
    redo ();
    assert_true (folder.query_exists ());

    File? created = null;
    done = false;
    Files.FileOperations.new_file.begin (window, File.new_for_path (dir).get_uri (), "note.txt", "text", 4, null,
                                         (obj, res) => {
        try {
            created = Files.FileOperations.new_file.end (res);
        } catch (Error e) {
            error (e.message);
        }

        done = true;
    });
    wait_until (() => done);
    spin (50);
    assert_cmpstr (created.get_basename (), CompareOperator.EQ, "note.txt");
    assert_cmpstr (read (created), CompareOperator.EQ, "text");

    undo ();
    assert_false (created.query_exists ());
}

void test_new_file_from_template () {
    var dir = scratch ();
    var template = write (scratch (), "Template.txt", "from template");
    File? created = null;
    var done = false;
    Files.FileOperations.new_file_from_template.begin (window, File.new_for_path (dir), "made.txt", template, null,
                                                       (obj, res) => {
        try {
            created = Files.FileOperations.new_file_from_template.end (res);
        } catch (Error e) {
            error (e.message);
        }

        done = true;
    });
    wait_until (() => done);
    spin (50);
    assert_cmpstr (read (created), CompareOperator.EQ, "from template");
}

void test_rename_undo () {
    var dir = scratch ();
    var file = write (dir, "before");
    File? renamed = null;
    var done = false;
    Files.FileUtils.set_file_display_name.begin (file, "after", null, (obj, res) => {
        try {
            renamed = Files.FileUtils.set_file_display_name.end (res);
        } catch (Error e) {
            error (e.message);
        }

        done = true;
    });
    wait_until (() => done);
    assert_cmpstr (renamed.get_basename (), CompareOperator.EQ, "after");
    assert_cmpstr (Files.UndoManager.instance ().get_next_undo_description (), CompareOperator.EQ, "Undo Rename");

    undo ();
    assert_true (file.query_exists ());
    assert_false (renamed.query_exists ());
    redo ();
    assert_true (renamed.query_exists ());
}

void test_history_is_bounded_and_forgets_redo () {
    var manager = Files.UndoManager.instance ();
    var dir = File.new_for_path (scratch ());
    var menu_updates = 0;
    var handler = manager.request_menu_update.connect (() => menu_updates++);

    // Nothing that was made while undoing is recorded
    manager.add_action (null);
    assert_cmpint (menu_updates, CompareOperator.EQ, 0);

    var levels = manager.undo_levels;
    for (int i = 0; i < levels + 5; i++) {
        manager.add_rename_action (dir.get_child ("n%d".printf (i)), "o%d".printf (i));
    }

    assert_cmpint (menu_updates, CompareOperator.EQ, (int) levels + 5);

    // Renaming files that are gone fails, but the history still walks back
    var undone = 0;
    while (manager.can_undo ()) {
        var done = false;
        manager.undo.begin (window, null, (obj, res) => {
            try {
                manager.undo.end (res);
            } catch (Error e) {
                assert_true (e is IOError);
            }

            done = true;
        });
        wait_until (() => done);
        undone++;
    }

    assert_cmpint (undone, CompareOperator.EQ, (int) levels);
    assert_true (manager.can_redo ());

    manager.add_rename_action (dir.get_child ("x"), "y");
    assert_false (manager.can_redo ());

    manager.disconnect (handler);
}

void test_directory_hears_about_changes () {
    var path = scratch ();
    var dir = Files.Directory.from_gfile (File.new_for_path (path));
    var loaded = false;
    dir.done_loading.connect (() => loaded = true);
    dir.init ();
    wait_until (() => loaded);

    string[] added = {};
    string[] deleted = {};
    dir.file_added.connect ((file) => {
        if (file != null) {
            added += file.basename;
        }
    });
    dir.file_deleted.connect ((file) => deleted += file.basename);

    assert_cmpuint (dir.displayed_files_count, CompareOperator.EQ, 0);
    var one = write (path, "one");
    Files.FileChanges.queue_file_added (one);
    Files.FileChanges.queue_file_changed (one);
    Files.FileChanges.consume_changes (true);
    wait_until (() => "one" in added);
    assert_cmpuint (dir.displayed_files_count, CompareOperator.EQ, 1);

    var two = File.new_for_path (Path.build_filename (path, "two"));
    try {
        one.move (two, FileCopyFlags.NONE);
    } catch (Error e) {
        error (e.message);
    }

    Files.FileChanges.queue_file_moved (one, two);
    Files.FileChanges.consume_changes (true);
    wait_until (() => "two" in added && "one" in deleted);

    FileUtils.remove (two.get_path ());
    Files.FileChanges.queue_file_removed (two);
    Files.FileChanges.consume_changes (true);
    wait_until (() => "two" in deleted);
    assert_cmpuint (dir.displayed_files_count, CompareOperator.EQ, 0);
}

Files.Directory load (string path) {
    var dir = Files.Directory.from_gfile (File.new_for_path (path));
    var loaded = false;
    dir.done_loading.connect (() => loaded = true);
    dir.init ();
    wait_until (() => loaded);
    return dir;
}

File create (string folder, string name) {
    var file = File.new_build_filename (folder, name);
    try {
        file.create (FileCreateFlags.NONE);
    } catch (Error e) {
        error (e.message);
    }

    return file;
}

void test_changes_in_several_folders () {
    var top = scratch ();
    var first = scratch ();
    var second = scratch ();
    var middle = Path.build_filename (top, "middle");
    var bottom = Path.build_filename (middle, "bottom");
    if (DirUtils.create_with_parents (bottom, 0700) != 0) {
        error ("Cannot make %s", bottom);
    }

    var first_dir = load (first);
    var second_dir = load (second);
    // Made in place: the monitors would ask after the temporary file of an atomic write, which is soon gone
    Files.FileChanges.queue_file_added (create (first, "here"));
    Files.FileChanges.queue_file_added (create (second, "there"));
    Files.FileChanges.consume_changes (true);
    assert_cmpuint (first_dir.displayed_files_count, CompareOperator.EQ, 1);
    assert_cmpuint (second_dir.displayed_files_count, CompareOperator.EQ, 1);

    // A shown folder hears that it has gone, when the folder above it is not shown but one further up is
    var top_dir = load (top);
    var bottom_dir = load (bottom);
    var gone = false;
    bottom_dir.file_deleted.connect ((file) => gone = gone || file == bottom_dir.file);
    DirUtils.remove (bottom);
    Files.FileChanges.queue_file_removed (File.new_for_path (bottom));
    Files.FileChanges.consume_changes (true);
    wait_until (() => gone);
    assert_nonnull (top_dir);
}

int main (string[] args) {
    if (!setup (ref args)) {
        return 77;
    }

    window = new Gtk.ApplicationWindow (application);
    Timeout.add (20, answer_dialogs);

    Test.add_func ("/operations/copy-undo-redo", test_copy_then_undo_and_redo);
    Test.add_func ("/operations/copy-folder", test_copy_folder);
    Test.add_func ("/operations/move-undo", test_move_and_undo);
    Test.add_func ("/operations/link-undo", test_link_and_undo);
    Test.add_func ("/operations/conflict-replace", test_conflict_replace);
    Test.add_func ("/operations/conflict-skip", test_conflict_skip);
    Test.add_func ("/operations/conflict-cancel", test_conflict_cancel);
    Test.add_func ("/operations/conflict-closed-early", test_conflict_closed_early);
    Test.add_func ("/operations/delete-confirm", test_delete_asks_first);
    Test.add_func ("/operations/delete-folder", test_delete_folder);
    Test.add_func ("/operations/new-folder-and-file", test_new_folder_and_file);
    Test.add_func ("/operations/template", test_new_file_from_template);
    Test.add_func ("/operations/rename-undo", test_rename_undo);
    Test.add_func ("/operations/history", test_history_is_bounded_and_forgets_redo);
    Test.add_func ("/operations/several-folders", test_changes_in_several_folders);
    Test.add_func ("/operations/directory-changes", test_directory_hears_about_changes);
    return Test.run ();
}
