/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/* The desktop's activity log (oculus-activity): Files records the folders it is taken to and searches them again.
 * Files that are opened reach the log through GTK's recent list. Without the service none of this does anything. */
namespace Files {
    [DBus (name = "com.oculusdesktop.Activity1")]
    public interface ActivityLog : Object {
        public abstract async void record (HashTable<string, Variant> values) throws Error;
        public abstract async HashTable<string, Variant>[] search (string term, string kind, uint limit,
                                                                  Cancellable? cancellable) throws Error;

        public static async ActivityLog connect_service () throws Error {
            return yield Bus.get_proxy<ActivityLog> (BusType.SESSION, "com.oculusdesktop.Activity1",
                                                     "/com/oculusdesktop/Activity1",
                                                     DBusProxyFlags.DO_NOT_LOAD_PROPERTIES
                                                     | DBusProxyFlags.DO_NOT_CONNECT_SIGNALS);
        }

        public static void report_folder (string uri) {
            var file = GLib.File.new_for_commandline_arg (uri);
            // Lists made up by the file system are not places to come back to
            if (file.has_uri_scheme ("recent") || file.has_uri_scheme ("trash")) {
                return;
            }

            report.begin (file);
        }

        private static async void report (GLib.File file) {
            try {
                var info = yield file.query_info_async (FileAttribute.STANDARD_DISPLAY_NAME, FileQueryInfoFlags.NONE,
                                                        Priority.DEFAULT, null);
                var values = new HashTable<string, Variant> (str_hash, str_equal);
                values["verb"] = new Variant.string ("visited");
                values["kind"] = new Variant.string ("folder");
                values["url"] = new Variant.string (file.get_uri ());
                values["title"] = new Variant.string (info.get_display_name ());
                values["app"] = new Variant.string (APP_ID);
                var log = yield connect_service ();
                yield log.record (values);
            } catch (Error e) {
                debug ("The folder was not recorded: %s", e.message);
            }
        }
    }
}
