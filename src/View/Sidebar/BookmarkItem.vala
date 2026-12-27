/* BookmarkRow.vala
 *
 * Copyright 2020 elementary LLC. <https://elementary.io>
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
 * Authors: Jeremy Wootten <jeremywootten@gmail.com>
 */

/* A place in the sidebar */
public class Sidebar.BookmarkItem : Marble.SourceList.Item {
    private static uint32 last_id = 0;

    /* Valid while this item has a parent */
    public unowned Category category;
    public uint32 id { get; private set; }
    public string uri { get; set; }
    public string custom_name { get; set; default = ""; }
    public bool pinned { get; set; } // Cannot be dragged or renamed
    public bool permanent { get; set; } // Cannot be removed
    public int rank = 0;
    public string sort_key = "";

    public MenuModel? menu_model;
    public ActionGroup? action_group;
    public string? action_group_namespace;

    protected Files.File? target_file = null;
    private SimpleActionGroup bookmark_actions = new SimpleActionGroup ();
    private SimpleAction empty_all_trash_action;

    public BookmarkItem (Category category, string custom_name, string uri, Icon? gicon) {
        base ("");
        this.category = category;
        this.custom_name = custom_name;
        this.uri = uri;
        icon = gicon;
        id = ++last_id;
        editable = true;
        drop_target = true;

        if (uri != "") {
            set_target (Files.File.get_by_uri (uri));
        }

        //Set a fallback tooltip to stop category tooltip appearing inappropriately
        tooltip = Markup.escape_text (Files.FileUtils.sanitize_path (uri, null, false));
        update_name ();

        /* Connected to methods, which take no reference on this item */
        new_action (bookmark_actions, "open").activate.connect (on_open);
        new_action (bookmark_actions, "open-tab").activate.connect (on_open_tab);
        new_action (bookmark_actions, "open-window").activate.connect (on_open_window);
        new_action (bookmark_actions, "rename").activate.connect (on_rename);
        new_action (bookmark_actions, "remove").activate.connect (on_remove);
        empty_all_trash_action = new_action (bookmark_actions, "empty-all-trash");
        empty_all_trash_action.activate.connect (on_empty_all_trash);
    }

    protected static SimpleAction new_action (SimpleActionGroup group, string name) {
        var action = new SimpleAction (name, null);
        group.add_action (action);
        return action;
    }

    protected void set_target (Files.File? file) {
        target_file = file;
        drop_target = file != null;
        if (file != null) {
            file.ensure_query_info ();
        }
    }

    protected void update_name () {
        if (custom_name.strip () != "" || target_file == null) {
            name = custom_name;
        } else {
            name = target_file.get_display_name ();
        }
    }

    public virtual void update_plugin_data (Files.SidebarPluginItem item) {
        custom_name = item.name;
        uri = item.uri ?? "";
        icon = item.icon;
        menu_model = item.menu_model;
        action_group = item.action_group;
        action_group_namespace = item.action_group_namespace;
        update_name ();
    }

    public virtual void open (Files.OpenFlag flag) {
        if (category.sidebar != null) {
            category.sidebar.path_change_request (uri, flag);
        }
    }

    public override void activated () {
        if (parent != null && category.sidebar != null) {
            open (category.sidebar.activation_flag ());
        }
    }

    public override void middle_clicked () {
        open (Files.OpenFlag.NEW_TAB);
    }

    public override void edited (string new_name) {
        if (custom_name != new_name) {
            custom_name = new_name;
            update_name ();
            var bookmarks = category as BookmarkCategory;
            if (bookmarks != null) {
                bookmarks.rename_bookmark (uri, new_name);
            }
        }
    }

    public override GLib.Menu? get_context_menu () {
        var open_section = new GLib.Menu ();
        open_section.append (_("Open in New _Tab"), "bookmark.open-tab");
        open_section.append (_("Open in New _Window"), "bookmark.open-window");

        var menu = new GLib.Menu ();
        menu.append (_("Open"), "bookmark.open");
        menu.append_section (null, open_section);

        add_extra_menu_items (menu);

        insert_actions ();
        if (menu_model != null) {
            category.sidebar.insert_action_group (action_group_namespace, action_group);
            menu.append_section (null, menu_model);
        }

        return menu;
    }

