/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/* What the views need from the window that shows them: Files' own window, or the file chooser's. */
public interface Files.View.ViewHost : Gtk.ApplicationWindow {
    public signal void loading_uri (string location);
    public signal void folder_deleted (GLib.File location);
    public signal void free_space_change ();

    public abstract void connect_content_signals (ViewContainer content);
    public abstract void disconnect_content_signals (ViewContainer content);
    public abstract void remove_content (ViewContainer view_container);
    public abstract void uri_path_change_request (string uri, Files.OpenFlag flag = Files.OpenFlag.DEFAULT);
    public abstract void mount_removed (Mount mount);
}
