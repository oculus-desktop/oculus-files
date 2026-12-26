/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2015-2018 elementary LLC <https://elementary.io>
 *                         2026 Oculus Desktop Project
 */

/**
 * The column view: one view of the whole chain of open folders. The folder the slot shows is the deepest open one.
 */
public class Files.ColumnView : Files.AbstractDirectoryView {
    private Marble.FileColumns columns;
    private Gtk.Sorter name_sorter;
    /* The open folders below the root, one for each column after the first */
    private Gee.ArrayList<Files.File> open_folders;
    private Gee.ArrayList<Marble.FileRows> watched;
    private Gee.HashMap<Files.Directory, Files.File> subdirectories;
    /* Folders still to be opened, outermost first */
    private Gee.ArrayList<Files.File> wanted;
    private Files.Directory deepest;
    private uint sync_id = 0;

    public override Gtk.SelectionModel? selection_model {
        get {
            var column = active_column ();
            return column != null ? column.model : null;
        }
    }

    public override unowned Files.Directory current_directory {
        get {
            return deepest ?? slot.directory_to_show;
        }
    }

    protected override bool shows_empty_text {
        get {
            return true;
        }
    }

    public ColumnView (View.Slot _slot) {
        base (_slot);
        deepest = null;
    }

    private static Marble.FileColumns create_columns (Files.ListModel model, Gtk.Sorter sorter) {
        return new Marble.FileColumns (
            model,
            (item) => { return model.get_children ((Files.File) item); },
            sorter
        );
    }

    /* The columns sort as the folder's sort column says */
    private static Gtk.Sorter create_sorter (Files.ListModel model) {
        return new Gtk.CustomSorter ((a, b) => {
            Files.ListModel.ColumnID column;
            Gtk.SortType order;
            model.get_sort_column (out column, out order);
            var reversed = order == Gtk.SortType.DESCENDING;
            var result = ((Files.File) a).compare_for_sort ((Files.File) b, column, false, reversed);
            return reversed ? -result : result;
        });
    }

    protected override Marble.FileView create_view () {
        open_folders = new Gee.ArrayList<Files.File> ();
        watched = new Gee.ArrayList<Marble.FileRows> ();
        subdirectories = new Gee.HashMap<Files.Directory, Files.File> ();
        wanted = new Gee.ArrayList<Files.File> ();
        name_sorter = create_sorter (model);
        columns = create_columns (model, name_sorter);
        columns.empty_text = slot.get_empty_message ();
        columns.folder_opened.connect (on_folder_opened);
        watch_columns ();
        Files.Preferences.get_default ().notify["show-file-preview"].connect (update_preview);
        update_preview ();
        return columns;
    }

    private void update_preview () {
        /* A chooser is too narrow for a preview: it scrolls the file names out of sight */
        if (chooser != null || !Files.Preferences.get_default ().show_file_preview) {
            columns.set_preview (null);
        } else {
            columns.set_preview (preview_for);
        }
    }

    private Gtk.Widget? preview_for (Marble.FileItem item) {
        return new View.DetailsColumn ((Files.File) item, this);
    }

    public override GLib.Settings get_view_settings () {
        return Files.column_view_settings;
    }

    public override void focus_view () {
        columns.focus_view ();
    }

    private Gee.ArrayList<Marble.FileRows> column_widgets () {
        var found = new Gee.ArrayList<Marble.FileRows> ();
        collect_columns (columns, found);
        return found;
    }

    private static void collect_columns (Gtk.Widget widget, Gee.ArrayList<Marble.FileRows> found) {
        var rows = widget as Marble.FileRows;
        if (rows != null) {
            found.add (rows);
            return;
        }

        for (var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
            collect_columns (child, found);
        }
    }

    private Marble.FileRows? active_column () {
        var all = column_widgets ();
        if (all.is_empty) {
            return null;
        }

        var root = get_root ();
        var focus = root != null ? root.get_focus () : null;
        foreach (var column in all) {
            if (focus != null && (focus == column || focus.is_ancestor (column))) {
                return column;
            }
        }

        return all.last ();
    }

