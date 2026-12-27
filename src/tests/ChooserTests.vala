/* The open and save dialogs, asked for over D-Bus as the desktop portal asks */
string root;
DBusConnection bus;
uint requests = 0;

public class Reply : Object {
    public bool done = false;
    public uint response = 99;
    public HashTable<string, Variant> results = new HashTable<string, Variant> (str_hash, str_equal);

    public string uris () {
        var value = results.lookup ("uris");
        if (value == null) {
            return "";
        }

        return string.joinv (" ", value.get_strv ());
    }
}

/* Asks for a dialog; the reply fills in once the dialog is answered */
Reply ask (string method, VariantBuilder options, out string handle, string shared_parent = "") {
    handle = "/org/freedesktop/portal/desktop/request/test/r%u".printf (++requests);
    var parent = shared_parent != "" ? shared_parent.dup () : "test%u".printf (requests);

    var reply = new Reply ();
    bus.call.begin (
        bus.unique_name, "/org/freedesktop/portal/desktop", "org.freedesktop.impl.portal.FileChooser", method,
        new Variant ("(osssa{sv})", handle, "org.example.App", parent, "Pick", options),
        new VariantType ("(ua{sv})"), DBusCallFlags.NONE, int.MAX, null,
        (obj, res) => {
            try {
                var answer = bus.call.end (res);
                uint response;
                VariantIter iter;
                answer.get ("(ua{sv})", out response, out iter);
                reply.response = response;
                string key;
                Variant value;
                while (iter.next ("{sv}", out key, out value)) {
                    reply.results.insert (key, value);
                }
            } catch (Error e) {
                error (e.message);
            }

            reply.done = true;
        }
    );

    return reply;
}

VariantBuilder options () {
    var builder = new VariantBuilder (VariantType.VARDICT);
    builder.add ("{sv}", "current_folder", new Variant.bytestring (root));
    return builder;
}

Files.View.ChooserWindow dialog () {
    Harness.wait_until (
        () => Harness.find_toplevel (typeof (Files.View.ChooserWindow)) != null, "the dialog"
    );
    var window = (Files.View.ChooserWindow) Harness.find_toplevel (typeof (Files.View.ChooserWindow));
    var content = Harness.find<Files.View.ViewContainer> (window);
    Harness.wait_until (() => !content.is_loading && !content.is_frozen, "the dialog's folder");
    Harness.spin (300);
    return window;
}

Files.View.ViewContainer container (Gtk.Window window) {
    return Harness.find<Files.View.ViewContainer> (window);
}

void pick (Gtk.Window window, string[] names) {
    var files = new List<GLib.File> ();
    foreach (var name in names) {
        files.append (File.new_for_path (Path.build_filename (root, name)));
    }

    container (window).view.select_glib_files (files, files.data);
    Harness.spin (300);
}

Gtk.Button button (Gtk.Window window, string label) {
    var found = Harness.find_button (window, label);
    assert_nonnull (found);
    return found;
}

void finish (Reply reply) {
    Harness.wait_until (() => reply.done, "the reply");
    Harness.spin ();
}

string uri (string name) {
    return File.new_for_path (Path.build_filename (root, name)).get_uri ();
}

void test_open () {
    string handle;
    var reply = ask ("OpenFile", options (), out handle);
    var window = dialog ();
    assert_cmpstr (window.title, CompareOperator.EQ, "Pick");
    var accept = button (window, "Open");
    assert_false (accept.sensitive);

    pick (window, { "alpha.txt" });
    assert_true (accept.sensitive);
    accept.clicked ();
    finish (reply);

    assert_cmpuint (reply.response, CompareOperator.EQ, 0);
    assert_cmpstr (reply.uris (), CompareOperator.EQ, uri ("alpha.txt"));
    assert_true (reply.results.lookup ("writable").get_boolean ());
    /* The file is remembered for the app that asked */
    var recent = Gtk.RecentManager.get_default ();
    Harness.wait_until (() => recent.has_item (uri ("alpha.txt")), "the recent file");
}

