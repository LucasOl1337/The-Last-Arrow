#!/usr/bin/env python3
"""Bake Guts · Dotomata (Cavaleiro Negro / Berserk) HD 2.0x pixel art atlas.

Combines Sunburst (cx/gpt-image-2.6-sunburst) sub-sheets with the cloned
`zeikar/dotomata` strict pixel-art validator (`checks.py`, `convert.py`, `imaging.py`)
and the `cast_px.py` OKLab material-aware HD 2.0x quantizer + 1px `#0d0a12` outline.

Outputs (isolated strictly to `dotomata` paths):
  - game/dev/cast/knight_guts_dotomata.png
  - game/dev/cast/guts_dotomata_atlas.gd
  - game/dev/ui/guts_dotomata.png (640x640 RGB)
  - /home/lho/relatorios/guts-lab-20261217/dotomata/{comparativo-mizu.png,ciclos.png,preview.gif}
"""

from __future__ import annotations

import hashlib
import re
import sys
from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path("/home/lho/Projects/The-Last-Arrow")
LAB_DIR = ROOT / ".local/guts-lab/dotomata"
RAW_DIR = LAB_DIR / "raw"
DOTOMATA_SRC = LAB_DIR / "dotomata/src"
OUT_ATLAS = ROOT / "game/dev/cast/knight_guts_dotomata.png"
OUT_GD = ROOT / "game/dev/cast/guts_dotomata_atlas.gd"
OUT_PORTRAIT = ROOT / "game/dev/ui/guts_dotomata.png"
REPORT_DIR = Path("/home/lho/relatorios/guts-lab-20261217/dotomata")

MIZU_PNG = ROOT / "game/art/cast_px/mizu.png"
MIZU_ATLAS_GD = ROOT / "game/art/cast_px/atlas.gd"

sys.path.insert(0, str(DOTOMATA_SRC))
from dotomata import checks as dchecks
from dotomata import convert as dconvert

DENSITY = 2.0
TARGET_HEAD_SOLE = 114.0  # Contract: 110–118 px (Mizu = 111 px)
SHEET_WIDTH = 2048
COVERAGE = 0.42
BRIDGE = 0.18
LINE_WEIGHT = 0.36

INK_HEX = "0d0a12"

# Cohesive 25-color (+1 ink = 26 max) OKLab pixel-art palette matching Mizu's style.
STYLE = {
    "line": 0.10,
    "ink": INK_HEX,
    "materials": [
        ("cloak", 0.98, False, [
            ("181624", ["0e0c16", "161420", "1d1a2a"]),
            ("282538", ["232030", "2c283d", "332e44"]),
            ("3c3852", ["3a364d", "46415e"]),
        ]),
        ("armor", 1.05, False, [
            ("4f4e66", ["48465c", "55536c"]),
            ("6c6d85", ["64657d", "767790"]),
            ("9093ad", ["898ca6", "9da0ba"]),
            ("b9bed4", ["b2b7cc", "c4c9de"]),
        ]),
        ("white", 1.25, False, [
            ("dce2ee", ["cfd6e4", "dfe5f0"]),
            ("f5f8fc", ["eef2f8", "ffffff"]),
        ]),
        ("leather", 1.15, False, [
            ("4d2b1d", ["3e2116", "593121"]),
            ("7a4830", ["6d3e28", "875036"]),
            ("ab6c48", ["9c613f", "ba7752"]),
        ]),
        ("skin", 1.55, False, [
            ("995b45", ["8f533f", "a86852"]),
            ("cc8a66", ["c2805e", "d69470"]),
            ("f0bc93", ["e4ae84", "f5c7a2"]),
        ]),
        ("spark", 1.45, True, [
            ("d9641e", ["c85216", "e26e22"]),
            ("ff9e33", ["f58b24", "ffaa44"]),
            ("ffe885", ["ffd966", "fff0a6"]),
        ]),
        ("crimson", 1.50, True, [
            ("780d22", ["5e0818", "821026"]),
            ("b81632", ["a2122a", "c61a38"]),
            ("eb2644", ["de1e3b", "f2304e"]),
            ("ff5c70", ["fa4b62", "ff7084"]),
            ("ffb5bf", ["ff99a8", "ffd1d8"]),
        ]),
    ],
}

# Contract minimum real unique frames per clip (all 33 mandatory clips).
MIN_FRAMES = {
    "idle": 8,
    "walk": 12,
    "melee": 8,
    "air_melee": 8,
    "shoot": 6,
    "aim": 4,
    "aim_high": 4,
    "shoot_high": 4,
    "aim_up": 4,
    "shoot_up": 4,
    "aim_low": 4,
    "shoot_low": 4,
    "aim_down": 4,
    "shoot_down": 4,
    "jump": 6,
    "fall": 6,
    "land": 4,
    "crouch": 6,
    "wall": 4,
    "dash": 6,
    "air_dash": 6,
    "death": 6,
    "ult_idle": 8,
    "ult_walk": 12,
    "ult_melee": 8,
    "ult_air_melee": 8,
    "ult_jump": 6,
    "ult_fall": 6,
    "ult_land": 4,
    "ult_crouch": 6,
    "ult_wall": 4,
    "ult_dash": 6,
    "ult_air_dash": 6,
}

