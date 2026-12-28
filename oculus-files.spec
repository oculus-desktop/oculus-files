
Name:           oculus-files
Version:        27.0
Release:        %autorelease -b 23
Summary:        File manager of Oculus Desktop
License:        GPL-3.0-only AND GPL-3.0-or-later AND GPL-2.0-or-later AND LGPL-2.1-or-later AND LGPL-3.0-only
URL:            https://github.com/oculus-desktop/oculus-files
# This spec lives in the source repository; the archive is "git archive" of the released commit
Source0:        %{name}-%{version}.tar.gz

BuildRequires:  meson
BuildRequires:  xorg-x11-server-Xvfb
BuildRequires:  dbus-daemon
BuildRequires:  gcc
BuildRequires:  vala
BuildRequires:  gettext
BuildRequires:  desktop-file-utils
BuildRequires:  libappstream-glib
BuildRequires:  sassc
BuildRequires:  git
BuildRequires:  pkgconfig(cloudproviders)
BuildRequires:  pkgconfig(granite-9)
BuildRequires:  pkgconfig(gtk4)
BuildRequires:  pkgconfig(gtk4-wayland)
BuildRequires:  pkgconfig(gtk4-x11)
BuildRequires:  pkgconfig(x11)
BuildRequires:  pkgconfig(libadwaita-1)
BuildRequires:  pkgconfig(libportal-gtk4)
BuildRequires:  pkgconfig(marble-9)
BuildRequires:  pkgconfig(gee-0.8)
BuildRequires:  pkgconfig(gio-2.0)
BuildRequires:  pkgconfig(gio-unix-2.0)
BuildRequires:  pkgconfig(glib-2.0) >= 2.91
Requires:       glib2 >= 2.91
BuildRequires:  pkgconfig(gmodule-2.0)
BuildRequires:  pkgconfig(gobject-2.0)
BuildRequires:  pkgconfig(libcanberra)
BuildRequires:  pkgconfig(libgit2-glib-1.0)
BuildRequires:  pkgconfig(libportal)
BuildRequires:  pkgconfig(pango)
BuildRequires:  pkgconfig(poppler-glib)
BuildRequires:  pkgconfig(sqlite3)
BuildRequires:  pkgconfig(systemd)
BuildRequires:  pkgconfig(json-glib-1.0)
# Past folders are recorded and searched in the activity log
Requires:       oculus-activity

BuildRequires:  systemd-rpm-macros

%description
Browse, search and organise files, and pick them in the file dialogs of other
apps.

It originated at elementary OS (https://github.com/elementary/files) and is now
maintained by Oculus Desktop.

%package devel
Summary:        Development files for %{name}
Requires:       %{name}%{?_isa} = %{version}-%{release}

%description devel
Headers, bindings and pkg-config file of %{name}.

%prep
%autosetup

%build
%meson 
%meson_build

%install
%meson_install
%find_lang com.oculusdesktop.files

%check
# as the repositories' CI runs them: a virtual X display, no accessibility bus, software rendering
export LANG=C.UTF-8 NO_AT_BRIDGE=1 GTK_A11Y=none GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GDK_BACKEND=x11
export XDG_RUNTIME_DIR="$(mktemp -d)"
# these four decode pictures, and glycin's sandbox cannot start in a build root; CI runs them
xvfb-run -a -s '-screen 0 1280x800x24' dbus-run-session -- meson test -C %{_vpath_builddir} --print-errorlogs --timeout-multiplier 3 \
    $(meson test -C %{_vpath_builddir} --list | grep -vE ':(MarlinIconInfoTests|ListModelTests|ClipboardTests|ThumbnailerTests)$')

%post
%systemd_user_post com.oculusdesktop.files.xdg-desktop-portal.service

%preun
%systemd_user_preun com.oculusdesktop.files.xdg-desktop-portal.service

%postun
%systemd_user_postun com.oculusdesktop.files.xdg-desktop-portal.service

%files -f com.oculusdesktop.files.lang
%license COPYING
%{_bindir}/com.oculusdesktop.files
%{_bindir}/com.oculusdesktop.files-daemon
%{_bindir}/com.oculusdesktop.files-pkexec
%{_userunitdir}/com.oculusdesktop.files.xdg-desktop-portal.service
%{_libdir}/com.oculusdesktop.files/
%{_libdir}/libpantheon-files-core.so.8
%{_libdir}/libpantheon-files-core.so.8.0.0
%{_datadir}/applications/com.oculusdesktop.files.desktop
%{_datadir}/dbus-1/services/com.oculusdesktop.files.Filemanager1.service
%{_datadir}/dbus-1/services/com.oculusdesktop.files.service
%{_datadir}/dbus-1/services/org.freedesktop.impl.portal.desktop.oculus.files.service
%{_datadir}/glib-2.0/schemas/com.oculusdesktop.files.gschema.xml
%{_metainfodir}/com.oculusdesktop.files.metainfo.xml
%{_datadir}/polkit-1/actions/com.oculusdesktop.files.policy
%{_datadir}/xdg-desktop-portal/portals/com.oculusdesktop.files.portal

%files devel
%{_includedir}/pantheon-files-core/
%{_libdir}/libpantheon-files-core.so
%{_libdir}/pkgconfig/pantheon-files-core.pc
%{_datadir}/vala/vapi/pantheon-files-core.vapi

%changelog
%autochangelog