void test_open_multiple_read_only () {
    var builder = options ();
    builder.add ("{sv}", "multiple", new Variant.boolean (true));
    builder.add ("{sv}", "modal", new Variant.boolean (false));
    builder.add ("{sv}", "accept_label", new Variant.string ("Attach"));
    string handle;
    var reply = ask ("OpenFile", builder, out handle);
    var window = dialog ();
    assert_false (window.modal);
    pick (window, { "alpha.txt", "beta.log" });

    var checks = Harness.find_all (window, typeof (Gtk.CheckButton));
    for (uint i = 0; i < checks.length; i++) {
        var check = (Gtk.CheckButton) checks[i];
        if (check.label == "Open Files as Read Only") {
            check.active = true;
        }
    }

    button (window, "Attach").clicked ();
    finish (reply);
    assert_cmpuint (reply.response, CompareOperator.EQ, 0);
    var chosen = reply.results.lookup ("uris").get_strv ();
    assert_cmpint (chosen.length, CompareOperator.EQ, 2);
    assert_true (uri ("alpha.txt") in chosen);
    assert_true (uri ("beta.log") in chosen);
    assert_false (reply.results.lookup ("writable").get_boolean ());
}

void test_open_into_folder () {
    string handle;
    var reply = ask ("OpenFile", options (), out handle);
    var window = dialog ();
    pick (window, { "sub" });
    button (window, "Open").clicked ();
    Harness.wait_until (
        () => container (window).location.get_path () == Path.build_filename (root, "sub"), "the folder"
    );
    assert_false (reply.done);
    Harness.spin (300);

    /* Back and up work as in Files */
    window.activate_action ("go-to", new Variant.string ("UP"));
    Harness.wait_until (() => container (window).location.get_path () == root, "the parent");
    Harness.spin (300);
    window.activate_action ("back", new Variant.int32 (1));
    Harness.wait_until (() => container (window).location.get_path () != root, "back");
    Harness.spin (300);
    window.activate_action ("forward", new Variant.int32 (1));
    Harness.wait_until (() => container (window).location.get_path () == root, "forward");
    Harness.spin (300);
    window.activate_action ("go-to", new Variant.string ("HOME"));
    Harness.wait_until (
        () => container (window).location.get_path () == Environment.get_home_dir (), "home"
    );
    Harness.spin (300);

    button (window, "Cancel").clicked ();
    finish (reply);
    assert_cmpuint (reply.response, CompareOperator.EQ, 1);
    assert_cmpstr (reply.uris (), CompareOperator.EQ, "");
}

void test_select_folder () {
    var builder = options ();
    builder.add ("{sv}", "directory", new Variant.boolean (true));
    string handle;
    var reply = ask ("OpenFile", builder, out handle);
    var window = dialog ();
    /* With nothing selected, the folder shown is the one chosen */
    button (window, "Open").clicked ();
    finish (reply);
    assert_cmpuint (reply.response, CompareOperator.EQ, 0);
    assert_cmpstr (reply.uris (), CompareOperator.EQ, File.new_for_path (root).get_uri ());

    builder = options ();
    builder.add ("{sv}", "directory", new Variant.boolean (true));
    reply = ask ("OpenFile", builder, out handle);
    window = dialog ();
    pick (window, { "sub" });
    button (window, "Open").clicked ();
    finish (reply);
    assert_cmpstr (reply.uris (), CompareOperator.EQ, uri ("sub"));
}

Variant filter (string name, string pattern) {
    var entry = new Gtk.FileFilter ();
    entry.set_filter_name (name);
    entry.add_pattern (pattern);
    return entry.to_gvariant ();
}

