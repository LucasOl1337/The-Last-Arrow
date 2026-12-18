#!/usr/bin/env python3
"""Bake Mizu · Claude into HD 2x pixel art for the Modo Dev (density 2.0).

No source images: every frame is drawn by this script. A small skeleton is
posed per frame (keyframes and cycles written below), cloth, hair and ribbon
follow it with a spring simulation, and the figure is painted part by part
with a fixed 26-colour palette on a 4x canvas. Each texel then takes the
palette colour that covers most of its 4x4 block (no blending, no partial
alpha), single-texel details are stamped on the final grid and a 1 px dark
edge is added outside the silhouette. The same pose always gives the same
pixels.

Outputs (game/dev/mizu_claude/): cast.png (colours on top, 1 px rim mask
below, like every other hero), atlas.gd and ui/mizu.png (384x225 card).

    python3 -I tools/mizu_claude_cast.py                 # bake
    python3 -I tools/mizu_claude_cast.py --sheet DIR     # also write review sheets and GIFs
"""
from __future__ import annotations

import argparse
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "game" / "dev" / "mizu_claude"
DENSITY = 2.0
STAND_H = 111   # head-to-sole texels at 2x, the same as the official Mizu
SS = 4          # supersampling of the painting canvas
PAD = 4
SHEET_W = 1024

# --- palette -------------------------------------------------------------------

PALETTE = [
    (0, 0, 0),          # 0 empty
    (11, 13, 26),       # 1 ink
    (21, 24, 39),       # 2 hair shadow
    (38, 43, 69),       # 3 hair
    (66, 78, 122),      # 4 hair sheen
    (164, 96, 62),      # 5 skin shadow
    (214, 144, 95),     # 6 skin
    (243, 190, 142),    # 7 skin light
    (22, 40, 100),      # 8 kimono deep
    (35, 67, 150),      # 9 kimono shadow
    (54, 101, 198),     # 10 kimono
    (98, 150, 236),     # 11 kimono light
    (166, 182, 214),    # 12 white shadow
    (243, 247, 255),    # 13 white
    (16, 17, 31),       # 14 hakama shadow
    (28, 32, 56),       # 15 hakama
    (47, 54, 88),       # 16 hakama light
    (84, 47, 26),       # 17 wood shadow
    (138, 83, 43),      # 18 wood
    (190, 128, 70),     # 19 wood light
    (245, 129, 31),     # 20 glasses orange
    (255, 198, 96),     # 21 glasses amber
    (30, 100, 200),     # 22 water deep
    (54, 169, 242),     # 23 water
    (134, 230, 255),    # 24 water light
    (233, 252, 255),    # 25 water white
    (44, 190, 192),     # 26 teal cord
]
INK = 1
HAIR = (2, 3, 4)
SKIN = (5, 6, 7)
KIM = (9, 10, 11)
KIM_DEEP = 8
WHITE = (12, 13, 13)
HAK = (14, 15, 16)
WOOD = (17, 18, 19)
ORANGE, AMBER = 20, 21
W_DEEP, W_MID, W_LIGHT, W_WHITE = 22, 23, 24, 25
TEAL = 26
# Thin dark lines and small bright details win ties when a 4x4 block is reduced.
WEIGHT = np.ones(len(PALETTE), np.float32)
WEIGHT[[INK]] = 1.25
WEIGHT[[ORANGE, AMBER, W_WHITE, 13, TEAL]] = 1.15

LIGHT = np.array([0.55, -0.83])   # toward the light: above and in front


# --- small vector helpers ------------------------------------------------------

def V(x, y):
    return np.array([float(x), float(y)])


def rot(v, deg):
    a = math.radians(deg)
    c, s = math.cos(a), math.sin(a)
    return np.array([v[0] * c - v[1] * s, v[0] * s + v[1] * c])


def down(deg, length=1.0):
    """A vector `length` long hanging straight down, swung `deg` toward the front (+x)."""
    a = math.radians(deg)
    return np.array([math.sin(a), math.cos(a)]) * length


def lerp(a, b, t):
    return a + (b - a) * t


def norm(v):
    n = math.hypot(v[0], v[1])
    return v / n if n > 1e-9 else np.array([0.0, 0.0])


def perp(v):
    return np.array([-v[1], v[0]])


def ik(root, target, l1, l2, bend):
    """Two-bone reach. `bend` = +1 bends the joint toward +x of the root->target line's left."""
    d = target - root
    dist = math.hypot(d[0], d[1])
    dist = max(1e-6, min(dist, l1 + l2 - 0.01))
    d = d / max(1e-6, math.hypot(d[0], d[1])) * dist
    a = (l1 * l1 - l2 * l2 + dist * dist) / (2 * dist)
    h = math.sqrt(max(0.0, l1 * l1 - a * a))
    mid = root + d / dist * a + perp(d / dist) * h * bend
    return mid, root + d


def spline(points, n=8):
    """Catmull-Rom through the points, n samples per span."""
    pts = [np.asarray(p, float) for p in points]
    if len(pts) < 3:
        return pts
    ext = [pts[0] * 2 - pts[1]] + pts + [pts[-1] * 2 - pts[-2]]
    out = []
    for i in range(1, len(ext) - 2):
        p0, p1, p2, p3 = ext[i - 1], ext[i], ext[i + 1], ext[i + 2]
        for k in range(n):
            t = k / n
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                              + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    out.append(pts[-1])
    return out


# --- painting canvas -------------------------------------------------------------

class Canvas:
    """Palette-index canvas at SS x the final texel grid; x0,y0..x1,y1 in texels."""

    def __init__(self, x0=-120, y0=-170, x1=120, y1=30, k=1):
        self.x0, self.y0 = x0, y0
        self.k = k                      # final texels per figure unit (1 in the atlas, 3 on the card)
        self.u = SS * k                 # painting pixels per figure unit
        self.w, self.h = (x1 - x0) * k, (y1 - y0) * k
        self.W, self.H = self.w * SS, self.h * SS
        self.idx = np.zeros((self.H, self.W), np.uint8)
        self.pixels = []   # (x, y, colour) stamped on the final grid, in order
        self.under = []    # same, but only where the texel is still empty

    # masks ---------------------------------------------------------------------
    def _new(self):
        im = Image.new("L", (self.W, self.H), 0)
        return im, ImageDraw.Draw(im)

    def _p(self, p):
        return ((p[0] - self.x0) * self.u, (p[1] - self.y0) * self.u)

    def poly(self, pts):
        im, d = self._new()
        d.polygon([self._p(p) for p in pts], fill=255)
        return np.asarray(im) > 0

    def disc(self, c, r):
        return self.tube([c, c], [r, r])

    def ellipse(self, c, rx, ry, deg=0.0):
        pts = [np.asarray(c, float) + rot(V(rx * math.cos(a), ry * math.sin(a)), deg)
               for a in np.linspace(0, math.tau, 40, endpoint=False)]
        return self.poly(pts)

    def tube(self, pts, radii, smooth=False):
        """Union of discs along a polyline, radius interpolated node to node."""
        pts = [np.asarray(p, float) for p in pts]
        radii = list(radii) if hasattr(radii, "__len__") else [radii] * len(pts)
        if smooth and len(pts) > 2:
            n = 8
            dense = spline(pts, n)
            rr = []
            for i in range(len(pts) - 1):
                for k in range(n):
                    rr.append(lerp(radii[i], radii[i + 1], k / n))
            rr.append(radii[-1])
            pts, radii = dense, rr
        im, d = self._new()
        for i in range(len(pts)):
            a, ra = pts[i], radii[i]
            b, rb = (pts[i + 1], radii[i + 1]) if i + 1 < len(pts) else (a, ra)
            steps = max(1, int(math.hypot(*(b - a)) * self.u / 1.5))
            for k in range(steps + 1):
                t = k / steps
                c = self._p(lerp(a, b, t))
                r = lerp(ra, rb, t) * self.u
                d.ellipse([c[0] - r, c[1] - r, c[0] + r, c[1] + r], fill=255)
        return np.asarray(im) > 0

    def grow(self, mask, texels):
        k = max(1, int(round(texels * self.u))) * 2 + 1
        return np.asarray(Image.fromarray(mask.astype(np.uint8) * 255).filter(ImageFilter.MaxFilter(k))) > 0

    def shift(self, mask, v):
        dx, dy = int(round(v[0] * self.u)), int(round(v[1] * self.u))
        return np.roll(np.roll(mask, dy, 0), dx, 1)

    # painting ------------------------------------------------------------------
    def paint(self, mask, ramp, shadow=1.6, light=0.0, sep=None, sep_color=INK, sep_w=1.3):
        """Fill with ramp = (shadow, base, light). `sep` (True or a mask) draws a dark seam
        just outside the part where it overlaps what is already painted (or the given mask)."""
        if isinstance(ramp, int):
            ramp = (ramp, ramp, ramp)
        ys = np.flatnonzero(mask.any(1))
        if ys.size == 0:
            return
        xs = np.flatnonzero(mask.any(0))
        m = self.u * 4
        y0, y1 = max(0, ys[0] - m), min(self.H, ys[-1] + 1 + m)
        x0, x1 = max(0, xs[0] - m), min(self.W, xs[-1] + 1 + m)
        sub = mask[y0:y1, x0:x1]
        idx = self.idx[y0:y1, x0:x1]
        if sep is not None and sep is not False:
            ring = self.grow(sub, sep_w) & ~sub & (idx > 0)
            if sep is not True:
                ring &= sep[y0:y1, x0:x1]
            idx[ring] = sep_color
        idx[sub] = ramp[1]
        if shadow > 0:
            idx[sub & ~self.shift(sub, LIGHT * shadow)] = ramp[0]
        if light > 0:
            idx[sub & ~self.shift(sub, -LIGHT * light)] = ramp[2]

    def fill(self, mask, color):
        self.idx[mask] = color

    def within(self, mask, inside, color):
        self.idx[mask & inside] = color

    def px(self, x, y, color):
        self.pixels.append((int(round(x)), int(round(y)), color))

    def dot(self, x, y, color):
        """One texel on the final grid, painted now so later parts still cover it."""
        gx, gy = (int(round(x)) - self.x0) * self.u, (int(round(y)) - self.y0) * self.u
        if 0 <= gx < self.W and 0 <= gy < self.H:
            self.idx[gy:gy + self.u, gx:gx + self.u] = color

    def line(self, a, b, color, under=False):
        """A crisp 1-texel line on the final grid."""
        if self.k > 1:
            mask = self.tube([a, b], [0.42, 0.42])
            if under:
                mask &= self.idx == 0
            self.idx[mask] = color
            return
        x0, y0, x1, y1 = (int(round(v)) for v in (a[0], a[1], b[0], b[1]))
        dx, dy = abs(x1 - x0), -abs(y1 - y0)
        sx, sy = (1 if x0 < x1 else -1), (1 if y0 < y1 else -1)
        err = dx + dy
        dest = self.under if under else self.pixels
        while True:
            dest.append((x0, y0, color))
            if x0 == x1 and y0 == y1:
                break
            e2 = 2 * err
            if e2 >= dy:
                err += dy
                x0 += sx
            if e2 <= dx:
                err += dx
                y0 += sy

    # reduction -----------------------------------------------------------------
    def reduce(self):
        """Final grid: the most common palette index of each SS x SS block."""
        blocks = self.idx.reshape(self.h, SS, self.w, SS).transpose(0, 2, 1, 3).reshape(self.h, self.w, SS * SS)
        best = np.zeros((self.h, self.w), np.float32)
        out = np.zeros((self.h, self.w), np.uint8)
        empty = (blocks == 0).sum(-1)
        for k in np.unique(self.idx):
            if k == 0:
                continue
            score = (blocks == k).sum(-1) * WEIGHT[k]
            take = score > best
            out[take] = k
            best[take] = score[take]
        out[empty > SS * SS * 0.5] = 0
        for x, y, c in self.under:
            gx, gy = (x - self.x0) * self.k, (y - self.y0) * self.k
            if 0 <= gx < self.w and 0 <= gy < self.h and out[gy, gx] == 0:
                out[gy, gx] = c
        for x, y, c in self.pixels:
            gx, gy = (x - self.x0) * self.k, (y - self.y0) * self.k
            if 0 <= gx < self.w and 0 <= gy < self.h:
                out[gy:gy + self.k, gx:gx + self.k] = c
        return out


