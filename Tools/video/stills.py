#!/usr/bin/env python3
"""The two scenes the takes can't record, as pictures on the paper backdrop.

    python3 stills.py        writes work/dmg-still.png and work/menubar-still.png (3840 x 2160)

dmg-still      the install window's art from Documentation/media/install.png, without Finder's
               frame (it was captured on a Mac in dark mode; the videos are light).
menubar-still  work/menubar-open.png, a capture of the virtual display with the menu bar panel
               open, cut to the corner that matters. Every menu bar icon but Buddy's is painted
               out: they are the icons of whoever made the capture.

Each picture is a rounded card with a soft shadow, its left edge on the window's left edge in
the takes (370 px in the 1920-wide video), so cuts between scenes don't jump.
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
W, H = 3840, 2160                    # the virtual display's pixels; compose.py halves them
PAPER = (245, 245, 247)
BAND = (740, 292, 3100, 1812)        # where the app's window sits in a take, after the 44 px lift


def rounded(size, radius, scale=4):
    """A rounded rectangle's coverage, drawn large and averaged down so its edge is smooth."""
    w, h = size
    big = Image.new("L", (w * scale, h * scale), 0)
    ImageDraw.Draw(big).rounded_rectangle((0, 0, w * scale - 1, h * scale - 1), radius * scale, fill=255)
    return big.resize((w, h), Image.LANCZOS)


def card(picture, box, radius=44):
    """The picture as a rounded card on paper: scaled to fit `box`, on its left edge (the
    caption's edge too) and centred top to bottom."""
    x0, y0, x1, y1 = box
    scale = min((x1 - x0) / picture.width, (y1 - y0) / picture.height)
    w, h = round(picture.width * scale), round(picture.height * scale)
    x, y = x0, y0 + (y1 - y0 - h) // 2
    art = picture.convert("RGB").resize((w, h), Image.LANCZOS)
    mask = rounded((w, h), radius)

    canvas = Image.new("RGB", (W, H), PAPER)
    shadow = Image.new("L", (W, H), 0)
    shadow.paste(mask.point(lambda v: v * 0.22), (x, y + 28))
    shadow = shadow.filter(ImageFilter.GaussianBlur(46))
    canvas.paste((0, 0, 0), (0, 0), shadow)
    edge = Image.new("L", (W, H), 0)                      # a hairline, so a pale picture still has an edge
    edge.paste(rounded((w + 4, h + 4), radius + 2).point(lambda v: v * 0.10), (x - 2, y - 2))
    canvas.paste((0, 0, 0), (0, 0), edge)
    canvas.paste(art, (x, y), mask)
    return canvas


def dmg_still():
    window = Image.open(REPO / "Documentation" / "media" / "install.png").convert("RGB")
    art = window.crop((23, 48, 683, 420))                 # the art between the title bar and the path bar
    # 660 px of capture shown about 1.4 times its size in the video: larger would look soft.
    x0, y0, x1, y1 = BAND
    return card(art, (x0, y0, x0 + 1860, y1), radius=40)


def menubar_still():
    shot = Image.open(HERE / "work" / "menubar-open.png").convert("RGB")
    left = 2370
    corner = shot.crop((left, 0, left + 1180, 1060))
    px = np.asarray(corner).copy()
    bar = 62                                              # the menu bar's rows, in capture px
    keep = (2606 - left, 2694 - left)                     # Buddy's highlighted pill
    plain = np.median(px[:bar], axis=1).astype(np.uint8)  # each row's own colour: the icons are sparse
    for y in range(bar):
        px[y, :keep[0]] = plain[y]
        px[y, keep[1]:] = plain[y]
    return card(Image.fromarray(px), BAND, radius=44)


if __name__ == "__main__":
    out = HERE / "work"
    dmg_still().save(out / "dmg-still.png")
    menubar_still().save(out / "menubar-still.png")
    print("wrote", out / "dmg-still.png", "and", out / "menubar-still.png")
