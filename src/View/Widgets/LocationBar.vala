/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2015-2024 elementary, Inc. (https://elementary.io)
 *                         2026 Oculus Desktop Project
 */

namespace Files.View.Chrome {
    /**
     * The path bar of the header: crumbs at rest, and an entry that takes a path, with completion, or a term to
     * search for. The bar itself is a Marble.NavigationBar.
     */
    public class LocationBar : Gtk.Box {
        private const string PLACEHOLDER = N_("Search or Type Path");

        private struct IconInfo {
            string path;
            bool is_protocol;
            GLib.Icon icon;
            bool break_loop;
            string text;
        }

        public signal void path_change_request (string path, Files.OpenFlag flag);
        public signal void focus_file_request (GLib.File? file);
        /* Set by a file chooser, which takes activated files itself instead of having them opened */
        public signal void file_chosen (GLib.File file);
        public bool in_chooser { get; set; default = false; }

        private Marble.NavigationBar bar;
        private Marble.Breadcrumbs crumbs;
        private Gtk.Revealer admin_revealer;
        private SearchResults search_results;
        private DndHandler dnd_handler = new DndHandler ();
        private Files.BreadcrumbMenu? crumb_menu = null;

        private string displayed_path = "";
        private GLib.File? search_location = null;
        private bool search_mode = false;
        private uint focus_timeout_id = 0;
        private unowned Gtk.Window? watched = null;

        /* Completion */
        private Directory? completion_dir = null;
        private string to_complete = "";
        private string completion_text = "";
        private bool match_found = false;

        construct {
            hexpand = true;

            crumbs = new Marble.Breadcrumbs ();
            crumbs.activated.connect (on_crumb_activated);
            crumbs.middle_clicked.connect (on_crumb_middle_clicked);
            crumbs.context_menu_requested.connect (on_crumb_context_menu);
            crumbs.drop_hover.connect (on_drop_hover);
            crumbs.dropped.connect (on_dropped);
            crumbs.set_drop_types (DndHandler.drop_types ());

            bar = new Marble.NavigationBar () {
                fill_header = true,
                select_all_on_click = false,
                left_icon_name = "edit-find-symbolic",
                left_tooltip = _("Search or Type Path"),
                placeholder = _(PLACEHOLDER),
                search_placeholder = _(PLACEHOLDER),
                content = crumbs,
                hexpand = true
            };
            bar.left_activated.connect (on_search_clicked);
            bar.refresh.connect (on_refresh);
            bar.edit_started.connect (on_edit_started);
            bar.edit_ended.connect (on_edit_ended);
            bar.accepted.connect (on_accepted);
            bar.text_edited.connect (on_text_edited);
            bar.suggestion_move.connect (on_suggestion_move);

            search_results = new SearchResults ();
            search_results.file_selected.connect (on_search_results_file_selected);
            search_results.file_activated.connect (on_search_results_file_activated);
            search_results.cursor_changed.connect (on_search_results_cursor_changed);
            search_results.first_match_found.connect (on_search_results_first_match_found);
            search_results.results_changed.connect (on_search_results_changed);
            search_results.notify["working"].connect (on_search_results_working_changed);
            bar.suggestions.child = search_results;
            append (bar);

            var admin_image = new Gtk.Image.from_icon_name ("dialog-warning") {
                pixel_size = 24,
                tooltip_text = _("Caution. Administrative rights will be granted after successful authentication")
            };
            admin_revealer = new Gtk.Revealer () {
                child = admin_image,
                reveal_child = false,
                visible = false,
                transition_type = Gtk.RevealerTransitionType.SLIDE_RIGHT
            };
            append (admin_revealer);

            var keys = new Gtk.EventControllerKey () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
            keys.key_pressed.connect (on_key_pressed);
            add_controller (keys);
            notify["root"].connect (on_root_changed);
        }

        private void on_root_changed () {
            if (watched != null) {
                watched.notify["is-active"].disconnect (update_content);
            }

            watched = get_root () as Gtk.Window;
            if (watched != null) {
                watched.notify["is-active"].connect (update_content);
            }
        }

        /* Whether the keyboard is in the bar */
        public bool editing {
            get {
                return bar.editing;
            }
        }

        public void set_display_path (string uri) {
            if (displayed_path == uri) {
                update_content ();
                return;
            }

            displayed_path = uri;
            admin_revealer.visible = admin_revealer.reveal_child = uri.has_prefix ("admin:/");
            bar.address = path_of (uri, false);
            crumbs.set_crumbs (make_crumbs (uri));
            update_content ();
        }

        public string get_display_path () {
            return displayed_path;
        }

        /* The home folder shows what the bar can do instead of where it is */
        private void update_content () {
            var at_home = false;
            if (watched != null && watched.is_active && displayed_path.has_prefix ("file://")) {
                try {
                    at_home = GLib.Filename.from_uri (displayed_path) == Environment.get_home_dir ();
                } catch (Error e) {
                    debug (e.message);
                }
            }

            Gtk.Widget? content = at_home ? null : crumbs;
            if (bar.content != content) {
                bar.content = content;
            }
        }

        private static string path_of (string uri, bool include_file_protocol) {
            return FileUtils.sanitize_path (uri, null, include_file_protocol);
        }

        /** Crumbs **/

        private static IconInfo? special_directory (string? path, string icon_name, bool break_loop) {
            if (path == null) {
                return null;
            }

            return { path, false, new ThemedIcon (icon_name), break_loop, Filename.display_basename (path) };
        }

        private static IconInfo[] icon_list () {
            IconInfo[] list = {};
            string[] protocols = { "afp", "dav", "davs", "ftp", "sftp", "mtp", "gphoto2", "afc", "network", "smb",
                                   "trash", "recent" };
            string[] icons = {
                Files.ICON_FOLDER_REMOTE_SYMBOLIC, Files.ICON_FOLDER_REMOTE_SYMBOLIC,
                Files.ICON_FOLDER_REMOTE_SYMBOLIC, Files.ICON_FOLDER_REMOTE_SYMBOLIC,
                Files.ICON_FOLDER_REMOTE_SYMBOLIC, Files.ICON_DEVICE_REMOVABLE_MEDIA_SYMBOLIC,
                Files.ICON_DEVICE_CAMERA_SYMBOLIC, Files.ICON_DEVICE_PHONE_SYMBOLIC, Files.ICON_NETWORK_SYMBOLIC,
                Files.ICON_NETWORK_SERVER_SYMBOLIC, Files.ICON_TRASH_SYMBOLIC, Files.ICON_RECENT_SYMBOLIC
            };
            for (int i = 0; i < protocols.length; i++) {
                var separator = "://" + ((protocols[i] == "mtp" || protocols[i] == "gphoto2") ? "[" : "");
                list += IconInfo () {
                    path = protocols[i] + separator,
                    is_protocol = true,
                    icon = new ThemedIcon (icons[i]),
                    break_loop = true,
                    text = Files.protocol_to_name (protocols[i] + separator)
                };
            }

            unowned UserDirectory[] directories = null;
            UserDirectory[] kinds = { UserDirectory.MUSIC, UserDirectory.PICTURES, UserDirectory.VIDEOS,
                                      UserDirectory.DOWNLOAD, UserDirectory.DOCUMENTS, UserDirectory.TEMPLATES,
                                      UserDirectory.PUBLIC_SHARE };
            string[] kind_icons = {
                Files.ICON_FOLDER_MUSIC_SYMBOLIC, Files.ICON_FOLDER_PICTURES_SYMBOLIC,
                Files.ICON_FOLDER_VIDEOS_SYMBOLIC, Files.ICON_FOLDER_DOWNLOADS_SYMBOLIC,
                Files.ICON_FOLDER_DOCUMENTS_SYMBOLIC, Files.ICON_FOLDER_TEMPLATES_SYMBOLIC,
                Files.ICON_FOLDER_PUBLICSHARE_SYMBOLIC
            };
            directories = kinds;
            for (int i = 0; i < directories.length; i++) {
                var info = special_directory (Environment.get_user_special_dir (directories[i]), kind_icons[i], false);
                if (info != null) {
                    list += info;
                }
            }

            list += special_directory (PF.UserUtils.get_real_user_home (), Files.ICON_GO_HOME_SYMBOLIC, true);
            list += special_directory ("/media", Files.ICON_FILESYSTEM_SYMBOLIC, true);
            list += special_directory (Path.DIR_SEPARATOR_S, Files.ICON_FILESYSTEM_SYMBOLIC, false);

            foreach (var mount in VolumeMonitor.get ().get_mounts ()) {
                var root = mount.get_root ();
                if (root.get_path () != null) {
                    list += IconInfo () {
                        path = root.get_path (),
                        is_protocol = false,
                        icon = Files.get_cloud_icon (root.get_uri (), mount.get_icon ()),
                        break_loop = true,
                        text = mount.get_name ()
                    };
                }
            }

            return list;
        }

        private static Marble.Crumb[] make_crumbs (string uri) {
            string protocol, path;
            FileUtils.split_protocol_from_path (path_of (uri, true), out protocol, out path);
            var escaped = FileUtils.escape_uri (Uri.unescape_string (path) ?? path);

            string[] parts = { protocol };
            foreach (unowned string part in escaped.split (Path.DIR_SEPARATOR_S)) {
                if (part != "") {
                    parts += part;
                }
            }

            var labels = new string?[parts.length];
            var icons = new GLib.Icon?[parts.length];
            for (int i = 0; i < parts.length; i++) {
                labels[i] = Uri.unescape_string (parts[i]) ?? parts[i];
            }

            int first = 0;
            foreach (var info in icon_list ()) {
                if (info.is_protocol) {
                    if (protocol.has_prefix (info.path)) {
                        icons[0] = info.icon;
                        labels[0] = info.text;
                        break;
                    }

                    continue;
                }

                string[] exploded = { Path.DIR_SEPARATOR_S };
                if (info.path != Path.DIR_SEPARATOR_S) {
                    var split = info.path.split (Path.DIR_SEPARATOR_S);
                    for (int i = 1; i < split.length; i++) {
                        exploded += split[i];
                    }
                }

                if (exploded.length > parts.length) {
                    continue;
                }

                var found = true;
                int last = 0;
                for (int i = 1; i < exploded.length; i++) {
                    if (exploded[i] != (Uri.unescape_string (parts[i]) ?? parts[i])) {
                        found = false;
                        break;
                    }

                    last = i;
                }

                if (found) {
                    first = last;
                    icons[last] = info.icon;
                    labels[last] = info.text;
                    if (info.break_loop) {
                        break;
                    }
                }
            }

            Marble.Crumb[] result = {};
            var joined = new StringBuilder (protocol);
            var add_separator = false;
            for (int i = 0; i < parts.length; i++) {
                if (i > 0) {
                    if (add_separator) {
                        joined.append (Path.DIR_SEPARATOR_S);
                    }

                    joined.append (parts[i]);
                    add_separator = true;
                } else {
                    /* The path of a local file starts at the root */
                    add_separator = protocol.has_prefix ("file") || protocol == "";
                }

                if (i >= first) {
                    var crumb = new Marble.Crumb (labels[i], icons[i]);
                    crumb.name = path_of (joined.str == protocol && protocol.has_prefix ("file") ?
                                          protocol + Path.DIR_SEPARATOR_S : joined.str, true);
                    result += crumb;
                }
            }

            return result;
        }

        private unowned string? crumb_path (int index) {
            var crumb = crumbs.get_crumb (index);
            return crumb != null ? crumb.name : null;
        }

        private void on_crumb_activated (int index, Gdk.ModifierType state) {
            unowned var path = crumb_path (index);
            if (path != null) {
                path_change_request (path, Files.OpenFlag.DEFAULT);
            }
        }

        private void on_crumb_middle_clicked (int index) {
            unowned var path = crumb_path (index);
            if (path != null) {
                path_change_request (path, Files.OpenFlag.NEW_TAB);
            }
        }

        private void on_crumb_menu_path_chosen (string path, Files.OpenFlag flag) {
            path_change_request (path, flag);
        }

        private void on_crumb_context_menu (int index, double x, double y) {
            unowned var path = crumb_path (index);
            if (path != null && !in_chooser) {
                Graphene.Point point = {};
                crumbs.compute_point (this, { (float) x, (float) y }, out point);
                if (crumb_menu != null) {
                    crumb_menu.close ();
                }

                crumb_menu = new Files.BreadcrumbMenu (this, path, point.x, point.y);
                crumb_menu.path_chosen.connect (on_crumb_menu_path_chosen);
                crumb_menu.popup ();
            }
        }

        private Files.File? crumb_file (int index) {
            unowned var path = crumb_path (index);
            if (path == null) {
                return null;
            }

            var file = Files.File.get (GLib.File.new_for_commandline_arg (path));
            file.ensure_query_info ();
            return file;
        }

        private Gdk.DragAction on_drop_hover (int index, Gdk.DragAction offered, double x, double y,
                                              Gdk.ModifierType state) {
            var target = crumb_file (index);
            if (target == null || !target.is_writable ()) {
                return 0;
            }

            const Gdk.DragAction ALL = Gdk.DragAction.COPY | Gdk.DragAction.MOVE | Gdk.DragAction.LINK;
            if (offered == Gdk.DragAction.ASK) {
                return Gdk.DragAction.ASK;
            }

            offered &= ALL;
            return (Gdk.DragAction.COPY in offered) ? Gdk.DragAction.COPY :
                   (Gdk.DragAction.MOVE in offered) ? Gdk.DragAction.MOVE :
                   offered & Gdk.DragAction.LINK;
        }

        private bool on_dropped (int index, Value value, Gdk.DragAction offered, double x, double y,
                                 Gdk.ModifierType state) {
            var target = crumb_file (index);
            var files = DndHandler.files_from_value (value);
            if (target == null || files == null) {
                return false;
            }

            const Gdk.DragAction ALL = Gdk.DragAction.COPY | Gdk.DragAction.MOVE | Gdk.DragAction.LINK;
            var wanted = offered == Gdk.DragAction.ASK ? Gdk.DragAction.ASK : on_drop_hover (index, offered, x, y,
                                                                                              state);
            var possible = offered == Gdk.DragAction.ASK ? offered | ALL : offered & ALL;
            Gdk.DragAction suggested;
            possible = DndHandler.file_accepts_drop (target, files, wanted, possible, out suggested);
            if (suggested == 0) {
                return false;
            }

            if (suggested != Gdk.DragAction.ASK) {
                possible &= ~Gdk.DragAction.ASK;
            }

            dnd_handler.handle_file_drag_actions.begin (crumbs, target, files, possible, suggested, x, y);
            return true;
        }

        /** Editing **/

        public bool enter_search_mode (string term = "") {
            if (!sensitive) {
                return false;
            }

            if (!bar.editing) {
                bar.start_search ();
            }

            set_search_mode (true);
            if (term != "") {
                bar.text = term;
                on_text_edited (term);
            }

            return true;
        }

        public bool enter_navigate_mode () {
            if (!sensitive) {
                return false;
            }

            set_search_mode (false);
            bar.start_editing (null, true);
            return true;
        }

        public void cancel () {
            search_results.cancel ();
            bar.stop_editing ();
        }

        private void set_search_mode (bool searching) {
            search_mode = searching;
            bar.entry_icon_name = searching ? Files.ICON_PATHBAR_PRIMARY_FIND_SYMBOLIC : null;
        }

        private void on_search_clicked () {
            enter_search_mode ();
        }

        private void on_refresh () {
            activate_action ("win.refresh", null);
        }

        private void on_edit_started () {
            search_mode = bar.searching;
            search_results.reset ();
            completion_dir = null;
            var path = path_of (displayed_path, false);
            search_location = FileUtils.get_file_for_path (path);
        }

        private void on_edit_ended () {
            search_results.cancel ();
            update_content ();
        }

        private static bool text_is_path (string text) {
            return text.contains (Path.DIR_SEPARATOR_S) || text.contains (":");
        }

        private void on_text_edited (string text) {
            if (text == "" || !text_is_path (text)) {
                set_search_mode (true);
                if (text != "" && search_location != null) {
                    search_results.search (text, search_location);
                } else {
                    search_results.reset ();
                }
            } else {
                if (search_mode) {
                    set_search_mode (false);
                    search_results.reset ();
                }

                complete (text);
            }
        }

        private void on_accepted (string text) {
            if (search_mode) {
                search_results.accept_selected (false);
            } else if (text != "") {
                path_change_request (FileUtils.sanitize_path (text, path_of (displayed_path, false), true),
                                     Files.OpenFlag.DEFAULT);
            }
        }

        private void on_suggestion_move (int delta) {
            search_results.move (delta);
        }

        private bool on_key_pressed (uint keyval, uint keycode, Gdk.ModifierType state) {
            if (!bar.editing) {
                return false;
            }

            if (!search_mode) {
                return on_path_key_pressed (keyval, state);
            }

            switch (keyval) {
                case Gdk.Key.Return:
                case Gdk.Key.KP_Enter:
                case Gdk.Key.ISO_Enter:
                    if (Gdk.ModifierType.ALT_MASK in state) {
                        if (search_results.accept_selected (true)) {
                            bar.stop_editing ();
                        }

                        return true;
                    }

                    return false;

                case Gdk.Key.Tab:
                    search_results.move (1);
                    return true;

                case Gdk.Key.ISO_Left_Tab:
                    search_results.move (-1);
                    return true;

                default:
                    return false;
            }
        }

        /* With Control, up takes the typed path to its folder and down goes back to the crumbs */
        private bool on_path_key_pressed (uint keyval, Gdk.ModifierType state) {
            if (!(Gdk.ModifierType.CONTROL_MASK in state)) {
                return false;
            }

            switch (keyval) {
                case Gdk.Key.Up:
                case Gdk.Key.KP_Up:
                    bar.text = FileUtils.get_parent_path_from_path (bar.text);
                    var entry = ((Gtk.Window) get_root ()).get_focus () as Gtk.Editable;
                    if (entry != null) {
                        entry.set_position (-1);
                    }

                    return true;

                case Gdk.Key.Down:
                case Gdk.Key.KP_Down:
                    cancel ();
                    return true;

                default:
                    return false;
            }
        }

        /** Search results **/

        private void on_search_results_changed (bool any) {
            if (any) {
                bar.show_suggestions ();
            } else {
                bar.hide_suggestions ();
            }
        }

        private void on_search_results_file_selected (GLib.File file) {
            /* Returned result might be a link or a server */
            var gof = new Files.File (file, null);
            gof.ensure_query_info ();
            bar.stop_editing ();
            path_change_request (gof.get_target_location ().get_uri (), Files.OpenFlag.DEFAULT);
        }

        private void on_search_results_file_activated (GLib.File file) {
            bar.stop_editing ();
            if (in_chooser) {
                file_chosen (file);
                return;
            }

            AppInfo? app = MimeActions.get_default_application_for_glib_file (file);
            MimeActions.open_glib_file_request.begin (file, this, app);
        }

        private void on_search_results_first_match_found (GLib.File? file) {
            focus_file_request (file);
        }

        private void on_search_results_cursor_changed (GLib.File? file) {
            if (file == null) {
                return;
            }

            if (focus_timeout_id > 0) {
                GLib.Source.remove (focus_timeout_id);
            }

            focus_timeout_id = GLib.Timeout.add (300, () => {
                focus_file_request (file);
                focus_timeout_id = 0;
                return GLib.Source.REMOVE;
            });
        }

        private void on_search_results_working_changed () {
            if (bar.editing && search_mode) {
                bar.entry_icon_name = search_results.working ? Files.ICON_PATHBAR_SECONDARY_WORKING_SYMBOLIC :
                                                               Files.ICON_PATHBAR_PRIMARY_FIND_SYMBOLIC;
            }
        }

        /** Completion of the folder names of a typed path **/

        private void complete (string path) {
            if (path.has_prefix ("admin:/")) {
                return;
            }

            var current = path_of (displayed_path, false);
            /* don't use get_basename (), it will return "folder" for "/folder/" */
            to_complete = path.slice (path.last_index_of_char ('/') + 1, path.length);
            completion_text = "";
            match_found = false;
            if (to_complete.length == 0 || path == current) {
                return;
            }

            GLib.File? file = FileUtils.get_file_for_path (FileUtils.sanitize_path (path, current, true));
            if (file == null || !file.has_parent (null)) {
                return;
            }

            completion_dir = Directory.from_gfile (file.get_parent ());
            completion_dir.init (on_completion_file_loaded, null);
        }

        private void on_completion_file_loaded (Files.File file) {
            if (!file.is_directory || !bar.editing) {
                return;
            }

            string name = file.get_display_name ();
            if (name.length <= to_complete.length || !name.up ().has_prefix (to_complete.up ()) ||
                !bar.text.has_suffix (to_complete)) {

                return;
            }

            var residue = name.slice (to_complete.length, name.length);
            if (!match_found) {
                match_found = true;
                completion_text = residue;
            } else {
                unichar c1, c2 = 0;
                int index1 = 0, index2 = 0;
                var common = "";
                while (completion_text.get_next_char (ref index1, out c1) &&
                       residue.get_next_char (ref index2, out c2) && c1 == c2 && index1 == index2) {

                    common += c1.to_string ();
                }

                completion_text = common;
            }

            bar.completion = completion_text;
        }
    }
}