void test_filters_and_choices () {
    var builder = options ();
    var filters = new VariantBuilder (new VariantType ("a(sa(us))"));
    filters.add_value (filter ("Texts", "*.txt"));
    filters.add_value (filter ("Logs", "*.log"));
    filters.add_value (filter ("Logs", "*.log"));
    builder.add ("{sv}", "filters", filters.end ());
    builder.add ("{sv}", "current_filter", filter ("Logs", "*.log"));
    var choices = new VariantBuilder (new VariantType ("a(ssa(ss)s)"));
    var none = new VariantBuilder (new VariantType ("a(ss)"));
    choices.add ("(ssa(ss)s)", "lock", "Lock", none, "false");
    var encodings = new VariantBuilder (new VariantType ("a(ss)"));
    encodings.add ("(ss)", "utf8", "Unicode");
    encodings.add ("(ss)", "latin", "Western");
    choices.add ("(ssa(ss)s)", "encoding", "Encoding", encodings, "utf8");
    builder.add ("{sv}", "choices", choices.end ());
    builder.add ("{sv}", "multiple", new Variant.boolean (true));

    string handle;
    var reply = ask ("OpenFile", builder, out handle);
    var window = dialog ();
    assert_cmpstr (window.filter.get_filter_name (), CompareOperator.EQ, "Logs");
    /* Only what the filter takes is listed */
    var view = ((Files.View.Slot) container (window).view).get_directory_view ();
    view.select_all ();
    Harness.spin (300);
    assert_cmpstr (names (view), CompareOperator.EQ, "beta.log sub");
    view.unselect_all ();

    /* Picking another filter lists again */
    Gtk.DropDown? filter_box = null;
    var boxes = Harness.find_all (window, typeof (Gtk.DropDown));
    for (uint i = 0; i < boxes.length; i++) {
        var box = (Gtk.DropDown) boxes[i];
        if (box.get_parent () is Files.FileChooserChoice) {
            box.selected = 1; /* Western */
        } else {
            filter_box = box;
        }
    }

    filter_box.selected = 0;
    Harness.spin (500);
    view = ((Files.View.Slot) container (window).view).get_directory_view ();
    view.select_all ();
    Harness.spin (300);
    assert_cmpstr (names (view), CompareOperator.EQ, "alpha.txt sub");
    view.unselect_all ();

    var checks = Harness.find_all (window, typeof (Gtk.CheckButton));
    for (uint i = 0; i < checks.length; i++) {
        var check = (Gtk.CheckButton) checks[i];
        if (check.get_parent () is Files.FileChooserChoice) {
            check.active = true;
        }
    }

    pick (window, { "alpha.txt" });
    button (window, "Select").clicked ();
    finish (reply);
    assert_cmpuint (reply.response, CompareOperator.EQ, 0);
    var picked = reply.results.lookup ("choices");
    /* The portal drops choices of any other type */
    assert_cmpstr (picked.get_type_string (), CompareOperator.EQ, "a(ss)");
    var all = new StringBuilder ();
    for (int i = 0; i < picked.n_children (); i++) {
        string id, value;
        picked.get_child_value (i).get ("(ss)", out id, out value);
        all.append ("%s=%s;".printf (id, value));
    }

    assert_cmpstr (all.str, CompareOperator.EQ, "lock=true;encoding=latin;");
    string chosen_filter;
    reply.results.lookup ("current_filter").get_child (0, "s", out chosen_filter);
    assert_cmpstr (chosen_filter, CompareOperator.EQ, "Texts");
}

string names (Files.AbstractDirectoryView view) {
    var found = new Gee.ArrayList<string> ();
    foreach (unowned var file in view.get_selected_files ()) {
        found.add (file.basename);
    }

    found.sort ();
    var joined = new StringBuilder ();
    foreach (var name in found) {
        joined.append (joined.len > 0 ? " " + name : name);
    }

    return joined.str;
}

/* The name of the file to save, once it has the keyboard */
Gtk.Entry name_entry (Gtk.Window window) {
    var entries = Harness.find_all (window, typeof (Gtk.Entry));
    Gtk.Entry? found = null;
    for (uint i = 0; i < entries.length; i++) {
        if (((Gtk.Entry) entries[i]).placeholder_text == "Enter new filename") {
            found = (Gtk.Entry) entries[i];
        }
    }

    assert_nonnull (found);
    Harness.wait_until (() => {
        var focus = window.get_focus ();
        return focus != null && focus.is_ancestor (found);
    }, "the name to have the keyboard");
    Harness.spin (200);
    return found;
}

