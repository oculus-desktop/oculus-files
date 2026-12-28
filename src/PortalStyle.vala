/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/**
 * The file chooser portal must not call the desktop portal, which waits for this process while it starts. GTK and
 * libadwaita are told so through the environment (see main.vala). Granite has no such switch and asks the desktop portal
 * for the accent colour and the clock format, so every call to it on the session bus is sent to a name nobody owns: it
 * fails at once and Granite takes its defaults. The accent is read from the account instead, as the settings portal does.
 * Making a proxy for the portal also asks the bus to start it, and waits until it has started, so that request is
 * turned to the same name.
 *
 * GTK on Wayland gets the desktop's settings from that portal alone: without it there is no dark style, theme, font or
 * history switch. They are read from where the portal would take them, and followed as they change, since this process
 * runs for the whole session.
 */
namespace Files.PortalStyle {
    private const string[] ACCENTS = {
        "#3689e6", "#ed5353", "#ffa154", "#f9c440", "#68b723", "#28bca3", "#3689e6", "#a56de2", "#de3e80",
        "#8a715e", "#667885", "#e7c591"
    };

    private const string NOBODY = "com.oculusdesktop.files.NoPortal";

    private DBusConnection session_bus;

    /* Before anything else uses the session bus */
    public void block_desktop_portal () {
        try {
            session_bus = Bus.get_sync (BusType.SESSION);
        } catch (Error e) {
            critical ("No session bus: %s", e.message);
            return;
        }

        /* Runs on the D-Bus worker thread */
        session_bus.add_filter ((connection, message, incoming) => {
            if (incoming || message.get_message_type () != DBusMessageType.METHOD_CALL) {
                return message;
            }

            var path = message.get_path ();
            var portal_call = path != null && path.has_prefix ("/org/freedesktop/portal/");
            var portal_start = is_portal_start (message);
            if (!portal_call && !portal_start) {
                return message;
            }

            try {
                var refused = message.copy ();
                if (portal_start) {
                    refused.set_body (new Variant ("(su)", NOBODY, 0));
                } else {
                    refused.set_destination (NOBODY);
                }

                return refused;
            } catch (Error e) {
                critical (e.message);
                return null;
            }
        });
    }

    private bool is_portal_start (DBusMessage message) {
        var body = message.get_body ();
        return message.get_member () == "StartServiceByName" && message.get_destination () == "org.freedesktop.DBus" &&
               body != null && body.get_type_string () == "(su)" &&
               body.get_child_value (0).get_string () == "org.freedesktop.portal.Desktop";
    }

    private const string SYSTEM_THEME = "io.elementary.stylesheet.";

    private Follower follower;
    /* What the accent sheet holds, empty while the theme keeps its own colours */
    public string accent_css;

    public void apply () {
        Granite.init ();
        follower = new Follower (Gdk.Display.get_default ());
    }

    private class Follower : Object {
        private Gdk.Display display;
        private Gtk.Settings gtk;
        private Settings desktop = new Settings ("org.gnome.desktop.interface");
        private Settings window_manager = new Settings ("org.gnome.desktop.wm.preferences");
        private Settings privacy = new Settings ("org.gnome.desktop.privacy");
        private Settings? accessibility = null;
        private Gtk.CssProvider accent = new Gtk.CssProvider ();

        public Follower (Gdk.Display display) {
            this.display = display;
            gtk = Gtk.Settings.get_for_display (display);

            var schema = SettingsSchemaSource.get_default ().lookup ("io.elementary.settings-daemon.a11y", true);
            if (schema != null && schema.has_key ("contrast")) {
                accessibility = new Settings.full (schema, null, null);
                accessibility.changed["contrast"].connect (apply_contrast);
                apply_contrast ();
            }

            desktop.changed.connect (apply_desktop);
            window_manager.changed["button-layout"].connect (apply_window_manager);
            privacy.changed.connect (apply_privacy);
            apply_desktop ();
            apply_window_manager ();
            apply_privacy ();
            watch_account ();
        }

        private void apply_desktop () {
            /* As Granite does: its own styles only work over the system stylesheet. High contrast is left to GTK. */
            var theme = desktop.get_string ("gtk-theme");
            if (!theme.has_prefix (SYSTEM_THEME) && !theme.has_prefix ("HighContrast")) {
                theme = SYSTEM_THEME + "blueberry";
            }

            gtk.gtk_theme_name = theme;
            /* Through Granite, which would take back a scheme set on GTK alone */
            Granite.StyleManager.get_default ().color_scheme = desktop.get_string ("color-scheme") == "prefer-dark" ?
                Gtk.InterfaceColorScheme.DARK : Gtk.InterfaceColorScheme.LIGHT;

            gtk.gtk_icon_theme_name = desktop.get_string ("icon-theme");
            gtk.gtk_cursor_theme_name = desktop.get_string ("cursor-theme");
            gtk.gtk_cursor_theme_size = desktop.get_int ("cursor-size");
            gtk.gtk_font_name = desktop.get_string ("font-name");
            gtk.gtk_enable_animations = desktop.get_boolean ("enable-animations");
            gtk.gtk_overlay_scrolling = desktop.get_boolean ("overlay-scrolling");

            var antialiasing = desktop.get_string ("font-antialiasing");
            var hinting = desktop.get_string ("font-hinting");
            gtk.gtk_xft_antialias = antialiasing == "none" ? 0 : 1;
            gtk.gtk_xft_rgba = antialiasing == "rgba" ? desktop.get_string ("font-rgba-order") : "none";
            gtk.gtk_xft_hinting = hinting == "none" ? 0 : 1;
            gtk.gtk_xft_hintstyle = "hint" + hinting;
            gtk.gtk_xft_dpi = (int) (96 * 1024 * desktop.get_double ("text-scaling-factor"));

            apply_accent ();
        }

        private void apply_contrast () {
            gtk.gtk_interface_contrast = accessibility.get_string ("contrast") == "more" ?
                Gtk.InterfaceContrast.MORE : Gtk.InterfaceContrast.NO_PREFERENCE;
        }

        private void apply_window_manager () {
            gtk.gtk_decoration_layout = window_manager.get_string ("button-layout");
        }

        private void apply_privacy () {
            gtk.gtk_recent_files_enabled = privacy.get_boolean ("remember-recent-files");
            gtk.gtk_recent_files_max_age = privacy.get_int ("recent-files-max-age");
        }

        /* Over the one Granite adds for its default accent. Tokyo has a hue of its own for each. */
        private void apply_accent () {
            Gtk.StyleContext.remove_provider_for_display (display, accent);
            accent_css = "";
            if (gtk.gtk_theme_name.has_suffix ("-tokyo")) {
                return;
            }

            accent_css = ":root { --accent-color: %s; }".printf (accent_color ());
            accent.load_from_string (accent_css);
            Gtk.StyleContext.add_provider_for_display (display, accent, Gtk.STYLE_PROVIDER_PRIORITY_THEME + 3);
        }

        private void watch_account () {
            try {
                Bus.get_sync (BusType.SYSTEM).signal_subscribe (
                    "org.freedesktop.Accounts", "org.freedesktop.DBus.Properties", "PropertiesChanged", null,
                    "io.elementary.SettingsDaemon.AccountsService", DBusSignalFlags.NONE, () => apply_accent ()
                );
            } catch (Error e) {
                debug ("The account's accent colour is not watched: %s", e.message);
            }
        }
    }

    private string accent_color () {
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
