#!/usr/bin/env python3
"""Bake Guts (Video2Sprite · slug = vid2spr) as HD 2.0x pixel art from Google Flow Veo 3.1 Lite videos.

Pipeline:
  1. Stage A (video2spritesheet-compatible chroma matting):
     Reads 1280x720 Veo 3.1 Lite MP4 clips recorded on pure #00FF00 green screen,
     performs chroma-key + fringe erosion + aggressive green despill + connected-component
     dust/speck removal (preserving bright weapon FX when enabled), and writes
     intermediate/<clip>/bounds.json metadata matching bensanmorris/video2spritesheet.
  2. Stage B (motion-adaptive & periodic-loop frame extraction):
     Selects strictly unique real video frames for all 33 required clips (16f for walk/ult_walk,
     10f for idle/ult_idle/melee/ult_melee/death, 6-9f for shoot/jump/fall/crouch/dash/air_dash,
     4-6f for aim*/shoot*/land/wall).
  3. HD 2.0x Pixel Art Quantization (cast_px.py OKLab material-aware pipeline):
     Locks standing head-to-sole height to ~114 px (matching Mizu's 111 px chunky 3.5-head mass),
     maps onto a cohesive 25-color Mizu-harmonized palette in OKLab space, denoises & despeckles,
     draws a crisp 1px solid #0d0a12 outline with strictly binary alpha (0/255), and locks
     sole_pivot_x / sole_pivot_y to eliminate horizontal jitter and vertical floor drift.
  4. Outputs:
     - game/dev/cast/knight_guts_vid2spr.png
     - game/dev/cast/guts_vid2spr_atlas.gd (density = 2.0, 33 clips)
     - /home/lho/relatorios/guts-lab-20261217/vid2spr/{comparativo-mizu.png,ciclos.png,preview.gif}

Usage:
    .local/guts-lab/vid2spr/venv/bin/python tools/guts_vid2spr_cast.py
"""

from __future__ import annotations

import json
import math
import re
import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
WORK = ROOT / ".local/guts-lab/vid2spr"
VIDEOS_DIR = WORK / "videos"
V2S_REPO = WORK / "video2spritesheet"
V2S_INTERMEDIATE = V2S_REPO / "intermediate"

OUT_PNG = ROOT / "game/dev/cast/knight_guts_vid2spr.png"
OUT_GD = ROOT / "game/dev/cast/guts_vid2spr_atlas.gd"
MIZU_PNG = ROOT / "game/art/cast_px/mizu.png"
MIZU_ATLAS_GD = ROOT / "game/art/cast_px/atlas.gd"
PROOF_DIR = Path("/home/lho/relatorios/guts-lab-20261217/vid2spr")

DENSITY = 2.0
SHEET_WIDTH = 2048
PAD = 2

# Anchor standing head-to-sole height in 1280x720 Veo videos is exactly 400 px (y=160..559).
# Target standing head-to-sole height = 114 px (Mizu = 111 px, contract = 110..118 px).
ANCHOR_H_720P = 400.0
TARGET_H_PX = 114.0
SCALE = TARGET_H_PX / ANCHOR_H_720P  # 0.285
ANCHOR_CX_720P = 640.0

COVERAGE = 0.42
BRIDGE = 0.18
LINE_WEIGHT = 0.32
INK_HEX = "0d0a12"

# Cohesive 25-color Mizu-harmonized palette in OKLab space (+ 1px #0d0a12 ink = 26 total colors).
# Skin, cloth/white, and leather ramps intentionally share exact Mizu hex tones for seamless arena cohesion.
MATERIALS = [
    ("cape", 0.96, False, [
        ("14121c", ["0b0910", "14121c", "181622"]),
        ("201e2e", ["1e1c2a", "252334"]),
        ("333146", ["2f2d40", "3b384e"]),
    ]),
    ("armor", 1.05, False, [
        ("1e2230", ["1c202c", "222736"]),
        ("353b4f", ["32384a", "3d445a"]),
        ("545c73", ["4d556b", "5f6880"]),
        ("7d869e", ["727b92", "8a94ad"]),
    ]),
    ("steel", 1.12, False, [
        ("434754", ["3e424e", "4c505e"]),
        ("6e7385", ["64697a", "797e91"]),
        ("a3a9ba", ["949bad", "b0b6c7"]),
        ("d2d7e3", ["c6ccd9", "dce0eb"]),
    ]),
    ("leather", 1.15, False, [
        ("4d2518", ["3c2016", "562c1e", "48281c"]),
        ("7d4429", ["6a3622", "7c442a", "8a4e32"]),
        ("b87144", ["9c5d3a", "b06c42"]),
    ]),
    ("skin", 1.55, False, [
        ("9c5a44", ["965540", "ab6750"]),
        ("cf8b66", ["c6825e", "d89670"]),
        ("f0bb91", ["e3ad84", "f4c59e"]),
    ]),
    ("white", 1.40, True, [
        ("99a9ba", ["98a6b6", "abb7c4"]),
        ("d2dfe8", ["c7d4df", "dde7ef"]),
        ("f2f7fa", ["eef4f8", "ffffff"]),
    ]),
    ("crimson", 1.70, True, [
        ("7a101d", ["660c16", "8c1422"]),
        ("cc1e2d", ["b81826", "dc2434"]),
        ("ff4842", ["f53a36", "ff5c4d"]),
    ]),
    ("spark", 1.65, True, [
        ("f29a2e", ["e87d1e", "f59e30"]),
        ("ffe07a", ["ffd25c", "fff0a8"]),
    ]),
]

# Grounded clips pin sole_pivot_y strictly to the bottom boot line.
GROUNDED_CLIPS = {
    "idle", "walk", "melee", "shoot", "aim",
    "aim_high", "shoot_high", "aim_up", "shoot_up",
    "aim_low", "shoot_low", "aim_down", "shoot_down",
    "land", "crouch", "dash", "death",
    "ult_idle", "ult_walk", "ult_melee", "ult_land", "ult_crouch", "ult_dash",
}

