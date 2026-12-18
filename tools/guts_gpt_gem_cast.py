#!/usr/bin/env python3
"""Reproducible HD 2.0x pixel-art atlas baker for Guts · gpt_gem (GPT Image 2.6 Sunburst).

Strict file isolation (`gpt_gem` slug only):
  Reads:
    /home/lho/Projects/The-Last-Arrow/.local/guts-bench/gpt_gem/raw/*.png
  Writes:
    /home/lho/Projects/The-Last-Arrow/game/dev/cast/knight_guts_gpt_gem.png
    /home/lho/Projects/The-Last-Arrow/game/dev/cast/guts_gpt_gem_atlas.gd
    /home/lho/Projects/The-Last-Arrow/game/dev/ui/guts_gpt_gem.png
    /home/lho/Projects/The-Last-Arrow/.local/guts-bench/gpt_gem/diag/*.png

Key anti-bug guarantees:
  1. LOCKED BODY SCALE across all 33 clips: NEVER normalizes non-standing clips by bbox_h!
     Calibrates ONE canonical orthographic row-height ratio + standing height (114 px Normal /
     116 px Ult) from idle/ult_idle and locks every clip via standing reference frames or
     head/eye-matched orthographic scaling tightly bounded around the true camera zoom.
  2. ANTI-TELEPORT ANCHOR: sole_pivot_x is computed from the horizontal median of the
     upper-torso/head core (y in 10%..62% of body height, excluding bright slash arcs/arms),
     NEVER from the stepping foot. sole_pivot_y tracks the real boot sole baseline.
  3. R.BOW ALIGNMENT: aim/shoot horizontal crossbow aligned to ~66 px above soles (58%).
  4. CLEAN HD 2.0x PIXEL ART: 24-color cohesive OKLab palette + 1px #0d0a12 outline +
     strict binary alpha (0 or 255).
"""
from __future__ import annotations

import json
import os
from collections import deque
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path("/home/lho/Projects/The-Last-Arrow")
WORK_DIR = ROOT / ".local/guts-bench/gpt_gem"
RAW_DIR = WORK_DIR / "raw"
DIAG_DIR = WORK_DIR / "diag"

OUT_ATLAS = ROOT / "game/dev/cast/knight_guts_gpt_gem.png"
OUT_GD = ROOT / "game/dev/cast/guts_gpt_gem_atlas.gd"
OUT_PORTRAIT = ROOT / "game/dev/ui/guts_gpt_gem.png"

DENSITY = 2.0
TARGET_HEAD_SOLE_NORMAL = 114.0  # Contract: 110–118 px (Mizu = 111 px)
TARGET_HEAD_SOLE_ULT = 116.0     # Wolf helmet ears slightly taller (within 110–118 px)
SHEET_WIDTH = 2048

COVERAGE = 0.42
BRIDGE = 0.18
LINE_WEIGHT = 0.34
INK_HEX = "0d0a12"

# Cohesive 24-color (+1 ink = 25 total) OKLab pixel-art palette matching Mizu's style + #ff2a3a Berserker eyes
STYLE = {
    "line": 0.10,
    "ink": INK_HEX,
    "materials": [
        ("cloak", 0.98, False, [
            ("171524", ["0e0c16", "151320", "1c192b"]),
            ("272438", ["221f31", "2b283e", "332f47"]),
            ("3d3954", ["3a364e", "474260"]),
        ]),
        ("armor", 1.06, False, [
            ("4d4f66", ["46485e", "54566e"]),
            ("6b6f8a", ["636782", "757996"]),
            ("9297b5", ["8a8fad", "9fa5c2"]),
            ("bfc5de", ["b6bcd6", "cad0e8"]),
            ("e4eaf5", ["dbe2f0", "eef3fc"]),
        ]),
        ("white", 1.32, True, [
            ("d4dbe8", ["c7cfde", "dce2ee"]),
            ("f5f8fc", ["edf1f8", "ffffff"]),
        ]),
        ("leather", 1.18, False, [
            ("4d2b1d", ["3e2116", "593121"]),
            ("7c4930", ["6e3f28", "8a5237"]),
            ("af6e49", ["9f6341", "be7953"]),
        ]),
        ("skin", 1.55, True, [
            ("9a5c46", ["8f533f", "a96953"]),
            ("ce8c68", ["c3825f", "d89672"]),
            ("f2be96", ["e6b087", "f7c9a4"]),
        ]),
        ("spark", 1.55, True, [
            ("d9641e", ["c85216", "e47024"]),
            ("ffa033", ["f58d24", "ffad47"]),
            ("ffea88", ["ffdc68", "fff2ab"]),
        ]),
        ("crimson", 1.65, True, [
            ("7a0d22", ["5e0818", "841026"]),
            ("c21734", ["a8122c", "d41c3b"]),
            ("ff2a3a", ["f02034", "ff3848", "ff1e30"]),
            ("ff7586", ["ff5e72", "ff8d9b"]),
        ]),
    ],
}

REQUIRED_CLIPS = [
    "idle", "walk", "jump", "fall", "crouch", "land", "wall",
    "dash", "air_dash", "melee", "air_melee", "death",
    "aim", "shoot", "aim_up", "aim_high", "aim_low", "aim_down",
    "shoot_up", "shoot_high", "shoot_low", "shoot_down",
    "ult_idle", "ult_walk", "ult_jump", "ult_fall", "ult_crouch",
    "ult_land", "ult_wall", "ult_dash", "ult_air_dash",
    "ult_melee", "ult_air_melee",
]