def ribbon_poly(points, widths, n=6):
    """Outline of a band following the points with flat ends; widths are half-widths."""
    pts = [np.asarray(p, float) for p in points]
    if len(pts) > 2:
        dense = spline(pts, n)
        ww = []
        for i in range(len(pts) - 1):
            for k in range(n):
                ww.append(lerp(widths[i], widths[i + 1], k / n))
        ww.append(widths[-1])
        pts, widths = dense, ww
    left, right = [], []
    for i, p in enumerate(pts):
        a = pts[max(0, i - 1)]
        b = pts[min(len(pts) - 1, i + 1)]
        nrm = perp(norm(b - a))
        left.append(p + nrm * widths[i])
        right.append(p - nrm * widths[i])
    return left + right[::-1]


# --- the figure -------------------------------------------------------------------

THIGH, SHIN = 25.6, 25.6
UPPER, FORE = 14.0, 13.0
PONY_REST = [V(-3.6, -3.4), V(-8.2, -1.6), V(-11.4, 4.4), V(-12.6, 11.6), V(-11.8, 19.0)]
PONY_R = [2.0, 2.9, 3.0, 2.5, 1.7, 0.5]
RIB_REST = [[V(-4.0, -2.2), V(-8.0, -2.6), V(-11.6, -0.6)],
            [V(-3.6, 1.4), V(-6.6, 4.6), V(-8.0, 8.6)]]
DRAPE_REST = V(-1.5, 12.0)


def default_pose():
    return {
        "px": 0.0, "py": -55.0, "roll": 0.0, "lean": 0.0, "twist": 0.0, "head": 0.0, "hx": 0.0, "hy": 0.0,
        "na": (8.0, 22.0), "nh": None, "nj": None, "fj": None, "nel": V(-1, 0.4),
        "fa": (18.0, 60.0), "fh": None, "fel": V(-1, 0.4),
        "nf": V(-5.0, -4.0), "nfa": 0.0, "ff": V(7.0, -4.0), "ffa": 0.0,
        "nk": V(1, -0.15), "fk": V(1, -0.15),
        "bow": {"ang": 8.0, "draw": 0.0, "arrow": False},
        "katana": None,            # {"ang": deg, "len": 38}
        "hilt": True,
        "glasses": True, "eye": "open",
        "fx": [],
        "wide": 0.0,               # extra stance width hint for the hakama
    }


def solve(P):
    """Joint positions of a pose."""
    J = {}
    lean = P["lean"]
    pel = V(P["px"], P["py"])
    up = rot(V(0, -1), lean)
    fwd = rot(V(1, 0), lean)
    chest = pel + up * 21
    neck = chest + up * 7.5
    tw = P["twist"]
    J.update(pel=pel, up=up, fwd=fwd, chest=chest, neck=neck)
    J["sn"] = chest + up * 3.2 + fwd * (-2.0 - 7.0 * tw)
    J["sf"] = chest + up * 3.2 + fwd * (2.2 + 7.0 * tw)
    hc = neck + rot(V(1.6, -9.6), lean * 0.45 + P["head"]) + V(P["hx"], P["hy"])
    J["hc"] = V(round(hc[0]), round(hc[1]))
    J["hdeg"] = lean * 0.45 + P["head"]
    for side, sh in (("n", J["sn"]), ("f", J["sf"])):
        if P.get(side + "j") is not None:
            el, wr = (np.asarray(v, float) for v in P[side + "j"])
        elif P[side + "h"] is not None:
            target = np.asarray(P[side + "h"], float)
            d = target - sh
            hint = P[side + "el"]
            bend = 1 if np.dot(perp(norm(d)), hint) > 0 else -1
            el, wr = ik(sh, target, UPPER, FORE, bend)
        else:
            a1, a2 = P[side + "a"]
            el = sh + down(a1, UPPER)
            wr = el + down(a2, FORE)
        J[side + "el"], J[side + "wr"] = el, wr
        J[side + "hand"] = wr + norm(wr - el) * 2.6
    J["hn"] = pel + V(-1.6, 1.0)
    J["hf"] = pel + V(2.0, 1.0)
    for side, hip in (("n", J["hn"]), ("f", J["hf"])):
        ankle = np.asarray(P[side + "f"], float)
        d = ankle - hip
        bend = 1 if np.dot(perp(norm(d)), P[side + "k"]) > 0 else -1
        kn, an = ik(hip, ankle, THIGH, SHIN, bend)
        J[side + "kn"], J[side + "an"] = kn, an
    roll = P["roll"]
    J["roll"] = roll
    J["hrot"] = J["hdeg"] * 0.6 + roll
    if roll:
        for key, val in list(J.items()):
            if isinstance(val, np.ndarray):
                J[key] = rot(val, roll) if key in ("up", "fwd") else pel + rot(val - pel, roll)
    return J


def rest_state(J):
    """Hair, ribbon and cloth hanging at rest for a pose (used before any simulation)."""
    base = pony_base(J)
    return {
        "pony": [base + rot(o, J["hrot"]) for o in PONY_REST],
        "rib": [[base + rot(o, J["hrot"]) for o in tail] for tail in RIB_REST],
        "dn": DRAPE_REST.copy(), "df": DRAPE_REST.copy(),
        "hem_n": V(0, 0), "hem_f": V(0, 0),
    }


def pony_base(J):
    return J["hc"] + rot(V(-5.5, -8.0), J["hrot"])


def bow_shape(grip, ang, draw):
    u = rot(V(0, -1), ang)
    f = rot(V(1, 0), ang)
    tip = -10.5 - 7.5 * draw
    shrink = 4.5 * draw
    ctrl = [(-35 + shrink * 0.7, tip + 2.2), (-32.0 + shrink * 0.7, tip - 0.6), (-19, -3.2 - 2.2 * draw), (0, 0),
            (25, -3.4 - 2.4 * draw), (44.0 - shrink, tip - 1.2), (48 - shrink, tip + 2.0)]
    pts = [grip + u * a + f * b for a, b in ctrl]
    return pts, u, f


