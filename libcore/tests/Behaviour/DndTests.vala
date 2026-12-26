/* What a drag carries, what a drop may do and the menu that asks. The document portal is played by the test. */
using TestSupport;

/* What the portal was asked, filled by a filter on the bus connection's own thread */
Mutex portal_lock;
string portal_calls;
int portal_files = 0;
DBusConnection bus;

DBusMessage? portal_filter (DBusConnection connection, owned DBusMessage message, bool incoming) {
    if (!incoming || message.get_message_type () != DBusMessageType.METHOD_CALL ||
        message.get_interface () != "org.freedesktop.portal.FileTransfer") {

        return message;
    }

    var reply = new DBusMessage.method_reply (message);
    portal_lock.@lock ();
    if (message.get_member () == "StartTransfer") {
        portal_calls = "start";
        reply.set_body (new Variant ("(s)", "key"));
    } else if (message.get_member () == "AddFiles") {
        portal_calls += ",add " + message.get_body ().get_child_value (0).get_string ();
        portal_files += message.get_unix_fd_list ().get_length ();
    }

    portal_lock.unlock ();
    try {
        connection.send_message (reply, DBusSendMessageFlags.NONE, null);
    } catch (Error e) {
        error (e.message);
    }

    return null;
}

Files.File info_for (File location) {
    var file = Files.File.get (location);
    file.query_update ();
    return file;
}

