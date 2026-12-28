/*
* Copyright (c) 2010 Mathijs Henquet <mathijs.henquet@gmail.com>
*               2017-2020 elementary, Inc. <https://elementary.io>
*
* This program is free software; you can redistribute it and/or
* modify it under the terms of the GNU General Public
* License as published by the Free Software Foundation; either
* version 3 of the License, or (at your option) any later version.
*
* This program is distributed in the hope that it will be useful,
* but WITHOUT ANY WARRANTY; without even the implied warranty of
* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
* General Public License for more details.
*
* You should have received a copy of the GNU General Public
* License along with this program; if not, write to the
* Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
* Boston, MA 02110-1301 USA
*
* Authored by: Mathijs Henquet <mathijs.henquet@gmail.com>
*              ammonkey <am.monkeyd@gmail.com>
*/

public class Files.View.Window : Gtk.ApplicationWindow, Files.View.ViewHost {
    public Files.Application marlin_app { get; construct; }
    public uint window_number { get; construct; }

    public Adw.TabView tab_view { get; private set; }

    public bool is_first_window {
        get {
            return (window_number == 0);
        }
    }

    private ViewContainer? current_container {
        get {
            if (tab_view.selected_page != null) {
                return (ViewContainer) tab_view.selected_page.child;
            }

            return null;
        }
    }

    public GLib.File default_location {
        owned get {
            return GLib.File.new_for_path (PF.UserUtils.get_real_user_home ());
        }
    }

    private const GLib.ActionEntry [] WIN_ENTRIES = {
        {"new-window", action_new_window},
        {"refresh", action_reload},
        {"undo", action_undo},
        {"redo", action_redo},
        {"bookmark", action_bookmark},
        {"find", action_find, "s"},
        {"edit-path", action_edit_path},
        {"tab", action_tab, "s"},
        {"go-to", action_go_to, "s"},
        {"zoom", action_zoom, "s"},
        {"view-mode", action_view_mode, "u", "0" },
        {"tabhistory-restore", action_tabhistory_restore, "s" },
        {"forward", action_forward, "i"},
        {"back", action_back, "i"},
        {"focus-sidebar", action_focus_sidebar},
        {"focus-current-container", action_focus_current_container}
    };

    private static uint window_id = 0;

    private Chrome.ButtonWithMenu button_back;
    private Chrome.ButtonWithMenu button_forward;
    private Chrome.LocationBar? location_bar;
    private Chrome.ViewSwitcher view_switcher;
    private Gtk.MenuButton tab_history_button;
    private Gtk.Paned lside_pane;
    private Gtk.HeaderBar headerbar;
    private Sidebar.SidebarWindow sidebar;

    private unowned UndoManager undo_manager;

    private bool locked_focus { get; set; default = false; }
    private bool tabs_restored = false;
    private int restoring_tabs = 0;
    private bool doing_undo_redo = false;

    public Window (Files.Application _application) {
        Object (
            application: (Gtk.Application)_application,
            marlin_app: _application,
            window_number: Files.View.Window.window_id++
        );
    }

