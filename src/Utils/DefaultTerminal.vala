/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/**
 * "Open in Terminal" with the default terminal, through the freedesktop Terminal Intent.
 * https://specifications.freedesktop.org/terminal-intent/latest/
 */
namespace Files.DefaultTerminal {
    private const string INTENT = "org.freedesktop.Terminal1";

    /**
     * Opens a shell in each of `folders`, as tabs of one window. Returns false when there is no default terminal,
     * a folder has no local path or the terminal refuses, so that the caller can fall back.
     */
    public async bool open (GLib.List<GLib.File> folders, string startup_id) {
        var terminal = Intents.get_default_for_intent (INTENT, null);
        var id = terminal != null ? terminal.get_id () : null;
        if (id == null || !id.has_suffix (".desktop")) {
            return false;
        }

        var commands = new VariantBuilder (new VariantType ("aa{sv}"));
        foreach (unowned var folder in folders) {
            var path = folder.get_path ();
            if (path == null) {
                return false;
            }

            commands.open (VariantType.VARDICT);
            commands.add ("{sv}", "working_directory", new Variant.bytestring (path));
            commands.close ();
        }

        var platform_data = new VariantBuilder (VariantType.VARDICT);
        if (startup_id != "") {
            platform_data.add ("{sv}", "desktop-startup-id", new Variant.string (startup_id));
            platform_data.add ("{sv}", "activation-token", new Variant.string (startup_id));
        }

        // A D-Bus activatable app's bus name is its desktop ID, and its object path follows from the name
        var name = id.substring (0, id.length - ".desktop".length);
        var path = "/" + name.replace (".", "/").replace ("-", "_");
        try {
            var connection = yield Bus.get (BusType.SESSION);
            yield connection.call (
                name, path, INTENT, "LaunchCommand",
                new Variant (
                    "(@aa{sv}@ay@a{sv}@a{sv})",
                    commands.end (),
                    new Variant.bytestring (""),
                    new VariantBuilder (VariantType.VARDICT).end (),
                    platform_data.end ()
                ),
                null, DBusCallFlags.NONE, -1
            );
        } catch (Error e) {
            warning ("Could not open the default terminal %s: %s", name, e.message);
            return false;
        }

        return true;
    }
}
