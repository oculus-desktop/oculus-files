/*
 * SPDX-License-Identifier: GPL-3.0
 * SPDX-FileCopyrightText: 2020-2023 elementary, Inc. (https://elementary.io)
 */

public class Files.AppMenu : Gtk.Popover {
    private Gtk.Button redo_button;
    private Gtk.Button undo_button;
    private Gtk.Button zoom_default_button;
    private Gtk.Button zoom_in_button;
    private Gtk.Button zoom_out_button;
    private string[] redo_accels;
    private string[] undo_accels;
    private unowned UndoManager undo_manager;

    private static Settings column_view_settings;
    private static Settings icon_view_settings;
    private static Settings list_view_settings;

    static construct {
        column_view_settings = new Settings ("io.elementary.files.column-view");
        icon_view_settings = new Settings ("io.elementary.files.icon-view");
        list_view_settings = new Settings ("io.elementary.files.list-view");
    }

    construct {
        var app_instance = (Gtk.Application)(GLib.Application.get_default ());

        zoom_out_button = new Gtk.Button.from_icon_name ("zoom-out-symbolic") {
            action_name = "win.zoom",
            action_target = new Variant.string ("ZOOM_OUT")
        };
        zoom_out_button.tooltip_markup = Granite.markup_accel_tooltip (
            app_instance.get_accels_for_action ("win.zoom::ZOOM_OUT"),
            _("Zoom Out")
        );

        zoom_default_button = new Gtk.Button.with_label ("100%") {
            action_name = "win.zoom",
            action_target = new Variant.string ("ZOOM_NORMAL")
        };
        zoom_default_button.tooltip_markup = Granite.markup_accel_tooltip (
            app_instance.get_accels_for_action ("win.zoom::ZOOM_NORMAL"),
            _("Zoom 1:1")
        );

        zoom_in_button = new Gtk.Button.from_icon_name ("zoom-in-symbolic") {
            action_name = "win.zoom",
            action_target = new Variant.string ("ZOOM_IN")
        };
        zoom_in_button.tooltip_markup = Granite.markup_accel_tooltip (
            app_instance.get_accels_for_action ("win.zoom::ZOOM_IN"),
            _("Zoom In")
        );

        var icon_size_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) {
            homogeneous = true,
            hexpand = true,
            margin_top = 12,
            margin_end = 12,
            margin_bottom = 6,
            margin_start = 12
        };
        icon_size_box.add_css_class ("linked");
        icon_size_box.append (zoom_out_button);
        icon_size_box.append (zoom_default_button);
        icon_size_box.append (zoom_in_button);

