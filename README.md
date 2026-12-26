# Files
[![Packaging status](https://repology.org/badge/tiny-repos/elementary-files.svg)](https://repology.org/metapackage/pantheon-files)
[![Translation status](https://l10n.elementary.io/widgets/files/-/svg-badge.svg)](https://l10n.elementary.io/projects/files/?utm_source=widget)

![Files Screenshot](data/screenshot-grid.png?raw=true)
![Files Screenshot](data/screenshot-list.png?raw=true)
![Files Screenshot](data/screenshot-column.png?raw=true)

## Building, Testing, and Installation

You'll need the following dependencies:
* meson
* valac
* libcanberra-dev
* libcloudproviders-dev >= 0.3.0
* libdbus-glib-1-dev
* libgee-0.8-dev
* libgit2-glib-1.0-dev
* libglib2.0-dev
* libadwaita-1-dev
* libgranite-9-dev
* libgtk-4-dev >= 4.14
* libpango1.0-dev
* marble-9 >= 27.0
* libportal-dev
* libportal-gtk4-dev
* libsqlite3-dev
* libunity-dev

Run `meson build` to configure the build environment. Change to the build directory and run `ninja` to build

```bash
meson build --prefix=/usr
cd build
ninja
```

The port to GTK 4 is under way: only `libcore` and the daemon build by default. `-Dapp=true` adds the app, its
plugins and the file chooser portal.

To run the tests without touching your desktop, build them (`ninja meson-test-prereq`), then from the source
directory run `tests/run.sh build`.

To install, use `ninja install`, then execute with `com.oculusdesktop.files`

```bash
sudo ninja install
com.oculusdesktop.files
```
