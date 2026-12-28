/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2015-2020 elementary LLC <https://elementary.io>
 *                         2026 Oculus Desktop Project
 *
 * Authors : Jeremy Wootten <jeremywootten@gmail.com>
 */

/**
 * What the three views of a folder do with files. The view itself is a Marble.FileView, which each subclass makes.
 */
public abstract class Files.AbstractDirectoryView : Gtk.Box {
    private const int SPRING_MS = 1000;

    private const GLib.ActionEntry [] SELECTION_ENTRIES = {
        {"open", on_selection_action_open_executable},
        {"open-with-app", on_selection_action_open_with_app, "u"},
        {"open-with-default", on_selection_action_open_with_default},
        {"open-with-other-app", on_selection_action_open_with_other_app},
        {"rename", on_selection_action_rename},
        {"view-in-location", on_selection_action_view_in_location},
        {"forget", on_selection_action_forget},
        {"cut", on_selection_action_cut},
        {"trash", on_selection_action_trash},
        {"delete", on_selection_action_delete},
        {"restore", on_selection_action_restore},
        {"invert-selection", invert_selection}
    };

    private const GLib.ActionEntry [] BACKGROUND_ENTRIES = {
        {"new", on_background_action_new, "s"},
        {"create-from", on_background_action_create_from, "s"},
        {"sort-by", on_background_action_sort_by_changed, "s", "'name'"},
        {"reverse", on_background_action_reverse_changed, null, "false"}
    };

    private const GLib.ActionEntry [] COMMON_ENTRIES = {
        {"copy", on_common_action_copy},
        {"paste-into", on_common_action_paste_into},
        {"paste", on_common_action_paste},
        {"open-in", on_common_action_open_in, "i"},
        {"bookmark", on_common_action_bookmark},
        {"properties", on_common_action_properties},
        {"copy-link", on_common_action_copy_link},
        {"select-all", toggle_select_all},
        {"set-wallpaper", action_set_wallpaper}
    };

    public GLib.SimpleActionGroup common_actions { get; private set; }
    public GLib.SimpleActionGroup selection_actions { get; private set; }
    public GLib.SimpleActionGroup background_actions { get; private set; }

    public signal void path_change_request (GLib.File location, Files.OpenFlag flag, bool new_root);
    public signal void selection_changed (GLib.List<Files.File> files);

    private static Settings app_settings;
    private static DndHandler dnd_handler = new DndHandler ();

    public unowned View.Slot slot { get; private set; } // Unowned, else a cycle stops destruction
    public Files.ListModel model { get; private set; }
    public Marble.FileView view { get; private set; }

    public bool in_recent { get; private set; default = false; }
    public bool in_trash { get; private set; default = false; }
    public bool in_network_root { get; private set; default = false; }
    public bool is_writable { get; private set; default = false; }
    public bool all_selected { get; private set; default = false; }
    public GLib.List<GLib.AppInfo> open_with_apps;
    public GLib.AppInfo? default_app;

    public unowned ClipboardManager clipboard { get; private set; }
    private Files.ContextMenu? context_menu = null;
    private unowned Gtk.RecentManager recent;
    private Gtk.Overlay overlay;
    private Gtk.Label no_files_label;
    private Gtk.Label hidden_label;
    private Gtk.Button hidden_button;
    private Thumbnailer thumbnailer;
    private int thumbnail_request = -1;
    private uint thumbnail_source_id = 0;
    private uint add_remove_file_timeout_id = 0;
    private uint no_files_label_timeout_id = 0;
    private uint set_cursor_timeout_id = 0;
    private uint selection_idle_id = 0;
    private uint spring_id = 0;
    private uint rename_id = 0;
    private bool signal_free_space_change = false;
    private bool should_thumbnail = true;
    private bool is_closed = false;
    private bool frozen_model = false;
    private bool loading = true;

    private GLib.List<Files.File> selected_files = null;
    private bool selected_files_invalid = true;
    private GLib.List<GLib.File> pending_select = null;
    private GLib.File? pending_focus = null;
    private Files.File[] added_files = {};

    /* What is being dragged from a view of this program, which a drop target is not told until the drop */
    private static GLib.List<GLib.File> dragged_files = null;
    private Files.File? drop_file = null;

    private bool _is_frozen = false;
    public bool is_frozen {
        get {
            return _is_frozen;
        }

        set {
            if (_is_frozen == value) {
                return;
            }

            _is_frozen = value;
            if (value) {
                action_set_enabled (selection_actions, "cut", false);
                action_set_enabled (common_actions, "copy", false);
                action_set_enabled (common_actions, "paste-into", false);
                action_set_enabled (common_actions, "paste", false);
            } else {
                update_menu_actions ();
            }
        }
    }

    /* A rename field of the view has the keyboard */
    public bool renaming {
        get {
            var root = get_root ();
            var focus = root != null ? root.get_focus () : null;
            /* A name that wraps, as under an icon, is edited in a Gtk.TextView */
            return focus != null && (focus is Gtk.Text || focus is Gtk.TextView) && focus.is_ancestor (this);
        }
    }

    protected unowned View.ViewHost? window {
        get {
            return slot.ctab.window;
        }
    }

    public unowned Files.ChooserOptions? chooser {
        get {
            return slot.ctab.chooser;
        }
    }

    static construct {
        app_settings = new Settings ("io.elementary.files.preferences");
    }

    protected AbstractDirectoryView (View.Slot _slot) {
        Object (orientation: Gtk.Orientation.VERTICAL);
        slot = _slot;
        hexpand = vexpand = true;

        var app = (Files.Application) GLib.Application.get_default ();
        clipboard = app.get_clipboard_manager ();
        recent = app.get_recent_manager ();
        app.set_accels_for_action ("common.select-all", {"<Ctrl>A"});
        app.set_accels_for_action ("selection.invert-selection", {"<Shift><Ctrl>A"});

        thumbnailer = Thumbnailer.get ();
        thumbnailer.finished.connect (on_thumbnailer_finished);

        model = new Files.ListModel ();
        if (chooser != null) {
            var options = chooser;
            model.set_visible_func ((file) => { return options.is_listed (file); });
            model.folders_only = options.directories;
        }

        set_up_menu_actions ();

        view = create_view ();
        view.hexpand = view.vexpand = true;
        overlay = new Gtk.Overlay () {
            child = view,
            hexpand = true,
            vexpand = true
        };
        overlay.add_overlay (create_empty_box ());
        append (overlay);

        view.activated.connect (on_activated);
        view.context_menu_requested.connect (on_context_menu_requested);
        view.middle_clicked.connect (on_middle_clicked);
        view.characters_typed.connect (on_characters_typed);
        view.renamed.connect (on_renamed);
        view.drag_requested.connect (on_drag_requested);
        view.drop_hover.connect (on_drop_hover);
        view.dropped.connect (on_dropped);
        view.set_drop_types (DndHandler.drop_types ());
        view.notify["zoom-level"].connect (on_view_zoom_changed);
        watch_scrolling (view);

        var keys = new Gtk.EventControllerKey () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        keys.key_pressed.connect (on_key_pressed);
        add_controller (keys);

        var click = new Gtk.GestureClick () { button = 0, propagation_phase = Gtk.PropagationPhase.CAPTURE };
        click.pressed.connect (on_pressed);
        add_controller (click);

        var drop_motion = new Gtk.DropControllerMotion ();
        drop_motion.leave.connect (on_drop_leave);
        add_controller (drop_motion);

        var prefs = Files.Preferences.get_default ();
        prefs.notify["show-hidden-files"].connect (on_show_hidden_files_changed);
        /* For the folders listed inside this one, and for later changes; a trash shows everything */
        model.show_hidden_files = prefs.show_hidden_files || slot.directory_to_show.is_trash;
        prefs.notify["date-format"].connect (on_dateformat_changed);
        /* "Double-click to Navigate" */
        app_settings.bind ("singleclick-select", view, "single-click-open",
                           SettingsBindFlags.GET | SettingsBindFlags.INVERT_BOOLEAN);
        app_settings.changed["show-remote-thumbnails"].connect (on_show_thumbnails_changed);
        app_settings.changed["show-local-thumbnails"].connect (on_show_thumbnails_changed);
        app_settings.changed["sort-directories-first"].connect (on_sort_directories_first_changed);

        set_folders_first (app_settings.get_boolean ("sort-directories-first"));
        model.sort_column_changed.connect (on_sort_column_changed);
        model.resorted.connect (on_resorted);
        model.items_changed.connect (on_items_changed);
        clipboard.changed.connect (on_clipboard_changed);

        freeze_model ();
        set_up_zoom_level ();
        connect_directory_handlers (slot.directory_to_show);
    }