def draw_figure(cv: Canvas, P: dict, S: dict | None = None):
    J = solve(P)
    if S is None:
        S = rest_state(J)
    pel, up, fwd, chest, neck, hc = J["pel"], J["up"], J["fwd"], J["chest"], J["neck"], J["hc"]
    tw = P["twist"]
    far_kim = (KIM_DEEP, KIM[0], KIM[1])
    far_hak = (HAK[0], HAK[0], HAK[1])

    # -- bow in the far hand, behind everything else --------------------------------
    bow = P["bow"]
    nock = None
    late = []          # drawn over the finished figure
    if bow is not None:
        grip = J["fhand"]
        pts, bu, bf = bow_shape(grip, bow["ang"] + J["roll"], bow["draw"])
        stave = cv.tube(pts, [0.9, 1.1, 1.45, 1.6, 1.45, 1.1, 0.9], smooth=True)
        cv.paint(stave, WOOD, shadow=0.7)
        wrap = cv.tube([grip - bu * 3.2, grip + bu * 3.2], [1.9, 1.9])
        cv.paint(wrap, WHITE, shadow=0.9)
        lo, hi = pts[0], pts[-1]
        if bow["draw"] > 0.02 or bow.get("nock") is not None:
            nock = np.asarray(bow["nock"], float) if bow.get("nock") is not None else grip - bf * (6.5 + 27 * bow["draw"])
            cv.line(lo, nock, WHITE[1], under=True)
            cv.line(nock, hi, WHITE[1], under=True)
        else:
            cv.line(lo, hi, WHITE[1], under=True)
        if bow.get("arrow"):
            a0 = nock if nock is not None else grip - bf * 6.5
            adir = norm(grip + bu * 1.5 - a0) if nock is not None else bf
            a1 = a0 + adir * 46

            def arrow(a0=a0, a1=a1, adir=adir):
                cv.line(a0 + adir * 2, a1, WOOD[2])
                cv.line(a1 - adir * 3, a1, W_WHITE)
                for k in (1.5, 3.5, 5.5):
                    q = a0 + adir * k
                    cv.line(q + perp(adir) * 1.2, q - perp(adir) * 1.2, WHITE[1])
            late.append(arrow)

    # -- far arm ----------------------------------------------------------------------
    _arm(cv, J, P, S, "f", far_kim, far=True)

    # -- sheath on the far hip ---------------------------------------------------------
    kpos = pel + up * 4.2 + fwd * 6.2
    sdir = rot(norm(V(-0.90, 0.44)), P["lean"] * 0.5 + P.get("saya", 0.0) + J["roll"])
    saya = cv.tube([kpos, kpos + sdir * 33], [1.8, 1.4])
    cv.paint(saya, WOOD, shadow=0.8)
    band = cv.tube([kpos + sdir * 5, kpos + sdir * 8], [2.0, 2.0])
    cv.paint(band, TEAL, shadow=0)
    if P["hilt"]:
        tsuba = cv.tube([kpos + perp(sdir) * 2.6, kpos - perp(sdir) * 2.6], [0.95, 0.95])
        hilt = cv.tube([kpos - sdir * 1.5, kpos - sdir * 11], [1.5, 1.5])
        cv.paint(hilt, HAIR, shadow=0.7)
        cv.paint(tsuba, AMBER, shadow=0)
        for k in (4.0, 7.0, 10.0):
            q = kpos - sdir * k
            cv.dot(q[0], q[1], TEAL)

    # -- quiver on the back ---------------------------------------------------------------
    q0 = chest + up * (-13) + fwd * (-4.0 + 2.5 * tw)
    q1 = chest + up * 5.5 + fwd * (-15.5 + 2.5 * tw)
    qd = norm(q1 - q0)
    for k, spread in ((0, -15), (1, 2), (2, 17)):
        ad = rot(qd, spread)
        s0 = q1 + ad * 1.0
        shaft = cv.tube([s0, s0 + ad * 9.0], [0.7, 0.7])
        cv.paint(shaft, WOOD[1], shadow=0)
        fl = cv.tube([s0 + ad * 4.5, s0 + ad * 9.5], [1.5, 1.2])
        cv.paint(fl, WHITE, shadow=0.7)
    quiver = cv.tube([q0, q1], [3.3, 3.9])
    cv.paint(quiver, WOOD, shadow=1.4, light=0.6)
    rim = cv.tube([q1 - qd * 1.2 + perp(qd) * 3.6, q1 - qd * 1.2 - perp(qd) * 3.6], [1.0, 1.0])
    cv.paint(rim, WOOD[2], shadow=0)

    # -- legs ---------------------------------------------------------------------------
    far_leg = _leg(cv, J, P, S, "f", far_hak, far=True)
    hipm = cv.disc(pel + V(0.2, 0.5), 10.4) | cv.tube([pel + up * 0.5, pel + up * 5.0], [10.0, 9.4])
    cv.paint(hipm, HAK, shadow=1.8)
    _leg(cv, J, P, S, "n", HAK, far=False, over=far_leg)

    # -- torso ------------------------------------------------------------------------------
    wide = 2.6 * abs(tw)
    torso = cv.tube([pel + up * 4.5, chest - up * 2, chest + up * 3.0], [9.2 + wide * 0.3, 10.3 + wide * 0.8, 9.4 + wide * 0.8]) \
        | cv.disc(J["sn"], 5.0) | cv.disc(J["sf"], 4.6)
    cv.paint(torso, KIM, shadow=2.4, light=0.9, sep=True, sep_color=KIM_DEEP)
    # undershirt and collar
    a = chest + up * 7.2 + fwd * (0.5 - 3.0 * tw)
    b = chest + up * 7.6 + fwd * (7.0 - 1.6 * tw)
    c = chest + up * (-7.5) + fwd * (9.0 - 7.0 * tw)
    cv.within(cv.poly([a, b, c]), torso, WHITE[1])
    cv.within(cv.poly([a + fwd * 2.2, b, c]), torso, WHITE[0])
    cv.within(cv.tube([a - fwd * 0.3, c - fwd * 0.4], [1.25, 1.25]), torso, KIM[2])
    cv.within(cv.tube([a - fwd * 2.4 - up * 0.8, c - fwd * 2.6], [0.8, 0.8]), torso, KIM[0])
    # quiver strap
    cv.within(cv.tube([J["sn"] + up * 3.5 - fwd * 1.5, pel + up * 6 + fwd * 7.5], [0.8, 0.8]), torso, WOOD[0])
    # cord at the waist with a knot
    waist = cv.tube([pel + up * 5.6 - fwd * 11, pel + up * 5.6 + fwd * 11], [1.55, 1.55])
    cv.within(waist, torso | hipm, WHITE[0])
    cv.within(cv.shift(waist, V(0, -0.6)) & waist, torso | hipm, WHITE[1])
    knot = pel + up * 5.2 + fwd * 7.6
    cv.fill(cv.disc(knot, 1.7), TEAL)
    cv.fill(cv.tube([knot, knot + V(0.6, 6.0) + S["hem_n"] * 0.4], [1.0, 0.8]), TEAL)

    # -- ponytail and ribbon, then the head ------------------------------------------------
    base = pony_base(J)
    pony = cv.tube([base] + list(S["pony"]), PONY_R, smooth=True)
    cv.paint(pony, HAIR, shadow=1.2, light=0.7, sep=True)
    for tail in S["rib"]:
        rb = cv.tube([base] + list(tail), [1.25, 1.15, 1.0, 0.7], smooth=True)
        cv.paint(rb, WHITE, shadow=0.6, sep=True)
    if P.get("head_front"):
        _arm(cv, J, P, S, "n", KIM, far=False)
    _head(cv, J, P)
    cv.paint(cv.disc(base + V(0.6, 0.6), 2.3), WHITE, shadow=0.9, sep=True)

    # -- near arm, blade, effects ---------------------------------------------------------
    if not P.get("head_front"):
        _arm(cv, J, P, S, "n", KIM, far=False)
    if P["katana"] is not None:
        _katana(cv, J, P["katana"])
    for fx in P["fx"]:
        _fx(cv, J, fx)
    for job in late:
        job()
    return J


def _leg(cv, J, P, S, side, ramp, far, over=None):
    hip, kn, an = J["h" + side], J[side + "kn"], J[side + "an"]
    fa = P[side + "fa"] + J["roll"]
    lag = S["hem_" + side]
    shin = an - kn
    hem = kn + shin * 0.80 + lag
    # foot first: tabi and a straw sole
    toe = an + rot(V(7.6, 3.0), fa)
    heel = an + rot(V(-2.8, 3.0), fa)
    foot = cv.tube([an + rot(V(-0.5, 0.6), fa), an + rot(V(4.0, 1.6), fa), toe - rot(V(0.6, 0.9), fa)], [2.9, 2.5, 1.9])
    wr = (WHITE[0], WHITE[0], WHITE[1]) if far else WHITE
    cv.paint(foot, wr, shadow=0.9, sep=True)
    sole = cv.tube([heel + rot(V(0, 0.9), fa), toe + rot(V(0.2, 0.9), fa)], [0.85, 0.85])
    cv.paint(sole, WOOD[0] if far else WOOD[1], shadow=0)
    ank = cv.tube([an - norm(shin) * 6, an], [2.6, 2.4])
    cv.paint(ank, wr, shadow=0.8)
    # hakama leg: a wide band from the hip to a flat hem
    wide = P["wide"]
    band = cv.poly(ribbon_poly([hip, lerp(hip, kn, 0.55), kn, lerp(kn, hem, 0.6), hem],
                               [9.4, 9.9, 9.5 + wide * 0.4, 9.9 + wide * 0.7, 11.0 + wide]))
    leg = band | cv.disc(hip, 9.4)
    sep = True if over is None else (over | (cv.idx == WHITE[0]) | (cv.idx == WHITE[1]))
    cv.paint(leg, ramp, shadow=2.0, light=0.0 if far else 0.9, sep=sep)
    if not far:
        # two pleats that follow the leg
        for off in (-3.4, 0.2, 3.6):
            n1 = perp(norm(kn - hip))
            n2 = perp(norm(hem - kn))
            pleat = cv.tube([lerp(hip, kn, 0.35) + n1 * off, kn + (n1 + n2) * 0.5 * off, hem + n2 * off * 1.25], [0.55, 0.6, 0.6], smooth=True)
            cv.within(pleat, leg & (cv.idx == ramp[1]), ramp[0])
    return leg


def _arm(cv, J, P, S, side, ramp, far):
    sh, el, wr, hand = J["s" + side], J[side + "el"], J[side + "wr"], J[side + "hand"]
    f = norm(wr - el)
    drape = S["d" + side]
    m = el + f * (FORE * 0.50)
    skin = (SKIN[0], SKIN[0], SKIN[1]) if far else SKIN
    # forearm, guard and hand
    fore = cv.tube([m - f * 2, wr], [3.3, 2.9])
    cv.paint(fore, skin, shadow=1.0, sep=True)
    guard = cv.tube([lerp(m, wr, 0.35), wr - f * 0.4], [3.4, 3.1])
    cv.paint(guard, (HAK[0], HAK[1], HAK[2]) if not far else (HAK[0], HAK[0], HAK[1]), shadow=1.0)
    hd = cv.disc(hand, 2.9)
    cv.paint(hd, skin, shadow=0.9, sep=True)
    # sleeve: upper arm, bell and the hanging pocket
    n = perp(f)
    if n[1] < 0:
        n = -n          # the pocket hangs from the lower edge
    pocket = cv.poly([el + n * 4.6 - f * 3.0, m + n * 6.4 + f * 0.6, m + drape + f * 3.6, m + drape - f * 4.6, el + drape * 0.55 - f * 6.4])
    sleeve = cv.tube([sh, el, m], [5.7, 6.4, 7.0]) | pocket
    cv.paint(sleeve, ramp, shadow=2.0, light=0.0 if far else 0.8, sep=True, sep_color=KIM_DEEP)
    # white trim at the cuff and a wave stripe on the pocket
    cuff = cv.tube([m - n * 7.4 + f * 0.6, m + n * 6.8 + f * 0.6], [0.8, 0.8])
    cv.within(cuff, sleeve, ramp[1] if far else WHITE[0])
    # the pocket's hem: a darker band along its lower edge
    hem = cv.tube([el + drape - f * 6.0, m + drape + f * 3.2], [1.0, 1.0])
    cv.within(hem, pocket, KIM_DEEP if far else ramp[0])


