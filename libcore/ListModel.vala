/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2021 elementary, Inc. (https://elementary.io)
 *                         2026 Oculus Desktop Project
 */

/**
 * The files of a folder as the views take them: a list of Files.File, in no particular order, and a list of the same
 * kind for each folder in it that has been loaded.
 *
 * A view that sorts for itself (Marble.FileList, Marble.FileColumns) takes the model with get_children () and
 * column_sorter (). One that does not (Marble.FileGrid) takes sorted, which follows the sort column, its direction and
 * whether folders come first.
 */
public class Files.ListModel : GLib.Object, GLib.ListModel {
    public enum ColumnID {
        FILENAME,
        SIZE,
        TYPE,
        MODIFIED,
        NUM_COLUMNS;

        public static ColumnID from_string (string column_id) {
            switch (column_id) {
                case "name":
                    return ColumnID.FILENAME;
                case "size":
                    return ColumnID.SIZE;
                case "type":
                    return ColumnID.TYPE;
                case "modified":
                    return ColumnID.MODIFIED;
                default:
                    return (ColumnID) (-1);
            }
        }

        public unowned string to_string () {
            switch (this) {
                case ColumnID.FILENAME:
                    return "name";
                case ColumnID.SIZE:
                    return "size";
                case ColumnID.TYPE:
                    return "type";
                case ColumnID.MODIFIED:
                    return "modified";
                default:
                    critical ("COLUMN id %u unsupported", this);
                    return "";
            }
        }
    }

    /* Lets a file chooser leave out the files its filter does not match */
    public delegate bool VisibleFunc (Files.File file);

    /* A file that is in the model */
    private class Node {
        public Files.File file;
        public unowned Node? parent; // null at the top
        public GLib.ListStore? children; // made when first asked for
        public Gee.HashSet<string> child_uris;
        public bool loaded;
    }

    public signal void subdirectory_unloaded (Files.Directory directory);
    /* The sort column or its direction was changed */
    public signal void sort_column_changed ();
    /* Files changed in ways that may move them: a view that sorts for itself sorts again now */
    public signal void resorted ();

    public bool show_hidden_files { get; set; default = false; }

    /* Files cannot be chosen when a folder is wanted: they are shown faint */
    private bool _folders_only = false;
    public bool folders_only {
        get {
            return _folders_only;
        }

        set {
            _folders_only = value;
            foreach (var node in nodes.values) {
                node.file.unavailable = value && !node.file.is_folder ();
            }
        }
    }

    public bool is_empty {
        get {
            return nodes.size == 0;
        }
    }

    public bool sort_pending {
        get {
            return resort_id > 0;
        }
    }

    public Files.FileSorter sorter { get; private set; }

    private Gtk.SortListModel? _sorted = null;
    public Gtk.SortListModel sorted {
        get {
            if (_sorted == null) {
                _sorted = new Gtk.SortListModel (this, sorter);
            }

            return _sorted;
        }
    }

    private GLib.ListStore root = new GLib.ListStore (typeof (Files.File));
    private Gee.HashMap<string, Node> nodes = new Gee.HashMap<string, Node> ();
    private VisibleFunc? visible_func = null;
    private uint resort_id = 0;

    /* Files added while frozen, which the lists do not have yet */
    private int frozen = 0;
    private Gee.HashMap<GLib.ListStore, GenericArray<Files.File>> pending =
        new Gee.HashMap<GLib.ListStore, GenericArray<Files.File>> ();

    construct {
        sorter = new Files.FileSorter ();
        root.items_changed.connect (on_root_changed);
    }

    public override void dispose () {
        if (resort_id > 0) {
            GLib.Source.remove (resort_id);
            resort_id = 0;
        }

        base.dispose ();
    }

    private void on_root_changed (uint position, uint removed, uint added) {
        items_changed (position, removed, added);
    }

    public GLib.Type get_item_type () {
        return typeof (Files.File);
    }

    public uint get_n_items () {
        return root.get_n_items ();
    }

    public GLib.Object? get_item (uint position) {
        return root.get_item (position);
    }

    public void set_visible_func (owned VisibleFunc func) {
        visible_func = (owned) func;
    }

    /* The number of files at the top */
    public uint get_length () {
        return root.get_n_items ();
    }

    public Files.File? file_at (uint position) {
        return (Files.File?) root.get_item (position);
    }

    public bool contains (Files.File file) {
        return nodes.has_key (file.uri);
    }

    /* Where a file is in the model's own order, at the top level */
    public bool find (Files.File file, out uint position) {
        position = 0;
        var node = nodes[file.uri];
        return node != null && node.parent == null && root.find (node.file, out position);
    }

    /* For an ascending column of a view that sorts for itself and keeps folders first */
    public static Gtk.Sorter column_sorter (ColumnID column) {
        return new Gtk.CustomSorter ((a, b) => {
            var first = a as Files.File;
            var second = b as Files.File;
            if (first == null || second == null) {
                return 0;
            }

            return first.compare_for_sort (second, column, false, false);
        });
    }

    /* The list of a folder's files, or null if the file is not a folder in the model. Empty until loaded */
    public GLib.ListModel? get_children (Files.File folder) {
        var node = nodes[folder.uri];
        if (node == null || !node.file.is_folder ()) {
            return null;
        }

        return children_of (node);
    }

    private GLib.ListStore children_of (Node node) {
        if (node.children == null) {
            node.children = new GLib.ListStore (typeof (Files.File));
            node.child_uris = new Gee.HashSet<string> ();
        }

        return node.children;
    }

    /* Between freeze () and thaw () added files reach the lists all at once, which is what loading a folder wants */
    public void freeze () {
        frozen++;
    }

    public void thaw () requires (frozen > 0) {
        if (--frozen > 0) {
            return;
        }

        foreach (var entry in pending.entries) {
            var added = new Object[entry.value.length];
            for (uint i = 0; i < added.length; i++) {
                added[i] = entry.value[i];
            }

            entry.key.splice (entry.key.get_n_items (), 0, added);
        }

        pending.clear ();
    }

    /* Returns true if the file was not in the model and was added */
    public bool add_file (Files.File file, Files.Directory dir) {
        if (nodes.has_key (file.uri) || (visible_func != null && !visible_func (file))) {
            return false;
        }

        var parent = nodes[dir.file.uri];
        if (parent != null && !parent.loaded) {
            return false; // It is found when the folder is loaded
        }

        insert (file, parent);
        return true;
    }

    /* By its name, or because a .hidden file says so */
    private static bool is_hidden (Files.File file) {
        return file.is_hidden || (file.info != null && file.info.has_attribute (FileAttribute.STANDARD_IS_HIDDEN) &&
                                  file.info.get_is_hidden ());
    }

    private void insert (Files.File file, Node? parent) {
        var node = new Node ();
        node.file = file;
        node.parent = parent;
        nodes[file.uri] = node;
        file.unavailable = folders_only && !file.is_folder ();

        unowned var store = root;
        if (parent != null) {
            parent.child_uris.add (file.uri);
            store = parent.children;
        }

        if (frozen > 0) {
            if (!pending.has_key (store)) {
                pending[store] = new GenericArray<Files.File> ();
            }

            pending[store].add (file);
        } else {
            store.append (file);
        }
    }

    public bool insert_sorted (Files.File file, Files.Directory dir) {
        if (add_file (file, dir)) {
            resort ();
            return true;
        }

        return false;
    }

    public void file_changed (Files.File file, Files.Directory dir) {
        var node = nodes[file.uri];
        if (node == null) {
            /* A hidden folder's parent is told of changes inside it, which is no reason to list it */
            if (show_hidden_files || !is_hidden (file)) {
                add_file (file, dir);
            }
        } else {
            node.file.changed ();
            resort ();
        }
    }

    /* Returns true if the file was found and removed */
    public bool remove_file (Files.File file, Files.Directory dir) {
        var node = nodes[file.uri];
        if (node == null) {
            return false;
        }

        unowned var store = root;
        if (node.parent != null) {
            node.parent.child_uris.remove (file.uri);
            store = node.parent.children;
        }

        forget_children (node);
        nodes.unset (file.uri);

        var waiting = pending[store];
        if (waiting != null && waiting.remove (node.file)) {
            return true;
        }

        uint position;
        if (store.find (node.file, out position)) {
            store.remove (position);
        }

        return true;
    }

    private void forget_children (Node node) {
        if (node.children == null) {
            return;
        }

        foreach (var uri in node.child_uris) {
            var child = nodes[uri];
            if (child != null) {
                forget_children (child);
                nodes.unset (uri);
            }
        }

        node.child_uris.clear ();
        pending.unset (node.children);
    }

    /* Fills the list of a folder that has been loaded from disk and is now shown */
    public void load_subdirectory (Files.Directory dir) {
        var node = nodes[dir.file.uri];
        if (node == null || node.loaded) {
            return;
        }

        children_of (node);
        node.loaded = true;
        freeze ();
        foreach (var file in dir.get_files ()) {
            if (show_hidden_files || !is_hidden (file)) {
                add_file (file, dir);
            }
        }

        thaw ();
    }

    /* Forgets what is in a folder that is no longer shown, so that it is read afresh next time */
    public bool unload_subdirectory (Files.File folder) {
        var node = nodes[folder.uri];
        if (node == null) {
            return false;
        }

        var dir = Files.Directory.from_file (node.file);
        dir.cancel ();
        forget_children (node);
        node.loaded = false;
        if (node.children != null) {
            node.children.remove_all ();
        }

        subdirectory_unloaded (dir);
        return true;
    }

    public void clear () {
        nodes.clear ();
        pending.clear ();
        root.remove_all ();
    }

    public void get_sort_column (out ColumnID column, out Gtk.SortType order) {
        column = sorter.column;
        order = sorter.order;
    }

    public void set_sort_column (ColumnID column, Gtk.SortType order) {
        if (column == sorter.column && order == sorter.order) {
            return;
        }

        sorter.set_sort (column, order);
        sort_column_changed ();
    }

    public void set_should_sort_directories_first (bool directories_first) {
        if (sorter.directories_first != directories_first) {
            sorter.directories_first = directories_first;
            resort ();
        }
    }

    /* Sorts again, once the main loop is idle: many changes often come at once */
    private void resort () {
        if (resort_id == 0) {
            resort_id = Idle.add (on_resort);
        }
    }

    private bool on_resort () {
        resort_id = 0;
        sorter.changed (Gtk.SorterChange.DIFFERENT);
        resorted ();
        return GLib.Source.REMOVE;
    }
}

/* Files by one column, as the list view's titles order them: folders stay first whichever way round */
public class Files.FileSorter : Gtk.Sorter {
    public Files.ListModel.ColumnID column { get; private set; default = Files.ListModel.ColumnID.FILENAME; }
    public Gtk.SortType order { get; private set; default = Gtk.SortType.ASCENDING; }
    public bool directories_first { get; set; default = true; }

    public void set_sort (Files.ListModel.ColumnID column, Gtk.SortType order) {
        this.column = column;
        this.order = order;
        changed (Gtk.SorterChange.DIFFERENT);
    }

    public override Gtk.Ordering compare (GLib.Object? item1, GLib.Object? item2) {
        var first = item1 as Files.File;
        var second = item2 as Files.File;
        if (first == null || second == null) {
            return Gtk.Ordering.EQUAL;
        }

        var reversed = order == Gtk.SortType.DESCENDING;
        var result = first.compare_for_sort (second, column, directories_first, reversed);
        return Gtk.Ordering.from_cmpfunc (reversed ? -result : result);
    }

    public override Gtk.SorterOrder get_order () {
        return Gtk.SorterOrder.PARTIAL;
    }
}
