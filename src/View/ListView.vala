/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2015-2020 elementary LLC <https://elementary.io>
 *                         2026 Oculus Desktop Project
 */

public class Files.ListView : Files.AbstractDirectoryView {
    /* We wait two seconds after a row is collapsed to unload the subdirectory */
    private const int COLLAPSE_TO_UNLOAD_DELAY = 2;

    private Marble.FileList list;
    private Gtk.ColumnViewColumn[] columns;
    private Gtk.ColumnViewSorter? view_sorter = null;
    private Gee.HashMap<Files.Directory, Files.File> subdirectories;
    private Gee.HashSet<Files.File> to_unload;
    private uint unload_id = 0;
    private bool sorting = false;

    public override Gtk.SelectionModel? selection_model {
        get {
            return list.model;
        }
    }

    public ListView (View.Slot _slot) {
        base (_slot);
    }

    /* Static, so that what the list keeps holds the model and not this view */
    private static Marble.FileList create_list (Files.ListModel model) {
        return new Marble.FileList (
            model,
            (item) => { return model.get_children ((Files.File) item); },
            Files.ListModel.column_sorter (Files.ListModel.ColumnID.FILENAME),
            _("Filename")
        );
    }

    protected override Marble.FileView create_view () {
        subdirectories = new Gee.HashMap<Files.Directory, Files.File> ();
        to_unload = new Gee.HashSet<Files.File> ();
        list = create_list (model);

        columns = new Gtk.ColumnViewColumn[Files.ListModel.ColumnID.NUM_COLUMNS];
        columns[Files.ListModel.ColumnID.SIZE] = list.add_column (
            _("Size"), (item) => { return ((Files.File) item).format_size ?? ""; },
            Files.ListModel.column_sorter (Files.ListModel.ColumnID.SIZE), true);
        columns[Files.ListModel.ColumnID.TYPE] = list.add_column (
            _("Type"), (item) => { return ((Files.File) item).formated_type ?? ""; },
            Files.ListModel.column_sorter (Files.ListModel.ColumnID.TYPE), false);
        columns[Files.ListModel.ColumnID.MODIFIED] = list.add_column (
            _("Modified"), (item) => { return ((Files.File) item).formated_modified ?? ""; },
            Files.ListModel.column_sorter (Files.ListModel.ColumnID.MODIFIED), true);

        list.expanded_changed.connect (on_expanded_changed);
        list.model.selection_changed.connect (on_view_selection_changed);
        model.subdirectory_unloaded.connect (on_subdirectory_unloaded);
        watch_sorter (list);
        return list;
    }

    /* The list says nothing about a click on a column's title; its column view's sorter does */
    private void watch_sorter (Gtk.Widget widget) {
        var column_view = widget as Gtk.ColumnView;
        if (column_view != null) {
            view_sorter = (Gtk.ColumnViewSorter) column_view.sorter;
            columns[Files.ListModel.ColumnID.FILENAME] =
                (Gtk.ColumnViewColumn) column_view.columns.get_item (0);
            view_sorter.changed.connect (on_view_sorter_changed);
            return;
        }

        for (var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
            watch_sorter (child);
        }
    }

    private void on_view_sorter_changed () {
        if (sorting || view_sorter == null) {
            return;
        }

        unowned var primary = view_sorter.get_primary_sort_column ();
        for (int i = 0; i < columns.length; i++) {
            if (columns[i] != null && columns[i] == primary) {
                model.set_sort_column ((Files.ListModel.ColumnID) i, view_sorter.get_primary_sort_order ());
            }
        }
    }

    protected override void apply_sort (Files.ListModel.ColumnID column, Gtk.SortType order) {
        base.apply_sort (column, order);
        if (column >= 0 && column < columns.length && columns[column] != null) {
            sorting = true;
            list.sort_by (columns[column], order);
            sorting = false;
        }
    }

    protected override void set_folders_first (bool folders_first) {
        base.set_folders_first (folders_first);
        list.folders_first = folders_first;
    }

    protected override void on_resorted () {
        list.resort ();
        base.on_resorted ();
    }

    public override GLib.Settings get_view_settings () {
        return Files.list_view_settings;
    }

    public override void focus_view () {
        list.focus_view ();
    }

    private void on_expanded_changed (Marble.FileItem item, bool expanded) {
        var file = (Files.File) item;
        file.set_expanded (expanded);
        if (!expanded) {
            /* Unloaded after a delay, in case of rapid collapsing and expanding of rows */
            to_unload.add (file);
            if (unload_id > 0) {
                Source.remove (unload_id);
            }

            unload_id = Timeout.add_seconds (COLLAPSE_TO_UNLOAD_DELAY, unload_directories);
            return;
        }

        to_unload.remove (file);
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
        list.resort ();
        connect_subdirectory (directory);
        schedule_thumbnails ();
    }

    private void connect_subdirectory (Files.Directory directory) {
        directory.file_added.connect (on_subdirectory_file_added);
        directory.file_changed.connect (on_subdirectory_file_changed);
        directory.file_deleted.connect (on_subdirectory_file_deleted);
        directory.icon_changed.connect (on_subdirectory_file_changed);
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

    private bool unload_directories () {
        unload_id = 0;
        foreach (var file in to_unload) {
            if (!file.is_expanded) {
                model.unload_subdirectory (file);
            }
        }

        to_unload.clear ();
        return Source.REMOVE;
    }

    private void on_subdirectory_unloaded (Files.Directory directory) {
        if (subdirectories.has_key (directory)) {
            disconnect_subdirectory (directory);
            subdirectories.unset (directory);
        }
    }

    protected override void cancel () {
        if (unload_id > 0) {
            Source.remove (unload_id);
            unload_id = 0;
        }

        base.cancel ();
        foreach (var directory in subdirectories.keys) {
            disconnect_subdirectory (directory);
        }

        subdirectories.clear ();
        to_unload.clear ();
    }
}
