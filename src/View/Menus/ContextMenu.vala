/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2015-2020 elementary LLC <https://elementary.io>
 *                         2026 Oculus Desktop
 *
 * Authors : Jeremy Wootten <jeremywootten@gmail.com>
 */

/**
 * The context menu of a folder view, for its selection or for the folder itself. The view's actions are in the
 * "selection", "background" and "common" groups, which the popover finds through the view.
 */
public class Files.ContextMenu : GLib.Object {
    private const int MAX_TEMPLATES = 2048;

    private unowned Files.AbstractDirectoryView view;
    private Gtk.PopoverMenu popover;
    private uint total_item_count = 0;

    public ContextMenu (Files.AbstractDirectoryView view) {
        this.view = view;
    }

    /* At a point of the view */
    public void popup (double x, double y) {
        view.update_menu_actions ();
        var builder = new Files.MenuBuilder ();
        var plugin_menu = new Files.PluginMenu (view);
        build (builder, plugin_menu);
        popover = plugin_menu.create_popover (builder.finish ());
        popover.has_arrow = false;
        popover.halign = Gtk.Align.START;
        popover.add_css_class ("files-context-menu");
        popover.closed.connect (on_closed);
        Files.MenuBuilder.popup_at (popover, view, x, y);
    }

    /* The chosen item's action comes after the menu closes */
    private void on_closed () {
        Idle.add (dispose_popover);
    }

    private bool dispose_popover () {
        close ();
        return Source.REMOVE;
    }

    public void close () {
        if (popover != null) {
            popover.closed.disconnect (on_closed);
            popover.unparent ();
            popover = null;
        }
    }