    /* The columns do not say when their selections change */
    private void watch_columns () {
        var all = column_widgets ();
        foreach (var column in all) {
            if (!(column in watched)) {
                column.model.selection_changed.connect (on_view_selection_changed);
                column.model.items_changed.connect (on_column_items_changed);
                watched.add (column);
            }
        }

        var gone = new Gee.ArrayList<Marble.FileRows> ();
        foreach (var column in watched) {
            if (!(column in all)) {
                gone.add (column);
            }
        }

        foreach (var column in gone) {
            if (column.model != null) {
                column.model.selection_changed.disconnect (on_view_selection_changed);
                column.model.items_changed.disconnect (on_column_items_changed);
            }

            watched.remove (column);
        }
    }

    private void on_column_items_changed () {
        schedule_thumbnails ();
    }

    private void on_folder_opened (Marble.FileItem? folder) {
        var depth = column_widgets ().size - 1;
        while (open_folders.size > int.max (depth - 1, 0)) {
            open_folders.remove_at (open_folders.size - 1);
        }

        if (folder != null && depth > 0) {
            open_folders.add ((Files.File) folder);
            load_subdirectory ((Files.File) folder);
        }

        watch_columns ();
        if (sync_id == 0) {
            sync_id = Idle.add (sync_deepest);
        }

        on_view_selection_changed ();
    }

    /* Tells the slot which folder is the deepest, and forgets folders no longer shown */
    private bool sync_deepest () {
        sync_id = 0;
        deepest = open_folders.is_empty ? null : Files.Directory.from_file (open_folders.last ());
        var closed = new Gee.ArrayList<Files.File> ();
        foreach (var file in subdirectories.values) {
            if (!(file in open_folders)) {
                closed.add (file);
            }
        }

        foreach (var file in closed) {
            model.unload_subdirectory (file);
        }

        slot.set_current_directory (deepest ?? slot.directory_to_show);
        open_next_wanted ();
        return Source.REMOVE;
    }

    private void load_subdirectory (Files.File file) {
        var directory = Files.Directory.from_file (file);
        if (subdirectories.has_key (directory)) {
            return;
        }

        subdirectories[directory] = file;
        directory.done_loading.connect (on_subdirectory_loaded);
        directory.init ();
    }

    private void on_subdirectory_loaded (Files.Directory directory) {
        directory.done_loading.disconnect (on_subdirectory_loaded);
        model.load_subdirectory (directory);
        directory.file_added.connect (on_subdirectory_file_added);
        directory.file_changed.connect (on_subdirectory_file_changed);
        directory.file_deleted.connect (on_subdirectory_file_deleted);
        directory.icon_changed.connect (on_subdirectory_file_changed);
        schedule_thumbnails ();
        open_next_wanted ();
    }

    private void disconnect_subdirectory (Files.Directory directory) {
        directory.done_loading.disconnect (on_subdirectory_loaded);
        directory.file_added.disconnect (on_subdirectory_file_added);
        directory.file_changed.disconnect (on_subdirectory_file_changed);
        directory.file_deleted.disconnect (on_subdirectory_file_deleted);
        directory.icon_changed.disconnect (on_subdirectory_file_changed);
    }

    private void on_subdirectory_file_added (Files.Directory directory, Files.File? file, bool is_internal) {
        if (file != null) {
            model.insert_sorted (file, directory);
        }
    }

    private void on_subdirectory_file_changed (Files.Directory directory, Files.File file) {
        if (!file.location.equal (directory.file.location)) {
            model.file_changed (file, directory);
        }
    }

    private void on_subdirectory_file_deleted (Files.Directory directory, Files.File file) {
        file.exists = false;
        model.remove_file (file, directory);
    }

    private void on_subdirectory_unloaded (Files.Directory directory) {
        if (subdirectories.has_key (directory)) {
            disconnect_subdirectory (directory);
            subdirectories.unset (directory);
        }
    }

    protected override void on_directory_done_loading (Files.Directory directory) {
        base.on_directory_done_loading (directory);
        columns.resort ();
        open_next_wanted ();
    }

