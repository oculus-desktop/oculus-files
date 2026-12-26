/***
    Copyright (c) 2015-2018 elementary LLC <https://elementary.io>

    This program is free software: you can redistribute it and/or modify it
    under the terms of the GNU Lesser General Public License version 3, as published
    by the Free Software Foundation.

    This program is distributed in the hope that it will be useful, but
    WITHOUT ANY WARRANTY; without even the implied warranties of
    MERCHANTABILITY, SATISFACTORY QUALITY, or FITNESS FOR A PARTICULAR
    PURPOSE. See the GNU General Public License for more details.

    You should have received a copy of the GNU General Public License along
    with this program. If not, see <http://www.gnu.org/licenses/>.

    Authors : Jeremy Wootten <jeremywootten@gmail.com>
***/


namespace Files.View {
    /**
     * A view of one folder. In the column view the slot covers the whole chain of open folders: it loads the
     * root one, and its directory is the deepest one open.
     */
    public class Slot : Files.AbstractSlot {
        public unowned View.ViewContainer ctab { get; construct; }
        public ViewMode mode { get; construct; }

        private Files.AbstractDirectoryView? dir_view = null;
        private uint reload_timeout_id = 0;
        private bool original_reload_request = false;

        private const string EMPTY_MESSAGE = _("This Folder does not contain any files");
        private const string EMPTY_TRASH_MESSAGE = _("Trash does not contain any files");
        private const string EMPTY_RECENT_MESSAGE = _("There Are No Recent Files");
        private const string DENIED_MESSAGE = _("Access Denied");

        /* The folder whose files fill the view */
        public Files.Directory directory_to_show { get; private set; }

        public bool is_active {get; protected set;}

        public unowned View.ViewHost? window {
            get { return ctab.window; }
        }

        public override bool is_frozen {
            set {
                if (dir_view != null) {
                    dir_view.is_frozen = value;
                    frozen_changed (value);
                }
            }

            get {
                return dir_view == null || dir_view.is_frozen;
            }
        }

        public override bool locked_focus {
            get {
                return dir_view != null && dir_view.renaming;
            }
        }

        public signal void frozen_changed (bool freeze);
        public signal void folder_deleted (Files.File file, Directory parent);
        /* The column view opened or closed a folder */
        public signal void current_directory_changed ();

        public Slot (GLib.File _location, View.ViewContainer _ctab, ViewMode _mode) {
            Object (
                ctab: _ctab,
                mode: _mode,
                location: _location
            );
        }

        construct {
            directory_to_show = directory;
            switch (mode) {
                case ViewMode.MILLER_COLUMNS:
                    dir_view = new Files.ColumnView (this);
                    break;

                case ViewMode.LIST:
                    dir_view = new Files.ListView (this);
                    break;

                default:
                    dir_view = new Files.IconView (this);
                    break;
            }

            add_overlay_widget (dir_view);
            connect_dir_signals ();
            dir_view.path_change_request.connect (on_dir_view_path_change_request);
            dir_view.selection_changed.connect (on_dir_view_selection_changed);
            active.connect (on_active);
            inactive.connect (on_inactive);
            folder_deleted.connect (on_folder_deleted);

            is_active = false;
            is_frozen = true;
        }

        ~Slot () {
            debug ("Slot %i destruct", slot_number);
        }

        private void on_active () {
            if (!is_active) {
                is_active = true;
                grab_focus ();
            }
        }

        private void on_inactive () {
            is_active = false;
        }

        private void on_folder_deleted (Files.File file, Directory parent) {
            if (window != null) {
                ((Files.Application)(window.application)).folder_deleted (file.location);
            }
        }

        private void on_dir_view_selection_changed (GLib.List<Files.File> files) {
            selection_changed (files);
        }

        private void connect_dir_signals () {
            directory_to_show.done_loading.connect (on_directory_done_loading);
            directory_to_show.need_reload.connect (on_directory_need_reload);
        }

        private void disconnect_dir_signals () {
            directory_to_show.done_loading.disconnect (on_directory_done_loading);
            directory_to_show.need_reload.disconnect (on_directory_need_reload);
        }

        public void set_current_directory (Files.Directory current) {
            if (current != directory) {
                directory = current;
                current_directory_changed ();
            }
        }

        private void on_directory_done_loading (Directory dir) {
            directory_loaded (dir);
            is_frozen = false;
        }

        private void on_directory_need_reload (Directory dir, bool original_request) {
            if (!is_frozen) {
                ctab.prepare_reload (); // Save selection
                directory = directory_to_show;
                dir_view.prepare_reload (dir); /* clear model but do not change directory */
                /* view and slot are unfrozen when done loading signal received */
                is_frozen = true;
                path_changed ();
                /* if original_request false, leave original_load_request as it is (it may already be true
                 * if reloading in response to reload button press). */
                if (original_request) {
                    original_reload_request = true;
                }
                /* Only need to initialise directory once - the slot that originally received the
                 * reload request does this */
                if (original_reload_request) {
                    schedule_reload ();
                    original_reload_request = false;
                }
            }
        }