    /** What the subclasses provide **/

    protected abstract Marble.FileView create_view ();
    public abstract GLib.Settings get_view_settings ();
    /* The Marble level of the smallest ZoomLevel: the two count from different sizes */
    protected virtual int zoom_offset () {
        return 0;
    }

    /* The selection of the folder the keyboard is in */
    public abstract Gtk.SelectionModel? selection_model { get; }

    /* Whether the view itself says that a folder is empty */
    protected virtual bool shows_empty_text {
        get {
            return false;
        }
    }

    protected virtual void set_folders_first (bool folders_first) {
        model.set_should_sort_directories_first (folders_first);
    }

    protected virtual void apply_sort (Files.ListModel.ColumnID column, Gtk.SortType order) {
        model.set_sort_column (column, order);
    }

    /* The folder that new files go in */
    public virtual unowned Files.Directory current_directory {
        get {
            return slot.directory_to_show;
        }
    }

    public virtual void focus_view () {
        view.child_focus (Gtk.DirectionType.TAB_FORWARD);

        /* A folder just shown may have no cell to take the keyboard until it is laid out, and the cell that took it
         * goes if the list is filled again. GTK then leaves the window with no focus, or gives it to the first button
         * of the header, and no key does anything in the folder. So it is watched for a moment. */
        if (focus_watch == 0) {
            focus_frames = 0;
            focus_watch = view.add_tick_callback (keep_focus);
        } else {
            focus_frames = 0;
        }
    }

    private uint focus_watch = 0;
    private int focus_frames = 0;

    private bool keep_focus (Gtk.Widget widget, Gdk.FrameClock clock) {
        var root = widget.get_root ();
        var focus = root != null ? root.get_focus () : null;
        var strayed = focus == null ||
                      (focus.get_ancestor (typeof (Gtk.HeaderBar)) != null && !(focus is Gtk.Text));

        if (root != null && strayed) {
            widget.child_focus (Gtk.DirectionType.TAB_FORWARD);
        } else if (focus == null || !focus.is_ancestor (widget)) {
            focus_frames = int.MAX - 1; // Something else was given the keyboard
        }

        if (++focus_frames < 15) {
            return Source.CONTINUE;
        }

        focus_watch = 0;
        return Source.REMOVE;
    }

    /* The folder shown where something is dropped on no item */
    protected virtual Files.File folder_at (double x, double y) {
        return current_directory.file;
    }

    /** Zoom **/

    private void set_up_zoom_level () {
        var settings = get_view_settings ();
        zoom_level = (ZoomLevel) settings.get_enum ("zoom-level");
        settings.changed["zoom-level"].connect (on_zoom_setting_changed);
    }

    private void on_zoom_setting_changed () {
        zoom_level = (ZoomLevel) get_view_settings ().get_enum ("zoom-level");
    }

    private void on_view_zoom_changed () {
        var settings = get_view_settings ();
        var level = view.zoom_level + zoom_offset ();
        var clamped = level.clamp (settings.get_enum ("minimum-zoom-level"), settings.get_enum ("maximum-zoom-level"));
        if (clamped != level) {
            view.zoom_level = clamped - zoom_offset ();
            return;
        }

        if (settings.get_enum ("zoom-level") != level) {
            settings.set_enum ("zoom-level", level);
        }

        model_icon_size_changed ();
    }

    public ZoomLevel zoom_level {
        get {
            return (ZoomLevel) (view.zoom_level + zoom_offset ());
        }

        set {
            var settings = get_view_settings ();
            var level = ((int) value).clamp (settings.get_enum ("minimum-zoom-level"),
                                             settings.get_enum ("maximum-zoom-level"));
            view.zoom_level = level - zoom_offset ();
            model_icon_size_changed ();
        }
    }

    private void model_icon_size_changed () {
        schedule_thumbnails ();
    }

    public void zoom_in () {
        zoom_level = (ZoomLevel) (zoom_level + 1);
    }

    public void zoom_out () {
        if (zoom_level > 0) {
            zoom_level = (ZoomLevel) (zoom_level - 1);
        }
    }

    public void zoom_normal () {
        zoom_level = (ZoomLevel) get_view_settings ().get_enum ("default-zoom-level");
    }

    /** Selection **/

    protected void on_view_selection_changed () {
        selected_files_invalid = true;
        if (selection_idle_id == 0) {
            selection_idle_id = Idle.add (on_selection_idle);
        }
    }

    private bool on_selection_idle () {
        selection_idle_id = 0;
        update_selected_files_and_menu ();
        return Source.REMOVE;
    }

    private void on_items_changed () {
        on_view_selection_changed ();
        schedule_thumbnails ();
    }

    public void update_selected_files_and_menu () {
        if (!selected_files_invalid || is_closed) {
            return;
        }

        selected_files = null;
        uint count = 0;
        foreach (unowned Marble.FileItem item in view.get_selected_items ()) {
            selected_files.prepend ((Files.File) item);
            count++;
        }

        selected_files.reverse ();
        var selection = selection_model;
        all_selected = count > 0 && selection != null && count == selection.get_n_items ();
        selected_files_invalid = false;
        update_menu_actions ();
        selection_changed (selected_files);
    }

    public unowned GLib.List<Files.File> get_selected_files () {
        update_selected_files_and_menu ();
        return selected_files;
    }

    public unowned GLib.List<GLib.AppInfo> get_open_with_apps () {
        return open_with_apps;
    }

    public GLib.AppInfo? get_default_app () {
        return default_app;
    }

    public void select_all () {
        view.select_all ();
        on_view_selection_changed ();
        update_selected_files_and_menu ();
    }

    public void unselect_all () {
        view.unselect_all ();
        on_view_selection_changed ();
        update_selected_files_and_menu ();
    }

    private void toggle_select_all () {
        update_selected_files_and_menu ();
        if (all_selected) {
            unselect_all ();
        } else {
            select_all ();
        }
    }

    private void invert_selection () {
        var selection = selection_model;
        if (selection == null) {
            return;
        }

        var all = new Gtk.Bitset.range (0, selection.get_n_items ());
        var inverted = all.copy ();
        inverted.subtract (selection.get_selection ());
        selection.set_selection (inverted, all);
    }