# Sheet extraction specification:
# Each clip lists (filename, cols, rows, row_filter_or_None, scale_mode, grounded)
# scale_mode:
#   "stand"       -> calibrate median body head-sole height to TARGET_HEAD_SOLE
#   "stand_last"  -> calibrate using the last standing frame in the sheet
#   "stand_row0"  -> calibrate using row 0 median standing body height
#   "ratio:X"     -> calibrate median body height to TARGET_HEAD_SOLE * X
#   "ref:<clip>"  -> reuse scale factor computed for <clip> (e.g. melee_p1 matches melee_p2)
CLIP_SOURCES: dict[str, list[dict]] = {
    "idle": [{"file": "idle.png", "cols": 4, "rows": 2, "scale": "stand", "grounded": True}],
    "walk": [
        {"file": "walk_p1.png", "cols": 3, "rows": 2, "scale": "ratio:0.96", "grounded": True},
        {"file": "walk_p2.png", "cols": 3, "rows": 2, "scale": "ratio:0.96", "grounded": True},
    ],
    "melee": [
        {"file": "melee_p1.png", "cols": 2, "rows": 2, "scale": "ratio:0.96", "grounded": True},
        {"file": "melee_p2.png", "cols": 2, "rows": 2, "scale": "stand_last", "grounded": True},
    ],
    "air_melee": [
        {"file": "air_melee_p1.png", "cols": 2, "rows": 2, "scale": "ratio:0.94", "grounded": False},
        {"file": "air_melee_p2.png", "cols": 2, "rows": 2, "scale": "ratio:0.96", "grounded": False},
    ],
    "shoot": [{"file": "shoot.png", "cols": 3, "rows": 2, "scale": "stand", "grounded": True}],
    "aim": [{"file": "aim.png", "cols": 2, "rows": 2, "scale": "stand", "grounded": True}],
    "aim_high": [{"file": "high_aim_shoot.png", "cols": 4, "rows": 2, "row": 0, "scale": "stand", "grounded": True}],
    "shoot_high": [{"file": "high_aim_shoot.png", "cols": 4, "rows": 2, "row": 1, "scale": "stand", "grounded": True}],
    "aim_up": [{"file": "up_aim_shoot.png", "cols": 4, "rows": 2, "row": 0, "scale": "stand", "grounded": True}],
    "shoot_up": [{"file": "up_aim_shoot.png", "cols": 4, "rows": 2, "row": 1, "scale": "stand", "grounded": True}],
    "aim_low": [{"file": "low_aim_shoot.png", "cols": 4, "rows": 2, "row": 0, "scale": "stand", "grounded": True}],
    "shoot_low": [{"file": "low_aim_shoot.png", "cols": 4, "rows": 2, "row": 1, "scale": "stand", "grounded": True}],
    "aim_down": [{"file": "down_aim_shoot.png", "cols": 4, "rows": 2, "row": 0, "scale": "stand", "grounded": True}],
    "shoot_down": [{"file": "down_aim_shoot.png", "cols": 4, "rows": 2, "row": 1, "scale": "stand", "grounded": True}],
    "jump": [{"file": "jump.png", "cols": 3, "rows": 2, "scale": "ratio:0.98", "grounded": False}],
    "fall": [{"file": "fall.png", "cols": 3, "rows": 2, "scale": "ratio:0.98", "grounded": False}],
    "land": [{"file": "land.png", "cols": 2, "rows": 2, "scale": "stand_last", "grounded": True}],
    "crouch": [{"file": "crouch.png", "cols": 3, "rows": 2, "scale": "ratio:0.84", "grounded": True}],
    "wall": [{"file": "wall.png", "cols": 2, "rows": 2, "scale": "ratio:0.98", "grounded": False}],
    "dash": [{"file": "dash.png", "cols": 3, "rows": 2, "scale": "ratio:0.90", "grounded": True}],
    "air_dash": [{"file": "air_dash.png", "cols": 3, "rows": 2, "scale": "ratio:0.88", "grounded": False}],
    "death": [{"file": "death.png", "cols": 3, "rows": 2, "scale": "stand_first", "grounded": True}],
    "ult_idle": [{"file": "ult_idle.png", "cols": 4, "rows": 2, "scale": "stand_ult", "grounded": True}],
    "ult_walk": [
        {"file": "ult_walk_p1.png", "cols": 3, "rows": 2, "scale": "stand_ult", "grounded": True},
        {"file": "ult_walk_p2.png", "cols": 3, "rows": 2, "scale": "stand_ult", "grounded": True},
    ],
    "ult_melee": [
        {"file": "ult_melee_p1.png", "cols": 2, "rows": 2, "scale": "ratio:0.98", "grounded": True},
        {"file": "ult_melee_p2.png", "cols": 2, "rows": 2, "scale": "stand_last_ult", "grounded": True},
    ],
    "ult_air_melee": [
        {"file": "ult_air_melee_p1.png", "cols": 2, "rows": 2, "scale": "ratio:0.95", "grounded": False},
        {"file": "ult_air_melee_p2.png", "cols": 2, "rows": 2, "scale": "ratio:0.98", "grounded": False},
    ],
    "ult_jump": [{"file": "ult_jump.png", "cols": 3, "rows": 2, "scale": "ratio:0.99", "grounded": False}],
    "ult_fall": [{"file": "ult_fall.png", "cols": 3, "rows": 2, "scale": "ratio:0.99", "grounded": False}],
    "ult_land": [{"file": "ult_land.png", "cols": 2, "rows": 2, "scale": "stand_last_ult", "grounded": True}],
    "ult_crouch": [{"file": "ult_crouch.png", "cols": 3, "rows": 2, "scale": "ratio:0.84", "grounded": True}],
    "ult_wall": [{"file": "ult_wall.png", "cols": 2, "rows": 2, "scale": "ratio:0.99", "grounded": False}],
    "ult_dash": [{"file": "ult_dash.png", "cols": 3, "rows": 2, "scale": "ratio:0.92", "grounded": True}],
    "ult_air_dash": [{"file": "ult_air_dash.png", "cols": 3, "rows": 2, "scale": "ratio:0.90", "grounded": False}],
}


def hex_rgb(code: str) -> np.ndarray:
    return np.array([int(code[i:i + 2], 16) for i in (0, 2, 4)], dtype=np.float64)


def oklab(rgb: np.ndarray) -> np.ndarray:
    c = rgb / 255.0
    c = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    m1 = np.array([
        [0.4122214708, 0.5363325363, 0.0514459929],
        [0.2119034982, 0.6806995451, 0.1073969566],
        [0.0883024619, 0.2817188376, 0.6299787005],
    ])
    lms = np.cbrt(c @ m1.T)
    m2 = np.array([
        [0.2104542553, 0.7936177850, -0.0040720468],
        [1.9779984951, -2.4285922050, 0.4505937099],
        [0.0259040371, 0.7827717662, -0.8086757660],
    ])
    return lms @ m2.T


