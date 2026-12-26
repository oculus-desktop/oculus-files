# Each program gets its own HOME and XDG folders under the build tree, so that bookmarks,
# thumbnails and copied files never touch the person's own.
foreach name : ['Enums', 'Progress', 'FileOperations', 'ListModel', 'Bookmarks', 'Clipboard', 'Thumbnailer', 'Dnd']
    exec = executable(
        name + 'Tests',
        'Support.vala',
        name + 'Tests.vala',
        dependencies: pantheon_files_core_dep,
        build_by_default: false,
        install: false,
    )

    home = meson.current_build_dir() / 'home-' + name
    test(name + 'Tests', exec, env: [
        'HOME=' + home,
        'XDG_CONFIG_HOME=' + home / '.config',
        'XDG_DATA_HOME=' + home / '.local' / 'share',
        'XDG_CACHE_HOME=' + home / '.cache',
        'GSETTINGS_BACKEND=memory',
    ],
        # The clipboard belongs to the window with the keyboard, which another test's window would take away
        is_parallel: name != 'Clipboard',
    )
endforeach
