/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * SPDX-FileCopyrightText: 2021 elementary, Inc. (https://elementary.io)
 *                         2026 Oculus Desktop
 */

[DBus (name = "org.freedesktop.impl.portal.Request")]
public interface Xdp.Request : Object {
    public abstract void close () throws DBusError, IOError;
}

/* The file open and save dialog: Files' sidebar, location bar and views, with buttons to accept or cancel */
public class Files.View.ChooserWindow : Gtk.ApplicationWindow, Files.View.ViewHost, Xdp.Request {
    public signal void response (Gtk.ResponseType response);

    public string parent_window { get; construct; }
    public Gtk.FileChooserAction action { get; construct; }
    public bool read_only { get; set; default = false; }

    public string accept_label {
        get {
            return accept_button.label;
        }

        set {
            accept_button.label = value;
        }
    }

    public bool select_multiple {
        get {
            return options.multiple;
        }

        set {
            options.multiple = value;
        }
    }

    public Gtk.FileFilter? filter {
        get {
            return options.filter;
        }

        set {
            var index = value != null ? filter_index (value.get_filter_name ()) : -1;
            if (index >= 0) {
                filter_box.selected = index;
                options.filter = filters[index];
            } else if (value != null) {
                options.filter = value;
            }
        }
    }

    private Settings settings;
    private Settings app_preferences;
    private Files.ChooserOptions options;

    private Chrome.ButtonWithMenu button_back;
    private Chrome.ButtonWithMenu button_forward;
    private Chrome.LocationBar location_bar;
    private Chrome.ViewSwitcher view_switcher;
    private Gtk.Button new_folder_button;
    private Sidebar.SidebarWindow sidebar;
    private Gtk.Paned paned;
    private Gtk.Box content_box;
    private Gtk.Button accept_button;
    private Gtk.DropDown filter_box;
    private Gtk.StringList filter_names;
    private Gtk.Entry? entry = null;
    private Gtk.Box choices_box;

    private ViewContainer? container = null;
    private Gtk.FileFilter[] filters = {};

    private GLib.File? start_folder = null;
    private GLib.File? start_file = null;
    private string[] chosen_uris = {};
    private bool loaded_once = false;
    private bool closed = false;
    private Gtk.CheckButton? read_only_check = null;
    private GLib.File? wanted_file = null;
    private uint wanted_id = 0;
    private int wanted_tries = 0;

    private uint register_id = 0;
    private DBusConnection? dbus_connection = null;

    private const GLib.ActionEntry [] WIN_ENTRIES = {
        {"back", action_back, "i"},
        {"forward", action_forward, "i"},
        {"refresh", action_reload},
        {"bookmark", action_bookmark},
        {"find", action_find, "s"},
        {"edit-path", action_edit_path},
        {"go-to", action_go_to, "s"},
        {"zoom", action_zoom, "s"},
        {"new-folder", action_new_folder},
        {"focus-sidebar", action_focus_sidebar},
        {"focus-current-container", action_focus_current_container}
    };

    public ChooserWindow (Gtk.FileChooserAction action, string parent_window, string title) {
        Object (
            application: (Gtk.Application) GLib.Application.get_default (),
            action: action,
            parent_window: parent_window,
            title: title
        );
    }

    construct {
        settings = new Settings ("io.elementary.files.file-chooser");
        app_preferences = new Settings ("io.elementary.files.preferences");

        options = new Files.ChooserOptions () {
            directories = action == Gtk.FileChooserAction.SELECT_FOLDER
        };

        add_action_entries (WIN_ENTRIES, this);
        add_action (app_preferences.create_action ("show-hiddenfiles"));
        add_action (app_preferences.create_action ("show-local-thumbnails"));
        add_action (app_preferences.create_action ("show-remote-thumbnails"));
        add_action (app_preferences.create_action ("singleclick-select"));
        add_action (app_preferences.create_action ("sort-directories-first"));

        var view_mode_action = new SimpleAction.stateful (
            "view-mode", VariantType.UINT32, new Variant.uint32 (preferred_view_mode ())
        );
        view_mode_action.activate.connect (on_view_mode_activated);
        add_action (view_mode_action);

        set_accels ();
        build_window ();

        options.activated.connect (accept);
        options.selection_changed.connect (on_selection_changed);
        options.notify["filter"].connect (rebuild_view);

        int width, height;
        settings.get ("window-size", "(ii)", out width, out height);
        default_width = width;
        default_height = height;
        modal = true;

        /* The parent is set once there is a window on screen to set it for */
        map.connect (on_mapped);
        close_request.connect (on_close_request);
    }

    private void on_mapped () {
        if (parent_window != "") {
            var parent = ExternalWindow.from_handle (parent_window);
            if (parent != null) {
                parent.set_parent_of (get_surface ());
            }
        }
    }

    private bool on_close_request () {
        response (Gtk.ResponseType.DELETE_EVENT);
        return true;
    }

    private void set_accels () {
        var app = (Gtk.Application) GLib.Application.get_default ();
        app.set_accels_for_action ("win.bookmark", {"<Ctrl>D"});
        app.set_accels_for_action ("win.find::", {"<Ctrl>F"});
        app.set_accels_for_action ("win.edit-path", {"<Ctrl>L"});
        for (uint i = 0; i < 3; i++) {
            app.set_accels_for_action (
                GLib.Action.print_detailed_name ("win.view-mode", new Variant.uint32 (i)),
                {"<Ctrl>%u".printf (i + 1)}
            );
        }

        app.set_accels_for_action ("win.zoom::ZOOM_IN", {"<Ctrl>plus", "<Ctrl>equal"});
        app.set_accels_for_action ("win.zoom::ZOOM_OUT", {"<Ctrl>minus"});
        app.set_accels_for_action ("win.zoom::ZOOM_NORMAL", {"<Ctrl>0"});
        app.set_accels_for_action ("win.show-hiddenfiles", {"<Ctrl>H"});
        app.set_accels_for_action ("win.refresh", {"<Ctrl>R", "F5"});
        app.set_accels_for_action ("win.go-to::HOME", {"<Alt>Home"});
        app.set_accels_for_action ("win.go-to::RECENT", {"<Alt>R"});
        app.set_accels_for_action ("win.go-to::SERVER", {"<Alt>C"});
        app.set_accels_for_action ("win.go-to::UP", {"<Alt>Up"});

        if (Gtk.Widget.get_default_direction () == Gtk.TextDirection.RTL) {
            app.set_accels_for_action ("win.focus-sidebar", {"<Ctrl><Alt>Right"});
            app.set_accels_for_action ("win.focus-current-container", {"<Ctrl><Alt>Left"});
            app.set_accels_for_action ("win.forward(1)", {"<Alt>Right", "XF86Forward"});
        } else {
            app.set_accels_for_action ("win.focus-sidebar", {"<Ctrl><Alt>Left"});
            app.set_accels_for_action ("win.focus-current-container", {"<Ctrl><Alt>Right"});
            app.set_accels_for_action ("win.back(1)", {"<Alt>Left", "XF86Back"});
        }
    }

    private void build_window () {
        button_back = new Chrome.ButtonWithMenu ("go-previous-symbolic") {
            sensitive = false,
            tooltip_markup = Granite.markup_accel_tooltip ({"<Alt>Left"}, _("Previous"))
        };
        button_back.add_css_class ("flat");
        button_back.add_css_class ("large-icons");
        button_back.slow_press.connect (on_back_pressed);

        button_forward = new Chrome.ButtonWithMenu ("go-next-symbolic") {
            sensitive = false,
            tooltip_markup = Granite.markup_accel_tooltip ({"<Alt>Right"}, _("Next"))
        };
        button_forward.add_css_class ("flat");
        button_forward.add_css_class ("large-icons");
        button_forward.slow_press.connect (on_forward_pressed);

        view_switcher = new Chrome.ViewSwitcher ((SimpleAction) lookup_action ("view-mode")) {
            margin_end = 12
        };

        location_bar = new Chrome.LocationBar () {
            in_chooser = true
        };

        new_folder_button = new Gtk.Button () {
            child = new Gtk.Image.from_icon_name ("folder-new") { pixel_size = 24 },
            has_frame = false,
            action_name = "win.new-folder",
            tooltip_text = _("New Folder")
        };

        var menu = new Menu ();
        menu.append (_("Show Hidden Files"), "win.show-hiddenfiles");
        menu.append (_("Sort Folders before Files"), "win.sort-directories-first");

        var zoom_section = new Menu ();
        zoom_section.append (_("Zoom In"), "win.zoom::ZOOM_IN");
        zoom_section.append (_("Zoom Out"), "win.zoom::ZOOM_OUT");
        zoom_section.append (_("Default Zoom"), "win.zoom::ZOOM_NORMAL");
        menu.append_section (null, zoom_section);

        var menu_button = new Gtk.MenuButton () {
            child = new Gtk.Image.from_icon_name ("open-menu") { pixel_size = 24 },
            has_frame = false,
            menu_model = menu,
            tooltip_text = _("Menu")
        };

        /* A dialog has no close button: Cancel closes it */
        var header = new Gtk.HeaderBar () {
            title_widget = location_bar,
            show_title_buttons = false
        };
        header.pack_start (button_back);
        header.pack_start (button_forward);
        header.pack_start (view_switcher);
        header.pack_end (menu_button);
        header.pack_end (new_folder_button);
        set_titlebar (header);

        sidebar = new Sidebar.SidebarWindow ();
        free_space_change.connect (sidebar.on_free_space_change);

        content_box = new Gtk.Box (VERTICAL, 0);

        var sidebar_width = settings.get_int ("sidebar-width");
        paned = new Gtk.Paned (HORIZONTAL) {
            hexpand = true,
            vexpand = true,
            position = sidebar_width > 0 ? sidebar_width : app_preferences.get_int ("sidebar-width"),
            start_child = sidebar,
            end_child = content_box,
            resize_start_child = false,
            shrink_start_child = false,
            resize_end_child = true,
            shrink_end_child = false
        };

        choices_box = new Gtk.Box (HORIZONTAL, 12) {
            margin_start = 6,
            margin_end = 6,
            margin_top = 6,
            visible = false
        };

        filter_names = new Gtk.StringList (null);
        filter_box = new Gtk.DropDown (filter_names, null) {
            visible = false,
            valign = CENTER
        };
        filter_box.notify["selected"].connect (on_filter_selected);

        var cancel_button = new Gtk.Button.with_label (_("Cancel"));
        cancel_button.clicked.connect (() => response (Gtk.ResponseType.CANCEL));

        accept_button = new Gtk.Button () {
            use_underline = true,
            sensitive = false
        };
        accept_button.add_css_class ("suggested-action");
        accept_button.add_css_class ("suggested"); /* Granite's name for it */
        accept_button.clicked.connect (accept);

        var buttons = new Gtk.Box (HORIZONTAL, 6) {
            homogeneous = true
        };
        buttons.append (cancel_button);
        buttons.append (accept_button);

        var action_box = new Gtk.Box (HORIZONTAL, 6) {
            margin_start = 6,
            margin_end = 6,
            margin_top = 6,
            margin_bottom = 6
        };

        if (action == Gtk.FileChooserAction.OPEN) {
            read_only_check = new Gtk.CheckButton.with_label (_("Open File as Read Only"));
            options.notify["multiple"].connect (on_multiple_changed);
            read_only_check.bind_property ("active", this, "read-only");
            action_box.append (read_only_check);
        } else if (action == Gtk.FileChooserAction.SAVE) {
            entry = new Gtk.Entry () {
                hexpand = true,
                placeholder_text = _("Enter new filename")
            };
            entry.changed.connect (update_accept_button);
            entry.activate.connect (accept);
            action_box.append (entry);
        }

        /* Filter and buttons stay at the end, whatever else is in the row */
        var end_box = new Gtk.Box (HORIZONTAL, 6) {
            halign = END,
            hexpand = entry == null
        };
        end_box.append (filter_box);
        end_box.append (buttons);
        action_box.append (end_box);

        var box = new Gtk.Box (VERTICAL, 0);
        box.append (paned);
        box.append (new Gtk.Separator (HORIZONTAL));
        box.append (choices_box);
        box.append (action_box);
        child = box;

        location_bar.file_chosen.connect (on_file_chosen);
        location_bar.path_change_request.connect (on_location_path_change_request);
        location_bar.focus_file_request.connect (on_location_focus_file_request);

        sidebar.request_focus.connect (on_sidebar_request_focus);
        sidebar.sync_needed.connect (on_sidebar_sync_needed);
        sidebar.path_change_request.connect (uri_path_change_request);

        /* As in Files, typing in the view starts a search */
        var typing = new Gtk.EventControllerKey () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        typing.key_pressed.connect (on_typing);
        ((Gtk.Widget) this).add_controller (typing);

        /* Escape closes the dialog, unless what has the keyboard uses it itself */
        var escape = new Gtk.EventControllerKey ();
        escape.key_pressed.connect (on_escape);
        ((Gtk.Widget) this).add_controller (escape);
    }

    private void on_back_pressed () {
        ((GLib.ActionGroup) this).activate_action ("back", new Variant.int32 (1));
    }

    private void on_forward_pressed () {
        ((GLib.ActionGroup) this).activate_action ("forward", new Variant.int32 (1));
    }

    private void on_filter_selected () {
        var index = filter_box.selected;
        if (index < filters.length) {
            options.filter = filters[index];
        }
    }

    private void on_multiple_changed () {
        read_only_check.label = options.multiple ? _("Open Files as Read Only") : _("Open File as Read Only");
    }

    /* An activated search result is selected, then accepted once its folder has loaded */
    private void on_file_chosen (GLib.File file) {
        if (container == null) {
            return;
        }

        container.focus_location (file);
        wanted_file = file;
        wanted_tries = 0;
        if (wanted_id == 0) {
            wanted_id = Timeout.add (100, accept_wanted);
        }
    }

    private bool accept_wanted () {
        if (closed || wanted_tries++ > 50) {
            wanted_id = 0;
            return Source.REMOVE;
        }

        unowned var selected = selection ();
        if (selected != null && selected.data.location.equal (wanted_file)) {
            wanted_id = 0;
            accept_button.sensitive = true;
            accept ();
            return Source.REMOVE;
        }

        return Source.CONTINUE;
    }

    private void on_location_path_change_request (string path, Files.OpenFlag flag) {
        if (container != null) {
            container.is_frozen = false;
            Idle.add (() => {
                uri_path_change_request (path, flag);
                return Source.REMOVE;
            });
        }
    }

    private void on_location_focus_file_request (GLib.File? location) {
        if (container != null) {
            container.focus_location_if_in_current_directory (location, true);
        }
    }

    private bool on_sidebar_request_focus () {
        return container != null && !container.locked_focus && !location_bar.editing;
    }

    private void on_sidebar_sync_needed () {
        if (container != null) {
            sidebar.sync_uri (container.uri);
        }
    }

    private bool on_typing (uint keyval, uint keycode, Gdk.ModifierType state) {
        var focus = get_focus ();
        if (container != null && !container.locked_focus && focus != null && focus.is_ancestor (container)) {
            var mods = state & Gtk.accelerator_get_default_mod_mask ();
            /* The views keep Escape to themselves, so it is taken before they see it. A name being typed and an open
             * menu still use it. */
            if (keyval == Gdk.Key.Escape && mods == 0 && !(focus is Gtk.Text || focus is Gtk.TextView) &&
                focus.get_ancestor (typeof (Gtk.Popover)) == null) {

                response (Gtk.ResponseType.DELETE_EVENT);
                return Gdk.EVENT_STOP;
            }

            if (mods == 0 || mods == Gdk.ModifierType.SHIFT_MASK) {
                var uc = (unichar) Gdk.keyval_to_unicode (keyval);
                if (uc.isprint () && !uc.isspace ()) {
                    ((GLib.ActionGroup) this).activate_action ("find", new Variant.string (uc.to_string ()));
                    return Gdk.EVENT_STOP;
                }
            }
        }

        return Gdk.EVENT_PROPAGATE;
    }

    private bool on_escape (uint keyval, uint keycode, Gdk.ModifierType state) {
        if (keyval == Gdk.Key.Escape) {
            response (Gtk.ResponseType.DELETE_EVENT);
            return Gdk.EVENT_STOP;
        }

        return Gdk.EVENT_PROPAGATE;
    }

    /* The view is made when the dialog is first shown, once the caller has set every option */
    protected override void show () {
        if (container == null && !closed) {
            create_view ();
        }

        base.show ();
    }

    private ViewMode preferred_view_mode () {
        /* Until one is picked in a dialog, follow the view that Files uses */
        if (settings.get_user_value ("view-mode") == null) {
            return (ViewMode) app_preferences.get_enum ("default-viewmode");
        }

        return (ViewMode) settings.get_enum ("view-mode");
    }

    private void create_view () {
        var folder = start_folder;
        if (folder == null) {
            var last = settings.get_string ("last-folder-uri");
            if (last != "") {
                folder = GLib.File.new_for_uri (last);
                /* Only local folders are checked, so that an unreachable server does not hold the dialog up */
                if (folder.is_native () && !folder.query_exists ()) {
                    folder = null;
                }
            }
        }

        if (folder == null) {
            folder = GLib.File.new_for_path (PF.UserUtils.get_real_user_home ());
        }

        container = new ViewContainer.for_chooser (options) {
            hexpand = true,
            vexpand = true
        };

        var mode = preferred_view_mode ();
        if (start_file != null) {
            container.add_view (mode, folder, {start_file});
        } else {
            container.add_view (mode, folder);
        }

        content_box.append (container);
        connect_content_signals (container);
        container.window = this;
        container.set_active_state (true, false);
        view_switcher.set_mode (mode);

        if (filters.length > 0) {
            filter_box.visible = true;
        }

        choices_box.visible = choices_box.get_first_child () != null;

        update_accept_button ();
    }

    private void on_view_mode_activated (SimpleAction view_mode_action, Variant? param) {
        var mode = (ViewMode) param.get_uint32 ();
        if (container == null || mode == container.view_mode) {
            return;
        }

        view_mode_action.set_state (param);
        settings.set_enum ("view-mode", mode);
        container.change_view_mode (mode);
        view_switcher.set_mode (mode);
    }

    /* Lists the current folder again after the filter changes */
    private void rebuild_view () {
        if (container != null) {
            var mode = container.view_mode;
            container.view_mode = ViewMode.INVALID;
            container.change_view_mode (mode);
        }
    }

    private void focus_view () {
        if (container != null) {
            container.grab_focus ();
        }
    }

    private unowned GLib.List<Files.File>? selection () {
        if (container == null || container.view == null) {
            return null;
        }

        return container.view.get_selected_files ();
    }

    private void on_selection_changed () {
        if (entry != null) {
            unowned var files = selection ();
            if (files != null && files.next == null && !files.data.is_folder ()) {
                entry.text = files.data.basename;
            }
        }

        update_accept_button ();
    }

    /* The folders and files that pressing the accept button would choose */
    private GLib.File[] candidates () {
        GLib.File[] result = {};
        if (container == null || container.location == null) {
            return result;
        }

        foreach (unowned var file in selection ()) {
            if (file.is_folder () == options.directories) {
                /* Recent files are listed under their own scheme; give the app the real one */
                result += container.location.has_uri_scheme ("recent") ?
                          GLib.File.new_for_uri (file.get_display_target_uri ()) : file.get_target_location ();
            }
        }

        if (result.length == 0 && options.directories) {
            result += container.location;
        }

        return result;
    }

    private void update_accept_button () {
        if (entry != null) {
            accept_button.sensitive = entry.text != "" && container != null && container.location != null &&
                                      container.location.get_path () != null;
            return;
        }

        unowned var files = selection ();
        /* A single selected folder is opened by the button, as by a double-click */
        if (!options.directories && files != null && files.next == null && files.data.is_folder ()) {
            accept_button.sensitive = true;
            return;
        }

        var found = candidates ();
        accept_button.sensitive = found.length > 0 && found[0].get_path () != null;
    }

    private void accept () {
        if (container == null || !accept_button.sensitive) {
            return;
        }

        GLib.File[] files = {};
        if (entry != null) {
            var text = entry.text;
            GLib.File file;
            if (text.has_prefix ("~/")) {
                file = GLib.File.new_for_path (PF.UserUtils.get_real_user_home ()).resolve_relative_path (text.substring (2));
            } else {
                file = container.location.resolve_relative_path (text);
            }

            /* Naming a folder goes to it */
            if (file.query_file_type (FileQueryInfoFlags.NONE) == FileType.DIRECTORY) {
                entry.text = "";
                container.focus_location (file);
                return;
            }

            files += file;
        } else {
            unowned var selected = selection ();
            if (!options.directories && selected != null && selected.next == null && selected.data.is_folder ()) {
                container.focus_location (selected.data.get_target_location ());
                return;
            }

            files = candidates ();
        }

        chosen_uris = {};
        foreach (unowned var file in files) {
            chosen_uris += to_local_uri (file);
        }

        if (chosen_uris.length > 0) {
            response (Gtk.ResponseType.OK);
        }
    }

    public void set_current_folder (string? uri) {
        if (uri != null && uri != "") {
            start_folder = GLib.File.new_for_uri (FileUtils.escape_uri (uri));
        }
    }

    public void set_current_name (string text) {
        if (entry != null) {
            entry.text = text;
        }
    }

    /* Starts in the folder of an existing file, with that file selected */
    public void set_uri (string uri) {
        start_file = GLib.File.new_for_uri (FileUtils.escape_uri (uri));
        start_folder = start_file.get_parent ();
        set_current_name (start_file.get_basename ());
    }

    /* Apps (especially sandboxed ones) can only use local files, so locations on GVfs mounts are returned as their
     * FUSE path (gvfs-fuse), which the portal exposes through the document portal. Locations without a local path are
     * returned unchanged. */
    private static string to_local_uri (GLib.File file) {
        if (!file.is_native ()) {
            var path = file.get_path ();
            if (path != null) {
                /* Not File.new_for_path (): GVfs maps FUSE paths straight back to their mount's URI */
                try {
                    return GLib.Filename.to_uri (path, null);
                } catch (Error e) {
                    warning ("Could not convert %s to a URI: %s", path, e.message);
                }
            }
        }

        return file.get_uri ();
    }

    public string get_uri () {
        return chosen_uris.length > 0 ? chosen_uris[0] : "";
    }

    public string[] get_uris () {
        return chosen_uris;
    }

    public GLib.File get_file () {
        return GLib.File.new_for_uri (get_uri ());
    }

    public void add_choice (FileChooserChoice choice) {
        choices_box.append (choice);
    }

    public Variant[] get_choices () {
        Variant[] choices = {};

        for (var child = choices_box.get_first_child (); child != null; child = child.get_next_sibling ()) {
            unowned var c = (FileChooserChoice) child;
            choices += new Variant ("(ss)", c.name, c.selected);
        }

        return choices;
    }

    public void add_filter (Gtk.FileFilter filter) {
        var name = filter.get_filter_name ();
        if (filter_index (name) >= 0) {
            return;
        }

        filters += filter;
        filter_names.append (name);
        if (options.filter == null) {
            options.filter = filter;
        }
    }

    private int filter_index (string? name) {
        for (int i = 0; i < filters.length; i++) {
            if (filters[i].get_filter_name () == name) {
                return i;
            }
        }

        return -1;
    }

    public new void close () throws DBusError, IOError {
        response (Gtk.ResponseType.DELETE_EVENT);
    }

    public bool register_object (DBusConnection connection, ObjectPath handle) {
        dbus_connection = connection;
        try {
            register_id = connection.register_object<Xdp.Request> (handle, this);
        } catch (Error e) {
            critical (e.message);
            return false;
        }

        return true;
    }

    public new void destroy () {
        if (!closed) {
            closed = true;

            int w, h;
            get_default_size (out w, out h);
            settings.set ("window-size", "(ii)", w, h);
            settings.set_int ("sidebar-width", paned.position);

            if (wanted_id != 0) {
                Source.remove (wanted_id);
                wanted_id = 0;
            }

            if (container != null) {
                if (container.location != null) {
                    settings.set_string ("last-folder-uri", container.location.get_uri ());
                }

                container.close ();
            }

            if (register_id != 0 && dbus_connection != null) {
                dbus_connection.unregister_object (register_id);
            }
        }

        base.destroy ();
    }

    /* ViewHost */
    public void connect_content_signals (ViewContainer content) {
        content.loading.connect (on_content_loading);
        content.active.connect (update_header);
    }

    public void disconnect_content_signals (ViewContainer content) {
        content.loading.disconnect (on_content_loading);
        content.active.disconnect (update_header);
    }

    private void on_content_loading (ViewContainer content, bool is_loading) {
        update_header ();

        if (!is_loading && !loaded_once) {
            loaded_once = true;
            if (entry != null) {
                /* The view takes the focus as it loads; a save starts with the name, less its extension */
                Timeout.add (100, () => {
                    entry.grab_focus ();
                    var dot = entry.text.last_index_of_char ('.');
                    if (dot > 0) {
                        entry.select_region (0, entry.text.char_count (dot));
                    }

                    return Source.REMOVE;
                });
            }
        }
    }

    private void update_header () {
        if (container == null) {
            return;
        }

        button_back.menu = history_menu (container.get_go_back_path_list (), "win.back");
        button_forward.menu = history_menu (container.get_go_forward_path_list (), "win.forward");
        button_back.sensitive = container.can_go_back;
        button_forward.sensitive = container.can_show_folder && container.can_go_forward;
        location_bar.set_display_path (container.uri);
        sidebar.sync_uri (container.uri);
        ((SimpleAction) lookup_action ("new-folder")).set_enabled (
            container.can_show_folder && container.location.get_path () != null
        );
        update_accept_button ();
    }

    private Menu history_menu (Gee.List<string> paths, string action_name) {
        var menu = new Menu ();
        for (int i = 0; i < paths.size; i++) {
            menu.append_item (new MenuItem (
                FileUtils.sanitize_path (paths.@get (i), null, false),
                Action.print_detailed_name (action_name, new Variant.int32 (i + 1))
            ));
        }

        return menu;
    }

    public void remove_content (ViewContainer view_container) {
        view_container.focus_location (GLib.File.new_for_path (PF.UserUtils.get_real_user_home ()));
    }

    public void uri_path_change_request (string uri, Files.OpenFlag flag = Files.OpenFlag.DEFAULT) {
        if (container == null) {
            return;
        }

        var current = container.location != null ? container.location.get_uri () : null;
        var path = FileUtils.sanitize_path (uri, current, true);
        if (path.length > 0) {
            focus_view ();
            container.focus_location (GLib.File.new_for_uri (FileUtils.escape_uri (path)));
        }
    }

    public void mount_removed (Mount mount) {
        var root = mount.get_root ();
        if (container != null && (container.location.equal (root) || container.location.has_prefix (root))) {
            remove_content (container);
        }
    }

    /* Actions */
    private void action_back (SimpleAction action, Variant? param) {
        if (container != null) {
            container.go_back (param.get_int32 ());
        }
    }

    private void action_forward (SimpleAction action, Variant? param) {
        if (container != null) {
            container.go_forward (param.get_int32 ());
        }
    }

    private void action_reload () {
        if (container != null && !container.is_loading) {
            var slot = container.prepare_reload ();
            if (slot != null) {
                slot.reload ();
            }

            sidebar.reload ();
        }
    }

    private void action_bookmark () {
        unowned var files = selection ();
        if (files == null) {
            BookmarkList.get_instance ().insert_uri_at_end (container.location.get_uri (), "");
        } else if (files.next == null) {
            BookmarkList.get_instance ().insert_uri_at_end (files.data.uri, "");
        }
    }

    private void action_find (SimpleAction action, Variant? param) {
        if (container != null && !container.is_frozen) {
            location_bar.enter_search_mode (param.get_string ());
        }
    }

    private void action_edit_path () {
        location_bar.enter_navigate_mode ();
    }

    private void action_go_to (SimpleAction action, Variant? param) {
        switch (param.get_string ()) {
            case "RECENT":
                uri_path_change_request (Files.RECENT_URI);
                break;

            case "HOME":
                uri_path_change_request ("file://" + PF.UserUtils.get_real_user_home ());
                break;

            case "SERVER":
                var dialog = new PF.ConnectServerDialog (this);
                dialog.response.connect ((res) => {
                    if (res == Gtk.ResponseType.OK && dialog.server_uri != "") {
                        uri_path_change_request (dialog.server_uri);
                    }

                    dialog.destroy ();
                });
                dialog.present ();
                break;

            case "UP":
                if (container != null) {
                    container.go_up ();
                }

                break;

            default:
                break;
        }
    }

    private void action_zoom (SimpleAction action, Variant? param) {
        if (container == null || container.view == null) {
            return;
        }

        switch (param.get_string ()) {
            case "ZOOM_IN":
                container.view.zoom_in ();
                break;

            case "ZOOM_OUT":
                container.view.zoom_out ();
                break;

            default:
                container.view.zoom_normal ();
                break;
        }
    }

    private void action_new_folder () {
        if (container != null && container.can_show_folder) {
            var slot = (View.Slot) container.slot;
            slot.get_directory_view ().new_folder ();
        }
    }

    private void action_focus_sidebar () {
        sidebar.focus_sidebar ();
    }

    private void action_focus_current_container () {
        focus_view ();
    }
}
