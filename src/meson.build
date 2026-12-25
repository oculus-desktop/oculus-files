pantheon_files_deps = [
    common_deps,
    dependency('json-glib-1.0'),
    handy_dep,
    pantheon_files_core_dep,
    project_config_dep,
    portal_dep,
    portal_gtk3_dep
]

# Everything but main(), which the tests build again
files_app_sources = files(
    'Application.vala',
    'DeepCount.vala',
    'ProgressUIHandler.vala',

    'Dialogs/AbstractPropertiesDialog.vala',
    'Dialogs/ChooseAppDialog.vala',
    'Dialogs/PropertiesWindow.vala',
    'Dialogs/VolumePropertiesWindow.vala',

    'Dialogs/BulkRenamer/Renamer.vala',
    'Dialogs/BulkRenamer/RenamerModifier.vala',
    'Dialogs/BulkRenamer/RenamerDialog.vala',
    'Dialogs/BulkRenamer/RenamerListRow.vala',

    'Utils/DefaultTerminal.vala',
    'Utils/MimeActions.vala',
    'Utils/Permissions.vala',
    'Utils/AppUtils.vala',

    'View/AbstractDirectoryView.vala',
    'View/AbstractTreeView.vala',
    'View/ColumnView.vala',
    'View/DirectoryNotFound.vala',
    'View/IconView.vala',
    'View/ListView.vala',
    'View/Miller.vala',
    'View/PrivacyModeOn.vala',
    'View/Slot.vala',
    'View/ViewContainer.vala',
    'View/ViewHost.vala',
    'View/ChooserOptions.vala',
    'View/ChooserWindow.vala',
    'View/Window.vala',
    'View/DetailsColumn.vala',

    'View/Widgets/AppMenu.vala',
    'View/Widgets/BreadcrumbsEntry.vala',
    'View/Widgets/LocationBar.vala',
    'View/Widgets/OverlayBar.vala',
    'View/Widgets/PermissionButton.vala',
    'View/Widgets/ProgressInfoWidget.vala',
    'View/Widgets/SearchResults.vala',
    'View/Widgets/Welcome.vala',

    'View/Sidebar/AbstractMountableRow.vala',
    'View/Sidebar/BookmarkListBox.vala',
    'View/Sidebar/BookmarkRow.vala',
    'View/Sidebar/DeviceListBox.vala',
    'View/Sidebar/DriveRow.vala',
    'View/Sidebar/NetworkListBox.vala',
    'View/Sidebar/NetworkRow.vala',
    'View/Sidebar/SidebarWindow.vala',
    'View/Sidebar/VolumeRow.vala',
    'View/Sidebar/VolumelessMountRow.vala'
)

pantheon_files_exec = executable (
    meson.project_name (),

    files_app_sources,
    'main.vala',

    # The file chooser portal, served by this program
    filechooser_portal_sources,

    dependencies : [
        pantheon_files_deps,
        dependency('gdk-x11-3.0'),
        dependency('gdk-wayland-3.0')
    ],
    install: true,
)

subdir('tests')
