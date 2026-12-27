/*
* Copyright (c) 2015-2018 elementary LLC. <https://elementary.io>
*
* This program is free software; you can redistribute it and/or
* modify it under the terms of the GNU Lesser General Public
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
* Boston, MA 02110-1335 USA.
*
* Authored by: Jeremy Wootten <jeremywootten@gmail.com>
*/

class PF.ChooseAppDialog : Object {
    Gtk.AppChooserDialog dialog;
    Gtk.CheckButton? check_default;
    private AppInfo? app = null;
    private SourceFunc? done = null;

    public GLib.File file_to_open { get; construct; }
    public Gtk.Window? parent { get; construct; }

    public ChooseAppDialog (Gtk.Window? parent, GLib.File file_to_open) {
        Object (parent: parent, file_to_open: file_to_open);
    }

    construct {
        dialog = new Gtk.AppChooserDialog (
            parent,
            Gtk.DialogFlags.MODAL | Gtk.DialogFlags.DESTROY_WITH_PARENT,
            file_to_open
        ) {
            deletable = false
        };

        var app_chooser = (Gtk.AppChooserWidget) dialog.get_widget ();
        app_chooser.show_recommended = true;

        // We do not want to offer to change the default app for DIRECTORY types
        // see https://github.com/elementary/files/issues/1463
        // Symlinks are followed so the default app applies to whatever the link points to
        var file_type = file_to_open.query_file_type (NONE, null);
        if (file_type != FileType.DIRECTORY) {
            check_default = new Gtk.CheckButton.with_label (_("Set as default")) {
                active = true,
                margin_start = 12,
                margin_bottom = 6
            };

            dialog.get_content_area ().append (check_default);
        }
    }

    public async AppInfo? get_app_info () {
        done = get_app_info.callback;
        dialog.response.connect (on_response);
        dialog.present ();
        yield;
        return app;
    }

    private void on_response (int response) {
        if (response == Gtk.ResponseType.OK) {
            app = dialog.get_app_info ();
            if (app != null && check_default != null && check_default.active) {
                try {
                    var info = file_to_open.query_info (FileAttribute.STANDARD_CONTENT_TYPE,
                                                        FileQueryInfoFlags.NONE, null);
                    app.set_as_default_for_type (info.get_attribute_string (GLib.FileAttribute.STANDARD_CONTENT_TYPE));
                } catch (GLib.Error error) {
                    critical ("Could not set as default: %s", error.message);
                    // Do we need to indicate in the UI that this operation failed?
                }
            }
        }

        dialog.destroy ();
        Idle.add ((owned) done);
        done = null;
    }
}