        private void schedule_reload () {
            /* Allow time for other slots showing this directory to prepare for reload.
             * Also a delay is needed when a mount is added and trash reloads. */
            if (reload_timeout_id > 0) {
                warning ("Path change request received too rapidly");
                return;
            }

            reload_timeout_id = Timeout.add (100, on_reload_timeout);
        }

        private bool on_reload_timeout () {
            reload_timeout_id = 0;
            directory_to_show.reload ();
            return GLib.Source.REMOVE;
        }

        private void on_dir_view_path_change_request (GLib.File loc, Files.OpenFlag flag, bool make_root) {
            if (flag == 0) { /* make view in existing container */
                user_path_change_request (loc, make_root);
            } else {
                new_container_request (loc, flag);
            }
        }

        public override void user_path_change_request (GLib.File loc, bool make_root = true) {
        /** Only this function must be used to change or reload the path **/
            var columns = dir_view as Files.ColumnView;
            if (!make_root && columns != null && columns.open_path (loc)) {
                return;
            }

            var old_dir = directory_to_show;
            disconnect_dir_signals ();
            location = loc;
            directory_to_show = directory;
            connect_dir_signals ();
            path_changed ();
            /* ViewContainer listens to this signal takes care of updating appearance */
            dir_view.change_directory (old_dir, directory_to_show);
            initialize_directory ();
        }

        public override void initialize_directory () {
            if (directory_to_show.is_loading ()) {
                /* This can happen when restoring duplicate tabs */
                debug ("Slot.initialize_directory () called when directory already loading - ignoring");
                return;
            }
            /* view and slot are unfrozen when done loading signal received */
            is_frozen = true;
            directory_to_show.init ();
        }

        public override void reload (bool non_local_only = false) {
            if (!non_local_only || !directory_to_show.is_local) {
                original_reload_request = true;
                /* Propagate reload signal to any other slot showing this directory indicating it is not
                 * the original signal */
                directory_to_show.need_reload (false);
            }
        }

        public override bool set_all_selected (bool select_all) {
            if (select_all) {
                dir_view.select_all ();
            } else {
                dir_view.unselect_all ();
            }

            return true;
        }

        public override unowned GLib.List<Files.File>? get_selected_files () {
            return dir_view.get_selected_files ();
        }

        public override void select_glib_files (GLib.List<GLib.File> files, GLib.File? focus_location) {
            dir_view.select_glib_files_when_thawed (files, focus_location);
        }

        public void select_gof_file (Files.File gof) {
            dir_view.select_gof_file (gof);
        }

        public override void focus_first_for_empty_selection (bool select = true) {
            dir_view.focus_first_for_empty_selection (select);
        }

        public override void set_active_state (bool set_active, bool animate = true) {
            if (set_active) {
                active (true, animate);
            } else {
                inactive ();
            }
        }

        public override unowned Files.AbstractSlot? get_current_slot () {
            return this as Files.AbstractSlot;
        }

        public unowned Files.AbstractDirectoryView? get_directory_view () {
            return dir_view;
        }

        public override string? get_root_uri () {
            return directory_to_show.file.uri;
        }

        public override string? get_tip_uri () {
            return mode == ViewMode.MILLER_COLUMNS ? uri : null;
        }

        private bool focus_pending = false;

        public override void grab_focus () {
            /* The view can take the keyboard once it is on screen */
            if (dir_view.get_mapped ()) {
                dir_view.focus_view ();
            } else if (!focus_pending) {
                focus_pending = true;
                dir_view.map.connect (on_view_mapped);
            }
        }

        private void on_view_mapped () {
            dir_view.map.disconnect (on_view_mapped);
            focus_pending = false;
            if (is_active) {
                dir_view.focus_view ();
            }
        }

        public override void zoom_in () {
            dir_view.zoom_in ();
        }

        public override void zoom_out () {
            dir_view.zoom_out ();
        }

        public override void zoom_normal () {
            dir_view.zoom_normal ();
        }

        public override void close () {
            debug ("SLOT close %s", uri);
            if (reload_timeout_id > 0) {
                Source.remove (reload_timeout_id);
                reload_timeout_id = 0;
            }

            directory_to_show.cancel ();
            disconnect_dir_signals ();
            dir_view.close ();
            dir_view.path_change_request.disconnect (on_dir_view_path_change_request);
            dir_view.selection_changed.disconnect (on_dir_view_selection_changed);
            active.disconnect (on_active);
            inactive.disconnect (on_inactive);
            folder_deleted.disconnect (on_folder_deleted);
        }

        public void refresh_files () {
            directory_to_show.update_files ();
        }

        public override FileInfo? lookup_file_info (GLib.File loc) {
            Files.File? gof = directory.file_hash_lookup_location (loc);
            return gof != null ? gof.info : null;
        }

        public string get_empty_message () {
            unowned var dir = directory_to_show;
            if (dir.is_recent) {
                return EMPTY_RECENT_MESSAGE;
            } else if (dir.is_trash && (dir.file.uri == Files.TRASH_URI + Path.DIR_SEPARATOR_S)) {
                return EMPTY_TRASH_MESSAGE;
            } else if (dir.permission_denied) {
                return DENIED_MESSAGE;
            }

            return EMPTY_MESSAGE;
        }
    }
}
