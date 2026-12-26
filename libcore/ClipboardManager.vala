/***
    Copyright (c) 2016-2018 elementary LLC <https://elementary.io>

    Based on C code imported from Thunar
    Copyright (c) 2005-2006 Benedikt Meurer <benny@xfce.org>
    Copyright (c) 2009 Jannis Pohlmann <jannis@xfce.org>*

    Pantheon Files is free software; you can redistribute it and/or
    modify it under the terms of the GNU General Public License as
    published by the Free Software Foundation; either version 2 of the
    License, or (at your option) any later version.

    Pantheon Files is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
    General Public License for more details.

    You should have received a copy of the GNU General Public
    License along with this program; see the file COPYING.  If not,
    write to the Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
    Boston, MA 02110-1335 USA.

    Author(s):  Jeremy Wootten <jeremywootten@gmail.com>

***/

namespace Files {
    public class ClipboardManager : GLib.Object {
        private const string COPIED_FILES = "x-special/gnome-copied-files";

        private static GLib.Quark marlin_clipboard_manager_quark;

        private unowned Gdk.Clipboard clipboard;
        private ClipboardContent? content = null; // What was last put on the clipboard from here
        private GLib.List<Files.File> files = null;
        private bool files_cutted = false;
        public bool files_linked {get; private set; default = false;}

        /** Returns TRUE if the contents of the clipboard can be pasted into a folder.
        **/
        public bool can_paste {get; private set; default = false;}

        public signal void changed ();

        static construct {
            marlin_clipboard_manager_quark = GLib.Quark.from_string ("marlin-clipboard-manager");
        }

        private ClipboardManager (Gdk.Clipboard _clipboard) {
            clipboard = _clipboard;
            clipboard.changed.connect (owner_changed);
            can_paste = clipboard.get_formats ().contain_mime_type (COPIED_FILES);
        }

        public static ClipboardManager? get_for_display (Gdk.Display? display = Gdk.Display.get_default ()) {
            if (display == null) {
                critical ("ClipboardManager cannot find display");
                assert_not_reached ();
            }

            unowned var clipboard = display.get_clipboard ();
            unowned ClipboardManager? existing = clipboard.get_qdata<ClipboardManager> (marlin_clipboard_manager_quark);
            if (existing != null) {
                return existing;
            }

            var manager = new ClipboardManager (clipboard);
            // The clipboard keeps its manager for as long as it lives
            manager.ref ();
            clipboard.set_qdata<ClipboardManager> (marlin_clipboard_manager_quark, manager);
            return manager;
        }

        /** If @file is null, returns whether there are ANY cut files
         * otherwise whether @file is amongst the cut files
        **/
        public bool has_cutted_file (Files.File? file) {
            return files_cutted && files != null && (file == null || has_file (file));
        }

        public bool has_file (Files.File file) {
            return files != null && (files.find (file) != null);
        }

        public void copy_files (GLib.List<Files.File> files) {
            transfer_files (true, false, files);
        }

        public void copy_link_files (GLib.List<Files.File> files) {
            transfer_files (true, true, files);
        }

        public void cut_files (GLib.List<Files.File> files) {
            transfer_files (false, false, files);
        }

        /**
         * Pastes the contents from the clipboard to the directory referenced by @target_file.
         *
         * @target_file : the #GFile of the folder to which the contents on the clipboard should be pasted.
         * @widget      : a widget, on which to perform the paste or %NULL if no widget is known.
        **/
        public async void paste_files (GLib.File target_file,
                                       Gtk.Widget? widget = null) {
            try {
                var text = yield read_copied_files ();
                yield contents_received (text, target_file, widget);
            } catch (Error e) {
                debug (e.message);
            }
        }

        private async string read_copied_files () throws GLib.Error {
            unowned string mime_type;
            string[] wanted = { COPIED_FILES, null };
            var input = yield clipboard.read_async (wanted, Priority.DEFAULT, null, out mime_type);
            var output = new MemoryOutputStream.resizable ();
            yield output.splice_async (input, OutputStreamSpliceFlags.CLOSE_SOURCE);
            output.write ({ 0 });
            output.close ();
            var data = output.steal_data ();
            return (string) data;
        }

        private async void contents_received (string received,
                                              GLib.File target_file,
                                              Gtk.Widget? widget = null) throws GLib.Error {
            var text = received;
            Gdk.DragAction action = 0;
            if (text.has_prefix ("copy")) {
                action = Gdk.DragAction.COPY;
                text = text.substring (4);
            } else if (text.has_prefix ("cut")) {
                action = Gdk.DragAction.MOVE;
                text = text.substring (3);
            } else if (text.has_prefix ("link")) {
                action = Gdk.DragAction.LINK;
                text = text.substring (4);
            } else {
                warning ("Invalid selection data in Files.ClipboardManager contents_received");
                return;
            }

            //We require that TEXT_URI_LIST data has been escaped by the source.
            var file_list = FileUtils.files_from_escaped_uris (text);

            if (file_list != null) {
                yield FileOperations.copy_move_link (file_list,
                                                     target_file,
                                                     action,
                                                     widget);
            }

            /* Cut files can only be pasted once. Only what was put there from here is cleared */
            if (action != Gdk.DragAction.COPY && content != null && clipboard.get_content () == content) {
                clipboard.set_content (null);
            }
        }

