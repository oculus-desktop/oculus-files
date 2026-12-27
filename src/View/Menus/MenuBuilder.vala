/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/* Builds a menu as GTK 3 code did, item by item with separators between, which GLib.Menu spells as sections */
public class Files.MenuBuilder : GLib.Object {
    public GLib.Menu menu { get; private set; default = new GLib.Menu (); }
    private GLib.Menu section = new GLib.Menu ();

    public void append (GLib.MenuItem item) {
        section.append_item (item);
    }

    public void add (string label, string action, string? accel = null) {
        section.append_item (item (label, action, accel));
    }

    public void separator () {
        if (section.get_n_items () > 0) {
            menu.append_section (null, section);
            section = new GLib.Menu ();
        }
    }

    /* Takes the sections of another menu, each set off as its own */
    public void append_sections (GLib.MenuModel model) {
        if (model.get_n_items () > 0) {
            separator ();
            for (int i = 0; i < model.get_n_items (); i++) {
                menu.append_item (new GLib.MenuItem.from_model (model, i));
            }
        }
    }

    public GLib.Menu finish () {
        separator ();
        return menu;
    }

    public static GLib.MenuItem item (string label, string action, string? accel = null) {
        /* A file or app name is not a mnemonic */
        var menu_item = new GLib.MenuItem (label.replace ("_", "__"), action);
        if (accel != null) {
            menu_item.set_attribute_value ("accel", new GLib.Variant.string (accel));
        }

        return menu_item;
    }

    /* A popover menu at a point of parent, submenus opening beside it as GTK 3's did */
    public static Gtk.PopoverMenu popover (GLib.MenuModel model) {
        var popover = new Gtk.PopoverMenu.from_model_full (model, Gtk.PopoverMenuFlags.NESTED) {
            has_arrow = false,
            halign = Gtk.Align.START
        };
        popover.add_css_class ("files-context-menu");
        return popover;
    }

    public static void popup_at (Gtk.Popover popover, Gtk.Widget parent, double x, double y) {
        popover.set_parent (parent);
        popover.pointing_to = { (int) x, (int) y, 1, 1 };
        popover.popup ();
    }
}
