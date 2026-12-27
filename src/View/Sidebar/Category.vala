/* BookmarkListBox.vala
 *
 * Copyright 2020 elementary, Inc. <https://elementary.io>
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston,
 * MA 02110-1301, USA.
 *
 * Authors : Jeremy Wootten <jeremywootten@gmail.com>
 */

/* A heading of the sidebar and the places under it */
public abstract class Sidebar.Category : Marble.SourceList.ExpandableItem, Marble.SourceListSortable {
    /* Null once the sidebar is gone */
    public unowned SidebarWindow? sidebar;

    protected Category (SidebarWindow sidebar, string name, string tooltip) {
        base (name);
        this.sidebar = sidebar;
        this.tooltip = tooltip;
    }

    public abstract void refresh (); // Clear and recreate all items

    public virtual bool allow_dnd_sorting () {
        return false;
    }

    public int compare (Marble.SourceList.Item a, Marble.SourceList.Item b) {
        var first = (BookmarkItem) a;
        var second = (BookmarkItem) b;
        if (first.rank != second.rank) {
            return first.rank - second.rank;
        }

        return strcmp (first.sort_key, second.sort_key);
    }

    public BookmarkItem[] items () {
        BookmarkItem[] result = {};
        foreach (var child in children) {
            result += (BookmarkItem) child;
        }

        return result;
    }

    public BookmarkItem? find_uri (string uri) {
        foreach (var item in items ()) {
            if (item.uri == uri) {
                return item;
            }
        }

        return null;
    }

    protected void remove_all () {
        sidebar.forget_items ();
        clear ();
    }
}

public class Sidebar.BookmarkCategory : Sidebar.Category {
    /* Places above and below the bookmarks, which cannot be moved */
    private const int RANK_HOME = -2;
    private const int RANK_RECENT = -1;
    private const int RANK_TRASH = 1;

    private Files.BookmarkList bookmark_list;
    private BookmarkItem? trash_item;

    public BookmarkCategory (SidebarWindow sidebar) {
        base (sidebar, _("Bookmarks"), _("Common places plus saved folders and files"));

        unowned var trash_monitor = Files.TrashMonitor.get_default ();
        trash_monitor.notify["is-empty"].connect (on_trash_changed);

        bookmark_list = Files.BookmarkList.get_instance ();
        bookmark_list.loaded.connect (on_bookmarks_changed);
        bookmark_list.contents_changed.connect (on_bookmarks_changed);

        user_moved_item.connect (on_moved);
    }

    public override bool allow_dnd_sorting () {
        return true;
    }

    private void on_trash_changed () {
        if (trash_item != null) {
            trash_item.icon = Files.TrashMonitor.get_default ().get_icon ();
        }
    }

    private void on_bookmarks_changed () {
        if (sidebar != null) {
            refresh ();
            sidebar.select_current ();
        }
    }

    private BookmarkItem? add_bookmark (string label, string uri, Icon gicon) {
        if (find_uri (uri) != null) { //Should duplicate uris be allowed? Or duplicate labels forbidden?
            return null;
        }

        var item = new BookmarkItem (this, label, uri, gicon);
        add (item);
        return item;
    }

    private void add_builtin (BookmarkItem item, int rank, string accel, string description) {
        item.rank = rank;
        item.pinned = true;
        item.draggable = false;
        item.permanent = true;
        item.editable = false;
        item.tooltip = Granite.markup_accel_tooltip ({ accel }, description);
    }

    public override void refresh () {
        trash_item = null;
        remove_all ();

        var home_uri = "";
        try {
            home_uri = GLib.Filename.to_uri (PF.UserUtils.get_real_user_home (), null);
        }
        catch (ConvertError e) {}

        if (home_uri != "") {
            var home = add_bookmark (_("Home"), home_uri, new ThemedIcon (Files.ICON_HOME));
            add_builtin (home, RANK_HOME, "<Alt>Home", _("View the home folder"));
        }

        if (Files.FileUtils.protocol_is_supported ("recent")) {
            var recent = add_bookmark (
                _(Files.PROTOCOL_NAME_RECENT), Files.RECENT_URI, new ThemedIcon (Files.ICON_RECENT)
            );
            add_builtin (recent, RANK_RECENT, "<Alt>R", _("View the list of recently used files"));
            recent.insert_after = true;
        }

        foreach (unowned Files.Bookmark bm in bookmark_list.list) {
            var item = add_bookmark (bm.custom_name, bm.uri, bm.get_icon ());
            if (item != null) {
                item.insert_after = true;
            }
        }

        if (!Files.is_admin ()) {
            trash_item = add_bookmark (_("Trash"), Files.TRASH_URI, Files.TrashMonitor.get_default ().get_icon ());
            if (trash_item != null) {
                add_builtin (trash_item, RANK_TRASH, "<Alt>T", _("Open the Trash"));
            }
        }
    }

    /* A bookmark for uri as this category's child number position */
    public void add_favorite (string uri, int position) {
        if (find_uri (uri) != null) {
            return;
        }

        int pinned = 0; // Assume pinned items only at start and end of list
        foreach (var item in items ()) {
            if (!item.pinned) {
                break;
            }

            pinned++;
        }

        position = int.max (position, pinned);

        var bm = bookmark_list.insert_uri (uri, position - pinned); //Assume non_builtin items are not pinned
        var added = add_bookmark (bm.custom_name, bm.uri, bm.get_icon ());
        if (added != null) {
            added.insert_after = true;
            move_child (added, position);
        }
    }

    public void remove_bookmark (BookmarkItem item) {
        if (!item.permanent && contains (item)) {
            var uri = item.uri;
            sidebar.forget_items ();
            remove (item);
            bookmark_list.delete_items_with_uri (uri); //Assumes no duplicates
        }
    }

    public void rename_bookmark (string uri, string new_name) {
        bookmark_list.rename_item_with_uri (uri, new_name);
    }

    private int stored_index (string uri) {
        int index = 0;
        foreach (unowned Files.Bookmark bm in bookmark_list.list) {
            if (bm.uri == uri) {
                return index;
            }

            index++;
        }

        return -1;
    }

    /* A dragged item is already in its new place here: save it next to the same neighbour */
    private void on_moved (Marble.SourceList.Item moved) {
        var item = (BookmarkItem) moved;
        var all = items ();
        int position = index_of_child (item);
        int from = stored_index (item.uri);
        if (from < 0) {
            return;
        }

        int to = -1;
        if (position + 1 < all.length && !all[position + 1].pinned) {
            int next = stored_index (all[position + 1].uri);
            to = next > from ? next - 1 : next;
        } else if (position > 0 && !all[position - 1].pinned) {
            int previous = stored_index (all[position - 1].uri);
            to = previous < from ? previous + 1 : previous;
        }

        if (to >= 0 && to != from) {
            bookmark_list.move_item_uri (item.uri, to - from);
        }
    }
}
