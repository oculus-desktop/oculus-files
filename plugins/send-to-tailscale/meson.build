send_to_tailscale_plugin_dir = join_paths(plugin_dir, 'core')

shared_module(
    'pantheon-files-send-to-tailscale',
    'plugin.vala',
    dependencies: [pantheon_files_core_dep, dependency('json-glib-1.0')],
    install: true,
    install_dir: send_to_tailscale_plugin_dir
)

install_data(
    'pantheon-files-send-to-tailscale.plug',
    install_dir: send_to_tailscale_plugin_dir
)