/* What GTK makes of the list of files for a destination asking for this type */
string serialize_files (Gdk.ContentProvider content, string mime_type) {
    var output = new MemoryOutputStream.resizable ();
    var value = Value (typeof (Gdk.FileList));
    try {
        content.get_value (ref value);
    } catch (Error e) {
        error (e.message);
    }

    string? result = null;
    Gdk.content_serialize_async.begin (output, mime_type, value, Priority.DEFAULT, null, (obj, res) => {
        try {
            Gdk.content_serialize_async.end (res);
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

/* What a destination asking for a type the drag makes itself would be sent */
string serialize (Gdk.ContentProvider content, string mime_type) {
    var output = new MemoryOutputStream.resizable ();
    string? result = null;
    content.write_mime_type_async.begin (mime_type, output, Priority.DEFAULT, null, (obj, res) => {
        try {
            content.write_mime_type_async.end (res);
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

void test_drag_content () {
    var dir = scratch ();
    var one = write (dir, "one");
    var two = write (dir, "two words");
    var files = new List<Files.File> ();
    assert_null (Files.DndHandler.content_for_files (files));
    files.append (info_for (one));
    files.append (info_for (two));
    var content = Files.DndHandler.content_for_files (files);

    var formats = content.ref_formats ().union_serialize_mime_types ();
    assert_true (formats.contain_mime_type ("text/uri-list"));
    assert_true (formats.contain_mime_type ("text/plain;charset=utf-8"));
    assert_cmpstr (serialize_files (content, "text/uri-list"), CompareOperator.EQ,
                   "%s\r\n%s\r\n".printf (one.get_uri (), two.get_uri ()));

    var text = Value (typeof (string));
    try {
        content.get_value (ref text);
    } catch (Error e) {
        error (e.message);
    }

    assert_cmpstr (text.get_string (), CompareOperator.EQ, "%s\r\n%s".printf (one.get_path (), two.get_path ()));

    // A sandboxed application is handed the files through the document portal
    assert_true (formats.contain_mime_type ("application/vnd.portal.filetransfer"));
    assert_true (serialize (content, "application/vnd.portal.filetransfer").has_prefix ("key"));
    portal_lock.@lock ();
    assert_cmpstr (portal_calls, CompareOperator.EQ, "start,add key");
    assert_cmpint (portal_files, CompareOperator.EQ, 2);
    portal_lock.unlock ();
}

void test_dropped_value () {
    var file = File.new_for_path (scratch ());
    var value = Value (typeof (Gdk.FileList));
    value.set_boxed (new Gdk.FileList.from_array ({ file }));
    var files = Files.DndHandler.files_from_value (value);
    assert_cmpuint (files.length (), CompareOperator.EQ, 1);
    assert_true (files.data.equal (file));
    var text = Value (typeof (string));
    assert_cmpuint (Files.DndHandler.files_from_value (text).length (), CompareOperator.EQ, 0);
    assert_true (Files.DndHandler.drop_types ()[0] == typeof (Gdk.FileList));
}

void test_accepts () {
    var from = scratch ();
    var to = scratch ();
    var source = write (from, "dragged");
    var files = new List<File> ();
    files.append (source);
    var folder = info_for (File.new_for_path (to));
    var all = Gdk.DragAction.COPY | Gdk.DragAction.MOVE | Gdk.DragAction.LINK;

    Gdk.DragAction suggested;
    var actions = Files.DndHandler.file_accepts_drop (folder, files, Gdk.DragAction.COPY, all, out suggested);
    // Within one file system a plain drag moves
    assert_cmpint (suggested, CompareOperator.EQ, Gdk.DragAction.MOVE);
    assert_true ((actions & all) == all);

    var own = info_for (File.new_for_path (from));
    Files.DndHandler.file_accepts_drop (own, files, Gdk.DragAction.COPY, all, out suggested);
    assert_cmpint (suggested, CompareOperator.EQ, Gdk.DragAction.LINK);

    var plain = info_for (write (to, "plain"));
    actions = Files.DndHandler.file_accepts_drop (plain, files, Gdk.DragAction.COPY, all, out suggested);
    assert_cmpint (actions, CompareOperator.EQ, 0);
}

Gtk.Widget? find_popover (Gtk.Widget widget) {
    for (var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
        if (child is Gtk.PopoverMenu) {
            return child;
        }
    }

    return null;
}

/* Asks, answers with the menu's action (or closes it when null) and returns what was chosen */
Gdk.DragAction ask (Gtk.Widget widget, string? choice) {
    var handler = new Files.DndHandler ();
    var done = false;
    Gdk.DragAction result = 0;
    handler.drag_drop_action_ask.begin (widget, Gdk.DragAction.COPY | Gdk.DragAction.MOVE, 5, 5, (obj, res) => {
        result = handler.drag_drop_action_ask.end (res);
        done = true;
    });

    var popover = (Gtk.PopoverMenu) find_popover (widget);
    var model = popover.menu_model;
    assert_cmpint (model.get_n_items (), CompareOperator.EQ, 2);
    assert_cmpint (model.get_item_link (0, Menu.LINK_SECTION).get_n_items (), CompareOperator.EQ, 2);
    spin (50);
    if (choice != null) {
        assert_true (popover.activate_action ("dnd.choice", "s", choice));
    }

    popover.popdown ();
    wait_until (() => done);
    assert_null (find_popover (widget));
    return result;
}

void test_ask_and_drop () {
    var window = new Gtk.Window ();
    var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    box.set_size_request (200, 200);
    window.child = box;
    window.present ();
    wait_until (() => box.get_mapped ());

    assert_cmpint (ask (box, "copy"), CompareOperator.EQ, Gdk.DragAction.COPY);
    assert_cmpint (ask (box, "move"), CompareOperator.EQ, Gdk.DragAction.MOVE);
    assert_cmpint (ask (box, "cancel"), CompareOperator.EQ, 0);
    assert_cmpint (ask (box, null), CompareOperator.EQ, 0);

    var from = scratch ();
    var to = scratch ();
    var files = new List<File> ();
    files.append (write (from, "dropped", "contents"));
    var handler = new Files.DndHandler ();
    var done = false;
    var accepted = false;
    handler.handle_file_drag_actions.begin (box, info_for (File.new_for_path (to)), files, Gdk.DragAction.COPY,
                                            Gdk.DragAction.COPY, -1, -1, (obj, res) => {
        accepted = handler.handle_file_drag_actions.end (res);
        done = true;
    });
    wait_until (() => done);
    assert_true (accepted);
    wait_until (() => FileUtils.test (Path.build_filename (to, "dropped"), FileTest.EXISTS));
    spin (200);
    window.destroy ();
}

int main (string[] args) {
    if (!setup (ref args)) {
        return 77;
    }

    start_portal ();

    var suite = new TestSuite ("dnd");
    add (suite, "content", test_drag_content);
    add (suite, "value", test_dropped_value);
    add (suite, "accepts", test_accepts);
    add (suite, "ask", test_ask_and_drop);
    TestSuite.get_root ().add_suite ((owned) suite);
    return TestSupport.run ();
}

void start_portal () {
    try {
        // Kept: the name goes with the connection
        bus = Bus.get_sync (BusType.SESSION);
        bus.add_filter (portal_filter);
        bus.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                       new Variant ("(su)", "org.freedesktop.portal.Documents", 0), null, DBusCallFlags.NONE, -1);
    } catch (Error e) {
        error (e.message);
    }
}