def _head(cv, J, P):
    hc = J["hc"]
    R = lambda v: rot(v, J["hrot"])   # the head nods a little with the spine
    X = lambda x, y: hc + R(V(x, y))
    neck = cv.tube([J["neck"] - J["up"] * 1.5 + J["fwd"] * 1.2, X(0.5, 5.5)], [3.2, 3.0])
    cv.paint(neck, (SKIN[0], SKIN[0], SKIN[1]), shadow=0)
    face = cv.ellipse(X(1.6, 0.8), 7.7, 8.4, J["hrot"]) | cv.disc(X(4.4, 6.2), 3.4) | cv.disc(X(8.8, 1.9), 1.25)
    cv.paint(face, SKIN, shadow=1.5, light=0.8, sep=True)
    # hair: cap over the top and the back, fringe, side lock and a few loose spikes
    cap = cv.disc(X(-0.9, -1.3), 9.7) & ~cv.poly([X(0.2, -5.2), X(13, -6.8), X(13, 13), X(-3.2, 13), X(-3.6, 1.5)])
    cap |= cv.poly([X(-3.4, -9.5), X(0.6, -13.2), X(3.2, -9.2)]) | cv.poly([X(1.5, -9.6), X(6.4, -12.2), X(7.0, -8.0)])
    cap |= cv.poly([X(-9.6, 2.0), X(-11.8, 8.2), X(-6.5, 6.5)]) | cv.poly([X(-7.5, 4.0), X(-7.2, 10.8), X(-3.4, 6.0)])
    cv.paint(cap, HAIR, shadow=2.0, light=0.9, sep=True)
    fringe = cv.poly([X(0.0, -6.5), X(9.2, -7.4), X(10.6, -3.2), X(8.2, -5.2), X(7.0, -1.6), X(5.2, -4.8), X(3.4, -2.0), X(1.6, -5.0)])
    fringe |= cv.poly([X(4.5, -9.5), X(11.8, -8.6), X(9.0, -5.6)])
    cv.paint(fringe, HAIR, shadow=0.0, light=0.8)
    lock = cv.tube([X(-2.6, -4.0), X(-2.9, 2.0), X(-1.9, 7.8)], [2.3, 1.9, 0.7], smooth=True)
    cv.paint(lock, HAIR, shadow=0.9)
    # sheen band across the crown
    cv.within(cv.tube([X(-6.5, -6.2), X(-2.0, -8.8), X(3.0, -8.4)], [0.8, 0.9, 0.7], smooth=True), cap, HAIR[2])
    # face details, one texel at a time
    gx, gy = int(round(X(4.6, 0.4)[0])), int(round(X(4.6, 0.4)[1]))
    ex, ey = X(-3.6, 1.4)
    cv.dot(ex, ey, SKIN[0])
    cv.dot(ex, ey + 1, SKIN[0])
    mx, my = X(6.4, 5.6)
    cv.dot(mx, my, SKIN[0])
    cv.dot(mx - 1, my, SKIN[0])
    if P["glasses"] and cv.k > 1:
        lens = cv.disc(V(gx + 0.5, gy + 0.5), 2.55)
        cv.paint(lens, (ORANGE, AMBER, AMBER), shadow=0.9, sep=True, sep_color=ORANGE, sep_w=0.75)
        cv.fill(cv.tube([V(gx - 0.9, gy - 0.6), V(gx + 0.4, gy - 1.2)], [0.5, 0.35]), W_WHITE)
        far = cv.ellipse(V(gx + 5.0, gy + 0.5), 1.1, 2.5)
        cv.paint(far, (ORANGE, AMBER, AMBER), shadow=0.6, sep=True, sep_color=ORANGE, sep_w=0.7)
        cv.fill(cv.tube([V(gx - 2.4, gy - 0.4), X(-4.2, -0.2)], [0.4, 0.4]) & ~lens, ORANGE)
        cv.fill(cv.tube([V(gx + 3.0, gy - 0.2), V(gx + 4.0, gy - 0.2)], [0.4, 0.4]), ORANGE)
    elif P["glasses"]:
        ring = [(-1, -2), (0, -2), (1, -2), (-2, -1), (2, -1), (-2, 0), (2, 0), (-2, 1), (2, 1), (-1, 2), (0, 2), (1, 2)]
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                cv.dot(gx + dx, gy + dy, AMBER)
        cv.dot(gx - 1 + P.get("glint", 0), gy - 1, W_WHITE)
        cv.dot(gx + 1, gy + 1, ORANGE)
        for dx, dy in ring:
            cv.dot(gx + dx, gy + dy, ORANGE)
        # the far lens peeks past the nose bridge, the temple runs back to the ear
        for dy in (-1, 0, 1):
            cv.dot(gx + 4, gy + dy, ORANGE)
        cv.dot(gx + 3, gy - 1, ORANGE)
        cv.dot(gx - 3, gy - 1, ORANGE)
        cv.dot(gx - 4, gy - 1, ORANGE)
        cv.dot(gx - 5, gy, ORANGE)
    elif P["eye"] == "closed":
        cv.dot(gx - 1, gy, SKIN[0])
        cv.dot(gx, gy + 1, SKIN[0])
        cv.dot(gx + 1, gy, SKIN[0])
    else:
        cv.dot(gx, gy, INK)
        cv.dot(gx + 1, gy, INK)


def _katana(cv, J, k):
    hand = J["nhand"]
    d = rot(V(1, 0), k["ang"] + J["roll"])
    grip = cv.tube([hand - d * 4.5, hand + d * 3.0], [1.4, 1.4])
    cv.paint(grip, HAIR, shadow=0.6, sep=True)
    cv.paint(cv.tube([hand + d * 3.4 + perp(d) * 2.7, hand + d * 3.4 - perp(d) * 2.7], [0.95, 0.95]), AMBER, shadow=0)
    length = k.get("len", 38.0)
    tip = hand + d * (4.2 + length)
    glow = cv.tube([hand + d * 4.4, tip - d * 2, tip], [1.75, 1.6, 0.6])
    cv.paint(glow, W_MID, shadow=0, sep=True, sep_color=W_DEEP, sep_w=0.9)
    cv.fill(cv.tube([hand + d * 4.6, tip - d * 3], [0.95, 0.8]), W_LIGHT)
    cv.line(hand + d * 6, tip - d * 5, W_WHITE)


def _arc(c, r, a0, a1, n=24):
    return [np.asarray(c, float) + rot(V(r, 0), lerp(a0, a1, k / (n - 1))) for k in range(n)]


def _crescent(cv, c, r, a0, a1, thick, lead=1.0):
    """Blade-shaped arc: thin at the tail (a0), `thick` at the leading end (a1)."""
    n = 28
    outer = _arc(c, r, a0, a1, n)
    inner = []
    for k in range(n):
        u = k / (n - 1)
        w = thick * (0.06 + 0.94 * u ** 1.5) * (1.0 if u < 0.92 else lerp(1.0, 0.35, (u - 0.92) / 0.08) * lead + (1 - lead))
        inner.append(np.asarray(c, float) + rot(V(r - w, 0), lerp(a0, a1, u)))
    return cv.poly(outer + inner[::-1])


def _fx(cv, J, fx):
    kind = fx["kind"]
    if kind == "slash":
        c, r, a0, a1, pw = fx["c"], fx["r"], fx["a0"], fx["a1"], fx["power"]
        body = _crescent(cv, c, r, a0, a1, 15.0 * pw)
        cv.paint(body, W_MID, shadow=0, sep=True, sep_color=W_DEEP, sep_w=1.0)
        edge = cv.grow(body, 1.1) & ~body
        cv.idx[edge & (cv.idx == 0)] = W_DEEP
        cv.fill(_crescent(cv, c, r - 0.6, lerp(a0, a1, 0.18), a1, 9.5 * pw) & body, W_LIGHT)
        cv.fill(_crescent(cv, c, r - 1.0, lerp(a0, a1, 0.45), a1, 4.6 * pw) & body, W_WHITE)
        # spray flung off the tail and the tip
        for k, (da, dr, rad) in enumerate([(-9, -3, 1.5), (-17, -1, 1.1), (-25, -5, 0.8), (5, 2, 1.2), (9, -6, 0.8)]):
            base = a0 if da < 0 else a1
            sign = 1 if a1 < a0 else -1
            p = np.asarray(c, float) + rot(V(r + dr, 0), base - da * sign)
            cv.fill(cv.disc(p, rad * (0.6 + 0.4 * pw)), W_LIGHT if k % 2 else W_MID)
    elif kind == "spark":
        at = np.asarray(fx["at"], float)
        for k in range(fx.get("n", 3)):
            p = at + rot(V(3.5 + 2.0 * k, 0), -30.0 - 70.0 * k)
            cv.px(p[0], p[1], W_WHITE if k % 2 == 0 else W_LIGHT)
            cv.px(p[0] + 1, p[1], W_LIGHT)
        cv.px(at[0], at[1], W_WHITE)
        cv.px(at[0] + 1, at[1] - 1, W_LIGHT)
    elif kind == "glasses":
        x, y = int(round(fx["at"][0])), int(round(fx["at"][1]))
        for dx, dy in [(-1, -2), (0, -2), (1, -2), (-2, -1), (2, -1), (-2, 0), (2, 0), (-1, 1), (0, 1), (1, 1)]:
            cv.px(x + dx, y + dy, ORANGE)
            cv.px(x + dx + 5, y + dy, ORANGE)
        for dx in (-1, 0, 1):
            cv.px(x + dx, y - 1, AMBER)
            cv.px(x + dx, y, AMBER)
            cv.px(x + dx + 5, y - 1, AMBER)
            cv.px(x + dx + 5, y, AMBER)


# --- finishing ------------------------------------------------------------------------

def outline(idx):
    m = idx > 0
    p = np.pad(m, 1)
    ring = (p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:]) & ~m
    out = idx.copy()
    out[ring] = INK
    return out


def despeckle(idx):
    """Drop single texels of a colour with no like neighbour among the 8 around (bright details kept)."""
    keep = {ORANGE, AMBER, W_WHITE, TEAL, INK, 13}
    out = idx.copy()
    p = np.pad(idx, 1)
    same = np.zeros(idx.shape, np.int32)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            if dx or dy:
                same += p[1 + dy:p.shape[0] - 1 + dy, 1 + dx:p.shape[1] - 1 + dx] == idx
    lone = (same == 0) & (idx > 0) & ~np.isin(idx, list(keep))
    ys, xs = np.where(lone)
    for y, x in zip(ys, xs):
        nb = p[y:y + 3, x:x + 3].ravel()
        nb = nb[nb != idx[y, x]]
        nb = nb[nb > 0]
        out[y, x] = np.bincount(nb).argmax() if nb.size else 0
    return out


def to_rgba(idx):
    pal = np.array(PALETTE, np.uint8)
    out = np.zeros(idx.shape + (4,), np.uint8)
    out[..., :3] = pal[idx]
    out[..., 3] = (idx > 0) * 255
    return out


def render(P, S=None, bounds=(-120, -170, 120, 30), k=1):
    cv = Canvas(*bounds, k=k)
    draw_figure(cv, P, S)
    idx = outline(despeckle(cv.reduce()))
    return idx, cv


# --- animation ------------------------------------------------------------------------

def ease(t):
    t = min(1.0, max(0.0, t))
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    if isinstance(a, dict) and isinstance(b, dict):
        return {k: mix(a[k], b[k], t) if k in b else a[k] for k in a}
    if isinstance(a, (bool, str)) or a is None or b is None:
        return a if t < 0.5 else b
    if isinstance(a, list) and (not a or isinstance(a[0], dict)) or isinstance(b, list) and (not b or isinstance(b[0], dict)):
        return a if t < 0.5 else b
    if isinstance(a, (int, float)) and isinstance(b, (int, float)):
        return a + (b - a) * t
    if isinstance(a, (tuple, list, np.ndarray)) and isinstance(b, (tuple, list, np.ndarray)):
        return np.asarray(a, float) + (np.asarray(b, float) - np.asarray(a, float)) * t
    return a if t < 0.5 else b


def pose(**kw):
    P = default_pose()
    for k, v in kw.items():
        if k == "bow" and isinstance(v, dict):
            P["bow"] = {**P["bow"], **v}
        else:
            P[k] = v
    return P


