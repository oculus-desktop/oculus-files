/***
    Copyright (c) 2015-2018 elementary LLC <https://elementary.io>

    This program is free software; you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, Inc.,; either version 2 of the License, or
    (at your option) any later version.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with this program; if not, write to the Free Software
    Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston,
    MA 02110-1301, USA.

    Authors: Jeremy Wootten <jeremywootten@gmail.com>
***/

namespace Files {
    [CCode (cname = "O_PATH", cheader_filename = "fcntl.h")]
    private extern const int OPEN_PATH;

    /**
     * Dragging and dropping files.
     *
     * A drag source carries content_for_files (). That includes a transfer through the document portal, which grants
     * a sandboxed application access to exactly the files dropped on it; GTK offers one only from inside a sandbox.
     *
     * A drop target takes drop_types (), asks file_accepts_drop () what may be done while the drag hovers, and hands
     * the files to handle_file_drag_actions () when they are let go.
     */
    public class DndHandler : GLib.Object {
        /* GTK 4 has no "default" action: this is no action at all */
        private const Gdk.DragAction NO_ACTION = 0;

        public DndHandler () {}

        // What GTK 4 and other sandbox-aware apps look for to receive files they may not otherwise read.
        public const string PORTAL_FILE_TRANSFER_TARGET = "application/vnd.portal.filetransfer";

        public static Type[] drop_types () {
            return { typeof (Gdk.FileList) };
        }

        public static GLib.List<GLib.File> files_from_value (GLib.Value value) {
            var files = new GLib.List<GLib.File> ();
            if (value.holds (typeof (Gdk.FileList))) {
                var list = (Gdk.FileList?) value.get_boxed ();
                foreach (unowned var file in list.get_files ()) {
                    files.append (file);
                }
            }

            return files;
        }

        /* What a drag of these files carries: the files themselves, and their paths for where text is wanted */
        public static Gdk.ContentProvider? content_for_files (GLib.List<Files.File> file_list) {
            if (file_list == null || file_list.data == null) {
                return null;
            }

            bool in_recent = file_list.data.is_recent_uri_scheme ();
            GLib.File[] locations = {};
            var text = new GLib.StringBuilder ();
            foreach (var file in file_list) {
                var location = in_recent
                    ? GLib.File.new_for_uri (file.get_display_target_uri ())
                    : file.get_target_location ();
                locations += location;
                if (text.len > 0) {
                    text.append ("\r\n");
                }

                text.append (FileUtils.sanitize_path (location.get_uri (), null, false));
            }

            var files_value = GLib.Value (typeof (Gdk.FileList));
            files_value.set_boxed (new Gdk.FileList.from_array (locations));
            var text_value = GLib.Value (typeof (string));
            text_value.set_string (text.str);

            // The portal first: GTK has a way of its own to offer it, which this takes the place of
            return new Gdk.ContentProvider.union ({
                new PortalContent (file_list),
                new Gdk.ContentProvider.for_value (files_value),
                new Gdk.ContentProvider.for_value (text_value)
            });
        }

        public bool dnd_perform (
            Gtk.Widget widget,
            Files.File drop_target,
            GLib.List<GLib.File> drop_file_list,
            Gdk.DragAction action
        ) requires (drop_target != null && drop_file_list != null) {

            if (drop_target.is_folder ()) {
                Files.FileOperations.copy_move_link.begin (
                    drop_file_list,
                    drop_target.get_target_location (),
                    action,
                    widget,
                    null
                );

                return true;
            } else if (drop_target.is_executable ()) {
                try {
                    drop_target.execute (drop_file_list);
                    return true;
                } catch (Error e) {
                    var target_name = drop_target.get_display_name ();
                    PF.Dialogs.show_error_dialog (_("Failed to execute \"%s\"").printf (target_name),
                                                  e.message,
                                                  null);
                    return false;
                }
            }

            return false;
        }

