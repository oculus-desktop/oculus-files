/* The thumbnailer client against a fake tumbler on the private session bus. */
using TestSupport;

[DBus (name = "org.freedesktop.thumbnails.Thumbnailer1")]
public class FakeTumbler : Object {
    public signal void started (uint handle);
    public signal void finished (uint handle);
    public signal void ready (uint handle, string[] uris);
    public signal void error (uint handle, string[] failed_uris, int error_code, string message);

    private uint last_handle = 0;

    public uint queue (string[] uris, string[] mime_types, string flavor,
                       string scheduler, uint handle_to_unqueue) throws DBusError, IOError {
        var handle = ++last_handle;
        var requested = uris;
        var source = new IdleSource ();
        source.set_callback (() => {
            // Files named "bad" fail, everything else is thumbnailed
            string[] good = {};
            string[] bad = {};
            foreach (unowned string uri in requested) {
                if (uri.has_suffix ("bad.png")) {
                    bad += uri;
                } else {
                    good += uri;
                }
            }

            started (handle);
            if (good.length > 0) {
                ready (handle, good);
            }

            if (bad.length > 0) {
                error (handle, bad, 1, "cannot");
            }

            finished (handle);
            return Source.REMOVE;
        });
        source.attach (MainContext.get_thread_default ());
        return handle;
    }

    public void dequeue (uint handle) throws DBusError, IOError {}

    public void get_supported (out string[] uri_schemes, out string[] mime_types) throws DBusError, IOError {
        uri_schemes = { "file" };
        mime_types = { "image/png" };
    }
}

/* The client makes blocking calls, so the fake answers from its own thread */
void start_fake () {
    var ready = new AsyncQueue<string> ();
    new Thread<void> ("tumbler", () => {
        var context = new MainContext ();
        context.push_thread_default ();
        try {
            var connection = Bus.get_sync (BusType.SESSION);
            connection.register_object ("/org/freedesktop/thumbnails/Thumbnailer1", new FakeTumbler ());
            var loop = new MainLoop (context);
            Bus.own_name_on_connection (connection, "org.freedesktop.thumbnails.Thumbnailer1",
                                        BusNameOwnerFlags.NONE, () => ready.push ("owned"));
            loop.run ();
        } catch (Error e) {
            error (e.message);
        }
    });
    ready.pop ();
}

Files.File info_for (File location) {
    var file = Files.File.get (location);
    file.query_update ();
    return file;
}

File png (string dir, string name) {
    var pixbuf = new Gdk.Pixbuf (Gdk.Colorspace.RGB, false, 8, 8, 8);
    pixbuf.fill (0x336699ffu);
    var path = Path.build_filename (dir, name);
    try {
        pixbuf.save (path, "png");
    } catch (Error e) {
        error (e.message);
    }

    return File.new_for_path (path);
}

void test_thumbnail_states () {
    var thumbnailer = Files.Thumbnailer.get ();
    var dir = scratch ();
    var good = info_for (png (dir, "good.png"));
    var bad = info_for (png (dir, "bad.png"));
    var text = info_for (write (dir, "words.txt"));

    var finished = 0;
    thumbnailer.finished.connect (() => finished++);

    int request;
    assert_false (thumbnailer.queue_file (text, out request));
    assert_cmpint (request, CompareOperator.EQ, -1);
    assert_cmpuint (text.thumbstate, CompareOperator.EQ, Files.File.ThumbState.NONE);

    var files = new List<Files.File> ();
    files.append (good);
    files.append (bad);
    files.append (text);
    assert_true (thumbnailer.queue_files (files, out request));
    assert_cmpint (request, CompareOperator.GT, 0);
    assert_cmpuint (good.thumbstate, CompareOperator.EQ, Files.File.ThumbState.LOADING);

    wait_until (() => finished > 0);
    spin (100);
    assert_cmpuint (good.thumbstate, CompareOperator.EQ, Files.File.ThumbState.READY);
    assert_cmpuint (bad.thumbstate, CompareOperator.EQ, Files.File.ThumbState.NONE);
}

int main (string[] args) {
    // A bus of our own, so that a real thumbnailer on the person's session is never involved
    if (Environment.find_program_in_path ("dbus-daemon") == null) {
        return 77;
    }

    var bus = new TestDBus (TestDBusFlags.NONE);
    var display = Environment.get_variable ("DISPLAY"); // up () unsets it
    bus.up ();
    if (display != null) {
        Environment.set_variable ("DISPLAY", display, true);
    }

    if (!setup (ref args)) {
        bus.stop ();
        return 77;
    }

    start_fake ();
    Test.add_func ("/thumbnailer/states", test_thumbnail_states);
    var result = Test.run ();
    // Not down (), which waits for the shared connection to be released by the service thread
    bus.stop ();
    Process.exit (result); // disposing of the TestDBus would wait half a minute
}
