/*
 * SPDX-License-Identifier: GPL-2.0+
 * SPDX-FileCopyrightText: 2020-2023 elementary, Inc. (https://elementary.io)
 *
 * Authors : Jeremy Wootten <jeremywootten@gmail.com>
 */


public class Sidebar.SidebarWindow : Gtk.Box, Files.SidebarInterface {
    private Marble.SourceList source_list;
    private BookmarkCategory bookmarks;
    private DeviceCategory devices;
    private NetworkCategory network;

    private string selected_uri = "";
    private uint sync_timeout_id = 0;
    private uint reload_timeout_id = 0;
    private uint rename_id = 0;
    private unowned BookmarkItem? renaming = null;
    private Gdk.ModifierType click_state = 0;

    construct {
        orientation = Gtk.Orientation.VERTICAL;
        width_request = Files.app_settings.get_int ("minimum-sidebar-width");
        add_css_class ("sidebar");

        source_list = new Marble.SourceList () {
            hexpand = true,
            vexpand = true,
            places_style = true,
            drag_and_drop = true,
            /* Leaving a name being typed cancels it, and showing where one is does not open its section */
            commit_on_focus_leave = false,
            expand_on_select = false,
            /* A menu can be used on one place while another stays open */
            select_on_secondary_click = false,
            activate_on_single_click = true
        };
        source_list.files_hover.connect (on_files_hover);
        source_list.files_dropped.connect (on_files_dropped);
        source_list.files_inserted.connect (on_files_inserted);
        append (source_list);

        /* The modifiers held when a row is opened */
        var click = new Gtk.GestureClick () {
            button = 0,
            propagation_phase = Gtk.PropagationPhase.CAPTURE
        };
        click.pressed.connect (on_pressed);
        source_list.add_controller (click);

        var keys = new Gtk.EventControllerKey () {
            propagation_phase = Gtk.PropagationPhase.CAPTURE
        };
        keys.key_pressed.connect (on_key_pressed);
        source_list.add_controller (keys);

        bookmarks = new BookmarkCategory (this);
        devices = new DeviceCategory (this);
        network = new NetworkCategory (this);

        add_category (bookmarks, "sidebar-cat-personal-expander");
        add_category (devices, "sidebar-cat-devices-expander");
        add_category (network, "sidebar-cat-network-expander");

        /* For now hide the action when admin. This might need revisiting if other actions are added */
        if (!Files.is_admin ()) {
            var button = source_list.add_footer_action (_("Connect Server…"), "network-server-symbolic");
            button.action_target = new Variant.string ("SERVER");
            button.action_name = "win.go-to";
            button.tooltip_markup = Granite.markup_accel_tooltip (
                ((Gtk.Application) GLib.Application.get_default ()).get_accels_for_action ("win.go-to::SERVER")
            );
        }

        plugins.sidebar_loaded (this);

        reload ();
    }

    public override void dispose () {
        if (sync_timeout_id > 0) {
            Source.remove (sync_timeout_id);
            sync_timeout_id = 0;
        }

        if (reload_timeout_id > 0) {
            Source.remove (reload_timeout_id);
            reload_timeout_id = 0;
        }

        if (rename_id > 0) {
            Source.remove (rename_id);
            rename_id = 0;
        }

        /* Items and their category hold each other until removed */
        foreach (var category in new Category[] { bookmarks, devices, network }) {
            if (category.parent != null) {
                category.clear ();
                category.sidebar = null;
                source_list.root.remove (category);
            }
        }

        base.dispose ();
    }

    private void add_category (Category category, string expanded_key) {
        source_list.root.add (category);
        Files.app_settings.bind (expanded_key, category, "expanded", DEFAULT);
        /* After the list's own handler, so the rows exist when selecting one */
        category.toggled.connect (select_current);
    }

    private void on_pressed (Gtk.GestureClick gesture, int n_press, double x, double y) {
        click_state = gesture.get_current_event_state ();
    }

    private bool on_key_pressed (uint keyval, uint keycode, Gdk.ModifierType state) {
        click_state = 0;
        return false;
    }

