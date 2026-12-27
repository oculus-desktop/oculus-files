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
    # With "Double-click to Navigate" on, one click on a folder stays and two open it
    {"name": "double-click-one", "steps": [("click", 1073, 82), ("wait", 1), ("click", 1160, 208), ("wait", 1), ("key", "escape"), ("wait", 1), ("click", 700, 500), ("wait", 1), ("move", 500, 180), ("click", 525, 195), ("wait", 1)]},
    {"name": "double-click-two", "steps": [("click", 1073, 82), ("wait", 1), ("click", 1160, 208), ("wait", 1), ("key", "escape"), ("wait", 1), ("click", 700, 500), ("wait", 1), ("double", 525, 195), ("wait", 2)]},
    {"name": "single-click-folder", "steps": [("click", 700, 500), ("wait", 1), ("move", 500, 180), ("click", 525, 195), ("wait", 2)]},
    {"name": "double-click-default", "steps": [("double", 525, 195), ("wait", 2)]},
    {"name": "menu-sidebar", "steps": [("right", 190, 145)]},
    {"name": "tabs", "steps": [("key", "ctrl+t"), ("wait", 1)]},
    {"name": "properties", "steps": [("click",) + FILE, ("key", "alt+return"), ("wait", 1)],
     "ignore": [(635, 368, 700, 386)]},
    {"name": "delete-confirm", "steps": [("click",) + FILE, ("key", "shift+delete"), ("wait", 1)]},
    {"name": "menu-background-clicked", "steps": [("click", 900, 600), ("right", 900, 600)]},
    {"name": "menu-new", "steps": [("click", 900, 600), ("right", 900, 600), ("move", 931, 696), ("wait", 1)]},
    {"name": "menu-selected-file", "steps": [("click",) + FILE, ("right",) + FILE]},
    {"name": "menu-selected-folder", "steps": [("click",) + FOLDER, ("right",) + FOLDER]},
    {"name": "menu-selected-all", "steps": [("key", "ctrl+a"), ("right",) + FILE]},
    {"name": "menu-selected-picture", "path": "Pictures", "steps": [("click",) + FOLDER, ("right",) + FOLDER]},
    {"name": "menu-crumb", "steps": [("right", 535, 82), ("wait", 1)]},
    {"name": "properties-permissions", "steps": [("click",) + FILE, ("key", "alt+return"), ("wait", 1),
                                                  ("click", 688, 236), ("wait", 1)]},
    {"name": "properties-folder", "steps": [("click",) + FOLDER, ("key", "alt+return"), ("wait", 1)]},
    {"name": "bulk-rename", "steps": [("key", "ctrl+a"), ("key", "f2"), ("wait", 1)]},
    {"name": "bulk-rename-number", "steps": [("key", "ctrl+a"), ("key", "f2"), ("wait", 1), ("click", 455, 236),
                                            ("wait", 1), ("click", 455, 275), ("wait", 1)]},
    {"name": "connect-server", "steps": [("key", "alt+c"), ("wait", 1)]},
]