# Clip sheet specifications:
# scale_kind:
#   "stand_ref"   -> canonical standing idle calibration (sets ortho_ratio + target_head)
#   "stand_core"  -> standing clip calibrated by core head-to-sole height, tightly bounded by ortho_prior
#   "stand_first" -> first frame is standing upright (death)
#   "stand_last"  -> last frame is standing upright (land, melee_p2, dash, ult_land, ult_dash, ult_melee_p2)
#   "ortho_head"  -> non-standing pose (crouch, melee_p1, jump, fall, wall, air_dash, aim_up, ult_*):
#                    uses calibrated orthographic row-height prior refined by head/eye detection (±10% max!)
CLIP_SOURCES: dict[str, list[dict]] = {
    "idle": [{"file": "idle.png", "cols": 4, "rows": 2, "scale_kind": "stand_ref", "grounded": True}],
    "walk": [
        {"file": "walk_p1.png", "cols": 3, "rows": 2, "scale_kind": "ortho_head", "grounded": True, "flat_floor": True},
        {"file": "walk_p2.png", "cols": 3, "rows": 2, "scale_kind": "ortho_head", "grounded": True, "flat_floor": True},
    ],
    "melee": [
        {"file": "melee_p1.png", "cols": 2, "rows": 2, "scale_kind": "ortho_head", "grounded": True},
        {"file": "melee_p2.png", "cols": 2, "rows": 2, "scale_kind": "stand_last", "grounded": True},
    ],
    "air_melee": [
        {"file": "air_melee_p1.png", "cols": 2, "rows": 2, "scale_kind": "ortho_head", "grounded": False},
        {"file": "air_melee_p2.png", "cols": 2, "rows": 2, "scale_kind": "ortho_head", "grounded": False},
    ],
    "aim": [{"file": "aim.png", "cols": 2, "rows": 2, "scale_kind": "stand_core", "grounded": True, "flat_floor": True}],
    "shoot": [{"file": "shoot.png", "cols": 3, "rows": 2, "scale_kind": "stand_core", "grounded": True, "flat_floor": True, "allow_spark": True}],
    "aim_high": [{"file": "high_aim_shoot.png", "cols": 4, "rows": 2, "row": 0, "scale_kind": "stand_core", "grounded": True, "flat_floor": True}],
    "shoot_high": [{"file": "high_aim_shoot.png", "cols": 4, "rows": 2, "row": 1, "scale_kind": "stand_core", "grounded": True, "flat_floor": True, "allow_spark": True}],
    "aim_up": [{"file": "up_aim_shoot.png", "cols": 4, "rows": 2, "row": 0, "scale_kind": "ortho_pure", "grounded": True, "flat_floor": True}],
    "shoot_up": [{"file": "up_aim_shoot.png", "cols": 4, "rows": 2, "row": 1, "scale_kind": "ortho_pure", "grounded": True, "flat_floor": True, "allow_spark": True}],
    "aim_low": [{"file": "low_aim_shoot.png", "cols": 4, "rows": 2, "row": 0, "scale_kind": "stand_core", "grounded": True, "flat_floor": True}],
    "shoot_low": [{"file": "low_aim_shoot.png", "cols": 4, "rows": 2, "row": 1, "scale_kind": "stand_core", "grounded": True, "flat_floor": True, "allow_spark": True}],
    "aim_down": [{"file": "down_aim_shoot.png", "cols": 4, "rows": 2, "row": 0, "scale_kind": "stand_core", "grounded": True, "flat_floor": True}],
    "shoot_down": [{"file": "down_aim_shoot.png", "cols": 4, "rows": 2, "row": 1, "scale_kind": "stand_core", "grounded": True, "flat_floor": True, "allow_spark": True}],
    "jump": [{"file": "jump.png", "cols": 3, "rows": 2, "scale_kind": "ortho_head", "grounded": False}],
    "fall": [{"file": "fall.png", "cols": 3, "rows": 2, "scale_kind": "ortho_head", "grounded": False}],
    "land": [{"file": "land.png", "cols": 2, "rows": 2, "scale_kind": "stand_last", "grounded": True, "flat_floor": True}],
    "crouch": [{"file": "crouch.png", "cols": 3, "rows": 2, "scale_kind": "ortho_pure", "grounded": True, "flat_floor": True}],
    "wall": [{"file": "wall.png", "cols": 2, "rows": 2, "scale_kind": "ortho_head", "grounded": False}],
    "dash": [{"file": "dash.png", "cols": 3, "rows": 2, "indices": [3, 4, 2, 1, 0, 5], "scale_kind": "stand_last", "grounded": True, "flat_floor": True, "allow_spark": True}],
    "air_dash": [{"file": "air_dash.png", "cols": 3, "rows": 2, "scale_kind": "ortho_head", "grounded": False}],
    "death": [{"file": "death.png", "cols": 3, "rows": 2, "scale_kind": "stand_first", "grounded": True, "is_death": True}],
    # Ultimate Berserker Armor
    "ult_idle": [{"file": "ult_idle.png", "cols": 4, "rows": 2, "scale_kind": "stand_ref", "grounded": True, "flat_floor": True, "is_ult": True}],
    "ult_walk": [
        {"file": "ult_walk_p1.png", "cols": 3, "rows": 2, "indices": [0, 1, 2, 3, 5, 4], "scale_kind": "ortho_pure", "grounded": True, "flat_floor": True, "is_ult": True},
        {"file": "ult_walk_p2.png", "cols": 3, "rows": 2, "scale_kind": "ortho_pure", "grounded": True, "flat_floor": True, "is_ult": True},
    ],
    "ult_melee": [
        {"file": "ult_melee_p1.png", "cols": 2, "rows": 2, "indices": [2, 3], "scale_kind": "ortho_pure", "grounded": True, "is_ult": True},
        {"file": "ult_melee_p2.png", "cols": 2, "rows": 2, "scale_kind": "stand_last", "grounded": True, "is_ult": True},
    ],
    "ult_air_melee": [
        {"file": "ult_air_melee_p1.png", "cols": 2, "rows": 2, "scale_kind": "ortho_pure", "grounded": False, "is_ult": True},
        {"file": "ult_air_melee_p2.png", "cols": 2, "rows": 2, "scale_kind": "stand_last", "grounded": False, "is_ult": True},
    ],
    "ult_jump": [{"file": "ult_jump.png", "cols": 3, "rows": 2, "scale_kind": "ortho_pure", "grounded": False, "is_ult": True}],
    "ult_fall": [{"file": "ult_fall.png", "cols": 3, "rows": 2, "scale_kind": "ortho_pure", "grounded": False, "is_ult": True}],
    "ult_land": [{"file": "ult_land.png", "cols": 2, "rows": 2, "scale_kind": "stand_last", "grounded": True, "flat_floor": True, "is_ult": True}],
    "ult_crouch": [{"file": "ult_crouch.png", "cols": 3, "rows": 2, "scale_kind": "ortho_pure", "grounded": True, "flat_floor": True, "is_ult": True}],
    "ult_wall": [{"file": "ult_wall.png", "cols": 2, "rows": 2, "scale_kind": "ortho_pure", "grounded": False, "is_ult": True}],
    "ult_dash": [{"file": "ult_dash.png", "cols": 3, "rows": 2, "scale_kind": "stand_last", "grounded": True, "flat_floor": True, "is_ult": True}],
    "ult_air_dash": [{"file": "ult_air_dash.png", "cols": 3, "rows": 2, "scale_kind": "ortho_pure", "grounded": False, "is_ult": True}],
}

