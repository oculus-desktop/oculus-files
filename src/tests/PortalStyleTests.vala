/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/* The file chooser runs without the desktop portal, so it follows the desktop's settings by itself */

Settings desktop;
Settings privacy;

void settle () {
    while (MainContext.default ().iteration (false)) {}
}

void assert_dark (bool dark) {
    settle ();
    var gtk = Gtk.Settings.get_default ();
    var scheme = dark ? Gtk.InterfaceColorScheme.DARK : Gtk.InterfaceColorScheme.LIGHT;
    assert_true (gtk.gtk_interface_color_scheme == scheme);
    assert_true (gtk.gtk_application_prefer_dark_theme == dark);
}

/* What was set before the chooser started */
void test_starts_as_the_desktop_is () {
    var gtk = Gtk.Settings.get_default ();
    assert_dark (true);
    assert_cmpstr (gtk.gtk_theme_name, CompareOperator.EQ, "io.elementary.stylesheet.mint");
    assert_cmpstr (gtk.gtk_font_name, CompareOperator.EQ, "Serif 13");
    assert_false (gtk.gtk_recent_files_enabled);
    assert_true ("--accent-color" in Files.PortalStyle.accent_css);
}

void test_follows_dark_and_light () {
    desktop.set_string ("color-scheme", "default");
    assert_dark (false);
    desktop.set_string ("color-scheme", "prefer-dark");
    assert_dark (true);
    desktop.set_string ("color-scheme", "default");
    assert_dark (false);
}

void test_follows_the_theme () {
    var gtk = Gtk.Settings.get_default ();
    desktop.set_string ("gtk-theme", "io.elementary.stylesheet.blueberry-tokyo");
    settle ();
    assert_cmpstr (gtk.gtk_theme_name, CompareOperator.EQ, "io.elementary.stylesheet.blueberry-tokyo");
    assert_cmpstr (Files.PortalStyle.accent_css, CompareOperator.EQ, "");

    /* A theme Granite's widgets can't be drawn over */
    desktop.set_string ("gtk-theme", "Adwaita");
    settle ();
    assert_cmpstr (gtk.gtk_theme_name, CompareOperator.EQ, "io.elementary.stylesheet.blueberry");
    assert_true ("--accent-color" in Files.PortalStyle.accent_css);
}

void test_follows_fonts_windows_and_history () {
    var gtk = Gtk.Settings.get_default ();
    desktop.set_string ("font-name", "Monospace 9");
    desktop.set_double ("text-scaling-factor", 1.5);
    desktop.set_string ("font-antialiasing", "none");
    new Settings ("org.gnome.desktop.wm.preferences").set_string ("button-layout", "close:");
    privacy.set_boolean ("remember-recent-files", true);
    settle ();

    assert_cmpstr (gtk.gtk_font_name, CompareOperator.EQ, "Monospace 9");
    assert_cmpint (gtk.gtk_xft_dpi, CompareOperator.EQ, 147456);
    assert_cmpint (gtk.gtk_xft_antialias, CompareOperator.EQ, 0);
    assert_cmpstr (gtk.gtk_decoration_layout, CompareOperator.EQ, "close:");
    assert_true (gtk.gtk_recent_files_enabled);
}

public int main (string[] args) {
    Test.init (ref args);
    /* Granite warns that it gets no answer from the portal */
    Log.set_always_fatal (LogLevelFlags.LEVEL_CRITICAL);
    /* As main () does for the chooser */
    Environment.set_variable ("GDK_DEBUG", "no-portals", true);
    Environment.set_variable ("ADW_DISABLE_PORTAL", "1", true);
    Files.PortalStyle.block_desktop_portal ();
    if (!Gtk.init_check ()) {
        return 77;
    }

    desktop = new Settings ("org.gnome.desktop.interface");
    privacy = new Settings ("org.gnome.desktop.privacy");
    desktop.set_string ("color-scheme", "prefer-dark");
    desktop.set_string ("gtk-theme", "io.elementary.stylesheet.mint");
    desktop.set_string ("font-name", "Serif 13");
    privacy.set_boolean ("remember-recent-files", false);
    Files.PortalStyle.apply ();

    Test.add_func ("/portal-style/starts-as-the-desktop-is", test_starts_as_the_desktop_is);
    Test.add_func ("/portal-style/follows-dark-and-light", test_follows_dark_and_light);
    Test.add_func ("/portal-style/follows-the-theme", test_follows_the_theme);
    Test.add_func ("/portal-style/follows-fonts-windows-and-history", test_follows_fonts_windows_and_history);
    return Test.run ();
}
