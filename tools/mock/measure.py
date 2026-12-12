#!/usr/bin/env python3
"""Measured mock check: the approved design mock against the CI screenshots of the app, in points and in colour.

The mock (`tools/mock/gen.py`) is rendered by Chromium at 3x, so a mock frame and an app screenshot (3x) are both 3 px per point. The
same detectors run on both images; nothing is read from the mock's source for the comparison, so a number is "what a person
looking at the picture would measure". Colour is compared as CIEDE2000 (tolerance 3), geometry in points (tolerance 2).

  measure.py render-mock OUT_DIR [theme ...]       render the mock frames (needs chromium) to OUT_DIR/mock-<theme>-<n>.png
  measure.py check SCREENSHOT_DIR MOCK_DIR OUT_MD [--sides OUT_DIR] [theme ...]
                                                   measure both, write the markdown table, and side-by-side PNGs
  measure.py selftest MOCK_DIR                     run the detectors on the mock and compare with the mock's own DOM boxes (rects-<theme>.json)

Screens (mock frame -> screenshot name): 0 Inbox 01-inbox, 1 Channels 04-channels, 2 One channel 05-channel, 3 Customise 08-customise,
4 Appearance 12-appearance. Themes: rose-pine (dark), rose-pine-dawn (light); the screenshot prefix is `<theme>-default-`.
Needs numpy and Pillow.
"""
import json
import math
import os
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

S = 3  # pixels per point, in the mock render and in the screenshots
HERE = Path(__file__).resolve().parent
THEMES = json.loads((HERE.parents[1] / "Resources/themes.json").read_text())["themes"]
SCREENS = [  # (key, title, mock frame index, screenshot stem)
    ("inbox", "Inbox", 0, "01-inbox"),
    ("channels", "Channels", 1, "04-channels"),
    ("channel", "One channel", 2, "05-channel"),
    ("customise", "Customise", 3, "08-customise"),
    ("appearance", "Appearance", 4, "12-appearance"),
]
TOL_E, TOL_PT = 3.0, 2.0


# ---------------------------------------------------------------- colour

def _lab(rgb):
    c = np.asarray(rgb, dtype=float) / 255
    c = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    x = (c @ np.array([0.4124564, 0.3575761, 0.1804375])) / 0.95047
    y = c @ np.array([0.2126729, 0.7151522, 0.0721750])
    z = (c @ np.array([0.0193339, 0.1191920, 0.9503041])) / 1.08883
    f = lambda t: np.where(t > 0.008856, np.cbrt(t), 7.787 * t + 16 / 116)
    fx, fy, fz = f(x), f(y), f(z)
    return np.array([116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz)])


def delta_e(a, b):
    """CIEDE2000."""
    L1, a1, b1 = _lab(a)
    L2, a2, b2 = _lab(b)
    C1, C2 = math.hypot(a1, b1), math.hypot(a2, b2)
    Cm = (C1 + C2) / 2
    G = 0.5 * (1 - math.sqrt(Cm ** 7 / (Cm ** 7 + 25 ** 7)))
    a1p, a2p = (1 + G) * a1, (1 + G) * a2
    C1p, C2p = math.hypot(a1p, b1), math.hypot(a2p, b2)
    h1 = math.degrees(math.atan2(b1, a1p)) % 360
    h2 = math.degrees(math.atan2(b2, a2p)) % 360
    dL, dC = L2 - L1, C2p - C1p
    dh = h2 - h1
    if C1p * C2p == 0:
        dh = 0
    elif dh > 180:
        dh -= 360
    elif dh < -180:
        dh += 360
    dH = 2 * math.sqrt(C1p * C2p) * math.sin(math.radians(dh / 2))
    Lm, Cpm = (L1 + L2) / 2, (C1p + C2p) / 2
    if C1p * C2p == 0:
        hm = h1 + h2
    elif abs(h1 - h2) <= 180:
        hm = (h1 + h2) / 2
    else:
        hm = (h1 + h2 + 360) / 2 if h1 + h2 < 360 else (h1 + h2 - 360) / 2
    T = (1 - 0.17 * math.cos(math.radians(hm - 30)) + 0.24 * math.cos(math.radians(2 * hm))
         + 0.32 * math.cos(math.radians(3 * hm + 6)) - 0.20 * math.cos(math.radians(4 * hm - 63)))
    sl = 1 + 0.015 * (Lm - 50) ** 2 / math.sqrt(20 + (Lm - 50) ** 2)
    sc, sh = 1 + 0.045 * Cpm, 1 + 0.015 * Cpm * T
    rt = (-2 * math.sqrt(Cpm ** 7 / (Cpm ** 7 + 25 ** 7))
          * math.sin(math.radians(60 * math.exp(-(((hm - 275) / 25) ** 2)))))
    return math.sqrt((dL / sl) ** 2 + (dC / sc) ** 2 + (dH / sh) ** 2 + rt * (dC / sc) * (dH / sh))


