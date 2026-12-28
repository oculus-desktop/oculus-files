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

    public void apply () {
        Granite.init ();

        var display = Gdk.Display.get_default ();
        var accent = new Gtk.CssProvider ();
        accent.load_from_string (":root { --accent-color: %s; }".printf (accent_color ()));
        /* Over the one Granite adds for its default accent */
        Gtk.StyleContext.add_provider_for_display (display, accent, Gtk.STYLE_PROVIDER_PRIORITY_THEME + 3);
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