    construct {
        height_request = 300;
        width_request = 500;
        icon_name = "system-file-manager";
        title = _(APP_TITLE);

        var app_settings = new Settings ("io.elementary.files.preferences");
        add_action (app_settings.create_action ("restore-tabs"));
        add_action (app_settings.create_action ("show-file-preview"));
        add_action (app_settings.create_action ("show-hiddenfiles"));
        add_action (app_settings.create_action ("show-local-thumbnails"));
        add_action (app_settings.create_action ("show-remote-thumbnails"));
        add_action (app_settings.create_action ("singleclick-select"));
        add_action (app_settings.create_action ("sort-directories-first"));

        add_action_entries (WIN_ENTRIES, this);
        undo_actions_set_insensitive ();

        undo_manager = UndoManager.instance ();

        // Setting accels on `application` does not work in construct clause
        // Must set before building window so ViewSwitcher can lookup the accels for tooltips
        if (is_first_window) {
            marlin_app.set_accels_for_action ("win.new-window", {"<Ctrl>N"});
            marlin_app.set_accels_for_action ("win.undo", {"<Ctrl>Z"});
            marlin_app.set_accels_for_action ("win.redo", {"<Ctrl><Shift>Z"});
            marlin_app.set_accels_for_action ("win.bookmark", {"<Ctrl>D"});
            marlin_app.set_accels_for_action ("win.find::", {"<Ctrl>F"});
            marlin_app.set_accels_for_action ("win.edit-path", {"<Ctrl>L"});
            marlin_app.set_accels_for_action ("win.tab::NEW", {"<Ctrl>T"});
            marlin_app.set_accels_for_action ("win.tab::CLOSE", {"<Ctrl>W"});
            marlin_app.set_accels_for_action ("win.tab::NEXT", {"<Ctrl>Page_Down", "<Ctrl>Tab"});
            marlin_app.set_accels_for_action ("win.tab::PREVIOUS", {"<Ctrl>Page_Up", "<Shift><Ctrl>Tab"});
            marlin_app.set_accels_for_action (
                GLib.Action.print_detailed_name ("win.view-mode", new Variant.uint32 (0)), {"<Ctrl>1"}
            );
            marlin_app.set_accels_for_action (
                GLib.Action.print_detailed_name ("win.view-mode", new Variant.uint32 (1)), {"<Ctrl>2"}
            );
            marlin_app.set_accels_for_action (
                GLib.Action.print_detailed_name ("win.view-mode", new Variant.uint32 (2)), {"<Ctrl>3"}
            );
            marlin_app.set_accels_for_action ("win.zoom::ZOOM_IN", {"<Ctrl>plus", "<Ctrl>equal"});
            marlin_app.set_accels_for_action ("win.zoom::ZOOM_OUT", {"<Ctrl>minus"});
            marlin_app.set_accels_for_action ("win.zoom::ZOOM_NORMAL", {"<Ctrl>0"});
            marlin_app.set_accels_for_action ("win.show-hiddenfiles", {"<Ctrl>H"});
            marlin_app.set_accels_for_action ("win.refresh", {"<Ctrl>R", "F5"});
            marlin_app.set_accels_for_action ("win.go-to::HOME", {"<Alt>Home"});
            marlin_app.set_accels_for_action ("win.go-to::RECENT", {"<Alt>R"});
            marlin_app.set_accels_for_action ("win.go-to::TRASH", {"<Alt>T"});
            marlin_app.set_accels_for_action ("win.go-to::ROOT", {"<Alt>slash"});
            marlin_app.set_accels_for_action ("win.go-to::NETWORK", {"<Alt>N"});
            marlin_app.set_accels_for_action ("win.go-to::SERVER", {"<Alt>C"});
            marlin_app.set_accels_for_action ("win.go-to::UP", {"<Alt>Up"});
            marlin_app.set_accels_for_action ("win.tab::TAB", {"<Shift><Ctrl>K"});
            marlin_app.set_accels_for_action ("win.tab::WINDOW", {"<Ctrl><Alt>N"});

            // Make sure Left and Right arrow keys are mapped logically based on layout direction
            if (Gtk.Widget.get_default_direction () == Gtk.TextDirection.RTL) {
                marlin_app.set_accels_for_action ("win.focus-sidebar", {"<Ctrl><Alt>Right"});
                marlin_app.set_accels_for_action ("win.focus-current-container", {"<Ctrl><Alt>Left"});
                marlin_app.set_accels_for_action ("win.forward(1)", {"<Alt>Right", "XF86Forward"});
            } else {
                marlin_app.set_accels_for_action ("win.focus-sidebar", {"<Ctrl><Alt>Left"});
                marlin_app.set_accels_for_action ("win.focus-current-container", {"<Ctrl><Alt>Right"});
                marlin_app.set_accels_for_action ("win.back(1)", {"<Alt>Left", "XF86Back"});
            }
        }

        build_window ();

        int width, height;
        var app_preferences = new Settings ("io.elementary.files.preferences");
        app_preferences.get ("window-size", "(ii)", out width, out height);
        default_width = width;
        default_height = height;

        if (is_first_window) {
            app_preferences.bind ("sidebar-width", lside_pane,
                                       "position", SettingsBindFlags.DEFAULT);

            var state = (Files.WindowState)(app_preferences.get_enum ("window-state"));
            if (state == Files.WindowState.MAXIMIZED) {
                maximize ();
            }
        }

        loading_uri.connect (update_labels);
    }

    private void build_window () {
        button_back = new View.Chrome.ButtonWithMenu ("go-previous-symbolic");
        button_back.add_css_class ("flat");
        button_back.add_css_class ("large-icons");

        button_forward = new View.Chrome.ButtonWithMenu ("go-next-symbolic");
        button_forward.add_css_class ("flat");
        button_forward.add_css_class ("large-icons");

        if (Gtk.Widget.get_default_direction () == Gtk.TextDirection.RTL) {
            button_back.tooltip_markup = Granite.markup_accel_tooltip ({"<Alt>Right"}, _("Previous"));
            button_forward.tooltip_markup = Granite.markup_accel_tooltip ({"<Alt>Left"}, _("Next"));
        } else {
            button_back.tooltip_markup = Granite.markup_accel_tooltip ({"<Alt>Left"}, _("Previous"));
            button_forward.tooltip_markup = Granite.markup_accel_tooltip ({"<Alt>Right"}, _("Next"));
        }

        view_switcher = new Chrome.ViewSwitcher ((SimpleAction)lookup_action ("view-mode")) {
            margin_end = 20
        };

        var app_preferences = new Settings ("io.elementary.files.preferences");
        view_switcher.set_mode (app_preferences.get_enum ("default-viewmode"));

        location_bar = new Chrome.LocationBar ();

        var menu_button = new Gtk.MenuButton () {
            child = new Gtk.Image.from_icon_name ("open-menu") { pixel_size = 24 },
            popover = new Files.AppMenu (),
            tooltip_text = _("Menu")
        };
        menu_button.has_frame = false;

        headerbar = new Gtk.HeaderBar () {
            title_widget = location_bar
        };
        headerbar.pack_start (button_back);
        headerbar.pack_start (button_forward);
        headerbar.pack_start (view_switcher);
        headerbar.pack_end (menu_button);
        set_titlebar (headerbar);

        tab_view = new Adw.TabView () {
            menu_model = new Menu (),
            vexpand = true
        };

        var app_instance = (Gtk.Application)(GLib.Application.get_default ());

        var new_tab_button = new Gtk.Button.from_icon_name ("list-add-symbolic") {
            action_name = "win.tab",
            action_target = new Variant.string ("NEW")
        };
        new_tab_button.add_css_class ("flat");
        new_tab_button.tooltip_markup = Granite.markup_accel_tooltip (
            app_instance.get_accels_for_action ("win.tab::NEW"),
            _("New Tab")
        );

        tab_history_button = new Gtk.MenuButton () {
            icon_name = "document-open-recent-symbolic",
            tooltip_text = _("Closed Tabs")
        };
        tab_history_button.add_css_class ("flat");

        var tab_bar = new Adw.TabBar () {
            start_action_widget = new_tab_button,
            end_action_widget = tab_history_button,
            view = tab_view
        };
        Marble.style_tab_bar (tab_bar, Marble.TabStyle.LINED);

        var tab_box = new Gtk.Box (VERTICAL, 0);
        tab_box.append (tab_bar);
        tab_box.append (tab_view);

        sidebar = new Sidebar.SidebarWindow ();
        free_space_change.connect (sidebar.on_free_space_change);

        lside_pane = new Gtk.Paned (Gtk.Orientation.HORIZONTAL) {
            hexpand = true,
            vexpand = true,
            position = app_preferences.get_int ("sidebar-width"),
            start_child = sidebar,
            end_child = tab_box,
            resize_start_child = false,
            shrink_start_child = false,
            resize_end_child = true,
            shrink_end_child = true
        };
        child = lside_pane;

        button_forward.slow_press.connect (on_forward_pressed);
        button_back.slow_press.connect (on_back_pressed);

        location_bar.path_change_request.connect (on_location_path_change_request);
        location_bar.focus_file_request.connect (on_location_focus_file_request);

        var header_focus = new Gtk.EventControllerFocus ();
        header_focus.enter.connect (on_header_focus_enter);
        header_focus.leave.connect (on_header_focus_leave);
        headerbar.add_controller (header_focus);

        undo_manager.request_menu_update.connect (update_undo_actions);

        var keys = new Gtk.EventControllerKey () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        keys.key_pressed.connect (on_key_pressed);
        ((Gtk.Widget) this).add_controller (keys);

        notify["suspended"].connect (on_suspended);
        close_request.connect (on_close_request);

        tab_view.setup_menu.connect (tab_view_setup_menu);
        tab_view.close_page.connect (tab_view_close_page);
        tab_view.notify["selected-page"].connect (change_tab);
        tab_view.create_window.connect (on_create_window);
        tab_view.page_attached.connect (on_page_attached);

        sidebar.request_focus.connect (on_sidebar_request_focus);
        sidebar.sync_needed.connect (on_sidebar_sync_needed);
        sidebar.path_change_request.connect (uri_path_change_request);
    }

