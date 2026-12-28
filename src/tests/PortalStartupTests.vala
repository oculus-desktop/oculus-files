/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/* At login the desktop portal starts the file chooser and waits for it, so the chooser must not wait for the portal */

const string CHOOSER_NAME = "org.freedesktop.impl.portal.desktop.oculus.files";
/* Well under the 25 seconds a call to a service that is starting takes to give up */
const int LIMIT_SECONDS = 10;

bool owns (DBusConnection bus, string name) throws Error {
    var reply = bus.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameHasOwner",
                               new Variant ("(s)", name), new VariantType ("(b)"), DBusCallFlags.NONE, -1);
    bool has_owner;
    reply.get ("(b)", out has_owner);
    return has_owner;
}

void test_owns_its_name_while_the_portal_starts () {
    try {
        /* A desktop portal that can be started but never takes its name */
        var services = DirUtils.make_tmp ("services-XXXXXX");
        var service = Path.build_filename (services, "org.freedesktop.portal.Desktop.service");
        FileUtils.set_contents (service, "[D-BUS Service]\nName=org.freedesktop.portal.Desktop\nExec=%s 60\n"
                                         .printf (Environment.find_program_in_path ("sleep")));

        /* up () clears the display */
        var display = Environment.get_variable ("DISPLAY");
        var test_bus = new TestDBus (TestDBusFlags.NONE);
        test_bus.add_service_dir (services);
        test_bus.up ();
        var launcher = new SubprocessLauncher (SubprocessFlags.NONE);
        launcher.setenv ("DISPLAY", display, true);
        launcher.unsetenv ("WAYLAND_DISPLAY");
        /* CI builds as root, which the program otherwise refuses to run as */
        launcher.setenv ("PKEXEC_UID", "0", true);
        launcher.setenv ("DBUS_SYSTEM_BUS_ADDRESS", test_bus.get_bus_address (), true);

        var bus = Bus.get_sync (BusType.SESSION);
        bus.exit_on_close = false;
        var chooser = launcher.spawnv ({ Environment.get_variable ("FILES_BINARY"), "--portal" });

        var deadline = get_monotonic_time () + LIMIT_SECONDS * TimeSpan.SECOND;
        var named = false;
        while (!named && get_monotonic_time () < deadline) {
            Thread.usleep (50000);
            named = owns (bus, CHOOSER_NAME);
        }

        chooser.force_exit ();
        chooser.wait ();
        test_bus.stop ();
        FileUtils.remove (service);
        DirUtils.remove (services);
        assert_true (named);
    } catch (Error e) {
        Test.fail_printf ("%s", e.message);
    }
}

public int main (string[] args) {
    Test.init (ref args);
    if (Environment.get_variable ("DISPLAY") == null) {
        return 77;
    }

    Test.add_func ("/portal/owns-its-name-while-the-portal-starts", test_owns_its_name_while_the_portal_starts);
    return Test.run ();
}
