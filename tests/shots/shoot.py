#!/usr/bin/env python3
"""Screenshots of one build of Files in every state of states.py, on a private headless mutter with real input.

  shoot.py PREFIX OUT [--scheme light|dark] [--only NAME ...]

PREFIX is where the build is installed (an empty file named gtk3 in it marks a GTK 3 build). Compare two OUT folders
with compare.py. Both builds get the same home folder, window, fonts and clicks.
Needs mutter, python3-gobject, PipeWire and the Oculus SDK flatpak (its /usr holds the theme, icons and libraries).
"""
import argparse
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
SDK = "/var/lib/flatpak/runtime/com.oculusdesktop.Sdk/x86_64/27.0/active/files"
INTER = "/usr/share/fonts/rsms-inter-fonts"
# The same folder for every build, as it shows in the path bar and Properties
RUN = "/tmp/files-shots"

# A private bus with no service activation: nothing of the desktop's gets started on it
BUS_CONF = """<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-BUS Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>session</type><listen>unix:tmpdir=/tmp</listen>
<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy>
</busconfig>
"""

NAMED = {"return": 0xff0d, "tab": 0xff09, "escape": 0xff1b, "backspace": 0xff08, "delete": 0xffff, "home": 0xff50,
         "end": 0xff57, "left": 0xff51, "up": 0xff52, "right": 0xff53, "down": 0xff54, "menu": 0xff67, "space": 0x20,
         "ctrl": 0xffe3, "shift": 0xffe1, "alt": 0xffe9, "plus": 0x2b, "minus": 0x2d}
NAMED.update({"f%d" % n: 0xffbd + n for n in range(1, 13)})


def write_png(path, width, height, rgb, stride):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data))
    raw = b"".join(b"\0" + rgb[y * stride:y * stride + width * 3] for y in range(height))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 4)) + chunk(b"IEND", b""))