def hexs(rgb):
    return "#%02X%02X%02X" % tuple(int(round(v)) for v in rgb)


def theme_colours(tid):
    t = next(x for x in THEMES if x["id"] == tid)
    return {k: tuple(int(v[i:i + 2], 16) for i in (1, 3, 5)) for k, v in t["colors"].items()}, t["mode"]


# ---------------------------------------------------------------- one picture

class Shot:
    def __init__(self, path, tid):
        self.im = np.asarray(Image.open(path).convert("RGB"), dtype=float)
        self.H, self.W = self.im.shape[:2]
        self.hpt, self.wpt = self.H / S, self.W / S
        self.colours, self.mode = theme_colours(tid)
        self.dark = self.mode == "dark"
        self._bands = {}

    # -- sampling
    def patch(self, x, y, w=2.0, h=2.0):
        """Mean colour of a w x h pt patch centred at (x, y) pt."""
        x0, x1 = int((x - w / 2) * S), max(int((x + w / 2) * S), int((x - w / 2) * S) + 1)
        y0, y1 = int((y - h / 2) * S), max(int((y + h / 2) * S), int((y - h / 2) * S) + 1)
        return tuple(self.im[y0:y1, x0:x1].reshape(-1, 3).mean(axis=0))

    # -- boxes: rows that have an edge near the left margin
    def _edge_x(self, x0, x1, thr):
        a, b = int(x0 * S), int(x1 * S)
        d = np.abs(np.diff(self.im[:, a - 1:b], axis=1)).max(axis=2)
        hit = d > thr
        first = np.where(hit.any(axis=1), hit.argmax(axis=1) + a, -1)
        return first

    def bands(self, x0=6, x1=50, thr=3, min_h=20, min_straight=3):
        """Boxes (cards, fields, tiles) whose left edge is the most common edge in the window: top/bottom/left in pt, plus the corner radius."""
        key = (x0, x1, thr)
        if key in self._bands:
            return self._bands[key]
        edge = self._edge_x(x0, x1, thr)
        vals = edge[edge >= 0]
        if not len(vals):
            return []
        mode = int(np.bincount(vals).argmax())
        has = edge >= 0
        out, y = [], 0
        while y < self.H:
            if has[y]:
                s = y
                while y < self.H and (has[y] or (y + 1 < self.H and has[y + 1]) or (y + 2 < self.H and has[y + 2])):
                    y += 1
                e = y - 1
                seg = edge[s:e + 1]
                straight = int((np.abs(seg - mode) <= 1).sum()) / S
                if (e - s + 1) / S >= min_h and straight >= min_straight:
                    out.append({"top": s / S, "bottom": (e + 1) / S, "left": mode / S, "h": (e - s + 1) / S,
                                "radius": self._radius(edge, s, e, mode), "mode": mode})
            y += 1
        # the right edge: first change walking in from the right, on the middle row of the box
        for b in out:
            b["right"] = self._right(b)
            b["w"] = b["right"] - b["left"]
        self._bands[key] = out
        return out

    def _right(self, b):
        y = int((b["top"] + b["bottom"]) / 2 * S)
        row = self.im[y]
        ref = row[int(self.wpt * S) - 2]
        sym = self.wpt - b["left"]
        for x in range(int(self.wpt * S) - 3, int(b["left"] * S), -1):
            if np.abs(row[x] - ref).max() > 3 and x < (self.wpt - 3) * S:
                # the outermost px that differs from the margin; a soft shadow can sit outside the rim, so a box that is
                # centred on the screen keeps its symmetric edge
                r = (x + 1) / S
                return sym if abs(r - sym) <= 14 else r
        return sym

    @staticmethod
    def _radius(edge, s, e, mode):
        """Fit a circular corner to the left edge of the first rows of a box."""
        best, best_r = 1e9, 0
        n = min(e - s + 1, 60 * S)
        for r4 in range(8, 4 * 60):  # r in 2..60 pt, quarter-point steps
            r = r4 / 4 * S
            if r > n:
                break
            err, cnt = 0.0, 0
            for k in range(0, int(r) + 1, 2):
                y = s + k
                if edge[y] < 0:
                    err += r
                else:
                    d = r - k
                    pred = mode + r - math.sqrt(max(0.0, r * r - d * d))
                    err += abs(edge[y] - pred)
                cnt += 1
            err /= max(cnt, 1)
            if err < best:
                best, best_r = err, r
        return best_r / S

    # -- rows inside a box separated by hairlines
    def hairlines(self, box, x0=70, x1=-20, frac=0.55):
        a = int((box["left"] + x0) * S)
        b = int((box["right"] + x1) * S)
        sub = self.im[int(box["top"] * S) + 12 * S:int(box["bottom"] * S) - 12 * S, a:b]
        # a hairline row differs from the rows 3 px above and below it in most columns, with one sign
        diff = sub[3:-3] - 0.5 * (sub[:-6] + sub[6:])
        score = (np.abs(diff).max(axis=2) > 2.5).mean(axis=1)
        ys = np.nonzero(score > frac)[0] + 3 + int(box["top"] * S) + 12 * S
        lines, run = [], []
        for y in ys:
            if run and y - run[-1] > 2:
                lines.append(sum(run) / len(run) / S)
                run = []
            run.append(y)
        if run:
            lines.append(sum(run) / len(run) / S)
        return lines

    def row_edges(self, y, x0=0, x1=None, thr=6):
        """x positions (pt) of vertical edges on the row y (pt), grouped."""
        x1 = x1 or self.wpt
        row = self.im[int(y * S), int(x0 * S):int(x1 * S)]
        d = np.abs(np.diff(row, axis=0)).max(axis=1)
        xs = np.nonzero(d > thr)[0] + int(x0 * S)
        groups, cur = [], []
        for x in xs:
            if cur and x - cur[-1] > 3:
                groups.append((cur[0] / S, (cur[-1] + 1) / S))
                cur = []
            cur.append(x)
        if cur:
            groups.append((cur[0] / S, (cur[-1] + 1) / S))
        return groups

    def mask_bbox(self, colour, tol, box):
        """Bounding box (pt) of the pixels within tol (Lab distance) of `colour` inside box = (x0, y0, x1, y1) pt."""
        x0, y0, x1, y1 = [int(v * S) for v in box]
        sub = self.im[y0:y1, x0:x1]
        lab = _lab_arr(sub)
        d = np.linalg.norm(lab - _lab(colour), axis=2)
        m = d < tol
        if m.sum() < 12:
            return None
        ys, xs = np.nonzero(m)
        return ((xs.min() + x0) / S, (ys.min() + y0) / S, (xs.max() + 1 + x0) / S, (ys.max() + 1 + y0) / S, m, (x0, y0))

    def ink_rows(self, x0, x1, y0, y1, ink_tol=0.12):
        """Groups of rows that hold text between x0..x1 pt and y0..y1 pt: [(top, bottom, ink_rgb, weight)] in pt."""
        a, b, c, d = int(x0 * S), int(x1 * S), int(y0 * S), int(y1 * S)
        sub = self.im[c:d, a:b]
        bg = np.median(sub, axis=1, keepdims=True)
        dist = np.linalg.norm(sub - bg, axis=2)
        strong = (dist > 45) if self.dark else (dist > 70)
        rows = strong.sum(axis=1) >= 2
        groups, y = [], 0
        while y < len(rows):
            if rows[y]:
                s = y
                while y < len(rows) and (rows[y] or (y + 1 < len(rows) and rows[y + 1])):
                    y += 1
                seg = sub[s:y]
                dseg = dist[s:y]
                idx = np.unravel_index(np.argsort(dseg, axis=None)[-max(3, dseg.size // 400):], dseg.shape)
                ink = seg[idx].mean(axis=0)
                groups.append(((c + s) / S, (c + y) / S, tuple(ink), float((dseg > 0.6 * dseg.max()).mean())))
            y += 1
        return groups


def _lab_arr(arr):
    c = arr / 255
    c = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    x = (c @ np.array([0.4124564, 0.3575761, 0.1804375])) / 0.95047
    y = c @ np.array([0.2126729, 0.7151522, 0.0721750])
    z = (c @ np.array([0.0193339, 0.1191920, 0.9503041])) / 1.08883
    f = lambda t: np.where(t > 0.008856, np.cbrt(t), 7.787 * t + 16 / 116)
    fx, fy, fz = f(x), f(y), f(z)
    return np.stack([116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz)], axis=-1)


# ---------------------------------------------------------------- measurements per screen
# Each returns an ordered list of (name, kind, value): kind "pt" (a length) or "col" (an RGB colour). Missing things are None.

def _card_colours(sh, card, prefix, wash_y=0.2, rim=True):
    L, T, R, B = card["left"], card["top"], card["right"], card["bottom"]
    h = card["h"]
    out = [(f"{prefix} fill", "col", sh.patch(R - 8, T + h / 2, 3, 6))]
    out.append((f"{prefix} unread wash", "col", sh.patch(L + 6, T + max(30, wash_y * h), 3, 4)))
    if rim:
        s = int(T * S) + 1
        out.append((f"{prefix} rim (top)", "col", tuple(sh.im[s - 1:s + 2, int((L + 30) * S):int((L + 34) * S)].reshape(-1, 3).max(axis=0)
                                                          if not sh.dark else sh.im[s - 1:s + 2, int((L + 30) * S):int((L + 34) * S)].reshape(-1, 3).max(axis=0))))
    return out


def _accent_pill(sh, card, prefix):
    out = []
    cols = sh.colours
    box = (card["left"], card["top"] + card["h"] * 0.45, card["right"], card["bottom"])
    # accent button (lower half of the card: the unread dot is accent coloured too)
    hit = sh.mask_bbox(cols["accent"], 14, box)
    if hit:
        x0, y0, x1, y1 = hit[:4]
        out.append((f"{prefix} accent button", "col", sh.patch(x0 + 6, (y0 + y1) / 2, 3, 6)))
        out.append((f"{prefix} accent button height", "pt", y1 - y0))
        out.append((f"{prefix} accent button left", "pt", x0 - card["left"]))
    else:
        out += [(f"{prefix} accent button", "col", None), (f"{prefix} accent button height", "pt", None), (f"{prefix} accent button left", "pt", None)]
    # danger pill: its glyph and text are the danger colour; the fill sits 3 pt left of the glyph
    right_part = (card["left"] + card["w"] * 0.55, card["top"] + 4, card["right"] - 4, card["top"] + 42)
    hit = sh.mask_bbox(cols["danger"], 22, right_part)
    if hit:
        x0, y0, x1, y1 = hit[:4]
        cy = (y0 + y1) / 2
        fill = sh.patch(x0 - 3.5, cy, 2, 5)
        out.append((f"{prefix} urgent pill fill", "col", fill))
        # height: rows around the glyph that keep the pill fill colour
        col = np.asarray(fill)
        xa, xb = int((x0 - 5) * S), int((x1 + 5) * S)
        rows = []
        for y in range(int((y0 - 14) * S), int((y1 + 14) * S)):
            seg = sh.im[y, xa:xb]
            rows.append(float((np.abs(seg - col).max(axis=1) < 9).mean()))
        rows = np.array(rows)
        mid = int((cy - (y0 - 14)) * S)
        a = mid
        while a > 0 and rows[a] > 0.25:
            a -= 1
        b = mid
        while b < len(rows) - 1 and rows[b] > 0.25:
            b += 1
        out.append((f"{prefix} urgent pill height", "pt", (b - a - 1) / S))
        # the pill's words: the pixels farthest from the pill fill
        sub = sh.im[int((y0 - 1) * S):int((y1 + 1) * S), int((x0 + 12) * S):int(x1 * S)].reshape(-1, 3)
        far = np.argsort(np.abs(sub - col).sum(axis=1))[-max(4, len(sub) // 25):]
        out.append((f"{prefix} urgent pill text", "col", tuple(sub[far].mean(axis=0))))
    else:
        out += [(f"{prefix} urgent pill fill", "col", None), (f"{prefix} urgent pill height", "pt", None), (f"{prefix} urgent pill text", "col", None)]
    return out


def _card_title(sh, card, prefix):
    x0, x1 = card["left"] + 66, card["right"] - 92
    groups = sh.ink_rows(x0, x1, card["top"] + 12, min(card["bottom"], card["top"] + 80))
    out = []
    if len(groups) >= 2:
        top, bottom, ink, weight = groups[1]
        out.append((f"{prefix} title text", "col", ink))
        out.append((f"{prefix} title text height", "pt", bottom - top))
        out.append((f"{prefix} title above (meta to title)", "pt", top - groups[0][1]))
    else:
        out += [(f"{prefix} title text", "col", None), (f"{prefix} title text height", "pt", None), (f"{prefix} title above (meta to title)", "pt", None)]
    return out


def _large_title(sh, y0=50, y1=210, label="large title"):
    """Cap height and stem width of the first letter of the large title, and the ink colour."""
    ink = np.asarray(sh.colours["ink"], dtype=float)
    a, b, c, d = int(14 * S), int(150 * S), int(y0 * S), int(y1 * S)
    sub = sh.im[c:d, a:b]
    lab = _lab_arr(sub)
    dist = np.linalg.norm(lab - _lab(ink), axis=2)
    m = dist < (22 if sh.dark else 30)
    rows = np.nonzero(m.sum(axis=1) >= 4)[0]
    if not len(rows):
        return [(f"{label} cap height", "pt", None), (f"{label} stem", "pt", None), (f"{label} ink", "col", None), (f"{label} top", "pt", None)]
    # first text block of rows: the large title (the hit rows of the first 60 pt)
    start = rows[0]
    end = start
    for r in rows:
        if r - end > 3 * S:
            break
        end = r
    block = m[start:end + 1]
    cols = np.nonzero(block.sum(axis=0) >= 3)[0]
    x_first = cols[0]
    k = x_first
    while k < block.shape[1] and block[:, k].sum() >= 3:
        k += 1
    glyph = block[:, x_first:k]
    gr = np.nonzero(glyph.any(axis=1))[0]
    height = (gr[-1] - gr[0] + 1) / S
    # stem width: the row at 40 % of the glyph height, run of ink columns from its left edge
    ry = gr[0] + int(0.4 * (gr[-1] - gr[0]))
    row = glyph[ry]
    cnt = 0
    for v in row:
        if v:
            cnt += 1
        elif cnt:
            break
    ink_rgb = tuple(sub[start:end + 1][block].reshape(-1, 3)[np.argsort(dist[start:end + 1][block])[:max(10, int(block.sum() * 0.1))]].mean(axis=0))
    return [(f"{label} cap height", "pt", height), (f"{label} stem", "pt", cnt / S), (f"{label} ink", "col", ink_rgb),
            (f"{label} top", "pt", (c + start) / S)]


def m_inbox(sh):
    out = []
    bands = sh.bands()
    seg = bands[0] if bands else None
    cards = [b for b in bands if b["h"] >= 60]
    out.append(("screen inset (card left)", "pt", cards[0]["left"] if cards else None))
    out.append(("backdrop (upper)", "col", sh.patch(6, sh.hpt * 0.22, 4, 10)))
    out.append(("backdrop (middle)", "col", sh.patch(6, sh.hpt * 0.55, 4, 10)))
    lt = _large_title(sh)
    out += lt[:3]
    if cards and lt[3][2] is not None:
        out.append(("large title cap top to first card", "pt", cards[0]["top"] - lt[3][2]))
    if seg and seg["h"] < 60:
        out.append(("filter control height", "pt", seg["h"]))
        out.append(("filter control radius", "pt", seg["radius"]))
        out.append(("filter control to first card", "pt", cards[0]["top"] - seg["bottom"]))
    for i, name in enumerate(["Plex card", "Disk card"]):
        if len(cards) > i:
            c = cards[i]
            out.append((f"{name} height", "pt", c["h"]))
            if i == 0:
                out.append(("card radius", "pt", c["radius"]))
            if i + 1 < len(cards):
                out.append((f"gap {name} to next", "pt", cards[i + 1]["top"] - c["bottom"]))
            out += _card_colours(sh, c, name)
            if i == 0:
                out += _accent_pill(sh, c, name)
                out += _card_title(sh, c, name)
    return out


def m_channels(sh):
    out = []
    bands = sh.bands()
    tiles = [b for b in bands if 100 < b["h"] < 150]
    groups = [b for b in bands if b["h"] >= 150]
    out.append(("screen inset (card left)", "pt", (tiles or groups)[0]["left"] if (tiles or groups) else None))
    out.append(("backdrop (upper)", "col", sh.patch(6, sh.hpt * 0.22, 4, 10)))
    out.append(("backdrop (middle)", "col", sh.patch(6, sh.hpt * 0.55, 4, 10)))
    lt = _large_title(sh)
    out += lt[:3]
    if (tiles or groups) and lt[3][2] is not None:
        out.append(("large title cap top to first tile", "pt", (tiles or groups)[0]["top"] - lt[3][2]))
    if tiles:
        t = tiles[0]
        ymid = t["top"] + t["h"] / 2
        edges = sh.row_edges(ymid, 0, sh.wpt)
        # the two tiles: left rim, right rim of the first, left rim of the second, right rim of the second
        xs = [e for e in edges if (e[1] - e[0]) <= 4]
        gap = None
        if len(xs) >= 4:
            gap = xs[2][0] - xs[1][1]
        out.append(("pinned tile height", "pt", t["h"]))
        out.append(("gap between pinned tiles", "pt", gap))
        out.append(("tile radius", "pt", t["radius"]))
        t2 = (t["left"], t["top"], t["left"] + (xs[1][1] - xs[0][0] if len(xs) >= 2 else 173), t["bottom"])
        tc = {"left": t2[0], "top": t2[1], "right": t2[2], "bottom": t2[3], "h": t["h"]}
        out.append(("pinned tile fill", "col", sh.patch(tc["right"] - 8, tc["bottom"] - 8, 3, 3)))
        out.append(("pinned tile unread wash", "col", sh.patch(tc["left"] + 6, tc["top"] + 60, 3, 4)))
        s = int(t["top"] * S) + 1
        out.append(("pinned tile rim (top)", "col", tuple(sh.im[s - 1:s + 2, int((tc["left"] + 30) * S):int((tc["left"] + 34) * S)].reshape(-1, 3).max(axis=0))))
        out.append(("tile top to section label gap", "pt", None))
    if groups:
        g = groups[-1]
        out.append(("group card height / rows", "pt", None))
        out.append(("group card radius", "pt", g["radius"]))
        lines = sh.hairlines(g)
        edges_y = [g["top"]] + lines + [g["bottom"]]
        heights = [b - a for a, b in zip(edges_y, edges_y[1:])]
        out[-2] = ("group row height (mean)", "pt", sum(heights) / len(heights))
        out.append(("group first row height", "pt", heights[0]))
        out.append(("group card fill", "col", sh.patch(g["right"] - 8, g["top"] + 31, 3, 6)))
        s = int(g["top"] * S) + 1
        out.append(("group card rim (top)", "col", tuple(sh.im[s - 1:s + 2, int((g["left"] + 30) * S):int((g["left"] + 34) * S)].reshape(-1, 3).max(axis=0))))
        out.append(("row icon tile fill", "col", sh.patch(g["left"] + 14 + 3, g["top"] + heights[0] / 2, 2, 6)))
        if lines:
            out.append(("row hairline", "col", sh.patch(g["left"] + 160, lines[0], 4, 1)))
    return out


def m_channel(sh):
    out = []
    bands = sh.bands()
    cards = [b for b in bands if b["h"] >= 60]
    out.append(("screen inset (card left)", "pt", cards[0]["left"] if cards else None))
    out.append(("backdrop (upper)", "col", sh.patch(6, sh.hpt * 0.22, 4, 10)))
    out.append(("backdrop (middle)", "col", sh.patch(6, sh.hpt * 0.55, 4, 10)))
    # hero tile: from the centre column, the run of pixels that differ from the page beside it
    cx = sh.wpt / 2
    col_x = int((cx - 24) * S)
    ref = sh.im[:, int((cx - 80) * S)]
    d = np.abs(sh.im[:, col_x] - ref).max(axis=1)
    ys = np.nonzero(d[int(50 * S):int(300 * S)] > 5)[0] + int(50 * S)
    runs, cur = [], []
    for y in ys:
        if cur and y - cur[-1] > 2:
            runs.append((cur[0], cur[-1]))
            cur = []
        cur.append(y)
    if cur:
        runs.append((cur[0], cur[-1]))
    runs = [r for r in runs if 40 * S < r[1] - r[0] < 90 * S]
    if runs:
        a, b = runs[0]
        out.append(("hero tile height", "pt", (b - a + 1) / S))
        out.append(("hero tile fill", "col", sh.patch(cx - 24, (a + b) / 2 / S, 2, 6)))
        out.append(("hero tile top to first card", "pt", (cards[0]["top"] - a / S) if cards else None))
    else:
        out += [("hero tile height", "pt", None), ("hero tile fill", "col", None), ("hero tile top to first card", "pt", None)]
    for i, name in enumerate(["Plex card", "Reply card"]):
        if len(cards) > i:
            c = cards[i]
            out.append((f"{name} height", "pt", c["h"]))
            if i == 0:
                out.append(("card radius", "pt", c["radius"]))
            if i + 1 < len(cards):
                out.append((f"gap {name} to next", "pt", cards[i + 1]["top"] - c["bottom"]))
            out += _card_colours(sh, c, name)
            if i == 0:
                out += _accent_pill(sh, c, name)
                out += _card_title(sh, c, name)
    return out


def m_customise(sh):
    out = []
    sheet = sh.bands(6, 30, 3, min_h=200)
    sheet = [b for b in sheet if b["h"] > 300]
    out.append(("sheet inset (left)", "pt", sheet[0]["left"] if sheet else None))
    out.append(("sheet corner radius", "pt", sheet[0]["radius"] if sheet else None))
    lo = sheet[0]["left"] + 6 if sheet else 6
    inner = [b for b in sh.bands(lo, lo + 64, 3, min_h=30, min_straight=2) if b["h"] < 200]
    inner_cards = [b for b in inner if b["h"] > 80]
    below = inner_cards[0]["bottom"] if inner_cards else 0
    fields = [b for b in inner if 44 <= b["h"] <= 60 and b["top"] > below]
    cells = [b for b in inner if 30 <= b["h"] < 50 and b["w"] < 60]
    if inner_cards:
        c = inner_cards[0]
        out.append(("preview card height", "pt", c["h"]))
        out.append(("preview card radius", "pt", c["radius"]))
        out += _card_colours(sh, c, "preview card", wash_y=0.3)
    if fields:
        f = fields[0]
        out.append(("name field height", "pt", f["h"]))
        out.append(("name field radius", "pt", f["radius"]))
        out.append(("name field fill", "col", sh.patch(f["left"] + f["w"] * 0.5, f["top"] + 6, 4, 3)))
        out.append(("field content width", "pt", f["w"]))
    if cells:
        out.append(("icon cell size", "pt", cells[0]["h"]))
        out.append(("icon cell fill", "col", sh.patch(cells[0]["left"] + 3, cells[0]["top"] + cells[0]["h"] / 2, 2, 5)))
        if len(cells) > 1:
            out.append(("icon cell row gap", "pt", cells[1]["top"] - cells[0]["bottom"]))
    if len(fields) > 1:
        out.append(("toggle field height", "pt", fields[-1]["h"]))
    return out


def m_appearance(sh):
    out = []
    bands = sh.bands()
    seg = [b for b in bands if 30 < b["h"] < 60]
    tiles = [b for b in bands if 55 <= b["h"] <= 90 and b["w"] < 140]
    out.append(("screen inset (card left)", "pt", bands[0]["left"] if bands else None))
    out.append(("backdrop (upper)", "col", sh.patch(6, sh.hpt * 0.22, 4, 10)))
    out.append(("backdrop (middle)", "col", sh.patch(6, sh.hpt * 0.55, 4, 10)))
    lt = _large_title(sh)
    out += lt[:3]
    if seg and lt[3][2] is not None:
        out.append(("large title cap top to mode control", "pt", seg[0]["top"] - lt[3][2]))
    if seg:
        out.append(("mode control height", "pt", seg[0]["h"]))
        out.append(("mode control radius", "pt", seg[0]["radius"]))
    if tiles:
        t = tiles[0]
        edges = sh.row_edges(t["top"] + 30, 0, sh.wpt, thr=5)
        rims = [e for e in edges if (e[1] - e[0]) <= 5]
        out.append(("theme tile height", "pt", t["h"]))
        out.append(("theme tile width", "pt", t["w"]))
        out.append(("theme tile radius", "pt", t["radius"]))
        out.append(("gap between theme tiles", "pt", (rims[2][0] - rims[1][1]) if len(rims) >= 4 else None))
        if len(tiles) > 1:
            out.append(("theme tile row pitch", "pt", tiles[1]["top"] - t["top"]))
        out.append(("theme tile (2nd) fill", "col", sh.patch(t["left"] + 4 + t["w"] + 12, t["top"] + t["h"] / 2, 2, 8)))
    return out


MEASURE = {"inbox": m_inbox, "channels": m_channels, "channel": m_channel, "customise": m_customise, "appearance": m_appearance}


# ---------------------------------------------------------------- comparison

def compare(mock, build):
    rows = []
    mb = dict((n, (k, v)) for n, k, v in build)
    for name, kind, mv in mock:
        bv = mb.get(name, (kind, None))[1]
        if mv is None or bv is None:
            rows.append((name, kind, mv, bv, None, "not found"))
            continue
        if kind == "col":
            d = delta_e(mv, bv)
            rows.append((name, kind, mv, bv, d, "Match" if d <= TOL_E else "Differs"))
        else:
            d = bv - mv
            rows.append((name, kind, mv, bv, d, "Match" if abs(d) <= TOL_PT else "Differs"))
    return rows


def fmt(kind, v):
    if v is None:
        return "-"
    return hexs(v) if kind == "col" else f"{v:.1f} pt"


def table(rows):
    lines = ["| item | mock | build | ΔE or Δpt | result |", "|---|---|---|---|---|"]
    for name, kind, mv, bv, d, res in rows:
        dd = "-" if d is None else (f"ΔE {d:.1f}" if kind == "col" else f"{d:+.1f} pt")
        lines.append(f"| {name} | {fmt(kind, mv)} | {fmt(kind, bv)} | {dd} | {res} |")
    return "\n".join(lines)


def side_by_side(mock_png, shot_png, out_png, height=1100):
    a, b = Image.open(mock_png).convert("RGB"), Image.open(shot_png).convert("RGB")
    a = a.resize((int(a.width * height / a.height), height), Image.LANCZOS)
    b = b.resize((int(b.width * height / b.height), height), Image.LANCZOS)
    im = Image.new("RGB", (a.width + b.width + 24, height + 36), (30, 30, 36))
    im.paste(a, (0, 36))
    im.paste(b, (a.width + 24, 36))
    d = ImageDraw.Draw(im)
    d.text((8, 10), "mock (approved)", fill=(255, 255, 255))
    d.text((a.width + 32, 10), "build (CI screenshot)", fill=(255, 255, 255))
    im.save(out_png, optimize=True)


# ---------------------------------------------------------------- commands

def render_mock(out_dir, themes):
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        for f in ("InterVariable.woff2", "Manrope.ttf"):
            (Path(tmp) / f).write_bytes((HERE / f).read_bytes())
        for tid in themes:
            subprocess.run([sys.executable, str(HERE / "gen.py"), tid], cwd=tmp, check=True)
            board = Path(tmp) / f"board-{tid}.html"
            png = Path(tmp) / f"board-{tid}.png"
            subprocess.run(["chromium", "--headless=new", "--no-sandbox", "--hide-scrollbars", "--force-device-scale-factor=3",
                            "--window-size=1346,1960", "--virtual-time-budget=4000", f"--screenshot={png}", f"file://{board}"],
                           check=True, capture_output=True)
            im = Image.open(png).convert("RGB")
            for i in range(6):  # frames: 3 columns x 2 rows of 390 x 844 pt
                x, y = 44 + 434 * (i % 3), 94 + 938 * (i // 3)
                im.crop((x * S, y * S, (x + 390) * S, (y + 844) * S)).save(out_dir / f"mock-{tid}-{i}.png")


def check(shots, mocks, out_md, sides, themes):
    parts = []
    summary = []
    for tid in themes:
        for key, title, idx, stem in SCREENS:
            mock_png = Path(mocks) / f"mock-{tid}-{idx}.png"
            shot_png = Path(shots) / f"{tid}-default-{stem}.png"
            if not shot_png.exists():
                parts.append(f"### {title}, {tid}\n\nscreenshot missing: `{shot_png.name}`\n")
                continue
            mock, build = Shot(mock_png, tid), Shot(shot_png, tid)
            rows = compare(MEASURE[key](mock), MEASURE[key](build))
            ok = sum(1 for r in rows if r[5] == "Match")
            bad = [r for r in rows if r[5] != "Match"]
            summary.append((title, tid, ok, len(bad), bad))
            parts.append(f"### {title}, {tid}\n\n{table(rows)}\n")
            if sides:
                Path(sides).mkdir(parents=True, exist_ok=True)
                side_by_side(mock_png, shot_png, Path(sides) / f"{tid}-{key}.png")
    head = ["| screen | theme | Match | Differs / not found |", "|---|---|---|---|"]
    head += [f"| {t} | {tid} | {ok} | {bad} |" for t, tid, ok, bad, _ in summary]
    Path(out_md).write_text("\n".join(head) + "\n\n" + "\n".join(parts))
    for t, tid, ok, nbad, bad in summary:
        print(f"{t:12s} {tid:15s} match {ok:3d} differs {nbad:3d}")
        for r in bad:
            print("      ", r[0], fmt(r[1], r[2]), fmt(r[1], r[3]), r[4] if r[4] is None else round(r[4], 1), r[5])


def selftest(mocks):
    """The detectors run on the mock against the DOM boxes the mock itself reports."""
    for tid in ("rose-pine", "rose-pine-dawn"):
        dom = json.loads((Path(mocks) / f"rects-{tid}.json").read_text())
        for key, title, idx, stem in SCREENS[:2]:
            sh = Shot(Path(mocks) / f"mock-{tid}-{idx}.png", tid)
            truth = [it for it in dom[idx]["items"] if it[0] in ("card", "big", "group")]
            found = sh.bands()
            print(title, tid)
            for t in truth:
                best = min(found, key=lambda b: abs(b["top"] - t[2]), default=None)
                if best:
                    print(f"   DOM {t[0]:5s} y {t[2]:6.1f} h {t[4]:6.1f}  found y {best['top']:6.1f} h {best['h']:6.1f} r {best['radius']:4.1f}")


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    args = sys.argv[2:]
    all_themes = ["rose-pine", "rose-pine-dawn"]
    if cmd == "render-mock":
        render_mock(args[0], args[1:] or all_themes)
    elif cmd == "check":
        sides = None
        if "--sides" in args:
            i = args.index("--sides")
            sides = args[i + 1]
            del args[i:i + 2]
        check(args[0], args[1], args[2], sides, args[3:] or all_themes)
    elif cmd == "selftest":
        selftest(args[0])
    else:
        print(__doc__)
        sys.exit(2)
