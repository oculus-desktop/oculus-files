/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2015-2018 elementary LLC <https://elementary.io>
 *                         2026 Oculus Desktop Project
 */

public class Files.IconView : Files.AbstractDirectoryView {
    private Gtk.SelectionModel selection;

    public override Gtk.SelectionModel? selection_model {
        get {
            return selection;
        }
    }

    public IconView (View.Slot _slot) {
        base (_slot);
    }

    protected override Marble.FileView create_view () {
        /* A chooser that takes one file offers no way to select more */
        if (chooser != null && !chooser.multiple) {
            selection = new Gtk.SingleSelection (model.sorted) { autoselect = false, can_unselect = true };
        } else {
            selection = new Gtk.MultiSelection (model.sorted);
        }

        selection.selection_changed.connect (on_view_selection_changed);
        return new Marble.FileGrid (selection);
    }

    public override GLib.Settings get_view_settings () {
        return Files.icon_view_settings;
    }

    /* The grid starts at 48 pixels */
    protected override int zoom_offset () {
        return ZoomLevel.NORMAL;
    }
}