    private void on_forward_pressed () {
        ((GLib.ActionGroup) this).activate_action ("forward", new Variant.int32 (1));
    }

    private void on_back_pressed () {
        ((GLib.ActionGroup) this).activate_action ("back", new Variant.int32 (1));
    }

    private void on_location_path_change_request (string path, Files.OpenFlag flag) {
        current_container.is_frozen = false;
        // Put in an Idle so that any resulting authentication dialog
        // is able to grab focus *after* the view does
        Idle.add (() => {
            uri_path_change_request (path, flag);
            return Source.REMOVE;
        });
    }

    private void on_location_focus_file_request (GLib.File? file) {
        current_container.focus_location_if_in_current_directory (file, true);
    }

    private void on_header_focus_enter () {
        locked_focus = true;
    }

    private void on_header_focus_leave () {
        locked_focus = false;
    }

    private bool on_key_pressed (uint keyval, uint keycode, Gdk.ModifierType state) {
        // Handle key press events when directoryview has focus except when it must retain
        // focus because e.g.renaming
        var focus_widget = get_focus ();
        if (current_container != null && !current_container.locked_focus &&
            focus_widget != null && focus_widget.is_ancestor (current_container)) {

            var mods = state & Gtk.accelerator_get_default_mod_mask ();
            /* Use find function instead of view interactive search */
            if (mods == 0 || mods == Gdk.ModifierType.SHIFT_MASK) {
                /* Use printable characters (except space) to initiate search */
                /* Space is handled by directory view to open file items */
                var uc = (unichar)(Gdk.keyval_to_unicode (keyval));
                if (uc.isprint () && !uc.isspace ()) {
                    ((GLib.ActionGroup) this).activate_action ("find", new Variant.string (uc.to_string ()));
                    return Gdk.EVENT_STOP;
                }
            }
        }

        return Gdk.EVENT_PROPAGATE;
    }

    private void on_suspended () {
        if (suspended) {
            location_bar.cancel (); /* Cancel any ongoing search query */
        }
    }

    private bool on_close_request () {
        quit ();
        return true;
    }

    private unowned Adw.TabView? on_create_window () {
        var window = new Window (marlin_app);
        window.present ();
        return window.tab_view;
    }

    private void on_page_attached (Adw.TabPage page, int position) {
        ((ViewContainer) page.child).window = this;
    }

    private bool on_sidebar_request_focus () {
        return !current_container.locked_focus && !locked_focus && !location_bar.editing;
    }

    private void on_sidebar_sync_needed () {
        loading_uri (current_container.uri);
    }

    private bool tab_view_close_page (Adw.TabPage page) {
        var view_container = (ViewContainer) page.child;

        if (tab_history_button.menu_model == null) {
            tab_history_button.menu_model = new Menu ();
        }

        var path = view_container.location.get_uri ();
        var path_in_menu = false;
        var menu = (Menu) tab_history_button.menu_model;
        for (var i = 0; i < menu.get_n_items (); i++) {
            if (path == menu.get_item_attribute_value (i, Menu.ATTRIBUTE_TARGET, VariantType.STRING).get_string ()) {
                path_in_menu = true;
                break;
            }
        }

        if (!path_in_menu) {
            menu.append (
                FileUtils.sanitize_path (path, null, false),
                "win.tabhistory-restore::%s".printf (path)
            );
        }

        view_container.close ();
        tab_view.close_page_finish (page, true);

        if (tab_view.n_pages == 0) {
            add_tab.begin (default_location, PREFERRED, false);
        }

        return Gdk.EVENT_STOP;
    }

