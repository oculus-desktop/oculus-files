/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/* GtkFileFilterInfo, which GTK's own binding does not let us create */
[CCode (cname = "GtkFileFilterInfo", cheader_filename = "gtk/gtk.h", has_type_id = false)]
public struct Files.FilterInfo {
    public Gtk.FileFilterFlags contains;
    public unowned string? filename;
    public unowned string? uri;
    public unowned string? display_name;
    public unowned string? mime_type;
}

/* Set on a ViewContainer that belongs to a file chooser. Its views then report files instead of opening them. */
public class Files.ChooserOptions : Object {
    public bool multiple { get; set; default = false; }
    public bool directories { get; set; default = false; }
    public Gtk.FileFilter? filter { get; set; }

    /* The user double-clicked a file or pressed Enter on the selection */
    public signal void activated ();
    public signal void selection_changed ();

    [CCode (cname = "gtk_file_filter_filter", cheader_filename = "gtk/gtk.h")]
    private static extern bool filter_matches (Gtk.FileFilter filter, FilterInfo* info);

    /* Folders are always listed, so that they can be browsed */
    public bool is_listed (Files.File file) {
        if (filter == null || file.is_folder ()) {
            return true;
        }

        /* The info only borrows its strings */
        var path = file.location.get_path ();
        var uri = file.uri;
        var mime_type = file.content_type ?? ContentType.guess (file.basename, null, null);
        var info = FilterInfo () {
            contains = filter.get_needed (),
            filename = path,
            uri = uri,
            display_name = file.basename,
            mime_type = mime_type
        };

        return filter_matches (filter, &info);
    }
}