        private void owner_changed () {
            if (content != null && clipboard.get_content () != content) {
                release_pending_files ();
                content = null;
            }

            can_paste = clipboard.get_formats ().contain_mime_type (COPIED_FILES);

            /* notify listeners that we have a new clipboard state */
            changed ();
            notify_property ("can-paste");
        }

        /**
         * Sets the clipboard to contain @files_for_transfer and marks them to be copied
         * or moved according to @copy when the user pastes from the clipboard.
        **/
        private void transfer_files (bool copy, bool link, GLib.List<Files.File> files_for_transfer) {
            release_pending_files ();
            files_cutted = !copy;
            files_linked = link;

            /* setup the new file list */
            foreach (var file in files_for_transfer) {
                files.prepend (file);
                file.destroy.connect (on_file_destroyed);
            }

            /* acquire the Clipboard ownership */
            content = new ClipboardContent (this);
            clipboard.set_content (content);

            // Cut files are drawn faint
            foreach (var file in files) {
                file.changed ();
            }
        }

        private void on_file_destroyed (Files.File file) {
            file.destroy.disconnect (on_file_destroyed);
            files.remove (file);
        }

        private void release_pending_files () {
            var released = (owned) files;
            files = null;
            foreach (var file in released) {
                file.destroy.disconnect (on_file_destroyed);
                file.changed ();
            }
        }

        /* The copied files as file managers take them: the action and then the URIs */
        internal string copied_files_text () {
            var text = new StringBuilder (files_cutted ? "cut" : (files_linked ? "link" : "copy"));
            append_uris (text, false);
            return text.str;
        }

        internal string paths_text () {
            var text = new StringBuilder ();
            append_uris (text, true);
            if (text.len >= 2) {
                text.truncate (text.len - 2); /* Do not want "\r\n" at end when pasting into text */
            }

            return text.str;
        }

        private void append_uris (StringBuilder text, bool as_paths) {
            if (files == null) {
                return;
            }

            bool in_recent = files.data.is_recent_uri_scheme ();
            foreach (var file in files) {
                var target = in_recent ? file.get_display_target_uri () : file.get_target_location ().get_uri ();
                if (as_paths) {
                    target = FileUtils.sanitize_path (target, null, false);
                }

                text.append (target);
                text.append ("\r\n"); /* Filezilla does not work without the "\r" */
            }
        }

        /* The file an image viewer or editor would get */
        internal string? image_path () {
            if (files == null || !files.data.is_image ()) {
                return null;
            }

            return files.data.location.get_path ();
        }
    }

    /* What the clipboard holds after copying or cutting files, made when somebody asks for it */
    private class ClipboardContent : Gdk.ContentProvider {
        private const string COPIED_FILES = "x-special/gnome-copied-files";
        private const string TEXT = "text/plain;charset=utf-8";
        private const string PNG = "image/png";

        private unowned ClipboardManager manager;

        public ClipboardContent (ClipboardManager manager) {
            this.manager = manager;
        }

        public override Gdk.ContentFormats ref_formats () {
            var builder = new Gdk.ContentFormatsBuilder ();
            builder.add_mime_type (COPIED_FILES);
            if (manager.image_path () != null) {
                builder.add_mime_type (PNG);
            }

            builder.add_mime_type (TEXT);
            builder.add_gtype (typeof (string));
            return builder.to_formats ();
        }

        public override bool get_value (ref GLib.Value value) throws GLib.Error {
            if (value.holds (typeof (string))) {
                value.set_string (manager.paths_text ());
                return true;
            }

            throw new IOError.NOT_SUPPORTED ("The clipboard holds files");
        }

        public override async bool write_mime_type_async (string mime_type, GLib.OutputStream stream,
                                                          int io_priority, GLib.Cancellable? cancellable)
                                                          throws GLib.Error {
            uint8[] data;
            if (mime_type == COPIED_FILES) {
                data = manager.copied_files_text ().data;
            } else if (mime_type == TEXT) {
                data = manager.paths_text ().data;
            } else if (mime_type == PNG && manager.image_path () != null) {
                new Gdk.Pixbuf.from_file (manager.image_path ()).save_to_buffer (out data, "png");
            } else {
                throw new IOError.NOT_SUPPORTED ("Not offered: %s", mime_type);
            }

            return yield stream.write_all_async (data, io_priority, cancellable, null);
        }
    }
}