    private void build (Files.MenuBuilder menu, Files.PluginMenu plugin_menu) {
        var chooser = view.chooser;
        unowned var selected_files = view.get_selected_files ();
        unowned var selection = view.get_files_for_action ();
        var selected_file = selection.data;
        var directory = view.current_directory;
        var clipboard = view.clipboard;

        var open_submenu = new GLib.Menu ();

        if (chooser == null && view.common_actions.get_action_enabled ("open-in")) {
            var new_tab = Files.MenuBuilder.item (_("New Tab"), "win.tab::TAB");
            var new_window = Files.MenuBuilder.item (_("New Window"), "win.tab::WINDOW");
            if (selected_files != null) {
                new_tab.set_action_and_target_value ("common.open-in",
                                                     new Variant.int32 (Files.OpenFlag.NEW_TAB));
                new_tab.set_attribute_value ("accel", new Variant.string ("<Shift>Return"));
                new_window.set_action_and_target_value ("common.open-in",
                                                        new Variant.int32 (Files.OpenFlag.NEW_WINDOW));
                new_window.set_attribute_value ("accel", new Variant.string ("<Shift><Ctrl>Return"));
            }

            open_submenu.append_item (new_tab);
            open_submenu.append_item (new_window);
        }

        if (chooser == null &&
            !selected_file.is_mountable () &&
            !selected_file.is_root_network_folder () &&
            view.can_open_file (selected_file)) {

            if (!selected_file.is_folder () && selected_file.is_executable ()) {
                menu.add (_("Run"), "selection.open");
            } else if (view.default_app != null && view.default_app.get_id () != APP_ID + ".desktop") {
                menu.add (_("Open in %s").printf (view.default_app.get_display_name ()),
                          "selection.open-with-default", "Return");
            }

            view.open_with_apps = MimeActions.get_applications_for_files (selection);
            if (!selected_file.is_executable ()) {
                filter_default_app ();
            }

            filter_this_app ();

            if (view.open_with_apps != null && view.open_with_apps.data != null) {
                unowned string last_label = "";
                string last_exec = "";
                uint count = 0;
                var apps_section = new GLib.Menu ();

                foreach (unowned AppInfo app_info in view.open_with_apps) {
                    /* Ensure no duplicate items */
                    unowned string label = app_info.get_display_name ();
                    var exec = app_info.get_executable ().split (" ")[0];
                    if (label != last_label || exec != last_exec) {
                        var item = Files.MenuBuilder.item (label, "selection.open-with-app");
                        item.set_action_and_target_value ("selection.open-with-app", new Variant.uint32 (count));
                        var icon = app_info.get_icon ();
                        if (icon != null) {
                            item.set_icon (icon);
                        }

                        apps_section.append_item (item);
                    }

                    last_label = label;
                    last_exec = exec;
                    count++;
                }

                if (count > 0) {
                    open_submenu.append_section (null, apps_section);
                }
            }

            if (selection != null && selection.next == null) { // Only one selected
                var other_section = new GLib.Menu ();
                other_section.append (_("Other Application…"), "selection.open-with-other-app");
                open_submenu.append_section (null, other_section);
            }
        }

        bool has_open_submenu = open_submenu.get_n_items () > 0; // Can be assumed to be limited length
        if (has_open_submenu) {
            var label = selected_file.is_folder () || selected_file.is_root_network_folder () ? _("Open in") :
                                                                                               _("Open with");
            menu.append (new GLib.MenuItem.submenu (label, open_submenu));
        }

        var already_bookmarked = false;
        var bookmark_list = Files.BookmarkList.get_instance ();
        var can_bookmark = view.common_actions.get_action_enabled ("bookmark");
        var can_paste = clipboard != null && clipboard.can_paste;

        string? select_label = null;
        var offer_invert = false;
        if (chooser != null && !chooser.multiple) {
            /* A chooser that takes one file offers no way to select more */
        } else if (!view.all_selected) {
            select_label = _("Select All");
            offer_invert = selected_files != null;
        } else {
            select_label = _("Deselect All");
        }

        if (selected_files != null) { // Add selection actions
            /* In trash, only show context menu when all selected files are in root folder */
            if (view.in_trash && valid_selection_for_restore ()) {
                menu.separator ();
                menu.add (_("Restore from Trash"), "selection.restore");
                menu.add (_("Delete Permanently"), "selection.delete");
                menu.separator ();
                menu.add (_("Cut"), "selection.cut", "<Ctrl>x");
                add_select_items (menu, select_label, offer_invert);
                menu.separator ();
                add_properties (menu);
            } else if (view.in_recent) {
                menu.add (_("Open Parent Folder"), "selection.view-in-location");
                menu.separator ();
                menu.add (_("Remove from History"), "selection.forget");
                ///TRANSLATORS Verb to indicate action of menuitem will be to duplicate a file.
                menu.add (_("Copy"), "common.copy", "<Ctrl>c");
                add_select_items (menu, select_label, offer_invert);
                menu.add (_("Move to Trash"), "selection.trash", "Delete");
                menu.separator ();
                add_properties (menu);
            } else {
                if (valid_selection_for_edit ()) {
                    if (has_open_submenu) {
                        menu.separator ();
                    }

                    menu.add (_("Cut"), "selection.cut", "<Ctrl>x");
                    menu.add (_("Copy"), "common.copy", "<Ctrl>c");
                    menu.add (_("Copy as Link"), "common.copy-link", "<Shift><Ctrl>c");

                    // Do not display the 'Paste into' menuitem if nothing to paste
                    // Do not display 'Paste' menuitem if there is a selected folder ('Paste into' enabled)
                    if (view.common_actions.get_action_enabled ("paste-into") && can_paste) {
                        menu.add (clipboard.files_linked ? _("Paste Link into Folder") : _("Paste into Folder"),
                                  "common.paste-into", "<Shift><Ctrl>v");
                    } else if (view.common_actions.get_action_enabled ("paste") && can_paste) {
                        menu.add (_("Paste"), "common.paste", "<Ctrl>v");
                    }

                    add_select_items (menu, select_label, offer_invert);
                    menu.separator ();
                    if (directory.has_trash_dirs && !Files.is_admin ()) {
                        menu.add (_("Move to Trash"), "selection.trash", "Delete");
                    } else {
                        menu.add (_("Delete Permanently"), "selection.delete");
                    }

                    menu.add (_("Rename…"), "selection.rename", "F2");
                }

                already_bookmarked = bookmark_list.contains (new Files.Bookmark.from_uri (selected_files.data.uri, ""));
                /* Do  not offer to bookmark if location is already bookmarked */
                if (can_bookmark && !already_bookmarked) {
                    menu.add (_("Add to Bookmarks"), "common.bookmark", "<Ctrl>d");
                }

                menu.separator ();
                add_properties (menu);
            }
        } else { // Add background folder actions
            if (view.in_trash) {
                if (clipboard != null && clipboard.has_cutted_file (null)) {
                    menu.add (_("Paste into Folder"), "common.paste", "<Ctrl>v");
                    add_select_items (menu, select_label, false);
                }
            } else if (view.in_recent) {
                add_select_items (menu, select_label, false);
                menu.separator ();
                menu.append (sort_item ());
                menu.separator ();
            } else {
                if (!view.in_network_root) {
                    if (chooser == null) {
                        menu.separator ();
                    }

                    /* If something is pastable in the clipboard, show the option even if it is not enabled */
                    if (can_paste) {
                        menu.add (clipboard.files_linked ? _("Paste Link into Folder") : _("Paste"),
                                  "common.paste", "<Ctrl>v");
                    }

                    add_select_items (menu, select_label, false);
                    if (view.is_writable) {
                        menu.append (new_item ());
                    }

                    menu.append (sort_item ());
                }

                already_bookmarked = bookmark_list.contains (
                    new Files.Bookmark.from_uri (directory.file.uri, "")
                );
                if (can_bookmark && !already_bookmarked) {
                    menu.add (_("Add to Bookmarks"), "common.bookmark", "<Ctrl>d");
                }

                if (!view.in_network_root) {
                    menu.separator ();
                    add_properties (menu);
                }
            }
        }

        if (!view.in_trash && chooser == null) {
            // We send the actual files - it is up to the plugin to extract target
            // if needed.  Color tag plugin needs actual file, others need target
            plugins.hook_context_menu (plugin_menu, view.get_selected_files ());

            unowned var files = view.get_selected_files ();
            var wallpaper = files != null && files.next == null && "image" in (files.data.content_type ?? "");
            var count = plugin_menu.menu.get_n_items ();
            if (wallpaper && count > 0) {
                /* Under the last plugin's items, with no separator of its own */
                var last = plugin_menu.menu.get_item_link (count - 1, GLib.Menu.LINK_SECTION) as GLib.Menu;
                if (last != null) {
                    last.append (_("Set as Wallpaper"), "common.set-wallpaper");
                    wallpaper = false;
                }
            }

            menu.append_sections (plugin_menu.menu);
            if (wallpaper) {
                menu.add (_("Set as Wallpaper"), "common.set-wallpaper");
            }
        }
    }