        internal static string start_portal_transfer (GLib.List<Files.File> file_list) throws GLib.Error {
            const string NAME = "org.freedesktop.portal.Documents";
            const string PATH = "/org/freedesktop/portal/documents";
            const string IFACE = "org.freedesktop.portal.FileTransfer";
            const int BATCH = 16; // The most the portal takes in one message

            var bus = Bus.get_sync (BusType.SESSION);

            var options = new VariantBuilder (VariantType.VARDICT);
            options.add ("{sv}", "writable", new Variant.boolean (true));
            options.add ("{sv}", "autostop", new Variant.boolean (true));
            var reply = bus.call_sync (
                NAME, PATH, IFACE, "StartTransfer", new Variant ("(a{sv})", options),
                new VariantType ("(s)"), DBusCallFlags.NONE, -1
            );
            string key;
            reply.get ("(s)", out key);

            var fds = new UnixFDList ();
            var handles = new VariantBuilder (new VariantType ("ah"));
            int pending = 0;
            for (unowned var item = file_list; item != null; item = item.next) {
                var location = item.data.is_recent_uri_scheme ()
                    ? GLib.File.new_for_uri (item.data.get_display_target_uri ())
                    : item.data.get_target_location ();
                var path = location.get_path ();
                if (path == null) {
                    throw new IOError.NOT_SUPPORTED ("%s has no local path", location.get_uri ());
                }

                int fd = Posix.open (path, OPEN_PATH | Posix.O_CLOEXEC);
                if (fd < 0) {
                    throw new IOError.FAILED ("Cannot open %s: %s", path, Posix.strerror (Posix.errno));
                }
                int index = fds.append (fd); // Keeps its own duplicate
                Posix.close (fd);
                handles.add ("h", index);
                pending++;

                if (pending == BATCH || item.next == null) {
                    var no_options = new VariantBuilder (VariantType.VARDICT);
                    bus.call_with_unix_fd_list_sync (
                        NAME, PATH, IFACE, "AddFiles", new Variant ("(saha{sv})", key, handles, no_options),
                        null, DBusCallFlags.NONE, -1, fds
                    );
                    fds = new UnixFDList ();
                    handles = new VariantBuilder (new VariantType ("ah"));
                    pending = 0;
                }
            }

            return key;
        }

        /* Asks, with a menu at a point of dest_widget (its middle if x is negative), what to do with a drop. DEFAULT
         * means nothing is to be done. */
        public async Gdk.DragAction drag_drop_action_ask (
            Gtk.Widget dest_widget,
            Gdk.DragAction possible_actions,
            double x = -1,
            double y = -1
        ) {
            var menu = new AskMenu (possible_actions);
            menu.callback = drag_drop_action_ask.callback;
            menu.popup (dest_widget, x, y);
            yield;
            return menu.chosen;
        }

        public async bool handle_file_drag_actions (
            Gtk.Widget dest_widget,
            Files.File drop_target,
            GLib.List<GLib.File> drop_file_list,
            Gdk.DragAction possible_actions,
            Gdk.DragAction suggested_action,
            double x = -1,
            double y = -1
        ) {
            if (drop_file_list == null) {
                critical ("Attempt to drop null file list");
                return false;
            }

            var files = drop_file_list.copy_deep ((file) => { return ((GLib.File) file).dup (); });
            Gdk.DragAction action = suggested_action;
            if ((possible_actions & Gdk.DragAction.ASK) != 0) {
                action = yield drag_drop_action_ask (dest_widget, possible_actions, x, y);
            }

            if (action == 0) {
                return false;
            }

            return dnd_perform (dest_widget, drop_target, files, action);
        }

