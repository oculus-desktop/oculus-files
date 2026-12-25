/*
* Copyright (c) 2017-2020 elementary LLC <https://elementary.io>
*
* This program is free software; you can redistribute it and/or
* modify it under the terms of the GNU General Public
* License as published by the Free Software Foundation, Inc.,; either
* version 3 of the License, or (at your option) any later version.
*
* This program is distributed in the hope that it will be useful,
* but WITHOUT ANY WARRANTY; without even the implied warranty of
* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
* General Public License for more details.
*
* You should have received a copy of the GNU General Public
* License along with this program; if not, write to the
* Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston,
* MA 02110-1335 USA.
*
* Authored by: Jeremy Wootten <jeremywootten@gmail.com>
*/

void add_file_utils_tests () {
    /* Sanitize path */
    Test.add_func ("/FileUtils/sanitize_null_abs_path", () => {
        assert_cmpstr (Files.FileUtils.sanitize_path (null, null, false), CompareOperator.EQ, "");
    });

    Test.add_func ("/FileUtils/sanitize_zero_length_abs_path", () => {
        assert_cmpstr (Files.FileUtils.sanitize_path ("", null, true), CompareOperator.EQ, "");
    });

    Test.add_func ("/FileUtils/afc_device_root_strip_colon", () => {
        /* Remove extraneous trailing colon-number from afc device name */
        string afc_device = "afc://028fd2b08554adf7c3aaf66e6ecb9af7d40daeeb";
        assert_cmpstr (Files.FileUtils.sanitize_path (afc_device + ":3/", null, true), CompareOperator.EQ, afc_device);
    });

    Test.add_func ("/FileUtils/afc_device_root_no_colon", () => {
        string afc_device = "afc://028fd2b08554adf7c3aaf66e6ecb9af7d40daeeb";
        assert_cmpstr (Files.FileUtils.sanitize_path (afc_device, null, true), CompareOperator.EQ, afc_device);
    });

    Test.add_func ("/FileUtils/afc_path_strip_colon", () => {
        /* Remove extraneous trailing colon-number from afc device name, but not from folder name */
        string afc_device = "afc://028fd2b08554adf7c3aaf66e6ecb9af7d40daeeb";
        var path = "/some/path/with/colon:3";
        assert_cmpstr (Files.FileUtils.sanitize_path (afc_device + ":3" + path, null, true), CompareOperator.EQ, afc_device + path);
    });

    Test.add_func ("/FileUtils/afc_device_do_not_strip_colon", () => {
        /* Do not remove colon-nonnumber from afc device name */
        string afc_device = "afc://028fd2b08554adf7c3aaf66e6ecb9af7d40daeeb:b";
        assert_cmpstr (Files.FileUtils.sanitize_path (afc_device, null, true), CompareOperator.EQ, afc_device);
    });

    Test.add_func ("/FileUtils/sanitize_null_rel_path", () => {
        string cp = "file:///home";
        assert_cmpstr (Files.FileUtils.sanitize_path (null, cp, true), CompareOperator.EQ, cp);
    });

    Test.add_func ("/FileUtils/sanitize_null_rel_path_strip", () => {
        string cp = "file:///home";
        assert_cmpstr (Files.FileUtils.sanitize_path (null, cp, false), CompareOperator.EQ, "/home");
    });

    Test.add_func ("/FileUtils/sanitize_tilde", () => {
        string cp = "file:///usr/share";
        /* In this case we will strip off the file:// prefix */
        assert_cmpstr (Files.FileUtils.sanitize_path ("~/", cp, false), CompareOperator.EQ, PF.UserUtils.get_real_user_home ());
    });

    Test.add_func ("/FileUtils/sanitize_double_dot", () => {
        string cp = "file:///usr/share";
        assert_cmpstr (Files.FileUtils.sanitize_path ("../", cp, true), CompareOperator.EQ, "file:///usr");
    });

    Test.add_func ("/FileUtils/sanitize_double_dot_remote", () => {
        string cp = "afp://user@server/root/folder/subfolder";
        assert_cmpstr (Files.FileUtils.sanitize_path ("../", cp, false), CompareOperator.EQ, "afp://user@server/root/folder");
    });

    Test.add_func ("/FileUtils/sanitize_single_dot", () => {
        string cp = "file:///usr/share";
        assert_cmpstr (Files.FileUtils.sanitize_path ("./", cp, true), CompareOperator.EQ, "file:///usr/share");
    });

    Test.add_func ("/FileUtils/sanitize_ignore_embedded_single_dot", () => {
        string cp = "";
        assert_cmpstr (Files.FileUtils.sanitize_path ("/home/./user", cp, true), CompareOperator.EQ, "file:///home/./user");
    });

    Test.add_func ("/FileUtils/sanitize_ignore_embedded_double_dot_strip", () => {
        string cp = "";
        assert_cmpstr (Files.FileUtils.sanitize_path ("file:///home/../usr", cp, false), CompareOperator.EQ, "/home/../usr");
    });

    Test.add_func ("/FileUtils/sanitize_ignore_remote_embedded_tilde_strip", () => {
        string cp = "";
        assert_cmpstr (Files.FileUtils.sanitize_path ("smb://home/~/usr", cp, false), CompareOperator.EQ, "smb://home/~/usr");
    });

    Test.add_func ("/FileUtils/sanitize_network_double_dot", () => {
        string cp = "network://";
        assert_cmpstr (Files.FileUtils.sanitize_path ("../", cp, true), CompareOperator.EQ, "network://");
    });

    Test.add_func ("/FileUtils/sanitize_remove_excess_slash1", () => {
        string cp = "network:///";
        assert_cmpstr (Files.FileUtils.sanitize_path ("", cp, true), CompareOperator.EQ, "network://");
    });

    Test.add_func ("/FileUtils/sanitize_remove_excess_slash2", () => {
        string p = "home//Documents";
        assert_cmpstr (Files.FileUtils.sanitize_path (p, null, false), CompareOperator.EQ, "home/Documents");
    });

    Test.add_func ("/FileUtils/sanitize_remove_excess_slash3", () => {
        string p = "file:////home/Documents";
        assert_cmpstr (Files.FileUtils.sanitize_path (p, null, true), CompareOperator.EQ, "file:///home/Documents");
    });

    /* Get file for path */
    Test.add_func ("/FileUtils/file_for_null_path", () => {
        assert_null (Files.FileUtils.get_file_for_path (null));
    });

    Test.add_func ("/FileUtils/file_for_zero_length_path", () => {
        assert_null (Files.FileUtils.get_file_for_path (""));
    });

    Test.add_func ("/FileUtils/make_filename_valid_null", () => {
        string filename = "Valid:;*?\\<> name";
        string? dest_fs = null;
        bool changed = Files.FileUtils.make_file_name_valid_for_dest_fs (ref filename, dest_fs);
        assert_false (changed);
        assert_cmpstr (filename, CompareOperator.EQ, "Valid:;*?\\<> name");
    });

    /* Make filename valid for destination fs */
    Test.add_func ("/FileUtils/make_filename_valid_ext", () => {
        string filename = "Valid:;*?\\<> name";
        string dest_fs = "ext3/ext4";
        bool changed = Files.FileUtils.make_file_name_valid_for_dest_fs (ref filename, dest_fs);
        assert_false (changed);
        assert_cmpstr (filename, CompareOperator.EQ, "Valid:;*?\\<> name");
    });

    Test.add_func ("/FileUtils/make_filename_valid_msdos", () => {
        string filename = "Invalid:;*?\\<> name"; // 8 invalid characters
        string dest_fs = "msdos";
        bool changed = Files.FileUtils.make_file_name_valid_for_dest_fs (ref filename, dest_fs);
        assert_true (changed);
        assert_cmpstr (filename, CompareOperator.EQ, "Invalid________name");
    });

    /* Format time for progress output */
    Test.add_func ("/FileUtils/format_time_negative", () => {
        int time_unit;
        string formated_time = Files.FileUtils.format_time (-1, out time_unit);
        assert_cmpint (time_unit, CompareOperator.EQ, 0);
        assert_true (formated_time.contains ("0 seconds"));
    });

    Test.add_func ("/FileUtils/format_time_seconds", () => {
        int time_unit;
        string formated_time = Files.FileUtils.format_time (39, out time_unit);
        assert_cmpint (time_unit, CompareOperator.GT, 1);
        assert_true (formated_time.contains ("39 seconds"));
    });

    Test.add_func ("/FileUtils/format_time_minute", () => {
        int time_unit;
        string formated_time = Files.FileUtils.format_time (60, out time_unit);
        assert_cmpint (time_unit, CompareOperator.EQ, 1);
        assert_true (formated_time.contains ("1 minute"));
    });

    Test.add_func ("/FileUtils/format_time_hours_minutes", () => {
        int time_unit;
        string formated_time = Files.FileUtils.format_time (3720, out time_unit);
        assert_cmpint (time_unit, CompareOperator.EQ, 3);
        assert_true (formated_time.contains ("1 hour, 2 minutes"));
    });

    Test.add_func ("/FileUtils/format_time_approx", () => {
        int time_unit;
        string formated_time = Files.FileUtils.format_time (16000, out time_unit);
        assert_cmpint (time_unit, CompareOperator.EQ, 4);
        assert_true (formated_time.contains ("approximately 4 hours"));
    });

    Test.add_func ("/FileUtils/shorten_utf8_1", () => {
        string result = Files.FileUtils.shorten_utf8_string ("a", 2);
        assert_cmpstr (result, CompareOperator.EQ, "");
    });

    /* Shorten English strings (1 byte per character) */
    Test.add_func ("/FileUtils/shorten_utf8_2", () => {
        string result = Files.FileUtils.shorten_utf8_string ("abc", 2);
        assert_cmpstr (result, CompareOperator.EQ, "a");
    });

    /* Shorten Japanese strings (3 bytes per character) */
    Test.add_func ("/FileUtils/shorten_utf8_3", () => {
        string base_string = "試し";
        string result = Files.FileUtils.shorten_utf8_string (base_string, 1);
        assert_cmpstr (result, CompareOperator.EQ, "試");
    });

    Test.add_func ("/FileUtils/shorten_utf8_4", () => {
        string result = Files.FileUtils.shorten_utf8_string ("試し", 3);
        assert_cmpstr (result, CompareOperator.EQ, "試");
    });

    Test.add_func ("/FileUtils/shorten_utf8_5", () => {
        string result = Files.FileUtils.shorten_utf8_string ("試し", 4);
        assert_cmpstr (result, CompareOperator.EQ, "");
    });

    /* Get link names */
    Test.add_func ("/FileUtils/get_link_name_0", () => {
        string target = "path_to_link";
        string result = Files.FileUtils.get_link_name (target, 0);
        assert_cmpstr (result, CompareOperator.EQ, target);
    });

    Test.add_func ("/FileUtils/get_link_name_1", () => {
        string target = "target";
        string result = Files.FileUtils.get_link_name (target, 1);
        //Does this need to be translated?
        assert_true (result.contains (Files.FileUtils.LINK_TAG));
        assert_false (result.contains ("1"));
    });

    Test.add_func ("/FileUtils/get_link_name_ext_1", () => {
        string target = "Filename.ext";
        string result = Files.FileUtils.get_link_name (target, 1);
        assert_true (result.contains (".ext"));
        assert_true (result.contains ("link"));
    });

    Test.add_func ("/FileUtils/get_link_name_ext_11", () => {
        string target = "Filename.ext";
        string result = Files.FileUtils.get_link_name (target, 11);
        assert_cmpstr (result, CompareOperator.NE, target);
        assert_true (result.contains ("11"));
    });

    Test.add_func ("/FileUtils/get_link_name_11", () => {
        string target = "target";
        string result = Files.FileUtils.get_link_name (target, 11);
        assert_true (result.contains (Files.FileUtils.LINK_TAG));
        assert_true (result.contains ("11"));
    });

    Test.add_func ("/FileUtils/get_link_to_link", () => {
        string target = "target (link)";
        string result = Files.FileUtils.get_link_name (target, 1);
        var parts = result.split (Files.FileUtils.LINK_TAG);
        assert_cmpint (parts.length, CompareOperator.EQ, 3);
    });

    /* Get duplicate names */

    Test.add_func ("/FileUtils/get_duplicate_name_3_ext", () => {
        string name = "Filename.ext";

        var result = Files.FileUtils.get_duplicate_name (name, 1, -1, false);
        assert_true (result.contains (Files.FileUtils.COPY_TAG));

        result = Files.FileUtils.get_duplicate_name (result, 1, -1, false);
        assert_true (result.contains ("2"));

        result = Files.FileUtils.get_duplicate_name (result, 2, -1);
        assert_true (result.contains ("4"));
        var parts = result.split (Files.FileUtils.COPY_TAG);
        assert_cmpint (parts.length, CompareOperator.EQ, 2);
        assert_true (result.has_suffix (".ext"));
        assert_true (result.has_prefix ("Filename"));
    });

    Test.add_func ("/FileUtils/get_duplicate_4_ext", () => {
        string name = "Filename.mpeg";
        var result = Files.FileUtils.get_duplicate_name (name, 1, -1, false);
        assert_true (result.has_suffix ("mpeg"));
    });

    Test.add_func ("/FileUtils/get_duplicate_not_an_extension", () => {
        string name = "Filename.not.an.extension";
        var result = Files.FileUtils.get_duplicate_name (name, 1, -1, false);
        assert_false (result.has_suffix ("extension"));
    });

    Test.add_func ("/FileUtils/get_duplicate_no_extension", () => {
        string name = "Filename";
        var result = Files.FileUtils.get_duplicate_name (name, 1, -1, false);
        assert_true (result.has_suffix (Files.FileUtils.CLOSING_COPY_LINK_TAG));
    });

    Test.add_func ("/FileUtils/get_duplicate_no_extension_short", () => {
        string name = "F";
        var result = Files.FileUtils.get_duplicate_name (name, 1, -1, false);
        assert_true (result.has_suffix (Files.FileUtils.CLOSING_COPY_LINK_TAG));
    });

    Test.add_func ("/FileUtils/get_duplicate_embedded_tag", () => {
        string name = "foo(copy)bar.txt";
        var result = Files.FileUtils.get_duplicate_name (name, 1, -1, false);
        var parts = result.split ("(");
        assert_cmpint (parts.length, CompareOperator.EQ, 3);
        assert_true (result.contains ("foo"));
        assert_true (result.contains ("bar"));
        assert_true (result.has_suffix (".txt"));
    });

    Test.add_func ("/FileUtils/get_duplicate_embedded_tag_no_extension", () => {
        string name = "foo(copy)bar(copy 2)";
        var result = Files.FileUtils.get_duplicate_name (name, 1, -1, false);
        var parts = result.split ("(");
        assert_cmpint (parts.length, CompareOperator.EQ, 3);
        assert_true (result.contains ("foo"));
        assert_true (result.contains ("bar"));
        assert_true (result.contains ("3"));
    });

    /* Duplicating "Filename (link)" should yield "Filename (link 2)" not "Filename (link) (copy)" */
    Test.add_func ("/FileUtils/get_duplicate_link", () => {
        string name = "Filename ".concat (
             Files.FileUtils.OPENING_COPY_LINK_TAG, Files.FileUtils.LINK_TAG, Files.FileUtils.CLOSING_COPY_LINK_TAG, null
        );
        var result = Files.FileUtils.get_duplicate_name (name, 1, -1, true);
        assert_true (result.has_suffix (Files.FileUtils.CLOSING_COPY_LINK_TAG));
        assert_true (result.contains (Files.FileUtils.LINK_TAG));
        assert_false (result.contains (Files.FileUtils.COPY_TAG));
        assert_true (result.contains ("2"));
    });

    Test.add_func ("/FileUtils/get_duplicate_link_embedded_tag", () => {
        string name = "File(link)name ".concat (
             Files.FileUtils.OPENING_COPY_LINK_TAG, Files.FileUtils.LINK_TAG, Files.FileUtils.CLOSING_COPY_LINK_TAG, null
        );
        var result = Files.FileUtils.get_duplicate_name (name, 1, -1, true);
        assert_true (result.has_suffix (Files.FileUtils.CLOSING_COPY_LINK_TAG));
        assert_true (result.contains (Files.FileUtils.LINK_TAG));
        assert_false (result.contains (Files.FileUtils.COPY_TAG));
        assert_true (result.contains ("2"));
    });

    Test.add_func ("/FileUtils/disambiguate_path/conflicting", () => {
        var result = Files.FileUtils.disambiguate_uri (
            "/A/B/folder",
            "/A/C/folder"
        );
        assert_cmpstr (result, CompareOperator.EQ, "B/folder");
    });

    Test.add_func ("/FileUtils/disambiguate_path/different_length", () => {
        var result = Files.FileUtils.disambiguate_uri (
            "/A/B/folder",
            "X/A/B/folder"
        );
        assert_cmpstr (result, CompareOperator.EQ, "/A/B/folder");

        result = Files.FileUtils.disambiguate_uri (
            "X/A/B/folder",
            "/A/B/folder"
        );
        assert_cmpstr (result, CompareOperator.EQ, "X/A/B/folder");
    });

    Test.add_func ("/FileUtils/disambiguate_path/not_conflicting", () => {
        var result = Files.FileUtils.disambiguate_uri (
            "/A/B/folder",
            "/A/B/folder2"
        );
        assert_cmpstr (result, CompareOperator.EQ, "folder");
    });

    Test.add_func ("/FileUtils/disambiguate_path/equivalent", () => {
        var result = Files.FileUtils.disambiguate_uri (
            "/A/B/folder",
            "file:///A/B/folder"
        );
        assert_cmpstr (result, CompareOperator.EQ, "folder");

        result = Files.FileUtils.disambiguate_uri (
            "file:///A/B/folder",
             "/A/B/folder"
        );
        assert_cmpstr (result, CompareOperator.EQ, "folder");
    });

    Test.add_func ("/FileUtils/disambiguate_path/different_scheme", () => {
        var result = Files.FileUtils.disambiguate_uri (
            "/A/B/folder",
            "smb:///A/B/folder"
        );
        assert_cmpstr (result, CompareOperator.EQ, "/A/B/folder");

        result = Files.FileUtils.disambiguate_uri (
            "smb:///A/B/folder",
            "/A/B/folder"
        );
        assert_cmpstr (result, CompareOperator.EQ, "smb:///A/B/folder");
    });
}

int main (string[] args) {
    Test.init (ref args);

    add_file_utils_tests ();
    return Test.run ();
}
