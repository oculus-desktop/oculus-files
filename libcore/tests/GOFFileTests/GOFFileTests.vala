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

[CCode (cname = "g_assert_cmpint", cheader_filename = "glib.h")]
extern void assert_cmpint64 (int64 n1, CompareOperator cmp, int64 n2);

void add_gof_file_tests () {
    /* loading */
    Test.add_func ("/GOFFile/new_existing_local_folder", existing_local_folder_test);
    Test.add_func ("/GOFFile/gof_file_cache", gof_file_cache_test);
    Test.add_func ("/GOFFile/new_non_existent_local", new_non_existent_local_test);
    var suite = new TestSuite ("GOFFile");
    hidden_case = new FolderCase (new_hidden_local_test);
    suite.add (new TestCase ("new_hidden_local", hidden_case.set_up, hidden_case.run, hidden_case.tear_down));
    symlink_case = new FolderCase (new_symlink_local_test);
    suite.add (new TestCase ("new_symlink_local", symlink_case.set_up, symlink_case.run, symlink_case.tear_down));
    TestSuite.get_root ().add_suite ((owned) suite);
}

FolderCase hidden_case;
FolderCase symlink_case;

[CCode (has_target = false)]
delegate void FolderTest (string parent_path);

/* A folder of the case's own, removed afterwards */
class FolderCase {
    private FolderTest test;
    private string parent_path;

    public FolderCase (FolderTest test) {
        this.test = test;
    }

    public void set_up (void* fixture) {
        parent_path = Path.build_filename ("/", "tmp", "marlin-test" + get_real_time ().to_string ());
        Posix.system ("mkdir " + parent_path);
    }

    public void run (void* fixture) {
        test (parent_path);
    }

    public void tear_down (void* fixture) {
        Posix.system ("rm -rf " + parent_path);
    }
}

void existing_local_folder_test () {
    string parent_path = "/usr";
    string basename = "share";
    string path = Path.build_filename (parent_path, basename);
    string uri = "file://" + path;

    /* Check that "get_by_uri copes correctly with missing scheme in uri" */
    Files.File? file = Files.File.get_by_uri (path);

    assert_nonnull (file);
    assert_nonnull (file.location);
    /* File is assumed to exist, to be mounted and be accessible when created */
    assert_true (file.exists);
    assert_true (file.is_connected);
    assert_true (file.is_mounted);

    file.query_update ();
    assert_true (file.exists);
    assert_true (file.is_connected);
    /* file.is_mounted only true of the file is associated with a mount */
    assert_false (file.is_mounted);
    assert_cmpstr (file.basename, CompareOperator.EQ, basename);
    assert_true (file.is_directory);
    assert_false (file.is_hidden);
    assert_cmpstr (file.content_type, CompareOperator.EQ, "inode/directory");
    assert_false (file.is_symlink ());
    assert_cmpstr (file.location.get_uri (), CompareOperator.EQ, uri);
    assert_cmpstr (file.uri, CompareOperator.EQ, uri);

    assert_nonnull (file.info);
    FileInfo info = file.info;
    assert_cmpstr (info.get_name (), CompareOperator.EQ, basename);
    assert_cmpstr (info.get_display_name (), CompareOperator.EQ, basename);
}

void gof_file_cache_test () {
    string parent_path = "/usr";
    string basename = "share";
    string path = Path.build_filename (parent_path, basename);
    string uri = "file://" + path;

    Files.File? file = Files.File.get_by_commandline_arg (path);
    assert_cmpuint (file.ref_count, CompareOperator.EQ, 2);

    Files.File? file2 = Files.File.get_by_uri (uri);
    assert_true (file == file2);
    assert_cmpuint (file.ref_count, CompareOperator.EQ, 3);
    assert_cmpuint (file2.ref_count, CompareOperator.EQ, 3);

    file.remove_from_caches ();
    assert_cmpuint (file.ref_count, CompareOperator.EQ, 2);
    assert_cmpuint (file2.ref_count, CompareOperator.EQ, 2);

    file2.remove_from_caches ();
    assert_cmpuint (file.ref_count, CompareOperator.EQ, 2);
    assert_cmpuint (file2.ref_count, CompareOperator.EQ, 2);

    Files.File? file3 = Files.File.get_by_uri (uri);
    assert_true (file != file3);
    assert_cmpuint (file.ref_count, CompareOperator.EQ, 2);
    assert_cmpuint (file3.ref_count, CompareOperator.EQ, 2);

    file3.remove_from_caches ();
    assert_cmpuint (file3.ref_count, CompareOperator.EQ, 1);
}

void new_non_existent_local_test () {
    string basename = get_real_time ().to_string ();
    string path = Path.build_filename ("/", "tmp", "marlin-test", basename);
    Files.File? file = Files.File.get_by_commandline_arg (path);
    assert_nonnull (file);
    assert_nonnull (file.location);
    assert_true (file.exists);

    file.query_update ();
    assert_null (file.info);
    assert_false (file.exists); /* is_mounted and is_connected undefined if !exists */
}

void new_hidden_local_test (string parent_path) {
    string basename = ".hidden_test";
    string path = Path.build_filename (parent_path, basename);

    Posix.system ("touch " + path);

    Files.File? file = Files.File.get_by_commandline_arg (path);
    assert_nonnull (file);
    assert_nonnull (file.location);
    /* File is assumed to exist and be accessible when created */
    assert_true (file.exists);
    assert_true (file.is_connected);
    assert_true (file.is_mounted);

    file.query_update ();
    assert_nonnull (file.info);
    assert_true (file.exists);
    assert_true (file.is_connected);
    assert_false (file.is_mounted);

    assert_false (file.is_directory);
    assert_true (file.is_hidden);
    assert_cmpint64 ((int64) file.size, CompareOperator.EQ, 0);
}

void new_symlink_local_test (string parent_path) {
    string basename = "target";
    string linkname = "link";
    string path = Path.build_filename (parent_path, basename);
    string link_path = Path.build_filename (parent_path, linkname);

    Posix.system ("touch " + path);
    Posix.system ("ln -s " + path + " " + link_path);

    Files.File? file = Files.File.get_by_commandline_arg (link_path);
    assert_nonnull (file);
    assert_nonnull (file.location);
    assert_true (file.exists);

    file.query_update ();
    assert_nonnull (file.info);
    assert_cmpstr (file.get_symlink_target (), CompareOperator.EQ, path);
    assert_true (file.is_symlink ());
    assert_false (file.is_directory);
    assert_false (file.is_hidden);
}

int main (string[] args) {
    Test.init (ref args);

    add_gof_file_tests ();
    return Test.run ();
}