    private void tab_view_setup_menu (Adw.TabPage? page) {
        if (page == null) {
            return;
        }

        var action_close = new SimpleAction ("tabmenu-close", null);
        var action_close_end = new SimpleAction ("tabmenu-close-end", null);
        var action_close_others = new SimpleAction ("tabmenu-close-others", null);
        var action_duplicate = new SimpleAction ("tabmenu-duplicate", null);
        var action_move_to_new_window = new SimpleAction ("tabmenu-move-to-window", null);

        add_action (action_close);
        add_action (action_close_end);
        add_action (action_close_others);
        add_action (action_duplicate);
        add_action (action_move_to_new_window);

        marlin_app.set_accels_for_action ("win.tabmenu-close", {"<Ctrl>W"});
        marlin_app.set_accels_for_action ("win.tabmenu-duplicate", {"<Shift><Ctrl>K"});
        marlin_app.set_accels_for_action ("win.tabmenu-move-to-window", {"<Ctrl><Alt>N"});

        var tab_menu = (Menu) tab_view.menu_model;
        tab_menu.remove_all ();

        var open_tab_section = new Menu ();
        open_tab_section.append (_("Open in New Window"), "win.tabmenu-move-to-window");
        open_tab_section.append (_("Duplicate Tab"), "win.tabmenu-duplicate");

        var close_tab_section = new Menu ();
        /// TRANSLATORS: For RTL this should be "to the left"
        close_tab_section.append (_("Close Tabs to the Right"), "win.tabmenu-close-end");
        close_tab_section.append (_("Close Other Tabs"), "win.tabmenu-close-others");
        close_tab_section.append (_("Close Tab"), "win.tabmenu-close");

        tab_menu.append_section (null, open_tab_section);
        tab_menu.append_section (null, close_tab_section);

        action_close.activate.connect (() => {
            remove_tab (page);
        });

        var tab_position = tab_view.get_page_position (page) + 1;
        if (tab_position == tab_view.n_pages) {
            action_close_end.set_enabled (false);
        } else {
            action_close_end.activate.connect (() => {
                for (var i = tab_position; i < tab_view.n_pages; i++) {
                    remove_tab (tab_view.get_nth_page (i));
                }
            });
        }

        if (tab_view.n_pages == 1) {
            action_close_others.set_enabled (false);
        } else {
            action_close_others.activate.connect (() => {
                for (var i = 0; i < tab_view.n_pages; i++) {
                    if (tab_view.get_nth_page (i) == page) {
                        continue;
                    }

                    remove_tab (tab_view.get_nth_page (i));
                }
            });
        }

        action_duplicate.activate.connect (() => {
            var view_container = (ViewContainer) page.child;
            add_tab.begin (view_container.location, view_container.view_mode, false);
        });

        action_move_to_new_window.activate.connect (() => {
            var view_container = (ViewContainer) page.child;
            move_content_to_new_window (view_container);
        });
    }

    private void change_tab () {
        //Ignore if some restored tabs still loading
        if (restoring_tabs > 0) {
            return;
        }

        loading_uri (current_container.uri);
        current_container.set_active_state (true, false); /* changing tab should not cause animated scrolling */
        sidebar.sync_uri (current_container.uri);
        save_active_tab_position ();
    }

    public async void open_tabs (
        owned GLib.File[]? files,
        ViewMode mode = PREFERRED,
        bool ignore_duplicate
    ) {
        // Always try to restore tabs
        var n_tabs_restored = yield restore_tabs ();
        if (n_tabs_restored < 1 &&
            (files == null || files.length == 0 || files[0] == null)
        ) {
            // Open a tab pointing at the default location if no tabs restored and none provided
            // Duplicates are not ignored
            add_tab.begin (default_location, mode, false, () => {
                // We can assume adding default tab always succeeds
                // Ensure default tab's slot is active so it can be focused
                current_container.set_active_state (true, false);
            });

        } else {
            /* Open tabs at each requested location */
            /* As files may be derived from commandline, we use a new sanitized one */
            /* One at a time: each tab waits to learn about its location, and those answers can come back in any order */
            foreach (var file in files) {
                yield add_tab (get_file_from_uri (file.get_uri ()), mode, ignore_duplicate);
            }
        }
    }

    private async bool add_tab_by_uri (string uri, ViewMode mode = PREFERRED) {
        var file = get_file_from_uri (uri);
        if (file != null) {
            return yield add_tab (file, mode, false);
        } else {
            return yield add_tab (default_location, mode, false);
        }
    }

    private async bool add_tab (
        GLib.File _location = default_location,
        ViewMode mode = PREFERRED,
        bool ignore_duplicate
    ) {
        // Do not try to restore locations that we cannot determine the filetype. This will
        // include deleted and other non-existent locations.  Note however, that disconnected remote
        // location may still give correct result, presumably due to caching by gvfs, so such
        // locations will still attempt to load.  Files.Directory must handle that.

        GLib.File location;
        GLib.FileType ftype;
        // For simplicity we do not use cancellable. If issues arise may need to do this.
        try {
            var info = yield _location.query_info_async (
                FileAttribute.STANDARD_TYPE,
                FileQueryInfoFlags.NONE
            );

            ftype = info.get_file_type ();
        } catch (Error e) {
            debug ("No info for requested location - abandon loading");
            return false;
        }


        if (ftype == FileType.REGULAR) {
            location = _location.get_parent ();
        } else {
            location = _location.dup ();
        }

        if (ignore_duplicate) {
            bool is_child;
            var existing_tab_position = location_is_duplicate (
                location,
                ftype == FileType.DIRECTORY,
                out is_child
            );

            if (existing_tab_position >= 0) {
                tab_view.selected_page = tab_view.get_nth_page (existing_tab_position);
                if (is_child) {
                    /* Select the child  */
                    current_container.focus_location_if_in_current_directory (_location);
                }

                return false;
            }
        }

        mode = real_mode (mode);
        var content = new View.ViewContainer ();

        if (!location.equal (_location)) {
            content.add_view (mode, location, {_location});
        } else {
            content.add_view (mode, location);
        }

        var page = tab_view.append (content);
        tab_view.selected_page = page;

        return true;
    }

