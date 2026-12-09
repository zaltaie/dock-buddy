#!/usr/bin/env python3
"""compose.py: a JSON timeline in, a 1920x1080 constant-60-fps H.264 video out.

    python3 compose.py setup.json -o setup.mp4
    python3 compose.py setup.json --no-render --gif setup.gif --gif-range 0 8
    python3 compose.py setup.json --no-render --poster poster.png --at 2.2

Segment types: poster, clip, still, end. TIMELINE.txt has the schema.

How it works
  1. Every segment is rendered on its own to a lossless H.264 file in the work folder.
     Cards (poster, end) are drawn here with Pillow and piped to ffmpeg as raw frames.
     Footage (clip, still) is cut, made constant frame rate, scaled and captioned by ffmpeg;
     captions are PNGs drawn here.
  2. The few frames of each transition are blended here with numpy, in YUV.
  3. One ffmpeg run joins everything and encodes the final file.
Unchanged segments are reused from the work folder on the next run.
"""
import os
import sys

_HERE = os.path.dirname(os.path.abspath(__file__))
# Import nothing from this folder or the working directory: both can sit next to downloaded files.
sys.path[:] = [p for p in sys.path if p and os.path.abspath(p) not in (_HERE, os.getcwd())]

import argparse
import hashlib
import json
import shutil
import struct
import subprocess
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = Path(_HERE)
FFMPEG = shutil.which("ffmpeg") or "ffmpeg"
FFPROBE = shutil.which("ffprobe") or "ffprobe"

DEFAULTS = {
    "width": 1920,
    "height": 1080,
    "fps": 60,
    "crf": 16,
    "margin": 120,                      # the one left edge every card shares, in output px
    "orange": "#ff6a21",
    "ink": "#141414",
    "paper": "#f5f5f7",
    "wallpaper": "#ff6a21",             # the footage's desktop colour (the band under a zoomed caption)
    "font": "fonts/Archivo-wdth-wght.ttf",
    # weight, width, tracking (in ems) for each kind of line. A font without a width axis ignores width.
    "type": {"title": [900, 62, -0.03], "sub": [800, 72, -0.02], "url": [600, 80, -0.005],
             "caption": [800, 75, -0.015], "numeral": [900, 75, 0.0]},
    "card": "orange",                   # what a card sits on unless it says "bg": orange or paper
    "icon": "assets/icon.png",
    "transition": {"type": "dissolve", "dur": 0.25},
    "caption": {"x": 370, "baseline": 1008, "size": 52, "at": 0.2},
    "menubar_px": 48,                   # the least cover_menubar paints over, in source px
    "lift": 44,                         # output px the footage moves up, to give the caption room
}

# BT.709, limited range, for every RGB to YUV step, so cards and footage share one orange.
# STAMP writes those facts on the frames without touching a pixel: ffmpeg converts frames whose
# colour it has to guess, and a guess shifts the orange.
TO_YUV = "scale=out_color_matrix=bt709:out_range=limited:flags=accurate_rnd+full_chroma_int"
STAMP = "setparams=range=tv:colorspace=bt709:color_primaries=bt709:color_trc=bt709"
COLOR_TAGS = ["-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
              "-color_range", "tv"]
LOSSLESS = ["-c:v", "libx264", "-preset", "ultrafast", "-qp", "0", "-g", "60",
            "-pix_fmt", "yuv420p", *COLOR_TAGS, "-an"]


class ComposeError(Exception):
    pass


def run(cmd, **kw):
    """Run a command; on failure raise with the tail of what it printed."""
    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, **kw)
    if p.returncode != 0:
        tail = p.stderr.decode("utf-8", "replace").strip().splitlines()[-12:]
        raise ComposeError("%s failed:\n  %s\n  command: %s"
                           % (Path(cmd[0]).name, "\n  ".join(tail), " ".join(map(str, cmd))))
    return p.stdout


def probe(path):
    """Width, height, duration (seconds; 0 for a picture) and the colour tags of a video or picture."""
    out = run([FFPROBE, "-v", "error", "-select_streams", "v:0", "-show_entries",
               "stream=width,height,color_space,color_range:format=duration", "-of", "json", str(path)])
    j = json.loads(out)
    if not j.get("streams"):
        raise ComposeError("no picture found in %s" % path)
    st = j["streams"][0]
    try:
        dur = float(j.get("format", {}).get("duration", 0) or 0)
    except ValueError:
        dur = 0.0
    return int(st["width"]), int(st["height"]), dur, st.get("color_space"), st.get("color_range")


def rgb(hex_color):
    h = hex_color.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def ease_out(p, power=3):
    """0..1 in, 0..1 out; fast at the start, settling at the end. Nothing here eases in."""
    p = min(max(p, 0.0), 1.0)
    return 1.0 - (1.0 - p) ** power


def even(v):
    return int(round(v / 2.0)) * 2


def save_png(img, path):
    """Write a picture in one move. Segments render side by side and may share one."""
    tmp = Path(path).with_name("%s.%d-%d.tmp.png" % (Path(path).stem, os.getpid(), threading.get_ident()))
    img.save(tmp)
    os.replace(tmp, path)


# --------------------------------------------------------------------------------------------
# Type. Pillow without libraqm applies no GPOS kerning, so the pair kerning is read from the
# font here (the 'kern' feature, with the variable font's deltas for the chosen weight and width).
# --------------------------------------------------------------------------------------------

def _u16(d, o):
    return struct.unpack_from(">H", d, o)[0]


def _i16(d, o):
    return struct.unpack_from(">h", d, o)[0]


def _u32(d, o):
    return struct.unpack_from(">I", d, o)[0]