    public void select_gof_file (Files.File file) {
        view.select_item (file);
        view.reveal_item (file);
    }

    public void focus_first_for_empty_selection (bool select) {
        if (get_selected_files () != null || set_cursor_timeout_id > 0) {
            return;
        }

        set_cursor_timeout_id = Idle.add_full (GLib.Priority.LOW, () => {
            if (loading) {
                return GLib.Source.CONTINUE;
            }

            set_cursor_timeout_id = 0;
            var selection = selection_model;
            if (select && selection != null && selection.get_n_items () > 0) {
                selection.select_item (0, true);
            }

            return GLib.Source.REMOVE;
        });
    }

    /* Selects files now, or once the folder has loaded */
    public void select_glib_files_when_thawed (GLib.List<GLib.File> locations, GLib.File? focus_location) {
        pending_select = null;
        foreach (unowned GLib.File location in locations) {
            pending_select.prepend (location);
        }

        pending_select.reverse ();
        pending_focus = focus_location;
        if (!loading) {
            select_pending ();
        }
    }

    private void select_pending () {
        if (pending_select == null) {
            return;
        }

        if (set_cursor_timeout_id > 0) {
            Source.remove (set_cursor_timeout_id);
            set_cursor_timeout_id = 0;
        }

        view.unselect_all ();
        bool only = true;
        Files.File? focus = null;
        foreach (unowned GLib.File location in pending_select) {
            var file = Files.File.get (location);
            if (!model.contains (file)) {
                continue;
            }

            view.select_item (file, only);
            only = false;
            if (pending_focus != null && pending_focus.equal (location)) {
                focus = file;
            }
        }

        if (focus != null) {
            view.reveal_item (focus);
        }

        pending_select = null;
        pending_focus = null;
        on_view_selection_changed ();
    }

    /** Activation **/

    private void on_pressed (Gtk.GestureClick gesture, int n_press, double x, double y) {
        if (!slot.is_active) {
            slot.active (false);
        }
    }

    private void on_activated (Marble.FileItem item, bool new_tab) {
        var file = (Files.File) item;
        update_selected_files_and_menu ();
        if (new_tab) {
            activate_file (file, Files.OpenFlag.NEW_TAB, true);
        } else if (selected_files != null && selected_files.next != null && selected_files.find (file) != null) {
            activate_selected_items ();
        } else {
            activate_one (file);
        }
    }

    private void activate_one (Files.File file) {
        var list = new GLib.List<Files.File> ();
        list.append (file);
        activate_selected_items (Files.OpenFlag.DEFAULT, list);
    }

    private void on_middle_clicked (Marble.FileItem item) {
        var file = (Files.File) item;
        if (file.is_folder ()) {
            path_change_request (file.get_target_location (), Files.OpenFlag.NEW_TAB, true);
        }
    }

    private void on_characters_typed (string text) {
        if (window != null) {
            ((GLib.ActionGroup) window).activate_action ("find", new Variant.string (text));
        }
    }

    protected virtual void load_folder (Files.File file) {
        path_change_request (file.get_target_location (), Files.OpenFlag.DEFAULT, false);
    }

    public void activate_selected_items (Files.OpenFlag flag = Files.OpenFlag.DEFAULT,
                                         GLib.List<Files.File> selection = get_selected_files ()) {
        if (is_frozen || selection == null) {
            return;
        }

        if (chooser != null) {
            unowned var file = selection.data;
            if (selection.first ().next == null && (file.is_folder () || file.is_root_network_folder ())) {
                load_folder (file);
            } else {
                chooser.activated ();
            }

            return;
        }

        if (selection.first ().next == null) { // Only one selected
            activate_file (selection.data, flag, true);
            return;
        }

        if (in_trash) {
            warning ("Cannot open files in trash");
            return;
        }

        /* Launch each selected file individually ignoring selections greater than 10.
         * Do not launch new instances of this app - open according to flag instead */
        if (selection.nth_data (11) == null && (default_app == null || app_is_this_app (default_app))) {
            var open_flag = flag == Files.OpenFlag.DEFAULT ? Files.OpenFlag.NEW_TAB : flag;
            foreach (Files.File file in selection) {
                /* Prevent too rapid activation of files - causes New Tab to crash for example */
                var target = file;
                Idle.add (() => {
                    if (target.is_folder ()) {
                        activate_file (target, open_flag, false);
                    } else {
                        open_file (target, null);
                    }

                    return GLib.Source.REMOVE;
                });
            }
        } else if (default_app != null) {
            open_files_with (default_app, selection);
        }
    }

    private void activate_file (Files.File _file, Files.OpenFlag flag, bool only_one_file) {
        if (is_frozen) {
            return;
        }

        Files.File file = _file;
        if (in_recent) {
            file = Files.File.get_by_uri (file.get_display_target_uri ());
        }

        default_app = MimeActions.get_default_application_for_file (file);
        GLib.File location = file.get_target_location ();

        if (flag != Files.OpenFlag.APP && (file.is_folder () ||
            file.content_type == "inode/directory" ||
            file.is_root_network_folder ())) {

            switch (flag) {
                case Files.OpenFlag.NEW_TAB:
                case Files.OpenFlag.NEW_WINDOW:
                    path_change_request (location, flag, true);
                    break;

                default:
                    if (only_one_file) {
                        load_folder (file);
                    }

                    break;
            }
        } else if (!in_trash) {
            if (!only_one_file) {
                return;
            }

            if (file.is_executable () && !GLib.ContentType.is_a (file.content_type, "text/plain")) {
                try {
                    file.execute (null);
                } catch (Error e) {
                    PF.Dialogs.show_warning_dialog (_("Cannot execute this file"), e.message, window);
                }
            } else {
                open_file (file, default_app);
            }
        } else {
            PF.Dialogs.show_error_dialog (
                ///TRANSLATORS: '%s' is a quoted placehorder for the name of a file. It can be moved but not omitted
                _("“%s” must be moved from Trash before opening").printf (file.basename),
                _("Files inside Trash cannot be opened. To open this file, it must be moved elsewhere."),
                window
            );
        }
    }

    /* Open all files through this */
    private void open_file (Files.File file, GLib.AppInfo? app_info) {
        if (chooser != null) {
            chooser.activated ();
            return;
        }

        if (can_open_file (file, true)) {
            MimeActions.open_glib_file_request.begin (file.location, this, app_info);
        }
    }

    public bool can_open_file (Files.File file, bool show_error_dialog = false) {
        string err_msg1 = _("Cannot open this file");
        string err_msg2 = "";
        var content_type = file.content_type;

        if (content_type == null) {
            content_type = ContentType.guess (file.basename, null, null);
        }

        unowned var directory = current_directory;
        if (content_type == null) {
            err_msg2 = _("Cannot identify file type to open");
        } else if (!directory.can_open_files) {
            err_msg2 = "Cannot open files with this protocol (%s)".printf (directory.scheme);
        } else if (!directory.can_stream_files &&
                   (content_type.contains ("video") || content_type.contains ("audio"))) {

            err_msg2 = "Cannot stream from this protocol (%s)".printf (directory.scheme);
        }

        bool success = err_msg2.length < 1;
        if (!success && show_error_dialog) {
            PF.Dialogs.show_warning_dialog (err_msg1, err_msg2, window);
        }

        return success;
    }

