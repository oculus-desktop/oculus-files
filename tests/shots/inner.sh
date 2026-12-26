#!/bin/bash
# Starts one build of Files for a screenshot run, with the SDK as /usr (see shoot.py).
# Env: RUN (this run's folder), STAGE (the build's prefix), SCHEME (light or dark), VIEW (icon, list, miller_columns),
# WINDOW_STATE (normal or maximized)
set -e
export HOME=$RUN/home XDG_CONFIG_HOME=$RUN/config XDG_DATA_HOME=$RUN/data XDG_CACHE_HOME=$RUN/home/.cache
export GDK_BACKEND=wayland GSK_RENDERER=cairo GTK_A11Y=none NO_AT_BRIDGE=1 GSETTINGS_BACKEND=keyfile
# No system bus: Granite would otherwise take the colour scheme of whoever runs this, and the mounts would differ
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/nonexistent GIO_USE_VOLUME_MONITOR=unix GIO_USE_VFS=local
export LANG=C.UTF-8 LC_ALL=C.UTF-8 TZ=UTC USER=oculus
dark=0
[ "$SCHEME" = dark ] && dark=1
theme=io.elementary.stylesheet.blueberry
for v in 3.0 4.0; do
    mkdir -p "$XDG_CONFIG_HOME/gtk-$v"
    {
        printf '[Settings]\ngtk-theme-name=%s\ngtk-icon-theme-name=elementary\ngtk-font-name=Inter 9\n' $theme
        printf 'gtk-application-prefer-dark-theme=%s\ngtk-enable-animations=0\ngtk-cursor-blink=0\n' $dark
        [ $v = 4.0 ] && [ $dark = 1 ] && printf 'gtk-interface-color-scheme=dark\n'
    } > "$XDG_CONFIG_HOME/gtk-$v/settings.ini"
done
# The dark variant of the theme
if [ $dark = 1 ]; then export GTK_THEME=$theme:dark ADW_DEBUG_COLOR_SCHEME=prefer-dark; fi

# The bookmarks a new account has
for dir in DESKTOP:Desktop DOCUMENTS:Documents DOWNLOAD:Downloads MUSIC:Music PICTURES:Pictures PUBLICSHARE:Public \
           TEMPLATES:Templates VIDEOS:Videos; do
    printf 'XDG_%s_DIR="$HOME/%s"\n' "${dir%:*}" "${dir#*:}"
done > "$XDG_CONFIG_HOME/user-dirs.dirs"

mkdir -p "$XDG_CONFIG_HOME/glib-2.0/settings"
cat > "$XDG_CONFIG_HOME/glib-2.0/settings/keyfile" <<EOF
[org/gnome/desktop/interface]
font-name='Inter 9'
document-font-name='Open Sans 10'
gtk-theme='$theme'
color-scheme='$([ $dark = 1 ] && echo prefer-dark || echo default)'
icon-theme='elementary'
enable-animations=false
cursor-blink=false

[org/gnome/desktop/wm/preferences]
button-layout='close:maximize'

[io/elementary/files/preferences]
window-state='${WINDOW_STATE:-normal}'
default-viewmode='${VIEW:-icon}'
restore-tabs=false
EOF

export GSETTINGS_SCHEMA_DIR=$STAGE/share/glib-2.0/schemas XDG_DATA_DIRS=$STAGE/share:/usr/share
export LD_LIBRARY_PATH=$STAGE/lib:$STAGE/lib64${MARBLE_PREFIX:+:$MARBLE_PREFIX/lib:$MARBLE_PREFIX/lib64}
exec ${WRAP:-} "$STAGE/bin/com.oculusdesktop.files" "$@"