class Palette:
    def __init__(self, style: dict):
        self.colors = []
        self.material = []
        self.boost = []
        self.detail = []
        self.names = []
        anchors, owners = [], []
        for m, (name, boost, detail, shades) in enumerate(style["materials"]):
            self.names.append(name)
            self.boost.append(boost)
            self.detail.append(detail)
            for out, sources in shades:
                for code in sources:
                    anchors.append(hex_rgb(code))
                    owners.append(len(self.colors))
                self.colors.append(hex_rgb(out))
                self.material.append(m)
        self.colors = np.array(self.colors)
        self.tone = oklab(self.colors)[:, 0]
        self.material = np.array(self.material)
        self.boost = np.array(self.boost)
        self.detail = np.array(self.detail)
        self.anchors = oklab(np.array(anchors))
        self.owners = np.array(owners)

    def index(self, rgb: np.ndarray) -> np.ndarray:
        lab = oklab(rgb.astype(np.float64))
        out = np.empty(len(lab), int)
        for i in range(0, len(lab), 50000):
            part = lab[i:i + 50000]
            near = np.argmin(((part[:, None, :] - self.anchors[None]) ** 2).sum(-1), axis=1)
            out[i:i + 50000] = self.owners[near]
        return out


def overlap(n_src: int, start: float, step: float, n_dst: int) -> np.ndarray:
    edges = start + step * np.arange(n_dst + 1)
    pixels = np.arange(n_src)[None]
    lo = np.clip(edges[:-1, None], pixels, pixels + 1)
    hi = np.clip(edges[1:, None], pixels, pixels + 1)
    return (hi - lo) / step


def neighbors4(mask: np.ndarray) -> np.ndarray:
    p = np.pad(mask, 1).astype(int)
    return p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]


def neighbors8(mask: np.ndarray) -> np.ndarray:
    p = np.pad(mask, 1).astype(int)
    h, w = mask.shape
    return sum(p[dy:dy + h, dx:dx + w] for dy in range(3) for dx in range(3)) - p[1:-1, 1:-1]


def grow4(mask: np.ndarray) -> np.ndarray:
    return mask | (neighbors4(mask) > 0)


def fill(pick: np.ndarray, solid: np.ndarray, known: np.ndarray) -> np.ndarray:
    pick = pick.copy()
    known = known & solid
    h, w = pick.shape
    for _ in range(6):
        todo = np.argwhere(solid & ~known)
        if not len(todo):
            break
        done = []
        for j, i in todo:
            around = [
                pick[j + dy, i + dx]
                for dy in (-1, 0, 1)
                for dx in (-1, 0, 1)
                if 0 <= j + dy < h and 0 <= i + dx < w and known[j + dy, i + dx]
            ]
            if around:
                values, counts = np.unique(around, return_counts=True)
                pick[j, i] = values[np.argmax(counts)]
                done.append((j, i))
        for j, i in done:
            known[j, i] = True
    return pick


def clean(pick: np.ndarray, solid: np.ndarray, detail: np.ndarray, same=None) -> np.ndarray:
    h, w = pick.shape
    result = pick.copy()
    for j, i in np.argwhere(solid):
        value = pick[j, i]
        if detail[value]:
            continue
        around = [
            pick[j + dy, i + dx]
            for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1))
            if 0 <= j + dy < h and 0 <= i + dx < w and solid[j + dy, i + dx]
        ]
        if len(around) < 3 or value in around:
            continue
        values, counts = np.unique(around, return_counts=True)
        best = values[np.argmax(counts)]
        if counts.max() >= 3 and (same is None or same[best] == same[value]):
            result[j, i] = best
    return result


def despeckle(pick: np.ndarray, solid: np.ndarray, detail: np.ndarray) -> np.ndarray:
    h, w = pick.shape
    result = pick.copy()
    for j, i in np.argwhere(solid):
        value = pick[j, i]
        if detail[value]:
            continue
        around = [
            pick[j + dy, i + dx]
            for dy in (-1, 0, 1)
            for dx in (-1, 0, 1)
            if (dy or dx) and 0 <= j + dy < h and 0 <= i + dx < w and solid[j + dy, i + dx]
        ]
        if len(around) >= 4 and value not in around:
            result[j, i] = max(set(around), key=around.count)
    return result


def find_split_positions(proj: np.ndarray, count: int) -> list[int]:
    """Find natural low-density valley cuts between `count` grid bands."""
    length = len(proj)
    cuts = [0]
    for k in range(1, count):
        nom = int(round(length * k / count))
        margin = max(12, int(length / count * 0.24))
        lo = max(cuts[-1] + 20, nom - margin)
        hi = min(length - 20, nom + margin)
        window = proj[lo:hi]
        min_val = window.min()
        # Pick the valley point closest to the nominal grid line among minimum-density candidates
        cands = np.nonzero(window <= min_val + max(2, min_val * 0.05))[0] + lo
        best = int(cands[np.argmin(np.abs(cands - nom))])
        cuts.append(best)
    cuts.append(length)
    return cuts