        public static Gdk.DragAction file_accepts_drop (
            Files.File dest,
            GLib.List<GLib.File> drop_file_list, // read-only
            Gdk.DragAction selected_action, // may be null - ignore
            Gdk.DragAction possible_actions,
            out Gdk.DragAction suggested_action_return
        ) {

            var actions = possible_actions;
            var suggested_action = selected_action;
            var target_location = dest.get_target_location ();
            suggested_action_return = NO_ACTION;

            if (drop_file_list == null || drop_file_list.data == null) {
                return NO_ACTION;
            }

            if (dest.is_folder ()) {
                if (!dest.is_writable ()) {
                    actions = NO_ACTION;
                } else {
                    /* Modify actions and suggested_action according to source files */
                    actions &= valid_actions_for_file_list (target_location,
                                                            drop_file_list,
                                                            ref suggested_action);
                }
            } else if (dest.is_executable ()) {
                actions |= (Gdk.DragAction.COPY |
                           Gdk.DragAction.MOVE |
                           Gdk.DragAction.LINK);
            } else {
                actions = NO_ACTION;
            }

            if (actions == NO_ACTION) { // No point asking if no other valid actions
                return NO_ACTION;
            } else if (FileUtils.location_is_in_trash (target_location)) { // cannot copy or link to trash
                actions &= ~(Gdk.DragAction.COPY | Gdk.DragAction.LINK);
            }

            if (suggested_action in actions) {
                suggested_action_return = suggested_action;
            } else if (Gdk.DragAction.ASK in actions) {
                suggested_action_return = Gdk.DragAction.ASK;
            } else if (Gdk.DragAction.COPY in actions) {
                suggested_action_return = Gdk.DragAction.COPY;
            } else if (Gdk.DragAction.LINK in actions) {
                suggested_action_return = Gdk.DragAction.LINK;
            } else if (Gdk.DragAction.MOVE in actions) {
                suggested_action_return = Gdk.DragAction.MOVE;
            }

            return actions;
        }

        private const uint MAX_FILES_CHECKED = 100; // Max checked copied from gof_file.c version
        private static Gdk.DragAction valid_actions_for_file_list (
            GLib.File target_location,
            GLib.List<GLib.File> drop_file_list,
            ref Gdk.DragAction suggested_action
        ) {

            var valid_actions = NO_ACTION |
                                Gdk.DragAction.COPY |
                                Gdk.DragAction.MOVE |
                                Gdk.DragAction.LINK;

            /* Check the first MAX_FILES_CHECKED and let
             * the operation fail for file the same as target if it is
             * buried in a large selection.  We can normally assume that all source files
             * come from the same folder, but drops from outside Files could be from multiple
             * folders. The valid actions are the lowest common denominator.
             */
            uint count = 0;
            bool from_trash = false;

            foreach (var drop_file in drop_file_list) {
                if (FileUtils.location_is_in_trash (drop_file)) {
                    from_trash = true;

                    if (FileUtils.location_is_in_trash (target_location)) {
                        valid_actions = NO_ACTION; // No DnD within trash
                    }
                }

                var parent = drop_file.get_parent ();

                if (parent != null && parent.equal (target_location)) {
                    valid_actions &= Gdk.DragAction.LINK; // Only LINK is valid
                }

                var scheme = drop_file.get_uri_scheme ();
                if (scheme == null || !scheme.has_prefix ("file")) {
                    valid_actions &= ~(Gdk.DragAction.LINK); // Can only LINK local files
                }

                if (++count > MAX_FILES_CHECKED ||
                    valid_actions == NO_ACTION) {

                    break;
                }
            }

            /* Modify Gtk suggested COPY action to MOVE if source is trash or dest is in
             * same filesystem and if MOVE is a valid action.  We assume that it is not possible
             * to drop files both from remote and local filesystems simultaneously
             */
            if ((Gdk.DragAction.COPY in valid_actions && Gdk.DragAction.MOVE in valid_actions) &&
                 suggested_action == Gdk.DragAction.COPY &&
                 (from_trash || FileUtils.same_file_system (drop_file_list.first ().data, target_location))) {

                suggested_action = Gdk.DragAction.MOVE;
            }

            if (valid_actions != NO_ACTION) {
                valid_actions |= Gdk.DragAction.ASK; // Allow ASK if there is a possible action
            }

            return valid_actions;
        }
    }

