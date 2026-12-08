# dmgbuild settings for Dock-Buddy.dmg (https://dmgbuild.readthedocs.io).
# make-dmg.sh passes -D app=<Dock Buddy.app> -D background=<background.tiff>.
# The icon positions are the centres of the icons, in points from the window's top left;
# background.swift draws the art around them, so change both together.
import os.path

app = defines["app"]  # noqa: F821 (dmgbuild supplies defines)
name = os.path.basename(app.rstrip("/"))

format = "ULFO"  # LZFSE, opens on any Mac with macOS 10.11 or later
filesystem = "HFS+"
files = [app]
symlinks = {"Applications": "/Applications"}
icon = os.path.join(app, "Contents", "Resources", "AppIcon.icns")  # the disk's icon
background = defines["background"]  # noqa: F821

# The window: just the art and two icons. Its height counts Finder's 32 pt title bar, so the
# 400 pt of art all shows. Finder ignores show_pathbar when someone has the path bar on for all
# windows: it then covers the bottom 28 pt, so background.swift keeps that strip empty.
window_rect = ((200, 140), (660, 432))
default_view = "icon-view"
show_toolbar = False
show_sidebar = False
show_status_bar = False
show_pathbar = False
show_tab_view = False
show_icon_preview = False
include_list_view_settings = False

arrange_by = None
icon_size = 128
text_size = 13
label_pos = "bottom"
icon_locations = {
    name: (180, 205),          # background.swift: app
    "Applications": (480, 205),  # background.swift: applications
}