    private void open_files_with (GLib.AppInfo app, GLib.List<Files.File> files) {
        if (chooser != null) {
            chooser.activated ();
            return;
        }

        MimeActions.open_multiple_gof_files_request (files, this, app);
    }

    private static bool app_is_this_app (AppInfo info) {
        return info.get_executable () == Config.APP_NAME;
    }

    /** Menus **/

    private void on_context_menu_requested (Marble.FileItem? item, double x, double y) {
        if (is_frozen) {
            return;
        }

        if (!slot.is_active) {
            slot.active (false);
        }

        on_view_selection_changed ();
        update_selected_files_and_menu ();
        Graphene.Point point = {};
        view.compute_point (this, { (float) x, (float) y }, out point);
        if (context_menu != null) {
            context_menu.close ();
        }

        context_menu = new Files.ContextMenu (this);
        context_menu.popup (point.x, point.y);
    }

    /** Keyboard. The view handles moving, selecting and zooming; these are the file manager's own keys **/

    private bool on_key_pressed (uint keyval, uint keycode, Gdk.ModifierType state) {
        if (is_frozen || renaming) {
            return false;
        }

        var control = Gdk.ModifierType.CONTROL_MASK in state;
        var shift = Gdk.ModifierType.SHIFT_MASK in state;
        var alt = Gdk.ModifierType.ALT_MASK in state;
        var mods = control || shift || alt;

        switch (keyval) {
            case Gdk.Key.F10:
                if (control) {
                    on_context_menu_requested (null, 0, 0);
                    return true;
                }

                return false;

            case Gdk.Key.F2:
                if (!mods) {
                    rename_selection ();
                    return true;
                }

                return false;

            case Gdk.Key.Delete:
            case Gdk.Key.KP_Delete:
                if (!is_writable) {
                    PF.Dialogs.show_warning_dialog (_("Cannot remove files from here"),
                                                    _("You do not have permission to change this location"),
                                                    window);
                } else {
                    trash_or_delete_selected_files (shift || in_trash || Files.is_admin ());
                }

                return true;

            case Gdk.Key.Return:
            case Gdk.Key.KP_Enter:
                return on_return_pressed (control, shift, alt);

            case Gdk.Key.BackSpace:
                return !mods && on_backspace ();

            case Gdk.Key.Down:
                if (alt && !control && !shift) {
                    unowned var files = get_selected_files ();
                    if (files != null && files.next == null && files.data.is_folder ()) {
                        load_folder (files.data);
                    }

                    return true;
                }

                return false;

            case Gdk.Key.n:
            case Gdk.Key.N:
                if (control && shift && !alt) {
                    new_folder ();
                    return true;
                }

                break;

            case Gdk.Key.c:
            case Gdk.Key.C:
                if (control && !alt) {
                    if (in_trash) {
                        PF.Dialogs.show_warning_dialog (_("Cannot copy files that are in the trash"),
                                                        _("Cutting the selection instead"), window);
                        action_activate (selection_actions, "cut");
                    } else {
                        action_activate (common_actions, shift ? "copy-link" : "copy");
                    }

                    return true;
                }

                break;

            case Gdk.Key.v:
            case Gdk.Key.V:
                if (control && !alt) {
                    if (in_recent) {
                        PF.Dialogs.show_warning_dialog (_("Cannot paste files here"),
                                                        _("You cannot paste into recent files"), window);
                    } else {
                        action_activate (common_actions, shift ? "paste-into" : "paste");
                    }

                    return true;
                }

                break;

            case Gdk.Key.x:
            case Gdk.Key.X:
                if (control && !alt && !shift) {
                    action_activate (selection_actions, "cut");
                    return true;
                }

                break;

            default:
                break;
        }

        /* Typing searches. Taken here so that it also works in an empty folder */
        if (!control && !alt && keyval != Gdk.Key.space) {
            var character = (unichar) Gdk.keyval_to_unicode (keyval);
            if (character.isprint ()) {
                on_characters_typed (character.to_string ());
                return true;
            }
        }

        return false;
    }

    private bool on_return_pressed (bool control, bool shift, bool alt) {
        if (in_trash && !alt) {
            return true;
        }

        if (alt) {
            action_activate (common_actions, "properties");
        } else if (shift) {
            activate_selected_items (control ? Files.OpenFlag.NEW_WINDOW : Files.OpenFlag.NEW_TAB);
        } else if (!control) {
            unowned var files = get_selected_files ();
            if (files == null || files.next == null) {
                return false; // The view opens the item the keyboard is on
            }

            activate_selected_items (in_recent ? Files.OpenFlag.APP : Files.OpenFlag.DEFAULT);
        }

        return true;
    }

    protected virtual bool on_backspace () {
        return false;
    }

    private static void action_activate (GLib.ActionGroup group, string name) {
        if (group.get_action_enabled (name)) {
            group.activate_action (name, null);
        }
    }

    /** Actions **/

    private void set_up_menu_actions () {
        selection_actions = new GLib.SimpleActionGroup ();
        selection_actions.add_action_entries (SELECTION_ENTRIES, this);
        insert_action_group ("selection", selection_actions);

        background_actions = new GLib.SimpleActionGroup ();
        background_actions.add_action_entries (BACKGROUND_ENTRIES, this);
        insert_action_group ("background", background_actions);

        common_actions = new GLib.SimpleActionGroup ();
        common_actions.add_action_entries (COMMON_ENTRIES, this);
        insert_action_group ("common", common_actions);
    }

    private static void action_set_enabled (GLib.SimpleActionGroup group, string name, bool enabled) {
        ((GLib.SimpleAction) group.lookup_action (name)).set_enabled (enabled);
    }

    public unowned GLib.List<Files.File> get_files_for_action () {
        unowned var files = get_selected_files ();
        if (files != null) {
            return files;
        }

        folder_for_action = new GLib.List<Files.File> ();
        folder_for_action.append (current_directory.file);
        return folder_for_action;
    }

    private GLib.List<Files.File> folder_for_action = null;

    private static GLib.List<Files.File> copy_files (GLib.List<Files.File> files) {
        return files.copy_deep ((GLib.CopyFunc) GLib.Object.ref);
    }

