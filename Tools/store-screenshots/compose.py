#!/usr/bin/env python3
"""Builds Dock Buddy's Mac App Store screenshots (2880 x 1800, RGB, no alpha) from real captures.

    python3 compose.py <captures dir> <out dir>

The captures come from the debug build in test mode (seed.py), taken at 2x on a Retina display
(vdisplay.m when the Mac's own screen isn't Retina) with `screencapture -o -l <window>`:

    welcome1.png       the welcome's first page: its Dock band shows the crowded Dock (Live)
    welcome2.png       Choose Your Folders, with the tidy Dock in the band (Preview)
    main.png           the main window on the tidy Dock, Social selected
    main-work.png      the same, Work selected (its alpha trims the region capture below)
    work-pad-region.png  Work with the Your Colors pad open (screencapture -R of the window)
    panel.png          the menu bar panel, folders four across
    panel-open.png     the panel with Work open
    main-work2.png     the window while Help > Privacy Policy is up (-l: the window alone)
    privacy-region.png Help > Privacy Policy over the window (screencapture -R of the window)
    privacy-alert.png  that alert window alone (-l), for its rounded corners

Every frame: the brand orange of the app icon, one headline in heavy dark type at the same place
and size, and the real app under it (App Review 2.3.3). No prices or claims (2.3.7, 2.3.14).
"""
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

W, H = 2880, 1800
FONTS = os.path.expanduser("~/Library/Fonts")
INK = (26, 17, 4)
HEADLINE_SIZE = 150
HEADLINE_TOP = 120          # top of the capitals
CONTENT_TOP = 380           # where the app starts
BOTTOM = 90                 # space under the app


def font(weight, size):
    return ImageFont.truetype(os.path.join(FONTS, f"SF-Pro-Display-{weight}.otf"), size)


def background():
    """The icon's orange gradient (Resources/AppIcon.icon), lighter at the top, with fine grain."""
    top, bottom = np.array([255, 146, 48.0]), np.array([243, 88, 22.0])
    t = np.linspace(0, 1, H)[:, None, None]
    pixels = np.broadcast_to(top + (bottom - top) * t, (H, W, 3))
    grain = np.random.default_rng(7).normal(0, 3.2, (H, W, 1))   # the same grain on all three channels
    return Image.fromarray(np.clip(pixels + grain, 0, 255).astype(np.uint8))


def headline(img, text):
    draw = ImageDraw.Draw(img)
    f = font("Heavy", HEADLINE_SIZE)
    left, top, right, _ = draw.textbbox((0, 0), text, font=f)
    cap = draw.textbbox((0, 0), "H", font=f)[1]
    draw.text(((W - (right - left)) / 2 - left, HEADLINE_TOP - cap), text, font=f, fill=INK)


def label(img, text, center_x, top):
    draw = ImageDraw.Draw(img)
    f = font("Semibold", 60)
    left, _, right, _ = draw.textbbox((0, 0), text, font=f)
    cap = draw.textbbox((0, 0), "H", font=f)[1]
    draw.text((center_x - (right - left) / 2 - left, top - cap), text, font=f, fill=INK)


