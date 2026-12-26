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

void add_icon_info_tests () {
    Test.add_func ("/MarlinIconInfo/goffile_icon_update", goffile_icon_update_test);
    var suite = new TestSuite ("MarlinIconInfo");
    themed_case = new CacheCase (themed_cache_and_ref_test);
    suite.add (new TestCase ("themed_cache_and_ref", themed_case.set_up, themed_case.run, themed_case.tear_down));
    local_case = new CacheCase (loadable_cache_and_ref_test_local);
    suite.add (new TestCase ("loadable_cache_and_ref_local", local_case.set_up, local_case.run, local_case.tear_down));
    remote_case = new CacheCase (loadable_cache_and_ref_test_remote);
    suite.add (new TestCase ("loadable_cache_and_ref_remote", remote_case.set_up, remote_case.run, remote_case.tear_down));
    TestSuite.get_root ().add_suite ((owned) suite);
}

const uint REAP_TIME_MSEC = 20; //Must be higher than 10.

CacheCase themed_case;
CacheCase local_case;
CacheCase remote_case;

/* Empty icon caches with a short reap time, emptied again afterwards */
class CacheCase {
    private TestFunc body;

    public CacheCase (owned TestFunc body) {
        this.body = (owned) body;
    }

    public void set_up (void* fixture) {
        Files.IconInfo.clear_caches ();
        Files.IconInfo.set_reap_time (REAP_TIME_MSEC);
    }

    public void run (void* fixture) {
        body ();
    }

    public void tear_down (void* fixture) {
        Files.IconInfo.clear_caches ();
    }
}

void goffile_icon_update_test () {
    string test_file_path = Path.build_filename (Config.TESTDATA_DIR, "images", "testimage.png");
    Files.File file = Files.File.get_by_uri (test_file_path);
    assert_nonnull (file);
    stderr.printf ("\n\rquery update file %s\n\r", file.uri);
    file.query_update ();
    assert_null (file.paintable);
    file.update_icon (128, 1);
    assert_nonnull (file.paintable);
    assert_cmpint (file.pix_size, CompareOperator.EQ, 128);
    file.update_icon (32, 1);
    assert_cmpint (file.pix_size, CompareOperator.EQ, 32);
}

void themed_cache_and_ref_test () {
    string test_file_path = Path.build_filename (Config.TESTDATA_DIR, "images", "testimage.png");
    Files.File file = Files.File.get_by_uri (test_file_path);
    assert_nonnull (file);
    file.query_update ();
    /* file.paintable might exist if tests run while Files instance also recently runn and displayed test image */
    file.paintable = null;
    file.update_icon (128, 1);
    assert_nonnull (file.paintable);
    assert_cmpuint (Files.IconInfo.loadable_icon_cache_info (), CompareOperator.EQ, 0); // GTK keeps themed icons itself

    file.update_icon (32, 1);
}

void loadable_cache_and_ref_test_local () {
    string test_file_path = Path.build_filename (Config.TESTDATA_DIR, "images", "testimage.jpg");
    Files.File file = Files.File.get_by_uri (test_file_path);
    /* file.paintable might exist if tests run while Files instance was recently run and displayed test image */
    file.paintable = null;
    file.is_remote = false;
    file.query_update ();
    file.thumbstate = Files.File.ThumbState.READY;
    /* We need to provide our own thumbnail and path for CI */
    file.thumbnail_path = Path.build_filename (Config.TESTDATA_DIR, "images", "testimage.jpg.thumb.png");
    file.update_icon (128, 1);
    assert_nonnull (file.paintable);
    assert_cmpuint (file.paintable.ref_count, CompareOperator.EQ, 1); //Local thumbnails not cached

    file.update_icon (32, 1);
}

void loadable_cache_and_ref_test_remote () {
    string test_file_path = Path.build_filename (Config.TESTDATA_DIR, "images", "testimage.jpg");
    Files.File file = Files.File.get_by_uri (test_file_path);
    /* file.paintable might exist if tests run while Files instance was recently run and displayed test image */
    file.paintable = null;
    file.is_remote = true;
    file.query_update ();
    file.thumbstate = Files.File.ThumbState.READY;
    /* We need to provide our own thumbnail and path for CI */
    file.thumbnail_path = Path.build_filename (Config.TESTDATA_DIR, "images", "testimage.jpg.thumb.png");
    file.update_icon (128, 1);
    assert_nonnull (file.paintable);
    assert_cmpuint (file.paintable.ref_count, CompareOperator.EQ, 2); //Remote thumbnail is cached so an extra ref
    assert_cmpuint (Files.IconInfo.loadable_icon_cache_info (), CompareOperator.EQ, 1);

    file.update_icon (32, 1);

    /* A new cache entry is made for different size */
    assert_cmpuint (Files.IconInfo.loadable_icon_cache_info (), CompareOperator.EQ, 2);

    /* IconInfo should remain in case for 6 * REAP_TIME_MSEC */
    var loop = new MainLoop ();
    Timeout.add (REAP_TIME_MSEC * 2, () => {
        /* Icons should NOT be reaped yet */
        assert_cmpuint (Files.IconInfo.loadable_icon_cache_info (), CompareOperator.EQ, 1);
        loop.quit ();
        return GLib.Source.REMOVE;
    });
    loop.run ();

     file.paintable = null;

    loop = new MainLoop ();
    Timeout.add (REAP_TIME_MSEC * 12, () => {
        /* Icon should be reaped by now */
        assert_cmpuint (Files.IconInfo.loadable_icon_cache_info (), CompareOperator.EQ, 0);
        loop.quit ();
        return GLib.Source.REMOVE;
    });
    loop.run ();
}

int main (string[] args) {
    Test.init (ref args);
    if (!Gtk.init_check ()) {
        return 77; // Icons need a display
    }

    add_icon_info_tests ();

    return Test.run ();
}