    public void update_menu_actions () {
        unowned var directory = current_directory;
        if (is_frozen || is_closed || !directory.can_load) {
            return;
        }

        unowned GLib.List<Files.File> selection = selected_files;
        bool is_selected = selection != null;
        bool more_than_one = is_selected && selection.first ().next != null;
        bool only_folders = true;
        foreach (unowned Files.File f in selection) {
            only_folders = only_folders && (f.is_folder () || f.is_root_network_folder ());
        }

        var file = is_selected ? selection.data : directory.file;
        bool single_folder = !more_than_one && file.is_folder ();
        bool can_rename = is_selected && is_writable;
        bool can_paste_into = is_selected ? single_folder && file.is_writable () : is_writable;
        bool can_bookmark = (!more_than_one || single_folder) &&
                            (directory.is_local ||
                             (file.content_type != null && file.content_type == "inode/directory") ||
                             file.is_smb_server ());
        bool can_copy = file.is_readable ();
        bool can_open = can_open_file (file);

        action_set_enabled (common_actions, "paste", !in_recent && is_writable);
        action_set_enabled (common_actions, "paste-into", can_paste_into);
        action_set_enabled (common_actions, "open-in", only_folders);
        action_set_enabled (selection_actions, "rename", can_rename);
        action_set_enabled (selection_actions, "view-in-location", is_selected);
        action_set_enabled (selection_actions, "open", is_selected && !more_than_one && can_open);
        action_set_enabled (selection_actions, "open-with-app", can_open);
        action_set_enabled (selection_actions, "open-with-default", can_open);
        action_set_enabled (selection_actions, "open-with-other-app", can_open);
        action_set_enabled (selection_actions, "cut", is_writable && is_selected);
        action_set_enabled (selection_actions, "trash", is_writable && directory.has_trash_dirs);
        action_set_enabled (selection_actions, "delete", is_writable);
        action_set_enabled (selection_actions, "invert-selection", is_selected);
        action_set_enabled (common_actions, "select-all", true);
        action_set_enabled (common_actions, "properties", !(in_recent && more_than_one));
        action_set_enabled (common_actions, "bookmark", can_bookmark);
        action_set_enabled (common_actions, "copy", !in_trash && can_copy);
        action_set_enabled (common_actions, "copy-link", !in_trash && !in_recent && can_copy);
        action_set_enabled (common_actions, "set-wallpaper", !more_than_one);

        default_app = MimeActions.get_default_application_for_files (selection);

        Files.ListModel.ColumnID column;
        Gtk.SortType order;
        model.get_sort_column (out column, out order);
        background_actions.change_action_state ("sort-by", new Variant.string (column.to_string ()));
        background_actions.change_action_state ("reverse", new Variant.boolean (order == Gtk.SortType.DESCENDING));
    }

    private void on_selection_action_view_in_location () {
        foreach (Files.File file in get_selected_files ()) {
            var loc = GLib.File.new_for_uri (file.get_display_target_uri ());
            path_change_request (loc, Files.OpenFlag.NEW_TAB, true);
        }
    }

    private void on_selection_action_forget () {
        try {
            foreach (var file in get_selected_files ()) {
                recent.remove_item (file.get_display_target_uri ());
            }
        } catch (Error err) {
            critical (err.message);
        }
    }

    private void on_selection_action_rename () {
        rename_selection ();
    }

    private void rename_selection () {
        unowned var files = get_selected_files ();
        if (files == null) {
            return;
        }

        if (files.next != null) {
            var dialog = new Files.RenamerDialog (files) {
                transient_for = (Gtk.Window) get_root (),
                modal = true
            };
            dialog.present ();
        } else {
            rename_file (files.data);
        }
    }

    private void rename_file (Files.File file) {
        /* Assume writability on remote locations */
        if (renaming || !(is_writable || !current_directory.is_local)) {
            return;
        }

        if (rename_id > 0) {
            Source.remove (rename_id);
        }

        /* Once the model has sorted and the view has scrolled to the file */
        bool revealed = false;
        rename_id = Timeout.add (60, () => {
            if (model.sort_pending) {
                return Source.CONTINUE;
            }

            if (!revealed) {
                view.select_item (file);
                view.reveal_item (file);
                revealed = true;
                return Source.CONTINUE;
            }

            rename_id = 0;
            view.rename_selected ();
            return Source.REMOVE;
        });
    }

    private void on_renamed (Marble.FileItem item, string new_name) {
        var file = (Files.File) item;
        var name = new_name.strip ();
        if (name != "" && name != file.basename) {
            FileUtils.set_file_display_name.begin (file.location, name, null);
        }
    }

    private void on_selection_action_cut () {
        clipboard.cut_files (copy_files (get_selected_files ()));
    }

    private void on_selection_action_trash () {
        trash_or_delete_selected_files (Files.is_admin ());
    }

    private void on_selection_action_delete () {
        trash_or_delete_selected_files (true);
    }

    private void on_selection_action_restore () {
        FileUtils.restore_files_from_trash.begin (copy_files (get_selected_files ()), window);
    }

    private void on_selection_action_open_executable () {
        try {
            get_files_for_action ().data.execute (null);
        } catch (Error e) {
            PF.Dialogs.show_warning_dialog (_("Cannot execute this file"), e.message, window);
        }
    }

    private void on_selection_action_open_with_default () {
        activate_selected_items (Files.OpenFlag.APP, get_files_for_action ());
    }

    private void on_selection_action_open_with_app (GLib.SimpleAction action, GLib.Variant? param) {
        open_files_with (open_with_apps.nth_data (param.get_uint32 ()), get_files_for_action ());
    }

    private void on_selection_action_open_with_other_app () {
        open_file (get_files_for_action ().data, null);
    }

    private void on_common_action_bookmark () {
        var location = get_files_for_action ().data.get_target_location ();
        BookmarkList.get_instance ().insert_uri_at_end (location.get_uri (), "");
    }

    private void on_background_action_new (GLib.SimpleAction action, GLib.Variant? param) {
        if (param.get_string () == "FOLDER") {
            new_empty_folder ();
        } else if (param.get_string () == "FILE") {
            new_empty_file ();
        }
    }

    private void on_background_action_create_from (GLib.SimpleAction action, GLib.Variant? param) {
        unowned var directory = current_directory;
        directory.block_monitor ();
        var template = GLib.File.new_for_path (param.get_string ());
        var new_name = (_("Untitled %s")).printf (template.get_basename ());
        FileOperations.new_file_from_template.begin (
            this, directory.location, new_name, template, null,
            (obj, res) => {
                try {
                    create_file_done (FileOperations.new_file_from_template.end (res));
                } catch (Error e) {
                    critical (e.message);
                }
            });
    }

    private void new_empty_file () {
        /* Block the async directory file monitor to avoid generating unwanted "add-file" events */
        unowned var directory = current_directory;
        directory.block_monitor ();
        FileOperations.new_file.begin (
            this, directory.file.uri, null, null, 0, null,
            (obj, res) => {
                try {
                    create_file_done (FileOperations.new_file.end (res));
                } catch (Error e) {
                    critical (e.message);
                }
            });
    }

    public void new_folder () {
        if (is_writable && !is_frozen) {
            new_empty_folder ();
        }
    }

    private void new_empty_folder () {
        unowned var directory = current_directory;
        directory.block_monitor ();
        FileOperations.new_folder.begin (this, directory.location, null, (obj, res) => {
            try {
                create_file_done (FileOperations.new_folder.end (res));
            } catch (Error e) {
                critical (e.message);
            }
        });
    }

    private Files.Directory? renaming_in = null;
    private void create_file_done (GLib.File? new_file) {
        if (new_file == null || is_closed) {
            return;
        }

        /* Start to rename the file once we get signal that it has been added to model */
        renaming_in = current_directory;
        renaming_in.file_added.connect_after (after_new_file_added);
        unblock_directory_monitor ();
    }

    private void after_new_file_added (Files.File? file) {
        renaming_in.file_added.disconnect (after_new_file_added);
        renaming_in = null;
        if (file != null) {
            rename_file (file);
        }
    }

    private void unblock_directory_monitor () {
        /* Using an idle stops two file deleted/added signals being received (one via the file monitor
         * and one via marlin-file-changes. The directory is shared, so this happens even if the view closes. */
        Files.Directory directory = current_directory;
        GLib.Idle.add_full (GLib.Priority.LOW, () => {
            directory.unblock_monitor ();
            return GLib.Source.REMOVE;
        });
    }