    /* The menu is the sidebar's child, so that is where it looks for its actions */
    protected virtual void insert_actions () {
        category.sidebar.insert_action_group ("bookmark", bookmark_actions);
    }

    protected virtual void add_extra_menu_items (GLib.Menu menu) {
        /* Places under "Bookmarks" can be removed or renamed */
        var menu_section = new GLib.Menu ();
        if (!permanent) {
            menu_section.append (_("Remove"), "bookmark.remove");
        }

        if (!pinned) {
            var rename = new GLib.MenuItem (_("Rename"), "bookmark.rename");
            rename.set_attribute ("accel", "s", "F2");
            menu_section.append_item (rename);
        }

        menu.append_section (null, menu_section);

        if (Uri.parse_scheme (uri) == "trash") {
            var volume_monitor = VolumeMonitor.@get ();
            int mounts_with_trash = 0;
            foreach (Mount mount in volume_monitor.get_mounts ()) {
                if (Files.FileOperations.mount_has_trash (mount)) {
                    mounts_with_trash++;
                }
            }

            var text = mounts_with_trash > 0 ? _("Permanently Delete All Trash") : _("Permanently Delete Trash");

            var trash_section = new GLib.Menu ();
            // FIXME: any way to make destructive?
            trash_section.append (text, "bookmark.empty-all-trash");

            menu.append_section (null, trash_section);

            empty_all_trash_action.set_enabled (!Files.TrashMonitor.get_default ().is_empty);
        }
    }

    private void on_open () {
        open (Files.OpenFlag.DEFAULT);
    }

    private void on_open_tab () {
        open (Files.OpenFlag.NEW_TAB);
    }

    private void on_open_window () {
        open (Files.OpenFlag.NEW_WINDOW);
    }

    private void on_rename () {
        if (parent != null && editable) {
            category.sidebar.start_rename (this);
        }
    }

    private void on_remove () {
        var bookmarks = parent as BookmarkCategory;
        if (bookmarks != null) {
            bookmarks.remove_bookmark (this);
        }
    }

    private void on_empty_all_trash () {
        if (parent != null) {
            var window = (Gtk.Window) category.sidebar.get_root ();
            new Files.FileOperations.EmptyTrashJob (window).empty_trash.begin ();
        }
    }

    /* What dropping these files on this place would do, with the keys held. valid is all it could do */
    public Gdk.DragAction drop_action (File[] files, Gdk.DragAction offered, Gdk.ModifierType state,
                                       out Gdk.DragAction valid) {
        valid = 0;
        if (parent == null || target_file == null) {
            return 0;
        }

        Gdk.DragAction held = 0;
        var control = (state & Gdk.ModifierType.CONTROL_MASK) != 0;
        var shift = (state & Gdk.ModifierType.SHIFT_MASK) != 0;
        if (control && shift) {
            held = Gdk.DragAction.LINK;
        } else if (control) {
            held = Gdk.DragAction.COPY;
        } else if (shift) {
            held = Gdk.DragAction.MOVE;
        } else if ((state & Gdk.ModifierType.ALT_MASK) != 0) {
            held = Gdk.DragAction.ASK;
        }

        /* The files are not known until the drag source has sent them */
        if (files.length == 0) {
            return held != 0 && held in offered ? held : Gdk.DragAction.COPY;
        }

        Gdk.DragAction action;
        valid = Files.DndHandler.file_accepts_drop (
            target_file, as_list (files), held != 0 ? held : Gdk.DragAction.COPY, offered, out action
        );
        /* What the user holds a key for is not turned into something else */
        if ((valid & held) != 0) {
            action = held;
        }

        return action;
    }

    private static GLib.List<GLib.File> as_list (File[] files) {
        var list = new GLib.List<GLib.File> ();
        foreach (unowned var file in files) {
            list.append (file);
        }

        return list;
    }

    public async void drop_files (File[] files, Gdk.DragAction offered, Gdk.ModifierType state, double x, double y) {
        if (files.length == 0) {
            return;
        }

        Gdk.DragAction valid;
        var action = drop_action (files, offered, state, out valid);
        if (action == 0) {
            return;
        }

        var sidebar = category.sidebar;
        var handler = new Files.DndHandler ();
        yield handler.handle_file_drag_actions (
            sidebar, target_file, as_list (files), action == Gdk.DragAction.ASK ? valid : action, action, x, y
        );
    }
}
