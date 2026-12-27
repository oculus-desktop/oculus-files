/***
    Authors:
      Lucas Baudin <xapantu@gmail.com>
      ammonkey <am.monkeyd@gmail.com>
      Victor Martinez <victoreduardm@gmail.com>

    Copyright (c) Lucas Baudin 2011 <xapantu@gmail.com>
    Copyright (c) 2013-2018 elementary LLC <https://elementary.io>

    Marlin is free software: you can redistribute it and/or modify it
    under the terms of the GNU General Public License as published by the
    Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.

    Marlin is distributed in the hope that it will be useful, but
    WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
    See the GNU General Public License for more details.

    You should have received a copy of the GNU General Public License along
    with this program.  If not, see <http://www.gnu.org/licenses/>.
***/

/* Contractor's entries with their submenu, which Granite's proxy does not carry */
public struct Files.Plugins.ContractEntry {
    string id;
    string name;
    string description;
    string icon;
    string submenu;
}

[DBus (name = "io.elementary.Contractor")]
private interface Files.Plugins.ContractorService : Object {
    public abstract ContractEntry[] get_contract_entries_by_mimelist_and_file_size (
        string[] mime_types, int64 file_size
    ) throws GLib.Error;
    /* Also leaves out actions that do not apply where the items are (Oculus's Contractor) */
    public abstract ContractEntry[] get_contract_entries_for_uris (
        string[] uris, string[] mime_types, int64 file_size
    ) throws GLib.Error;
    public abstract void execute_with_uri_list (string id, string[] uris) throws GLib.Error;
}

public class Files.Plugins.Contractor : Files.Plugins.Base {
    private Files.File current_directory = null;
    private ContractorService? service = null;

    public Contractor () {
    }

    public override void context_menu (Files.PluginMenu menu, List<Files.File> gof_files) {
        GLib.File[] files = null;
        string[] mimetypes = {};

        if (gof_files == null) {
            if (current_directory == null || current_directory.content_type == null) {
                return;
            }

            files = new GLib.File[0];
            files += current_directory.location;
            mimetypes += current_directory.content_type;
        } else {
            files = get_file_array (gof_files);
            mimetypes = get_mimetypes (gof_files);
        }

        if (mimetypes.length == 0) {
            return;
        }

        var uris = new string[0];
        foreach (unowned var file in files) {
            uris += file.get_uri ();
        }

        ContractEntry[] contracts;
        try {
            if (service == null) {
                service = Bus.get_proxy_sync (BusType.SESSION, "io.elementary.Contractor", "/io/elementary/contractor");
            }

            try {
                contracts = service.get_contract_entries_for_uris (uris, mimetypes, -1);
            } catch (DBusError.UNKNOWN_METHOD e) {
                // A Contractor still running from before an update
                contracts = service.get_contract_entries_by_mimelist_and_file_size (mimetypes, -1);
            }
        } catch (Error e) {
            warning (e.message);
            return;
        }

        if (contracts.length == 0) {
            return;
        }

        var section = new GLib.Menu ();
        var submenus = new HashTable<string, GLib.Menu> (str_hash, str_equal);

        for (int i = 0; i < contracts.length; i++) {
            var name = menu.add_action (contract_action ("contract-%i".printf (i), contracts[i].id, uris));
            /* A contract's name is not a mnemonic */
            var label = contracts[i].name.replace ("_", "__");
            if (contracts[i].submenu == "") {
                section.append (label, name);
            } else {
                get_submenu (section, submenus, contracts[i].submenu).append (label, name);
            }
        }

        menu.menu.append_section (null, section);
    }

    /* A method of its own, so that the action holds what it runs and not the menu that has it */
    private SimpleAction contract_action (string name, string id, string[] uris) {
        var action = new SimpleAction (name, null);
        /* A copy: the closure does not keep the array passed in, which is gone once the menu is built */
        string[] chosen = uris;
        action.activate.connect (() => {
            try {
                service.execute_with_uri_list (id, chosen);
            } catch (Error err) {
                warning (err.message);
            }
        });

        return action;
    }

    /* The menu for a "Parent/Child" path, made where its first entry is listed */
    private GLib.Menu get_submenu (GLib.Menu top, HashTable<string, GLib.Menu> submenus, string path) {
        var existing = submenus[path];
        if (existing != null) {
            return existing;
        }

        var slash = path.last_index_of_char ('/');
        var submenu = new GLib.Menu ();
        var parent = slash > 0 ? get_submenu (top, submenus, path.substring (0, slash)) : top;
        parent.append_submenu (path.substring (slash + 1).replace ("_", "__"), submenu);

        submenus[path] = submenu;
        return submenu;
    }

    public override void directory_loaded (Gtk.ApplicationWindow window, Files.AbstractSlot view, Files.File directory) {
        current_directory = directory;
    }

    private static string[] get_mimetypes (List<Files.File> files) {
        string[] mimetypes = new string[0];

        foreach (unowned Files.File file in files) {
            var ftype = file.content_type;

            if (ftype != null) {
                mimetypes += ftype;
            }
        }

        return mimetypes;
    }

    private static GLib.File[] get_file_array (List<Files.File> files) {
        GLib.File[] file_array = new GLib.File[0];

        foreach (unowned Files.File file in files) {
            if (file.location != null) {
                if (file.location.get_uri_scheme () == "recent") {
                    file_array += GLib.File.new_for_uri (file.get_display_target_uri ());
                } else {
                    file_array += file.location;
                }
            }
        }

        return file_array;
    }
}

public Files.Plugins.Base module_init () {
    return new Files.Plugins.Contractor ();
}