    private static void add_properties (Files.MenuBuilder menu) {
        menu.add (_("Properties"), "common.properties", "<Alt>Return");
    }

    private static void add_select_items (Files.MenuBuilder menu, string? select_label, bool offer_invert) {
        if (select_label != null) {
            menu.add (select_label, "common.select-all", "<Ctrl>a");
        }

        if (offer_invert) {
            menu.add (_("Invert Selection"), "selection.invert-selection", "<Shift><Ctrl>a");
        }
    }

    private bool valid_selection_for_edit () {
        foreach (unowned Files.File file in view.get_selected_files ()) {
            if (file.is_root_network_folder ()) {
                return false;
            }
        }

        return true;
    }

    private bool valid_selection_for_restore () {
        foreach (unowned Files.File file in view.get_selected_files ()) {
            if (!(file.directory.get_basename () == "/")) {
                return false;
            }
        }

        return true;
    }

    private void filter_this_app () {
        unowned GLib.List<AppInfo> l = view.open_with_apps;
        while (l != null) {
            if (l.data.get_executable () == Config.APP_NAME) {
                view.open_with_apps.delete_link (l);
                break;
            }

            l = l.next;
        }
    }

    private void filter_default_app () {
        if (view.default_app == null || view.default_app.get_id () == null) {
            return;
        }

        var default_id = view.default_app.get_id ();
        unowned GLib.List<AppInfo> l = view.open_with_apps;
        while (l != null) {
            if (l.data.get_id () == default_id) {
                view.open_with_apps.delete_link (l);
                break;
            }

            l = l.next;
        }
    }