def track(keys, t, loop=False):
    """Blend full poses listed as (time, pose[, easing]) with an eased step between neighbours."""
    if loop:
        keys = keys + [(1.0 + keys[0][0],) + tuple(keys[0][1:])]
    if t <= keys[0][0]:
        return keys[0][1]
    for i in range(len(keys) - 1):
        t0, t1 = keys[i][0], keys[i + 1][0]
        if t <= t1:
            u = (t - t0) / max(1e-9, t1 - t0)
            mode = keys[i + 1][2] if len(keys[i + 1]) > 2 else "io"
            u = {"io": ease(u), "lin": u, "in": u * u, "out": 1 - (1 - u) ** 2}[mode]
            return mix(keys[i][1], keys[i + 1][1], u)
    return keys[-1][1]


def _follow(x, v, target, omega, zeta, dt):
    v = v + (omega * omega * (target - x) - 2 * zeta * omega * v) * dt
    return x + v * dt, v


def _lengths(base, rest):
    pts = [V(0, 0)] + list(rest)
    return [math.hypot(*(pts[i + 1] - pts[i])) for i in range(len(rest))]


PONY_LEN = _lengths(None, PONY_REST)
RIB_LEN = [_lengths(None, t) for t in RIB_REST]
PONY_W = [42.0, 30.0, 22.0, 17.0, 14.0]
RIB_W = [30.0, 20.0, 14.0]


def _chain_targets(base, hrot, rest, lens, wdir, a, ph, breeze, sag):
    out = []
    dist = 0.0
    for k, o in enumerate(rest):
        dist += lens[k]
        still = base + rot(o, hrot)
        bend = norm(wdir + V(-0.5, 0.12) * (1.0 - abs(wdir[0])) * (1.0 - 0.14 * k))
        stream = base + rot(bend, -9.0 + 7.0 * k) * dist * 0.96 + V(0, sag * (k + 1) ** 1.3)
        p = lerp(still, stream, a)
        wave = math.sin(math.tau * (2 * ph - k * 0.21))
        p = p + perp(wdir) * wave * a * (0.5 + 0.55 * k)
        p = p + V(math.sin(math.tau * (ph - k * 0.13)) * breeze * (k + 1) * 0.42,
                  math.cos(math.tau * (ph - k * 0.13)) * breeze * (k + 1) * 0.12)
        out.append(p)
    return out


def _constrain(base, pts, lens):
    prev = base
    out = []
    for p, ln in zip(pts, lens):
        d = p - prev
        n = math.hypot(d[0], d[1])
        p = prev + d / n * ln if n > 1e-6 else prev + V(0, ln)
        out.append(p)
        prev = p
    return out


def _frame_targets(J, v, ph, breeze):
    speed = math.hypot(v[0], v[1])
    wdir = -np.asarray(v, float) / speed if speed > 1 else V(-1, 0)
    a = min(1.0, speed / 620.0)
    base = pony_base(J)
    T = {"base": base}
    T["pony"] = _chain_targets(base, J["hrot"], PONY_REST, PONY_LEN, wdir, a * 0.86, ph, breeze, 0.25)
    T["rib"] = [_chain_targets(base, J["hrot"], RIB_REST[i], RIB_LEN[i], wdir, a * 0.92, ph + 0.31 * i, breeze * 1.5, 0.15)
                for i in range(2)]
    for side in ("n", "f"):
        f = norm(J[side + "wr"] - J[side + "el"])
        m = J[side + "el"] + f * (FORE * 0.50)
        d = lerp(DRAPE_REST, wdir * 10.5 + V(0, 2.0), a * 0.8)
        d = d + perp(wdir) * math.sin(math.tau * (2 * ph + (0.3 if side == "f" else 0))) * a * 1.6
        d = d + V(math.sin(math.tau * (ph + 0.2)) * breeze * 0.9, 0)
        T["d" + side] = m + d
        T["m" + side] = m
        kn, an = J[side + "kn"], J[side + "an"]
        hem = kn + (an - kn) * 0.80
        T["hem_" + side] = hem + wdir * a * 3.2 + perp(wdir) * math.sin(math.tau * (2 * ph + 0.5)) * a * 0.8
        T["h" + side] = hem
    return T


def simulate(Js, dur, loop, vel, breeze=0.0, start=None, cycles=3):
    """Hair, ribbon, sleeves and hems follow the posed skeleton with damped springs."""
    n = len(Js)
    dt = dur / n
    sub = max(4, int(math.ceil(dt * 42.0 / 0.35)))
    h = dt / sub
    T = [_frame_targets(Js[i], vel(i / n if loop else i / max(1, n - 1)), i / n, breeze) for i in range(n)]
    keys = ["pony", "rib0", "rib1", "dn", "df", "hem_n", "hem_f"]

    def flat(t):
        return {"pony": t["pony"], "rib0": t["rib"][0], "rib1": t["rib"][1], "dn": [t["dn"]], "df": [t["df"]],
                "hem_n": [t["hem_n"]], "hem_f": [t["hem_f"]]}

    def omega(k, i):
        if k == "pony":
            return PONY_W[i], 1.0
        if k.startswith("rib"):
            return RIB_W[i], 0.9
        if k.startswith("d"):
            return 15.0, 0.55
        return 20.0, 0.8

    if start is None:
        x = {k: [p.copy() for p in pts] for k, pts in flat(T[0]).items()}
    else:
        x = {k: [p.copy() for p in pts] for k, pts in start.items()}
    vv = {k: [V(0, 0) for _ in pts] for k, pts in x.items()}
    out = [None] * n
    total = n * cycles if loop else n
    for step in range(total):
        i = step % n
        a = flat(T[i])
        b = flat(T[(i + 1) % n]) if (loop or i + 1 < n) else a
        if step >= total - n:
            st = {k: [p.copy() for p in pts] for k, pts in x.items()}
            out[i] = st
        for s in range(sub):
            u = (s + 1) / sub
            tb = lerp(T[i]["base"], T[(i + 1) % n]["base"] if (loop or i + 1 < n) else T[i]["base"], u)
            for k in keys:
                for j in range(len(x[k])):
                    w, z = omega(k, j)
                    x[k][j], vv[k][j] = _follow(x[k][j], vv[k][j], lerp(a[k][j], b[k][j], u), w, z, h)
            x["pony"] = _constrain(tb, x["pony"], PONY_LEN)
            x["rib0"] = _constrain(tb, x["rib0"], RIB_LEN[0])
            x["rib1"] = _constrain(tb, x["rib1"], RIB_LEN[1])
    states = []
    for i in range(n):
        st, t = out[i], T[i]
        base = t["base"]
        lag_n = st["hem_n"][0] - t["hn"]
        lag_f = st["hem_f"][0] - t["hf"]
        states.append({
            "pony": _constrain(base, st["pony"], PONY_LEN),
            "rib": [_constrain(base, st["rib0"], RIB_LEN[0]), _constrain(base, st["rib1"], RIB_LEN[1])],
            "dn": _clamp(st["dn"][0] - t["mn"], 13.0), "df": _clamp(st["df"][0] - t["mf"], 13.0),
            "hem_n": _clamp(lag_n, 5.0), "hem_f": _clamp(lag_f, 5.0),
            "_raw": st,
        })
    return states


def _clamp(v, m):
    n = math.hypot(v[0], v[1])
    return v * (m / n) if n > m else v


# --- clips --------------------------------------------------------------------------------

STAND_Y = -54.4
RUN_SPEED = 558.0     # texels per second at Mizu's run speed (465 u/s)
CLIPS: dict[str, dict] = {}


def build(name, n, dur, fn, loop=False, vel=None, breeze=0.0, start=None, ground=True, anchor="soles",
          bounds=(-120, -170, 120, 30)):
    vel = vel or (lambda t: (0.0, 0.0))
    Ps = [fn(i / n if loop else i / max(1, n - 1)) for i in range(n)]
    Js = [solve(P) for P in Ps]
    Ss = simulate(Js, dur, loop, vel, breeze, start)
    CLIPS[name] = {"poses": Ps, "states": Ss, "dur": dur, "loop": loop, "ground": ground, "anchor": anchor,
                   "bounds": bounds}
    return Ss[-1]["_raw"]


def idle_pose(t):
    b = math.sin(math.tau * t)            # breath
    b2 = math.sin(math.tau * (t - 0.12))
    return pose(px=0.4, py=STAND_Y + 0.55 * b, lean=1.5 + 0.5 * b, twist=0.22,
                nf=V(-8.0, -4), ff=V(9.0, -4), head=-1.0 - 0.6 * b2,
                nh=hilt_at(0.4, STAND_Y + 0.55 * b, 1.5 + 0.5 * b, back=6.5), nel=V(-1, 0.5),
                fa=(24.0 + 1.2 * b2, 44.0 + 2.0 * b2), bow={"ang": 22.0 + 1.0 * b2},
                glint=1 if 0.56 <= t < 0.63 else (2 if 0.63 <= t < 0.69 else 0))


def _run_foot(p):
    """Foot path over one stride relative to the hip line: p = 0 at the strike."""
    s = 0.36
    if p < s:
        u = p / s
        x = lerp(23.0, -27.0, u)
        y = -4.0
        ang = lerp(-14.0, 6.0, min(1.0, u * 3)) if u < 0.75 else lerp(6.0, 46.0, (u - 0.75) / 0.25)
    else:
        q = (p - s) / (1 - s)
        x = lerp(-27.0, 23.0, ease(q)) + 5.0 * math.sin(math.pi * q)
        lift = 21.0 * math.sin(math.pi * min(1.0, q / 0.72) ** 0.8) if q < 0.72 else 0.0
        y = -4.0 - max(lift, 6.0 * math.sin(math.pi * q))
        ang = lerp(46.0, 70.0, q / 0.3) if q < 0.3 else lerp(70.0, -14.0, ease((q - 0.3) / 0.7))
    return V(x, y), ang


def run_pose(t):
    pn, an = _run_foot(t % 1.0)
    pf, af = _run_foot((t + 0.5) % 1.0)
    bob = math.cos(math.tau * 2 * (t - 0.09))
    sw = math.sin(math.tau * (t + 0.08))          # near leg forward -> near arm back
    px, py = 0.0, -46.5 - 2.3 * bob
    return pose(px=px, py=py, lean=21.0 + 1.5 * bob, twist=0.30 * sw, head=-13.0,
                nf=V(px + pn[0], pn[1]), nfa=an, ff=V(px + pf[0] + 2, pf[1]), ffa=af,
                na=(-18.0 - 44.0 * sw, 52.0 - 30.0 * sw),
                fa=(30.0 + 24.0 * sw, 96.0 + 14.0 * sw), bow={"ang": 62.0 + 7.0 * sw}, wide=0.6)