    /* How the row just clicked or activated is to be opened: Ctrl (Shift may be held too) asks for a new tab */
    public Files.OpenFlag activation_flag () {
        var mods = click_state & Gtk.accelerator_get_default_mod_mask () & ~Gdk.ModifierType.SHIFT_MASK;
        return mods == Gdk.ModifierType.CONTROL_MASK ? Files.OpenFlag.NEW_TAB : Files.OpenFlag.DEFAULT;
    }

    public void start_rename (BookmarkItem item) {
        renaming = item;
        if (rename_id == 0) {
            /* Once the context menu has closed and given the focus back */
            rename_id = Idle.add (rename_later);
        }
    }

    private bool rename_later () {
        rename_id = 0;
        if (renaming != null && source_list.has_item (renaming)) {
            source_list.start_editing_item (renaming);
        }

        return Source.REMOVE;
    }

    /* Called by a category before it lets go of its items */
    public void forget_items () {
        renaming = null;
    }

    /* What dropping files here would do; 0 refuses */
    private Gdk.DragAction on_files_hover (Marble.SourceList.Item item, int index, File[] files,
                                           Gdk.DragAction offered, double x, double y, Gdk.ModifierType state) {
        if (index >= 0) {
            if (item != bookmarks) {
                return 0;
            }

            if (files.length <= 1) {
                /* A bookmark is effectively a link, and one place is bookmarked only once */
                if (files.length == 1 && bookmarks.find_uri (files[0].get_uri ()) != null) {
                    return 0;
                }

                return Gdk.DragAction.LINK in offered ? Gdk.DragAction.LINK : Gdk.DragAction.COPY;
            }

            /* Several files go onto the place above */
            if (index == 0) {
                return 0;
            }

            item = bookmarks.items ()[index - 1];
        }

        var place = item as BookmarkItem;
        if (place == null) {
            return 0;
        }

        Gdk.DragAction valid;
        return place.drop_action (files, offered, state, out valid);
    }

    private void on_files_dropped (Marble.SourceList.Item item, File[] files, Gdk.DragAction actions,
                                   double x, double y, Gdk.ModifierType state) {
        var place = item as BookmarkItem;
        if (place != null) {
            place.drop_files.begin (files, actions, state, x, y);
        }
    }

    private void on_files_inserted (Marble.SourceList.ExpandableItem parent, int index, File[] files,
                                    Gdk.DragAction actions, double x, double y, Gdk.ModifierType state) {
        if (parent != bookmarks) {
            return;
        }

        if (files.length == 1) { // Only create one new bookmark at a time
            bookmarks.add_favorite (files[0].get_uri (), index);
        } else {
            var above = bookmarks.items ()[index - 1];
            above.drop_files.begin (files, actions, state, x, y);
        }
    }

    /* SidebarInterface */
    public uint32 add_network_plugin_item (Files.SidebarPluginItem plugin_item) {
        return network.add_plugin_item (plugin_item);
    }

    public bool update_plugin_item (Files.SidebarPluginItem item, uint32 item_id) {
        var place = network.find_id (item_id);
        if (place == null) {
            return false;
        }

        place.update_plugin_data (item);

        return true;
    }

    public void sync_uri (string location) {
        if (sync_timeout_id > 0) {
            Source.remove (sync_timeout_id);
        }

        selected_uri = location;
        sync_timeout_id = Timeout.add (100, sync_later);
    }

    private bool sync_later () {
        sync_timeout_id = 0;
        select_current ();
        return Source.REMOVE;
    }

    /* Selects the place showing the current uri */
    public void select_current () {
        BookmarkItem? found = null;
        if (selected_uri != "") {
            foreach (var category in new Category[] { bookmarks, devices, network }) {
                found = category.find_uri (selected_uri);
                if (found != null) {
                    break;
                }
            }
        }

        source_list.selected = found;
    }

    /* Throttle rate of destroying and re-adding items */
    public void reload () {
        if (reload_timeout_id > 0) {
            return;
        }

        reload_timeout_id = Timeout.add (300, reload_later);
    }

    private bool reload_later () {
        reload_timeout_id = 0;
        bookmarks.refresh ();
        devices.refresh ();
        network.refresh ();

        plugins.update_sidebar (this);
        sync_uri (selected_uri);
        return Source.REMOVE;
    }

    public void on_free_space_change () {
        /* We cannot be sure which devices will experience a freespace change so refresh all */
        devices.refresh_info ();
    }

    public void focus_sidebar () {
        source_list.grab_focus ();
    }
}
