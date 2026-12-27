/* Copyright (c) 2015-2018 elementary LLC <https://elementary.io>
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License as
 * published by the Free Software Foundation, Inc.,; either version 2 of
 * the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public
 * License along with this program; if not, write to the Free
 * Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
 * Boston, MA 02110-1301, USA.
 */

/**
 * What plugins add to a context menu. The application makes one for each menu it shows: it appends menu to its own,
 * inserts actions into the popover as "plugins", and gives the popover the custom widgets.
 */
public class Files.PluginMenu : GLib.Object {
    public const string PREFIX = "plugins";

    public class Custom {
        public string id;
        public Gtk.Widget widget;
    }

    public GLib.Menu menu { get; private set; default = new GLib.Menu (); }
    public GLib.SimpleActionGroup actions { get; private set; default = new GLib.SimpleActionGroup (); }
    public Gee.List<Custom> custom_widgets { get; private set; default = new Gee.ArrayList<Custom> (); }

    /* The widget that has the menu, for dialogs' parents and the like */
    public Gtk.Widget widget { get; construct; }

    public PluginMenu (Gtk.Widget widget) {
        Object (widget: widget);
    }

    /* Adds an action and returns the name that menu items call it by */
    public string add_action (GLib.Action action) {
        actions.add_action (action);
        return PREFIX + "." + action.get_name ();
    }

    /* A row of the menu drawn by a widget of the plugin's own, like a row of colours */
    public void add_custom (string id, Gtk.Widget child) {
        var item = new GLib.MenuItem (null, null);
        item.set_attribute_value ("custom", new GLib.Variant.string (id));
        var section = new GLib.Menu ();
        section.append_item (item);
        menu.append_section (null, section);

        var custom = new Custom ();
        custom.id = id;
        custom.widget = child;
        custom_widgets.add (custom);
    }

    /* A popover of this menu alone, ready to be given a parent */
    public Gtk.PopoverMenu create_popover (GLib.MenuModel? model = null) {
        var popover = new Gtk.PopoverMenu.from_model_full (model ?? menu, Gtk.PopoverMenuFlags.NESTED);
        popover.insert_action_group (PREFIX, actions);
        foreach (var custom in custom_widgets) {
            popover.add_child (custom.widget, custom.id);
        }

        return popover;
    }
}

public abstract class Files.Plugins.Base {
    public virtual void directory_loaded (Gtk.ApplicationWindow window, Files.AbstractSlot view, Files.File directory) { }
    public virtual void context_menu (Files.PluginMenu menu, List<Files.File> files) { }
    public virtual void sidebar_loaded (Gtk.Widget widget) { }
    public virtual void update_sidebar (Gtk.Widget widget) { }
    public virtual void update_file_info (Files.File file) { }

    public Gtk.Widget window;

    public void interface_loaded (Gtk.Widget widget) {
        window = widget;
    }
}