    protected override void apply_sort (Files.ListModel.ColumnID column, Gtk.SortType order) {
        base.apply_sort (column, order);
        columns.resort ();
    }

    protected override void set_folders_first (bool folders_first) {
        base.set_folders_first (folders_first);
        columns.folders_first = folders_first;
    }

    protected override void on_resorted () {
        columns.resort ();
        base.on_resorted ();
    }

    /* Opens the column of a folder, shown in the column at index */
    private bool open_in_column (int index, Files.File file) {
        var all = column_widgets ();
        if (index >= all.size) {
            return false;
        }

        var column = all[index];
        for (uint i = 0; i < column.model.get_n_items (); i++) {
            if (column.model.get_item (i) == file) {
                column.select_item (file);
                /* Marble has no call for this yet: what a click on the folder does */
                Signal.emit_by_name (column, "open-requested", file);
                return true;
            }
        }

        return false;
    }

    private void open_next_wanted () {
        if (wanted.is_empty) {
            return;
        }

        var index = column_widgets ().size - 1;
        var file = wanted[0];
        if (open_in_column (index, file)) {
            wanted.remove_at (0);
        }
    }

    /* Shows a folder below the root by opening the columns that lead to it. Returns false if it is not below */
    public bool open_path (GLib.File location) {
        var root = slot.directory_to_show.location;
        wanted.clear ();
        var chain = new Gee.ArrayList<Files.File> ();
        var step = location;
        while (step != null && !step.equal (root)) {
            chain.insert (0, Files.File.get (step));
            step = step.get_parent ();
        }

        if (step == null) {
            return false;
        }

        int common = 0;
        while (common < chain.size && common < open_folders.size &&
               chain[common].location.equal (open_folders[common].location)) {
            common++;
        }

        if (common < open_folders.size) {
            /* Close what is beyond the common part */
            var all = column_widgets ();
            Signal.emit_by_name (all[common + 1], "left");
        }

        for (int i = common; i < chain.size; i++) {
            wanted.add (chain[i]);
        }

        open_next_wanted ();
        return true;
    }

    public string tip_uri () {
        return current_directory.file.uri;
    }

    protected override bool on_backspace () {
        var all = column_widgets ();
        if (all.size > 1) {
            var column = active_column ();
            var index = all.index_of (column);
            Signal.emit_by_name (all[int.max (index, 1)], "left");
        } else {
            slot.ctab.go_up ();
        }

        return true;
    }

    protected override Files.File folder_at (double x, double y) {
        var all = column_widgets ();
        for (int i = 0; i < all.size; i++) {
            Graphene.Rect bounds = {};
            if (all[i].compute_bounds (columns, out bounds) && x >= bounds.origin.x &&
                x < bounds.origin.x + bounds.size.width) {

                return i == 0 || i > open_folders.size ? slot.directory_to_show.file : open_folders[i - 1];
            }
        }

        return current_directory.file;
    }

    protected override void load_folder (Files.File file) {
        /* A double click makes the folder the root, as does Return on a folder in the first column */
        path_change_request (file.get_target_location (), Files.OpenFlag.DEFAULT, true);
    }

    private void reset_columns () {
        wanted.clear ();
        open_folders.clear ();
        deepest = null;
        foreach (var directory in subdirectories.keys) {
            disconnect_subdirectory (directory);
        }

        subdirectories.clear ();
    }

    public override void change_directory (Files.Directory old_dir, Files.Directory new_dir) {
        reset_columns ();
        columns.set_root (model);
        base.change_directory (old_dir, new_dir);
        columns.empty_text = slot.get_empty_message ();
        watch_columns ();
    }

    public override void prepare_reload (Files.Directory directory) {
        reset_columns ();
        columns.set_root (model);
        base.prepare_reload (directory);
        watch_columns ();
    }

    public override void close () {
        if (sync_id > 0) {
            Source.remove (sync_id);
            sync_id = 0;
        }

        reset_columns ();
        Files.Preferences.get_default ().notify["show-file-preview"].disconnect (update_preview);
        columns.set_preview (null);
        base.close ();
    }

    construct {
        model.subdirectory_unloaded.connect (on_subdirectory_unloaded);
    }
}