    // Called by content when associated with tab view.
    public void connect_content_signals (ViewContainer content) {
        content.tab_name_changed.connect (check_for_tabs_with_same_name);
        content.loading.connect (on_content_loading);
        content.active.connect (update_headerbar);
    }

    public void disconnect_content_signals (ViewContainer content) {
        content.tab_name_changed.disconnect (check_for_tabs_with_same_name);
        content.loading.disconnect (on_content_loading);
        content.active.disconnect (update_headerbar);
    }

    private void on_content_loading (ViewContainer content, bool is_loading) {
        if (restoring_tabs > 0 && !is_loading) {
            restoring_tabs--;
            /* Each restored tab must signal with is_loading false once */
            assert (restoring_tabs >= 0);
            if (!content.can_show_folder) {
                warning ("Cannot restore %s, ignoring", content.uri);
                /* remove_tab function uses Idle loop to close tab */
                remove_content (content);
            }
        }

        tab_view.get_page (content).loading = is_loading;

        check_for_tabs_with_same_name ();
        update_headerbar ();

        if (restoring_tabs == 0 && !is_loading) {
            save_tabs ();
        }
    }

    private int location_is_duplicate (GLib.File location, bool is_folder, out bool is_child) {
        is_child = false;
        string parent_path = "";
        string uri = location.get_uri ();
        /* Ensures consistent format of protocol and path */
        parent_path = FileUtils.get_parent_path_from_path (location.get_path ());
        int existing_position = 0;

        for (int i = 0; i < tab_view.n_pages; i++) {
            var tab = (Adw.TabPage) tab_view.get_nth_page (i);
            var tab_location = ((ViewContainer) tab.child).location;
            string tab_uri = tab_location.get_uri ();

            if (FileUtils.same_location (uri, tab_uri)) {
                is_child = !is_folder;
                return existing_position;
            }

            existing_position++;
        }

        return -1;
    }

    /** Compare every tab label with every other and resolve ambiguities **/
    private void check_for_tabs_with_same_name () {
        for (int i = 0; i < tab_view.n_pages; i++) {
            var tab = (Adw.TabPage) tab_view.get_nth_page (i);
            unowned var content = (ViewContainer) tab.child;
            if (content.tab_name == Files.INVALID_TAB_NAME) {
                set_tab_label (content.tab_name, tab, content.tab_name);
                continue;
            }

            var path = content.location.get_path ();
            if (path == null) { // e.g. for uris like network://
                set_tab_label (content.tab_name, tab, content.tab_name);
                continue;
            }
            var basename = Path.get_basename (path);

            // Ignore content not named from the path
            if (!content.tab_name.has_suffix (basename)) {
                set_tab_label (content.tab_name, tab, content.tab_name);
                continue;
            }

            // Tab label defaults to the basename.
            set_tab_label (basename, tab, content.tab_name);

            // Compare with every other tab for same label
            for (int j = 0; j < tab_view.n_pages; j++) {
                var tab2 = (Adw.TabPage) tab_view.get_nth_page (j);
                unowned var content2 = (ViewContainer) tab2.child;
                if (content2 == content || content2.tab_name == Files.INVALID_TAB_NAME) {
                    continue;
                }

                var path2 = content2.location.get_path ();
                if (path2 == null) { // e.g. for uris like network://
                    continue;
                }
                var basename2 = Path.get_basename (path2);

                // Ignore content not named from the path
                if (!content2.tab_name.has_suffix (basename2)) {
                    continue;
                }

                if (basename2 == basename && path2 != path) {
                    set_tab_label (FileUtils.disambiguate_uri (path2, path), tab2, content2.tab_name);
                    set_tab_label (FileUtils.disambiguate_uri (path, path2), tab, content.tab_name);
                }
            }
        }

        return;
    }

    /* Just to append "as Administrator" when appropriate */
    private void set_tab_label (string label, Adw.TabPage tab, string? tooltip = null) {

        string lab = label;
        if (Files.is_admin ()) {
            lab += (" " + _("(as Administrator)"));
        }

        tab.title = lab;

        if (tooltip != null) {
            var tt = tooltip;
            if (Files.is_admin ()) {
                tt += (" " + _("(as Administrator)"));
            }

            tab.tooltip = Markup.escape_text (tt);
        }
    }

    private void move_content_to_new_window (ViewContainer view_container) {
        add_window (view_container.location, view_container.view_mode);
        remove_content (view_container);
    }

    public void remove_content (ViewContainer view_container) {
        for (int n = 0; n < tab_view.n_pages; n++) {
            var tab = tab_view.get_nth_page (n);
            if (tab.get_child () == view_container) {
                remove_tab (tab);
                return;
            }
        }
    }

    private void remove_tab (Adw.TabPage? tab) {
        if (tab != null) {
            /* Use Idle in case of rapid closing of multiple tabs during restore */
            Idle.add_full (Priority.LOW, () => {
                tab_view.close_page (tab);
                return GLib.Source.REMOVE;
            });
        }
    }

    private void add_window (GLib.File location = default_location, ViewMode mode = PREFERRED) {
        var new_window = new Window (marlin_app);
        new_window.add_tab.begin (location, real_mode (mode), false);
        new_window.present ();
    }

    private void undo_actions_set_insensitive () {
        GLib.SimpleAction action;
        action = get_action ("undo");
        action.set_enabled (false);
        action = get_action ("redo");
        action.set_enabled (false);
    }

    private void update_undo_actions () {
        GLib.SimpleAction action;
        action = get_action ("undo");
        action.set_enabled (undo_manager.can_undo ());
        action = get_action ("redo");
        action.set_enabled (undo_manager.can_redo ());
    }