def hilt_at(px, py, lean, saya=0.0, back=7.5):
    pel = V(px, py)
    up, fwd = rot(V(0, -1), lean), rot(V(1, 0), lean)
    sdir = rot(norm(V(-0.90, 0.44)), lean * 0.5 + saya)
    return pel + up * 4.2 + fwd * 6.2 - sdir * back


ELEV = {"_up": -90.0, "_high": -45.0, "": 0.0, "_low": 45.0, "_down": 90.0}


def _aim_base(e):
    """Stance, lean and far shoulder for an aim at elevation e (degrees, negative is up)."""
    k = e / 90.0
    kw = dict(px=-1.0 + 2.0 * max(0.0, k), py=STAND_Y + 1.4 + 2.2 * abs(k) * (k > 0), lean=9.0 * k + 6.0 * max(0.0, k),
              twist=0.85, head=-24.0 * max(0.0, -k) + 20.0 * max(0.0, k) - 2.0,
              nf=V(-11.0 - 2.0 * max(0.0, k), -4), ff=V(10.5 - 5.0 * max(0.0, k), -4), wide=0.8)
    J = solve(pose(**kw))
    return kw, J["sf"]


def aim_pose(e, u, tremble=0.0):
    kw, sf = _aim_base(e)
    d = rot(V(1, 0), e)
    reach = lerp(19.0, 25.6, ease(min(1.0, u / 0.45)))
    draw = ease(max(0.0, (u - 0.15) / 0.85)) + tremble
    hand = sf + d * reach                       # far wrist
    grip = hand + d * 2.6
    nock = grip - d * (6.5 + 27.0 * draw)
    kw["py"] += 0.25 * math.sin(tremble * 60.0)
    wrist = nock - d * 1.6 + perp(d) * 0.4
    elbow = wrist + rot(V(-12.6, -3.0 - 2.0 * (1 - draw)), e if e < 0 else e * 0.3)
    return pose(**kw, head_front=e > 0, fh=hand, fel=V(-0.2, 1.0) if e > -60 else V(-1.0, 0.2), nj=(elbow, wrist),
                bow={"ang": e, "draw": min(1.0, draw), "arrow": u > 0.12, "nock": nock})


def shoot_pose(e, t):
    kw, sf = _aim_base(e)
    d = rot(V(1, 0), e)
    tilt = 13.0 * math.sin(math.pi * min(1.0, t * 1.25)) * (1 - 0.5 * t)
    hand = sf + d * lerp(25.6, 23.0, ease(t))
    grip = hand + d * 2.6
    wob = 2.2 * math.cos(t * math.pi * 5) * (1 - t)
    nock = grip - d * (6.5 - wob)
    back = lerp(33.5, 46.0, 1 - (1 - min(1.0, t * 2.2)) ** 2) - 9.0 * ease(max(0.0, (t - 0.55) / 0.45))
    release = grip - d * back + perp(d) * (-1.5 * math.sin(math.pi * t))
    elbow = release + rot(V(-12.6, -3.0 + 5.0 * ease(t)), e if e < 0 else e * 0.3)
    return pose(**kw, head_front=e > 0, fh=hand, fel=V(-0.2, 1.0) if e > -60 else V(-1.0, 0.2), nj=(elbow, release),
                bow={"ang": e + tilt, "draw": 0.0, "arrow": False, "nock": nock})


def jump_keys():
    push = pose(py=STAND_Y - 1.0, lean=3.0, head=-6.0, nf=V(-3.0, -1.5), nfa=58.0, ff=V(5.0, -0.5), ffa=62.0,
                na=(-16.0, -4.0), fa=(24.0, 50.0), bow={"ang": 24.0})
    rise = pose(py=STAND_Y - 0.5, lean=6.0, head=-10.0, nf=V(8.0, -21.0), nfa=30.0, ff=V(-7.0, -2.5), ffa=64.0,
                na=(-38.0, -8.0), fa=(48.0, 88.0), bow={"ang": 36.0}, wide=0.6)
    return push, rise


def fall_keys():
    top = pose(py=STAND_Y - 0.5, lean=5.0, head=4.0, nf=V(6.0, -15.0), nfa=24.0, ff=V(-7.0, -6.0), ffa=44.0,
               na=(-52.0, -70.0), fa=(58.0, 100.0), bow={"ang": 30.0}, wide=1.4)
    drop = pose(py=STAND_Y - 0.5, lean=8.0, head=9.0, nf=V(4.0, -9.0), nfa=18.0, ff=V(-10.0, -8.0), ffa=38.0,
                na=(-74.0, -128.0), fa=(72.0, 118.0), bow={"ang": 22.0}, wide=2.4)
    return top, drop


def crouch_keys():
    stand = idle_pose(0.0)
    px, py, lean = 0.0, -31.5, 22.0
    low = pose(px=px, py=py, lean=lean, twist=0.15, head=-13.0, nf=V(-13.0, -4.6), nfa=26.0, ff=V(11.0, -4), wide=1.6,
               nh=hilt_at(px, py, lean, back=7.0), nel=V(-1, 0.5), fa=(46.0, 84.0), bow={"ang": 58.0})
    return stand, low


def dash_keys():
    coil = pose(py=-41.0, lean=34.0, head=-22.0, twist=-0.2, nf=V(-14.0, -5.0), nfa=30.0, ff=V(9.0, -8.0), ffa=0.0,
                na=(-20.0, 40.0), fa=(40.0, 96.0), bow={"ang": 70.0}, wide=1.0)
    burst = pose(py=-36.0, lean=63.0, head=-48.0, twist=0.25, nf=V(-34.0, -30.0), nfa=64.0, ff=V(-6.0, -12.0), ffa=30.0,
                 na=(-104.0, -92.0), fa=(84.0, 100.0), bow={"ang": 86.0}, wide=1.6)
    glide = pose(py=-36.0, lean=60.0, head=-46.0, twist=0.2, nf=V(-36.0, -27.0), nfa=66.0, ff=V(-16.0, -11.0), ffa=44.0,
                 na=(-98.0, -84.0), fa=(80.0, 98.0), bow={"ang": 84.0}, wide=1.8)
    out = pose(py=-44.0, lean=30.0, head=-22.0, twist=0.1, nf=V(-15.0, -6.0), nfa=30.0, ff=V(8.0, -5.0), ffa=6.0,
               na=(-40.0, 10.0), fa=(42.0, 92.0), bow={"ang": 66.0}, wide=1.0)
    return coil, burst, glide, out


DASH_ROLL = {"dash": 0.0, "dash_up": -64.0, "dash_diag_up": -30.0, "dash_diag_down": 34.0, "dash_down": 84.0}
DASH_DIR = {"dash": 0.0, "dash_up": -90.0, "dash_diag_up": -45.0, "dash_diag_down": 45.0, "dash_down": 90.0}


def slash(center, r, a0, a1, power=1.0):
    return {"kind": "slash", "c": center, "r": r, "a0": a0, "a1": a1, "power": power}


def melee_pose(t, air=False):
    """Iai draw-cut: rising diagonal from the hip, then back to the sheath."""
    px, py, lean = (1.0, STAND_Y + 2.0, 12.0)
    legs = dict(nf=V(-13.0, -4), nfa=14.0, ff=V(13.0, -4), wide=1.2)
    if air:
        legs = dict(nf=V(7.0, -20.0), nfa=26.0, ff=V(-10.0, -8.0), ffa=52.0, wide=1.4)
        py, lean = STAND_Y - 0.5, 16.0
    sh = solve(pose(px=px, py=py, lean=lean, twist=-0.2, **legs))["sn"]
    hip = hilt_at(px, py, lean, back=9.0)
    # blade angle over the cut (degrees, 0 = forward, negative = up)
    cut = [(0.0, 118.0), (0.14, 96.0), (0.32, 12.0), (0.5, -52.0), (0.68, -78.0), (0.84, -30.0), (1.0, 96.0)]
    ang = cut[-1][1]
    for (t0, a0), (t1, a1) in zip(cut, cut[1:]):
        if t <= t1:
            ang = lerp(a0, a1, (t - t0) / (t1 - t0))
            break
    swing = ease(min(1.0, max(0.0, (t - 0.1) / 0.4)))
    back = ease(max(0.0, (t - 0.72) / 0.28))
    reach = sh + rot(V(22.5, 0), lerp(40.0, -38.0, swing))
    hand = lerp(lerp(hip, reach, swing), hip + V(1.0, -1.5), back)
    tw = lerp(-0.45, 0.75, swing) * (1 - back * 0.7)
    fx = []
    if 0.22 < t < 0.8:
        lead = ang
        tail = lerp(110.0, lead + 18.0, ease(max(0.0, (t - 0.42) / 0.38)))
        power = 1.0 if t < 0.6 else lerp(1.0, 0.35, (t - 0.6) / 0.2)
        fx.append(slash(sh + V(2.0, 1.0), 62.0 if air else 58.0, tail, lead, power))
    return pose(px=px, py=py, lean=lean + 6.0 * swing * (1 - back), twist=tw, head=-6.0 - 6.0 * swing, **legs,
                nh=hand, nel=V(-0.6, 1.0), fa=(-24.0 - 22.0 * swing, 30.0 - 30.0 * swing), bow={"ang": -50.0 - 22.0 * swing},
                katana={"ang": ang, "len": lerp(15.0, 38.0, min(1.0, t / 0.2)) if t < 0.5 else lerp(38.0, 16.0, back)},
                hilt=False, fx=fx)


def ult_keys():
    px, py, lean = -2.0, -36.0, 30.0
    wind = pose(px=px, py=py, lean=lean, twist=-0.5, head=-24.0, nf=V(-17.0, -4.8), nfa=30.0, ff=V(12.0, -4), wide=1.8,
                nh=hilt_at(px, py, lean, back=8.0), nel=V(-1, 0.4), fa=(-30.0, 20.0), bow={"ang": -58.0},
                fx=[{"kind": "spark", "at": hilt_at(px, py, lean, back=0.5), "n": 3}])
    px2, py2, lean2 = 6.0, -34.0, 50.0
    sh = solve(pose(px=px2, py=py2, lean=lean2, twist=0.7))["sn"]
    lunge = pose(px=px2, py=py2, lean=lean2, twist=0.7, head=-40.0, nf=V(-30.0, -5.0), nfa=52.0, ff=V(22.0, -4), wide=2.0,
                 nh=sh + V(24.0, 4.0), nel=V(-0.3, 1.0), fa=(-64.0, -50.0), bow={"ang": -84.0},
                 katana={"ang": 6.0, "len": 40.0}, hilt=False)
    px3, py3, lean3 = 4.0, -44.0, 22.0
    sh3 = solve(pose(px=px3, py=py3, lean=lean3, twist=0.4))["sn"]
    hold = pose(px=px3, py=py3, lean=lean3, twist=0.4, head=-12.0, nf=V(-20.0, -4), nfa=12.0, ff=V(16.0, -4), wide=1.4,
                nh=sh3 + V(20.0, 10.0), nel=V(-0.4, 1.0), fa=(-40.0, -10.0), bow={"ang": -60.0},
                katana={"ang": 28.0, "len": 40.0}, hilt=False)
    return wind, lunge, hold