# Clips that intentionally carry detached bright FX (muzzle blasts / bolts / dash flame wake).
FX_CLIPS = {
    "shoot", "shoot_high", "shoot_up", "shoot_low", "shoot_down",
    "ult_dash",
}

# Clips allowed to use bright crimson (Berserker eyes/veins/blade) & spark colors.
# Non-FX base clips disable crimson/spark anchors so skin/leather never accidentally snaps to red.
CRIMSON_CLIPS = {
    "ult_idle", "ult_walk", "ult_melee", "ult_air_melee",
    "ult_jump", "ult_fall", "ult_land", "ult_crouch",
    "ult_wall", "ult_dash", "ult_air_dash",
    "death",
}


def hex_rgb(code: str) -> np.ndarray:
    return np.array([int(code[i:i + 2], 16) for i in (0, 2, 4)], dtype=np.float64)


def oklab(rgb: np.ndarray) -> np.ndarray:
    c = np.clip(rgb / 255.0, 0.0, 1.0)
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
    def __init__(self, materials: list, allow_crimson: bool = True, allow_spark: bool = True):
        self.colors = []
        self.material = []
        self.boost = []
        self.detail = []
        self.names = []
        anchors, owners = [], []
        for name, boost, detail, shades in materials:
            if name == "crimson" and not allow_crimson:
                continue
            if name == "spark" and not allow_spark:
                continue
            m = len(self.names)
            self.names.append(name)
            self.boost.append(boost)
            self.detail.append(detail)
            for out, sources in shades:
                for code in sources:
                    anchors.append(hex_rgb(code))
                    owners.append(len(self.colors))
                self.colors.append(hex_rgb(out))
                self.material.append(m)
        self.colors = np.array(self.colors, dtype=np.float64)
        self.tone = oklab(self.colors)[:, 0]
        self.material = np.array(self.material, dtype=int)
        self.boost = np.array(self.boost, dtype=np.float64)
        self.detail = np.array(self.detail, dtype=bool)
        self.anchors = oklab(np.array(anchors, dtype=np.float64))
        self.owners = np.array(owners, dtype=int)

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


def fill_unknown(pick: np.ndarray, solid: np.ndarray, known: np.ndarray) -> np.ndarray:
    pick = pick.copy()
    known = known & solid
    h, w = pick.shape
    for _ in range(6):
        todo = np.argwhere(solid & ~known)
        if not len(todo):
            break
        done = []
        for j, i in todo:
            around = [pick[j + dy, i + dx] for dy in (-1, 0, 1) for dx in (-1, 0, 1)
                      if 0 <= j + dy < h and 0 <= i + dx < w and known[j + dy, i + dx]]
            if around:
                values, counts = np.unique(around, return_counts=True)
                pick[j, i] = values[np.argmax(counts)]
                done.append((j, i))
        for j, i in done:
            known[j, i] = True
    return pick


def clean_map(pick: np.ndarray, solid: np.ndarray, detail: np.ndarray, same=None) -> np.ndarray:
    h, w = pick.shape
    result = pick.copy()
    for j, i in np.argwhere(solid):
        val = pick[j, i]
        if detail[val]:
            continue
        around = [pick[j + dy, i + dx] for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1))
                  if 0 <= j + dy < h and 0 <= i + dx < w and solid[j + dy, i + dx]]
        if len(around) < 3 or val in around:
            continue
        values, counts = np.unique(around, return_counts=True)
        best = values[np.argmax(counts)]
        if counts.max() >= 3 and (same is None or same[best] == same[val]):
            result[j, i] = best
    return result


def despeckle_map(pick: np.ndarray, solid: np.ndarray, detail: np.ndarray) -> np.ndarray:
    h, w = pick.shape
    result = pick.copy()
    for j, i in np.argwhere(solid):
        val = pick[j, i]
        if detail[val]:
            continue
        around = [pick[j + dy, i + dx] for dy in (-1, 0, 1) for dx in (-1, 0, 1)
                  if (dy or dx) and 0 <= j + dy < h and 0 <= i + dx < w and solid[j + dy, i + dx]]
        if len(around) >= 4 and val not in around:
            result[j, i] = max(set(around), key=around.count)
    return result


# ---------- Stage A: video2spritesheet chroma matting & despill ----------

