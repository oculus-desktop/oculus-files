pantheon_files_deps = [
    common_deps,
    adwaita_dep,
    dependency('json-glib-1.0'),
    pantheon_files_core_dep,
    project_config_dep,
    portal_dep,
    portal_gtk4_dep,
    dependency('gtk4-wayland'),
    dependency('gtk4-x11'),
    dependency('x11')
]

# Everything but main(), which the tests build again.
files_app_sources = files(
    'Application.vala',
    'DeepCount.vala',
    'PortalStyle.vala',
    'ProgressUIHandler.vala',

    'Dialogs/AbstractPropertiesDialog.vala',
    'Dialogs/ChooseAppDialog.vala',
    'Dialogs/PropertiesWindow.vala',
    'Dialogs/VolumePropertiesWindow.vala',
    'Dialogs/BulkRenamer/Renamer.vala',
    'Dialogs/BulkRenamer/RenamerDialog.vala',
    'Dialogs/BulkRenamer/RenamerListRow.vala',
    'Dialogs/BulkRenamer/RenamerModifier.vala',

    'Utils/DefaultTerminal.vala',
    'Utils/MimeActions.vala',
    'Utils/Permissions.vala',
    'Utils/AppUtils.vala',

    'View/AbstractDirectoryView.vala',
    'View/ChooserWindow.vala',
    'View/Menus/BreadcrumbMenu.vala',
    'View/Menus/ContextMenu.vala',
    'View/Menus/MenuBuilder.vala',
    'View/ChooserOptions.vala',
    'View/ColumnView.vala',
    'View/DetailsColumn.vala',
    'View/DirectoryNotFound.vala',
    'View/IconView.vala',
    'View/ListView.vala',
    'View/PrivacyModeOn.vala',
    'View/Slot.vala',
    'View/ViewContainer.vala',
    'View/ViewHost.vala',
    'View/Window.vala',

    'View/Widgets/AppMenu.vala',
    'View/Widgets/LocationBar.vala',
    'View/Widgets/PermissionButton.vala',
    'View/Widgets/OverlayBar.vala',
    'View/Widgets/ProgressInfoWidget.vala',
    'View/Widgets/SearchResults.vala',

    'View/Sidebar/BookmarkItem.vala',
    'View/Sidebar/Category.vala',
    'View/Sidebar/DeviceCategory.vala',
    'View/Sidebar/MountItem.vala',
    'View/Sidebar/NetworkCategory.vala',
    'View/Sidebar/SidebarWindow.vala'
)

pantheon_files_exec = executable (
    meson.project_name (),

    files_app_sources,
    filechooser_portal_sources,
    'main.vala',

    dependencies : pantheon_files_deps,
    install: true,
)