    private void trash_or_delete_selected_files (bool delete_immediately) {
        var selection = copy_files (get_selected_files ());
        if (selection == null) {
            return;
        }

        GLib.List<GLib.File> locations = null;
        foreach (var file in selection) {
            locations.append (in_recent ? GLib.File.new_for_uri (file.get_display_target_uri ()) : file.location);
        }

        current_directory.block_monitor ();
        FileOperations.@delete.begin (
            locations, window as Gtk.Window, !delete_immediately, null,
            (obj, res) => {
                try {
                    FileOperations.@delete.end (res);
                } catch (Error e) {
                    debug (e.message);
                }

                after_trash_or_delete ();
            });

        /* If in recent "folder" we need to refresh the view. */
        if (in_recent) {
            slot.reload ();
        }
    }

    private void after_trash_or_delete () {
        if (!is_closed) {
            update_no_files_labels ();
            unblock_directory_monitor ();
        }
    }

    private void on_common_action_open_in (GLib.SimpleAction action, GLib.Variant? param) requires (param != null) {
        default_app = null;
        activate_selected_items ((Files.OpenFlag) param.get_int32 (), get_files_for_action ());
    }

    private void on_common_action_properties () {
        new Files.View.PropertiesWindow (get_files_for_action (), this, (Gtk.Window) get_root ());
    }

    private void on_common_action_copy_link () {
        clipboard.copy_link_files (copy_files (get_files_for_action ()));
    }

    private void on_common_action_copy () {
        clipboard.copy_files (copy_files (get_files_for_action ()));
    }

    private void on_common_action_paste () {
        if (clipboard.can_paste && !(clipboard.files_linked && in_trash)) {
            paste_into (current_directory.location);
        }
    }

    private void on_common_action_paste_into () {
        var file = get_files_for_action ().data;
        if (file != null && clipboard.can_paste && !(clipboard.files_linked && in_trash)) {
            paste_into (file.is_folder () && !clipboard.has_file (file) ? file.get_target_location ()
                                                                        : current_directory.location);
        }
    }

    private void paste_into (GLib.File target) {
        clipboard.paste_files.begin (target, this, (obj, res) => {
            clipboard.paste_files.end (res);
            if (target.has_uri_scheme ("trash")) {
                /* Pasting files into trash is equivalent to trash or delete action */
                after_trash_or_delete ();
            }
        });
    }

    private void action_set_wallpaper () {
        var file = get_files_for_action ().data;
        var parent_window = get_root () as Gtk.Window;
        Xdp.Parent? parent = parent_window != null ? Xdp.parent_new_gtk (parent_window) : null;
        var portal = new Xdp.Portal ();
        portal.set_wallpaper.begin (parent, file.uri, NONE, null);
    }

    private void on_clipboard_changed () {
        foreach_shown_file ((file) => { file.changed (); });
        update_menu_actions ();
    }

    /** Sorting **/

    private void on_background_action_sort_by_changed (GLib.SimpleAction action, GLib.Variant? val) {
        if (val != null) {
            Files.ListModel.ColumnID column;
            Gtk.SortType order;
            model.get_sort_column (out column, out order);
            apply_sort (Files.ListModel.ColumnID.from_string (val.get_string ()), order);
        }
    }

    private void on_background_action_reverse_changed () {
        Files.ListModel.ColumnID column;
        Gtk.SortType order;
        model.get_sort_column (out column, out order);
        apply_sort (column, order == Gtk.SortType.ASCENDING ? Gtk.SortType.DESCENDING : Gtk.SortType.ASCENDING);
    }

    private void on_sort_column_changed () {
        Files.ListModel.ColumnID column;
        Gtk.SortType order;
        model.get_sort_column (out column, out order);
        update_menu_actions ();

        /* Setting file attributes fails when root. Ignore changes while still loading */
        if (Files.is_admin () || loading) {
            return;
        }

        var info = new GLib.FileInfo ();
        info.set_attribute_string ("metadata::marlin-sort-column-id", column.to_string ());
        info.set_attribute_string ("metadata::marlin-sort-reversed",
                                   order == Gtk.SortType.DESCENDING ? "true" : "false");
        var file = slot.directory_to_show.file;
        file.sort_column_id = column;
        file.sort_order = order;
        file.location.set_attributes_async.begin (info, GLib.FileQueryInfoFlags.NONE, GLib.Priority.DEFAULT, null,
                                                  (obj, res) => {
            try {
                GLib.FileInfo inf;
                ((GLib.File) obj).set_attributes_async.end (res, out inf);
            } catch (GLib.Error e) {
                debug (e.message);
            }
        });
    }

    protected virtual void on_resorted () {
        if (added_files.length > 0) {
            foreach (var file in added_files) {
                view.select_item (file, false);
            }

            added_files = {};
            on_view_selection_changed ();
        }
    }

    private void on_sort_directories_first_changed (Settings settings, string key) {
        set_folders_first (settings.get_boolean (key));
    }

    /** Preferences **/

    private void on_show_hidden_files_changed (GLib.Object prefs, GLib.ParamSpec pspec) {
        show_hidden_files_in_folder (((Files.Preferences) prefs).show_hidden_files, false); // Cancels override
    }

    private void show_hidden_files_in_folder (bool show, bool @override) {
        model.show_hidden_files = show;
        cancel ();
        /* As directory may reload, for consistent behaviour always lose selection */
        unselect_all ();

        var directory = slot.directory_to_show;
        if (!show) {
            clear_model ();
        }

        connect_loading_handlers (directory);
        directory.show_hidden_override = @override && show;
        directory.load_hiddens ();

        foreach (Files.File file in directory.get_files ()) {
            if (file.is_folder ()) {
                file.ensure_size ();
            }
        }
    }

    private void on_dateformat_changed () {
        slot.reload ();
    }

    private void on_show_thumbnails_changed () {
        set_should_thumbnail ();
        slot.reload ();
    }

    private void set_should_thumbnail () {
        unowned var directory = slot.directory_to_show;
        if (directory.is_network) {
            should_thumbnail = directory.can_open_files && app_settings.get_boolean ("show-remote-thumbnails");
        } else {
            should_thumbnail = app_settings.get_boolean ("show-local-thumbnails");
        }
    }

    /** Folder loading **/

    private void freeze_model () {
        if (!frozen_model) {
            frozen_model = true;
            model.freeze ();
        }
    }

    private void thaw_model () {
        if (frozen_model) {
            frozen_model = false;
            model.thaw ();
        }
    }

    protected void connect_directory_handlers (Files.Directory dir) {
        dir.file_added.connect (on_directory_file_added);
        dir.file_changed.connect (on_directory_file_changed);
        dir.file_deleted.connect (on_directory_file_deleted);
        dir.icon_changed.connect (on_directory_file_icon_changed);
        connect_loading_handlers (dir);
    }

    private Files.Directory? loading_dir = null;
    private void connect_loading_handlers (Files.Directory dir) {
        disconnect_loading_handlers ();
        loading_dir = dir;
        dir.file_loaded.connect (on_directory_file_loaded);
        dir.done_loading.connect (on_directory_done_loading);
    }

    private void disconnect_loading_handlers () {
        if (loading_dir != null) {
            loading_dir.file_loaded.disconnect (on_directory_file_loaded);
            loading_dir.done_loading.disconnect (on_directory_done_loading);
            loading_dir = null;
        }
    }

    protected void disconnect_directory_handlers (Files.Directory dir) {
        disconnect_loading_handlers ();
        dir.file_added.disconnect (on_directory_file_added);
        dir.file_changed.disconnect (on_directory_file_changed);
        dir.file_deleted.disconnect (on_directory_file_deleted);
        dir.icon_changed.disconnect (on_directory_file_icon_changed);
    }