void test_save () {
    var builder = options ();
    builder.add ("{sv}", "current_name", new Variant.string ("new.txt"));
    string handle;
    var reply = ask ("SaveFile", builder, out handle);
    var window = dialog ();
    var entry = name_entry (window);
    assert_cmpstr (entry.text, CompareOperator.EQ, "new.txt");
    int start, end;
    entry.get_selection_bounds (out start, out end);
    assert_cmpint (end, CompareOperator.EQ, 3);

    entry.text = "";
    assert_false (button (window, "Save").sensitive);
    /* Selecting a file offers its name; typing a folder's name goes there */
    pick (window, { "beta.log" });
    assert_cmpstr (entry.text, CompareOperator.EQ, "beta.log");
    entry.text = "sub";
    entry.activate ();
    Harness.wait_until (
        () => container (window).location.get_path () == Path.build_filename (root, "sub"), "the folder"
    );
    assert_cmpstr (entry.text, CompareOperator.EQ, "");
    Harness.spin (300);
    entry.text = "report.txt";
    button (window, "Save").clicked ();
    finish (reply);
    assert_cmpuint (reply.response, CompareOperator.EQ, 0);
    assert_cmpstr (reply.uris (), CompareOperator.EQ, uri ("sub/report.txt"));
}

void test_save_over_existing () {
    var builder = options ();
    builder.add ("{sv}", "current_name", new Variant.string ("alpha.txt"));
    string handle;
    var reply = ask ("SaveFile", builder, out handle);
    var window = dialog ();
    button (window, "Save").clicked ();
    Harness.wait_until (() => Harness.find_toplevel (typeof (Gtk.Dialog)) != null, "the question");
    var question = Harness.find_toplevel (typeof (Gtk.Dialog));
    assert_true ("Replace “alpha.txt”?" in Harness.label_text (question));
    button (question, "Cancel").clicked ();
    Harness.spin (300);
    /* Saying no leaves the dialog open */
    assert_false (reply.done);
    assert_true (window.visible);

    button (window, "Save").clicked ();
    Harness.wait_until (() => Harness.find_toplevel (typeof (Gtk.Dialog)) != null, "the question");
    button (Harness.find_toplevel (typeof (Gtk.Dialog)), "Replace").clicked ();
    finish (reply);
    assert_cmpuint (reply.response, CompareOperator.EQ, 0);
    assert_cmpstr (reply.uris (), CompareOperator.EQ, uri ("alpha.txt"));

    /* A link is named as one */
    FileUtils.symlink (Path.build_filename (root, "beta.log"), Path.build_filename (root, "link"));
    builder = options ();
    builder.add ("{sv}", "current_name", new Variant.string ("link"));
    reply = ask ("SaveFile", builder, out handle);
    window = dialog ();
    button (window, "Save").clicked ();
    Harness.wait_until (() => Harness.find_toplevel (typeof (Gtk.Dialog)) != null, "the question");
    question = Harness.find_toplevel (typeof (Gtk.Dialog));
    assert_true ("This file is a link to" in Harness.label_text (question));
    button (question, "Cancel").clicked ();
    Harness.spin ();
    window.close ();
    finish (reply);
    assert_cmpuint (reply.response, CompareOperator.EQ, 2);
    FileUtils.unlink (Path.build_filename (root, "link"));

    /* The file the app itself named is replaced without asking */
    builder = options ();
    builder.add ("{sv}", "current_file", new Variant.bytestring (Path.build_filename (root, "beta.log")));
    reply = ask ("SaveFile", builder, out handle);
    window = dialog ();
    button (window, "Save").clicked ();
    finish (reply);
    assert_cmpstr (reply.uris (), CompareOperator.EQ, uri ("beta.log"));
}

void test_save_files () {
    var builder = options ();
    builder.add ("{sv}", "files", new Variant.bytestring_array ({ "one", "../two" }));
    string handle;
    var reply = ask ("SaveFiles", builder, out handle);
    var window = dialog ();
    button (window, "Save").clicked ();
    finish (reply);
    assert_cmpuint (reply.response, CompareOperator.EQ, 0);
    /* Only the names are used, inside the folder chosen */
    assert_cmpstr (reply.uris (), CompareOperator.EQ, uri ("one") + " " + uri ("two"));
}