        var undo_redo_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) {
            homogeneous = true,
            margin_end = 12,
            margin_bottom = 12,
            margin_start = 12
        };
        undo_redo_box.add_css_class ("linked");

        undo_button = new Gtk.Button.from_icon_name ("edit-undo-symbolic") {
            action_name = "win.undo"
        };

        redo_button = new Gtk.Button.from_icon_name ("edit-redo-symbolic") {
            action_name = "win.redo"
        };

        undo_redo_box.append (undo_button);
        undo_redo_box.append (redo_button);

        undo_accels = app_instance.get_accels_for_action ("win.undo");
        redo_accels = app_instance.get_accels_for_action ("win.redo");

        var double_click_button = new Granite.SwitchModelButton (_("Double-click to Navigate")) {
            description = _("Double-click on a folder opens it, single-click selects it"),
            action_name = "win.singleclick-select"
        };

        var folders_before_files = new Granite.SwitchModelButton (_("Sort Folders before Files")) {
            action_name = "win.sort-directories-first"
        };

        var restore_tabs = new Granite.SwitchModelButton (_("Restore Tabs from Last Time")) {
            action_name = "win.restore-tabs"
        };

        var show_header = new Granite.HeaderLabel (_("Show in View"));

        var show_hidden_button = new Gtk.CheckButton () {
            action_name = "win.show-hiddenfiles",
            child = new Granite.AccelLabel (_("Hidden Files"), "<Ctrl>h")
        };

        var show_local_thumbnails = new Gtk.CheckButton.with_label (_("Local Thumbnails")) {
            action_name = "win.show-local-thumbnails"
        };

        var show_remote_thumbnails = new Gtk.CheckButton.with_label (_("Remote Thumbnails")) {
            action_name = "win.show-remote-thumbnails"
        };

        var show_file_preview = new Gtk.CheckButton.with_label (_("File Preview (Column View)")) {
            action_name = "win.show-file-preview"
        };

        ///TRANSLATORS The format of the date (possibly with time) shown in the Modified column of the file view
        var datetimeformat_header = new Granite.HeaderLabel (_("Date & Time Format"));

        var iso_button = new Gtk.CheckButton.with_label (DateFormatMode.ISO.to_string ());
        var locale_button = new Gtk.CheckButton.with_label (DateFormatMode.LOCALE.to_string ()) {
            group = iso_button
        };
        var informal_button = new Gtk.CheckButton.with_label (DateFormatMode.INFORMAL.to_string ()) {
            group = iso_button
        };
        var compact_button = new Gtk.CheckButton.with_label (DateFormatMode.COMPACT.to_string ()) {
            group = iso_button
        };

        var menu_box = new Gtk.Box (VERTICAL, 0) {
            width_request = 242,
            margin_bottom = 6
        };
        menu_box.append (icon_size_box);
        menu_box.append (undo_redo_box);
        menu_box.append (new Gtk.Separator (HORIZONTAL) { margin_bottom = 3 });
        menu_box.append (double_click_button);
        menu_box.append (folders_before_files);
        menu_box.append (restore_tabs);
        menu_box.append (new Gtk.Separator (HORIZONTAL) { margin_top = 3, margin_bottom = 3 });
        menu_box.append (show_header);
        show_header.add_css_class ("menu-header");
        foreach (unowned var check in new Gtk.CheckButton[] {
            show_hidden_button, show_local_thumbnails, show_remote_thumbnails, show_file_preview
        }) {
            check.add_css_class ("menuitem");
            menu_box.append (check);
        }

        menu_box.append (new Gtk.Separator (HORIZONTAL) { margin_top = 3, margin_bottom = 3 });
        datetimeformat_header.add_css_class ("menu-header");
        menu_box.append (datetimeformat_header);
        foreach (unowned var radio in new Gtk.CheckButton[] {
            iso_button, locale_button, informal_button, compact_button
        }) {
            radio.add_css_class ("menuitem");
            menu_box.append (radio);
        }

        add_css_class ("app-menu");
        child = menu_box;

        undo_manager = UndoManager.instance ();
        undo_manager.request_menu_update.connect (set_undo_redo_tooltips);
        set_undo_redo_tooltips ();

        // Connect to all view settings rather than try to connect and disconnect
        // continuously to current view mode setting.
        icon_view_settings.changed["zoom-level"].connect (on_zoom_setting_changed);
        list_view_settings.changed["zoom-level"].connect (on_zoom_setting_changed);
        column_view_settings.changed["zoom-level"].connect (on_zoom_setting_changed);

        var app_settings = new Settings ("io.elementary.files.preferences");
        app_settings.changed["default-viewmode"].connect (on_zoom_setting_changed);

        // Initialize and connect dateformat buttons
        switch (app_settings.get_enum ("date-format")) {
            case DateFormatMode.ISO:
                iso_button.active = true;
                break;
            case DateFormatMode.LOCALE:
                locale_button.active = true;
                break;
            case DateFormatMode.INFORMAL:
                informal_button.active= true;
                break;
            case DateFormatMode.COMPACT:
                compact_button.active= true;
                break;
            default:
                assert_not_reached ();
        }

        iso_button.toggled.connect (() => {
            if (iso_button.active) {
                app_settings.set_enum ("date-format", DateFormatMode.ISO);
            }
        });
        locale_button.toggled.connect (() => {
            if (locale_button.active) {
                app_settings.set_enum ("date-format", DateFormatMode.LOCALE);
            }
        });
        informal_button.toggled.connect (() => {
            if (informal_button.active) {
                app_settings.set_enum ("date-format", DateFormatMode.INFORMAL);
            }
        });
        compact_button.toggled.connect (() => {
            if (compact_button.active) {
                app_settings.set_enum ("date-format", DateFormatMode.COMPACT);
            }
        });
    }

    private void set_undo_redo_tooltips () {
        unowned var undo_action_s = undo_manager.get_next_undo_description ();
        unowned var redo_action_s = undo_manager.get_next_redo_description ();

        undo_button.tooltip_markup = Granite.markup_accel_tooltip (
            undo_accels,
            undo_action_s != null ?
            undo_action_s :
            _("No operation to undo")
        );

        redo_button.tooltip_markup = Granite.markup_accel_tooltip (
            redo_accels,
            redo_action_s != null ?
            redo_action_s :
            _("No operation to redo")
        );
    }

    private void on_zoom_setting_changed () {
        Settings settings = null;
        switch (app_settings.get_string ("default-viewmode")) {
            case "icon":
                settings = icon_view_settings;
                break;
            case "list":
                settings = list_view_settings;
                break;
            case "miller_columns":
                settings = column_view_settings;
                break;
        }

        if (settings == null) {
            critical ("Zoom string from settinggs: Null settings");
            zoom_default_button.label = "";
            return;
        }

        var default_zoom = (Files.ZoomLevel)(settings.get_enum ("default-zoom-level"));
        var zoom_level = (Files.ZoomLevel)(settings.get_enum ("zoom-level"));
        zoom_default_button.label = ("%.0f%%").printf ((double)(zoom_level.to_icon_size ()) / (double)(default_zoom.to_icon_size ()) * 100);

        var max_zoom = settings.get_enum ("maximum-zoom-level");
        var min_zoom = settings.get_enum ("minimum-zoom-level");

        zoom_in_button.sensitive = zoom_level < max_zoom;
        zoom_out_button.sensitive = zoom_level > min_zoom;
    }
}