    private void clear_model () {
        thaw_model ();
        model.clear ();
        all_selected = false;
    }

    private void clear () {
        /* After this the directory must be initialised again */
        loading = true;
        hidden_visible (false);
        no_files_label.visible = false;
        clear_model ();
        freeze_model ();
    }

    public virtual void change_directory (Files.Directory old_dir, Files.Directory new_dir) {
        cancel ();
        disconnect_directory_handlers (old_dir);
        clear ();
        connect_directory_handlers (new_dir);
        old_dir.show_hidden_override = false;
        new_dir.show_hidden_override = false;
        model.show_hidden_files = Files.Preferences.get_default ().show_hidden_files || new_dir.is_trash;
        no_files_label.label = slot.get_empty_message ();
    }

    public virtual void prepare_reload (Files.Directory dir) {
        cancel ();
        clear ();
        connect_loading_handlers (dir);
        dir.show_hidden_override = false;
        model.show_hidden_files = Files.Preferences.get_default ().show_hidden_files || dir.is_trash;
    }

    protected virtual void on_directory_file_loaded (Files.Directory dir, Files.File file) {
        model.add_file (file, dir);
    }

    protected virtual void on_directory_done_loading (Files.Directory dir) {
        disconnect_loading_handlers ();
        in_trash = dir.is_trash;
        in_recent = dir.is_recent;
        in_network_root = dir.file.is_root_network_folder ();

        if (dir.can_load) {
            is_writable = dir.file.is_writable ();
            if (in_recent) {
                apply_sort (Files.ListModel.ColumnID.MODIFIED, Gtk.SortType.DESCENDING);
            } else if (dir.file.info != null) {
                apply_sort ((Files.ListModel.ColumnID) dir.file.sort_column_id, dir.file.sort_order);
            }
        } else {
            is_writable = false;
        }

        set_should_thumbnail ();
        loading = false;
        thaw_model ();
        update_no_files_labels ();
        select_pending ();
        on_view_selection_changed ();
        schedule_thumbnails ();
    }

    private void on_directory_file_added (Files.Directory dir, Files.File? file, bool is_internal) {
        if (file == null) {
            critical ("Null file added");
            return;
        }

        if (is_internal) {
            added_files += file; // Selected once the model has sorted
        }

        model.insert_sorted (file, dir);
        update_no_files_labels ();
        handle_free_space_change ();
        update_file (file);
    }

    private void on_directory_file_changed (Files.Directory dir, Files.File file) {
        if (file.location.equal (dir.file.location)) {
            /* The folder has changed - it can only be the properties */
            is_writable = dir.file.is_writable ();
        } else {
            on_directory_file_icon_changed (dir, file);
        }
    }

    private void on_directory_file_icon_changed (Files.Directory dir, Files.File file) {
        if (is_frozen) {
            return;
        }

        model.file_changed (file, dir);
        update_file (file);
        if (should_thumbnail) {
            thumbnailer.queue_file (file, null);
        }
    }

    private void on_directory_file_deleted (Files.Directory dir, Files.File file) {
        /* The deleted file could be the whole directory, which is not in the model but that does not matter */
        file.exists = false;
        model.remove_file (file, dir);
        update_no_files_labels ();

        if (plugins != null) {
            plugins.update_file_info (file);
        }

        if (file.is_folder ()) {
            /* Check whether the deleted file is the directory */
            var file_dir = Directory.cache_lookup (file.location);
            if (file_dir != null) {
                Directory.purge_dir_from_cache (file_dir);
                slot.folder_deleted (file, file_dir);
            }
        }

        handle_free_space_change ();
    }

    private void handle_free_space_change () {
        /* Wait at least 250 mS after last space change before signalling to avoid unnecessary updates */
        signal_free_space_change = false;
        if (add_remove_file_timeout_id > 0) {
            return;
        }

        add_remove_file_timeout_id = GLib.Timeout.add (250, () => {
            if (!signal_free_space_change) {
                signal_free_space_change = true;
                return GLib.Source.CONTINUE;
            }

            add_remove_file_timeout_id = 0;
            if (window != null) {
                window.free_space_change ();
            }

            return GLib.Source.REMOVE;
        });
    }

    /** Empty folders **/