void test_closing () {
    string handle;
    var reply = ask ("SaveFile", options (), out handle, "same");
    var window = dialog ();
    /* One dialog for each parent window */
    string other;
    var refused = ask ("OpenFile", options (), out other, "same");
    finish (refused);
    assert_cmpuint (refused.response, CompareOperator.EQ, 2);
    refused = ask ("SaveFiles", options (), out other, "same");
    finish (refused);
    assert_cmpuint (refused.response, CompareOperator.EQ, 2);

    /* The portal closes the request when the app gives up */
    bus.call.begin (bus.unique_name, handle, "org.freedesktop.impl.portal.Request", "Close", null, null,
                    DBusCallFlags.NONE, -1, null);
    finish (reply);
    assert_cmpuint (reply.response, CompareOperator.EQ, 2);

    /* As does closing the window */
    reply = ask ("OpenFile", options (), out handle);
    window = dialog ();
    window.close_request ();
    finish (reply);
    assert_cmpuint (reply.response, CompareOperator.EQ, 2);
}

/* Typing in the view searches; Escape leaves the search, and then the dialog */
void test_dialog_keys () {
    if (!Harness.Input.start ()) {
        return;
    }

    string handle;
    var reply = ask ("OpenFile", options (), out handle);
    var window = dialog ();
    var view = ((Files.View.Slot) container (window).view).get_directory_view ();
    view.focus_view ();
    Harness.wait_until (() => {
        var focus = window.get_focus ();
        return focus != null && focus.is_ancestor (view);
    }, "the view to have the keyboard");

    var location = Harness.find<Files.View.Chrome.LocationBar> (window);
    Harness.Input.type ("b");
    Harness.wait_until (() => location.editing, "the search");
    var bar = Harness.find<Marble.NavigationBar> (location);
    assert_cmpstr (bar.text, CompareOperator.EQ, "b");
    Harness.wait_until (() => "beta.log" in Harness.label_text (bar.suggestions), "the match");
    Harness.spin (400);
    /* Return selects the match */
    Harness.Input.key (Gdk.Key.Return);
    Harness.wait_until (() => names (view) == "beta.log", "the match selected");
    assert_false (reply.done);
    assert_false (location.editing);
    button (window, "Cancel").clicked ();
    finish (reply);

    /* With Alt it is chosen */
    reply = ask ("OpenFile", options (), out handle);
    window = dialog ();
    location = Harness.find<Files.View.Chrome.LocationBar> (window);
    bar = Harness.find<Marble.NavigationBar> (location);
    window.activate_action ("find", new Variant.string ("bet"));
    Harness.wait_until (() => "beta.log" in Harness.label_text (bar.suggestions), "the match");
    Harness.spin (400);
    Harness.Input.key (Gdk.Key.Return, Gdk.ModifierType.ALT_MASK);
    finish (reply);
    assert_cmpuint (reply.response, CompareOperator.EQ, 0);
    assert_cmpstr (reply.uris (), CompareOperator.EQ, uri ("beta.log"));

    reply = ask ("OpenFile", options (), out handle);
    window = dialog ();
    Harness.Input.key (Gdk.Key.Escape);
    finish (reply);
    assert_cmpuint (reply.response, CompareOperator.EQ, 2);
}

