#!/bin/sh
# Runs the tests of a build on a private headless mutter and bus, never on the live desktop, with the Oculus SDK as
# /usr. Build first, in the SDK, including the tests: ninja -C BUILD meson-test-prereq
#
#   tests/run.sh BUILD [meson test arguments...]
#
# MARBLE_PREFIX is where a Marble newer than the SDK's is installed, if the build used one.
# Needs mutter, dbus-daemon, python3-gobject, bwrap and the com.oculusdesktop.Sdk flatpak.
set -e
# Everything, mutter included, on a bus of its own that starts no services
if [ -z "${FILES_TEST_BUS:-}" ]; then
    conf=$(mktemp /tmp/files-tests-bus-XXXXXX)
    cat > "$conf" <<CONF
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-BUS Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>session</type><listen>unix:tmpdir=/tmp</listen>
<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy>
</busconfig>
CONF
    status=0
    FILES_TEST_BUS=1 dbus-run-session --config-file="$conf" -- "$(realpath "$0")" "$@" || status=$?
    rm -f "$conf"
    exit $status
fi
build=$(realpath "$1"); shift
source_dir=$(dirname "$(dirname "$(realpath "$0")")")
sdk=${SDK:-/var/lib/flatpak/runtime/com.oculusdesktop.Sdk/x86_64/27.0/active/files}
run=$(mktemp -d /tmp/files-tests-XXXXXX)
chmod 700 "$run"
mutter_pid=
seat_pid=
trap '[ -z "$seat_pid" ] || kill "$seat_pid" 2>/dev/null; [ -z "$mutter_pid" ] || kill "$mutter_pid" 2>/dev/null
      rm -rf "$run"' EXIT

mkdir -p "$run/bin" "$run/lib" "$run/schemas" "$run/runtime"
chmod 700 "$run/runtime"
# The SDK has no dbus-daemon, which GTestDBus starts
cp /usr/bin/dbus-daemon "$run/bin/dbus-daemon.real"
for lib in $(ldd /usr/bin/dbus-daemon | awk '$3 ~ /^\// { print $3 }'); do
    [ -e "$sdk/lib64/$(basename "$lib")" ] || cp "$lib" "$run/lib/"
done
printf '#!/bin/sh\nLD_LIBRARY_PATH=%s exec %s "$@"\n' "$run/lib" "$run/bin/dbus-daemon.real" > "$run/bin/dbus-daemon"
chmod +x "$run/bin/dbus-daemon"
cp "$source_dir"/data/schemas/*.gschema.xml "$run/schemas/"

XDG_RUNTIME_DIR=$run/runtime mutter --headless --wayland --no-x11 --wayland-display=files-tests \
    --virtual-monitor 1280x800 > "$run/mutter.log" 2>&1 &
mutter_pid=$!
for i in $(seq 50); do
    [ -S "$run/runtime/files-tests" ] && break
    sleep 0.2
done
python3 "$source_dir/tests/seat.py" "$run/seat-ready" > "$run/seat.log" 2>&1 &
seat_pid=$!
for i in $(seq 75); do
    [ -e "$run/seat-ready" ] && break
    sleep 0.2
done
[ -e "$run/seat-ready" ] || { cat "$run/seat.log" >&2; exit 1; }

lib=
[ -z "${MARBLE_PREFIX:-}" ] || lib=$MARBLE_PREFIX/lib64:$MARBLE_PREFIX/lib
bwrap --dev-bind / / --bind "$sdk" /usr --ro-bind "$sdk/etc/ld.so.cache" /etc/ld.so.cache --die-with-parent -- \
    env PATH="$run/bin:/usr/bin" LD_LIBRARY_PATH="$lib" XDG_RUNTIME_DIR="$run/runtime" WAYLAND_DISPLAY="$run/runtime/files-tests" \
        XDG_DATA_DIRS=/usr/share GDK_BACKEND=wayland GSK_RENDERER=cairo GTK_A11Y=none NO_AT_BRIDGE=1 \
        DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent DBUS_SYSTEM_BUS_ADDRESS=unix:path=/nonexistent \
        GIO_USE_VFS=local GIO_USE_VOLUME_MONITOR=unix FILES_TEST_INPUT_BUS="$DBUS_SESSION_BUS_ADDRESS" LANG=C.UTF-8 LC_ALL=C.UTF-8 \
        sh -c 'glib-compile-schemas "$1" && export GSETTINGS_SCHEMA_DIR="$1" && shift && exec meson test --no-rebuild "$@"' \
        sh "$run/schemas" -C "$build" "$@"