def matte_green_frame(bgr: np.ndarray, keep_fx: bool = False) -> np.ndarray:
    """Extract clean RGBA sprite from 1280x720 pure #00FF00 Veo video frame."""
    b = bgr[:, :, 0].astype(np.int16)
    g = bgr[:, :, 1].astype(np.int16)
    r = bgr[:, :, 2].astype(np.int16)
    max_rb = np.maximum(r, b)
    green_excess = g - max_rb

    # Background is strongly green-dominant.
    is_bg = (g > 95) & (green_excess > 34)
    # Also strip very pale greenish halo fringes (H.264 blur at #00FF00 boundary).
    is_bg |= (g > 140) & (green_excess > 24) & (r < 120) & (b < 120)

    fg = (~is_bg).astype(np.uint8) * 255

    # Erode 1px on 720p mask to trim H.264 chroma compression halo cleanly.
    kernel = np.ones((3, 3), np.uint8)
    fg = cv2.erode(fg, kernel, iterations=1)
    # Keep tiny holes closed.
    fg = cv2.morphologyEx(fg, cv2.MORPH_CLOSE, kernel, iterations=1)

    # Connected component filtering: keep main character body (+ bright warm FX if enabled).
    num_l, labels, stats, centroids = cv2.connectedComponentsWithStats(fg, connectivity=8)
    if num_l <= 1:
        return np.zeros((bgr.shape[0], bgr.shape[1], 4), dtype=np.uint8)

    areas = stats[1:, cv2.CC_STAT_AREA]
    main_idx = int(np.argmax(areas)) + 1
    mx, my = centroids[main_idx]
    main_area = stats[main_idx, cv2.CC_STAT_AREA]

    clean_fg = np.zeros_like(fg)
    clean_fg[labels == main_idx] = 255

    for lbl in range(1, num_l):
        if lbl == main_idx:
            continue
        area = stats[lbl, cv2.CC_STAT_AREA]
        if area < 45:
            continue
        cx, cy = centroids[lbl]
        dist = math.hypot(cx - mx, cy - my)
        if dist > 420:
            continue
        comp_mask = labels == lbl
        mean_r = float(r[comp_mask].mean())
        mean_g = float(g[comp_mask].mean())
        mean_b = float(b[comp_mask].mean())
        # Keep large detached cape/sword fragments (>= 4% of main area)
        if area >= max(350, main_area * 0.04) and mean_r < 140:
            clean_fg[comp_mask] = 255
        # Keep bright warm orange/yellow muzzle flashes or dash flame wake when keep_fx=True
        elif keep_fx and (mean_r > 155 and mean_r - mean_b > 55 and area >= 50):
            clean_fg[comp_mask] = 255

    # Remove dust puffs on the ground in jump/land videos (light gray detached or low-saturation fringe blobs)
    rgb = cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB).astype(np.int16)
    # Aggressive green despill: Guts has zero green anywhere on his design!
    fg_bool = clean_fg > 0
    rgb_out = rgb.copy()
    spill = fg_bool & (rgb_out[:, :, 1] > np.maximum(rgb_out[:, :, 0], rgb_out[:, :, 2]) + 4)
    # Replace spilled green channel with average of R and B (slightly darkened on edges)
    rep_g = np.minimum(rgb_out[:, :, 1], np.maximum(rgb_out[:, :, 0], rgb_out[:, :, 2]))
    rgb_out[spill, 1] = rep_g[spill]

    # Also darken residual lime-tinted outer boundary pixels (within 2px of background)
    inner = cv2.erode(clean_fg, kernel, iterations=2) > 0
    rim_band = fg_bool & (~inner)
    lime_rim = rim_band & ((g - max_rb) > 10)
    rgb_out[lime_rim] = (rgb_out[lime_rim] * 0.55).astype(np.int16)

    rgba = np.zeros((bgr.shape[0], bgr.shape[1], 4), dtype=np.uint8)
    rgba[:, :, :3] = np.clip(rgb_out, 0, 255).astype(np.uint8)
    rgba[:, :, 3] = clean_fg
    return rgba


def load_video_frames(mp4_path: Path) -> list[np.ndarray]:
    cap = cv2.VideoCapture(str(mp4_path))
    frames = []
    while True:
        ok, bgr = cap.read()
        if not ok:
            break
        frames.append(bgr)
    cap.release()
    if not frames:
        raise RuntimeError(f"Failed to read any frames from {mp4_path}")
    return frames


