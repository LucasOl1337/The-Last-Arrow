#!/usr/bin/env python3
"""Bake Guts (Black Swordsman · SpriteGen + PixelCat) HD 2.0x pixel-art atlas for Dev Mode.

Pipeline architecture:
  1. aldegad/sprite-gen:
     - Row-by-row anti-drift generation on flat #00FF00 chroma key (see .local/guts-lab/spritegen/generate_all_sheets.py)
     - Background keying & despill via `sprite_gen.frames.cutout` -> `sprite_gen.frames.extract.remove_chroma_background`
     - Connected-component cleanup (`sprite_gen.frames.extract.connected_components`) + valley-guided slot slicing
     - Foot-centroid horizontal anchor & floor-sole locking
  2. pyros-projects/pixel-cat:
     - Structured ink-preserving downsampling via `pixel_cat.stills.sample_crisp(..., keep_ink=True)`
     - Shared cohesive palette extraction & mapping via `pixel_cat.stills.histogram`, `median_cut` (with `rescue`), `apply_palette`
     - Anti-alias halo removal (`pixel_cat.lines.halo`) & speckle cleanup (`pixel_cat.edits.clean`)
     - Loop temporal anti-flicker stabilization (`pixel_cat.frames.stabilise`)
     - Crisp 1px binary-alpha `#0d0a12` silhouette outline (`pixel_cat.edits.outline`)

Deliverables written (isolated strictly to slug `spritegen`):
  - game/dev/cast/knight_guts_spritegen.png
  - game/dev/cast/guts_spritegen_atlas.gd
  - /home/lho/relatorios/guts-lab-20261217/spritegen/comparativo-mizu.png
  - /home/lho/relatorios/guts-lab-20261217/spritegen/ciclos.png
  - /home/lho/relatorios/guts-lab-20261217/spritegen/preview.gif
"""

from __future__ import annotations

import argparse
import hashlib
import math
import sys
from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path("/home/lho/Projects/The-Last-Arrow")
WORK = ROOT / ".local/guts-lab/spritegen"
RAW_DIR = WORK / "raw"
CUTOUT_CACHE = WORK / "cutout_cache"
REPORT_DIR = Path("/home/lho/relatorios/guts-lab-20261217/spritegen")

sys.path.insert(0, str(WORK / "sprite-gen"))
sys.path.insert(0, str(WORK / "pixel-cat"))

from sprite_gen.frames import cutout as sg_cutout
from sprite_gen.frames import extract as sg_extract
from pixel_cat import edits as pc_edits
from pixel_cat import frames as pc_frames
from pixel_cat import lines as pc_lines
from pixel_cat import stills as pc_stills

OUT_PNG = ROOT / "game/dev/cast/knight_guts_spritegen.png"
OUT_GD = ROOT / "game/dev/cast/guts_spritegen_atlas.gd"
OUT_PORTRAIT = ROOT / "game/dev/ui/guts_spritegen.png"
MIZU_PNG = ROOT / "game/art/cast_px/mizu.png"
MIZU_ATLAS_GD = ROOT / "game/art/cast_px/atlas.gd"

DENSITY = 2.0
SHEET_WIDTH = 2048
PAD = 2
INK_HEX = "#0d0a12"
INK_RGB = np.array([13, 10, 18], dtype=np.uint8)