    /* Hands the files to the document portal when a destination asks for them that way, and passes on the key that
     * lets it collect them. A sandboxed destination is granted access to exactly these files; any other gets their
     * ordinary paths. */
    private class PortalContent : Gdk.ContentProvider {
        private GLib.List<Files.File> files;

        public PortalContent (GLib.List<Files.File> file_list) {
            files = file_list.copy_deep ((file) => { return (Files.File) ((Files.File) file).ref (); });
        }

        public override Gdk.ContentFormats ref_formats () {
            var builder = new Gdk.ContentFormatsBuilder ();
            builder.add_mime_type (DndHandler.PORTAL_FILE_TRANSFER_TARGET);
            return builder.to_formats ();
        }

        public override async bool write_mime_type_async (string mime_type, GLib.OutputStream stream,
                                                          int io_priority, GLib.Cancellable? cancellable)
                                                          throws GLib.Error {
            var key = DndHandler.start_portal_transfer (files);
            // Including the terminating NUL, as GTK sends it.
            unowned var bytes = (uint8[]) key.data;
            bytes.length = key.length + 1;
            return yield stream.write_all_async (bytes, io_priority, cancellable, null);
        }
    }

    /* The menu of an "ask" drop. It lives until it has closed and its choice is known */
    private class AskMenu : GLib.Object {
        public Gdk.DragAction chosen = 0;
        public SourceFunc callback;

        private Gtk.PopoverMenu popover;

        public AskMenu (Gdk.DragAction possible_actions) {
            var choices = new GLib.Menu ();
            if ((possible_actions & Gdk.DragAction.MOVE) != 0) {
                choices.append (_("Move Here"), "dnd.choice::move");
            }

            if ((possible_actions & Gdk.DragAction.COPY) != 0) {
                choices.append (_("Copy Here"), "dnd.choice::copy");
            }

            if ((possible_actions & Gdk.DragAction.LINK) != 0) {
                choices.append (_("Link Here"), "dnd.choice::link");
            }

            var cancel = new GLib.Menu ();
            cancel.append (_("Cancel"), "dnd.choice::cancel");

            var model = new GLib.Menu ();
            model.append_section (null, choices);
            model.append_section (null, cancel);

            var action = new GLib.SimpleAction ("choice", GLib.VariantType.STRING);
            action.activate.connect (on_choice);
            var actions = new GLib.SimpleActionGroup ();
            actions.add_action (action);

            popover = new Gtk.PopoverMenu.from_model (model) {
                has_arrow = false,
                halign = Gtk.Align.START
            };
            popover.insert_action_group ("dnd", actions);
        }

        public void popup (Gtk.Widget dest_widget, double x, double y) {
            if (x < 0) {
                x = dest_widget.get_width () / 2;
                y = dest_widget.get_height () / 2;
            }

            popover.set_parent (dest_widget);
            popover.pointing_to = { (int) x, (int) y, 1, 1 };
            popover.closed.connect (on_closed);
            popover.popup ();
        }

        private void on_choice (GLib.Variant? param) {
            switch (param.get_string ()) {
                case "move":
                    chosen = Gdk.DragAction.MOVE;
                    break;
                case "copy":
                    chosen = Gdk.DragAction.COPY;
                    break;
                case "link":
                    chosen = Gdk.DragAction.LINK;
                    break;
                default:
                    chosen = 0;
                    break;
            }
        }

        /* The chosen item's action comes after the menu closes */
        private void on_closed () {
            Idle.add (finish);
        }

        private bool finish () {
            popover.closed.disconnect (on_closed);
            popover.unparent ();
            callback ();
            return GLib.Source.REMOVE;
        }
    }
}
