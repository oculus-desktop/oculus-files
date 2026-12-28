# The program without main(), so that tests can drive its windows and dialogs
files_app_test_lib = static_library(
    'files-app-test',
    files_app_sources,
    filechooser_portal_sources,
    dependencies: pantheon_files_deps,
    build_by_default: false,
    install: false,
)

files_test_schemas = custom_target(
    'test-schemas',
    input: meson.project_source_root() / 'data' / 'schemas' / meson.project_name() + '.gschema.xml',
    output: 'gschemas.compiled',
    command: [
        find_program('glib-compile-schemas'),
        '--targetdir=@OUTDIR@',
        meson.project_source_root() / 'data' / 'schemas'
    ],
    build_by_default: false,
)

files_app_test_deps = declare_dependency(
    link_with: files_app_test_lib,
    include_directories: files_app_test_lib.private_dir_include(),
    dependencies: pantheon_files_deps,
)

# Each program gets its own HOME and XDG folders under the build tree. They share a display, so they run one
# at a time.
foreach name : ['Window', 'View', 'Menu', 'Sidebar', 'PathBar', 'Chooser', 'CommandLine', 'Plugin']
    exec = executable(
        'App' + name + 'Tests',
        'Harness.vala',
        'Common.vala',
        name + 'Tests.vala', name == 'Sidebar' ? ['FakeVolumes.vala'] : [],
        dependencies: files_app_test_deps,
        build_by_default: false,
        install: false,
    )

    home = meson.current_build_dir() / 'home-' + name
    needs = [files_test_schemas]
    if name == 'Plugin'
        needs += files_plugin_modules
    endif

    test('App' + name + 'Tests', exec,
        depends: needs,
        is_parallel: false,
        timeout: 120,
        env: [
            'HOME=' + home,
            'XDG_CONFIG_HOME=' + home / '.config',
            'XDG_DATA_HOME=' + home / '.local' / 'share',
            'XDG_CACHE_HOME=' + home / '.cache',
            'GSETTINGS_SCHEMA_DIR=' + meson.current_build_dir(),
            'GSETTINGS_BACKEND=memory',
            'FILES_TEST_PLUGINS=' + meson.project_source_root() / 'plugins',
            'FILES_TEST_PLUGINS_BUILT=' + meson.project_build_root() / 'plugins',
        ]
    )
endforeach

# The program itself, as D-Bus activation starts it at login
portal_startup = executable(
    'PortalStartupTests',
    'PortalStartupTests.vala',
    dependencies: dependency('gio-2.0'),
    build_by_default: false,
    install: false,
)
test('PortalStartupTests', portal_startup,
    depends: [pantheon_files_exec, files_test_schemas],
    is_parallel: false,
    timeout: 60,
    env: [
        'FILES_BINARY=' + pantheon_files_exec.full_path(),
        'HOME=' + meson.current_build_dir() / 'home-portal',
        'XDG_RUNTIME_DIR=' + meson.current_build_dir(),
        'GSETTINGS_SCHEMA_DIR=' + meson.current_build_dir(),
        'GSETTINGS_BACKEND=memory',
    ]
)

# How the file chooser follows the desktop without its portal
portal_style = executable(
    'PortalStyleTests',
    'PortalStyleTests.vala',
    dependencies: files_app_test_deps,
    build_by_default: false,
    install: false,
)
test('PortalStyleTests', portal_style,
    depends: files_test_schemas,
    is_parallel: false,
    timeout: 60,
    env: [
        'HOME=' + meson.current_build_dir() / 'home-portal-style',
        'GSETTINGS_SCHEMA_DIR=' + meson.current_build_dir(),
        'GSETTINGS_BACKEND=memory',
    ]
)