    private static GLib.MenuItem sort_item () {
        var radio_section = new GLib.Menu ();
        radio_section.append (_("Name"), "background.sort-by::name");
        radio_section.append (_("Size"), "background.sort-by::size");
        radio_section.append (_("Type"), "background.sort-by::type");
        radio_section.append (_("Date"), "background.sort-by::modified");

        var check_section = new GLib.Menu ();
        check_section.append (_("Reversed Order"), "background.reverse");
        check_section.append (_("Folders Before Files"), "win.sort-directories-first");

        var model = new GLib.Menu ();
        model.append_section (null, radio_section);
        model.append_section (null, check_section);
        return new GLib.MenuItem.submenu (_("Sort by"), model);
    }

    private GLib.MenuItem new_item () {
        var menu = new GLib.Menu ();
        menu.append_item (Files.MenuBuilder.item (_("Folder"), "background.new::FOLDER", "<Ctrl><Shift>n"));
        menu.append (_("Empty File"), "background.new::FILE");

        unowned string? template_path = GLib.Environment.get_user_special_dir (GLib.UserDirectory.TEMPLATES);
        if (template_path != null) {
            var templates = new GLib.Menu ();
            total_item_count = 0;
            load_templates (GLib.File.new_for_path (template_path), templates);

            if (total_item_count > 0) {
                menu.append_submenu (_("Template"), templates);
                if (total_item_count > MAX_TEMPLATES) {
                    templates.append (_("…too many templates"), "background.too-many-templates");
                }
            }
        }

        return new GLib.MenuItem.submenu (_("New"), menu);
    }

    private bool load_templates (GLib.File folder, GLib.Menu submenu) {
        if (total_item_count >= MAX_TEMPLATES) {
            return false;
        }

        GLib.List<GLib.File> file_list = null;
        GLib.List<GLib.File> folder_list = null;
        try {
            var enumerator = folder.enumerate_children ("standard::*", GLib.FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
            GLib.FileInfo? info;
            while ((info = enumerator.next_file ()) != null) {
                if (!info.get_attribute_boolean (GLib.FileAttribute.STANDARD_IS_BACKUP)) {
                    var location = folder.get_child (info.get_name ());
                    if (info.get_file_type () == GLib.FileType.DIRECTORY) {
                        folder_list.prepend (location);
                    } else {
                        file_list.prepend (location);
                    }
                }
            }
        } catch (GLib.Error error) {
            return false;
        }

        folder_list.sort (compare_basenames);
        file_list.sort (compare_basenames);

        bool has_items = false;
        foreach (unowned var child in folder_list) {
            var folder_menu = new GLib.Menu ();
            total_item_count++;
            if (load_templates (child, folder_menu)) {
                has_items = true;
                submenu.append_submenu (child.get_basename ().replace ("_", "__"), folder_menu);
            } else {
                total_item_count--;
            }

            if (total_item_count > MAX_TEMPLATES) {
                break;
            }
        }

        foreach (unowned var file in file_list) {
            has_items = true;
            total_item_count++;
            if (total_item_count > MAX_TEMPLATES) {
                break;
            }

            var item = Files.MenuBuilder.item (file.get_basename (), "background.create-from");
            item.set_action_and_target_value ("background.create-from", new Variant.string (file.get_path ()));
            submenu.append_item (item);
        }

        return has_items;
    }

    private static int compare_basenames (GLib.File a, GLib.File b) {
        return strcmp (a.get_basename ().down (), b.get_basename ().down ());
    }
}