class Kerning:
    def __init__(self, path):
        d = self.d = Path(path).read_bytes()
        self.tables = {}
        for i in range(_u16(d, 4)):
            tag, _, off, _ = struct.unpack_from(">4sIII", d, 12 + 16 * i)
            self.tables[tag] = off
        self.upm = _u16(d, self.tables[b"head"] + 18)
        self.cmap = self._read_cmap()
        self.axes = self._read_fvar()
        self.avar = self._read_avar()
        self.regions, self.vardata = self._read_varstore()
        self.lookups = self._read_kern_lookups()
        self._cache = {}

    def _read_cmap(self):
        d, t = self.d, self.tables[b"cmap"]
        best = None
        for i in range(_u16(d, t + 2)):
            pid, eid, off = struct.unpack_from(">HHI", d, t + 4 + 8 * i)
            fmt = _u16(d, t + off)
            rank = 2 if fmt == 12 and (pid, eid) in ((3, 10), (0, 4), (0, 6)) else \
                1 if fmt == 4 and (pid, eid) in ((3, 1), (0, 3)) else 0
            if rank and (best is None or rank > best[0]):
                best = (rank, t + off, fmt)
        m = {}
        if not best:
            return m
        _, o, fmt = best
        if fmt == 12:
            for g in range(_u32(d, o + 12)):
                s, e, gid = struct.unpack_from(">III", d, o + 16 + 12 * g)
                for c in range(s, e + 1):
                    m[c] = gid + c - s
            return m
        segx2 = _u16(d, o + 6)
        ends = o + 14
        starts = ends + segx2 + 2
        deltas = starts + segx2
        ranges = deltas + segx2
        for i in range(segx2 // 2):
            e, s = _u16(d, ends + 2 * i), _u16(d, starts + 2 * i)
            dl, ro = _i16(d, deltas + 2 * i), _u16(d, ranges + 2 * i)
            for c in range(s, e + 1):
                if c == 0xFFFF:
                    continue
                if ro == 0:
                    g = (c + dl) & 0xFFFF
                else:
                    g = _u16(d, ranges + 2 * i + ro + 2 * (c - s))
                    if g:
                        g = (g + dl) & 0xFFFF
                if g:
                    m[c] = g
        return m

    def _read_fvar(self):
        d, t = self.d, self.tables.get(b"fvar")
        if t is None:
            return []
        off, count, size = _u16(d, t + 4), _u16(d, t + 8), _u16(d, t + 10)
        axes = []
        for i in range(count):
            o = t + off + size * i
            mn, df, mx = (v / 65536.0 for v in struct.unpack_from(">iii", d, o + 4))
            axes.append((d[o:o + 4].decode("latin1"), mn, df, mx))
        return axes

    def _read_avar(self):
        d, t = self.d, self.tables.get(b"avar")
        maps = []
        if t is None:
            return maps
        o = t + 8
        for _ in range(_u16(d, t + 6)):
            c = _u16(d, o)
            o += 2
            maps.append([(_i16(d, o + 4 * k) / 16384.0, _i16(d, o + 4 * k + 2) / 16384.0)
                         for k in range(c)])
            o += 4 * c
        return maps

    def _read_varstore(self):
        d, t = self.d, self.tables.get(b"GDEF")
        if t is None or _u16(d, t + 2) < 3 or not _u32(d, t + 14):
            return [], []
        vs = t + _u32(d, t + 14)
        rl = vs + _u32(d, vs + 2)
        axis_n, region_n = _u16(d, rl), _u16(d, rl + 2)
        regions = []
        for r in range(region_n):
            o = rl + 4 + r * axis_n * 6
            regions.append([tuple(v / 16384.0 for v in struct.unpack_from(">hhh", d, o + 6 * a))
                            for a in range(axis_n)])
        data = []
        for k in range(_u16(d, vs + 6)):
            o = vs + _u32(d, vs + 8 + 4 * k)
            items, wc, rc = _u16(d, o), _u16(d, o + 2), _u16(d, o + 4)
            long_words = bool(wc & 0x8000)
            wc &= 0x7FFF
            ridx = [_u16(d, o + 6 + 2 * j) for j in range(rc)]
            data.append((o + 6 + 2 * rc, items, wc, rc, long_words, ridx))
        return regions, data

    def _scalar(self, region, coords):
        s = 1.0
        for (start, peak, end), c in zip(self.regions[region], coords):
            if peak == 0 or start > peak or peak > end or (start < 0 < end):
                continue
            if c < start or c > end:
                return 0.0
            if c != peak:
                s *= (c - start) / (peak - start) if c < peak else (end - c) / (end - peak)
        return s

    def _delta(self, outer, inner, coords):
        if outer >= len(self.vardata):
            return 0.0
        base, items, wc, rc, long_words, ridx = self.vardata[outer]
        if inner >= items:
            return 0.0
        big, bs, small, ss = (">i", 4, ">h", 2) if long_words else (">h", 2, ">b", 1)
        o = base + inner * (wc * bs + (rc - wc) * ss)
        total = 0.0
        for j in range(rc):
            if j < wc:
                v = struct.unpack_from(big, self.d, o + j * bs)[0]
            else:
                v = struct.unpack_from(small, self.d, o + wc * bs + (j - wc) * ss)[0]
            if v:
                total += v * self._scalar(ridx[j], coords)
        return total

    def _coverage(self, o):
        d, m = self.d, {}
        if _u16(d, o) == 1:
            for i in range(_u16(d, o + 2)):
                m[_u16(d, o + 4 + 2 * i)] = i
        else:
            for i in range(_u16(d, o + 2)):
                s, e, ci = struct.unpack_from(">HHH", d, o + 4 + 6 * i)
                for g in range(s, e + 1):
                    m[g] = ci + g - s
        return m

    def _classdef(self, o):
        d, m = self.d, {}
        if _u16(d, o) == 1:
            s = _u16(d, o + 2)
            for i in range(_u16(d, o + 4)):
                m[s + i] = _u16(d, o + 6 + 2 * i)
        else:
            for i in range(_u16(d, o + 2)):
                s, e, c = struct.unpack_from(">HHH", d, o + 4 + 6 * i)
                for g in range(s, e + 1):
                    m[g] = c
        return m

    def _read_kern_lookups(self):
        d, t = self.d, self.tables.get(b"GPOS")
        if t is None:
            return []
        fl, ll = t + _u16(d, t + 6), t + _u16(d, t + 8)
        wanted = []
        for i in range(_u16(d, fl)):
            if d[fl + 2 + 6 * i: fl + 6 + 6 * i] == b"kern":
                fo = fl + _u16(d, fl + 6 + 6 * i)
                for k in range(_u16(d, fo + 2)):
                    li = _u16(d, fo + 4 + 2 * k)
                    if li not in wanted:
                        wanted.append(li)
        lookups = []
        for li in sorted(wanted):
            lo = ll + _u16(d, ll + 2 + 2 * li)
            ltype, subs = _u16(d, lo), []
            for s in range(_u16(d, lo + 4)):
                so, st = lo + _u16(d, lo + 6 + 2 * s), ltype
                if st == 9:                                   # extension: the real table is elsewhere
                    st, so = _u16(d, so + 2), so + _u32(d, so + 4)
                if st == 2:
                    subs.append(self._read_pairpos(so))
            if subs:
                lookups.append(subs)
        return lookups

    def _read_pairpos(self, so):
        d = self.d
        fmt, cov = _u16(d, so), self._coverage(so + _u16(d, so + 2))
        vf1, vf2 = _u16(d, so + 4), _u16(d, so + 6)
        size1, size2 = bin(vf1).count("1") * 2, bin(vf2).count("1") * 2

        def value(o, parent):
            """XAdvance of the first glyph, and where its variable delta lives."""
            if not vf1 & 0x0004:
                return 0, None
            xadv = _i16(d, o + 2 * bin(vf1 & 0x0003).count("1"))
            var = None
            if vf1 & 0x0040:
                doff = _u16(d, o + 2 * bin(vf1 & 0x003F).count("1"))
                if doff and _u16(d, parent + doff + 4) == 0x8000:
                    var = (_u16(d, parent + doff), _u16(d, parent + doff + 2))
            return xadv, var

        if fmt == 1:
            sets = []
            for i in range(_u16(d, so + 8)):
                ps = so + _u16(d, so + 10 + 2 * i)
                rec, m = 2 + size1 + size2, {}
                for k in range(_u16(d, ps)):
                    r = ps + 2 + k * rec
                    m[_u16(d, r)] = value(r + 2, ps)
                sets.append(m)
            return 1, cov, sets
        cd1 = self._classdef(so + _u16(d, so + 8))
        cd2 = self._classdef(so + _u16(d, so + 10))
        n1, n2 = _u16(d, so + 12), _u16(d, so + 14)
        return 2, cov, (cd1, cd2, n1, n2, so + 16, size1 + size2, value, so)

    def coords(self, user):
        """Axis values such as {'wght': 900, 'wdth': 62} as the font's normalised coordinates."""
        out = []
        for i, (tag, mn, df, mx) in enumerate(self.axes):
            v = min(max(float(user.get(tag, df)), mn), mx)
            n = 0.0 if v == df else (v - df) / (mx - df) if v > df else (v - df) / (df - mn)
            seg = self.avar[i] if i < len(self.avar) else []
            for (a0, b0), (a1, b1) in zip(seg, seg[1:]):
                if a0 <= n <= a1:
                    n = b0 if a1 == a0 else b0 + (b1 - b0) * (n - a0) / (a1 - a0)
                    break
            out.append(n)
        return tuple(out)

    def pair(self, a, b, coords):
        """Kerning between two characters, in font units."""
        key = (a, b, coords)
        if key in self._cache:
            return self._cache[key]
        g1, g2, total = self.cmap.get(ord(a)), self.cmap.get(ord(b)), 0.0
        if g1 and g2:
            for subs in self.lookups:
                for sub in subs:
                    cov = sub[1]
                    if g1 not in cov:
                        continue
                    if sub[0] == 1:
                        v = sub[2][cov[g1]].get(g2)
                        if v is None:
                            continue
                    else:
                        cd1, cd2, n1, n2, base, rec, value, so = sub[2]
                        c1, c2 = cd1.get(g1, 0), cd2.get(g2, 0)
                        if c1 >= n1 or c2 >= n2:
                            break
                        v = value(base + (c1 * n2 + c2) * rec, so)
                    total += v[0] + (self._delta(v[1][0], v[1][1], coords) if v[1] else 0.0)
                    break
        if abs(total) > 0.25 * self.upm:        # a misread table must not wreck a line
            total = 0.0
        self._cache[key] = total
        return total


class Ink:
    """A line of type as a coverage mask, with what a layout needs to place it."""

    def __init__(self, mask, left, base, width, advance, cap):
        self.mask = mask          # 'L' image
        self.left = left          # x of the leftmost inked pixel inside the mask
        self.base = base          # y of the baseline inside the mask
        self.width = width        # inked width, px
        self.advance = advance    # pen advance, px
        self.cap = cap            # cap height, px


class Type:
    def __init__(self, font_path):
        self.path = str(font_path)
        if not Path(self.path).is_file():
            raise ComposeError("font not found: %s" % self.path)
        try:
            self.kern = Kerning(self.path)
            self.axes = list(self.kern.axes)
        except Exception as exc:                        # an unusual font: go on without kerning
            print("  note: no kerning read from the font (%s)" % exc)
            self.kern, self.axes = None, []
        self._fonts = {}

    def axis_values(self, wght, wdth):
        """A value for each of the font's axes: the weight and width asked for where it has
        them, its largest optical size (this is display type), its default for any other."""
        want, out = {"wght": wght, "wdth": wdth}, {}
        for tag, mn, df, mx in self.axes:
            out[tag] = min(max(float(want.get(tag, mx if tag == "opsz" else df)), mn), mx)
        return out

    def font(self, px, wght, wdth):
        key = (px, wght, wdth)
        if key not in self._fonts:
            f = ImageFont.truetype(self.path, px)
            try:
                if self.axes:
                    values = self.axis_values(wght, wdth)
                    f.set_variation_by_axes([values[a[0]] for a in self.axes])
                else:
                    f.set_variation_by_axes([wght, wdth])
            except Exception:
                pass                                   # a static font: use it as it is
            self._fonts[key] = f
        return self._fonts[key]

    def line(self, text, size, wght=900, wdth=62, tracking=-0.02, tabular=False):
        """Set one line. Drawn oversized and averaged down, glyph by glyph, so that
        tracking and kerning land on fractions of a pixel. `tabular` gives every digit
        the same cell, so a counting number doesn't shiver."""
        ss = 4 if size < 90 else 3 if size < 220 else 2
        px = int(round(size * ss))
        f = self.font(px, wght, wdth)
        coords = self.kern.coords(self.axis_values(wght, wdth)) if self.kern else None
        unit = px / float(self.kern.upm) if self.kern else 0.0
        cell = max(f.getlength(c) for c in "0123456789") if tabular else 0.0

        pens, x = [], 0.0
        for i, ch in enumerate(text):
            adv = f.getlength(ch)
            if tabular and ch.isdigit():
                pens.append(x + (cell - adv) / 2.0)
                adv = cell
            else:
                pens.append(x)
            x += adv + tracking * px
            nxt = text[i + 1] if i + 1 < len(text) else None
            if nxt and self.kern and not (tabular and ch.isdigit() and nxt.isdigit()):
                x += self.kern.pair(ch, nxt, coords) * unit
        advance = x - tracking * px if text else 0.0

        ascent, descent = f.getmetrics()
        room = px // 2 + 4 * ss                            # for overshoot and side bearings
        ox, oy = room, room + ascent
        big = Image.new("L", (int(ox + max(advance, 0) + room + px), int(oy + descent + room)), 0)
        draw = ImageDraw.Draw(big)
        for ch, pen in zip(text, pens):
            draw.text((ox + pen, oy), ch, font=f, fill=255, anchor="ls")
        box = big.getbbox()                                # where the ink really is
        if not box:                                        # spaces only
            return Ink(Image.new("L", (1, 1), 0), 0, 0, 0.0, advance / ss, 0.0)
        l, t, r, b = box
        # Cut so the ink's left edge and the baseline both fall on whole output pixels.
        x0 = l - 2 * ss
        y0 = oy - int(np.ceil((oy - t + ss) / float(ss))) * ss
        w = int(np.ceil((r + 2 * ss - x0) / float(ss))) * ss
        h = int(np.ceil((b + 2 * ss - y0) / float(ss))) * ss
        cut = big.crop((x0, y0, x0 + w, y0 + h))
        cap = -f.getbbox("H", anchor="ls")[1] / float(ss)
        return Ink(cut.reduce(ss), 2, (oy - y0) // ss, (r - l) / float(ss), advance / ss, cap)


def paint(img, ink, x, baseline, color, opacity=1.0):
    """Put a line on an RGB image with its inked left edge at x and its baseline at `baseline`."""
    if opacity <= 0.003:
        return
    mask = ink.mask if opacity >= 0.997 else ink.mask.point(lambda v: int(v * opacity + 0.5))
    img.paste(color, (int(round(x)) - ink.left, int(round(baseline)) - ink.base), mask)


def disc(diameter, ss=4):
    """A filled circle as a coverage mask."""
    big = Image.new("L", (diameter * ss, diameter * ss), 0)
    ImageDraw.Draw(big).ellipse((0, 0, diameter * ss - 1, diameter * ss - 1), fill=255)
    return big.reduce(ss)


# --------------------------------------------------------------------------------------------
# The job: settings, segments, where files live
# --------------------------------------------------------------------------------------------

class Job:
    def __init__(self, timeline_path, work=None):
        self.timeline_path = Path(timeline_path).resolve()
        try:
            data = json.loads(self.timeline_path.read_text())
        except json.JSONDecodeError as exc:
            raise ComposeError("%s is not valid JSON: %s" % (self.timeline_path.name, exc))
        self.base = self.timeline_path.parent
        cfg = dict(DEFAULTS)
        for k, v in data.items():
            if k in ("transition", "caption", "type") and isinstance(v, dict):
                cfg[k] = dict(DEFAULTS[k], **v)
            elif k != "segments":
                cfg[k] = v
        self.cfg = cfg
        self.W, self.H, self.fps = int(cfg["width"]), int(cfg["height"]), int(cfg["fps"])
        if self.W % 2 or self.H % 2:
            raise ComposeError("width and height must be even")
        self.segments = data.get("segments") or []
        if not self.segments:
            raise ComposeError("the timeline has no segments")
        self.orange, self.ink, self.paper = rgb(cfg["orange"]), rgb(cfg["ink"]), rgb(cfg["paper"])
        self.work = Path(work).resolve() if work else self.base / "work" / self.timeline_path.stem
        self.work.mkdir(parents=True, exist_ok=True)
        self.used, self.lock = set(), threading.Lock()
        self.type = Type(self.find(cfg["font"]))
        self.code = hashlib.sha1(Path(__file__).read_bytes()).hexdigest()[:10]
        self.plan()

    def find(self, p):
        """A path from the timeline: as given, beside the timeline, or beside this script."""
        p = Path(os.path.expanduser(str(p)))
        for cand in ([p] if p.is_absolute() else [self.base / p, HERE / p]):
            if cand.exists():
                return cand.resolve()
        raise ComposeError("file not found: %s" % p)

    def seconds(self, seg, i):
        kind = seg.get("type")
        if kind == "clip":
            speed = float(seg.get("speed", 1))
            if speed <= 0:
                raise ComposeError("segment %d: speed must be above 0" % (i + 1))
            if "out" in seg:
                return (float(seg["out"]) - float(seg.get("in", 0))) / speed
            if "dur" in seg:
                return float(seg["dur"])
            raise ComposeError("segment %d (clip): give 'out', or 'dur'" % (i + 1))
        if kind in ("poster", "still", "end"):
            if "dur" not in seg:
                raise ComposeError("segment %d (%s): give 'dur' in seconds" % (i + 1, kind))
            return float(seg["dur"])
        raise ComposeError("segment %d: unknown type %r (poster, clip, still or end)" % (i + 1, kind))

    def plan(self):
        """Frame counts, and the frames each transition takes from both of its sides."""
        fps = self.fps
        self.frames, self.trans = [], []
        for i, seg in enumerate(self.segments):
            n = int(round(self.seconds(seg, i) * fps))
            if n < 2:
                raise ComposeError("segment %d is shorter than two frames" % (i + 1))
            self.frames.append(n)
            t = dict(self.cfg["transition"])
            given = seg.get("transition")
            if isinstance(given, str):
                t["type"] = given
            elif isinstance(given, dict):
                t.update(given)
            if i == 0 or t.get("type") in (None, "cut", "none"):
                t = {"type": "cut", "dur": 0.0}
            elif t["type"] not in ("dissolve", "slide"):
                raise ComposeError("segment %d: transition %r (dissolve, slide or cut)"
                                   % (i + 1, t["type"]))
            if t["dur"] > 0.3:
                print("  note: segment %d transition shortened from %.2f s to 0.3 s" % (i + 1, t["dur"]))
                t["dur"] = 0.3
            t["frames"] = min(int(round(float(t["dur"]) * fps)), n - 1)
            self.trans.append(t)
        # the frames segment i keeps running under the next segment's way in
        self.handle = [self.trans[i + 1]["frames"] if i + 1 < len(self.segments) else 0
                       for i in range(len(self.segments))]
        self.starts = [sum(self.frames[:i]) for i in range(len(self.frames))]
        self.total = sum(self.frames)

    def use(self, path):
        """Note a work file as part of this run; the rest of the folder is cleared afterwards."""
        with self.lock:
            self.used.add(Path(path).name)
        return path

    def key(self, *parts):
        blob = json.dumps([self.code, self.W, self.H, self.fps, parts], sort_keys=True, default=str)
        return hashlib.sha1(blob.encode()).hexdigest()[:14]

    def stamp(self, path):
        st = Path(path).stat()
        return [str(path), st.st_size, st.st_mtime_ns]


def encoder(job, out_path, pix_fmt="rgb24"):
    """An ffmpeg that takes raw frames on stdin and writes a lossless segment."""
    vf = ["-vf", (TO_YUV + ",format=yuv420p," if pix_fmt == "rgb24" else "") + STAMP]
    cmd = [FFMPEG, "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", pix_fmt,
           "-s", "%dx%d" % (job.W, job.H), "-r", str(job.fps), "-i", "-",
           *vf, *LOSSLESS, str(out_path)]
    return subprocess.Popen(cmd, stdin=subprocess.PIPE, stderr=subprocess.PIPE)


def finish(proc, what):
    proc.stdin.close()
    err = proc.stderr.read().decode("utf-8", "replace")
    if proc.wait() != 0:
        raise ComposeError("ffmpeg failed while writing %s:\n  %s" % (what, err.strip()[-800:]))


# --------------------------------------------------------------------------------------------
# Cards
# --------------------------------------------------------------------------------------------

def card_colors(job, seg):
    bg = seg.get("bg", job.cfg["card"])
    if bg not in ("orange", "paper"):
        raise ComposeError("card bg %r (orange or paper)" % bg)
    return (job.orange if bg == "orange" else job.paper), job.ink


def fit_size(job, text, wanted, wght, wdth, tracking, tabular=False):
    """The wanted size, or smaller if the line would pass the right margin."""
    room = job.W - 2 * int(job.cfg["margin"])
    probe_ink = job.type.line(text, 200, wght, wdth, tracking, tabular)
    return min(float(wanted), 200.0 * room / max(probe_ink.width, 1.0))


def poster_frames(job, seg, n):
    """One huge line, one small line under it, bottom left. Optionally the number counts."""
    W, H, fps, M = job.W, job.H, job.fps, int(job.cfg["margin"])
    bg, ink = card_colors(job, seg)
    title = str(seg.get("title", ""))
    sub = str(seg.get("sub", ""))
    count = seg.get("count")
    counting = bool(count) and "{n}" in title
    if count and not counting:
        raise ComposeError("poster: 'count' needs {n} in the title, for example \"30 \u2192 {n}\"")
    wght, wdth, track = job.cfg["type"]["title"]

    if counting:
        a, b = int(count["from"]), int(count["to"])
        c_dur, c_delay = float(count.get("dur", 1.2)), float(count.get("delay", 0.3))
        widest = max((title.replace("{n}", str(v)) for v in (a, b)), key=len)
    else:
        a = b = 0
        c_dur = c_delay = 0.0
        widest = title
    size = fit_size(job, widest, seg.get("size", 600), wght, wdth, track, counting)
    sub_size = float(seg.get("sub_size", 88))
    sub_ink = job.type.line(sub, sub_size, *job.cfg["type"]["sub"]) if sub else None

    # From the bottom margin up: the small line, a gap, the huge line.
    sub_base = H - M
    title_base = (sub_base - sub_ink.cap - round(0.62 * sub_size)) if sub_ink else H - M

    def frame(value):
        img = Image.new("RGB", (W, H), bg)
        text = title.replace("{n}", str(value)) if counting else title
        paint(img, job.type.line(text, size, wght, wdth, track, counting), M, title_base, ink)
        if sub_ink:
            paint(img, sub_ink, M, sub_base, ink)
        return img.tobytes()

    last = (None, None)
    for f in range(n):
        if counting:
            p = (f / float(fps) - c_delay) / c_dur if c_dur > 0 else 1.0
            value = int(round(a + (b - a) * ease_out(p, 4)))
        else:
            value = 0
        if last[0] != value:
            last = (value, frame(value))
        yield last[1]


def end_frames(job, seg, n):
    """The icon top left; the name huge, a line and the address bottom left. One left edge."""
    W, H, fps, M = job.W, job.H, job.fps, int(job.cfg["margin"])
    bg, ink = card_colors(job, seg)
    title = str(seg.get("title", "Dock Buddy"))
    line = str(seg.get("line", ""))
    url = str(seg.get("url", ""))

    kinds = job.cfg["type"]
    size = fit_size(job, title, seg.get("size", 330), *kinds["title"])
    title_ink = job.type.line(title, size, *kinds["title"])
    line_ink = job.type.line(line, float(seg.get("line_size", 64)), *kinds["sub"]) if line else None
    url_ink = job.type.line(url, float(seg.get("url_size", 44)), *kinds["url"]) if url else None

    icon = None
    icon_path = seg.get("icon", job.cfg.get("icon"))
    if icon_path:
        src = Image.open(job.find(icon_path)).convert("RGBA")
        want = int(seg.get("icon_size", 200))
        box = src.getchannel("A").point(lambda v: 255 if v > 128 else 0).getbbox() or (0, 0) + src.size
        scale = want / float(box[2] - box[0])
        icon = src.resize((max(1, int(round(src.width * scale))), max(1, int(round(src.height * scale)))),
                          Image.LANCZOS)
        icon_dx, icon_dy = int(round(box[0] * scale)), int(round(box[1] * scale))

    # Baselines from the bottom margin up.
    y = H - M
    url_base = line_base = None
    if url_ink:
        url_base = y
        y -= url_ink.cap + 40
    if line_ink:
        line_base = y
        y -= line_ink.cap + 56
    title_base = y

    layers = []                                   # (draw function, order of arrival)
    if icon is not None:
        layers.append(("icon", None, M, M))
    layers.append(("ink", title_ink, M, title_base))
    if line_ink:
        layers.append(("ink", line_ink, M, line_base))
    if url_ink:
        layers.append(("ink", url_ink, M, url_base))

    rise, each, gap, first = 22, 0.30, 0.06, 0.08   # px, seconds, seconds, seconds
    settled_at = first + gap * (len(layers) - 1) + each

    def frame(t):
        img = Image.new("RGB", (W, H), bg)
        for i, (kind, item, x, y0) in enumerate(layers):
            e = ease_out((t - first - gap * i) / each)
            dy = int(round(rise * (1 - e)))
            if e <= 0.003:
                continue
            if kind == "icon":
                im = icon
                if e < 0.997:
                    im = icon.copy()
                    im.putalpha(icon.getchannel("A").point(lambda v: int(v * e + 0.5)))
                img.paste(im, (x - icon_dx, y0 - icon_dy + dy), im)
            else:
                paint(img, item, x, y0 + dy, ink, e)
        return img.tobytes()

    still = None
    for f in range(n):
        t = f / float(fps)
        if t >= settled_at:
            still = still or frame(t)
            yield still
        else:
            yield frame(t)


def render_card(job, i, seg, out_path):
    n, h = job.frames[i], job.handle[i]
    frames = poster_frames(job, seg, n) if seg["type"] == "poster" else end_frames(job, seg, n)
    proc = encoder(job, out_path)
    last = None
    try:
        for buf in frames:
            proc.stdin.write(buf)
            last = buf
        for _ in range(h):                         # the card holds under the next transition
            proc.stdin.write(last)
    except BrokenPipeError:
        pass
    finish(proc, out_path.name)


# --------------------------------------------------------------------------------------------
# Footage: clip and still
# --------------------------------------------------------------------------------------------

def caption_png(job, seg, path):
    """The caption, and its step numeral if any, as a tight RGBA picture. Returns where its
    top left goes in the frame so that the text lands on the caption line."""
    cap = dict(job.cfg["caption"])
    for k in ("x", "baseline", "size"):
        if "caption_" + k in seg:
            cap[k] = seg["caption_" + k]
    size, x0, base = float(cap["size"]), int(cap["x"]), int(cap["baseline"])
    text_ink = job.type.line(str(seg["caption"]), size, *job.cfg["type"]["caption"])
    step = seg.get("step")
    pad = 4
    cap_h = text_ink.cap
    if step is not None:
        d = even(cap_h * 1.5)
        gap = int(round(size * 0.34))
        num = job.type.line(str(step), size * 0.62, *job.cfg["type"]["numeral"])
    else:
        d = gap = 0
        num = None
    above = max(text_ink.base, int(np.ceil((d - cap_h) / 2.0 + cap_h))) + pad
    below = max(text_ink.mask.height - text_ink.base, int(np.ceil((d - cap_h) / 2.0))) + pad
    w = pad + d + gap + int(np.ceil(text_ink.width)) + pad + 4
    w, h = w + w % 2, above + below + (above + below) % 2
    img = Image.new("RGBA", (w, h), job.ink + (0,))
    base_y = above
    if num is not None:
        cy = base_y - cap_h / 2.0
        top = int(round(cy - d / 2.0))
        circle = Image.new("RGBA", (d, d), job.ink + (255,))
        circle.putalpha(disc(d))
        img.alpha_composite(circle, (pad, top))
        hole = Image.new("RGBA", num.mask.size, rgb(job.cfg["wallpaper"]) + (255,))
        hole.putalpha(num.mask)
        nx = pad + d / 2.0 - num.width / 2.0
        ny = cy + num.cap / 2.0
        img.alpha_composite(hole, (int(round(nx)) - num.left, int(round(ny)) - num.base))
    layer = Image.new("RGBA", text_ink.mask.size, job.ink + (255,))
    layer.putalpha(text_ink.mask)
    img.alpha_composite(layer, (pad + d + gap - text_ink.left, base_y - text_ink.base))
    save_png(img, path)
    # frame position of the picture's top left; x and y even so 4:2:0 overlay doesn't shift it
    px, py = x0 - pad, base - base_y
    return px - px % 2, py - py % 2, w, h


def shading_end(src, t, least):
    """How many rows the menu bar takes at the top of the source, counting the shading macOS
    draws under it. Read from the far-left edge of one frame; `least` if the desktop there
    isn't a plain colour."""
    seek = ["-ss", "%.3f" % t] if t > 0 else []
    try:
        raw = run([FFMPEG, "-v", "error", *seek, "-i", str(src), "-frames:v", "1", "-vf",
                   "crop=64:'min(ih,400)':16:0", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"])
    except ComposeError:
        return least
    rows = np.median(np.frombuffer(raw, np.uint8).reshape(-1, 64, 3).astype(np.float32), axis=1)
    tail = rows[300:]
    if len(tail) < 50 or tail.std(axis=0).max() > 1.5:
        return least
    off = np.where(np.abs(rows[:300] - np.median(tail, axis=0)).max(axis=1) > 1.0)[0]
    end = int(off.max()) + 1 if len(off) else 0
    return max(least, end) if end <= 260 else least


def zoom_window(job, seg, sw, sh, off_x, off_y, band_h):
    """The part of the (already aspect-cropped) source the zoom ends on, as x, y, w, h.
    The rectangle asked for is kept whole, above the caption band if there is one."""
    z = seg["zoom"]
    rect = z.get("rect") if isinstance(z, dict) else z
    if not rect or len(rect) != 4:
        raise ComposeError("zoom needs \"rect\": [x, y, w, h] in source px")
    x, y, w, h = [float(v) for v in rect]
    x, y = x - off_x, y - off_y
    W, H = job.W, job.H
    k = min(W / w, (H - band_h) / h)            # output px per source px
    k = max(k, W / float(sw))                   # never wider than the source
    k = min(k, 10.0 * W / sw)                   # zoompan's limit
    vw, vh = W / k, H / k
    vx = x + w / 2.0 - vw / 2.0
    vy = y + h / 2.0 - ((H - band_h) / k) / 2.0
    vx = min(max(vx, 0.0), sw - vw)
    vy = min(max(vy, 0.0), sh - vh)
    return vx, vy, vw, vh


def render_footage(job, i, seg, out_path):
    W, H, fps = job.W, job.H, job.fps
    n, h = job.frames[i], job.handle[i]
    total = n + h
    src = job.find(seg["src"])
    sw0, sh0, src_dur, space, crange = probe(src)
    still = seg["type"] == "still"
    inputs, graph, counter = [], [], [0]

    def label():
        counter[0] += 1
        return "[v%d]" % counter[0]

    def step(cur, expr):
        out = label()
        graph.append("%s%s%s" % (cur, expr, out))
        return out

    # ---- input 0, and a constant frame rate before anything else
    if still:
        inputs += ["-framerate", str(fps), "-i", str(src)]
        cur = step("[0:v]", TO_YUV + ",format=yuv420p," + STAMP)
    else:
        speed = float(seg.get("speed", 1))
        t_in = float(seg.get("in", 0))
        if src_dur and t_in >= src_dur:
            raise ComposeError("segment %d: 'in' (%.2f s) is past the end of %s (%.2f s)"
                               % (i + 1, t_in, src.name, src_dur))
        # Screen recordings skip frames while nothing moves. Start decoding at the key frame
        # before 'in' and fill every gap with the frame that was on screen, then cut on 'in'.
        seek = ["-ss", "%.6f" % t_in, "-noaccurate_seek"] if t_in >= 2 else []
        inputs += [*seek, "-copyts", "-i", str(src)]
        chain = ([] if speed == 1 else ["setpts=PTS/%.6f" % speed]) + [
            "fps=%d" % fps,
            "trim=start=%.6f" % (t_in / speed),
            "setpts=PTS-STARTPTS",
            "tpad=stop_mode=clone:stop=-1",          # hold the last frame if the source runs out
        ]
        # Untagged footage (what the Mac's screen recorder writes) is BT.709, limited range:
        # say so and leave the pixels alone. Anything tagged otherwise is converted.
        if space in (None, "unknown", "bt709") and crange in (None, "unknown", "tv"):
            chain += ["format=yuv420p", STAMP]
        else:
            chain += [TO_YUV, "format=yuv420p", STAMP]
        cur = step("[0:v]", ",".join(chain))

    # ---- the menu bar: paint it with the row of desktop just under it, column by column
    cover = seg.get("cover_menubar", True)
    if cover:
        if cover is True:
            m = shading_end(src, 0.0 if still else float(seg.get("in", 0)), int(job.cfg["menubar_px"]))
        else:
            m = int(cover)
        m = m + m % 2 + 2
        if m + 2 >= sh0:
            raise ComposeError("segment %d: cover_menubar is taller than the source" % (i + 1))
        a, b, bar, out = label(), label(), label(), label()
        graph.append("%ssplit=2%s%s" % (cur, a, b))
        graph.append("%scrop=iw:2:0:%d,scale=iw:%d:flags=neighbor%s" % (b, m, m, bar))
        graph.append("%s%soverlay=0:0%s" % (a, bar, out))
        cur = out

    # ---- to the output's shape: the largest centred area of the source with the right aspect
    sw, sh, off_x, off_y = sw0, sh0, 0, 0
    if abs(sw0 * H - sh0 * W) > 2 * max(W, H):
        sw = min(sw0, even(sh0 * W / float(H)))
        sh = min(sh0, even(sw0 * H / float(W)))
        off_x, off_y = even((sw0 - sw) / 2.0), even((sh0 - sh) / 2.0)
        cur = step(cur, "crop=%d:%d:%d:%d" % (sw, sh, off_x, off_y))

    # ---- lift: the footage moves up a little and the desktop's bottom edge, averaged so
    # that compression noise doesn't streak, fills in below. The caption gets room under the
    # window. A clip that keeps its menu bar stays put.
    lift = even(float(seg.get("lift", job.cfg["lift"] if cover else 0)) * sh / float(H))
    if lift > 0:
        if lift >= sh // 2:
            raise ComposeError("segment %d: lift is more than half the frame" % (i + 1))
        a, b, fill, out = label(), label(), label(), label()
        graph.append("%scrop=%d:%d:0:%d,split=2%s%s" % (cur, sw, sh - lift, lift, a, b))
        graph.append("%scrop=iw:8:0:ih-8,scale=%d:2:flags=area,scale=%d:%d:flags=bilinear%s"
                     % (b, even(sw / 8.0), sw, lift, fill))
        graph.append("%s%svstack=inputs=2%s" % (a, fill, out))
        cur = out
        off_y += lift

    has_caption = bool(seg.get("caption"))
    zoom = seg.get("zoom")
    band = seg.get("caption_band", "auto")
    band_on = has_caption and (band is True or (band == "auto" and bool(zoom)))
    cap_cfg = job.cfg["caption"]
    band_h = 0
    if band_on:
        base = int(seg.get("caption_baseline", cap_cfg["baseline"]))
        size = float(seg.get("caption_size", cap_cfg["size"]))
        band_h = even((H - base) * 1.66 + size * 0.7)        # a little less air above the caps than below

    if zoom:
        z_at = float(zoom.get("at", 0.6)) if isinstance(zoom, dict) else 0.6
        z_dur = max(float(zoom.get("dur", 0.6)) if isinstance(zoom, dict) else 0.6, 1.0 / fps)
        vx, vy, vw, vh = zoom_window(job, seg, sw, sh, off_x, off_y, band_h)
        e = "(1-pow(1-min(max((it-%.4f)/%.4f,0),1),3))" % (z_at, z_dur)
        zoompan = ("zoompan=z='%d/(%d+(%.3f)*%s)':x='%.3f*%s':y='%.3f*%s':d=1:s=%dx%d:fps=%d"
                   % (sw, sw, vw - sw, e, vx, e, vy, e, W, H, fps))
        if still:
            cur = step(cur, "tpad=stop_mode=clone:stop=-1")
        cur = step(cur, zoompan)
    else:
        z_at = z_dur = 0.0
        cur = step(cur, "scale=%d:%d:flags=lanczos+accurate_rnd" % (W, H))
        if still:
            cur = step(cur, "tpad=stop_mode=clone:stop=-1")

    # ---- under a zoomed caption: a flat band of the desktop colour, up from the bottom edge
    # as the zoom starts (0.25 s, ease-out)
    if band_on:
        band_path = job.use(job.work / ("band-%s.png" % job.key("band", band_h, job.cfg["wallpaper"])))
        save_png(Image.new("RGB", (W, band_h), rgb(job.cfg["wallpaper"])), band_path)
        idx = inputs.count("-i")
        inputs += ["-i", str(band_path)]
        b = step("[%d:v]" % idx, "%s,format=yuv420p" % TO_YUV)
        out = label()
        graph.append("%s%soverlay=x=0:y='%d+2*round(%d*pow(1-min(max((t-%.4f)/0.25,0),1),3))'%s"
                     % (cur, b, H - band_h, band_h // 2, z_at, out))
        cur = out

    # ---- the caption: a short rise and fade, ease-out, 0.25 s
    if has_caption:
        cap_path = job.use(job.work / ("cap-%s.png" % job.key("cap", seg.get("caption"), seg.get("step"),
                                                    cap_cfg, job.cfg["ink"], job.cfg["wallpaper"],
                                                    job.cfg["font"], job.cfg["type"],
                                                    {k: v for k, v in seg.items() if k.startswith("caption_")})))
        cx, cy, _, _ = caption_png(job, seg, cap_path)
        # with a band, the caption arrives with the zoom; otherwise just after the way in
        at = float(seg.get("caption_at", z_at + 0.1 if band_on else cap_cfg["at"]))
        idx = inputs.count("-i")
        inputs += ["-loop", "1", "-framerate", str(fps), "-t", "%.3f" % (at + 0.6), "-i", str(cap_path)]
        c = step("[%d:v]" % idx, "%s,format=yuva420p,fade=t=in:st=%.4f:d=0.18:alpha=1" % (TO_YUV, at))
        out = label()
        graph.append("%s%soverlay=x=%d:y='%d+2*round(9*pow(1-min(max((t-%.4f)/0.25,0),1),3))'%s"
                     % (cur, c, cx, cy, at, out))
        cur = out

    graph.append("%sformat=yuv420p,%s[out]" % (cur, STAMP))
    run([FFMPEG, "-y", "-v", "error", *inputs, "-filter_complex", ";".join(graph),
         "-map", "[out]", "-frames:v", str(total), "-r", str(fps), *LOSSLESS, str(out_path)])


# --------------------------------------------------------------------------------------------
# Transitions and the final join
# --------------------------------------------------------------------------------------------

def read_yuv(job, path, start, count):
    """`count` frames of a segment file from frame `start`, as raw 4:2:0 arrays."""
    size = job.W * job.H * 3 // 2
    seek = ["-ss", "%.6f" % ((start - 0.5) / job.fps)] if start > 0 else []
    raw = run([FFMPEG, "-v", "error", *seek, "-i", str(path), "-frames:v", str(count),
               "-f", "rawvideo", "-pix_fmt", "yuv420p", "-"])
    if len(raw) != size * count:
        raise ComposeError("%s: wanted %d frames from frame %d, got %.2f"
                           % (Path(path).name, count, start, len(raw) / float(size)))
    return np.frombuffer(raw, np.uint8).reshape(count, size)


def planes(job, frame):
    W, H = job.W, job.H
    y = frame[:W * H].reshape(H, W)
    u = frame[W * H:W * H * 5 // 4].reshape(H // 2, W // 2)
    v = frame[W * H * 5 // 4:].reshape(H // 2, W // 2)
    return y, u, v


def render_transition(job, i, seg_files, out_path):
    """The first frames of segment i, with segment i-1 still leaving underneath."""
    t = job.trans[i]
    k = t["frames"]
    a = read_yuv(job, seg_files[i - 1], job.frames[i - 1], k)       # what follows the old one's end
    b = read_yuv(job, seg_files[i], 0, k)
    proc = encoder(job, out_path, "yuv420p")
    for j in range(k):
        e = ease_out((j + 1.0) / (k + 1.0))
        if t["type"] == "slide":                                    # the old one is pushed off to the left
            s = even(job.W * e)
            parts = []
            for pa, pb in zip(planes(job, a[j]), planes(job, b[j])):
                cut = s * pa.shape[1] // job.W
                parts.append(np.concatenate([pa[:, cut:], pb[:, :cut]], axis=1).ravel())
            frame = np.concatenate(parts)
        else:
            frame = (a[j].astype(np.float32) * (1.0 - e) + b[j].astype(np.float32) * e + 0.5).astype(np.uint8)
        proc.stdin.write(frame.tobytes())
    finish(proc, out_path.name)


def render_all(job, out_path, fresh=False):
    t0 = time.time()
    if fresh:
        shutil.rmtree(job.work, ignore_errors=True)
        job.work.mkdir(parents=True, exist_ok=True)
    n_seg = len(job.segments)
    seg_files, todo = [], []
    for i, seg in enumerate(job.segments):
        deps = [job.stamp(job.find(seg["src"]))] if seg["type"] in ("clip", "still") else []
        if seg["type"] == "end" and seg.get("icon", job.cfg.get("icon")):
            deps.append(job.stamp(job.find(seg.get("icon", job.cfg.get("icon")))))
        key = job.key("seg", seg, job.frames[i], job.handle[i], deps,
                      {k: v for k, v in job.cfg.items() if k not in ("transition", "crf", "output")})
        path = job.use(job.work / ("seg-%02d-%s.mp4" % (i + 1, key)))
        seg_files.append(path)
        if not path.exists():
            todo.append((i, seg, path))

    def build(item):
        i, seg, path = item
        t1 = time.time()
        tmp = path.with_suffix(".part.mp4")
        (render_card if seg["type"] in ("poster", "end") else render_footage)(job, i, seg, tmp)
        tmp.replace(path)
        return i, time.time() - t1

    print("segments: %d to render, %d reused" % (len(todo), n_seg - len(todo)))
    if todo:
        with ThreadPoolExecutor(max_workers=min(4, len(todo))) as pool:
            for i, took in pool.map(build, todo):
                seg = job.segments[i]
                name = seg.get("caption") or seg.get("title") or seg.get("src") or ""
                print("  %2d %-6s %5.2f s  rendered in %4.1f s  %s"
                      % (i + 1, seg["type"], job.frames[i] / float(job.fps), took, name))

    trans_files = {}
    for i in range(1, n_seg):
        if job.trans[i]["frames"] > 0:
            key = job.key("trans", seg_files[i - 1].name, seg_files[i].name, job.trans[i])
            path = job.use(job.work / ("trans-%02d-%s.mp4" % (i + 1, key)))
            if not path.exists():
                tmp = path.with_suffix(".part.mp4")
                render_transition(job, i, seg_files, tmp)
                tmp.replace(path)
            trans_files[i] = path

    # One pass: [transition into i][segment i after its transition frames] for every i.
    inputs, graph, parts = [], [], []
    for i in range(n_seg):
        k = job.trans[i]["frames"]
        if i in trans_files:
            inputs += ["-i", str(trans_files[i])]
            idx = len(inputs) // 2 - 1
            graph.append("[%d:v]setpts=PTS-STARTPTS[p%d]" % (idx, len(parts)))
            parts.append("[p%d]" % len(parts))
        inputs += ["-i", str(seg_files[i])]
        idx = len(inputs) // 2 - 1
        graph.append("[%d:v]trim=start_frame=%d:end_frame=%d,setpts=PTS-STARTPTS[p%d]"
                     % (idx, k, job.frames[i], len(parts)))
        parts.append("[p%d]" % len(parts))
    graph.append("%sconcat=n=%d:v=1:a=0,fps=%d,format=yuv420p,%s[out]"
                 % ("".join(parts), len(parts), job.fps, STAMP))
    out_path = Path(out_path)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    run([FFMPEG, "-y", "-v", "error", *inputs, "-filter_complex", ";".join(graph), "-map", "[out]",
         "-frames:v", str(job.total), "-r", str(job.fps), "-fps_mode", "cfr",
         "-c:v", "libx264", "-preset", "medium", "-crf", str(job.cfg["crf"]),
         "-profile:v", "high", "-pix_fmt", "yuv420p", *COLOR_TAGS,
         "-movflags", "+faststart", "-an", str(out_path)])
    for f in job.work.iterdir():                      # leftovers from earlier versions of the timeline
        if f.is_file() and f.name not in job.used and f.suffix in (".mp4", ".png"):
            f.unlink()
    took = time.time() - t0
    print("wrote %s  %.2f s, %d frames at %d fps, %.1f MB, rendered in %.1f s"
          % (out_path, job.total / float(job.fps), job.total, job.fps,
             out_path.stat().st_size / 1e6, took))
    return took


# --------------------------------------------------------------------------------------------
# Exports from the finished video
# --------------------------------------------------------------------------------------------

def save_frame(job, video, t, out_path):
    Path(out_path).parent.mkdir(parents=True, exist_ok=True)
    seek = max(0.0, t - 0.4 / job.fps)
    run([FFMPEG, "-y", "-v", "error", "-ss", "%.6f" % seek, "-i", str(video), "-frames:v", "1",
         "-update", "1", str(out_path)])


def save_review_frames(job, video, folder):
    """One settled frame per segment, to look over a render quickly."""
    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    for i, seg in enumerate(job.segments):
        f = job.starts[i] + max(0, job.frames[i] - int(0.5 * job.fps) - 1)
        out = folder / ("%02d-%s.png" % (i + 1, seg["type"]))
        save_frame(job, video, f / float(job.fps), out)
        print("  frame %s  (%.2f s)" % (out, f / float(job.fps)))


def export_gif(video, out_path, start, end, width, fps, max_mb):
    """A looping GIF of a time range. If it comes out over the size limit, it is made again
    with fewer frames per second, then smaller, until it fits."""
    if end <= start:
        raise ComposeError("--gif-range: the end must be after the start")
    out_path = Path(out_path)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    tries = [(fps, width)]
    for f, s in ((12, 1.0), (12, 0.85), (10, 0.85), (10, 0.7), (8, 0.7), (8, 0.55), (6, 0.5)):
        cand = (min(fps, f), even(width * s))
        if cand not in tries:
            tries.append(cand)
    for f, w in tries:
        vf = ("fps=%d,scale=%d:-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=full[p];"
              "[b][p]paletteuse=dither=bayer:bayer_scale=5:diff_mode=rectangle" % (f, w))
        run([FFMPEG, "-y", "-v", "error", "-ss", "%.4f" % start, "-t", "%.4f" % (end - start),
             "-i", str(video), "-filter_complex", vf, "-loop", "0", str(out_path)])
        mb = out_path.stat().st_size / 1e6
        print("  gif %s  %d px wide, %d fps, %.2f MB" % (out_path, w, f, mb))
        if mb <= max_mb:
            return
    print("  note: the GIF is still over %.1f MB; use a shorter --gif-range" % max_mb)


def main():
    ap = argparse.ArgumentParser(description="Compose a product video from a JSON timeline.")
    ap.add_argument("timeline", help="the JSON timeline")
    ap.add_argument("-o", "--output", help="the .mp4 to write (default: \"output\" in the timeline, "
                                           "or the timeline's name with .mp4)")
    ap.add_argument("--work", help="folder for rendered segments (default: work/ beside the timeline)")
    ap.add_argument("--fresh", action="store_true", help="forget every rendered segment first")
    ap.add_argument("--no-render", action="store_true", help="use the existing .mp4 for --gif, --poster, --frames")
    ap.add_argument("--gif", metavar="OUT.gif", help="also export a looping GIF")
    ap.add_argument("--gif-range", nargs=2, type=float, metavar=("A", "B"), help="seconds (default: all)")
    ap.add_argument("--gif-width", type=int, default=960)
    ap.add_argument("--gif-fps", type=int, default=15)
    ap.add_argument("--gif-max-mb", type=float, default=8.0)
    ap.add_argument("--poster", metavar="OUT.png", help="also save one frame as PNG")
    ap.add_argument("--at", type=float, default=0.0, metavar="T", help="the second --poster is taken at")
    ap.add_argument("--frames", metavar="DIR", help="also save one settled frame per segment")
    args = ap.parse_args()

    try:
        job = Job(args.timeline, args.work)
        out = Path(args.output or job.cfg.get("output") or job.timeline_path.with_suffix(".mp4").name)
        if not out.is_absolute():
            out = (Path.cwd() / out) if args.output else (job.base / out)
        if args.no_render:
            if not out.exists():
                raise ComposeError("--no-render: %s isn't there yet" % out)
        else:
            render_all(job, out, args.fresh)
        if args.poster:
            save_frame(job, out, args.at, args.poster)
            print("  poster %s  (%.2f s)" % (args.poster, args.at))
        if args.frames:
            save_review_frames(job, out, args.frames)
        if args.gif:
            a, b = args.gif_range or (0.0, job.total / float(job.fps))
            export_gif(out, args.gif, a, min(b, job.total / float(job.fps)), args.gif_width,
                       args.gif_fps, args.gif_max_mb)
    except ComposeError as exc:
        sys.exit("compose: %s" % exc)


if __name__ == "__main__":
    main()