    private void action_edit_path () {
        location_bar.enter_navigate_mode ();
    }

    private void action_bookmark (GLib.SimpleAction action, GLib.Variant? param) {
        var bookmark_list = BookmarkList.get_instance ();
        /* Note: Duplicate bookmarks will not be created by BookmarkList */
        unowned var selected_files = current_container.view.get_selected_files ();
        if (selected_files == null) {
            bookmark_list.insert_uri_at_end (current_container.location.get_uri (), "");
        } else if (selected_files.first ().next == null) {
            bookmark_list.insert_uri_at_end (selected_files.first ().data.uri, "");
        } // Ignore if more than one item selected
    }

    private void action_find (GLib.SimpleAction action, GLib.Variant? param) {
        /* Do not initiate search while slot is frozen e.g. during loading */
        if (current_container == null || current_container.is_frozen) {
            return;
        }

        if (param == null) {
            location_bar.enter_search_mode ("");
        } else {
            location_bar.enter_search_mode (param.get_string ());
        }
    }

    private bool adding_window = false;
    private void action_new_window (GLib.SimpleAction action, GLib.Variant? param) {
        /* Limit rate of adding new windows using the keyboard */
        if (adding_window) {
            return;
        } else {
            adding_window = true;
            add_window ();
            GLib.Timeout.add (500, () => {
                adding_window = false;
                return GLib.Source.REMOVE;
            });
        }
    }

    private void action_reload () {
        /* avoid spawning reload when key kept pressed */
        if (tab_view.selected_page.loading) {
            warning ("Too rapid reloading suppressed");
            return;
        }

        var slot = current_container.prepare_reload ();
        if (slot != null) {
            slot.reload (); // Initial reload request - will propagate to all alots showing same location
        }

        sidebar.reload ();
    }

    private void action_tabhistory_restore (SimpleAction action, GLib.Variant? parameter) {
        add_tab_by_uri.begin (parameter.get_string ());

        var menu = (Menu) tab_history_button.menu_model;
        for (var i = 0; i < menu.get_n_items (); i++) {
            if (parameter == menu.get_item_attribute_value (i, Menu.ATTRIBUTE_TARGET, VariantType.STRING)) {
                menu.remove (i);
                break;
            }
        }

        if (menu.get_n_items () == 0) {
            tab_history_button.menu_model = null;
        }
    }

    private void action_view_mode (GLib.SimpleAction action, GLib.Variant? param) {
        if (tab_view == null || current_container == null) { // can occur during startup
            return;
        }

        ViewMode mode = real_mode ((ViewMode)(param.get_uint32 ()));
        current_container.change_view_mode (mode);
        /* ViewContainer takes care of changing appearance */
    }

    private void action_back (SimpleAction action, Variant? param) {
        current_container.go_back (param.get_int32 ());
    }

    private void action_forward (SimpleAction action, Variant? param) {
        current_container.go_forward (param.get_int32 ());
    }

    private void action_go_to (GLib.SimpleAction action, GLib.Variant? param) {
        switch (param.get_string ()) {
            case "RECENT":
                uri_path_change_request (Files.RECENT_URI);
                break;

            case "HOME":
                uri_path_change_request ("file://" + PF.UserUtils.get_real_user_home ());
                break;

            case "TRASH":
                uri_path_change_request (Files.TRASH_URI);
                break;

            case "ROOT":
                uri_path_change_request (Files.ROOT_FS_URI);
                break;

            case "NETWORK":
                uri_path_change_request (Files.NETWORK_URI);
                break;

            case "SERVER":
                connect_to_server ();
                break;

            case "UP":
                current_container.go_up ();
                break;

            default:
                break;
        }
    }

    private void action_zoom (GLib.SimpleAction action, GLib.Variant? param) {
        if (current_container != null) {
            assert (current_container.view != null);
            switch (param.get_string ()) {
                case "ZOOM_IN":
                    current_container.view.zoom_in ();
                    break;

                case "ZOOM_OUT":
                    current_container.view.zoom_out ();
                    break;

                case "ZOOM_NORMAL":
                    current_container.view.zoom_normal ();
                    break;

                default:
                    break;
            }
        }
    }

    private void action_tab (GLib.SimpleAction action, GLib.Variant? param) {
        switch (param.get_string ()) {
            case "NEW":
                add_tab.begin (default_location, PREFERRED, false);
                break;

            case "CLOSE":
                remove_tab (tab_view.selected_page);
                break;

            case "NEXT":
                tab_view.select_next_page ();
                break;

            case "PREVIOUS":
                tab_view.select_previous_page ();
                break;

            case "TAB":
                add_tab.begin (current_container.location, current_container.view_mode, false);
                break;

            case "WINDOW":
                //Move current tab to a new window
                move_content_to_new_window (current_container);
                break;

            default:
                break;
        }
    }



    private void action_undo (GLib.SimpleAction action, GLib.Variant? param) {
        if (doing_undo_redo) { /* Guard against rapid pressing of Ctrl-Z */
            return;
        }
        before_undo_redo ();
        undo_manager.undo.begin (this, null, (obj, res) => {
            try {
                undo_manager.undo.end (res);
                after_undo_redo ();
            } catch (Error e) {
                critical (e.message);
            }
        });
    }

    private void action_redo (GLib.SimpleAction action, GLib.Variant? param) {
        if (doing_undo_redo) { /* Guard against rapid pressing of Ctrl-Shift-Z */
            return;
        }
        before_undo_redo ();
        undo_manager.redo.begin (this, null, (obj, res) => {
            try {
                undo_manager.redo.end (res);
                after_undo_redo ();
            } catch (Error e) {
                critical (e.message);
            }
        });
    }

    private void action_focus_sidebar () {
        sidebar.focus_sidebar ();
    }

