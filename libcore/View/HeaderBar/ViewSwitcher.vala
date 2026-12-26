/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 elementary, Inc. (https://elementary.io)
 *                         2010 mathijshenquet
 */

public class Files.View.Chrome.ViewSwitcher : Gtk.Box {
    public GLib.SimpleAction action { get; construct; }

    public ViewSwitcher (GLib.SimpleAction view_mode_action) {
        Object (action: view_mode_action);
    }

    construct {
        add_css_class ("linked");

        var grid_view_btn = add_mode (ViewMode.ICON, "view-grid-symbolic", _("View as Grid"), null);
        add_mode (ViewMode.LIST, "view-list-symbolic", _("View as List"), grid_view_btn);
        add_mode (ViewMode.MILLER_COLUMNS, "view-column-symbolic", _("View in Columns"), grid_view_btn);

        valign = Gtk.Align.CENTER;
    }

    private Gtk.ToggleButton add_mode (ViewMode mode, string icon_name, string description, Gtk.ToggleButton? group) {
        var button = new Gtk.ToggleButton () {
            icon_name = icon_name,
            tooltip_markup = get_tooltip_for_id ((uint32)mode, description),
            group = group
        };
        button.set_data<uint32> ("id", (uint32)mode);
        button.toggled.connect (on_mode_changed);
        append (button);
        return button;
    }

    private string get_tooltip_for_id (uint32 id, string description) {
        var app = (Gtk.Application)Application.get_default ();
        var detailed_name = Action.print_detailed_name ("win." + action.name, new Variant.uint32 (id));
        var accels = app.get_accels_for_action (detailed_name);
        return Granite.markup_accel_tooltip (accels, description);
    }

    private void on_mode_changed (Gtk.ToggleButton source) {
        if (!source.active) {
            return;
        }

        action.activate (source.get_data<uint32> ("id"));
    }

    public void set_mode (uint32 mode) {
        for (var child = get_first_child (); child != null; child = child.get_next_sibling ()) {
            if (child.get_data<uint32> ("id") == mode) {
                ((Gtk.ToggleButton)child).active = true;
                action.activate (child.get_data<uint32> ("id"));
            }
        }
    }
}