def death_keys():
    hit = pose(px=-2.0, py=STAND_Y + 1.0, lean=-14.0, head=-18.0, twist=0.3, nf=V(-9.0, -4), ff=V(7.0, -4),
               na=(-40.0, -70.0), fa=(52.0, 20.0), bow={"ang": -20.0})
    kneel = pose(px=-1.0, py=-30.0, lean=4.0, head=22.0, twist=0.2, nf=V(-20.0, -3.0), nfa=62.0, ff=V(-9.0, -3.0), ffa=62.0,
                 nk=V(1, 0.4), fk=V(1, 0.4), na=(4.0, 18.0), fa=(30.0, 30.0), bow={"ang": 20.0}, glasses=False, eye="closed", wide=1.0)
    tip = pose(px=2.0, py=-20.0, lean=30.0, roll=38.0, head=16.0, nf=V(-18.0, 10.0), nfa=70.0, ff=V(-8.0, 12.0), ffa=70.0,
               nk=V(1, 0.4), fk=V(1, 0.4), na=(60.0, 100.0), fa=(70.0, 110.0), bow={"ang": 60.0}, glasses=False, eye="closed", wide=1.0)
    flat = pose(px=2.0, py=-8.5, lean=8.0, roll=80.0, head=8.0, nf=V(-3.0, 38.0), nfa=78.0, ff=V(3.0, 36.0), ffa=74.0,
                nk=V(1, 0.2), fk=V(1, 0.2), na=(150.0, 178.0), fa=(120.0, 150.0), bow={"ang": 12.0}, glasses=False, eye="closed", wide=0.6)
    return hit, kneel, tip, flat


def make_clips(only=None):
    CLIPS.clear()
    want = lambda n: only is None or n in only
    run_vel = lambda t: (RUN_SPEED, 0.0)
    if want("idle"):
        build("idle", 16, 1.6, idle_pose, loop=True, breeze=1.0)
    if want("walk"):
        build("walk", 16, 1.0 / 3.0, run_pose, loop=True, vel=run_vel)
    if want("jump") or want("land"):
        push, rise = jump_keys()
        up_vel = lambda t: (120.0, -900.0)
        end = build("jump", 4, 0.17, lambda t: track([(0, push), (1, rise, "out")], t), vel=up_vel, ground=False, anchor="box",
                    start=None)
        build("jump_loop", 4, 0.34, lambda t: mix(rise, rise, 0), loop=True, vel=up_vel, start=end, ground=False, anchor="box")
    if want("fall") or want("land"):
        top, drop = fall_keys()
        dn_vel = lambda t: (120.0, 880.0)
        end = build("fall", 4, 0.2, lambda t: track([(0, top), (1, drop, "io")], t), vel=lambda t: (120.0, 200.0 + 680.0 * t),
                    ground=False, anchor="box")
        fall_end = build("fall_loop", 4, 0.34, lambda t: drop, loop=True, vel=dn_vel, start=end, ground=False, anchor="box")
        stand = idle_pose(0.0)
        squat = pose(px=0.0, py=-35.0, lean=20.0, head=-4.0, twist=0.1, nf=V(-10.0, -4), nfa=6.0, ff=V(11.0, -4),
                     na=(-28.0, 30.0), nh=None, fa=(50.0, 96.0), bow={"ang": 48.0}, wide=2.0)
        stand_a = {**stand, "nh": None, "na": (2.0, 60.0)}
        build("land", 5, 0.18, lambda t: track([(0, squat), (0.3, {**squat, "py": -38.0}), (1, stand_a, "io")], t),
              start=fall_end)
    if want("crouch"):
        stand, low = crouch_keys()
        end = build("crouch", 3, 0.12, lambda t: track([(0, mix(stand, low, 0.35)), (1, low, "out")], t))
        breathe = lambda t: {**low, "py": low["py"] + 0.5 * math.sin(math.tau * t), "lean": low["lean"] + 0.6 * math.sin(math.tau * t)}
        build("crouch_loop", 4, 0.8, breathe, loop=True, breeze=0.6, start=end)

        def sneak(t):
            sw = math.sin(math.tau * t)
            lift = lambda ph: max(0.0, math.sin(math.tau * ph)) * 3.5
            return {**low, "py": low["py"] - 0.7 * math.cos(math.tau * 2 * t), "nf": V(-12.0 + 9.0 * sw, -4.6 - lift(t + 0.25)),
                    "ff": V(9.0 - 9.0 * sw, -4.0 - lift(t + 0.75)), "nfa": 18.0 + 10.0 * sw,
                    "nh": hilt_at(0.0, low["py"] - 0.7 * math.cos(math.tau * 2 * t), low["lean"], back=7.0)}
        build("crouch_walk", 8, 0.45, sneak, loop=True, vel=lambda t: (200.0, 0.0))
    if want("wall"):
        def cling(t):
            b = math.sin(math.tau * t)
            return pose(px=-7.0, py=-41.0 + 0.6 * b, lean=-7.0, head=13.0, twist=0.35, nf=V(-16.5, -17.0 + 0.5 * b), nfa=-52.0,
                        ff=V(-2.0, -5.0), ffa=34.0, nh=V(-17.5, -84.0 + 0.6 * b), nel=V(-0.2, 1.0),
                        fa=(34.0, 66.0 + 2 * b), bow={"ang": 36.0 + b}, wide=1.2)
        build("wall", 4, 0.5, cling, loop=True, vel=lambda t: (0.0, 260.0), ground=False, anchor="box")
    for suffix, e in ELEV.items():
        if want("aim" + suffix):
            end = build("aim" + suffix, 6, 0.27, lambda t, e=e: aim_pose(e, t), bounds=(-90, -180, 110, 40))
            build("aim" + suffix + "_loop", 4, 0.5, lambda t, e=e: aim_pose(e, 1.0, 0.012 * math.sin(math.tau * t)), loop=True,
                  breeze=0.5, start=end, bounds=(-90, -180, 110, 40))
        if want("shoot" + suffix):
            build("shoot" + suffix, 6, 0.15, lambda t, e=e: shoot_pose(e, t), bounds=(-90, -180, 110, 40))
    coil, burst, glide, out = dash_keys()
    for name, roll in DASH_ROLL.items():
        if want(name):
            d = rot(V(1, 0), DASH_DIR[name])
            keys = [(0, coil), (0.16, burst, "out"), (0.62, glide, "lin"), (1, out, "io")]

            def dash(t, keys=keys, roll=roll):
                P = dict(track(keys, t))
                w = ease(min(1.0, t / 0.16)) * (1 - ease(max(0.0, (t - 0.7) / 0.3)))
                P["roll"] = roll * w
                return P
            build(name, 8, 1.0 / 3.0, dash, vel=lambda t, d=d: tuple(d * 1250.0 * (1.0 - 0.55 * t)), anchor="box",
                  bounds=(-110, -150, 110, 90))
    if want("melee"):
        build("melee", 6, 0.158, lambda t: melee_pose(t), bounds=(-100, -170, 140, 40))
    if want("air_melee"):
        build("air_melee", 6, 0.158, lambda t: melee_pose(t, True), ground=False, anchor="box", bounds=(-100, -170, 140, 60))
    if want("ult"):
        wind, lunge, hold = ult_keys()
        idle0 = idle_pose(0.0)
        build("ult_wind", 3, 0.05, lambda t: track([(0, mix(idle0, wind, 0.6)), (1, wind, "out")], t))
        build("ult", 5, 0.117, lambda t: track([(0, mix(wind, lunge, 0.55)), (0.4, lunge, "out"),
                                               (1, {**lunge, "px": 8.0, "lean": 47.0})], t), vel=lambda t: (1500.0, 0.0),
              bounds=(-110, -160, 150, 40))
        build("ult_end", 3, 0.083, lambda t: track([(0, mix(lunge, hold, 0.5)), (1, hold, "out")], t), vel=lambda t: (300.0, 0.0),
              bounds=(-110, -160, 150, 40))
    if want("death"):
        hit, kneel, tip, flat = death_keys()
        gl = lambda t: {"kind": "glasses", "at": V(lerp(8.0, 46.0, min(1.0, t * 1.3)),
                                                   -84.0 * (1 - min(1.0, t * 1.5)) ** 2 - 2.0 - 10.0 * abs(math.sin(math.pi * min(1.0, t * 1.5) * 2)) * (1 - min(1.0, t * 1.5)))}

        def die(t):
            P = dict(track([(0, hit), (0.2, {**hit, "lean": -20.0, "glasses": False, "eye": "closed"}, "out"), (0.52, kneel, "io"),
                            (0.78, tip, "in"), (1, flat, "out")], t))
            P["fx"] = [gl(max(0.0, (t - 0.12) / 0.88))] if t > 0.12 else []
            return P
        build("death", 8, 0.73, die, bounds=(-110, -150, 120, 30))


# --- frames, pivots, packing ------------------------------------------------------------

def bake_clip(c):
    frames = []
    for P, S in zip(c["poses"], c["states"]):
        idx, cv = render(P, S, c["bounds"])
        ys, xs = np.where(idx > 0)
        x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
        root_x = -cv.x0
        if c["anchor"] == "soles":
            y1 = max(y1, 2 - cv.y0)               # the frame ends on the outline row under the soles
        pivot_y = y1 - 1
        frames.append({"img": idx[y0:y1, x0:x1], "px": root_x - x0, "py": pivot_y - y0})
    return frames


def strip(frames, scale=3, bg=(58, 70, 86, 255), gap=4):
    top = max(f["py"] for f in frames) + 2
    bot = max(f["img"].shape[0] - f["py"] for f in frames) + 2
    left = max(f["px"] for f in frames) + 2
    right = max(f["img"].shape[1] - f["px"] for f in frames) + 2
    cw = left + right + gap
    out = Image.new("RGBA", (cw * len(frames), top + bot), bg)
    for i, f in enumerate(frames):
        im = Image.fromarray(to_rgba(f["img"]), "RGBA")
        out.alpha_composite(im, (i * cw + left - f["px"], top - f["py"]))
        for dx in range(-3, 4):
            out.putpixel((i * cw + left + dx, top + 1), (255, 80, 80, 255))
    return out.resize((out.width * scale, out.height * scale), Image.NEAREST)


