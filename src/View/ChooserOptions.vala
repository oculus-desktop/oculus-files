/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/* Set on a ViewContainer that belongs to a file chooser. Its views then report files instead of opening them. */
public class Files.ChooserOptions : Object {
    public bool multiple { get; set; default = false; }
    public bool directories { get; set; default = false; }
    public Gtk.FileFilter? filter { get; set; }

    /* The user double-clicked a file or pressed Enter on the selection */
    public signal void activated ();
    public signal void selection_changed ();

    /* Folders are always listed, so that they can be browsed */
    public bool is_listed (Files.File file) {
        if (filter == null || file.is_folder () || file.info == null) {
            return true;
        }

        return filter.match (file.info);
    }
}
