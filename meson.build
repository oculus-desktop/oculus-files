project(
    'com.oculusdesktop.files',
    'vala', 'c',
    version: '27.0',
    meson_version: '>= 0.59.0'
)

#
# Meson module imports
#
pkg = import('pkgconfig')
i18n = import('i18n')

#
# Define the global directories and variables
#
plugin_dir = join_paths(get_option('prefix'), get_option('libdir'), meson.project_name(), 'plugins')

add_project_arguments(
    ['-DGETTEXT_PACKAGE="' + meson.project_name() + '"',
    '-w'],
    language:'c'
)

#
# Define Vala minimal version
#
vala_version_required = '0.50.0'
vala = meson.get_compiler('vala')
cc = meson.get_compiler('c')

if not vala.version().version_compare('>= @0@'.format(vala_version_required))
    error('Valac >= @0@ required!'.format(vala_version_required))
endif

#
# Project dependencies
#
min_glib_version = '2.64.6'

# XDG Intents ("Open in Terminal" uses the default terminal) are new in GLib 2.91
if dependency('glib-2.0').version().version_compare('<2.91')
    error('GLib 2.91 or newer is required')
endif

glib_dep = dependency('glib-2.0', version: '>='+min_glib_version)
gobject_dep = dependency('gobject-2.0', version: '>='+min_glib_version)
gio_dep = dependency('gio-2.0', version: '>='+min_glib_version)
gio_unix_dep = dependency('gio-unix-2.0', version: '>='+min_glib_version)
gmodule_dep = dependency('gmodule-2.0', version: '>='+min_glib_version)
gee_dep = dependency('gee-0.8')
gtk_dep = dependency('gtk4', version: '>=4.14')
granite_dep = dependency('granite-9')
# Only for what Granite has nothing for, which is the tabs
adwaita_dep = dependency('libadwaita-1', version: '>=1.4')
marble_dep = dependency('marble-9', version: '>=27.0')
poppler_glib_dep = dependency('poppler-glib')

common_deps = [
    glib_dep,
    gobject_dep,
    gio_dep,
    gio_unix_dep,
    gmodule_dep,
    gee_dep,
    gtk_dep,
    granite_dep,
    marble_dep,
    poppler_glib_dep
]

pango_dep = dependency('pango', version: '>=1.1.2')
sqlite3_dep = dependency('sqlite3')
libcanberra_dep = dependency('libcanberra', version: '>=0.30')

posix_dep = vala.find_library('posix')
linux_dep = vala.find_library('linux')
math_dep = cc.find_library('m')

add_project_arguments(
    ['--vapidir', join_paths(meson.current_source_dir(), 'vapi'), '--pkg', 'gio-intents'],
    language: 'vala'
)


#Configuration file

config_data = configuration_data()
config_data.set('plugin_dir', plugin_dir)
config_data.set('version', meson.project_version())
config_data.set('testdata_dir', join_paths(meson.project_source_root(), 'data', 'tests'))
config_data.set('app_name', meson.project_name())
config_data.set('gettext_package', meson.project_name())
config_data.set('locale_dir', join_paths(get_option('prefix'), get_option('localedir')))

config_file = configure_file(
    input: 'config.h.in',
    output: 'config.h',
    configuration: config_data
)

project_config_dep = declare_dependency(
    sources: config_file,
    include_directories: include_directories('.')
)

gnome = import('gnome')

subdir('libcore')
# The application, the file chooser and the plugins are still GTK 3 code: see meson_options.txt
if get_option('app')
    portal_dep = dependency('libportal')
    portal_gtk4_dep = dependency('libportal-gtk4')
    subdir('filechooser-portal')
    subdir('src')
    subdir('plugins')
endif
subdir('data')
subdir('pantheon-files-daemon')
subdir('po')

gnome.post_install(
    glib_compile_schemas: true,
    update_desktop_database: true
)
