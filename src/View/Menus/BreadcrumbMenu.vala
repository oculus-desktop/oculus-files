/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2015-2020 elementary LLC <https://elementary.io>
 *                         2026 Oculus Desktop
 */

/* The context menu of a folder in the path bar: ways to open it, and the folders beside it */
public class Files.BreadcrumbMenu : GLib.Object {
    public signal void path_chosen (string path, Files.OpenFlag flag);

    private unowned Gtk.Widget parent;
    private string path;
    private double x;
    private double y;
    private Gtk.PopoverMenu? popover = null;
    private Files.Directory? directory = null;
    private ulong loaded_handler = 0;
    private GLib.List<GLib.AppInfo> apps;

    /* At a point of parent */
    public BreadcrumbMenu (Gtk.Widget parent, string path, double x, double y) {
        this.parent = parent;
        this.path = path;
        this.x = x;
        this.y = y;
    }

    public void popup () {
        var parent_path = Files.FileUtils.get_parent_path_from_path (path);
        var root = Files.FileUtils.get_file_for_path (parent_path);
        if (root == null) {
            warning ("Root directory null for %s", path);
            show (null);
            return;
        }

        /* Not shown until the folders have been listed */
        directory = Files.Directory.from_gfile (root);
        loaded_handler = directory.done_loading.connect (on_done_loading);
        directory.init ();
    }

    private void on_done_loading () {
        var loaded = directory;
        loaded.disconnect (loaded_handler);
        /* Release the directory as soon as possible */
        directory = null;
        show (loaded);
    }

    private void show (Files.Directory? siblings) {
        var menu = new Files.MenuBuilder ();
        menu.add (_("Open in New Tab"), "crumb.open-tab");
        menu.add (_("Open in New Window"), "crumb.open-window");
        menu.separator ();

        var open_with = new GLib.Menu ();
        var app_section = new GLib.Menu ();
        var root = Files.File.get_by_uri (path);
        apps = Files.MimeActions.get_applications_for_folder (root);
        uint index = 0;
        foreach (unowned AppInfo app_info in apps) {
            if (app_info != null && app_info.get_executable () != Environment.get_application_name ()) {
                var item = Files.MenuBuilder.item (app_info.get_name (), "crumb.open-with");
                item.set_action_and_target_value ("crumb.open-with", new Variant.uint32 (index));
                var icon = app_info.get_icon ();
                if (icon != null) {
                    item.set_icon (icon);
                }

                app_section.append_item (item);
            }

            index++;
        }

        var other = new GLib.Menu ();
        other.append (_("Open in Other Application…"), "crumb.open-other");
        if (app_section.get_n_items () > 0) {
            open_with.append_section (null, app_section);
            open_with.append_section (null, other);
            menu.append (new GLib.MenuItem.submenu (_("Open with"), open_with));
        } else {
            menu.append (Files.MenuBuilder.item (_("Open in Other Application…"), "crumb.open-other"));
        }

        if (siblings != null && siblings.can_load) {
            unowned List<unowned Files.File>? folders = siblings.get_sorted_dirs ();
            if (folders != null) {
                menu.separator ();
                foreach (unowned Files.File folder in folders) {
                    var item = Files.MenuBuilder.item (folder.get_display_name (), "crumb.go");
                    item.set_action_and_target_value ("crumb.go", new Variant.string (folder.uri));
                    menu.append (item);
                }
            }
        }

        var actions = new SimpleActionGroup ();
        add (actions, "open-tab", null).activate.connect (on_open_tab);
        add (actions, "open-window", null).activate.connect (on_open_window);
        add (actions, "open-other", null).activate.connect (on_open_other);
        add (actions, "open-with", VariantType.UINT32).activate.connect (on_open_with);
        add (actions, "go", VariantType.STRING).activate.connect (on_go);

        popover = Files.MenuBuilder.popover (menu.finish ());
        popover.insert_action_group ("crumb", actions);
        popover.closed.connect (on_closed);
        Files.MenuBuilder.popup_at (popover, parent, x, y);
    }

    private static SimpleAction add (SimpleActionGroup group, string name, VariantType? type) {
        var action = new SimpleAction (name, type);
        group.add_action (action);
        return action;
    }

    private void on_open_tab () {
        path_chosen (path, Files.OpenFlag.NEW_TAB);
    }

    private void on_open_window () {
        path_chosen (path, Files.OpenFlag.NEW_WINDOW);
    }

    private void on_go (Variant? param) {
        path_chosen (param.get_string (), Files.OpenFlag.DEFAULT);
    }

    private void open_with (GLib.AppInfo? app) {
        var location = GLib.File.new_for_uri (Files.FileUtils.escape_uri (path));
        Files.MimeActions.open_glib_file_request.begin (location, parent, app);
    }

    private void on_open_other () {
        open_with (null);
    }

    private void on_open_with (Variant? param) {
        open_with (apps.nth_data (param.get_uint32 ()));
    }

    private void on_closed () {
        Idle.add (dispose_popover);
    }

    private bool dispose_popover () {
        close ();
        return Source.REMOVE;
    }

    public void close () {
        if (directory != null) {
            directory.disconnect (loaded_handler);
            directory = null;
        }

        if (popover != null) {
            popover.closed.disconnect (on_closed);
            popover.unparent ();
            popover = null;
        }
    }
}