    private void action_focus_current_container () {
        grab_focus ();
    }

    private void before_undo_redo () {
        doing_undo_redo = true;
        update_undo_actions ();
    }

    private void after_undo_redo () {
        if (current_container.slot.directory.is_recent) {
            ((GLib.ActionGroup) this).activate_action ("refresh", null);
        }

        doing_undo_redo = false;
    }

    private void connect_to_server () {
        var dialog = new PF.ConnectServerDialog (this);
        string server_uri = "";

        dialog.response.connect ((res) => {
            if (res == Gtk.ResponseType.OK) {
                server_uri = dialog.server_uri;
                if (server_uri != "") {
                    uri_path_change_request (dialog.server_uri, Files.OpenFlag.DEFAULT);
                }
            }

            dialog.destroy ();
        });

        dialog.present ();
    }


    private GLib.SimpleAction? get_action (string action_name) {
        return (GLib.SimpleAction?)(lookup_action (action_name));
    }

    private ViewMode real_mode (ViewMode mode) {
        switch (mode) {
            case ViewMode.ICON:
            case ViewMode.LIST:
            case ViewMode.MILLER_COLUMNS:
                return mode;

            case ViewMode.CURRENT:
                return current_container.view_mode;

            default:
                break;
        }

        return new Settings ("io.elementary.files.preferences").get_enum (
            "default-viewmode"
        );
    }

    public void quit () {
        save_geometries ();
        save_tabs ();

        // Prevent saved focused tab changing
        tab_view.notify["selected-page"].disconnect (change_tab);
        location_bar.cancel ();

        for (int i = 0; i < tab_view.n_pages; i++) {
            var tab_page = (Adw.TabPage) tab_view.get_nth_page (i);
            ((View.ViewContainer) tab_page.child).close ();
        }

        this.destroy ();
    }

    private void save_geometries () {
        if (!is_first_window) {
            return; //TODO Save all windows
        }

        var app_preferences = new Settings ("io.elementary.files.preferences");

        var sidebar_width = int.max (
            lside_pane.get_position (),
            app_preferences.get_int ("minimum-sidebar-width")
        );

        app_preferences.set_int ("sidebar-width", sidebar_width);

        if (maximized || fullscreened) {
            app_preferences.set_enum (
                "window-state", Files.WindowState.MAXIMIZED
            );
        } else {
            app_preferences.set_enum (
                "window-state", Files.WindowState.NORMAL
            );

            var toplevel = get_surface () as Gdk.Toplevel;
            if (toplevel == null || !(Gdk.ToplevelState.TILED in toplevel.state)) {
                int width, height;
                get_default_size (out width, out height);
                app_preferences.set ("window-size", "(ii)", width, height);
            }
        }
    }

    private void save_tabs () {
        /* Do not overwrite existing settings if history or restore-tabs is off
         * or is admin window */
        var app_preferences = new Settings ("io.elementary.files.preferences");
        if (
            !Files.Preferences.get_default ().remember_history ||
            !app_preferences.get_boolean ("restore-tabs") ||
            Files.is_admin ()
        ) {
            return;
        }

        VariantBuilder vb = new VariantBuilder (new VariantType ("a(uss)"));
        for (int i = 0; i < tab_view.n_pages; i++) {
            var tab = (Adw.TabPage) tab_view.get_nth_page (i);
            var view_container = (ViewContainer) tab.child;

            /* Do not save if "File does not exist" or "Does not belong to you" */
            if (!view_container.can_show_folder) {
                continue;
            }
            /* ViewContainer is responsible for returning valid uris */
            vb.add ("(uss)",
                    view_container.view_mode,
                    view_container.get_root_uri () ?? PF.UserUtils.get_real_user_home (),
                    view_container.get_tip_uri () ?? ""
                   );
        }

        app_preferences.set_value ("tab-info-list", vb.end ());
        save_active_tab_position ();
    }

    private void save_active_tab_position () {
        if (tab_view.selected_page == null) {
            return;
        }

        new Settings ("io.elementary.files.preferences").set_int (
            "active-tab-position",
            tab_view.get_page_position (tab_view.selected_page)
        );
    }

    private async uint restore_tabs () {
        /* Do not restore tabs more than once or if various conditions not met */
        var app_preferences = new Settings ("io.elementary.files.preferences");
        if (
            tabs_restored ||
            !is_first_window ||
            !Files.Preferences.get_default ().remember_history ||
            !app_preferences.get_boolean ("restore-tabs") ||
            Files.is_admin ()
        ) {
            return 0;
        } else {
            tabs_restored = true;
        }

        GLib.Variant tab_info_array = app_preferences.get_value ("tab-info-list");
        GLib.VariantIter iter = new GLib.VariantIter (tab_info_array);

        ViewMode mode = ViewMode.INVALID;
        string? root_uri = null;
        string? tip_uri = null;

        /* Changes of view and rendering of location bar are avoided while restoring tabs > 0
         * as this causes all sorts of problems */
        restoring_tabs = 0;

        while (iter.next ("(uss)", out mode, out root_uri, out tip_uri)) {
            if (mode < 0 || mode >= ViewMode.INVALID ||
                root_uri == null || root_uri == "" || tip_uri == null) {

                continue;
            }

            if (yield add_tab_by_uri (root_uri, mode)) {
                restoring_tabs++;
                var tab = tab_view.selected_page;
                if (mode == ViewMode.MILLER_COLUMNS && tab != null && tip_uri != root_uri) {
                    expand_columns ((ViewContainer) tab.child, tip_uri, root_uri);
                }
            } else {
                debug ("Failed to restore tab %s", root_uri);
            }

            mode = ViewMode.INVALID;
            root_uri = null;
            tip_uri = null;

            /* As loading is now asynchronous we do not need a delay here any longer */
        }

        /* We assume that the following code is reached before restoring tabs have finished loading. Tests
         * show this to be the case. */

        /* Don't attempt to set active tab position if no tabs were restored.*/
        if (restoring_tabs < 1) {
            return 0;
        }

        int active_tab_position = app_preferences.get_int ("active-tab-position");
        if (active_tab_position < 0 || active_tab_position >= restoring_tabs) {
            active_tab_position = 0;
        }

        string path = "";
        if (current_container != null) {
            path = current_container.get_tip_uri ();

            if (path == null || path == "") {
                path = current_container.get_root_uri ();
            }
        }

        return restoring_tabs;
    }