def find_best_loop_indices(frames_rgba: list[np.ndarray], f_start: int, f_end: int,
                           n_out: int, min_period: int = 20, max_period: int = 44) -> list[int]:
    """Find the most seamless periodic cycle inside [f_start, f_end] and sample n_out unique frames."""
    # Downsample alpha masks for fast periodic matching
    masks = []
    for f in range(f_start, f_end + 1):
        a = frames_rgba[f][:, :, 3]
        small = cv2.resize(a, (128, 72), interpolation=cv2.INTER_AREA).astype(np.float32) / 255.0
        masks.append(small)
    L = len(masks)
    best_score = 1e9
    best_pair = (0, min(L - 1, max(n_out + 2, 28)))
    for i in range(0, L - min_period - 2, 2):
        for p in range(min_period, min(max_period + 1, L - i - 1)):
            # Compare window of 3 frames around loop seam for velocity continuity
            d0 = float(np.mean(np.abs(masks[i] - masks[i + p])))
            d1 = float(np.mean(np.abs(masks[i + 1] - masks[min(L - 1, i + p + 1)])))
            # Ensure actual motion inside the cycle (avoid static pauses)
            mid = masks[i + p // 2]
            motion = float(np.mean(np.abs(masks[i] - mid)))
            if motion < 0.015:
                continue
            score = d0 + d1 - 0.12 * motion
            if score < best_score:
                best_score = score
                best_pair = (i, i + p)

    lo, hi = best_pair
    # Sample n_out strictly distinct frames across [lo, hi - 1] (excluding duplicate seam endpoint)
    raw_idxs = np.linspace(f_start + lo, f_start + hi - 1, n_out)
    idxs = []
    used = set()
    for val in raw_idxs:
        cand = int(round(val))
        while cand in used and cand < f_end:
            cand += 1
        while cand in used and cand > f_start:
            cand -= 1
        used.add(cand)
        idxs.append(cand)
    return sorted(idxs)


def pick_motion_spaced_indices(frames_rgba: list[np.ndarray], f_start: int, f_end: int, n_out: int) -> list[int]:
    """Select n_out strictly unique frames spaced evenly by cumulative motion energy."""
    masks = []
    for f in range(f_start, f_end + 1):
        a = frames_rgba[f][:, :, 3]
        small = cv2.resize(a, (128, 72), interpolation=cv2.INTER_AREA).astype(np.float32) / 255.0
        masks.append(small)
    cum = [0.0]
    for i in range(1, len(masks)):
        d = float(np.mean(np.abs(masks[i] - masks[i - 1])))
        cum.append(cum[-1] + max(d, 1e-4))
    total = cum[-1]
    targets = np.linspace(0.0, total, n_out)
    idxs = []
    used = set()
    for t in targets:
        best_i = int(np.argmin([abs(c - t) for c in cum]))
        cand = f_start + best_i
        # Guarantee strictly unique indices
        step = 1
        while cand in used:
            if cand + step <= f_end and (cand + step) not in used:
                cand = cand + step
                break
            if cand - step >= f_start and (cand - step) not in used:
                cand = cand - step
                break
            step += 1
        used.add(cand)
        idxs.append(cand)
    return sorted(idxs)


# ---------- Stage C: HD 2.0x cast_px.py-grade pixel art quantizer ----------

def quantize_sprite_hd(rgba_720: np.ndarray, pal: Palette, ink: np.ndarray,
                       grounded: bool, world_cx: float = ANCHOR_CX_720P) -> tuple[np.ndarray, list[int]]:
    """Downsample 720p matted RGBA to HD 2.0x pixel art with OKLab material palette + 1px #0d0a12 outline."""
    ys, xs = np.nonzero(rgba_720[:, :, 3] > 128)
    if len(xs) == 0:
        raise RuntimeError("Empty foreground frame!")

    # Compute lower-body boot center X for stable horizontal anchoring (immune to giant sword/cape swings)
    y_min, y_max = int(ys.min()), int(ys.max())
    x_min, x_max = int(xs.min()), int(xs.max())
    body_h = y_max - y_min + 1
    # Boots/lower legs occupy the bottom 28% of the character height
    low_mask = ys >= (y_max - int(body_h * 0.28))
    boot_cx = float(np.median(xs[low_mask])) if np.any(low_mask) else float(np.median(xs))
    # Blend world static camera center with boot centroid so grounded poses never jitter horizontally
    if grounded:
        ax_720 = 0.55 * boot_cx + 0.45 * world_cx
        # Clamp within reasonable horizontal offset from boot centroid
        ax_720 = float(np.clip(ax_720, boot_cx - 45.0, boot_cx + 45.0))
        ay_720 = float(y_max + 1)
    else:
        ax_720 = float(np.median(xs))
        ay_720 = float(y_max + 1)

    # Tight crop with 4px transparent margin
    pad = 4
    c_y0 = max(0, y_min - pad)
    c_y1 = min(rgba_720.shape[0], y_max + 1 + pad)
    c_x0 = max(0, x_min - pad)
    c_x1 = min(rgba_720.shape[1], x_max + 1 + pad)
    crop = rgba_720[c_y0:c_y1, c_x0:c_x1]
    h, w = crop.shape[:2]
    ax = ax_720 - c_x0
    ay = ay_720 - c_y0

    # Classify source pixels into coverage weight & palette index (cast_px.py prepare_layer)
    seen = crop[:, :, 3] > 0
    opaque = crop[:, :, 3] >= 128
    light = np.zeros((h, w), dtype=np.float64)
    light[seen] = oklab(crop[seen][:, :3].astype(np.float64))[:, 0]
    near = np.zeros_like(opaque)
    for dy in range(-2, 3):
        for dx in range(-2, 3):
            near |= np.roll(~opaque, (dy, dx), (0, 1))
    src_line = seen & near & (light < 0.14)
    weight = (crop[:, :, 3] / 255.0) * np.where(src_line, LINE_WEIGHT, 1.0)
    idx = np.full((h, w), -1, dtype=int)
    idx[seen & ~src_line] = pal.index(crop[seen & ~src_line][:, :3])

    # Destination HD 2.0x grid aligned on anchor phase
    sc = SCALE
    left = int(np.ceil(ax * sc)) + 1
    top = int(np.ceil(ay * sc)) + 1
    tw = left + int(np.ceil((w - ax) * sc)) + 1
    th = top + int(np.ceil((h - ay) * sc)) + 1

    wx = overlap(w, ax - left / sc, 1.0 / sc, tw)
    wy = overlap(h, ay - top / sc, 1.0 / sc, th)
    coverage = wy @ weight @ wx.T
    votes = np.zeros((len(pal.colors), th, tw), dtype=np.float64)
    for k in range(len(pal.colors)):
        m = weight * (idx == k)
        if m.any():
            votes[k] = wy @ m @ wx.T

    solid = coverage >= COVERAGE
    p = np.pad(solid, 1)
    bridge = (
        (p[1:-1, :-2] & p[1:-1, 2:]) |
        (p[:-2, 1:-1] & p[2:, 1:-1]) |
        (p[:-2, :-2] & p[2:, 2:]) |
        (p[:-2, 2:] & p[2:, :-2])
    )
    solid |= (coverage >= BRIDGE) & bridge
    solid &= neighbors8(solid) > 0
    solid |= neighbors4(solid) == 4

    count = int(pal.material.max()) + 1
    mats = np.zeros((count, th, tw), dtype=np.float64)
    for k in range(len(pal.colors)):
        mats[pal.material[k]] += votes[k]
    known = solid & (mats.sum(0) > 0.04)
    mats *= pal.boost[:, None, None]
    material = np.argmax(mats, axis=0)
    material = fill_unknown(material, solid, known)
    material = clean_map(material, solid, pal.detail)
    material = despeckle_map(material, solid, pal.detail)

    # Smooth tone within same material to produce clean pixel-art clusters
    tone = np.zeros((th, tw), dtype=np.float64)
    mass = np.zeros((th, tw), dtype=np.float64)
    for k in range(len(pal.colors)):
        v = votes[k] * (pal.material[k] == material)
        tone += v * pal.tone[k]
        mass += v

    pt, pm = np.pad(tone, 1), np.pad(mass, 1)
    pmat, psolid = np.pad(material, 1, constant_values=-1), np.pad(solid, 1)
    blur_t = np.zeros((th, tw), dtype=np.float64)
    blur_m = np.zeros((th, tw), dtype=np.float64)
    for dy in range(3):
        for dx in range(3):
            wt = (8.0, 1.0, 0.25)[abs(dy - 1) + abs(dx - 1)]
            same = (pmat[dy:dy + th, dx:dx + tw] == material) & psolid[dy:dy + th, dx:dx + tw]
            blur_t += wt * same * pt[dy:dy + th, dx:dx + tw]
            blur_m += wt * same * pm[dy:dy + th, dx:dx + tw]
    level = blur_t / np.maximum(blur_m, 1e-9)

    shade = np.zeros((th, tw), dtype=int)
    for m in range(count):
        own = np.nonzero(pal.material == m)[0]
        near_s = own[np.argmin(np.abs(level[..., None] - pal.tone[own]), axis=-1)]
        near_s = np.where(blur_m > 1e-6, near_s, own[len(own) // 2])
        shade = np.where(material == m, near_s, shade)
    shade = clean_map(shade, solid, pal.detail[pal.material], same=pal.material)

    # Draw crisp 1px #0d0a12 dark outline around every opaque pixel (strictly binary alpha 0/255)
    out = np.zeros((th + 2, tw + 2, 4), dtype=np.uint8)
    body = np.zeros((th + 2, tw + 2), dtype=bool)
    body[1:-1, 1:-1] = solid
    colors_idx = np.zeros((th + 2, tw + 2), dtype=int)
    colors_idx[1:-1, 1:-1] = shade
    outline = grow4(body) & ~body
    out[body, :3] = pal.colors[colors_idx[body]].astype(np.uint8)
    out[body, 3] = 255
    out[outline, :3] = ink.astype(np.uint8)
    out[outline, 3] = 255

    # Trim tightly to opaque bounding box
    oys, oxs = np.nonzero(out[:, :, 3] > 0)
    ty0, ty1 = int(oys.min()), int(oys.max()) + 1
    tx0, tx1 = int(oxs.min()), int(oxs.max()) + 1
    trimmed = out[ty0:ty1, tx0:tx1]
    out_ax = int(round(left + 1 - tx0))
    out_ax = max(0, min(trimmed.shape[1] - 1, out_ax))
    # Sole pivot Y rests directly on the bottom outline of the boots (same as Mizu ay = h - 1)
    out_ay = trimmed.shape[0] - 1
    return trimmed, [out_ax, out_ay]


# ---------- Clip specification (ALL 33 CLIPS from real Veo 3.1 Lite videos!) ----------

def build_clip_plan() -> dict[str, tuple]:
    """Map every required clip to (video_stem, selector_kind, selector_args)."""
    return {
        # Base Guts (22 clips)
        "idle":       ("v_idle_clean",   "motion", (10, 174, 10)),
        "walk":       ("v_walk",         "loop",   (46, 180, 16, 22, 42)),
        "melee":      ("v_melee",        "explicit", [58, 60, 62, 142, 145, 149, 154, 160, 168, 176]),
        "air_melee":  ("v_melee",        "explicit", [135, 137, 139, 141, 144, 147, 151, 156, 162]),
        "shoot":      ("v_shoot",        "explicit", [24, 28, 33, 38, 41, 45, 49, 53]),
        "aim":        ("v_shoot",        "explicit", [12, 16, 20, 114, 122]),
        "aim_high":   ("v_shoot_angles", "explicit", [53, 55, 57, 59]),
        "shoot_high": ("v_shoot_angles", "explicit", [56, 58, 60, 62, 64]),
        "aim_up":     ("v_shoot_angles", "explicit", [65, 67, 69, 71]),
        "shoot_up":   ("v_shoot_angles", "explicit", [66, 68, 70, 72, 74]),
        "aim_low":    ("v_shoot_angles", "explicit", [105, 108, 111, 125]),
        "shoot_low":  ("v_shoot_angles", "explicit", [114, 117, 120, 123, 127]),
        "aim_down":   ("v_shoot_angles", "explicit", [133, 138, 143, 148]),
        "shoot_down": ("v_shoot_angles", "explicit", [156, 160, 164, 168, 172]),
        "jump":       ("v_jump_crouch",  "explicit", [38, 43, 48, 53, 58, 63, 68]),
        "fall":       ("v_jump_crouch",  "explicit", [72, 77, 82, 87, 92, 97, 102]),
        "land":       ("v_jump_crouch",  "explicit", [107, 115, 134, 148, 162, 174]),
        "crouch":     ("v_jump_crouch",  "explicit", [10, 14, 18, 22, 26, 30, 34]),
        "wall":       ("v_dash_wall",    "explicit", [118, 125, 132, 140, 148, 156]),
        "dash":       ("v_dash_wall",    "explicit", [14, 21, 28, 35, 42, 49, 56]),
        "air_dash":   ("v_dash_wall",    "explicit", [66, 72, 78, 84, 90, 97, 104]),
        "death":      ("v_death",        "explicit", [18, 28, 40, 56, 72, 84, 96, 108, 120, 138]),
        # Berserker Armor Ultimate (11 clips)
        "ult_idle":      ("v_ult_idle_crouch", "explicit", [2, 6, 10, 14, 18, 22, 26, 80, 182, 188]),
        "ult_walk":      ("v_ult_walk",        "loop",     (44, 174, 16, 22, 42)),
        "ult_melee":     ("v_ult_melee",       "explicit", [30, 33, 36, 39, 42, 45, 48, 54, 66, 78]),
        "ult_air_melee": ("v_ult_melee",       "explicit", [147, 150, 153, 156, 159, 162, 165, 168, 171, 174]),
        "ult_jump":      ("v_ult_air_dash",    "explicit", [14, 17, 20, 23, 26, 29, 32]),
        "ult_fall":      ("v_ult_air_dash",    "explicit", [35, 38, 42, 46, 50, 54, 58]),
        "ult_land":      ("v_ult_idle_crouch", "explicit", [156, 162, 168, 173, 178, 184]),
        "ult_crouch":    ("v_ult_idle_crouch", "explicit", [100, 107, 114, 121, 128, 135, 142, 149]),
        "ult_wall":      ("v_ult_air_dash",    "explicit", [140, 145, 150, 155, 160, 166]),
        "ult_dash":      ("v_ult_air_dash",    "explicit", [64, 68, 72, 76, 82, 88, 94]),
        "ult_air_dash":  ("v_ult_air_dash",    "explicit", [96, 100, 104, 108, 114, 120, 128]),
    }


def pack_sprites(sprites: list[tuple[np.ndarray, list[int]]]) -> tuple[list[tuple[int, int]], int]:
    """Shelf packing sorted by height for compact atlas dimensions."""
    order = sorted(range(len(sprites)), key=lambda i: (-sprites[i][0].shape[0], -sprites[i][0].shape[1]))
    spots = [(0, 0)] * len(sprites)
    x = PAD
    y = PAD
    shelf = 0
    for idx in order:
        rgba = sprites[idx][0]
        h, w = rgba.shape[:2]
        if x + w + PAD > SHEET_WIDTH:
            x = PAD
            y += shelf + PAD
            shelf = 0
        spots[idx] = (x, y)
        x += w + PAD
        shelf = max(shelf, h)
    return spots, y + shelf + PAD


def write_atlas_gd(table: dict[str, list[list[int]]], path: Path) -> None:
    lines = [
        "# Generated by tools/guts_vid2spr_cast.py (Google Flow Veo 3.1 Lite + bensanmorris/video2spritesheet + HD 2.0x OKLab pixel art).",
        "# One entry per frame in HD 2.0x arena pixels: [x, y, w, h, sole_pivot_x, sole_pivot_y].",
        "extends RefCounted",
        "",
        f"const DENSITY := {DENSITY}",
        "",
        "const CLIPS := {",
    ]
    for clip_name, seq in table.items():
        entries = ", ".join("[" + ", ".join(str(int(v)) for v in f) + "]" for f in seq)
        lines.append(f'\t"{clip_name}": [{entries}],')
    lines.append("}")
    path.write_text("\n".join(lines) + "\n")


# ---------- Visual proofs (comparativo-mizu.png, ciclos.png, preview.gif) ----------

def load_mizu_clips() -> tuple[np.ndarray, dict[str, list[list[int]]]]:
    mizu_img = np.array(Image.open(MIZU_PNG).convert("RGBA"))
    clips: dict[str, list[list[int]]] = {}
    in_mizu = False
    clip = None
    for line in MIZU_ATLAS_GD.read_text().splitlines():
        if line.startswith('\t"mizu": {'):
            in_mizu = True
        elif in_mizu and line.startswith('\t},'):
            break
        elif in_mizu:
            if m := re.match(r'\t\t"(\w+)": \[', line):
                clip = m.group(1)
                clips[clip] = []
            elif clip and (m := re.match(r'\t\t\t\[([-\d, ]+)\],', line)):
                clips[clip].append([int(v) for v in m.group(1).split(",")])
    return mizu_img, clips


def load_own_atlas() -> tuple[np.ndarray, dict[str, list[list[int]]]]:
    atlas = np.array(Image.open(OUT_PNG).convert("RGBA"))
    table: dict[str, list[list[int]]] = {}
    for line in OUT_GD.read_text().splitlines():
        if m := re.match(r'\t"(\w+)": \[(.*)\],$', line):
            frames = re.findall(r'\[([-\d, ]+)\]', m.group(2))
            table[m.group(1)] = [[int(v) for v in f.split(",")] for f in frames]
    return atlas, table


def crop_frame(sheet: np.ndarray, f: list[int]) -> np.ndarray:
    x, y, w, h, _ax, _ay = f
    return sheet[y:y + h, x:x + w]


def paste_on_floor(canvas: np.ndarray, sprite: np.ndarray, cx: int, floor_y: int, ax: int, ay: int) -> None:
    sh, sw = sprite.shape[:2]
    x0 = cx - ax
    y0 = floor_y - ay
    ch, cw = canvas.shape[:2]
    sx0 = max(0, -x0)
    sy0 = max(0, -y0)
    dx0 = max(0, x0)
    dy0 = max(0, y0)
    bw = min(sw - sx0, cw - dx0)
    bh = min(sh - sy0, ch - dy0)
    if bw <= 0 or bh <= 0:
        return
    src = sprite[sy0:sy0 + bh, sx0:sx0 + bw]
    dst = canvas[dy0:dy0 + bh, dx0:dx0 + bw]
    mask = src[:, :, 3] > 0
    dst[mask] = src[mask]


def render_proofs(atlas: np.ndarray, table: dict[str, list[list[int]]]) -> None:
    PROOF_DIR.mkdir(parents=True, exist_ok=True)
    mizu_img, mizu_clips = load_mizu_clips()

    # 1. comparativo-mizu.png (1x top row + 3x nearest bottom row, shared floor baseline!)
    compare_items = [
        ("Mizu idle",   mizu_img, mizu_clips["idle"][0]),
        ("Mizu walk",   mizu_img, mizu_clips["walk"][2]),
        ("Guts idle",   atlas,    table["idle"][0]),
        ("Guts walk",   atlas,    table["walk"][3]),
        ("Guts melee",  atlas,    table["melee"][0]),
        ("Guts shoot",  atlas,    table["shoot"][0]),
        ("Guts ult",    atlas,    table["ult_idle"][0]),
        ("Guts u_walk", atlas,    table["ult_walk"][3]),
    ]
    cell_w = 185
    strip_h = 195
    floor_y = 165
    row1x = np.zeros((strip_h, cell_w * len(compare_items), 4), dtype=np.uint8)
    row1x[:, :] = (32, 40, 48, 255)
    row1x[floor_y:, :] = (58, 72, 68, 255)
    row1x[floor_y:floor_y + 1, :] = (160, 210, 195, 255)
    # Reference head-height guide line at Mizu's 111px height
    row1x[floor_y - 111:floor_y - 110, :] = (90, 130, 160, 255)
    for i, (_lbl, sheet, frame) in enumerate(compare_items):
        spr = crop_frame(sheet, frame)
        paste_on_floor(row1x, spr, i * cell_w + cell_w // 2, floor_y, frame[4], frame[5])

    im1x = Image.fromarray(row1x)
    # 3x nearest enlargement for pixel-level inspection
    im3x = im1x.resize((im1x.width * 3, im1x.height * 3), Image.NEAREST)
    # Compose combined canvas with labels (1x centered on top, 3x below)
    total_w = im3x.width
    total_h = 34 + im1x.height + 34 + im3x.height
    comp = Image.new("RGB", (total_w, total_h), (18, 22, 28))
    draw = ImageDraw.Draw(comp)
    draw.text((16, 10), "1x NATIVE HD 2.0x SCALE (floor line = cyan, Mizu 111px top guide = slate)", fill=(235, 240, 245))
    comp.paste(im1x.convert("RGB"), (0, 34))
    y3 = 34 + im1x.height
    draw.text((16, y3 + 10), "3x NEAREST PIXEL ART AUDIT — Mizu vs Guts (Video2Sprite · Veo 3.1 Lite + video2spritesheet + OKLab 1px #0d0a12)", fill=(255, 215, 130))
    comp.paste(im3x.convert("RGB"), (0, y3 + 34))
    for i, (lbl, _sh, f) in enumerate(compare_items):
        cx3 = i * cell_w * 3 + 18
        draw.text((cx3, y3 + 34 + im3x.height - 26), f"{lbl} ({f[2]}x{f[3]})", fill=(255, 255, 255))
    comp.save(PROOF_DIR / "comparativo-mizu.png", optimize=True)

    # 2. ciclos.png (ALL real frames of idle, walk, melee, shoot, dash, jump, death, ult_walk)
    cycle_clips = ["idle", "walk", "melee", "shoot", "dash", "jump", "death", "ult_walk"]
    max_cols = max(len(table[c]) for c in cycle_clips)
    cw, ch = 168, 168
    label_w = 135
    grid = Image.new("RGB", (label_w + max_cols * cw, len(cycle_clips) * ch + 36), (22, 26, 34))
    gdraw = ImageDraw.Draw(grid)
    gdraw.text((12, 10), "Guts (vid2spr) — TODOS os quadros reais extraidos de video Veo 3.1 Lite (1x native HD 2.0x)", fill=(255, 220, 140))
    for r, cname in enumerate(cycle_clips):
        seq = table[cname]
        ry = 36 + r * ch
        gdraw.rectangle([0, ry, grid.width, ry + ch - 1], outline=(48, 56, 68))
        gdraw.text((10, ry + ch // 2 - 12), f"{cname}\n({len(seq)}f reais)", fill=(230, 240, 250))
        row_arr = np.zeros((ch, max_cols * cw, 4), dtype=np.uint8)
        row_arr[:, :] = (30, 38, 46, 255)
        fy = ch - 18
        row_arr[fy:, :] = (56, 70, 66, 255)
        row_arr[fy:fy + 1, :] = (130, 190, 175, 255)
        for c, f in enumerate(seq):
            spr = crop_frame(atlas, f)
            paste_on_floor(row_arr, spr, c * cw + cw // 2, fy, f[4], f[5])
        grid.paste(Image.fromarray(row_arr).convert("RGB"), (label_w, ry))
        for c, f in enumerate(seq):
            gdraw.text((label_w + c * cw + 4, ry + 3), f"#{c} {f[2]}x{f[3]}", fill=(190, 210, 220))
    grid.save(PROOF_DIR / "ciclos.png", optimize=True)

    # 3. preview.gif (16 fps side-by-side animated GIF: Mizu vs Guts idle, walk, melee, shoot, ult_walk)
    gif_pairs = [
        ("IDLE",     "idle",     "idle",     20),
        ("WALK",     "walk",     "walk",     32),
        ("MELEE",    "melee",    "melee",    20),
        ("SHOOT",    "aim",      "shoot",    18),
        ("ULT WALK", "walk",     "ult_walk", 32),
    ]
    gw, gh = 420, 210
    g_floor = 175
    gif_frames = []
    for title, m_clip, g_clip, ticks in gif_pairs:
        m_seq = mizu_clips[m_clip]
        g_seq = table[g_clip]
        for t in range(ticks):
            mf = m_seq[(t // 2) % len(m_seq)]
            gf = g_seq[t % len(g_seq)]
            can = np.zeros((gh, gw, 4), dtype=np.uint8)
            can[:, :] = (28, 36, 44, 255)
            can[g_floor:, :] = (58, 74, 68, 255)
            can[g_floor:g_floor + 1, :] = (150, 215, 195, 255)
            paste_on_floor(can, crop_frame(mizu_img, mf), 115, g_floor, mf[4], mf[5])
            paste_on_floor(can, crop_frame(atlas, gf), 285, g_floor, gf[4], gf[5])
            im = Image.fromarray(can).convert("RGB")
            im2 = im.resize((gw * 2, gh * 2), Image.NEAREST)
            dd = ImageDraw.Draw(im2)
            dd.rectangle([0, 0, gw * 2, 30], fill=(16, 20, 26))
            dd.text((14, 8), f"Mizu (ref) vs Guts (Video2Sprite)  |  {title}  |  frame {t % len(g_seq) + 1}/{len(g_seq)}", fill=(255, 225, 145))
            gif_frames.append(im2)
    gif_frames[0].save(
        PROOF_DIR / "preview.gif",
        save_all=True,
        append_images=gif_frames[1:],
        duration=62,  # ~16 fps
        loop=0,
        optimize=True,
    )
    print(f"Saved visual proofs in {PROOF_DIR}!", flush=True)


def main() -> None:
    if "--proofs-only" in sys.argv:
        atlas, table = load_own_atlas()
        render_proofs(atlas, table)
        return
    plan = build_clip_plan()
    ink = hex_rgb(INK_HEX)
    pal_base = Palette(MATERIALS, allow_crimson=False, allow_spark=False)
    pal_fx = Palette(MATERIALS, allow_crimson=False, allow_spark=True)
    pal_ult = Palette(MATERIALS, allow_crimson=True, allow_spark=False)
    pal_ult_fx = Palette(MATERIALS, allow_crimson=True, allow_spark=True)

    # Cache loaded & matted videos so multi-clip videos are decoded only once
    video_cache: dict[tuple[str, bool], list[np.ndarray]] = {}

    def get_matted(video_stem: str, keep_fx: bool) -> list[np.ndarray]:
        key = (video_stem, keep_fx)
        if key not in video_cache:
            mp4 = VIDEOS_DIR / f"{video_stem}.mp4"
            print(f"[Stage A] Matting {mp4.name} (keep_fx={keep_fx})...", flush=True)
            raw_frames = load_video_frames(mp4)
            matted = [matte_green_frame(fr, keep_fx=keep_fx) for fr in raw_frames]
            video_cache[key] = matted

            # Export video2spritesheet-compatible bounds.json metadata
            vdir = V2S_INTERMEDIATE / f"{video_stem}{'_fx' if keep_fx else ''}"
            vdir.mkdir(parents=True, exist_ok=True)
            bounds, feet = [], []
            for m in matted:
                ys, xs = np.nonzero(m[:, :, 3] > 128)
                if len(xs):
                    bounds.append((int(xs.min()), int(ys.min()), int(xs.max()), int(ys.max())))
                    feet.append(int(ys.max()))
            meta = {
                "global_bounds": {
                    "min_x": min(b[0] for b in bounds),
                    "min_y": min(b[1] for b in bounds),
                    "max_x": max(b[2] for b in bounds),
                    "max_y": max(b[3] for b in bounds),
                },
                "avg_foot_y": int(np.mean(feet)),
                "frames": len(matted),
            }
            (vdir / "bounds.json").write_text(json.dumps(meta, indent=2))
        return video_cache[key]

    sprites: list[tuple[np.ndarray, list[int]]] = []
    clip_indices: dict[str, list[int]] = {}
    frame_cache: dict[tuple, int] = {}

    for clip_name, (video_stem, kind, spec) in plan.items():
        keep_fx = clip_name in FX_CLIPS
        grounded = clip_name in GROUNDED_CLIPS
        matted = get_matted(video_stem, keep_fx)

        if kind == "loop":
            f0, f1, n_out, min_p, max_p = spec
            chosen = find_best_loop_indices(matted, f0, f1, n_out, min_p, max_p)
        elif kind == "motion":
            f0, f1, n_out = spec
            chosen = pick_motion_spaced_indices(matted, f0, f1, n_out)
        elif kind == "explicit":
            chosen = [min(len(matted) - 1, max(0, i)) for i in spec]
        else:
            raise ValueError(kind)

        if clip_name in CRIMSON_CLIPS and keep_fx:
            pal = pal_ult_fx
            pal_tag = "ult_fx"
        elif clip_name in CRIMSON_CLIPS:
            pal = pal_ult
            pal_tag = "ult"
        elif keep_fx:
            pal = pal_fx
            pal_tag = "fx"
        else:
            pal = pal_base
            pal_tag = "base"

        seq_ids = []
        for fi in chosen:
            fkey = (video_stem, keep_fx, fi, pal_tag, grounded)
            if fkey not in frame_cache:
                spr, anchor = quantize_sprite_hd(matted[fi], pal, ink, grounded=grounded)
                frame_cache[fkey] = len(sprites)
                sprites.append((spr, anchor))
            seq_ids.append(frame_cache[fkey])
        clip_indices[clip_name] = seq_ids
        hs = [sprites[i][0].shape[0] for i in seq_ids]
        ws = [sprites[i][0].shape[1] for i in seq_ids]
        print(f"  {clip_name:15s}: {len(seq_ids):2d}f unique ({len(set(seq_ids))} distinct) "
              f"src={video_stem}{chosen[:3]}..  w={min(ws)}..{max(ws)} h={min(hs)}..{max(hs)}", flush=True)

    # Pack atlas
    spots, sheet_h = pack_sprites(sprites)
    atlas = np.zeros((sheet_h, SHEET_WIDTH, 4), dtype=np.uint8)
    for (rgba, _anchor), (x, y) in zip(sprites, spots):
        h, w = rgba.shape[:2]
        atlas[y:y + h, x:x + w] = rgba

    # Verify strict binary alpha & bounds
    alphas = np.unique(atlas[:, :, 3])
    assert set(alphas.tolist()).issubset({0, 255}), f"Non-binary alpha detected: {alphas}"
    used_colors = np.unique(atlas[atlas[:, :, 3] == 255][:, :3], axis=0)
    print(f"\nAtlas: {SHEET_WIDTH}x{sheet_h}, {len(sprites)} unique sprites, {len(used_colors)} palette colors, alpha={alphas.tolist()}", flush=True)

    table: dict[str, list[list[int]]] = {}
    for clip_name, seq_ids in clip_indices.items():
        frames_out = []
        for i in seq_ids:
            rgba, anchor = sprites[i]
            x, y = spots[i]
            h, w = rgba.shape[:2]
            assert x >= 0 and y >= 0 and w > 0 and h > 0 and x + w <= SHEET_WIDTH and y + h <= sheet_h
            frames_out.append([x, y, w, h, anchor[0], anchor[1]])
        table[clip_name] = frames_out

    assert len(table) == 33, f"Expected 33 clips, got {len(table)}"
    OUT_PNG.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(atlas).save(OUT_PNG, optimize=True)
    write_atlas_gd(table, OUT_GD)
    print(f"Wrote {OUT_PNG} ({OUT_PNG.stat().st_size / 1024:.1f} KB) and {OUT_GD}!", flush=True)

    render_proofs(atlas, table)


if __name__ == "__main__":
    main()
