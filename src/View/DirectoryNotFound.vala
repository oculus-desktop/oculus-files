/***
    Copyright (c) 2011 Lucas Baudin <xapantu@gmail.com>

    Marlin is free software; you can redistribute it and/or
    modify it under the terms of the GNU General Public License as
    published by the Free Software Foundation; either version 2 of the
    License, or (at your option) any later version.

    Marlin is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
    General Public License for more details.

    You should have received a copy of the GNU General Public
    License along with this program; see the file COPYING.  If not,
    write to the Free Software Foundation, Inc.,51 Franklin Street,
    Fifth Floor, Boston, MA 02110-1335 USA.

***/

namespace Files.View {
    public class DirectoryNotFound : Gtk.Box {
        private Directory dir_saved;

        public DirectoryNotFound (Directory dir, ViewContainer tab) {
            dir_saved = dir;
            var name = dir.location.get_basename ();
            var placeholder = new Granite.Placeholder (_("This Folder Does Not Exist")) {
                description = _("The folder \"%s\" can't be found.").printf (name),
                hexpand = true
            };

            var button = placeholder.append_button (new ThemedIcon ("folder-new"), _("Create"),
                                                    _("Create the folder \"%s\"").printf (name));
            button.clicked.connect (on_create);
            append (placeholder);
        }

        private void on_create () {
            bool success = false;

            try {
                success = dir_saved.location.make_directory_with_parents (null);
            } catch (Error e) {
                if (e is IOError.EXISTS) {
                    success = true;
                } else {
                    var dialog = new Granite.MessageDialog (
                        _("Failed to create the folder"),
                        e.message,
                        new ThemedIcon ("dialog-error"),
                        Gtk.ButtonsType.CLOSE
                    ) {
                        transient_for = get_root () as Gtk.Window
                    };

                    dialog.response.connect (dialog.destroy);
                    dialog.present ();
                }
            }

            if (success) {
                activate_action ("win.refresh", null);
            }
        }
    }
}
