/***
    Copyright (c) 2017-2018 elementary LLC <https://elementary.io>

    This file is part of Pantheon Files.

    Pantheon Files is free software: you can redistribute it and/or modify it
    under the terms of the GNU Lesser General Public License version 3, as published
    by the Free Software Foundation.

    This program is distributed in the hope that it will be useful, but
    WITHOUT ANY WARRANTY; without even the implied warranties of
    MERCHANTABILITY, SATISFACTORY QUALITY, or FITNESS FOR A PARTICULAR
    PURPOSE. See the GNU General Public License for more details.

    You should have received a copy of the GNU General Public License along
    with Pantheon Files. If not, see <http://www.gnu.org/licenses/>.

    Authored by: Jeremy Wootten <jeremywootten@gmail.com>
***/

namespace Files.DirectoryTest {
private GenericArray<LoadFolderCase> cases;

void add_gof_directory_async_tests () {
    /* loading */
    cases = new GenericArray<LoadFolderCase> ();
    var suite = new TestSuite ("FilesDirectory");
    add_load_folder_case (suite, "load_non_existent_local", load_non_existent_local_test);
    add_load_folder_case (suite, "load_empty_local", load_empty_local_test);
    add_load_folder_case (suite, "load_populated_local", load_populated_local_test);
    add_load_folder_case (suite, "load_cached_local", load_cached_local_test);
    add_load_folder_case (suite, "reload_populated_local", reload_populated_local_test);
    add_load_folder_case (suite, "dir_cache_lookup", dir_cache_lookup_test);
    add_load_folder_case (suite, "dir_cache_lookup2", dir_cache_lookup2_test);
    TestSuite.get_root ().add_suite ((owned) suite);
    Test.add_func ("/FilesDirectory/empty_cache", empty_cache_test);
}

[CCode (has_target = false)]
delegate Directory LoadFolderTest (string path, MainLoop loop);

/* A path of the case's own to make a folder at, removed once the case is done with it */
class LoadFolderCase {
    private LoadFolderTest test;
    private string test_dir_path;

    public LoadFolderCase (LoadFolderTest test) {
        this.test = test;
    }

    public void set_up (void* fixture) {
        test_dir_path = "/tmp/marlin-test-" + get_real_time ().to_string ();
    }

    public void run (void* fixture) {
        var loop = new GLib.MainLoop ();
        var dir = test (test_dir_path, loop);
        dir.allow_user_interaction = false;

        assert_cmpint (dir.state, CompareOperator.EQ, Directory.State.NOT_LOADED);

        dir.init ();
        loop.run ();
    }