def gif(frames, path, dur, scale=4, bg=(58, 70, 86, 255)):
    top = max(f["py"] for f in frames) + 3
    bot = max(f["img"].shape[0] - f["py"] for f in frames) + 3
    left = max(f["px"] for f in frames) + 3
    right = max(f["img"].shape[1] - f["px"] for f in frames) + 3
    ims = []
    for f in frames:
        out = Image.new("RGBA", (left + right, top + bot), bg)
        out.alpha_composite(Image.fromarray(to_rgba(f["img"]), "RGBA"), (left - f["px"], top - f["py"]))
        ims.append(out.resize((out.width * scale, out.height * scale), Image.NEAREST).convert("P", palette=Image.ADAPTIVE, colors=64))
    ims[0].save(path, save_all=True, append_images=ims[1:], duration=max(20, int(1000 * dur / len(frames))), loop=0, disposal=2)


def centroid_jump(frames):
    """The anti-teleport measure of game/tests: largest move of the silhouette centre, in arena units."""
    pts = []
    for f in frames:
        ys, xs = np.where(f["img"][::2, ::2] > 0)
        pts.append(V((xs.mean() * 2 - f["px"]) / DENSITY, (ys.mean() * 2 - f["py"]) / DENSITY))
    return max(math.hypot(*(pts[i] - pts[(i + 1) % len(pts)])) for i in range(len(pts)))


# name -> (parts in playing order, timing for game/dev/mizu_claude/skin.gd)
FINAL = {
    "idle": (["idle"], {"fps": 10.0}),
    "walk": (["walk"], {"cycles": 3.0}),
    "jump": (["jump", "jump_loop"], {"intro": 4, "fps": 24.0, "loop_fps": 12.0}),
    "fall": (["fall", "fall_loop"], {"intro": 4, "fps": 20.0, "loop_fps": 12.0}),
    "land": (["land"], {"fps": 28.0}),
    "crouch": (["crouch", "crouch_loop"], {"intro": 3, "fps": 25.0, "loop_fps": 5.0}),
    "crouch_walk": (["crouch_walk"], {"cycles": 2.2}),
    "wall": (["wall"], {"fps": 8.0}),
    "melee": (["melee"], {}),
    "air_melee": (["air_melee"], {}),
    "ult": (["ult_wind", "ult", "ult_end"], {"wind": 3, "lunge": 5}),
    "death": (["death"], {}),
}
for _suffix in ELEV:
    FINAL["aim" + _suffix] = (["aim" + _suffix, "aim" + _suffix + "_loop"], {"intro": 6, "fps": 22.0, "loop_fps": 8.0})
    FINAL["shoot" + _suffix] = (["shoot" + _suffix], {})
for _name in DASH_ROLL:
    FINAL[_name] = ([_name], {})
ORDER = ["idle", "walk", "jump", "fall", "land", "crouch", "crouch_walk", "wall",
         "aim", "aim_high", "aim_up", "aim_low", "aim_down", "shoot", "shoot_high", "shoot_up", "shoot_low", "shoot_down",
         "dash", "dash_up", "dash_diag_up", "dash_diag_down", "dash_down", "melee", "air_melee", "ult", "death"]


def bake_all():
    make_clips()
    out = {}
    for name in ORDER:
        frames = []
        for part in FINAL[name][0]:
            frames += bake_clip(CLIPS[part])
        out[name] = frames
    return out


def pack(clips):
    x = y = PAD
    row_h = 0
    rects, placed = {}, []
    for name in ORDER:
        for f in clips[name]:
            h, w = f["img"].shape
            if x + w + PAD > SHEET_W:
                x, y = PAD, y + row_h + PAD
                row_h = 0
            placed.append((f["img"], x, y))
            rects.setdefault(name, []).append([x, y, w, h, f["px"], f["py"]])
            x += w + PAD
            row_h = max(row_h, h)
    height = y + row_h + PAD
    sheet = np.zeros((height * 2, SHEET_W, 4), np.uint8)
    for img, x0, y0 in placed:
        h, w = img.shape
        sheet[y0:y0 + h, x0:x0 + w] = to_rgba(img)
        m = img > 0
        q = np.pad(m, 1)
        inner = q[:-2, 1:-1] & q[2:, 1:-1] & q[1:-1, :-2] & q[1:-1, 2:]
        rim = sheet[height + y0:height + y0 + h, x0:x0 + w]
        rim[m & ~inner] = (255, 255, 255, 255)
    return sheet, rects


def write_atlas(rects, path, face):
    lines = [
        "extends RefCounted",
        "",
        "## Baked by tools/mizu_claude_cast.py (Mizu · Claude) in HD 2x pixel art.",
        "## Frame format: [x, y, width, height, pivot_x, pivot_y]; the pivot is under the soles,",
        "## at the centre of the body. The colours fill the top half of cast.png and a 1 px rim",
        "## mask the bottom half. TIMING is read by skin.gd: frames per second, strides per",
        "## second at Mizu's run speed, and how many frames lead into a held loop.",
        "const DENSITY := 2.0",
        "const STAND_HEIGHT := %d" % STAND_H,
        "## Square crop of the face in ui/mizu.png for the small HUD and score icons.",
        "const FACE := Rect2(%d, %d, %d, %d)" % face,
        "const TIMING := {",
    ]
    for name in ORDER:
        meta = FINAL[name][1]
        if meta:
            body = ", ".join('"%s": %s' % (k, (("%d" % v) if isinstance(v, int) else ("%.1f" % v))) for k, v in meta.items())
            lines.append('\t"%s": {%s},' % (name, body))
    lines += ["}", "const CLIPS := {"]
    for name in ORDER:
        frames = ", ".join("[" + ", ".join(str(int(v)) for v in r) + "]" for r in rects[name])
        lines.append(f'\t"{name}": [{frames}],')
    lines.append("}")
    path.write_text("\n".join(lines) + "\n")


# --- selection card --------------------------------------------------------------------

CARD = (384, 225)
CARD_BOUNDS = (-44, -113, 84, -38)     # figure units shown on the card, 3 texels each


def card_pose():
    P = aim_pose(0.0, 1.0)
    Ps = [aim_pose(0.0, min(1.0, 0.5 + i / 10)) for i in range(6)]
    Ss = simulate([solve(q) for q in Ps], 0.6, False, lambda t: (330.0, -40.0))
    return P, Ss[-1]


def card_background():
    w, h = CARD
    sky = [(9, 14, 34), (12, 22, 52), (16, 34, 76), (22, 52, 104), (30, 76, 132), (44, 104, 156)]
    img = np.zeros((h, w, 3), np.uint8)
    yy, xx = np.mgrid[0:h, 0:w]
    # banded dusk sky with a checker dither between bands
    pos = yy / (h - 1) * (len(sky) - 1) * 0.92
    band = np.floor(pos).astype(int)
    frac = pos - band
    step = ((frac > 0.72) & ((xx + yy) % 2 == 0)) | (frac > 0.9)
    band = np.clip(band + step, 0, len(sky) - 1)
    img[:] = np.array(sky, np.uint8)[band]
    # moon behind the archer
    cx, cy, r = 250, 78, 58
    d2 = (xx - cx) ** 2 + (yy - cy) ** 2
    img[d2 < r * r] = (214, 236, 250)
    img[(d2 < r * r) & ((xx - cx + 14) ** 2 + (yy - cy + 10) ** 2 > (r * 0.93) ** 2)] = (150, 196, 232)
    img[(d2 >= r * r) & (d2 < (r + 3) ** 2) & ((xx + yy) % 2 == 0)] = (60, 124, 176)
    for sx, sy in [(22, 18), (58, 46), (96, 14), (130, 60), (342, 22), (366, 70), (318, 120), (40, 96), (74, 132), (352, 150)]:
        img[sy, sx] = (214, 236, 250)
        if (sx + sy) % 3 == 0:
            img[sy - 1, sx] = img[sy + 1, sx] = img[sy, sx - 1] = img[sy, sx + 1] = (96, 150, 200)
    # seigaiha waves along the bottom: overlapping arcs, three rows
    for row, (base, tone, edge) in enumerate([(178, (20, 58, 120), (54, 169, 242)), (196, (16, 44, 100), (44, 132, 214)),
                                              (214, (12, 30, 78), (30, 100, 200))]):
        rr = 26
        for i in range(-1, w // rr + 2):
            ox = i * rr + (rr // 2 if row % 2 else 0)
            d = (xx - ox) ** 2 + (yy - (base + rr)) ** 2
            disc = (d < rr * rr) & (yy >= base)
            img[disc] = tone
            for k, col in ((0, edge), (7, tone), (9, edge), (16, tone), (18, edge)):
                ring = (d < (rr - k) ** 2) & (d >= (rr - k - 2) ** 2) & (yy >= base)
                if col is edge:
                    img[ring] = col
    return img


def card():
    P, S = card_pose()
    idx, cv = render(P, S, CARD_BOUNDS, k=3)
    rgba = to_rgba(idx)
    bg = card_background()
    m = rgba[..., 3] > 0
    bg[m] = rgba[..., :3][m]
    J = solve(P)
    hc = (J["hc"] - V(CARD_BOUNDS[0], CARD_BOUNDS[1])) * 3
    side = 112
    fx = int(min(max(0, hc[0] + 6 - side / 2), CARD[0] - side))
    fy = int(min(max(0, hc[1] - 2 - side / 2), CARD[1] - side))
    return Image.fromarray(bg, "RGB").convert("RGBA"), (fx, fy, side, side)


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--sheet", type=Path, help="also write review strips and GIFs to this folder")
    ap.add_argument("--no-write", action="store_true", help="skip writing game/dev/mizu_claude")
    args = ap.parse_args()
    clips = bake_all()
    total = 0
    for name in ORDER:
        fr = clips[name]
        total += len(fr)
        hs = [f["img"].shape[0] for f in fr]
        note = "  centre moves %.2fu" % centroid_jump(fr) if name in ("idle", "walk", "crouch_walk") else ""
        print(f"{name:15s} {len(fr):2d} frames  h {min(hs)}-{max(hs)}{note}")
    sheet, rects = pack(clips)
    used = sorted({int(v) for fr in clips.values() for f in fr for v in np.unique(f["img"])} - {0})
    print(f"atlas {sheet.shape[1]}x{sheet.shape[0]} · {total} frames · {len(used)} colours")
    if not args.no_write:
        (OUT / "ui").mkdir(parents=True, exist_ok=True)
        Image.fromarray(sheet, "RGBA").save(OUT / "cast.png", optimize=True)
        art, face = card()
        art.save(OUT / "ui" / "mizu.png", optimize=True)
        write_atlas(rects, OUT / "atlas.gd", face)
    if args.sheet:
        args.sheet.mkdir(parents=True, exist_ok=True)
        card()[0].save(args.sheet / "card.png")
        for name in ORDER:
            strip(clips[name], 3).convert("RGB").save(args.sheet / f"{name}.png")
            durs = sum(CLIPS[part]["dur"] for part in FINAL[name][0])
            gif(clips[name], args.sheet / f"{name}.gif", durs)


if __name__ == "__main__":
    main()