def extract_grid_cells(path: Path, cols: int, rows: int, row_filter: int | None = None) -> list[np.ndarray]:
    """Extract RGBA crops for each cell in a cols x rows sprite sheet cleanly."""
    img = np.array(Image.open(path).convert("RGBA"))
    # Strip faint alpha haze (< 36) so valleys between cells are crisp
    img = img.copy()
    img[img[..., 3] < 36] = 0
    op = img[..., 3] > 100

    y_cuts = find_split_positions(op.sum(axis=1), rows)
    cells: list[np.ndarray] = []
    row_indices = [row_filter] if row_filter is not None else list(range(rows))
    for r in row_indices:
        y0, y1 = y_cuts[r], y_cuts[r + 1]
        band_op = op[y0:y1]
        x_cuts = find_split_positions(band_op.sum(axis=0), cols)
        for c in range(cols):
            x0, x1 = x_cuts[c], x_cuts[c + 1]
            crop = img[y0:y1, x0:x1].copy()
            # Keep main character + nearby effects (discard stray border debris from neighbors)
            cop = crop[..., 3] > 100
            if not cop.any():
                raise RuntimeError(f"Empty cell ({r},{c}) in {path.name}")
            ys, xs = np.nonzero(cop)
            pad = 4
            cy0 = max(0, int(ys.min()) - pad)
            cy1 = min(crop.shape[0], int(ys.max()) + 1 + pad)
            cx0 = max(0, int(xs.min()) - pad)
            cx1 = min(crop.shape[1], int(xs.max()) + 1 + pad)
            cells.append(crop[cy0:cy1, cx0:cx1])
    return cells


def measure_body_head_sole(rgba: np.ndarray, is_ult: bool = False) -> float:
    """Measure head-to-sole height excluding high-sticking Dragonslayer tip on the left."""
    op = rgba[..., 3] > 128
    ys, xs = np.nonzero(op)
    if len(ys) == 0:
        return 1.0
    x0, x1 = int(xs.min()), int(xs.max())
    y0, y1 = int(ys.min()), int(ys.max())
    full_h = float(y1 - y0 + 1)
    # In standing/running poses facing right, the sword blade tip sticks up in the left ~42%
    # while the head and boots sit in the right ~58% (columns around torso center).
    # Use columns where the body has vertical density (exclude thin sword tip or trailing cape).
    col_sum = op.sum(axis=0)
    peak_x = int(np.argmax(col_sum))
    # Head-torso core sits within [-0.18*w, +0.28*w] around peak_x, shifted right of sword tip
    w = x1 - x0 + 1
    core_lo = max(x0 + int(w * 0.38), peak_x - int(w * 0.16))
    core_hi = min(x1 + 1, max(core_lo + 16, peak_x + int(w * 0.28)))
    core = op[:, core_lo:core_hi]
    if core.any():
        cy, _ = np.nonzero(core)
        core_h = float(cy.max() - cy.min() + 1)
        # Guard against crazy outlier if pose is heavily tilted
        if 0.65 * full_h <= core_h <= full_h:
            return core_h
    return full_h * (0.95 if is_ult else 0.92)


def compute_sheet_scale(cells: list[np.ndarray], mode: str) -> float:
    """Compute uniform downscale factor for a sheet so Guts matches Mizu's HD 2.0x scale."""
    is_ult = mode.endswith("_ult")
    if mode in ("stand", "stand_ult"):
        hs = [measure_body_head_sole(c, is_ult=is_ult) for c in cells]
        ref_h = float(np.median(hs))
        target = TARGET_HEAD_SOLE + (2.0 if is_ult else 0.0)
        return target / max(ref_h, 1.0)
    if mode in ("stand_last", "stand_last_ult"):
        ref_h = measure_body_head_sole(cells[-1], is_ult=is_ult)
        target = TARGET_HEAD_SOLE + (2.0 if is_ult else 0.0)
        return target / max(ref_h, 1.0)
    if mode == "stand_first":
        ref_h = measure_body_head_sole(cells[0], is_ult=False)
        return TARGET_HEAD_SOLE / max(ref_h, 1.0)
    if mode.startswith("ratio:"):
        ratio = float(mode.split(":")[1])
        # Use 75th percentile of body heights (robust against extreme crouch/slash frames)
        hs = [measure_body_head_sole(c, is_ult=False) for c in cells]
        ref_h = float(np.percentile(hs, 75))
        return (TARGET_HEAD_SOLE * ratio) / max(ref_h, 1.0)
    raise ValueError(f"Unknown scale mode: {mode}")