def shadowed(img, piece, x, y, radius=70, offset=34, strength=150):
    """Pastes an RGBA piece with a soft warm shadow under it."""
    pad = radius * 3
    alpha = piece.split()[3]
    shadow = Image.new("L", (piece.width + pad * 2, piece.height + pad * 2), 0)
    shadow.paste(alpha.point(lambda a: a * strength // 255), (pad, pad))
    shadow = shadow.filter(ImageFilter.GaussianBlur(radius))
    tint = Image.new("RGB", shadow.size, (90, 30, 0))
    img.paste(tint, (x - pad, y - pad + offset), shadow)
    img.paste(piece, (x, y), piece)


def scaled(piece, factor):
    return piece.resize((round(piece.width * factor), round(piece.height * factor)), Image.LANCZOS)


def window_frame(raw, name, text, mask_from=None):
    img = background()
    headline(img, text)
    win = Image.open(os.path.join(raw, name)).convert("RGBA")
    if mask_from:   # a region capture: take the window's rounded corners from its own capture
        win.putalpha(Image.open(os.path.join(raw, mask_from)).convert("RGBA").split()[3])
    factor = (H - CONTENT_TOP - BOTTOM) / win.height
    win = scaled(win, factor)
    shadowed(img, win, (W - win.width) // 2, CONTENT_TOP)
    return img


def band(raw, name):
    """The Dock band at the bottom of a window capture: from under its divider to the bottom."""
    win = Image.open(os.path.join(raw, name)).convert("RGBA")
    # Walk up the left edge (outside the Dock's pill) while it's still the band's colour.
    x, y = 20, win.height - 100
    base = win.getpixel((x, y))[:3]
    while y > 0 and max(abs(a - b) for a, b in zip(win.getpixel((x, y - 1))[:3], base)) < 8:
        y -= 1
    strip = win.crop((0, y + 2, win.width, win.height))   # +2 drops the divider line
    # The window's own alpha rounds the bottom corners; round the top ones to match.
    mask = Image.new("L", strip.size, 0)
    r = round(strip.height * 0.2)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, strip.width - 1, strip.height + r), r, fill=255)
    strip.putalpha(Image.composite(strip.split()[3], mask, mask))
    return strip


def before_after(raw):
    img = background()
    headline(img, "Folders for your Dock")
    width = W - 2 * 173   # 6% margins
    messy, tidy = (scaled(s, width / s.width) for s in (band(raw, "welcome1.png"), band(raw, "main.png")))
    label_gap, block_gap = 110, 170
    total = 2 * label_gap + messy.height + block_gap + tidy.height
    top = CONTENT_TOP + (H - CONTENT_TOP - BOTTOM - total) // 2
    x = (W - width) // 2
    label(img, "Before", W // 2, top)
    shadowed(img, messy, x, top + label_gap)
    top += label_gap + messy.height + block_gap
    label(img, "After", W // 2, top)
    shadowed(img, tidy, x, top + label_gap)
    return img


def menu_bar(raw):
    img = background()
    headline(img, "Open apps from the menu bar")
    grid = Image.open(os.path.join(raw, "panel.png")).convert("RGBA")
    opened = Image.open(os.path.join(raw, "panel-open.png")).convert("RGBA")
    factor = (H - CONTENT_TOP - BOTTOM - 40) / opened.height
    grid, opened = scaled(grid, factor), scaled(opened, factor)
    gap = 150
    x = (W - (grid.width + gap + opened.width)) // 2
    shadowed(img, grid, x, CONTENT_TOP + 20)
    shadowed(img, opened, x + grid.width + gap, CONTENT_TOP + 20)
    return img


def privacy(raw):
    """The window behind Help > Privacy Policy, with that alert lifted and enlarged so it reads.

    The alert is cut from privacy-region.png where it sat (window points 410,95, 260 x 250) and
    keeps its rounded corners from privacy-alert.png, the alert window's own capture.
    """
    img = window_frame(raw, "main-work2.png", "Nothing leaves your Mac")
    region = Image.open(os.path.join(raw, "privacy-region.png")).convert("RGBA")
    shape = Image.open(os.path.join(raw, "privacy-alert.png")).convert("RGBA")
    alert = region.crop((820, 190, 820 + shape.width, 190 + shape.height))
    alert.putalpha(shape.split()[3])
    factor = (H - CONTENT_TOP - BOTTOM) / region.height        # the window's scale in the frame
    win_x = (W - round(region.width * factor)) // 2
    center = (win_x + (820 + shape.width / 2) * factor, CONTENT_TOP + (190 + shape.height / 2) * factor)
    alert = scaled(alert, 1.5)
    shadowed(img, alert, round(center[0] - alert.width / 2), round(center[1] - alert.height / 2 + 60),
             radius=50, offset=24, strength=170)
    return img


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    raw, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    frames = [
        ("01-folders-for-your-dock.png", before_after(raw)),
        ("02-sorted-by-kind.png", window_frame(raw, "welcome2.png", "Your apps, sorted by kind")),
        ("03-make-each-folder-yours.png",
         window_frame(raw, "work-pad-region.png", "Make each folder yours", mask_from="main-work.png")),
        ("04-menu-bar.png", menu_bar(raw)),
        ("05-nothing-leaves-your-mac.png", privacy(raw)),
    ]
    for name, frame in frames:
        assert frame.size == (W, H) and frame.mode == "RGB"
        frame.save(os.path.join(out, name), optimize=True)
        print(os.path.join(out, name))


if __name__ == "__main__":
    main()
