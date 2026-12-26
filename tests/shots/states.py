"""The states compared between builds. Coordinates are screen pixels: the 1000x680 window sits at (140, 60).

name: the screenshot's file name. view: icon, list or miller_columns. path: folder under the seeded home.
steps: ("click", x, y), ("right", x, y), ("double", x, y), ("move", x, y), ("key", "ctrl+l", ...), ("type", text).
"""

# Where items of the Documents folder sit in each view
FOLDER, FILE = (535, 200), (535, 390)

# Left out of every comparison: the old path bar, which the shared navigation bar replaces (compared with Web's instead)
IGNORE = [(372, 68, 1046, 96)]

STATES = [
    {"name": "grid"},
    {"name": "grid-hover", "steps": [("move",) + FILE]},
    {"name": "grid-selected", "steps": [("click",) + FILE]},
    {"name": "grid-multiple", "steps": [("key", "ctrl+a")]},
    {"name": "grid-hidden", "steps": [("key", "ctrl+h")]},
    {"name": "grid-rename", "steps": [("click",) + FILE, ("key", "f2")]},
    {"name": "grid-zoom-in", "steps": [("key", "ctrl+plus")]},
    {"name": "grid-zoom-out", "steps": [("key", "ctrl+minus")]},
    {"name": "grid-pictures", "path": "Pictures"},
    {"name": "list", "view": "list"},
    {"name": "list-selected", "view": "list", "steps": [("key", "down", "down")]},
    {"name": "columns", "view": "miller_columns"},
    {"name": "empty", "path": "Documents/Empty"},
    {"name": "not-found", "path": "Documents/Missing"},
    {"name": "pathbar-edit", "steps": [("key", "ctrl+l")]},
    {"name": "pathbar-search", "steps": [("key", "ctrl+l"), ("type", "Let"), ("wait", 1.5)]},
    {"name": "menu-background", "steps": [("right", 900, 600)]},
    {"name": "menu-file", "steps": [("right",) + FILE]},
    {"name": "menu-folder", "steps": [("right",) + FOLDER]},
    {"name": "menu-app", "steps": [("click", 1073, 82)]},
    {"name": "menu-sidebar", "steps": [("right", 190, 145)]},
    {"name": "tabs", "steps": [("key", "ctrl+t"), ("wait", 1)]},
    {"name": "properties", "steps": [("click",) + FILE, ("key", "alt+return"), ("wait", 1)],
     "ignore": [(635, 368, 700, 386)]},
    {"name": "delete-confirm", "steps": [("click",) + FILE, ("key", "shift+delete"), ("wait", 1)]},
    # Connect Server is not here: it needs GVfs, which the private bus does not have (without it, the dialog crashes)
]