class Screen:
    """A headless mutter with a monitor to record and a remote desktop session to drive it"""

    def __init__(self, runtime):
        from gi.repository import Gio, GLib, Gst
        self.Gio, self.GLib, self.Gst = Gio, GLib, Gst
        self.runtime = runtime
        self.wayland = "files-shots"
        real_runtime = "/run/user/%d" % os.getuid()
        os.environ.update({"XDG_RUNTIME_DIR": runtime, "PIPEWIRE_RUNTIME_DIR": real_runtime})
        self.mutter = subprocess.Popen(["mutter", "--headless", "--wayland", "--no-x11",
                                        "--wayland-display=" + self.wayland, "--virtual-monitor", "1280x800"],
                                       stdout=open(RUN + "/mutter.log", "w"), stderr=subprocess.STDOUT)
        self.bus = Gio.bus_get_sync(Gio.BusType.SESSION)
        rd_name, sc_name = "org.gnome.Mutter.RemoteDesktop", "org.gnome.Mutter.ScreenCast"
        for attempt in range(60):
            try:
                self.rd = self.call(rd_name, "/org/gnome/Mutter/RemoteDesktop", rd_name, "CreateSession")[0]
                break
            except GLib.Error:
                if attempt == 59:
                    raise
                time.sleep(0.25)
        sid = self.call(rd_name, self.rd, "org.freedesktop.DBus.Properties", "Get",
                        GLib.Variant("(ss)", (rd_name + ".Session", "SessionId")))[0]
        cast = self.call(sc_name, "/org/gnome/Mutter/ScreenCast", sc_name, "CreateSession",
                         GLib.Variant("(a{sv})", ({"remote-desktop-session-id": GLib.Variant("s", sid)},)))[0]
        self.stream = self.call(sc_name, cast, sc_name + ".Session", "RecordMonitor",
                                GLib.Variant("(sa{sv})", ("Meta-0", {"cursor-mode": GLib.Variant("u", 0)})))[0]
        loop = GLib.MainLoop()
        node = {}

        def added(*args):
            node["id"] = args[5].unpack()[0]
            loop.quit()

        self.bus.signal_subscribe(None, sc_name + ".Stream", "PipeWireStreamAdded", self.stream, None,
                                  Gio.DBusSignalFlags.NONE, added)
        self.call(rd_name, self.rd, rd_name + ".Session", "Start")
        timeout = GLib.timeout_add_seconds(10, loop.quit)
        loop.run()
        if "id" not in node:
            raise RuntimeError("mutter gave no screen cast")
        GLib.source_remove(timeout)
        Gst.init(None)
        self.pipeline = Gst.parse_launch("pipewiresrc path=%d always-copy=true ! videoconvert ! video/x-raw,format=RGB ! "
                                         "appsink name=sink max-buffers=1 drop=true sync=false" % node["id"])
        self.sink = self.pipeline.get_by_name("sink")
        self.pipeline.set_state(Gst.State.PLAYING)
        self.frame = None

    def call(self, dest, path, iface, method, args=None):
        return self.bus.call_sync(dest, path, iface, method, args, None, self.Gio.DBusCallFlags.NONE, 10000, None).unpack()

    def session(self, method, signature, values):
        self.call("org.gnome.Mutter.RemoteDesktop", self.rd, "org.gnome.Mutter.RemoteDesktop.Session", method,
                  self.GLib.Variant(signature, values))

    def grab(self, wait=0.1):
        sample = self.sink.emit("try-pull-sample", int(wait * self.Gst.SECOND))
        if sample is not None:
            structure = sample.get_caps().get_structure(0)
            buf = sample.get_buffer()
            self.frame = (structure.get_value("width"), structure.get_value("height"),
                          buf.extract_dup(0, buf.get_size()))
        return sample is not None

    def settle(self, quiet=0.8, limit=6.0):
        """Reads frames until nothing has been redrawn for a while"""
        start = last = time.monotonic()
        while time.monotonic() - start < limit:
            previous = self.frame
            if self.grab() and (previous is None or previous[2] != self.frame[2]):
                last = time.monotonic()
            elif time.monotonic() - last > quiet:
                return

    def shot(self, path):
        self.settle()
        width, height, data = self.frame
        write_png(path, width, height, data, len(data) // height)

    def move(self, x, y):
        self.session("NotifyPointerMotionAbsolute", "(sdd)", (self.stream, float(x), float(y)))
        time.sleep(0.05)

    def click(self, x, y, button=0x110, count=1):
        self.move(x, y)
        time.sleep(0.1)
        for _ in range(count):
            self.session("NotifyPointerButton", "(ib)", (button, True))
            time.sleep(0.03)
            self.session("NotifyPointerButton", "(ib)", (button, False))
            time.sleep(0.05)

    def key(self, combo):
        parts = combo.split("+")
        syms = [NAMED[p.lower()] if p.lower() in NAMED else ord(p) for p in parts]
        for sym in syms:
            self.session("NotifyKeyboardKeysym", "(ub)", (sym, True))
            time.sleep(0.02)
        for sym in reversed(syms):
            self.session("NotifyKeyboardKeysym", "(ub)", (sym, False))
            time.sleep(0.02)

    def type(self, text):
        for char in text:
            self.key("space" if char == " " else char)

    def stop(self):
        self.pipeline.set_state(self.Gst.State.NULL)
        self.mutter.terminate()
        self.mutter.wait()


def launch(screen, prefix, scheme, state):
    """Files, in the SDK's sandbox, over a freshly seeded home"""
    home = RUN + "/home"
    shutil.rmtree(RUN + "/config", ignore_errors=True)
    shutil.rmtree(RUN + "/data", ignore_errors=True)
    subprocess.run([sys.executable, HERE + "/seed.py", home], check=True)
    shutil.copytree(INTER, RUN + "/data/fonts")

    env = dict(os.environ)
    env.update({"RUN": RUN, "STAGE": prefix, "SCHEME": scheme, "VIEW": state.get("view", "icon"),
                "WINDOW_STATE": state.get("window", "normal"),
                "WAYLAND_DISPLAY": "%s/%s" % (screen.runtime, screen.wayland)})
    path = state.get("path", "Documents")
    args = [home + "/" + path if path else home]
    command = ["bwrap", "--dev-bind", "/", "/", "--bind", SDK, "/usr",
               "--ro-bind", SDK + "/etc/ld.so.cache", "/etc/ld.so.cache", "--die-with-parent",
               "/usr/bin/bash", HERE + "/inner.sh"] + args
    return subprocess.Popen(command, env=env, stdout=open(RUN + "/app.log", "a"), stderr=subprocess.STDOUT)


def run(screen, state, out):
    for step in state.get("steps", []):
        action = step[0]
        if action == "click":
            screen.click(*step[1:])
        elif action == "right":
            screen.click(step[1], step[2], 0x111)
        elif action == "double":
            screen.click(step[1], step[2], count=2)
        elif action == "move":
            screen.move(*step[1:])
        elif action == "key":
            for combo in step[1:]:
                screen.key(combo)
                screen.settle(0.3, 3)
        elif action == "type":
            screen.type(step[1])
        elif action == "wait":
            time.sleep(step[1])
        screen.settle(0.4, 4)
    screen.shot("%s/%s.png" % (out, state["name"]))


def serve(options):
    sys.path.insert(0, HERE)
    import states
    import gi
    gi.require_version("Gst", "1.0")

    prefix = os.path.abspath(options.prefix)
    out = os.path.abspath(options.out)
    os.makedirs(out, exist_ok=True)
    runtime = tempfile.mkdtemp(dir=RUN)
    screen = Screen(runtime)
    failed = []
    try:
        for state in states.STATES:
            if options.only and state["name"] not in options.only:
                continue
            app = launch(screen, prefix, options.scheme, state)
            time.sleep(2)
            screen.settle(1.0, 10)
            # Away from anything that would light up under the pointer
            screen.move(1270, 790)
            run(screen, state, out)
            if app.poll() is not None:
                failed.append(state["name"])
            app.terminate()
            app.wait(10)
            screen.settle(0.5, 3)
            print(state["name"], flush=True)
    finally:
        screen.stop()
    if failed:
        sys.exit("Files exited during: " + " ".join(failed))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("prefix")
    parser.add_argument("out")
    parser.add_argument("--scheme", default="light", choices=["light", "dark"])
    parser.add_argument("--only", nargs="*")
    parser.add_argument("--serving", action="store_true", help=argparse.SUPPRESS)
    options = parser.parse_args()
    if options.serving:
        serve(options)
        return
    shutil.rmtree(RUN, ignore_errors=True)
    os.makedirs(RUN)
    with open(RUN + "/session.conf", "w") as f:
        f.write(BUS_CONF)
    os.execvp("dbus-run-session", ["dbus-run-session", "--config-file=" + RUN + "/session.conf", "--", sys.executable,
                                   os.path.abspath(__file__), "--serving"] + sys.argv[1:])


if __name__ == "__main__":
    main()