    public void tear_down (void* fixture) {
        tear_down_folder (test_dir_path);
    }
}

void add_load_folder_case (TestSuite suite, string name, LoadFolderTest test) {
    var load_case = new LoadFolderCase (test);
    cases.add (load_case);
    suite.add (new TestCase (name, load_case.set_up, load_case.run, load_case.tear_down));
}

/*** Test functions ***/
Directory load_non_existent_local_test (string test_dir_path, MainLoop loop) {
    GLib.File gfile = GLib.File.new_for_commandline_arg (test_dir_path);
    assert_false (gfile.query_exists (null));

    var dir = Directory.from_gfile (gfile);
    dir.done_loading.connect (() => {
        assert_cmpuint (dir.displayed_files_count, CompareOperator.EQ, 0);
        assert_false (dir.can_load);
        assert_false (dir.file.is_connected);
        assert_false (dir.file.is_mounted);
        assert_false (dir.file.exists);
        assert_cmpint (dir.state, CompareOperator.EQ, Directory.State.NOT_LOADED);
        loop.quit ();
    });

    return dir;
}

Directory load_empty_local_test (string test_dir_path, MainLoop loop) {
    var dir = setup_temp_async (test_dir_path, 0);

    dir.done_loading.connect (() => {
        assert_cmpuint (dir.displayed_files_count, CompareOperator.EQ, 0);
        assert_true (dir.can_load);
        assert_true (dir.file.is_connected);
        assert_false (dir.file.is_mounted);
        assert_true (dir.file.exists);
        assert_cmpint (dir.state, CompareOperator.EQ, Directory.State.LOADED);
        loop.quit ();
    });

    return dir;
}

Directory load_populated_local_test (string test_dir_path, MainLoop loop) {
    uint n_files = 5;
    uint file_loaded_signal_count = 0;

    var dir = setup_temp_async (test_dir_path, n_files);

    assert_cmpuint (dir.ref_count, CompareOperator.EQ, 2); //Extra ref from pending cache;

    dir.file_loaded.connect (() => {
        file_loaded_signal_count++;
    });

    dir.done_loading.connect (() => {
        assert_cmpuint (dir.displayed_files_count, CompareOperator.EQ, n_files);
        assert_true (dir.can_load);
        assert_cmpint (dir.state, CompareOperator.EQ, Directory.State.LOADED);
        assert_cmpuint (file_loaded_signal_count, CompareOperator.EQ, n_files);

        loop.quit ();
    });

    return dir;
}

Directory load_cached_local_test (string test_dir_path, MainLoop loop) {
    uint n_files = 5;
    bool first_load = true;
    uint file_loaded_signal_count = 0;

    var dir = setup_temp_async (test_dir_path, n_files);

    dir.done_loading.connect (() => {
        if (first_load) {
            first_load = false;
            dir.file_loaded.connect (() => {
                file_loaded_signal_count++;
            });

            assert_false (dir.loaded_from_cache);
            dir.init ();
        } else {
            assert_cmpuint (dir.displayed_files_count, CompareOperator.EQ, n_files);
            assert_true (dir.can_load);
            assert_cmpint (dir.state, CompareOperator.EQ, Directory.State.LOADED);
            assert_cmpuint (file_loaded_signal_count, CompareOperator.EQ, n_files);
            assert_true (dir.loaded_from_cache);
            loop.quit ();
        }
    });
    return dir;
}

Directory reload_populated_local_test (string test_dir_path, MainLoop loop) {
    uint n_files = 50;
    uint n_loads = 5; /* Number of times to reload the directory */
    uint loads = 0;
    uint ref_count_before_reload = 0;
    string tmp_pth = get_text_template_path ();

    var dir = setup_temp_async (test_dir_path, n_files, "txt", tmp_pth);

    dir.done_loading.connect (() => {
        assert_false (dir.loaded_from_cache);

        if (loads == 0) {
            ref_count_before_reload = dir.ref_count;
        }

        if (loads < n_loads) {
            loads++;
            dir.cancel ();
            dir.reload ();
        } else {
            assert_cmpuint (dir.displayed_files_count, CompareOperator.EQ, n_files);
            assert_true (dir.can_load);
            assert_cmpint (dir.state, CompareOperator.EQ, Directory.State.LOADED);
            assert_cmpuint (dir.ref_count, CompareOperator.EQ, ref_count_before_reload);

            tear_down_file (tmp_pth);

            /* Test for problem with toggle ref after reloading (lp:1665620) */
            dir.cancel ();
            dir = null;

            loop.quit ();
        }
    });

    return dir;
}

void empty_cache_test () {
    Files.Directory.empty_dir_cache ();
    assert_null (Files.Directory.cache_lookup (GLib.File.new_for_path (Path.DIR_SEPARATOR_S)));
}

Directory dir_cache_lookup_test (string test_dir_path, MainLoop loop) {
    // Test cache operations after creating from directory
    var dir = setup_temp_async (test_dir_path, 50);
    assert_nonnull (Files.Directory.cache_lookup (dir.creation_key));

    dir.done_loading.connect (() => {
        assert_true (dir.creation_key == dir.location);
        assert_nonnull (Files.Directory.cache_lookup (dir.location));
        Files.Directory.remove_dir_from_cache (dir);
        assert_null (Files.Directory.cache_lookup (dir.location));
        loop.quit ();
    });

    return dir;
}

Directory dir_cache_lookup2_test (string test_dir_path, MainLoop loop) {
    // Test cache operations after creating from regular file, not directory
    Posix.system ("mkdir " + test_dir_path);
    /* create empty files */
    var pth = test_dir_path + Path.DIR_SEPARATOR_S + "test_file";
    Posix.system ("touch " + pth);
    GLib.File gfile = GLib.File.new_for_commandline_arg (pth);
    assert_true (gfile.query_exists (null));

    Directory dir = Directory.from_gfile (gfile);
    assert_nonnull (dir);
    assert_nonnull (Files.Directory.cache_lookup (dir.creation_key));

    dir.done_loading.connect (() => {
        // We currently use the parent of regular files as creation key and
        // this is expected to be the same as the location (to be tested)
        // Previously the creation key could differ from the location.
        assert_true (dir.creation_key == dir.location);
        assert_nonnull (Files.Directory.cache_lookup (dir.location));
        Files.Directory.remove_dir_from_cache (dir);
        assert_null (Files.Directory.cache_lookup (dir.location));
        loop.quit ();
    });

    return dir;
}

/*** Helper functions ***/
Directory setup_temp_async (string path, uint n_files, string? extension = null, string? path_to_template = null) {
    assert_true (extension == null || extension.length > 0 || extension.length < 5);

    Posix.system ("mkdir " + path);
    string extn = "";

    if (extension != null) {
        extn = "." + extension;
    }

    for (int i = 0; i < n_files; i++) {
        string pth = path + Path.DIR_SEPARATOR_S + i.to_string () + extn;
        if (path_to_template == null) {
            /* create empty files */
            Posix.system ("touch " + pth);
        } else {
            Posix.system ("cp --no-dereference --no-clobber " + path_to_template + " " + pth);
        }
    }

    GLib.File gfile = GLib.File.new_for_commandline_arg (path);
    assert_true (gfile.query_exists (null));

    Directory dir = Directory.from_gfile (gfile);
    assert_nonnull (dir);
    return dir;
}

string get_text_template_path () {
    string test_template_path = "/tmp/marlin-template-" + get_real_time ().to_string () + "txt";
    Posix.system ("env > " + test_template_path);
    return test_template_path;
}

void tear_down_folder (string path) {
    Posix.system ("rm -rf " + path);
}

void tear_down_file (string path) {
    Posix.system ("rm -f " + path);
}
}


int main (string[] args) {
    Test.init (ref args);

    Files.DirectoryTest.add_gof_directory_async_tests ();
    return Test.run ();
}
