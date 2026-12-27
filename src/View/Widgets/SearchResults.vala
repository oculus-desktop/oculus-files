/* Copyright 2015-2024 elementary, Inc. <https://elementary.io>
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace Files.View.Chrome {
    /**
     * The files found for what is typed in the location bar, listed under it. The bar keeps the keyboard and
     * passes on the keys that move in and take from the list.
     */
    public class SearchResults : Gtk.Box {
        private const string ELLIPSIS_NAME = "ELLIPSIS";
        /* The order of these categories governs the order in which matches appear in the search search_tree_view.
         * The category represents a first level sort.  Within a category the matches sort alphabetically on name */
        private enum Category {
            CURRENT_HEADER,
            CURRENT_BEGINS,
            CURRENT_CONTAINS,
            CURRENT_ELLIPSIS,
            DEEP_HEADER,
            DEEP_BEGINS,
            DEEP_CONTAINS,
            DEEP_ELLIPSIS,
            BOOKMARK_HEADER,
            BOOKMARK_BEGINS,
            BOOKMARK_CONTAINS,
            BOOKMARK_ELLIPSIS,
            RECENT_HEADER,
            RECENT_BEGINS,
            RECENT_CONTAINS,
            RECENT_ELLIPSIS;

            /* This function converts a Category enum to a letter which can be prefixed to the match
             * name to form a sort key.  This ensures that the categories appear in the list in the
             * desired order - that is within each class of results (current folder, deep search,
             * activity search and bookmark search), after the header, the matches appear with the
             * "begins with" ones first, then the "contains" and finally an "ellipsis" pseudo-match
             * appears if MAX_RESULTS is exceeded for that category.
             */
            public string to_string () {
                return CharacterSet.A_2_Z.get_char ((uint)this).to_string ();
            }
        }

        private class Match : Object {
            public string name { get; construct; }
            public string mime { get; construct; }
            public string path_string { get; construct; }
            public Icon icon { get; construct; }
            public GLib.File? file { get; construct; }
            public string sortkey { get; construct; }
            public Category category { get; construct; }

            public Match (FileInfo info, string path_string, GLib.File parent, SearchResults.Category category) {
                var _name = info.get_display_name ();
                Object (name: Markup.escape_text (_name),
                        mime: info.get_attribute_string (GLib.FileAttribute.STANDARD_CONTENT_TYPE),
                        icon: info.get_attribute_object (GLib.FileAttribute.STANDARD_ICON) as GLib.Icon,
                        path_string: path_string,
                        file: parent.resolve_relative_path (info.get_name ()),
                        sortkey: category.to_string () + _name);

            }

            public Match.from_bookmark (Bookmark bookmark, SearchResults.Category category) {
                var _name = bookmark.custom_name != "" && bookmark.custom_name != bookmark.basename ?
                    _("%s (%s)").printf (bookmark.custom_name, bookmark.basename) :
                    bookmark.basename;
                Object (
                        name: Markup.escape_text (_name),
                        mime: "inode/directory",
                        icon: bookmark.get_icon (),
                        path_string: "",
                        file: bookmark.get_location (),
                        sortkey: category.to_string () + _name
                );
            }

            public Match.ellipsis (SearchResults.Category category) {
                Object (name: "<b>" + _("More Results …") + "</b>",
                        mime: "",
                        icon: null,
                        path_string: "",
                        file: null,
                        sortkey: category.to_string () + ELLIPSIS_NAME);
            }
        }

        private enum Section {
            LOCAL,
            DEEP,
            BOOKMARK,
            RECENT,
            N_SECTIONS
        }

        const int MAX_RESULTS = 10;
        const int MAX_DEPTH = 5;
        const int DELAY_ADDING_RESULTS = 150;

        public signal void file_selected (GLib.File file);
        public signal void file_activated (GLib.File file);
        public signal void cursor_changed (GLib.File? file);
        public signal void first_match_found (GLib.File? file);
        /* There is, or is no longer, something to show */
        public signal void results_changed (bool any);

        public bool working { get; private set; default = false; }
        public bool is_active {
            get {
                return search_term != "";
            }
        }

        GLib.File current_root;
        string search_term = "";
        Gee.Queue<GLib.File> directory_queue;
        ulong waiting_handler;

        uint adding_timeout;
        bool allow_adding_results = false;

        Cancellable? current_operation = null;
        Cancellable? file_search_operation = null;

        int current_count;
        int deep_count;
        int max_results = MAX_RESULTS;
        int max_depth = MAX_DEPTH;

        bool local_search_finished = false;
        bool global_search_finished = false;

        private GLib.GenericArray<Match>[] found;
        private GLib.GenericArray<Match>[] waiting;
        private Gtk.ListBox list;
        private Gtk.ScrolledWindow scroll;

        construct {
            found = new GLib.GenericArray<Match>[Section.N_SECTIONS];
            waiting = new GLib.GenericArray<Match>[Section.N_SECTIONS];
            for (int i = 0; i < Section.N_SECTIONS; i++) {
                found[i] = new GLib.GenericArray<Match> ();
                waiting[i] = new GLib.GenericArray<Match> ();
            }

            list = new Gtk.ListBox () {
                selection_mode = Gtk.SelectionMode.BROWSE,
                can_focus = false
            };
            list.row_activated.connect (on_row_activated);
            list.row_selected.connect (on_row_selected);

            scroll = new Gtk.ScrolledWindow () {
                child = list,
                hscrollbar_policy = Gtk.PolicyType.NEVER,
                propagate_natural_height = true,
                hexpand = true
            };
            append (scroll);
        }

        public void cancel () {
            if (current_operation != null) {
                current_operation.cancel ();
            }

            if (adding_timeout != 0) {
                Source.remove (adding_timeout);
                adding_timeout = 0;
            }

            search_term = "";
            working = false;
        }

        public void reset () {
            cancel ();
            clear ();
            results_changed (false);
        }

        public void search (string term, GLib.File folder) {
            if (term.normalize ().casefold () != search_term) {
                search_term = term.normalize ().casefold ();
                max_results = MAX_RESULTS;
                max_depth = MAX_DEPTH;
            }

            if (current_operation != null) {
                current_operation.cancel ();
            }

            if (adding_timeout != 0) {
                Source.remove (adding_timeout);
                adding_timeout = 0;
                allow_adding_results = true;

                /* we need to catch the case when we were only waiting for the timeout
                 * to be finished and the actual search was already done. Otherwise the next
                 * condition will never be reached.
                 */

                if (global_search_finished && local_search_finished) {
                    working = false;
                }
            }

            if (working) {
                if (waiting_handler != 0) {
                    SignalHandler.disconnect (this, waiting_handler);
                }
                waiting_handler = notify["working"].connect (() => {
                    SignalHandler.disconnect (this, waiting_handler);
                    waiting_handler = 0;
                    if (search_term != "") {
                        search (search_term, folder);
                    }
                });

                return;
            }

            var include_hidden = Files.Preferences.get_default ().show_hidden_files;
            current_count = 0;
            deep_count = 0;
            directory_queue = new Gee.LinkedList<GLib.File> ();
            current_root = folder;

            current_operation = new Cancellable ();
            file_search_operation = new Cancellable ();

            current_operation.cancelled.connect (file_search_operation.cancel);

            clear ();

            // Do not search for blank term
            if (term == "") {
                results_changed (false);
                return;
            }

            working = true;
            directory_queue.add (folder);

            allow_adding_results = false;
            adding_timeout = Timeout.add (DELAY_ADDING_RESULTS, on_adding_timeout);

            local_search_finished = false;
            search_folders (folder, include_hidden);

            get_recent_results.begin (search_term);
            var bookmarks_matched = new Gee.LinkedList<Match> ();
            var begins_with = false;
            foreach (var bookmark in BookmarkList.get_instance ().list) {
                if (term_matches (search_term, bookmark.basename + bookmark.custom_name, out begins_with)) {
                    var category = begins_with ? Category.BOOKMARK_BEGINS : Category.BOOKMARK_CONTAINS;
                    bookmarks_matched.add (new Match.from_bookmark (bookmark, category));
                }
            }

            add_results (bookmarks_matched, Section.BOOKMARK);
        }

        /* Searches on a thread. A new search replaces the fields while an old thread may still be running, so it keeps
         * what it works with itself: what it read through them could be freed under it */
        private void search_folders (GLib.File folder, bool include_hidden) {
            var term = search_term;
            var cancel = file_search_operation;
            var queue = directory_queue;

            new Thread<void*> (null, () => {
                while (!cancel.is_cancelled () && queue.size > 0) {
                    visit (term, include_hidden, cancel, folder, queue);
                }

                if (cancel == file_search_operation) {
                    local_search_finished = true;
                    Idle.add (send_search_finished);
                }

                return null;
            });
        }

        private bool on_adding_timeout () {
            adding_timeout = 0;
            allow_adding_results = true;

            for (int i = 0; i < Section.N_SECTIONS; i++) {
                if (waiting[i].length > 0) {
                    var list_ = new Gee.LinkedList<Match> ();
                    for (uint n = 0; n < waiting[i].length; n++) {
                        list_.add (waiting[i][n]);
                    }

                    waiting[i].remove_range (0, waiting[i].length);
                    add_results (list_, (Section) i);
                }
            }

            send_search_finished ();
            return GLib.Source.REMOVE;
        }

        private static bool contains_file (GLib.GenericArray<Match> matches, GLib.File? file) {
            for (uint i = 0; i < matches.length; i++) {
                if (matches[i].file != null && file != null && matches[i].file.equal (file)) {
                    return true;
                }
            }

            return false;
        }

        private void add_results (Gee.List<Match> new_results, Section section) {
            if (current_operation.is_cancelled ()) {
                return;
            }

            if (!allow_adding_results) {
                foreach (var match in new_results) {
                    waiting[section].add (match);
                }

                return;
            }

            foreach (var match in new_results) {
                if (section == Section.RECENT) {
                    /* do not add global result if already in local results */
                    if (contains_file (found[Section.LOCAL], match.file) ||
                        contains_file (found[Section.DEEP], match.file)) {

                        continue;
                    }
                } else if (section != Section.BOOKMARK) {
                    for (int i = (int) found[Section.RECENT].length - 1; i >= 0; i--) {
                        var other = found[Section.RECENT][i].file;
                        if (other != null && match.file != null && other.equal (match.file)) {
                            found[Section.RECENT].remove_index (i);
                        }
                    }
                }

                found[section].insert ((int) sorted_position (found[section], match), match);
            }

            if (!working) {
                show_results ();
            }
        }

        private static uint sorted_position (GLib.GenericArray<Match> matches, Match match) {
            uint i = 0;
            while (i < matches.length && strcmp (matches[i].sortkey, match.sortkey) <= 0) {
                i++;
            }

            return i;
        }

        private void clear () {
            for (int i = 0; i < Section.N_SECTIONS; i++) {
                if (found[i].length > 0) {
                    found[i].remove_range (0, found[i].length);
                }

                if (waiting[i].length > 0) {
                    waiting[i].remove_range (0, waiting[i].length);
                }
            }

            Gtk.Widget? row;
            while ((row = list.get_first_child ()) != null) {
                list.remove (row);
            }
        }

        private void show_results () {
            Gtk.Widget? row;
            while ((row = list.get_first_child ()) != null) {
                list.remove (row);
            }

            string[] headers = { _("In This Folder"), _("Below This Folder"), _("Bookmarks"), _("Recently Used") };
            var any = false;
            for (int i = 0; i < Section.N_SECTIONS; i++) {
                if (found[i].length == 0) {
                    continue;
                }

                any = true;
                var header = new Gtk.Label (headers[i]) { xalign = 0, margin_start = 6 };
                header.add_css_class (Granite.CssClass.DIM);
                header.add_css_class ("search-header");
                list.append (new Gtk.ListBoxRow () { child = header, selectable = false, activatable = false });
                for (uint n = 0; n < found[i].length; n++) {
                    list.append (new ResultRow (found[i][n]));
                }
            }

            var toplevel = get_root () as Gtk.Window;
            if (toplevel != null) {
                scroll.max_content_height = int.max (100, toplevel.get_height () - 80);
            }

            results_changed (any);
        }

        private class ResultRow : Gtk.ListBoxRow {
            public Match match { get; construct; }

            public ResultRow (Match match) {
                Object (match: match);
            }

            construct {
                var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) { margin_start = 12, margin_end = 6 };
                box.height_request = 24;
                if (match.icon != null) {
                    box.append (new Gtk.Image.from_gicon (match.icon) { margin_end = 6 });
                }

                box.append (new Gtk.Label (match.name) {
                    use_markup = true,
                    ellipsize = Pango.EllipsizeMode.MIDDLE,
                    xalign = 0,
                    hexpand = true
                });
                var location = new Gtk.Label (match.path_string) {
                    ellipsize = Pango.EllipsizeMode.MIDDLE,
                    margin_start = 6
                };
                location.add_css_class (Granite.CssClass.DIM);
                box.append (location);
                child = box;
            }
        }

        private unowned ResultRow? selected () {
            return list.get_selected_row () as ResultRow;
        }

        private void on_row_selected (Gtk.ListBoxRow? row) {
            var result = row as ResultRow;
            if (result != null) {
                cursor_changed (result.match.file);
            }
        }

        private void on_row_activated (Gtk.ListBoxRow row) {
            var result = row as ResultRow;
            if (result != null) {
                accept (result.match, false);
            }
        }

        /* The next or previous match, around the ends */
        public void move (int delta) {
            var rows = new GLib.GenericArray<ResultRow> ();
            for (var child = list.get_first_child (); child != null; child = child.get_next_sibling ()) {
                var row = child as ResultRow;
                if (row != null) {
                    rows.add (row);
                }
            }

            if (rows.length == 0) {
                return;
            }

            int index = -1;
            for (int i = 0; i < rows.length; i++) {
                if (rows[i] == selected ()) {
                    index = i;
                }
            }

            if (index < 0) {
                index = delta > 0 ? 0 : (int) rows.length - 1;
            } else {
                index = (index + delta + (int) rows.length) % (int) rows.length;
            }

            list.select_row (rows[index]);
            Graphene.Rect bounds;
            if (rows[index].compute_bounds (list, out bounds)) {
                scroll.vadjustment.clamp_page (bounds.origin.y, bounds.origin.y + bounds.size.height);
            }
        }

        /* Takes the selected match. Returns false if there is none */
        public bool accept_selected (bool activate) {
            unowned var row = selected ();
            if (row == null) {
                return false;
            }

            accept (row.match, activate);
            return true;
        }

        private void accept (Match match, bool activate) {
            var file = match.file;
            if (file == null) { // The "More Results" entry
                max_results += MAX_RESULTS;
                max_depth += 1;
                search (search_term, current_root);
                return;
            }

            cancel ();

            if (activate) {
                file_activated (file);
            } else {
                file_selected (file);
            }
        }

        bool send_search_finished () {
            if (!local_search_finished || !global_search_finished || !allow_adding_results) {
                return false;
            }

            working = false;

            if (current_operation.is_cancelled ()) {
                return false;
            }

            show_results ();
            /* The first match, which is in the current folder if there is one there */
            for (var child = list.get_first_child (); child != null; child = child.get_next_sibling ()) {
                var row = child as ResultRow;
                if (row != null) {
                    list.select_row (row);
                    first_match_found (row.match.file);
                    return false;
                }
            }

            first_match_found (null);
            return false;
        }

        const string ATTRIBUTES = FileAttribute.STANDARD_NAME + "," +
                                  FileAttribute.STANDARD_DISPLAY_NAME + "," +
                                  FileAttribute.STANDARD_CONTENT_TYPE + "," +
                                  FileAttribute.STANDARD_IS_HIDDEN + "," +
                                  FileAttribute.STANDARD_TYPE + "," +
                                  FileAttribute.STANDARD_ICON;

        void visit (string term, bool include_hidden, Cancellable cancel, GLib.File root_folder,
                    Gee.Queue<GLib.File> queue) {
            var folder = queue.poll ();

            if (folder == null) {
                return;
            }

            bool in_root = folder.equal (root_folder);
            var category_count = in_root ? current_count : deep_count;

            var depth = 0;

            GLib.File f = folder;
            var path_string = "";

            while (f != null && !f.equal (current_root)) {
                path_string = f.get_basename () + (path_string == "" ? "" : Path.DIR_SEPARATOR_S + path_string);
                f = f.get_parent ();
                depth++;
            }

            if (depth > max_depth) {
                return;
            }

            FileEnumerator enumerator;
            try {
                enumerator = folder.enumerate_children (ATTRIBUTES, 0, cancel);
            } catch (Error e) {
                return;
            }

            var new_results = new Gee.LinkedList<Match> ();

            FileInfo info = null;
            Category cat;

            try {
                while (!cancel.is_cancelled () &&
                       (info = enumerator.next_file (null)) != null &&
                       category_count < max_results) {

                    if (info.get_attribute_boolean (GLib.FileAttribute.STANDARD_IS_HIDDEN) && !include_hidden) {
                        continue;
                    }

                    if (info.get_file_type () == FileType.DIRECTORY) {
                        queue.add (folder.resolve_relative_path (info.get_name ()));
                    }

                    bool begins_with;
                    if (term_matches (term, info.get_display_name (), out begins_with)) {
                        if (in_root) {
                            cat = begins_with ? Category.CURRENT_BEGINS : Category.CURRENT_CONTAINS;
                        } else {
                            cat = begins_with ? Category.DEEP_BEGINS : Category.DEEP_CONTAINS;
                        }
                        new_results.add (new Match (info, path_string, folder, cat));
                        category_count++;
                     }
                }
            } catch (Error e) {warning ("Error enumerating in visit");}

            if (new_results.size < 1) {
                cat = in_root ? Category.CURRENT_ELLIPSIS : Category.DEEP_ELLIPSIS;
                new_results.add (new Match.ellipsis (cat));
                return;
            } else if (!cancel.is_cancelled ()) {
                if (in_root) {
                    current_count = category_count;
                } else {
                    deep_count = category_count;
                }

                /* use a closure here to get vala to pass the userdata that we actually want */
                Idle.add (() => {
                    if (cancel == file_search_operation) {
                        add_results (new_results, in_root ? Section.LOCAL : Section.DEEP);
                    }

                    return GLib.Source.REMOVE;
                });

                if (category_count >= max_results) {
                    cat = in_root ? Category.CURRENT_ELLIPSIS : Category.DEEP_ELLIPSIS;
                    new_results.add (new Match.ellipsis (cat));
                    return;
                }

                if (current_count >= max_results && deep_count >= max_results) {
                    cancel.cancel ();
                }
            }
        }

        async void get_recent_results (string term) {
            global_search_finished = false;

            HashTable<string, Variant>[] results;
            try {
                var log = yield Files.ActivityLog.connect_service ();
                results = yield log.search (term, "folder", max_results * 3, current_operation);
            } catch (Error e) {
                if (!(e is IOError.CANCELLED)) {
                    debug ("No past folders for '%s': %s", term, e.message);
                }

                global_search_finished = true;
                Idle.add (send_search_finished);
                return;
            }

            var matches = new Gee.LinkedList<Match> ();
            var home = GLib.File.new_for_path (Environment.get_home_dir ());
            Category cat;
            var i = 0;

            foreach (unowned var result in results) {
                if (current_operation.is_cancelled () || global_search_finished) {
                    break;
                }

                if (i == max_results) {
                    matches.add (new Match.ellipsis (Category.RECENT_ELLIPSIS));
                    global_search_finished = true;
                    break;
                }

                try {
                    var file = GLib.File.new_for_uri (result["url"].get_string ());
                    /* The search finds the term anywhere in the address. We are only interested
                     * when the search term is in the basename */
                    while (file != null && !file.get_basename ().normalize ().casefold ().contains (term)) {
                        file = file.get_parent ();
                    }

                    if (file != null) {
                        var path_string = "";
                        var parent = file;
                        while ((parent = parent.get_parent ()) != null) {
                            if (parent.equal (current_root)) {
                                break;
                            }

                            if (parent.equal (home)) {
                                path_string = "~/" + path_string;
                                break;
                            }

                            if (path_string == "") {
                                path_string = parent.get_basename ();
                            } else {
                                path_string = Path.build_path (Path.DIR_SEPARATOR_S, parent.get_basename (),
                                                               path_string);
                            }
                        }

                        /* Eliminate duplicate matches */
                        bool found = false;
                        foreach (Match m in matches) {
                            if (m.path_string == path_string) {
                                found = true;
                                break;
                            }
                        }

                        if (!found) {
                            var info = yield file.query_info_async (ATTRIBUTES, 0, Priority.DEFAULT,
                                                                    current_operation);
                            var name = info.get_display_name ();
                            cat = name.has_prefix (term) ? Category.RECENT_BEGINS : Category.RECENT_CONTAINS;
                            matches.add (new Match (info, path_string, file.get_parent (), cat));
                            i++;
                       }
                    }
                } catch (Error e) {}
            }

            if (!current_operation.is_cancelled ()) {
                add_results (matches, Section.RECENT);
            }

            global_search_finished = true;
            Idle.add (send_search_finished);
        }

        bool term_matches (string term, string name, out bool begins_with ) {
            /* term is assumed to be down */
            var n = name.normalize ().casefold ();
            begins_with = n.has_prefix (term);
            return n.contains (term);
        }

    }
}
