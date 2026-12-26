/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/**
 * The menus and dialogs that are still GTK 3 code. Everything that opens one goes through here, so this is where
 * stage 3 of the GTK 4 port fills them in; until then they do nothing.
 */
namespace Files.Stubs {
    private static void missing (string what) {
        message ("%s is not ported to GTK 4 yet", what);
    }

    /* The application menu of the header bar (View/Widgets/AppMenu.vala) */
    public static Gtk.Popover create_app_menu () {
        var label = new Gtk.Label ("The menu is not ported yet") {
            margin_top = 12,
            margin_bottom = 12,
            margin_start = 12,
            margin_end = 12
        };
        return new Gtk.Popover () {
            child = label
        };
    }

    /* The context menu of a folder view, for its selection, at a point of the view. The view's actions are in
     * the "selection", "background" and "common" groups */
    public static void show_view_context_menu (Files.AbstractDirectoryView view, double x, double y) {
        missing ("The context menu");
    }

    /* The context menu of a folder in the path bar */
    public static void show_breadcrumb_menu (Gtk.Widget parent, string path, double x, double y) {
        missing ("The path bar's context menu");
    }

    /* Dialogs/PropertiesWindow.vala */
    public static void show_file_properties (Files.AbstractDirectoryView view, GLib.List<Files.File> files) {
        missing ("The properties window");
    }

    public static void show_bookmark_properties (Gtk.Widget parent, Files.File file) {
        missing ("The properties window");
    }

    /* Dialogs/VolumePropertiesWindow.vala */
    public static void show_volume_properties (Gtk.Widget parent, GLib.File? root, GLib.Volume? volume,
                                               GLib.Drive? drive) {
        missing ("The volume properties window");
    }

    /* Dialogs/BulkRenamer */
    public static void show_bulk_renamer (Files.AbstractDirectoryView view, GLib.List<Files.File> files) {
        missing ("The bulk renamer");
    }

    /* Dialogs/ChooseAppDialog.vala */
    public static async GLib.AppInfo? choose_app (Gtk.Widget parent, GLib.File file) {
        missing ("Choosing an app");
        return null;
    }
}
