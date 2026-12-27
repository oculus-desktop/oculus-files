/*
 * Copyright (c) 2014-2026 elementary Inc. <https://elementary.io>
 * Copyright (c) ammonkey 2011 <am.monkeyd@gmail.com>
 *SPDX-License-Identifier: GPL-3.0-or-later
*/

public class Files.Plugins.CTags : Files.Plugins.Base {
    /* May be used by more than one directory simultaneously so do not make assumptions */
    private Cancellable cancellable;
    private GLib.List<Files.File> current_selected_files;

    public CTags () {
        cancellable = new Cancellable ();
    }

    private async void rreal_update_file_info (Files.File file) {
        try {
            if (file.color >= 0) {
                return;
            }

            var info = yield file.location.query_info_async ("metadata::color-tag", FileQueryInfoFlags.NONE);
            if (info.has_attribute ("metadata::color-tag")) {
                file.color = int.parse (info.get_attribute_string ("metadata::color-tag"));
            }
        } catch (Error err) {
            warning ("%s", err.message);
        }
    }

    public override void update_file_info (Files.File file) {
        if (!file.is_hidden || Files.Preferences.get_default ().show_hidden_files) {
            rreal_update_file_info.begin (file);
        }
    }

    public override void context_menu (Files.PluginMenu menu, GLib.List<Files.File> selected_files) {
        if (selected_files == null) {
            return;
        }

        var color_row = new ColorWidget ();
        current_selected_files = selected_files.copy_deep ((GLib.CopyFunc) GLib.Object.ref);

        /* Check the colors currently set */
        foreach (Files.File gof in current_selected_files) {
            color_row.check_color (gof.color);
        }

        color_row.color_changed.connect (on_color_changed);
        menu.add_custom ("color-tags", color_row);
    }

    private void on_color_changed (int color) {
        set_color.begin (current_selected_files, color);
    }

    private async void set_color (GLib.List<Files.File> files, int n) {
        foreach (unowned Files.File file in files) {
            if (!(file is Files.File)) {
                continue;
            }

            Files.File target_file;
            if (file.location.has_uri_scheme ("recent")) {
                target_file = Files.File.get_by_uri (file.get_display_target_uri ());
            } else {
                target_file = file;
            }

            if (target_file.color != n) {
                target_file.color = n;
                /* A file that can't keep its tag must not leave the ones after it untagged */
                try {
                    target_file.location.set_attribute_string ("metadata::color-tag", n.to_string (),
                                                               FileQueryInfoFlags.NONE);
                } catch (Error e) {
                    warning ("Could not tag %s: %s", target_file.uri, e.message);
                }
            }
        }

        if (files != null) {
            /* If the color of the target is set while in recent view, we have to
             * update the recent view to reflect this */
            foreach (unowned Files.File file in files) {
                if (file.location.has_uri_scheme ("recent")) {
                    file.color = n;
                }
            }
        }
    }

    /* The row of colours in a context menu. The menu stays open while they are used */
    private class ColorWidget : Gtk.Box {
        public signal void color_changed (int ncolor);
        /* In the order of Files.Preferences.TAGS_COLORS, after "none" */
        private const string[] COLORS = {
            "none", "blue", "mint", "green", "yellow", "orange", "red", "pink", "purple", "brown", "slate"
        };

        private Gtk.CheckButton[] buttons = {};
        private bool updating = false;

        static construct {
            var css_provider = new Gtk.CssProvider ();
            css_provider.load_from_resource ("/com/oculusdesktop/files/ColorButton.css");
            Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css_provider,
                                                       Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
        }

        construct {
            orientation = Gtk.Orientation.HORIZONTAL;
            spacing = 3;
            add_css_class ("color-tags");

            foreach (unowned var color in COLORS) {
                var button = new Gtk.CheckButton ();
                button.add_css_class ("color-button");
                button.add_css_class (color);
                /* Not notify::active: GTK may send that once the handler has ended, which would answer itself */
                button.toggled.connect (on_toggled);
                buttons += button;
                append (button);
            }
        }

        public void check_color (int color) {
            if (color <= 0 || color >= buttons.length) {
                return;
            }

            updating = true;
            buttons[color].active = true;
            updating = false;
        }

        /* A click on a colour, checked or not, gives the files that colour alone */
        private void on_toggled (Gtk.CheckButton toggled) {
            if (updating) {
                return;
            }

            for (int i = 0; i < buttons.length; i++) {
                if (buttons[i] == toggled) {
                    color_changed (i);
                    updating = true;
                    foreach (unowned var button in buttons) {
                        button.active = false;
                    }

                    updating = false;
                    check_color (i);
                    break;
                }
            }
        }
    }
}

public Files.Plugins.Base module_init () {
    return new Files.Plugins.CTags ();
}
