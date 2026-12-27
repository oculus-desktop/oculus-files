/* Driving a Files window: opening folders, waiting for them and reaching the directory view */
namespace Common {
    public Files.View.Window window;

    public Files.View.ViewContainer container () {
        return (Files.View.ViewContainer) window.tab_view.selected_page.child;
    }

    public Files.View.Slot slot () {
        return (Files.View.Slot) container ().view.get_current_slot ();
    }

    public unowned Files.AbstractDirectoryView view () {
        return slot ().get_directory_view ();
    }

    public void wait_loaded () {
        Harness.wait_until (() => {
            if (window.tab_view.selected_page == null) {
                return false;
            }

            var content = container ();
            return content.slot != null && !content.is_loading && !content.is_frozen;
        }, "folder to load");
        Harness.spin (300);
    }

    public void open (string path, Files.ViewMode mode) {
        if (window == null) {
            window = new Files.View.Window (Harness.app);
            window.set_default_size (1000, 700);
            window.present ();
            window.open_tabs.begin ({ File.new_for_path (path) }, mode, false);
            wait_loaded ();
        } else {
            visit (path);
            set_mode (mode);
        }
    }

    public void visit (string path) {
        window.uri_path_change_request (File.new_for_path (path).get_uri ());
        Harness.wait_until (() => here () == path, "folder " + path);
        wait_loaded ();
    }

    public void visit_uri (string uri) {
        window.uri_path_change_request (uri);
        Harness.spin (300);
        Harness.wait_until (() => !container ().is_loading, uri);
        Harness.spin (300);
    }

    public void set_mode (Files.ViewMode mode) {
        act ("view-mode", new Variant.uint32 (mode));
        wait_loaded ();
    }

    public string here () {
        return container ().location.get_path () ?? "";
    }

    public void act (string name, Variant? parameter = null) {
        ((ActionGroup) window).activate_action (name, parameter);
    }

    public void view_action (string group, string name, Variant? parameter = null) {
        assert_true (view ().activate_action_variant (group + "." + name, parameter));
    }

    public void select (string dir, string[] names) {
        var files = new List<GLib.File> ();
        foreach (var name in names) {
            files.append (File.new_for_path (Path.build_filename (dir, name)));
        }

        slot ().select_glib_files (files, files.data);
        Harness.spin ();
    }

    /* The names selected, sorted and joined */
    public string selection () {
        var names = new Gee.ArrayList<string> ();
        foreach (unowned var file in view ().get_selected_files ()) {
            names.add (file.basename);
        }

        names.sort ();
        var joined = new StringBuilder ();
        foreach (var name in names) {
            joined.append (joined.len > 0 ? " " + name : name);
        }

        return joined.str;
    }
}