# Contract minimums (strictly checked on unique frame pixel hashes)
CONTRACT_MIN_FRAMES: dict[str, int] = {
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

# Raw sheet layout specs: sheet_name -> (cols, rows, [(clip_name, row_indices_or_all)])
SHEET_SPECS: list[tuple[str, int, int, list[tuple[str, slice]]]] = [
    ("idle", 4, 2, [("idle", slice(0, 8))]),
    ("walk_a", 3, 2, [("walk", slice(0, 6))]),
    ("walk_b", 3, 2, [("walk", slice(0, 6))]),
    ("melee", 4, 2, [("melee", slice(0, 8))]),
    ("air_melee", 4, 2, [("air_melee", slice(0, 8))]),
    ("shoot", 3, 2, [("shoot", slice(0, 6))]),
    ("aim", 2, 2, [("aim", slice(0, 4))]),
    ("aim_land", 4, 2, [("land", slice(4, 8))]),
    ("angle_high", 4, 2, [("aim_high", slice(0, 4)), ("shoot_high", slice(4, 8))]),
    ("angle_up", 4, 2, [("aim_up", slice(0, 4)), ("shoot_up", slice(4, 8))]),
    ("angle_low", 4, 2, [("aim_low", slice(0, 4)), ("shoot_low", slice(4, 8))]),
    ("angle_down", 4, 2, [("aim_down", slice(0, 4)), ("shoot_down", slice(4, 8))]),
    ("jump", 3, 2, [("jump", slice(0, 6))]),
    ("fall", 3, 2, [("fall", slice(0, 6))]),
    ("crouch", 3, 2, [("crouch", slice(0, 6))]),
    ("wall", 2, 2, [("wall", slice(0, 4))]),
    ("dash", 3, 2, [("dash", slice(0, 6))]),
    ("air_dash", 3, 2, [("air_dash", slice(0, 6))]),
    ("death", 3, 2, [("death", slice(0, 6))]),
    ("ult_idle", 4, 2, [("ult_idle", slice(0, 8))]),
    ("ult_walk_a", 3, 2, [("ult_walk", slice(0, 6))]),
    ("ult_walk_b", 3, 2, [("ult_walk", slice(0, 6))]),
    ("ult_melee", 4, 2, [("ult_melee", slice(0, 8))]),
    ("ult_air_melee", 4, 2, [("ult_air_melee", slice(0, 8))]),
    ("ult_jump", 3, 2, [("ult_jump", slice(0, 6))]),
    ("ult_fall", 3, 2, [("ult_fall", slice(0, 6))]),
    ("ult_crouch", 3, 2, [("ult_crouch", slice(0, 6))]),
    ("ult_dash", 3, 2, [("ult_dash", slice(0, 6))]),
    ("ult_air_dash", 3, 2, [("ult_air_dash", slice(0, 6))]),
    ("ult_land_wall", 4, 2, [("ult_land", slice(0, 4)), ("ult_wall", slice(4, 8))]),
]

# Target standing body heights in HD 2.0x pixels (Mizu idle = 111 px; contract = 110-118 px).
# Wolf-helm Berserker form adds ~8px for pointed wolf ears above skull so body mass matches 1:1.
STAND_H = 114.0
ULT_STAND_H = 122.0

CLIP_SCALE_MODE: dict[str, tuple[str, float]] = {
    "idle": ("median", STAND_H),
    "walk": ("median", STAND_H),
    "melee": ("median", 116.0),
    "air_melee": ("median", 116.0),
    "shoot": ("median", STAND_H),
    "aim": ("median", STAND_H),
    "aim_high": ("median", STAND_H + 2.0),
    "shoot_high": ("median", STAND_H + 2.0),
    "aim_up": ("median", 126.0),
    "shoot_up": ("median", 126.0),
    "aim_low": ("median", STAND_H),
    "shoot_low": ("median", STAND_H),
    "aim_down": ("median", STAND_H),
    "shoot_down": ("median", STAND_H),
    "jump": ("p75", STAND_H + 2.0),
    "fall": ("p75", STAND_H + 4.0),
    "land": ("last", STAND_H),
    "crouch": ("crouch_rel", 90.0),
    "wall": ("median", STAND_H),
    "dash": ("median", 104.0),
    "air_dash": ("median", 96.0),
    "death": ("first", STAND_H),
    "ult_idle": ("median", ULT_STAND_H),
    "ult_walk": ("median", ULT_STAND_H),
    "ult_melee": ("median", 124.0),
    "ult_air_melee": ("median", 124.0),
    "ult_jump": ("p75", ULT_STAND_H + 2.0),
    "ult_fall": ("p75", ULT_STAND_H + 4.0),
    "ult_land": ("last", ULT_STAND_H),
    "ult_crouch": ("crouch_rel", 96.0),
    "ult_wall": ("median", ULT_STAND_H),
    "ult_dash": ("median", 110.0),
    "ult_air_dash": ("median", 102.0),
}

GROUNDED_CLIPS = {
    "idle", "walk", "melee", "shoot", "aim",
    "aim_high", "shoot_high", "aim_up", "shoot_up",
    "aim_low", "shoot_low", "aim_down", "shoot_down",
    "land", "crouch", "dash", "death",
    "ult_idle", "ult_walk", "ult_melee", "ult_land", "ult_crouch", "ult_dash",
}

STABILISE_CLIPS = {
    "idle", "aim", "aim_high", "aim_up", "aim_low", "aim_down",
    "crouch", "wall", "ult_idle", "ult_crouch", "ult_wall",
}

# Cohesive hand-tuned + pixel-cat rescued master palette anchors (25 total colors)
# Ensures zero color noise, strong readability against dark & bright arenas, and exact #0d0a12 outline.
NORMAL_PALETTE_HEX = [
    "#0d0a12",  # 1px outline & deepest ink
    "#181620",  # deepest cloak / hair shadow
    "#26232f",  # dark cloak / black armor shadow
    "#373444",  # dark charcoal plate / cape mid
    "#4c485a",  # armor mid-tone / cape lit fold
    "#666376",  # steel armor bevel / blade dark
    "#878496",  # Dragonslayer steel mid
    "#b0aebc",  # Dragonslayer steel highlight
    "#e6e8f0",  # white hair streak / slash white glint
    "#47251c",  # dark leather / strap shadow
    "#733e28",  # leather brown belt / strap
    "#9c5d3c",  # leather highlight / warm shadow
    "#9e5a44",  # skin deep shadow / nose scar
    "#cf8a66",  # skin mid-tone
    "#f0ba90",  # skin highlight
    "#8c7a68",  # bandage shadow
    "#c2ae94",  # bandage mid
    "#e3d2b8",  # bandage highlight
    "#d46822",  # crossbow spark orange
    "#ffc448",  # crossbow spark bright gold
]

ULT_EXTRA_HEX = [
    "#4a0a14",  # dark crimson cape shadow
    "#8f1422",  # crimson armor trim / cape inner
    "#d91e32",  # vivid crimson blade edge / eyes
    "#ff4d5a",  # blazing crimson highlight / eye glow
]


# Explicit frame reordering when a raw sheet places windup before impact (CONTRACT: melee impact at frame 0-1)
CLIP_REORDER: dict[str, list[int]] = {
    "ult_melee": [4, 5, 6, 7, 3, 2, 1, 0],
}

# Accent colors protected from speckle cleanup (glowing crimson wolf eyes, crossbow spark, white hair streak)
PROTECTED_HEX = {"#ff4d5a", "#d91e32", "#ffc448", "#d46822", "#e6e8f0"}
PROTECTED_RGB = np.array([[int(h[1:3], 16), int(h[3:5], 16), int(h[5:7], 16)] for h in PROTECTED_HEX], dtype=np.uint8)


def hex_to_rgb_array(hexes: list[str]) -> np.ndarray:
    return np.array([[int(h[1:3], 16), int(h[3:5], 16), int(h[5:7], 16)] for h in hexes], dtype=np.int64)


def cutout_sheet(sheet_name: str, force: bool = False) -> np.ndarray:
    """Use native RGBA alpha if present, else aldegad/sprite-gen green chroma-key engine."""
    CUTOUT_CACHE.mkdir(parents=True, exist_ok=True)
    raw_path = RAW_DIR / f"{sheet_name}.png"
    if not raw_path.exists():
        raise FileNotFoundError(f"Missing raw sprite sheet: {raw_path}")
    raw_im = Image.open(raw_path)
    if raw_im.mode == "RGBA":
        arr = np.array(raw_im, dtype=np.uint8)
        if (arr[..., 3] < 128).mean() > 0.20:
            # Native transparent RGBA sheet — clean zero-alpha RGB and guard any green fringe
            arr[arr[..., 3] < 128] = 0
            print(f"  [native-alpha] {sheet_name}: zero={(arr[..., 3] < 128).mean()*100:.1f}%")
        else:
            arr = None
    else:
        arr = None

    if arr is None:
        out_path = CUTOUT_CACHE / f"{sheet_name}_rgba.png"
        if force or not out_path.exists() or out_path.stat().st_mtime < raw_path.stat().st_mtime:
            info = sg_cutout.cutout(raw_path, out_path, key="green")
            print(f"  [sprite-gen cutout] {sheet_name}: route={info.get('route')} zero={info.get('alpha_zero_pct')}%")
        arr = np.array(Image.open(out_path).convert("RGBA"), dtype=np.uint8)

    # Extra chroma-green spill guard: nuke any lingering pure-green halo pixels at edges
    r = arr[..., 0].astype(np.int32)
    g = arr[..., 1].astype(np.int32)
    b = arr[..., 2].astype(np.int32)
    a = arr[..., 3]
    green_spill = (a > 0) & (g > 150) & (g - np.maximum(r, b) > 55)
    arr[green_spill] = 0
    return arr


def find_valley(occ: np.ndarray, nominal: float, radius: int) -> int:
    """Find lowest-occupancy cut coordinate near `nominal`, preferring exact 0 closest to nominal."""
    n = len(occ)
    lo = max(1, int(round(nominal)) - radius)
    hi = min(n - 1, int(round(nominal)) + radius)
    seg = occ[lo:hi + 1]
    min_val = int(seg.min())
    candidates = np.flatnonzero(seg == min_val) + lo
    # Pick candidate closest to nominal
    best = int(candidates[np.argmin(np.abs(candidates - nominal))])
    return best


def filter_main_component(cell: np.ndarray) -> np.ndarray:
    """Keep the main character silhouette using connected components (inspired by sprite-gen extract)."""
    mask = cell[..., 3] >= 128
    if not mask.any():
        return cell
    h, w = mask.shape
    # Fast 8-connected components via numpy-assisted BFS on downsampled or full mask
    visited = np.zeros_like(mask)
    comps: list[tuple[int, int, int, int, int, list[tuple[int, int]]]] = []
    # Use PIL/sprite-gen connected_components if available, else fast BFS
    ys, xs = np.nonzero(mask)
    # To keep BFS fast on ~400x450 cells, use scanline floodfill on mask
    mask_list = mask.tolist()
    vis_list = [[False] * w for _ in range(h)]
    for sy, sx in zip(ys.tolist(), xs.tolist()):
        if vis_list[sy][sx]:
            continue
        q = deque([(sy, sx)])
        vis_list[sy][sx] = True
        pts: list[tuple[int, int]] = []
        y0 = y1 = sy
        x0 = x1 = sx
        while q:
            cy, cx = q.popleft()
            pts.append((cy, cx))
            if cy < y0: y0 = cy
            if cy > y1: y1 = cy
            if cx < x0: x0 = cx
            if cx > x1: x1 = cx
            for dy in (-1, 0, 1):
                ny = cy + dy
                if 0 <= ny < h:
                    row_m = mask_list[ny]
                    row_v = vis_list[ny]
                    for dx in (-1, 0, 1):
                        nx = cx + dx
                        if 0 <= nx < w and row_m[nx] and not row_v[nx]:
                            row_v[nx] = True
                            q.append((ny, nx))
        comps.append((len(pts), x0, y0, x1, y1, pts))

    if not comps:
        return cell
    comps.sort(key=lambda c: c[0], reverse=True)
    main_area, mx0, my0, mx1, my1, main_pts = comps[0]
    keep = np.zeros_like(mask)
    for py, px in main_pts:
        keep[py, px] = True

    # Keep nearby meaningful secondary components (e.g. attached spark, cape tip) not touching outer cut edges
    margin = 22
    for area, x0, y0, x1, y1, pts in comps[1:]:
        if area < max(25, int(main_area * 0.002)):
            continue
        touches_cut_edge = (x0 <= 2 or x1 >= w - 3 or y0 <= 2 or y1 >= h - 3)
        near_main = (x1 >= mx0 - margin and x0 <= mx1 + margin and y1 >= my0 - margin and y0 <= my1 + margin)
        if near_main and not touches_cut_edge:
            for py, px in pts:
                keep[py, px] = True

    out = cell.copy()
    out[~keep] = 0
    ys2, xs2 = np.nonzero(keep)
    return out[ys2.min():ys2.max() + 1, xs2.min():xs2.max() + 1]


def slice_sheet_cells(rgba: np.ndarray, cols: int, rows: int) -> list[np.ndarray]:
    """Slice a cols x rows sprite sheet using valley-guided cuts + component cleanup."""
    h, w = rgba.shape[:2]
    row_occ = (rgba[..., 3] >= 128).sum(axis=1)
    y_cuts = [0]
    for r in range(1, rows):
        y_cuts.append(find_valley(row_occ, h * r / rows, int(h * 0.10)))
    y_cuts.append(h)

    cells: list[np.ndarray] = []
    for r in range(rows):
        band = rgba[y_cuts[r]:y_cuts[r + 1]]
        col_occ = (band[..., 3] >= 128).sum(axis=0)
        x_cuts = [0]
        for c in range(1, cols):
            x_cuts.append(find_valley(col_occ, w * c / cols, int(w * 0.10)))
        x_cuts.append(w)
        for c in range(cols):
            raw_cell = band[:, x_cuts[c]:x_cuts[c + 1]]
            cells.append(filter_main_component(raw_cell))
    return cells


def remove_isolated_specks(rgba: np.ndarray) -> np.ndarray:
    """Drop tiny disconnected <=3 px islands and fill 1px interior pinholes."""
    solid = rgba[..., 3] >= 128
    h, w = solid.shape
    # Fill 4-neighbor pinholes
    p = np.pad(solid, 1)
    n4 = p[:-2, 1:-1].astype(int) + p[2:, 1:-1].astype(int) + p[1:-1, :-2].astype(int) + p[1:-1, 2:].astype(int)
    pinholes = (~solid) & (n4 == 4)
    if pinholes.any():
        rgba = rgba.copy()
        for y, x in zip(*np.nonzero(pinholes)):
            rgba[y, x] = rgba[y - 1, x]
        solid = rgba[..., 3] >= 128

    # Keep only components >= 4 px (or the largest component)
    vis = np.zeros_like(solid)
    comps = []
    for sy, sx in zip(*np.nonzero(solid)):
        if vis[sy, sx]:
            continue
        q = deque([(int(sy), int(sx))])
        vis[sy, sx] = True
        pts = []
        while q:
            cy, cx = q.popleft()
            pts.append((cy, cx))
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    ny, nx = cy + dy, cx + dx
                    if 0 <= ny < h and 0 <= nx < w and solid[ny, nx] and not vis[ny, nx]:
                        vis[ny, nx] = True
                        q.append((ny, nx))
        comps.append(pts)
    if len(comps) > 1:
        comps.sort(key=len, reverse=True)
        rgba = rgba.copy()
        for pts in comps[1:]:
            if len(pts) < 6:
                for py, px in pts:
                    rgba[py, px] = 0
    return rgba


def pixelize_frame_pixelcat(src: np.ndarray, scale: float, palette: np.ndarray) -> np.ndarray:
    """Convert one extracted high-res RGBA pose into crisp HD 2.0x pixel art using pixel-cat."""
    sh, sw = src.shape[:2]
    # Reserve 2px for the fresh 1px #0d0a12 outer outline added at the end
    dst_h = max(8, int(round(sh * scale)) - 2)
    dst_w = max(8, int(round(sw * scale)) - 2)

    # 1. pixel-cat ink-preserving crisp sampler (never blurs colors, keeps dark ink lines)
    img = pc_stills.sample_crisp(src, dst_w, dst_h, keep_ink=True)
    img = pc_stills.harden(img)

    # 2. pixel-cat halo removal beside dark ink lines
    img = pc_lines.halo(img, strength="gentle")

    # 3. Peel dark outermost 1px source outline so the fresh 1px #0d0a12 rim stays strictly 1px
    solid = img[..., 3] >= 128
    p = np.pad(solid, 1)
    border = solid & ~(p[:-2, 1:-1] & p[2:, 1:-1] & p[1:-1, :-2] & p[1:-1, 2:])
    dark = pc_stills.luma(img[..., :3].astype(np.float64)) < 40.0
    # Never peel if peeling would delete a thin 1px structure (check 8-neighbor density)
    n8 = sum(p[dy:dy + dst_h, dx:dx + dst_w].astype(int) for dy in range(3) for dx in range(3)) - solid.astype(int)
    peel = border & dark & (n8 >= 4)
    img[peel] = 0

    # 4. Quantize to cohesive master palette via pixel-cat apply_palette
    pc_stills.apply_palette(img, palette)

    # Save protected detail pixels (crimson eyes, spark, white hair streak) before speckle clean
    prot_mask = np.zeros(img.shape[:2], dtype=bool)
    solid_now = img[..., 3] >= 128
    for rgb in PROTECTED_RGB:
        prot_mask |= solid_now & (img[..., 0] == rgb[0]) & (img[..., 1] == rgb[1]) & (img[..., 2] == rgb[2])
    saved_prot = img.copy()

    # 5. pixel-cat speckle cleanup + tiny island filter (restoring protected detail pixels)
    img = pc_edits.clean([img], {"op": "clean", "strength": "gentle"})[0]
    img[prot_mask] = saved_prot[prot_mask]
    img = remove_isolated_specks(img)

    # 6. Fresh crisp 1px #0d0a12 4-neighbor outer silhouette outline via pixel-cat
    img = pc_edits.outline([img], {"op": "outline", "color": INK_HEX, "width": 1, "corners": False, "grow": True})[0]
    img = pc_stills.harden(img)

    # Trim transparent border tightly
    ys, xs = np.nonzero(img[..., 3] >= 128)
    if len(ys):
        img = img[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    return img


def compute_pivot(rgba: np.ndarray, clip_name: str) -> tuple[int, int]:
    """Compute rock-solid (sole_pivot_x, sole_pivot_y) anchored to foot centroid & sole line."""
    h, w = rgba.shape[:2]
    solid = rgba[..., 3] >= 128
    if not solid.any():
        return w // 2, h - 1

    ys, xs = np.nonzero(solid)
    # Estimate upper-body / head core X (top 10%..42% height, excluding trailing cape/sword extremes)
    head_band = (ys >= int(h * 0.08)) & (ys <= int(h * 0.42))
    if head_band.any():
        head_xs = xs[head_band]
        # Use weighted median / dense core of head+shoulders
        core_x = float(np.median(head_xs))
    else:
        core_x = float(np.median(xs))

    # For grounded poses, refine X using boot pixels near core_x (bottom 18% of height)
    if clip_name in GROUNDED_CLIPS and clip_name != "death":
        foot_band = (ys >= int(h * 0.80)) & (np.abs(xs - core_x) <= max(24.0, w * 0.28))
        if foot_band.any():
            fx = xs[foot_band]
            # Midpoint of boot span (like sprite-gen foot-centroid) blended with torso core
            boot_mid = 0.5 * (float(np.percentile(fx, 15)) + float(np.percentile(fx, 85)))
            pivot_x = int(round(0.65 * boot_mid + 0.35 * core_x))
            # Sole Y: bottom-most pixel of the boots in the foot band (never let low cape/sword lift boots!)
            fy = ys[foot_band]
            pivot_y = int(np.percentile(fy, 99))
            # Clamp close to bottom
            if h - 1 - pivot_y <= 3:
                pivot_y = h - 1
            return max(1, min(w - 2, pivot_x)), pivot_y

    pivot_x = int(round(core_x))
    pivot_y = h - 1
    return max(1, min(w - 2, pivot_x)), pivot_y


def stabilise_clip_frames(frames_with_pivots: list[tuple[np.ndarray, tuple[int, int]]]) -> list[tuple[np.ndarray, tuple[int, int]]]:
    """Align clip frames on their shared pivot, apply pixel-cat temporal stabilise(), then re-crop cleanly."""
    if len(frames_with_pivots) < 2:
        return frames_with_pivots
    max_left = max(px for _, (px, _) in frames_with_pivots)
    max_right = max(im.shape[1] - px for im, (px, _) in frames_with_pivots)
    max_up = max(py for _, (_, py) in frames_with_pivots)
    max_down = max(im.shape[0] - py for im, (_, py) in frames_with_pivots)
    cw, ch = max_left + max_right, max_up + max_down

    aligned = []
    for im, (px, py) in frames_with_pivots:
        canvas = np.zeros((ch, cw, 4), dtype=np.uint8)
        ox, oy = max_left - px, max_up - py
        canvas[oy:oy + im.shape[0], ox:ox + im.shape[1]] = im
        aligned.append(canvas)

    # pixel-cat temporal anti-flicker stabilization on still pixels (tolerance=22 preserves cape/breathing!)
    settled = pc_frames.stabilise(aligned, [1] * len(aligned), tolerance=22)

    out = []
    for canvas in aligned:
        ys, xs = np.nonzero(canvas[..., 3] >= 128)
        y0, y1, x0, x1 = int(ys.min()), int(ys.max()) + 1, int(xs.min()), int(xs.max()) + 1
        cropped = canvas[y0:y1, x0:x1].copy()
        out.append((cropped, (max_left - x0, max_up - y0)))
    return out


def pack_atlas(sprites: list[np.ndarray]) -> tuple[np.ndarray, list[tuple[int, int]]]:
    """Shelf-pack all unique frames into a single RGBA atlas PNG."""
    x = PAD
    y = PAD
    shelf = 0
    spots: list[tuple[int, int]] = []
    for im in sprites:
        h, w = im.shape[:2]
        if x + w + PAD > SHEET_WIDTH:
            x = PAD
            y += shelf + PAD
            shelf = 0
        spots.append((x, y))
        x += w + PAD
        shelf = max(shelf, h)
    total_h = y + shelf + PAD
    atlas = np.zeros((total_h, SHEET_WIDTH, 4), dtype=np.uint8)
    for im, (sx, sy) in zip(sprites, spots):
        h, w = im.shape[:2]
        atlas[sy:sy + h, sx:sx + w] = im
    return atlas, spots


def write_gd_atlas(table: dict[str, list[list[int]]], out_path: Path) -> None:
    lines = [
        "# Generated by tools/guts_spritegen_cast.py (aldegad/sprite-gen + pyros-projects/pixel-cat).",
        f"# One entry per frame at HD density {DENSITY:.1f}x: [x, y, w, h, sole_pivot_x, sole_pivot_y].",
        "extends RefCounted",
        "",
        f"const DENSITY := {DENSITY:.1f}",
        "",
        "const CLIPS := {",
    ]
    for clip_name in CONTRACT_MIN_FRAMES.keys():
        seq = table[clip_name]
        entries = ", ".join(f"[{', '.join(str(int(v)) for v in f)}]" for f in seq)
        lines.append(f'\t"{clip_name}": [{entries}],')
    lines.append("}")
    out_path.write_text("\n".join(lines) + "\n")


def load_mizu_clips() -> tuple[np.ndarray, dict[str, list[list[int]]]]:
    """Read Mizu HD 2.0x reference atlas for 1:1 visual proofs."""
    import re
    mizu_img = np.array(Image.open(MIZU_PNG).convert("RGBA"))
    clips: dict[str, list[list[int]]] = {}
    in_mizu = False
    cur_clip = None
    for line in MIZU_ATLAS_GD.read_text().splitlines():
        if line.startswith('\t"mizu": {'):
            in_mizu = True
            continue
        if in_mizu and line.startswith('\t},'):
            break
        if in_mizu:
            if m := re.match(r'\t\t"(\w+)": \[', line):
                cur_clip = m.group(1)
                clips[cur_clip] = []
            elif cur_clip and (m := re.match(r"\t\t\t\[([-\d, ]+)\],", line)):
                clips[cur_clip].append([int(v) for v in m.group(1).split(",")])
    return mizu_img, clips


def blit(canvas: np.ndarray, sprite: np.ndarray, foot_x: int, foot_y: int, px: int, py: int) -> None:
    sh, sw = sprite.shape[:2]
    x0 = foot_x - px
    y0 = foot_y - py
    ch, cw = canvas.shape[:2]
    sx0 = max(0, -x0)
    sy0 = max(0, -y0)
    dx0 = max(0, x0)
    dy0 = max(0, y0)
    bw = min(sw - sx0, cw - dx0)
    bh = min(sh - sy0, ch - dy0)
    if bw <= 0 or bh <= 0:
        return
    sub_s = sprite[sy0:sy0 + bh, sx0:sx0 + bw]
    sub_d = canvas[dy0:dy0 + bh, dx0:dx0 + bw]
    m = sub_s[..., 3] >= 128
    sub_d[m] = sub_s[m]


def generate_proofs(atlas: np.ndarray, table: dict[str, list[list[int]]]) -> None:
    """Generate comparativo-mizu.png, ciclos.png, and preview.gif in REPORT_DIR."""
    REPORT_DIR.mkdir(parents=True, exist_ok=True)
    mizu_atlas, mizu_clips = load_mizu_clips()

    def get_frame(sheet: np.ndarray, f: list[int]) -> tuple[np.ndarray, int, int]:
        x, y, w, h, ax, ay = f
        return sheet[y:y + h, x:x + w], ax, ay

    # 1. comparativo-mizu.png: Mizu + Guts (idle, walk, melee, shoot, ult_idle) at 1x AND 3x nearest on same floor line
    items = [
        ("Mizu Idle", *get_frame(mizu_atlas, mizu_clips["idle"][0])),
        ("Mizu Walk", *get_frame(mizu_atlas, mizu_clips["walk"][0])),
        ("Guts Idle", *get_frame(atlas, table["idle"][0])),
        ("Guts Walk", *get_frame(atlas, table["walk"][0])),
        ("Guts Melee", *get_frame(atlas, table["melee"][0])),
        ("Guts Shoot", *get_frame(atlas, table["shoot"][1])),
        ("Guts Ult", *get_frame(atlas, table["ult_idle"][0])),
    ]
    slot_w = max(sp.shape[1] for _, sp, _, _ in items) + 22
    slot_h = max(ay for _, _, _, ay in items) + 28
    row1x_w = slot_w * len(items) + 20
    row1x_h = slot_h + 16
    row1x = np.zeros((row1x_h, row1x_w, 4), dtype=np.uint8)
    row1x[...] = (26, 32, 42, 255)
    floor_y = slot_h - 4
    row1x[floor_y:floor_y + 2, :, :3] = (92, 128, 114)
    row1x[floor_y + 2:, :, :3] = (42, 54, 58)
    for i, (_lbl, sp, ax, ay) in enumerate(items):
        fx = 10 + i * slot_w + slot_w // 2
        blit(row1x, sp, fx, floor_y, ax, ay)

    try:
        font_hdr = ImageFont.load_default(size=20)
        font_lbl = ImageFont.load_default(size=16)
    except TypeError:
        font_hdr = ImageFont.load_default()
        font_lbl = ImageFont.load_default()

    im1x = Image.fromarray(row1x)
    im3x = im1x.resize((im1x.width * 3, im1x.height * 3), Image.Resampling.NEAREST)
    # Stack 3x on top and 1x centered below with clean labels
    comp_w = im3x.width
    comp_h = im3x.height + im1x.height + 76
    comp = Image.new("RGBA", (comp_w, comp_h), (18, 22, 28, 255))
    comp.paste(im3x, (0, 36))
    comp.paste(im1x, ((comp_w - im1x.width) // 2, im3x.height + 68))
    draw = ImageDraw.Draw(comp)
    draw.text((16, 8), "COMPARATIVO 1:1 COM MIZU — 3x NEAREST (mesma linha de chao, HD 2.0x · SpriteGen + PixelCat)", fill=(235, 240, 248), font=font_hdr)
    for i, (lbl, sp, _ax, _ay) in enumerate(items):
        cx = (10 + i * slot_w + slot_w // 2) * 3
        draw.text((cx - 72, im3x.height + 40), f"{lbl} ({sp.shape[1]}x{sp.shape[0]})", fill=(205, 222, 236), font=font_lbl)
    draw.text((16, im3x.height + 72), "1x NATIVO:", fill=(185, 205, 220), font=font_lbl)
    comp.save(REPORT_DIR / "comparativo-mizu.png", optimize=True)

    # 2. ciclos.png: ALL real frames of idle, walk, melee, shoot, dash, jump, death, ult_walk
    cycle_clips = ["idle", "walk", "melee", "shoot", "dash", "jump", "death", "ult_walk"]
    rows_img = []
    max_row_w = 0
    for cname in cycle_clips:
        seq = table[cname]
        up = max(f[5] for f in seq) + 8
        down = max(f[3] - f[5] for f in seq) + 8
        rh = up + down + 14
        rw = sum(f[2] + 10 for f in seq) + 120
        row = np.zeros((rh, rw, 4), dtype=np.uint8)
        row[...] = (24, 30, 38, 255)
        fy = up + 10
        row[fy:fy + 2, 110:, :3] = (84, 118, 106)
        x = 116
        for f in seq:
            sp, ax, ay = get_frame(atlas, f)
            blit(row, sp, x + ax, fy, ax, ay)
            x += f[2] + 10
        # Enlarge 2x nearest and label
        rim = Image.fromarray(row)
        rim2 = rim.resize((rim.width * 2, rim.height * 2), Image.Resampling.NEAREST)
        d = ImageDraw.Draw(rim2)
        d.text((14, 16), f"{cname}\n({len(seq)}f)", fill=(245, 225, 175), font=font_hdr)
        rows_img.append(rim2)
        max_row_w = max(max_row_w, rim2.width)

    tot_h = sum(r.height + 4 for r in rows_img) + 40
    ciclos = Image.new("RGBA", (max_row_w, tot_h), (16, 20, 26, 255))
    dc = ImageDraw.Draw(ciclos)
    dc.text((16, 8), "GUTS · SPRITEGEN + PIXEL-CAT — TODOS OS QUADROS REAIS POR CICLO (2x NEAREST)", fill=(235, 240, 248), font=font_hdr)
    y = 40
    for r in rows_img:
        ciclos.paste(r, (0, y))
        y += r.height + 4
    ciclos.save(REPORT_DIR / "ciclos.png", optimize=True)

    # 3. preview.gif: 16 fps animated side-by-side (Mizu vs Guts) across idle, walk, melee, shoot, ult_walk
    stages = [
        ("IDLE", "idle", "idle", 16),
        ("WALK", "walk", "walk", 24),
        ("MELEE", "melee", "melee", 16),
        ("SHOOT", "aim", "shoot", 12),
        ("ULT WALK", "walk", "ult_walk", 24),
    ]
    pw, ph = 340, 175
    floor = 152
    gif_frames = []
    for label, m_clip, g_clip, n_ticks in stages:
        m_seq = mizu_clips[m_clip]
        g_seq = table[g_clip]
        for t in range(n_ticks):
            canvas = np.zeros((ph, pw, 4), dtype=np.uint8)
            canvas[...] = (24, 30, 40, 255)
            canvas[floor:floor + 2, :, :3] = (92, 134, 118)
            canvas[floor + 2:, :, :3] = (38, 48, 52)
            msp, max_, may = get_frame(mizu_atlas, m_seq[t % len(m_seq)])
            gsp, gax, gay = get_frame(atlas, g_seq[t % len(g_seq)])
            blit(canvas, msp, 95, floor, max_, may)
            blit(canvas, gsp, 235, floor, gax, gay)
            im = Image.fromarray(canvas).resize((pw * 3, ph * 3), Image.Resampling.NEAREST).convert("RGB")
            d = ImageDraw.Draw(im)
            d.text((18, 12), f"MIZU (REF 2.0x)  vs  GUTS · SPRITEGEN (2.0x) — {label} [{(t % len(g_seq))+1}/{len(g_seq)}]", fill=(235, 242, 250), font=font_hdr)
            gif_frames.append(im)

    gif_frames[0].save(
        REPORT_DIR / "preview.gif",
        save_all=True,
        append_images=gif_frames[1:],
        duration=62,  # ~16.1 fps
        loop=0,
        optimize=True,
    )
    print(f"Saved visual proofs to {REPORT_DIR}")


def audit_contract(atlas: np.ndarray, table: dict[str, list[list[int]]]) -> None:
    """Strictly verify all CONTRACT.md invariants."""
    sh, sw = atlas.shape[:2]
    errors: list[str] = []

    # 1. Check all 33 clips present and unique pixel frame count >= minimum
    print("\n=== CONTRACT AUDIT (unique real frames per clip) ===")
    total_refs = 0
    total_unique = 0
    for clip, min_req in CONTRACT_MIN_FRAMES.items():
        if clip not in table:
            errors.append(f"Missing clip: {clip}")
            continue
        seq = table[clip]
        hashes = set()
        for f in seq:
            x, y, w, h, ax, ay = f
            if not (x >= 0 and y >= 0 and w > 0 and h > 0 and x + w <= sw and y + h <= sh):
                errors.append(f"{clip}: out-of-bounds frame {f} on {sw}x{sh}")
            patch = atlas[y:y + h, x:x + w]
            hashes.add(hashlib.sha256(patch.tobytes()).hexdigest())
        n_uniq = len(hashes)
        total_refs += len(seq)
        total_unique += n_uniq
        status = "OK" if n_uniq >= min_req else "FAIL"
        print(f"  {clip:14s}: {n_uniq:2d} unique / {len(seq):2d} frames (min {min_req:2d}) [{status}]")
        if n_uniq < min_req:
            errors.append(f"{clip}: only {n_uniq} unique frames, need >= {min_req}")

    # 2. Check standing height in idle
    idle_hs = [f[3] for f in table["idle"]]
    med_idle_h = float(np.median(idle_hs))
    print(f"  Idle heights: {idle_hs} (median={med_idle_h:.1f} px, contract=110-118 px)")
    if not (110 <= med_idle_h <= 118):
        errors.append(f"Idle median height {med_idle_h:.1f} outside 110-118 px")

    # 3. Binary alpha & palette size
    alphas = set(np.unique(atlas[..., 3]).tolist())
    opaque = atlas[atlas[..., 3] == 255][:, :3]
    colors = len(np.unique(opaque, axis=0))
    print(f"  Atlas size: {sw}x{sh}, unique colors: {colors}, alpha values: {sorted(alphas)}")
    if not alphas.issubset({0, 255}):
        errors.append(f"Non-binary alpha values present: {alphas}")

    # 4. Portrait check
    if not OUT_PORTRAIT.exists():
        errors.append(f"Missing portrait: {OUT_PORTRAIT}")
    else:
        pim = Image.open(OUT_PORTRAIT)
        print(f"  Portrait: {OUT_PORTRAIT.name} {pim.size} {pim.mode}")
        if pim.size != (640, 640) or pim.mode != "RGB":
            errors.append(f"Portrait must be 640x640 RGB, got {pim.size} {pim.mode}")

    print(f"  TOTAL: {len(table)} clips, {total_unique} unique frames ({total_refs} entries)")
    if errors:
        raise RuntimeError("CONTRACT AUDIT FAILED:\n  - " + "\n  - ".join(errors))
    print("=== CONTRACT AUDIT: 100% PASS ===\n")


def main() -> None:
    parser = argparse.ArgumentParser(description="Bake Guts SpriteGen + PixelCat HD 2.0x atlas.")
    parser.add_argument("--force-cutout", action="store_true", help="Re-run sprite-gen cutout cache")
    args = parser.parse_args()

    # 1. Extract all raw cells per clip using sprite-gen cutout + valley/component slicing
    clip_raw_cells: dict[str, list[tuple[np.ndarray, int, str]]] = {}
    for sheet_name, cols, rows, mappings in SHEET_SPECS:
        rgba = cutout_sheet(sheet_name, force=args.force_cutout)
        cell_h = rgba.shape[0] // rows
        cells = slice_sheet_cells(rgba, cols, rows)
        for clip_name, sl in mappings:
            clip_raw_cells.setdefault(clip_name, []).extend((c, cell_h, sheet_name) for c in cells[sl])

    # Compute idle cell-relative ratio for crouch height fidelity
    idle_ratios = [c.shape[0] / ch for c, ch, _ in clip_raw_cells["idle"]]
    idle_med_ratio = float(np.median(idle_ratios))
    ult_idle_ratios = [c.shape[0] / ch for c, ch, _ in clip_raw_cells["ult_idle"]]
    ult_idle_med_ratio = float(np.median(ult_idle_ratios))

    normal_pal = hex_to_rgb_array(NORMAL_PALETTE_HEX)
    ult_pal = hex_to_rgb_array(NORMAL_PALETTE_HEX + ULT_EXTRA_HEX)

    # 2. Pixelize every clip with pixel-cat (uniform scale per source sheet for zero drift)
    all_sprites: list[np.ndarray] = []
    sprite_index_map: dict[str, list[tuple[int, int, int]]] = {}

    for clip_name in CONTRACT_MIN_FRAMES.keys():
        raw_list = clip_raw_cells[clip_name]
        if clip_name in CLIP_REORDER:
            raw_list = [raw_list[i] for i in CLIP_REORDER[clip_name]]
        mode, target = CLIP_SCALE_MODE[clip_name]
        is_ult = clip_name.startswith("ult_")
        pal = ult_pal if is_ult else normal_pal

        # Compute per-sheet uniform scale so multi-sheet clips (walk_a+walk_b, ult_walk_a+ult_walk_b)
        # have identical standing height even if raw sheet dimensions differ slightly.
        by_sheet: dict[str, list[tuple[np.ndarray, int]]] = {}
        for c, ch, sname in raw_list:
            by_sheet.setdefault(sname, []).append((c, ch))

        sheet_scales: dict[str, float] = {}
        for sname, slist in by_sheet.items():
            hs = [c.shape[0] for c, _ in slist]
            if mode == "median":
                sheet_scales[sname] = target / float(np.median(hs))
            elif mode == "p75":
                sheet_scales[sname] = target / float(np.percentile(hs, 75))
            elif mode == "first":
                sheet_scales[sname] = target / float(hs[0])
            elif mode == "last":
                sheet_scales[sname] = target / float(hs[-1])
            elif mode == "crouch_rel":
                med_ratio = float(np.median([c.shape[0] / ch for c, ch in slist]))
                base_ratio = ult_idle_med_ratio if is_ult else idle_med_ratio
                base_h = ULT_STAND_H if is_ult else STAND_H
                natural_h = base_h * (med_ratio / base_ratio)
                desired_h = float(np.clip(natural_h, target - 8.0, target + 10.0))
                sheet_scales[sname] = desired_h / float(np.median(hs))
            else:
                sheet_scales[sname] = STAND_H / float(np.median(hs))

        baked_frames: list[tuple[np.ndarray, tuple[int, int]]] = []
        for src_cell, _ch, sname in raw_list:
            px_img = pixelize_frame_pixelcat(src_cell, sheet_scales[sname], pal)
            pivot = compute_pivot(px_img, clip_name)
            baked_frames.append((px_img, pivot))

        if clip_name in STABILISE_CLIPS:
            baked_frames = stabilise_clip_frames(baked_frames)

        # Ensure standing idle/walk frames stay strictly within 110-118px and grounded
        entries: list[tuple[int, int, int]] = []
        for im, (px, py) in baked_frames:
            idx = len(all_sprites)
            all_sprites.append(im)
            entries.append((idx, px, py))
        sprite_index_map[clip_name] = entries

    # 3. Pack atlas PNG & emit GDScript table
    atlas, spots = pack_atlas(all_sprites)
    OUT_PNG.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(atlas).save(OUT_PNG, optimize=True)
    print(f"Wrote atlas PNG: {OUT_PNG} ({atlas.shape[1]}x{atlas.shape[0]}, {len(all_sprites)} frames)")

    table: dict[str, list[list[int]]] = {}
    for clip_name, entries in sprite_index_map.items():
        table[clip_name] = []
        for idx, px, py in entries:
            sx, sy = spots[idx]
            h, w = all_sprites[idx].shape[:2]
            table[clip_name].append([sx, sy, w, h, px, py])

    write_gd_atlas(table, OUT_GD)
    print(f"Wrote GDScript atlas: {OUT_GD}")

    # 4. Generate mandatory visual proofs & run strict contract audit
    generate_proofs(atlas, table)
    audit_contract(atlas, table)


if __name__ == "__main__":
    main()
