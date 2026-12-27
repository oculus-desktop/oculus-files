/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/**
 * The style Granite.init () gives an app, for the file chooser portal. Granite reads the light or dark preference and
 * the accent colour from the desktop portal, which is waiting for this process while it starts. GTK takes the
 * preference from its settings here, and the accent is read from the account, as the settings portal does.
 */
namespace Files.PortalStyle {
    private const string[] ACCENTS = {
        "#3689e6", "#ed5353", "#ffa154", "#f9c440", "#68b723", "#28bca3", "#3689e6", "#a56de2", "#de3e80",
        "#8a715e", "#667885", "#e7c591"
    };

    private Gtk.CssProvider style;

    public void apply () {
        var display = Gdk.Display.get_default ();
        var settings = Gtk.Settings.get_default ();
        settings.gtk_theme_name = "Granite-empty";
        Gtk.IconTheme.get_for_display (display).add_resource_path ("/io/elementary/granite");

        style = new Gtk.CssProvider ();
        style.load_from_resource ("/io/elementary/granite/Gtk.css");
        Gtk.StyleContext.add_provider_for_display (display, style, Gtk.STYLE_PROVIDER_PRIORITY_THEME);

        var accent = new Gtk.CssProvider ();
        accent.load_from_string (":root { --accent-color: %s; }".printf (accent_color (settings.gtk_theme_name)));
        Gtk.StyleContext.add_provider_for_display (display, accent, Gtk.STYLE_PROVIDER_PRIORITY_THEME + 2);

        follow_color_scheme ();
        settings.notify["gtk-interface-color-scheme"].connect (follow_color_scheme);
    }

    private void follow_color_scheme () {
        style.prefers_color_scheme = Gtk.Settings.get_default ().gtk_interface_color_scheme ==
                                     Gtk.InterfaceColorScheme.DARK ? Gtk.InterfaceColorScheme.DARK :
                                                                     Gtk.InterfaceColorScheme.LIGHT;
    }

    private string accent_color (string theme) {
        var index = 0;
        try {
            var bus = Bus.get_sync (BusType.SYSTEM);
            var user = bus.call_sync (
                "org.freedesktop.Accounts", "/org/freedesktop/Accounts", "org.freedesktop.Accounts",
                "FindUserById", new Variant ("(x)", (int64) Posix.getuid ()), new VariantType ("(o)"),
                DBusCallFlags.NONE, 1000
            );
            string path;
            user.get ("(o)", out path);
            var reply = bus.call_sync (
                "org.freedesktop.Accounts", path, "org.freedesktop.DBus.Properties", "Get",
                new Variant ("(ss)", "io.elementary.SettingsDaemon.AccountsService", "AccentColor"),
                new VariantType ("(v)"), DBusCallFlags.NONE, 1000
            );
            Variant value;
            reply.get ("(v)", out value);
            index = value.get_int32 ();
        } catch (Error e) {
            debug ("No accent colour from the account: %s", e.message);
        }

        return ACCENTS[index > 0 && index < ACCENTS.length ? index : 0];
    }
}