    private void expand_columns (ViewContainer container, string tip_uri, string unescaped_root_uri) {
        var unescaped_tip_uri = FileUtils.sanitize_path (tip_uri, null, true);

        if (unescaped_tip_uri == null) {
            warning ("Invalid tip uri for column view");
            return;
        }

        var tip_location = FileUtils.get_file_for_path (unescaped_tip_uri);
        var root_location = FileUtils.get_file_for_path (unescaped_root_uri);

        // If the root location no longer exists do not show the tab at all
        if (!root_location.query_exists ()) {
            warning ("Invalid root uri for column view");
            return;
        }

        // If the tip location no longer exists search up the tree for existing folder
        while (!tip_location.equal (root_location) && !tip_location.query_exists ()) {
            tip_location = tip_location.get_parent ();
            warning ("Invalid tip uri for column view - trying parent");
            if (tip_location == null) {
                tip_location = root_location.dup ();
            }
        }

        if (!tip_location.equal (root_location) && container.view != null) {
            container.view.user_path_change_request (tip_location, false);
        }
    }

    private void update_headerbar () {
        if (restoring_tabs > 0 || current_container == null) {
            return;
        }

        /* Update browser buttons */
        set_back_menu (current_container.get_go_back_path_list ());
        set_forward_menu (current_container.get_go_forward_path_list ());
        button_back.sensitive = current_container.can_go_back;
        button_forward.sensitive = (current_container.can_show_folder && current_container.can_go_forward);

        location_bar.set_display_path (current_container.uri);

        /* Update viewmode switch, action state and settings */
        var mode = current_container.view_mode;
        view_switcher.set_mode (mode);
        view_switcher.sensitive = current_container.can_show_folder;

        var view_mode_action = get_action ("view-mode");
        view_mode_action.set_enabled (current_container.can_show_folder);
        view_mode_action.change_state (new Variant.uint32 (mode));

        new Settings ("io.elementary.files.preferences").set_enum (
            "default-viewmode", mode
        );
    }

    private void set_back_menu (Gee.List<string> path_list) {
        /* Clear the back menu and re-add the correct entries. */
        var back_menu = new Menu ();
        for (int i = 0; i < path_list.size; i++) {
            var path = path_list.@get (i);
            var item = new MenuItem (
                FileUtils.sanitize_path (path, null, false),
                Action.print_detailed_name ("win.back", new Variant.int32 (i + 1))
            );
            back_menu.append_item (item);
        }

        button_back.menu = back_menu;
    }

    private void set_forward_menu (Gee.List<string> path_list) {
        /* Same for the forward menu */
        var forward_menu = new Menu ();
        for (int i = 0; i < path_list.size; i++) {
            var path = path_list.@get (i);
            var item = new MenuItem (
                FileUtils.sanitize_path (path, null, false),
                Action.print_detailed_name ("win.forward", new Variant.int32 (i + 1))
            );
            forward_menu.append_item (item);
        }

        button_forward.menu = forward_menu;
    }

    private void update_labels (string uri) {
        if (current_container != null) { /* Can happen during restore */
            title = current_container.tab_name; /* Not actually visible on elementaryos */
            sidebar.sync_uri (uri);
            /* Columns open folders without loading the slot anew */
            location_bar.set_display_path (uri);
        }
    }

    public void mount_removed (Mount mount) {
        debug ("Mount %s removed", mount.get_name ());
        GLib.File root = mount.get_root ();

        for (int i = 0; i < tab_view.n_pages; i++) {
            var view_container = (View.ViewContainer) (tab_view.get_nth_page (i).child);
            GLib.File location = view_container.location;

            if (location == null || location.has_prefix (root) || location.equal (root)) {
                if (view_container == current_container) {
                    view_container.focus_location (GLib.File.new_for_path (PF.UserUtils.get_real_user_home ()));
                } else {
                    remove_content (view_container);
                }
            }
        }
    }

    public void uri_path_change_request (string p, Files.OpenFlag flag = Files.OpenFlag.DEFAULT) {
        /* Make a sanitized file from the uri */
        var file = get_file_from_uri (p);
        if (file != null) {
            switch (flag) {
                case Files.OpenFlag.NEW_TAB:
                    add_tab.begin (file, current_container.view_mode, false);
                    break;
                case Files.OpenFlag.NEW_WINDOW:
                    add_window (file, current_container.view_mode);
                    break;
                default:
                    grab_focus ();
                    current_container.focus_location (file);
                    break;
            }
        } else {
            warning ("Cannot browse %s", p);
        }
    }

    /** Use this function to standardise how locations are generated from uris **/
    private GLib.File? get_file_from_uri (string uri) {
        string? current_uri = null;
        if (current_container != null && current_container.location != null) {
            current_uri = current_container.location.get_uri ();
        }

        string path = FileUtils.sanitize_path (uri, current_uri, true);
        if (path.length > 0) {
            return GLib.File.new_for_uri (FileUtils.escape_uri (path));
        } else {
            return null;
        }
    }

    public new void grab_focus () {
        if (current_container != null) {
            current_container.grab_focus ();
        }
    }
}