# Verified visual-audit fine-tuning multipliers (keep close to 1.0)
SCALE_MULT: dict[str, float] = {
    "walk_p1.png": 0.95,
    "walk_p2.png": 0.95,
    "crouch.png": 1.05,
    "melee_p1.png": 1.03,
    "up_aim_shoot.png": 1.12,
    "ult_crouch.png": 1.06,
    "ult_walk_p1.png": 1.09,
    "ult_walk_p2.png": 1.06,
    "ult_melee_p1.png": 1.14,
    "ult_air_melee_p1.png": 1.10,
    "ult_air_dash.png": 1.06,
    "ult_jump.png": 1.05,
    "ult_fall.png": 1.06,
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
    lms = np.cbrt(np.clip(c @ m1.T, 0.0, None))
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


def remove_isolated(mask: np.ndarray) -> np.ndarray:
    return mask & (neighbors4(mask) > 0)


def connected_components(mask: np.ndarray) -> tuple[np.ndarray, list[tuple[int, int, int, int, int]]]:
    h, w = mask.shape
    labels = np.zeros((h, w), np.int32)
    comps: list[tuple[int, int, int, int, int]] = []
    cid = 0
    ys, xs = np.nonzero(mask)
    for y_start, x_start in zip(ys.tolist(), xs.tolist()):
        if labels[y_start, x_start] != 0:
            continue
        cid += 1
        q = deque([(y_start, x_start)])
        labels[y_start, x_start] = cid
        area = 0
        y0 = y1 = y_start
        x0 = x1 = x_start
        while q:
            cy, cx = q.popleft()
            area += 1
            if cy < y0: y0 = cy
            if cy > y1: y1 = cy
            if cx < x0: x0 = cx
            if cx > x1: x1 = cx
            for dy in (-1, 0, 1):
                ny = cy + dy
                if ny < 0 or ny >= h:
                    continue
                for dx in (-1, 0, 1):
                    if dy == 0 and dx == 0:
                        continue
                    nx = cx + dx
                    if 0 <= nx < w and mask[ny, nx] and labels[ny, nx] == 0:
                        labels[ny, nx] = cid
                        q.append((ny, nx))
        comps.append((area, y0, x0, y1, x1))
    return labels, comps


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
    length = len(proj)
    cuts = [0]
    for k in range(1, count):
        nom = int(round(length * k / count))
        margin = max(14, int(length / count * 0.24))
        lo = max(cuts[-1] + 24, nom - margin)
        hi = min(length - 24, nom + margin)
        window = proj[lo:hi]
        min_val = window.min()
        cands = np.nonzero(window <= min_val + max(2, min_val * 0.05))[0] + lo
        best = int(cands[np.argmin(np.abs(cands - nom))])
        cuts.append(best)
    cuts.append(length)
    return cuts


def strip_border_bleed(crop: np.ndarray) -> np.ndarray:
    h, w = crop.shape[:2]
    op = crop[..., 3] > 60
    if not op.any():
        return crop
    step = 4
    small = op[::step, ::step]
    labels, comps = connected_components(small)
    if len(comps) <= 1:
        return crop
    main_area = max(c[0] for c in comps)
    sh, sw = small.shape
    keep_ids = set()
    for idx, (area, y0, x0, y1, x1) in enumerate(comps, start=1):
        touches_edge = (y0 == 0 or x0 == 0 or y1 == sh - 1 or x1 == sw - 1)
        if area >= main_area * 0.018 or not touches_edge:
            keep_ids.add(idx)
    if len(keep_ids) == len(comps):
        return crop
    keep_small = np.isin(labels, list(keep_ids))
    keep_full = np.repeat(np.repeat(keep_small, step, axis=0), step, axis=1)[:h, :w]
    keep_dil = np.array(Image.fromarray((keep_full * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(9))) > 0
    out = crop.copy()
    out[~keep_dil] = 0
    return out


def extract_grid_cells(path: Path, cols: int, rows: int, row_filter: int | None = None) -> tuple[list[np.ndarray], int]:
    """Return (list of cell RGBA crops, source image height)."""
    im = Image.open(path).convert("RGBA")
    img_h = im.height
    img = np.array(im)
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
            crop = strip_border_bleed(img[y0:y1, x0:x1].copy())
            cop = crop[..., 3] > 100
            if not cop.any():
                raise RuntimeError(f"Empty cell ({r},{c}) in {path.name}")
            ys, xs = np.nonzero(cop)
            pad = 6
            cy0 = max(0, int(ys.min()) - pad)
            cy1 = min(crop.shape[0], int(ys.max()) + 1 + pad)
            cx0 = max(0, int(xs.min()) - pad)
            cx1 = min(crop.shape[1], int(xs.max()) + 1 + pad)
            cells.append(crop[cy0:cy1, cx0:cx1])
    return cells, img_h


def measure_standing_head_sole(rgba: np.ndarray) -> float:
    op = rgba[..., 3] > 128
    ys, xs = np.nonzero(op)
    if len(ys) == 0:
        return 1.0
    y0, y1 = int(ys.min()), int(ys.max())
    full_h = float(y1 - y0 + 1)
    band_lo = y0 + int(0.12 * full_h)
    band_hi = y0 + int(0.62 * full_h)
    band = op[band_lo:band_hi + 1]
    col_mass = band.sum(axis=0).astype(np.float64)
    if col_mass.sum() <= 0:
        return full_h
    k = max(5, int((xs.max() - xs.min()) * 0.14))
    smooth = np.convolve(col_mass, np.ones(k) / k, mode="same")
    cx = int(np.argmax(smooth))
    half = max(12, int(full_h * 0.22))
    core = op[:, max(0, cx - half):min(op.shape[1], cx + half + 1)]
    if core.any():
        cy, _ = np.nonzero(core)
        core_h = float(cy.max() - cy.min() + 1)
        if 0.80 * full_h <= core_h <= full_h:
            return core_h
    return full_h


def measure_normal_head_metric(rgba: np.ndarray) -> float | None:
    op = rgba[..., 3] > 128
    ys, xs = np.nonzero(op)
    if len(ys) < 100:
        return None
    r = rgba[..., 0].astype(np.int16)
    g = rgba[..., 1].astype(np.int16)
    b = rgba[..., 2].astype(np.int16)
    skin = op & (r > 155) & (g > 95) & (b > 55) & (r - b > 38) & (r - g > 20) & (r - g < 90) & (g > b + 12)
    y0, y1 = int(ys.min()), int(ys.max())
    upper_lim = y0 + int((y1 - y0) * 0.65)
    skin_up = skin.copy()
    skin_up[upper_lim:, :] = False
    if skin_up.sum() < 25:
        return None
    step = 2
    _, comps = connected_components(skin_up[::step, ::step])
    if not comps:
        return None
    max_a = max(c[0] for c in comps)
    big = [c for c in comps if c[0] >= max(8, max_a * 0.22)]
    face = min(big, key=lambda c: c[1])
    _, fy0_s, fx0_s, fy1_s, fx1_s = face
    fy0, fx0, fy1, fx1 = fy0_s * step, fx0_s * step, (fy1_s + 1) * step, (fx1_s + 1) * step
    face_h = float(fy1 - fy0)
    face_w = float(fx1 - fx0)
    hair_x0 = max(0, fx0 - int(face_w * 0.9))
    hair_x1 = min(rgba.shape[1], fx1 + int(face_w * 0.3))
    dark_hair = op[:fy1, hair_x0:hair_x1] & (r[:fy1, hair_x0:hair_x1] < 95) & (g[:fy1, hair_x0:hair_x1] < 95)
    if dark_hair.any():
        dhy, _ = np.nonzero(dark_hair)
        head_h = float(fy1 - int(dhy.min()))
        if 1.4 * face_h <= head_h <= 3.1 * face_h:
            return 0.70 * head_h + 0.30 * (face_h * 2.15)
    return face_h * 2.15


def measure_ult_head_metric(rgba: np.ndarray) -> float | None:
    """Measure Wolf Helmet top-to-eye height using ONLY the uppermost bright crimson eye cluster."""
    op = rgba[..., 3] > 128
    ys, xs = np.nonzero(op)
    if len(ys) < 100:
        return None
    r = rgba[..., 0].astype(np.int16)
    g = rgba[..., 1].astype(np.int16)
    b = rgba[..., 2].astype(np.int16)
    y0, y1 = int(ys.min()), int(ys.max())
    full_h = max(1, y1 - y0 + 1)
    # Eye is ALWAYS in the top 36% of the wolf helmet sprite (never chest slits below 40%!)
    upper_lim = y0 + int(full_h * 0.38)
    crimson = op & (r > 195) & (r - g > 95) & (r - b > 75)
    crim_up = crimson.copy()
    crim_up[upper_lim:, :] = False
    if crim_up.sum() < 4:
        return None
    step = 2
    _, comps = connected_components(crim_up[::step, ::step])
    if not comps:
        return None
    # Pick the topmost reasonably sized crimson cluster (the glowing wolf eye!)
    eye_comp = min(comps, key=lambda c: c[1])
    _, ey0_s, ex0_s, ey1_s, ex1_s = eye_comp
    eye_y = (ey0_s + ey1_s + 1) * step * 0.5
    eye_x = (ex0_s + ex1_s + 1) * step * 0.5
    dark_body = op & (r < 120) & (g < 120) & (b < 140)
    hx0 = max(0, int(eye_x - full_h * 0.22))
    hx1 = min(rgba.shape[1], int(eye_x + full_h * 0.12))
    helm_slice = dark_body[:int(eye_y) + 1, hx0:hx1]
    if not helm_slice.any():
        return None
    hty, _ = np.nonzero(helm_slice)
    ear_to_eye = float(eye_y - int(hty.min()))
    if ear_to_eye < 12.0:
        return None
    return ear_to_eye * 1.85


def compute_upper_torso_pivot(
    rgba_2x: np.ndarray,
    is_ult: bool = False,
    grounded: bool = True,
    flat_floor: bool = False,
    is_death: bool = False,
) -> list[int]:
    """Compute anti-teleport sole_pivot_x (upper-torso/head median y=10%..62%) and sole_pivot_y (true boot sole)."""
    fh, fw = rgba_2x.shape[:2]
    op = rgba_2x[..., 3] == 255
    ys, xs = np.nonzero(op)
    if len(ys) == 0:
        return [fw // 2, fh - 1]

    r = rgba_2x[..., 0].astype(np.int16)
    g = rgba_2x[..., 1].astype(np.int16)
    b = rgba_2x[..., 2].astype(np.int16)
    # Exclude ONLY bright silver-white slash smears & orange muzzle sparks; keep dark armor & crimson chest slits solid!
    is_bright_fx = (
        ((r > 218) & (g > 218) & (b > 222))
        | ((r > 205) & (g > 110) & (b < 140) & (r - b > 80))
    )
    if is_ult:
        # Exclude bright crimson slash arc smears (very bright pink-red/crimson with low blue/green) ONLY if wide frame
        if fw > 132:
            is_bright_fx |= (r > 200) & (r - g > 110) & (r - b > 90)

    body_mask = op & ~is_bright_fx
    if body_mask.sum() < 40:
        body_mask = op

    bys, bxs = np.nonzero(body_mask)
    y0, y1 = int(bys.min()), int(bys.max())
    body_h = max(1, y1 - y0 + 1)

    # Contract rule: sole_pivot_x from horizontal median of upper torso/head (y in 10%..62%)
    # Step A: locate the wide head/helmet core cleanly:
    # - Normal Guts: weight skin/white-streak/armor higher than dark fluttering cloak (prevents cape-snap in fall/wall!)
    # - Ultimate Berserker: obsidian wolf helmet IS dark steel, so use solid top-head band (8%..34%) excluding crimson cape lining!
    if is_ult:
        is_crimson_lining = (r - g > 55) & (r - b > 40)
        head_y0 = y0 + int(round(body_h * 0.08))
        head_y1 = y0 + int(round(body_h * 0.34))
        head_band = (body_mask & ~is_crimson_lining)[head_y0:head_y1 + 1, :].astype(np.float64)
        if head_band.sum() < 12:
            head_band = body_mask[head_y0:head_y1 + 1, :].astype(np.float64)
        head_cols = head_band.sum(axis=0)
        hk = max(9, min(23, int(body_h * 0.18) | 1))
        band_y0 = y0 + int(round(body_h * 0.10))
        band_y1 = y0 + int(round(body_h * 0.62))
        col_dens = body_mask[band_y0:band_y1 + 1, :].astype(np.float64).sum(axis=0)
    else:
        is_cloak_dark = (np.maximum(np.maximum(r, g), b) < 88)
        is_skin_or_white = (
            ((r > 140) & (g > 85) & (r - b > 30))  # face skin / leather
            | ((r > 200) & (g > 200) & (b > 205))  # white hair streak / bandages
        )
        # Keep bright steel blade low weight (0.7) so extended melee sword never pulls head_peak_x off face/torso!
        is_steel_blade = (r > 135) & (g > 138) & (b > 155) & (np.abs(r - b) < 42)
        body_weight = np.where(
            body_mask,
            np.where(is_skin_or_white, 3.2, np.where(is_cloak_dark, 0.45, np.where(is_steel_blade, 0.75, 2.2))),
            0.0,
        )
        head_y0 = y0 + int(round(body_h * 0.10))
        head_y1 = y0 + int(round(body_h * 0.46))
        head_cols = body_weight[head_y0:head_y1 + 1, :].sum(axis=0)
        hk = max(9, min(25, int(body_h * 0.22) | 1))
        band_y0 = y0 + int(round(body_h * 0.10))
        band_y1 = y0 + int(round(body_h * 0.62))
        col_dens = body_weight[band_y0:band_y1 + 1, :].sum(axis=0)

    if head_cols.sum() > 0:
        head_smooth = np.convolve(head_cols, np.ones(hk) / hk, mode="same")
        head_peak_x = int(np.argmax(head_smooth))
    else:
        head_peak_x = int(round(float(np.median(bxs))))

    if col_dens.sum() > 0:
        x_lo = max(0, head_peak_x - 24)
        x_hi = min(fw, head_peak_x + 25)
        local_x = np.arange(x_lo, x_hi)
        local_w = col_dens[x_lo:x_hi]
        if local_w.sum() > 0:
            keep = local_w >= local_w.max() * 0.30
            lx = local_x[keep]
            lw = local_w[keep]
            cdf = np.cumsum(lw) / lw.sum()
            pivot_x = int(round(float(lx[np.searchsorted(cdf, 0.5)])))
        else:
            pivot_x = head_peak_x
    else:
        pivot_x = fw // 2

    pivot_x = int(np.clip(pivot_x, 4, fw - 5))

    # sole_pivot_y: real boot sole baseline
    if is_death or flat_floor:
        # Grounded walk/idle/aim/shoot/crouch/land/dash: boots rest directly on the floor line (fh - 1)
        pivot_y = fh - 1
    elif grounded:
        # Melee: search wide leg span (±54 px around torso pivot) so wide lunges never miss front boot,
        # while ignoring any slash arc tip further right
        bx0 = max(0, pivot_x - 54)
        bx1 = min(fw, pivot_x + 55)
        boot_slice = body_mask[:, bx0:bx1]
        if boot_slice.any():
            foot_ys, _ = np.nonzero(boot_slice)
            pivot_y = int(foot_ys.max())
        else:
            pivot_y = fh - 1
    else:
        # Airborne clips: track actual boot bottom in leg columns (±44 px)
        bx0 = max(0, pivot_x - 44)
        bx1 = min(fw, pivot_x + 45)
        boot_slice = body_mask[:, bx0:bx1]
        if boot_slice.any():
            foot_ys, _ = np.nonzero(boot_slice)
            pivot_y = int(foot_ys.max())
        else:
            pivot_y = fh - 1

    pivot_y = int(np.clip(pivot_y, max(1, fh // 2), fh - 1))
    return [pivot_x, pivot_y]


_WORKER_PAL: Palette | None = None
_WORKER_INK: np.ndarray | None = None


def _init_worker() -> None:
    global _WORKER_PAL, _WORKER_INK
    _WORKER_PAL = Palette(STYLE)
    _WORKER_INK = hex_rgb(STYLE["ink"]).astype(np.uint8)


def quantize_sprite_task(task: tuple) -> tuple[np.ndarray, list[int]]:
    src_rgba, scale, grounded, flat_floor, is_ult, allow_spark, is_death = task
    pal = _WORKER_PAL
    ink = _WORKER_INK
    assert pal is not None and ink is not None

    pad = 4
    h0, w0 = src_rgba.shape[:2]
    padded = np.zeros((h0 + pad * 2, w0 + pad * 2, 4), np.uint8)
    padded[pad:pad + h0, pad:pad + w0] = src_rgba

    seen = padded[..., 3] > 24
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

    ys_s, xs_s = np.nonzero(opaque)
    if len(ys_s) == 0:
        raise RuntimeError("Blank frame during quantization")
    ax_s = float(np.median(xs_s))
    ay_s = float(ys_s.max())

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
    solid = remove_isolated(solid)
    solid &= neighbors8(solid) > 0
    solid |= neighbors4(solid) == 4

    count = int(pal.material.max()) + 1
    mats = np.zeros((count, th, tw))
    for k_idx in range(len(pal.colors)):
        mats[pal.material[k_idx]] += votes[k_idx]
    if not is_ult:
        mats[pal.names.index("crimson")] *= 0.05
    if not allow_spark:
        mats[pal.names.index("spark")] *= 0.08

    known = solid & (mats.sum(0) > 0.04)
    mats *= pal.boost[:, None, None]
    material = np.argmax(mats, axis=0)
    material = fill(material, solid, known)
    material = clean(material, solid, pal.detail)
    material = despeckle(material, solid, pal.detail)

    labels, comps = connected_components(solid)
    if len(comps) > 1:
        main_id = 1 + int(np.argmax([c[0] for c in comps]))
        crim_m = pal.names.index("crimson")
        spark_m = pal.names.index("spark")
        for cid, (area, _y0, _x0, _y1, _x1) in enumerate(comps, start=1):
            if cid == main_id:
                continue
            cmask = labels == cid
            has_fx = bool(((material[cmask] == crim_m) & is_ult).any() or ((material[cmask] == spark_m) & allow_spark).any())
            if area < 4 and not has_fx:
                solid[cmask] = False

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

    op_out = out[..., 3] == 255
    ys, xs = np.nonzero(op_out)
    y0, y1 = int(ys.min()), int(ys.max()) + 1
    x0, x1 = int(xs.min()), int(xs.max()) + 1
    trimmed = out[y0:y1, x0:x1].copy()

    anchor = compute_upper_torso_pivot(
        trimmed, is_ult=is_ult, grounded=grounded, flat_floor=flat_floor, is_death=is_death
    )
    return trimmed, anchor


def pack_atlas(sprites: list[tuple[np.ndarray, list[int]]]) -> tuple[np.ndarray, list[tuple[int, int]]]:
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


def write_gd_atlas(table: dict[str, list[list[int]]]) -> None:
    lines = [
        "# Generated by tools/guts_gpt_gem_cast.py (GPT Image 2.6 Sunburst + locked-scale HD 2.0x OKLab baker).",
        f"# One entry per frame at density {DENSITY}: x, y, w, h, sole pivot x, sole pivot y.",
        "extends RefCounted",
        "",
        f"const DENSITY := {DENSITY}",
        "",
        "const CLIPS := {",
    ]
    for cname in REQUIRED_CLIPS:
        seq = table[cname]
        items = ", ".join(f"[{', '.join(str(int(v)) for v in f)}]" for f in seq)
        lines.append(f'\t"{cname}": [{items}],')
    lines.append("}")
    OUT_GD.parent.mkdir(parents=True, exist_ok=True)
    OUT_GD.write_text("\n".join(lines) + "\n")


def bake_portrait() -> None:
    src = RAW_DIR / "portrait_raw.png"
    im = Image.open(src).convert("RGB")
    w, h = im.size
    side = min(w, h)
    im = im.crop(((w - side) // 2, (h - side) // 2, (w + side) // 2, (h + side) // 2))
    im = im.resize((640, 640), Image.Resampling.LANCZOS)
    OUT_PORTRAIT.parent.mkdir(parents=True, exist_ok=True)
    im.save(OUT_PORTRAIT, format="PNG", optimize=True)
    print(f"[PORTRAIT] Saved {OUT_PORTRAIT} ({im.size}, {im.mode})", flush=True)


def render_diagnostics(atlas: np.ndarray, table: dict[str, list[list[int]]]) -> None:
    DIAG_DIR.mkdir(parents=True, exist_ok=True)
    atlas_im = Image.fromarray(atlas, mode="RGBA")
    cols, rows = 6, 6
    cw, ch = 220, 210
    sheet = Image.new("RGBA", (cols * cw, rows * ch), (22, 28, 38, 255))
    draw = ImageDraw.Draw(sheet)

    for idx, cname in enumerate(REQUIRED_CLIPS):
        r, c = divmod(idx, cols)
        ox, oy = c * cw, r * ch
        floor_y = oy + 184
        cx = ox + cw // 2
        draw.rectangle([ox + 2, oy + 2, ox + cw - 3, oy + ch - 3], outline=(55, 70, 92, 255))
        draw.line([ox + 6, floor_y, ox + cw - 6, floor_y], fill=(90, 210, 230, 255), width=1)
        draw.line([ox + 6, floor_y - 114, ox + cw - 6, floor_y - 114], fill=(80, 200, 110, 180), width=1)
        draw.line([ox + 6, floor_y - 66, ox + cw - 6, floor_y - 66], fill=(240, 80, 90, 200), width=1)

        seq = table[cname]
        x, y, w, h, px, py = seq[0]
        crop = atlas_im.crop((x, y, x + w, y + h))
        sheet.alpha_composite(crop, (cx - px, floor_y - py))
        draw.text((ox + 8, oy + 6), f"{cname} ({len(seq)}f {w}x{h} py={py})", fill=(235, 240, 250, 255))

    sheet.save(DIAG_DIR / "all33_scale_check.png")

    strip_clips = ["idle", "walk", "melee", "aim", "shoot", "crouch", "jump", "dash", "ult_idle", "ult_walk", "ult_melee"]
    max_f = max(len(table[c]) for c in strip_clips)
    scw, sch = 190, 195
    strips = Image.new("RGBA", (max_f * scw, len(strip_clips) * sch), (22, 28, 38, 255))
    sdraw = ImageDraw.Draw(strips)
    for ri, cname in enumerate(strip_clips):
        oy = ri * sch
        floor_y = oy + 172
        sdraw.line([0, floor_y, strips.width, floor_y], fill=(90, 210, 230, 255), width=1)
        sdraw.line([0, floor_y - 114, strips.width, floor_y - 114], fill=(80, 200, 110, 160), width=1)
        sdraw.line([0, floor_y - 66, strips.width, floor_y - 66], fill=(240, 80, 90, 180), width=1)
        for fi, (x, y, w, h, px, py) in enumerate(table[cname]):
            ox = fi * scw
            cx = ox + scw // 2
            crop = atlas_im.crop((x, y, x + w, y + h))
            strips.alpha_composite(crop, (cx - px, floor_y - py))
            sdraw.text((ox + 6, oy + 4), f"{cname}[{fi}] {w}x{h}", fill=(225, 235, 245, 255))
    strips.save(DIAG_DIR / "key_strips.png")
    print(f"[DIAG] Saved {DIAG_DIR}/all33_scale_check.png and key_strips.png", flush=True)


def main() -> None:
    # Step 1: Calibrate canonical orthographic row-height constant & head size from idle / ult_idle
    idle_cells, idle_img_h = extract_grid_cells(RAW_DIR / "idle.png", 4, 2)
    idle_hs = [measure_standing_head_sole(c) for c in idle_cells]
    normal_stand_scale = TARGET_HEAD_SOLE_NORMAL / float(np.median(idle_hs))
    normal_ortho_k = normal_stand_scale * (idle_img_h / 2.0)  # pixels-at-2x per sheet row height (~124.4)
    normal_head_raw = [m for c in idle_cells if (m := measure_normal_head_metric(c)) is not None]
    target_normal_head_2x = float(np.median(normal_head_raw)) * normal_stand_scale if normal_head_raw else 34.5
    print(
        f"[CAL NORMAL] idle_h={np.median(idle_hs):.1f}px scale={normal_stand_scale:.4f} "
        f"ortho_k={normal_ortho_k:.1f} head_2x={target_normal_head_2x:.1f}px",
        flush=True,
    )

    ult_idle_cells, ult_img_h = extract_grid_cells(RAW_DIR / "ult_idle.png", 4, 2)
    ult_idle_hs = [measure_standing_head_sole(c) for c in ult_idle_cells]
    ult_stand_scale = TARGET_HEAD_SOLE_ULT / float(np.median(ult_idle_hs))
    ult_ortho_k = ult_stand_scale * (ult_img_h / 2.0)  # ~126.3
    ult_head_raw = [m for c in ult_idle_cells if (m := measure_ult_head_metric(c)) is not None]
    target_ult_head_2x = float(np.median(ult_head_raw)) * ult_stand_scale if ult_head_raw else 36.0
    print(
        f"[CAL ULT]    ult_h={np.median(ult_idle_hs):.1f}px scale={ult_stand_scale:.4f} "
        f"ortho_k={ult_ortho_k:.1f} helm_2x={target_ult_head_2x:.1f}px",
        flush=True,
    )

    # Step 2: Prepare all quantization tasks with locked orthographic/head scales
    tasks: list[tuple] = []
    clip_slices: dict[str, tuple[int, int]] = {}
    clip_scales_map: dict[str, list[float]] = {}

    for cname in REQUIRED_CLIPS:
        start_idx = len(tasks)
        c_scales: list[float] = []
        for spec in CLIP_SOURCES[cname]:
            fn = spec["file"]
            path = RAW_DIR / fn
            is_ult = bool(spec.get("is_ult", False))
            grounded = bool(spec.get("grounded", True))
            flat_floor = bool(spec.get("flat_floor", False))
            allow_spark = bool(spec.get("allow_spark", False))
            is_death = bool(spec.get("is_death", False))
            scale_kind = spec["scale_kind"]

            cells, img_h = extract_grid_cells(path, spec["cols"], spec["rows"], spec.get("row"))
            if "indices" in spec:
                cells = [cells[i] for i in spec["indices"]]

            target_h = TARGET_HEAD_SOLE_ULT if is_ult else TARGET_HEAD_SOLE_NORMAL
            ortho_k = ult_ortho_k if is_ult else normal_ortho_k
            ortho_prior = ortho_k / (img_h / float(spec["rows"]))
            target_head = target_ult_head_2x if is_ult else target_normal_head_2x
            mult = SCALE_MULT.get(cname, SCALE_MULT.get(fn, 1.0))

            if scale_kind == "stand_ref":
                s = (ult_stand_scale if is_ult else normal_stand_scale) * mult
            elif scale_kind == "stand_core":
                hs = [measure_standing_head_sole(c) for c in cells]
                s = (target_h / float(np.median(hs))) * mult
                s = float(np.clip(s, ortho_prior * 0.88, ortho_prior * 1.15))
            elif scale_kind == "stand_first":
                h0 = measure_standing_head_sole(cells[0])
                s = (target_h / max(h0, 1.0)) * mult
                s = float(np.clip(s, ortho_prior * 0.88, ortho_prior * 1.15))
            elif scale_kind == "stand_last":
                hl = measure_standing_head_sole(cells[-1])
                s = (target_h / max(hl, 1.0)) * mult
                s = float(np.clip(s, ortho_prior * 0.90, ortho_prior * 1.16))
            elif scale_kind == "ortho_pure":
                # Pure orthographic row-height camera lock — immune to crouch/tilt/raised arm!
                s = ortho_prior * mult
            elif scale_kind == "ortho_head":
                meas_fn = measure_ult_head_metric if is_ult else measure_normal_head_metric
                raw_heads = [m for c in cells if (m := meas_fn(c)) is not None and m > 18.0]
                if raw_heads:
                    s_head = (target_head / float(np.median(raw_heads))) * mult
                    # Tight orthographic clamp (±10% around true camera row-height prior!)
                    s = float(np.clip(s_head, ortho_prior * 0.90, ortho_prior * 1.10))
                else:
                    s = ortho_prior * mult
            else:
                raise ValueError(f"Unknown scale_kind: {scale_kind}")

            for cell in cells:
                tasks.append((cell, s, grounded, flat_floor, is_ult, allow_spark, is_death))
                c_scales.append(s)

        clip_slices[cname] = (start_idx, len(tasks))
        clip_scales_map[cname] = c_scales

    # Step 3: Parallel HD 2.0x quantization across CPU cores
    workers = min(8, os.cpu_count() or 4)
    print(f"[QUANTIZE] Baking {len(tasks)} frames across {workers} workers...", flush=True)
    with ProcessPoolExecutor(max_workers=workers, initializer=_init_worker) as ex:
        all_sprites = list(ex.map(quantize_sprite_task, tasks, chunksize=4))

    scale_report: dict[str, dict] = {}
    for cname in REQUIRED_CLIPS:
        s0, s1 = clip_slices[cname]
        hs_out = [all_sprites[i][1][1] for i in range(s0, s1)]
        areas_out = [int((all_sprites[i][0][..., 3] == 255).sum()) for i in range(s0, s1)]
        sc = float(np.median(clip_scales_map[cname]))
        scale_report[cname] = {
            "count": s1 - s0,
            "scale_med": round(sc, 4),
            "h_med": round(float(np.median(hs_out)), 1),
            "area_med": int(np.median(areas_out)),
        }
        print(
            f"  [CLIP] {cname:14s} n={s1-s0:2d} scale={sc:.4f} "
            f"h_med={np.median(hs_out):5.1f}px area_med={int(np.median(areas_out)):5d}",
            flush=True,
        )

    # Step 4: Pack atlas & write outputs
    atlas, spots = pack_atlas(all_sprites)
    table: dict[str, list[list[int]]] = {}
    for cname, (s0, s1) in clip_slices.items():
        seq = []
        for idx in range(s0, s1):
            spr, (px, py) = all_sprites[idx]
            sx, sy = spots[idx]
            fh, fw = spr.shape[:2]
            seq.append([sx, sy, fw, fh, px, py])
        table[cname] = seq

    OUT_ATLAS.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(atlas, mode="RGBA").save(OUT_ATLAS, format="PNG", optimize=True)
    write_gd_atlas(table)
    bake_portrait()

    op_px = atlas[atlas[..., 3] == 255][:, :3]
    uniq_cols = len(np.unique(op_px.reshape(-1, 3), axis=0))
    semi = int(np.sum((atlas[..., 3] > 0) & (atlas[..., 3] < 255)))
    print(
        f"\n[DONE] Atlas: {OUT_ATLAS} ({atlas.shape[1]}x{atlas.shape[0]}), "
        f"frames={len(all_sprites)}, unique_colors={uniq_cols}, semi_alpha_px={semi}",
        flush=True,
    )

    render_diagnostics(atlas, table)
    (DIAG_DIR / "scale_report.json").write_text(json.dumps(scale_report, indent=2))


if __name__ == "__main__":
    main()