    private Gtk.Widget create_empty_box () {
        no_files_label = new Gtk.Label (slot.get_empty_message ()) {
            wrap = true,
            justify = Gtk.Justification.CENTER,
            visible = false
        };
        no_files_label.add_css_class ("title-2");

        hidden_label = new Gtk.Label (_("This folder only contains hidden files")) {
            wrap = true,
            halign = Gtk.Align.START,
            visible = false
        };
        hidden_label.add_css_class ("title-2");

        hidden_button = new Gtk.Button.with_label (_("Show")) {
            halign = Gtk.Align.CENTER,
            visible = false
        };
        hidden_button.clicked.connect (on_hidden_button_clicked);

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 24) {
            halign = Gtk.Align.CENTER,
            valign = Gtk.Align.CENTER
        };
        box.append (no_files_label);
        box.append (hidden_label);
        box.append (hidden_button);
        return box;
    }

    private void hidden_visible (bool visible) {
        hidden_label.visible = visible;
        hidden_button.visible = visible;
    }

    private void on_hidden_button_clicked () {
        var override = slot.directory_to_show.show_hidden_override;
        hidden_button.label = override ? _("Show") : _("Hide");
        show_hidden_files_in_folder (!override, true);
    }

    /* Throttled for when many files are pasted into or deleted from a folder */
    private void update_no_files_labels () {
        if (no_files_label_timeout_id > 0) {
            return;
        }

        no_files_label_timeout_id = Timeout.add (200, () => {
            no_files_label_timeout_id = 0;
            if (loading) {
                return Source.REMOVE;
            }

            unowned var directory = slot.directory_to_show;
            no_files_label.visible = directory.is_empty () && !shows_empty_text;
            if (chooser != null && chooser.filter != null && model.is_empty && !no_files_label.visible) {
                no_files_label.label = _("No files of this type here");
                no_files_label.visible = true;
            }

            hidden_visible (!no_files_label.visible && (model.is_empty || directory.show_hidden_override));
            return Source.REMOVE;
        });
    }

    /** Thumbnails, emblems and color tags, for the files that have a cell **/

    private delegate void FileFunc (Files.File file);

    private static void visit_shown (Gtk.Widget widget, FileFunc func) {
        var cell = widget as Marble.FileCell;
        if (cell != null) {
            var file = cell.item as Files.File;
            if (file != null) {
                func (file);
            }

            return;
        }

        for (var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
            visit_shown (child, func);
        }
    }

    private void foreach_shown_file (FileFunc func) {
        visit_shown (view, func);
    }

    private void watch_scrolling (Gtk.Widget widget) {
        var scrolled = widget as Gtk.ScrolledWindow;
        if (scrolled != null) {
            scrolled.vadjustment.value_changed.connect (schedule_thumbnails);
            scrolled.vadjustment.changed.connect (schedule_thumbnails);
        }

        for (var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
            watch_scrolling (child);
        }
    }

    protected void schedule_thumbnails () {
        if (is_closed || loading || thumbnail_source_id > 0) {
            return;
        }

        uint delay = uint.min (50 + model.get_length () / 10, 500);
        thumbnail_source_id = Timeout.add (delay, on_thumbnail_timeout);
    }

    private bool on_thumbnail_timeout () {
        thumbnail_source_id = 0;
        unowned var directory = slot.directory_to_show;
        if (!directory.can_open_files || directory.is_loading ()) {
            return Source.REMOVE;
        }

        GLib.List<Files.File> wanted = null;
        foreach_shown_file ((file) => {
            update_file (file);
            if (file.thumbstate == Files.File.ThumbState.UNKNOWN) {
                if (should_thumbnail) {
                    wanted.prepend (file);
                } else {
                    file.thumbstate = Files.File.ThumbState.NONE;
                    file.changed ();
                }
            }
        });

        if (wanted != null) {
            int request;
            thumbnailer.queue_files (wanted, out request);
            thumbnail_request = request;
            foreach (var file in wanted) {
                file.changed ();
            }
        }

        return Source.REMOVE;
    }

    private void update_file (Files.File file) {
        var emblems = file.n_emblems;
        var color = file.color;
        var paintable = file.paintable;
        file.update_icon (((ZoomLevel) zoom_level).to_icon_size (), scale_factor);
        if (plugins != null) {
            plugins.update_file_info (file);
        }

        if (emblems != file.n_emblems || color != file.color || paintable != file.paintable) {
            file.changed ();
        }
    }

    private void on_thumbnailer_finished (uint request) {
        if (request == thumbnail_request) {
            thumbnail_request = -1;
        }
    }

    /** Drag and drop **/

    private Gdk.ContentProvider? on_drag_requested () {
        on_view_selection_changed ();
        unowned var files = get_selected_files ();
        if (files == null || is_frozen) {
            return null;
        }

        dragged_files = null;
        foreach (unowned Files.File file in files) {
            dragged_files.prepend (file.location);
        }

        dragged_files.reverse ();
        return DndHandler.content_for_files (files);
    }

    private Files.File drop_target_for (Marble.FileItem? item, double x, double y) {
        var file = item as Files.File;
        if (file != null && (file.is_folder () || file.is_executable ())) {
            return file;
        }

        return folder_at (x, y);
    }

    /* The action a drop would take, from what the source offers; 0 for none */
    private Gdk.DragAction check_drop (Files.File target, GLib.List<GLib.File>? files, Gdk.DragAction offered,
                                       out Gdk.DragAction possible) {
        const Gdk.DragAction ALL = Gdk.DragAction.COPY | Gdk.DragAction.MOVE | Gdk.DragAction.LINK;
        Gdk.DragAction wanted;
        if (offered == Gdk.DragAction.ASK) {
            offered |= ALL;
            wanted = Gdk.DragAction.ASK;
        } else {
            offered &= ALL;
            wanted = (Gdk.DragAction.COPY in offered) ? Gdk.DragAction.COPY :
                     (Gdk.DragAction.MOVE in offered) ? Gdk.DragAction.MOVE : Gdk.DragAction.LINK;
        }

        if (files == null) {
            /* A drag from another program: its files are not known until the drop */
            possible = offered;
            return target.is_folder () && !target.is_writable () ? (Gdk.DragAction) 0 : wanted;
        }

        Gdk.DragAction suggested;
        possible = DndHandler.file_accepts_drop (target, files, wanted, offered, out suggested);
        if (suggested != Gdk.DragAction.ASK) {
            possible &= ~Gdk.DragAction.ASK;
        }

        return suggested;
    }

    private Gdk.DragAction on_drop_hover (Marble.FileItem? item, Gdk.DragAction offered, double x, double y,
                                          Gdk.ModifierType state) {
        var target = drop_target_for (item, x, y);
        Gdk.DragAction possible;
        var action = check_drop (target, dragged_files_here (), offered, out possible);
        set_drop_file (action != 0 && item != null ? target : null);
        return action;
    }

    private unowned GLib.List<GLib.File>? dragged_files_here () {
        return dragged_files;
    }

    private void set_drop_file (Files.File? file) {
        if (file == drop_file) {
            return;
        }

        if (drop_file != null) {
            drop_file.drop_target = false;
        }

        drop_file = file;
        if (spring_id > 0) {
            Source.remove (spring_id);
            spring_id = 0;
        }

        if (file != null) {
            file.drop_target = true;
            /* Open the folder after a short delay. Rows do this themselves */
            if (file.is_folder () && this is Files.IconView && !is_dragged (file)) {
                spring_id = Timeout.add (SPRING_MS, on_spring);
            }
        }
    }

    private bool is_dragged (Files.File file) {
        foreach (unowned GLib.File dragged in dragged_files) {
            if (dragged.equal (file.location)) {
                return true;
            }
        }

        return false;
    }

    private bool on_spring () {
        spring_id = 0;
        if (drop_file != null) {
            var file = drop_file;
            set_drop_file (null);
            load_folder (file);
        }

        return Source.REMOVE;
    }

    private void on_drop_leave () {
        set_drop_file (null);
    }

    private bool on_dropped (Marble.FileItem? item, Value value, Gdk.DragAction offered, double x, double y,
                             Gdk.ModifierType state) {
        var target = drop_target_for (item, x, y);
        set_drop_file (null);
        var files = DndHandler.files_from_value (value);
        dragged_files = null;
        if (files == null) {
            return false;
        }

        Gdk.DragAction possible;
        var action = check_drop (target, files, offered, out possible);
        if (action == 0) {
            return false;
        }

        unselect_all ();
        Graphene.Point point = {};
        view.compute_point (this, { (float) x, (float) y }, out point);
        dnd_handler.handle_file_drag_actions.begin (this, target, files, possible, action, point.x, point.y);
        return true;
    }

    /** Life cycle **/

    protected virtual void cancel () {
        if (renaming) {
            focus_view ();
        }

        cancel_timeout (ref thumbnail_source_id);
        cancel_timeout (ref add_remove_file_timeout_id);
        cancel_timeout (ref set_cursor_timeout_id);
        cancel_timeout (ref selection_idle_id);
        cancel_timeout (ref spring_id);
        cancel_timeout (ref rename_id);
        if (thumbnail_request >= 0) {
            thumbnailer.dequeue (thumbnail_request);
            thumbnail_request = -1;
        }
    }

    private static void cancel_timeout (ref uint id) {
        if (id > 0) {
            Source.remove (id);
            id = 0;
        }
    }

    public virtual void close () {
        is_frozen = true; /* stop signal handlers running during destruction */
        if (context_menu != null) {
            context_menu.close ();
            context_menu = null;
        }
        cancel ();
        cancel_timeout (ref no_files_label_timeout_id);
        set_drop_file (null);
        disconnect_directory_handlers (slot.directory_to_show);
        clipboard.changed.disconnect (on_clipboard_changed);
        thumbnailer.finished.disconnect (on_thumbnailer_finished);
        var prefs = Files.Preferences.get_default ();
        prefs.notify["show-hidden-files"].disconnect (on_show_hidden_files_changed);
        prefs.notify["date-format"].disconnect (on_dateformat_changed);
        app_settings.changed["show-remote-thumbnails"].disconnect (on_show_thumbnails_changed);
        app_settings.changed["show-local-thumbnails"].disconnect (on_show_thumbnails_changed);
        app_settings.changed["sort-directories-first"].disconnect (on_sort_directories_first_changed);
        get_view_settings ().changed["zoom-level"].disconnect (on_zoom_setting_changed);
        is_closed = true;
    }
}