void test_dialog_actions () {
    string handle;
    var reply = ask ("OpenFile", options (), out handle, "x11:1");
    var window = dialog ();
    var content = container (window);

    window.activate_action ("view-mode", new Variant.uint32 (Files.ViewMode.LIST));
    Harness.wait_until (() => content.view_mode == Files.ViewMode.LIST && !content.is_loading, "list view");
    Harness.spin (300);
    assert_cmpint (new Settings ("io.elementary.files.file-chooser").get_enum ("view-mode"), CompareOperator.EQ,
                   Files.ViewMode.LIST);

    var view = ((Files.View.Slot) content.view).get_directory_view ();
    var normal = view.zoom_level;
    window.activate_action ("zoom", new Variant.string ("ZOOM_IN"));
    assert_cmpint ((int) view.zoom_level, CompareOperator.GT, (int) normal);
    window.activate_action ("zoom", new Variant.string ("ZOOM_OUT"));
    assert_cmpint ((int) view.zoom_level, CompareOperator.EQ, (int) normal);
    window.activate_action ("zoom", new Variant.string ("ZOOM_NORMAL"));

    window.activate_action ("new-folder", null);
    var made = Path.build_filename (root, "untitled folder");
    Harness.wait_until (() => Harness.exists (made), "the new folder");
    view = ((Files.View.Slot) content.view).get_directory_view ();
    Harness.wait_until (() => view.renaming, "naming it");
    Harness.spin ();
    Harness.find<Marble.EditableLabel> (view).cancel ();
    Harness.spin (400);
    DirUtils.remove (made);
    Harness.spin (400);

    pick (window, { "sub" });
    window.activate_action ("bookmark", null);
    var bookmarks = Files.BookmarkList.get_instance ();
    Harness.wait_until (() => bookmarks.contains (new Files.Bookmark.from_uri (uri ("sub"))), "the bookmark");

    window.activate_action ("refresh", null);
    Harness.spin (600);
    window.activate_action ("edit-path", null);
    assert_true (Harness.find<Files.View.Chrome.LocationBar> (window).editing);
    window.activate_action ("focus-current-container", null);
    window.activate_action ("find", new Variant.string ("alp"));
    assert_true (Harness.find<Files.View.Chrome.LocationBar> (window).editing);
    window.activate_action ("focus-current-container", null);
    window.activate_action ("show-hiddenfiles", null);
    window.activate_action ("show-hiddenfiles", null);

    window.activate_action ("go-to", new Variant.string ("RECENT"));
    Harness.wait_until (() => content.location.has_uri_scheme ("recent"), "the recent files");
    Harness.spin (300);
    window.activate_action ("go-to", new Variant.string ("SERVER"));
    Harness.wait_until (
        () => Harness.find_toplevel (typeof (PF.ConnectServerDialog)) != null, "the server question"
    );
    var server = (Gtk.Dialog) Harness.find_toplevel (typeof (PF.ConnectServerDialog));
    server.response (Gtk.ResponseType.CANCEL);
    Harness.wait_until (() => Harness.find_toplevel (typeof (PF.ConnectServerDialog)) == null, "it closing");

    window.activate_action ("focus-sidebar", null);
    Harness.spin ();
    assert_true (window.get_focus ().is_ancestor (Harness.find<Sidebar.SidebarWindow> (window)));

    button (window, "Cancel").clicked ();
    finish (reply);
    assert_cmpuint (reply.response, CompareOperator.EQ, 1);
}

/* A folder of each case's own to choose from */
void make_chosen () {
    root = Harness.scratch ("chosen");
    Harness.write (root, "alpha.txt", "alpha");
    Harness.write (root, "beta.log", "beta");
    Harness.mkdir (root, "sub");
}

int main (string[] args) {
    unowned string[] unowned_args = args;
    if (!Harness.setup (ref unowned_args)) {
        return 77;
    }

    Harness.start_application ();
    try {
        bus = Bus.get_sync (BusType.SESSION);
        bus.register_object ("/org/freedesktop/portal/desktop", new Files.FileChooserPortal (bus));
    } catch (Error e) {
        error (e.message);
    }

    var suite = new TestSuite ("chooser");
    Harness.add (suite, "open", test_open, make_chosen);
    Harness.add (suite, "open-multiple-read-only", test_open_multiple_read_only, make_chosen);
    Harness.add (suite, "open-into-folder", test_open_into_folder, make_chosen);
    Harness.add (suite, "select-folder", test_select_folder, make_chosen);
    Harness.add (suite, "filters-and-choices", test_filters_and_choices, make_chosen);
    Harness.add (suite, "save", test_save, make_chosen);
    Harness.add (suite, "save-over-existing", test_save_over_existing, make_chosen);
    Harness.add (suite, "save-files", test_save_files, make_chosen);
    Harness.add (suite, "closing", test_closing, make_chosen);
    Harness.add (suite, "keys", test_dialog_keys, make_chosen);
    Harness.add (suite, "actions", test_dialog_actions, make_chosen);
    TestSuite.get_root ().add_suite ((owned) suite);
    return Harness.run ();
}