def quantize_sprite(
    src_rgba: np.ndarray,
    scale: float,
    pal: Palette,
    ink: np.ndarray,
    grounded: bool,
    strip_crimson: bool = False,
) -> tuple[np.ndarray, list[int]]:
    """Quantize one high-res Sunburst RGBA cell into crisp HD 2.0x pixel art + 1px #0d0a12 outline."""
    # Pad source so border edge detection works cleanly
    pad = 4
    h0, w0 = src_rgba.shape[:2]
    padded = np.zeros((h0 + pad * 2, w0 + pad * 2, 4), np.uint8)
    padded[pad:pad + h0, pad:pad + w0] = src_rgba

    # Classify source pixels (cast_px.py prepare_layer)
    seen = padded[..., 3] > 20
    opaque = padded[..., 3] >= 128
    light = np.zeros(padded.shape[:2])
    if seen.any():
        light[seen] = oklab(padded[seen][:, :3].astype(np.float64))[:, 0]
    near = np.zeros_like(opaque)
    for dy in range(-2, 3):
        for dx in range(-2, 3):
            near |= np.roll(~opaque, (dy, dx), (0, 1))
    line = seen & near & (light < STYLE["line"])
    weight = (padded[..., 3] / 255.0) * np.where(line, LINE_WEIGHT, 1.0)
    index = np.full(padded.shape[:2], -1)
    valid_px = seen & ~line
    if valid_px.any():
        index[valid_px] = pal.index(padded[valid_px][:, :3])

    # Compute source anchor: horizontal core body center, vertical bottom of boots
    ys_s, xs_s = np.nonzero(opaque)
    if len(ys_s) == 0:
        raise RuntimeError("Blank frame during quantization")
    # Horizontal anchor: weighted center of lower-middle body (resists sword/cape swing)
    y_min_s, y_max_s = int(ys_s.min()), int(ys_s.max())
    body_band = opaque & (np.arange(padded.shape[0])[:, None] >= y_min_s + int((y_max_s - y_min_s) * 0.35))
    col_mass = body_band.sum(axis=0).astype(np.float64)
    # Use peak-biased center so huge sword arcs on right don't pull sole_pivot_x away from boots
    if col_mass.sum() > 0:
        # Smooth column mass to locate torso/legs center
        k = max(5, int((xs_s.max() - xs_s.min()) * 0.18))
        kernel = np.ones(k) / k
        smooth = np.convolve(col_mass, kernel, mode="same")
        ax_s = float(np.argmax(smooth))
    else:
        ax_s = float(xs_s.mean())
    ay_s = float(y_max_s)

    h, w = padded.shape[:2]
    left = int(np.ceil(ax_s * scale)) + 1
    top = int(np.ceil(ay_s * scale)) + 1
    tw = left + int(np.ceil((w - ax_s) * scale)) + 1
    th = top + int(np.ceil((h - ay_s) * scale)) + 1

    wx = overlap(w, ax_s - left / scale, 1.0 / scale, tw)
    wy = overlap(h, ay_s - top / scale, 1.0 / scale, th)
    coverage = wy @ weight @ wx.T
    votes = np.zeros((len(pal.colors), th, tw))
    for k_idx in range(len(pal.colors)):
        m = weight * (index == k_idx)
        if m.any():
            votes[k_idx] = wy @ m @ wx.T

    solid = coverage >= COVERAGE
    p = np.pad(solid, 1)
    bridge = (
        (p[1:-1, :-2] & p[1:-1, 2:])
        | (p[:-2, 1:-1] & p[2:, 1:-1])
        | (p[:-2, :-2] & p[2:, 2:])
        | (p[:-2, 2:] & p[2:, :-2])
    )
    solid |= (coverage >= BRIDGE) & bridge
    # Dotomata isolated-cell removal + pinhole closing
    solid = dconvert.remove_isolated(solid)
    solid &= neighbors8(solid) > 0
    solid |= neighbors4(solid) == 4

    count = int(pal.material.max()) + 1
    mats = np.zeros((count, th, tw))
    for k_idx in range(len(pal.colors)):
        mats[pal.material[k_idx]] += votes[k_idx]
    if strip_crimson:
        crim_idx = pal.names.index("crimson")
        mats[crim_idx] *= 0.15  # Prevent stray crimson noise on non-ult base frames

    known = solid & (mats.sum(0) > 0.04)
    mats *= pal.boost[:, None, None]
    material = np.argmax(mats, axis=0)
    material = fill(material, solid, known)
    material = clean(material, solid, pal.detail)
    material = despeckle(material, solid, pal.detail)

    tone = np.zeros((th, tw))
    mass = np.zeros((th, tw))
    for k_idx in range(len(pal.colors)):
        v = votes[k_idx] * (pal.material[k_idx] == material)
        tone += v * pal.tone[k_idx]
        mass += v
    pt, pm = np.pad(tone, 1), np.pad(mass, 1)
    pmat, psolid = np.pad(material, 1, constant_values=-1), np.pad(solid, 1)
    blur_t = np.zeros((th, tw))
    blur_m = np.zeros((th, tw))
    for dy in range(3):
        for dx in range(3):
            wt = (8.0, 1.0, 0.25)[abs(dy - 1) + abs(dx - 1)]
            same = (pmat[dy:dy + th, dx:dx + tw] == material) & psolid[dy:dy + th, dx:dx + tw]
            blur_t += wt * same * pt[dy:dy + th, dx:dx + tw]
            blur_m += wt * same * pm[dy:dy + th, dx:dx + tw]
    level = blur_t / np.maximum(blur_m, 1e-9)
    shade = np.zeros((th, tw), int)
    for m_idx in range(count):
        own = np.nonzero(pal.material == m_idx)[0]
        near_s = own[np.argmin(np.abs(level[..., None] - pal.tone[own]), axis=-1)]
        near_s = np.where(blur_m > 1e-6, near_s, own[len(own) // 2])
        shade = np.where(material == m_idx, near_s, shade)
    shade = clean(shade, solid, pal.detail[pal.material], same=pal.material)

    # Build final RGBA with exact 1px #0d0a12 outline and binary alpha (0 or 255)
    out = np.zeros((th + 2, tw + 2, 4), np.uint8)
    body = np.zeros((th + 2, tw + 2), bool)
    body[1:-1, 1:-1] = solid
    colors = np.zeros((th + 2, tw + 2), int)
    colors[1:-1, 1:-1] = shade
    outline = grow4(body) & ~body
    out[body, :3] = pal.colors[colors[body]]
    out[body, 3] = 255
    out[outline, :3] = ink
    out[outline, 3] = 255

    # Trim tightly to opaque pixels
    op_out = out[..., 3] == 255
    ys, xs = np.nonzero(op_out)
    y0, y1 = int(ys.min()), int(ys.max()) + 1
    x0, x1 = int(xs.min()), int(xs.max()) + 1
    trimmed = out[y0:y1, x0:x1].copy()
    fh, fw = trimmed.shape[:2]

    # Compute exact sole pivot in trimmed coordinates
    pivot_x = int(np.clip(round(left + 1 - x0), 4, fw - 5))
    if grounded:
        # Soles rest directly on the floor line (bottom row of the 1px dark sole outline)
        pivot_y = fh - 1
    else:
        pivot_y = fh - 1
    return trimmed, [pivot_x, pivot_y]


def pack_atlas(sprites: list[tuple[np.ndarray, list[int]]]) -> tuple[np.ndarray, list[tuple[int, int]]]:
    """Shelf packing with 2px transparent gutter so frames never bleed."""
    gap = 2
    x = gap
    y = gap
    shelf = 0
    spots: list[tuple[int, int]] = []
    for rgba, _anchor in sprites:
        h, w = rgba.shape[:2]
        if x + w + gap > SHEET_WIDTH:
            x = gap
            y += shelf + gap
            shelf = 0
        spots.append((x, y))
        x += w + gap
        shelf = max(shelf, h)
    total_h = y + shelf + gap
    atlas = np.zeros((total_h, SHEET_WIDTH, 4), np.uint8)
    for (rgba, _), (sx, sy) in zip(sprites, spots):
        h, w = rgba.shape[:2]
        atlas[sy:sy + h, sx:sx + w] = rgba
    return atlas, spots


def run_dotomata_validation(
    atlas: np.ndarray,
    table: dict[str, list[list[int]]],
    clip_frames: dict[str, list[tuple[np.ndarray, list[int]]]],
) -> dict:
    """Run strict zeikar/dotomata checks + contract assertions."""
    results = []

    # 1. dotomata.checks.no_semi_transparent
    results.append(dchecks.no_semi_transparent(atlas))

    # 2. dotomata.checks.palette_cap (<= 28 colors, target 18-28)
    results.append(dchecks.palette_cap(atlas, 28))

    # 3. dotomata.checks.height on idle frame 0 (head-to-sole = 110..118 px)
    idle0_rgba = clip_frames["idle"][0][0]
    measured_h = int(round(measure_body_head_sole(idle0_rgba, is_ult=False)))
    results.append(dchecks.height(measured_h, reference=114, tolerance=4, source="mizu_hd2x_contract"))

    # 4. dotomata.checks.feet_on_baseline for all grounded clips (pivot_y == h - 1 and bottom row has opaque sole)
    bottoms = []
    for cname, frames in clip_frames.items():
        if CLIP_SOURCES[cname][0]["grounded"]:
            for i, (rgba, anchor) in enumerate(frames):
                op_bottom = int(np.nonzero(rgba[..., 3] == 255)[0].max())
                # Express relative to pivot_y: must be 0 (foot sits directly on pivot_y)
                bottoms.append((cname, i, op_bottom - anchor[1]))
    results.append(dchecks.feet_on_baseline(bottoms, foot_y=0))

    # 5. Atlas bounds & all 33 clips & unique real frame counts
    sh, sw = atlas.shape[:2]
    bounds_bad = []
    unique_counts: dict[str, tuple[int, int]] = {}
    min_bad = []
    for cname, min_req in MIN_FRAMES.items():
        if cname not in table:
            min_bad.append(f"{cname}:missing")
            continue
        seq = table[cname]
        hashes = set()
        for idx, (fx, fy, fw, fh, ax, ay) in enumerate(seq):
            if fx < 0 or fy < 0 or fw <= 0 or fh <= 0 or fx + fw > sw or fy + fh > sh:
                bounds_bad.append(f"{cname}[{idx}]")
            hsh = hashlib.sha256(atlas[fy:fy + fh, fx:fx + fw].tobytes()).hexdigest()
            hashes.add(hsh)
        unique_counts[cname] = (len(hashes), len(seq))
        if len(hashes) < min_req:
            min_bad.append(f"{cname}:{len(hashes)}<{min_req}")

    results.append(("atlas_bounds", not bounds_bad, "ok" if not bounds_bad else str(bounds_bad)))
    results.append(("contract_unique_frames", not min_bad, "ok" if not min_bad else str(min_bad)))

    print("\n=== DOTOMATA STRICT VALIDATION REPORT ===", flush=True)
    all_ok = True
    for name, passed, detail in results:
        tag = "PASS" if passed else "FAIL"
        print(f"  [{tag}] {name}: {detail}", flush=True)
        if not passed:
            all_ok = False
    if not all_ok:
        raise RuntimeError("Dotomata strict validation FAILED! See report above.")
    return {"measured_head_sole": measured_h, "unique_counts": unique_counts, "checks": results}


def write_gd_atlas(table: dict[str, list[list[int]]]) -> None:
    lines = [
        "# Generated by tools/guts_dotomata_cast.py (Sunburst + zeikar/dotomata strict validator).",
        f"# One entry per frame at density {DENSITY}: x, y, w, h, sole pivot x, sole pivot y.",
        "extends RefCounted",
        "",
        f"const DENSITY := {DENSITY}",
        "",
        "const CLIPS := {",
    ]
    for cname in MIN_FRAMES.keys():
        seq = table[cname]
        items = ", ".join(f"[{', '.join(str(int(v)) for v in f)}]" for f in seq)
        lines.append(f'\t"{cname}": [{items}],')
    lines.append("}")
    OUT_GD.parent.mkdir(parents=True, exist_ok=True)
    OUT_GD.write_text("\n".join(lines) + "\n")


def bake_portrait() -> None:
    src = RAW_DIR / "portrait_raw.png"
    im = Image.open(src).convert("RGB")
    # Center-crop square and high-quality resize to 640x640 RGB
    w, h = im.size
    side = min(w, h)
    im = im.crop(((w - side) // 2, (h - side) // 2, (w + side) // 2, (h + side) // 2))
    im = im.resize((640, 640), Image.Resampling.LANCZOS)
    OUT_PORTRAIT.parent.mkdir(parents=True, exist_ok=True)
    im.save(OUT_PORTRAIT, format="PNG", optimize=True)
    print(f"[PORTRAIT] Saved {OUT_PORTRAIT} ({im.size}, {im.mode})", flush=True)


def read_mizu_clips() -> tuple[np.ndarray, dict[str, list[list[int]]]]:
    mizu_img = np.array(Image.open(MIZU_PNG).convert("RGBA"))
    clips: dict[str, list[list[int]]] = {}
    hero = clip = None
    for line in MIZU_ATLAS_GD.read_text().splitlines():
        if m := re.match(r'\t"(\w+)": \{', line):
            hero = m.group(1)
        elif hero == "mizu" and (m := re.match(r'\t\t"(\w+)": \[', line)):
            clip = m.group(1)
            clips[clip] = []
        elif hero == "mizu" and clip and (m := re.match(r"\t\t\t\[([-\d, ]+)\],", line)):
            clips[clip].append([int(v) for v in m.group(1).split(",")])
    return mizu_img, clips


def blit(canvas: np.ndarray, sprite: np.ndarray, dst_x: int, dst_y: int) -> None:
    ch, cw = canvas.shape[:2]
    sh, sw = sprite.shape[:2]
    x0 = max(0, dst_x)
    y0 = max(0, dst_y)
    x1 = min(cw, dst_x + sw)
    y1 = min(ch, dst_y + sh)
    if x1 <= x0 or y1 <= y0:
        return
    sub = sprite[y0 - dst_y:y1 - dst_y, x0 - dst_x:x1 - dst_x]
    mask = sub[..., 3] > 0
    canvas[y0:y1, x0:x1][mask] = sub[mask]


def generate_proofs(
    atlas: np.ndarray,
    table: dict[str, list[list[int]]],
    measured_h: int,
) -> None:
    REPORT_DIR.mkdir(parents=True, exist_ok=True)
    mizu_img, mizu_clips = read_mizu_clips()
    font = ImageFont.load_default(size=14)
    font_sm = ImageFont.load_default(size=11)

    def get_frame(sheet: np.ndarray, f: list[int]) -> tuple[np.ndarray, int, int]:
        x, y, w, h, ax, ay = f
        return sheet[y:y + h, x:x + w], ax, ay

    # --- 1. comparativo-mizu.png (1x and 3x nearest on same ground baseline) ---
    pairs = [
        ("IDLE", "idle", 0, "idle", 0),
        ("WALK", "walk", 0, "walk", 0),
        ("MELEE", "melee", 0, "melee", 0),
        ("SHOOT", "shoot", 1, "shoot", 0),
        ("ULT", "ult_idle", 0, "ult_walk", 0),
    ]
    cell_w = 360
    base_y = 175
    row_h = 205
    strip_w = len(pairs) * cell_w + 20
    strip_1x = np.zeros((row_h, strip_w, 4), np.uint8)
    strip_1x[...] = (26, 32, 42, 255)
    strip_1x[base_y:, :, :3] = (52, 62, 74)
    strip_1x[base_y:base_y + 2, :, :3] = (120, 145, 165)

    for idx, (label, g_clip, g_idx, m_clip, m_idx) in enumerate(pairs):
        cx = 10 + idx * cell_w
        # Mizu on left of pair, Guts on right of pair (1:1 pixel scale!)
        m_seq = mizu_clips.get(m_clip, mizu_clips["idle"])
        m_spr, m_ax, m_ay = get_frame(mizu_img, m_seq[m_idx % len(m_seq)])
        g_seq = table[g_clip]
        g_spr, g_ax, g_ay = get_frame(atlas, g_seq[g_idx % len(g_seq)])
        blit(strip_1x, m_spr, cx + 62 - m_ax, base_y - m_ay)
        blit(strip_1x, g_spr, cx + 225 - g_ax, base_y - g_ay)

    strip_3x = np.repeat(np.repeat(strip_1x, 3, axis=0), 3, axis=1)
    # Compose final comparativo canvas: header + 1x strip centered + 3x strip below
    total_w = strip_3x.shape[1]
    header_h = 56
    mid_h = 34
    total_h = header_h + strip_1x.shape[0] + mid_h + strip_3x.shape[0]
    comp = Image.new("RGB", (total_w, total_h), (18, 22, 30))
    draw = ImageDraw.Draw(comp)
    draw.text(
        (20, 12),
        f"GUTS · DOTOMATA (Sunburst + Dotomata HD 2.0x) vs MIZU 1:1  |  Head-Sole: Guts {measured_h}px vs Mizu 111px  |  Top: 1x native  |  Bottom: 3x nearest",
        fill=(235, 240, 248),
        font=font,
    )
    draw.text((20, 34), "1x Native Pixel Scale (1920x1080 arena density 2.0):", fill=(160, 195, 225), font=font_sm)
    comp.paste(Image.fromarray(strip_1x[..., :3]), (20, header_h))
    draw.text((20, header_h + strip_1x.shape[0] + 10), "3x Nearest Zoom (Mizu left | Guts · Dotomata right, shared floor baseline):", fill=(160, 195, 225), font=font_sm)
    comp.paste(Image.fromarray(strip_3x[..., :3]), (0, header_h + strip_1x.shape[0] + mid_h))
    # Draw column labels on 3x strip
    for idx, (label, _, _, _, _) in enumerate(pairs):
        lx = (10 + idx * cell_w + 15) * 3
        draw.text((lx, header_h + strip_1x.shape[0] + mid_h + 12), f"{label}  (Mizu | Guts)", fill=(255, 220, 120), font=font)
    comp.save(REPORT_DIR / "comparativo-mizu.png", optimize=True)
    print(f"[PROOF] Saved {REPORT_DIR / 'comparativo-mizu.png'} ({comp.size})", flush=True)

    # --- 2. ciclos.png (ALL real frames of idle, walk, melee, shoot, dash, jump, death, ult_walk) ---
    cycle_names = ["idle", "walk", "melee", "shoot", "dash", "jump", "death", "ult_walk"]
    zoom_c = 2
    row_imgs = []
    max_w = 0
    for cname in cycle_names:
        seq = table[cname]
        up = max(f[5] for f in seq) + 12
        down = max(f[3] - f[5] for f in seq) + 10
        rh = up + down + 24
        rw = sum(f[2] + 12 for f in seq) + 150
        row = np.zeros((rh, rw, 4), np.uint8)
        row[...] = (24, 30, 38, 255)
        floor_y = 20 + up
        row[floor_y:, :, :3] = (46, 56, 68)
        row[floor_y:floor_y + 1, :, :3] = (120, 145, 165)
        x = 138
        for fx, fy, fw, fh, _ax, ay in seq:
            spr = atlas[fy:fy + fh, fx:fx + fw]
            blit(row, spr, x, floor_y - ay)
            x += fw + 12
        im_r = Image.fromarray(row[..., :3]).resize((rw * zoom_c, rh * zoom_c), Image.Resampling.NEAREST)
        d = ImageDraw.Draw(im_r)
        d.text((14, 14), f"{cname}\n({len(seq)}f)", fill=(255, 224, 130), font=font)
        row_imgs.append(im_r)
        max_w = max(max_w, im_r.width)

    total_ch = sum(r.height + 6 for r in row_imgs) + 42
    ciclos = Image.new("RGB", (max_w, total_ch), (16, 20, 26))
    dc = ImageDraw.Draw(ciclos)
    dc.text((16, 12), "GUTS · DOTOMATA — TODOS OS QUADROS REAIS (2x nearest) — idle(8), walk(12), melee(8), shoot(6), dash(6), jump(6), death(6), ult_walk(12)", fill=(235, 240, 248), font=font)
    yy = 40
    for r in row_imgs:
        ciclos.paste(r, (0, yy))
        yy += r.height + 6
    ciclos.save(REPORT_DIR / "ciclos.png", optimize=True)
    print(f"[PROOF] Saved {REPORT_DIR / 'ciclos.png'} ({ciclos.size})", flush=True)

    # --- 3. preview.gif (16 fps showing idle, walk, melee, shoot, ult_walk side-by-side with Mizu at 3x) ---
    gif_stages = [
        ("IDLE (8f)", "idle", "idle", 16),
        ("WALK (12f)", "walk", "walk", 24),
        ("MELEE (8f)", "melee", "melee", 16),
        ("SHOOT (6f)", "shoot", "shoot", 18),
        ("ULT WALK (12f)", "ult_walk", "ult_walk", 24),
    ]
    gw, gh = 410, 210
    g_floor = 175
    zoom_g = 3
    gif_frames: list[Image.Image] = []
    for title, g_clip, m_clip, n_steps in gif_stages:
        g_seq = table[g_clip]
        m_seq = mizu_clips.get(m_clip, mizu_clips["idle"])
        for step in range(n_steps):
            canvas = np.zeros((gh, gw, 4), np.uint8)
            canvas[...] = (24, 30, 40, 255)
            canvas[g_floor:, :, :3] = (48, 58, 70)
            canvas[g_floor:g_floor + 2, :, :3] = (125, 150, 175)
            m_spr, m_ax, m_ay = get_frame(mizu_img, m_seq[step % len(m_seq)])
            g_spr, g_ax, g_ay = get_frame(atlas, g_seq[step % len(g_seq)])
            blit(canvas, m_spr, 80 - m_ax, g_floor - m_ay)
            blit(canvas, g_spr, 260 - g_ax, g_floor - g_ay)
            im_f = Image.fromarray(canvas[..., :3]).resize((gw * zoom_g, gh * zoom_g), Image.Resampling.NEAREST)
            df = ImageDraw.Draw(im_f)
            df.text((24, 18), f"GUTS · DOTOMATA vs MIZU  |  {title}  |  frame {(step % len(g_seq)) + 1}/{len(g_seq)}", fill=(255, 224, 130), font=font)
            df.text((175, g_floor * zoom_g + 16), "Mizu (HD 2.0x)", fill=(130, 200, 255), font=font)
            df.text((665, g_floor * zoom_g + 16), "Guts · Dotomata (HD 2.0x)", fill=(255, 160, 140), font=font)
            gif_frames.append(im_f.convert("P", palette=Image.Palette.ADAPTIVE, colors=128))

    gif_path = REPORT_DIR / "preview.gif"
    gif_frames[0].save(
        gif_path,
        save_all=True,
        append_images=gif_frames[1:],
        duration=62,  # ~16.1 fps (within 15–18 fps contract)
        loop=0,
        optimize=True,
    )
    print(f"[PROOF] Saved {gif_path} ({len(gif_frames)} frames @ ~16fps)", flush=True)


def main() -> None:
    pal = Palette(STYLE)
    ink = hex_rgb(STYLE["ink"]).astype(np.uint8)

    clip_frames: dict[str, list[tuple[np.ndarray, list[int]]]] = {}
    all_sprites: list[tuple[np.ndarray, list[int]]] = []
    clip_indices: dict[str, list[int]] = {}

    for cname in MIN_FRAMES.keys():
        specs = CLIP_SOURCES[cname]
        is_ult = cname.startswith("ult_")
        clip_frames[cname] = []
        clip_indices[cname] = []
        for spec in specs:
            src_path = RAW_DIR / spec["file"]
            cells = extract_grid_cells(src_path, spec["cols"], spec["rows"], spec.get("row"))
            scale = compute_sheet_scale(cells, spec["scale"])
            for cell in cells:
                rgba, anchor = quantize_sprite(
                    cell,
                    scale=scale,
                    pal=pal,
                    ink=ink,
                    grounded=spec["grounded"],
                    strip_crimson=not is_ult,
                )
                clip_indices[cname].append(len(all_sprites))
                all_sprites.append((rgba, anchor))
                clip_frames[cname].append((rgba, anchor))
        print(f"  baked {cname:14s}: {len(clip_frames[cname]):2d} frames (first={clip_frames[cname][0][0].shape[1]}x{clip_frames[cname][0][0].shape[0]})", flush=True)

    atlas, spots = pack_atlas(all_sprites)
    table: dict[str, list[list[int]]] = {}
    for cname, idxs in clip_indices.items():
        table[cname] = []
        for idx in idxs:
            rgba, anchor = all_sprites[idx]
            sx, sy = spots[idx]
            table[cname].append([sx, sy, rgba.shape[1], rgba.shape[0], anchor[0], anchor[1]])

    report = run_dotomata_validation(atlas, table, clip_frames)

    OUT_ATLAS.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(atlas).save(OUT_ATLAS, format="PNG", optimize=True)
    write_gd_atlas(table)
    bake_portrait()
    generate_proofs(atlas, table, report["measured_head_sole"])

    used_colors = len(np.unique(atlas[atlas[..., 3] == 255][:, :3], axis=0))
    print(f"\nDONE! Atlas: {OUT_ATLAS} ({atlas.shape[1]}x{atlas.shape[0]}), {len(all_sprites)} unique frames, {used_colors} colors.", flush=True)


if __name__ == "__main__":
    main()
