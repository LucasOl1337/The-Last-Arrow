#!/usr/bin/env python3
"""Reproducible sprite-sheet baking pipeline for Guts (grokimg_gem · Gemini · Grok Image).

Reads raw Grok Imagine sprite sheets from:
    /home/lho/Projects/The-Last-Arrow/.local/guts-bench/grokimg_gem/raw/

Produces:
    /home/lho/Projects/The-Last-Arrow/game/dev/cast/knight_guts_grokimg_gem.png
    /home/lho/Projects/The-Last-Arrow/game/dev/cast/guts_grokimg_gem_atlas.gd
    /home/lho/Projects/The-Last-Arrow/game/dev/ui/guts_grokimg_gem.png

Design guarantees (per CONTRACT.md):
  - Clean chroma-key + border flood-fill + lossless green despill + CC clustering
  - Locked body scale per sheet (measured on upright reference cells or calibrated head/torso
    scale; NEVER normalizes melee/jump/crouch/dash by bbox height)
  - Unified perceptual CIELAB palette quantization (26 colors Normal, 20 colors Berserker)
  - Crisp 1 px #0d0a12 external outline with 100% binary alpha (0 or 255)
  - Anti-teleport spine-weighted upper-torso sole_pivot_x and true boot-sole sole_pivot_y
  - All 33 required clips at density = 2.0, impact at frame 0 for melee clips
"""
from __future__ import annotations

import json
import sys
from collections import deque
from dataclasses import dataclass
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path("/home/lho/Projects/The-Last-Arrow")
WORK_DIR = ROOT / ".local/guts-bench/grokimg_gem"
RAW_DIR = WORK_DIR / "raw"
DEBUG_DIR = WORK_DIR / "debug"

OUT_ATLAS_PNG = ROOT / "game/dev/cast/knight_guts_grokimg_gem.png"
OUT_ATLAS_GD = ROOT / "game/dev/cast/guts_grokimg_gem_atlas.gd"
OUT_PORTRAIT_PNG = ROOT / "game/dev/ui/guts_grokimg_gem.png"

DENSITY = 2.0
TARGET_STAND_H = 114.0  # Target head-to-sole height in 2x pixels (matching Mizu 111 px)
OUTLINE_RGB = np.array([13, 10, 18], dtype=np.uint8)  # #0d0a12

# Master curated 26-color cohesive HD Pixel Art palette for Normal Guts
PALETTE_NORM = np.array([
    # Outline & deep hair/cape black
    [13, 10, 18],     # #0d0a12 outline
    [25, 24, 34],     # #191822 jet-black hair / deepest fold
    # Cape & dark charcoal steel armor / Dragonslayer ramp
    [35, 38, 48],     # #232630 dark charcoal cape
    [48, 53, 66],     # #303542 dark iron shadow
    [67, 73, 87],     # #434957 charcoal plate mid
    [92, 99, 115],    # #5c6373 armor highlight / blade dark bevel
    [126, 134, 150],  # #7e8696 Dragonslayer steel mid
    [171, 179, 194],  # #abb3c2 Dragonslayer bright edge
    # Leather straps, belt, boots, hilt wrap
    [43, 28, 20],     # #2b1c14 deep leather shadow
    [71, 46, 30],     # #472e1e brown strap base
    [107, 69, 43],    # #6b452b leather mid
    [148, 99, 62],    # #94633e leather highlight / hilt
    [184, 137, 92],   # #b8895c buckle / tan leather
    # Warm muscular skin ramp
    [110, 66, 44],    # #6e422c deep skin shadow / scar
    [158, 98, 64],    # #9e6240 skin shade
    [199, 133, 88],   # #c78558 skin mid
    [227, 168, 120],  # #e3a878 skin highlight
    [245, 199, 158],  # #f5c79e skin specular
    # Cloth bandages, white front hair streak, slash arc
    [140, 133, 124],  # #8c857c bandage shadow
    [191, 183, 171],  # #bfb7ab bandage mid
    [228, 223, 214],  # #e4dfd6 bandage bright / white streak
    [248, 250, 252],  # #f8fafc pure white slash arc / glint
    # Crossbow muzzle sparks & scar accents
    [168, 44, 36],    # #a82c24 deep red accent
    [232, 106, 36],   # #e86a24 orange spark
    [255, 184, 51],   # #ffb833 gold muzzle flash
    [255, 244, 184],  # #fff4b8 hot spark core
], dtype=np.uint8)

# Master curated 20-color cohesive Obsidian & Crimson palette for Berserker Armor (Ult)
PALETTE_ULT = np.array([
    # Outline & obsidian blacks
    [13, 10, 18],     # #0d0a12 outline
    [22, 20, 30],     # #16141e obsidian deepest black
    [33, 32, 44],     # #21202c obsidian plate shadow
    # Jagged gothic steel armor & dark Dragonslayer
    [47, 49, 63],     # #2f313f gothic steel low
    [65, 68, 84],     # #414454 armor plate mid
    [88, 93, 112],    # #585d70 bevel highlight
    [119, 126, 148],  # #777e94 bright steel rim / fang edge
    [159, 167, 189],  # #9fa7bd metallic specular
    [221, 227, 240],  # #dde3f0 cold steel glint / slash core
    # Warm dark under-armor leather/shadow
    [54, 33, 28],     # #36211c maroon-brown under-suit
    [84, 50, 42],     # #54322a shaded under-plate
    [120, 75, 62],    # #784b3e warm dark leather accent
    # Crimson cape lining, armor seams, glowing wolf eyes (#ff2a3a) & crimson slash
    [56, 11, 18],     # #380b12 deepest crimson shadow
    [92, 16, 27],     # #5c101b dark crimson cape lining
    [135, 21, 37],    # #871525 crimson lining mid
    [181, 28, 48],    # #b51c30 crimson blade edge / crack
    [223, 34, 53],    # #df2235 vivid crimson glow
    [255, 42, 58],    # #ff2a3a contract glowing Berserker eye & slit
    [255, 110, 112],  # #ff6e70 crimson flare
    [255, 212, 214],  # #ffd4d6 hot white-crimson glow core
], dtype=np.uint8)


def rgb_to_lab(rgb: np.ndarray) -> np.ndarray:
    """Vectorized sRGB [0..255] -> CIELAB (float32)."""
    s = rgb.astype(np.float32) / 255.0
    lin = np.where(s <= 0.04045, s / 12.92, ((s + 0.055) / 1.055) ** 2.4)
    r, g, b = lin[..., 0], lin[..., 1], lin[..., 2]
    x = (0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047
    y = (0.2126729 * r + 0.7151522 * g + 0.0721750 * b) / 1.00000
    z = (0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883

    eps = 0.008856
    kappa = 903.3
    fx = np.where(x > eps, np.cbrt(x), (kappa * x + 16.0) / 116.0)
    fy = np.where(y > eps, np.cbrt(y), (kappa * y + 16.0) / 116.0)
    fz = np.where(z > eps, np.cbrt(z), (kappa * z + 16.0) / 116.0)
    L = 116.0 * fy - 16.0
    a = 500.0 * (fx - fy)
    bb = 200.0 * (fy - fz)
    return np.stack([L, a, bb], axis=-1)


PAL_NORM_LAB = rgb_to_lab(PALETTE_NORM)
PAL_ULT_LAB = rgb_to_lab(PALETTE_ULT)


def chroma_key_and_despill(rgb: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Remove #00FF00 chroma green cleanly with border flood-fill + lossless despill."""
    H, W, _ = rgb.shape
    R = rgb[:, :, 0].astype(np.int32)
    G = rgb[:, :, 1].astype(np.int32)
    B = rgb[:, :, 2].astype(np.int32)
    max_rb = np.maximum(R, B)
    g_exc = G - max_rb

    # Strong chroma green (safe anywhere, including interior holes & dark-green ground shadows)
    strong_bg = (
        ((G > 110) & (g_exc > 34))
        | ((G > 82) & (g_exc > 24) & (G * 100 > max_rb * 128))
        | ((G > 36) & (g_exc > 14) & (G * 100 > max_rb * 135))
    )
    # Loose green allowed only when connected to outer background or strong_bg
    loose_bg = ((G > 58) & (g_exc > 14)) | strong_bg

    # Flood fill from strong_bg + borders through loose_bg
    bg = strong_bg.copy()
    bg[0, :] |= loose_bg[0, :]
    bg[-1, :] |= loose_bg[-1, :]
    bg[:, 0] |= loose_bg[:, 0]
    bg[:, -1] |= loose_bg[:, -1]

    # Fast iterative morphological flood within loose_bg (converges in ~4-8 passes for JPEG edges)
    for _ in range(10):
        padded = np.pad(bg, 1, mode="constant", constant_values=False)
        nbr = padded[:-2, 1:-1] | padded[2:, 1:-1] | padded[1:-1, :-2] | padded[1:-1, 2:]
        new_bg = bg | (nbr & loose_bg)
        if np.array_equal(new_bg, bg):
            break
        bg = new_bg

    fg = ~bg
    # Peel 1px green-tinted JPEG fringe pixels touching background
    padded_bg = np.pad(bg, 1, mode="constant", constant_values=True)
    touches_bg = (
        padded_bg[:-2, 1:-1] | padded_bg[2:, 1:-1] | padded_bg[1:-1, :-2] | padded_bg[1:-1, 2:]
    )
    fg &= ~(touches_bg & (g_exc > 7))

    # Second quick peel for faint bright-green anti-aliased fringe
    bg2 = ~fg
    padded_bg2 = np.pad(bg2, 1, mode="constant", constant_values=True)
    touches_bg2 = (
        padded_bg2[:-2, 1:-1] | padded_bg2[2:, 1:-1] | padded_bg2[1:-1, :-2] | padded_bg2[1:-1, 2:]
    )
    fg &= ~(touches_bg2 & (g_exc > 10) & (G > 75))

    # Lossless green despill: Guts has zero green materials; clamp G <= max(R, B)
    clean = rgb.copy()
    clean[:, :, 1] = np.minimum(clean[:, :, 1], np.maximum(clean[:, :, 0], clean[:, :, 2]))
    return clean, fg


def connected_components_8(mask: np.ndarray) -> tuple[np.ndarray, list[dict]]:
    """Fast 8-connected components using numpy row-run labeling + union-find."""
    H, W = mask.shape
    labels = np.zeros((H, W), dtype=np.int32)
    parent: list[int] = [0]
    next_id = 1

    # Encode horizontal runs per row for speed
    prev_runs: list[tuple[int, int, int]] = []  # (x0, x1, label)

    def find(a: int) -> int:
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    def union(a: int, b: int) -> int:
        ra, rb = find(a), find(b)
        if ra != rb:
            if ra < rb:
                parent[rb] = ra
                return ra
            parent[ra] = rb
            return rb
        return ra

    row_runs_all: list[list[tuple[int, int, int]]] = []
    for y in range(H):
        row = mask[y]
        if not row.any():
            prev_runs = []
            row_runs_all.append([])
            continue
        padded = np.concatenate(([False], row, [False]))
        diff = np.diff(padded.astype(np.int8))
        starts = np.where(diff == 1)[0]
        ends = np.where(diff == -1)[0]  # exclusive
        cur_runs: list[tuple[int, int, int]] = []
        p_idx = 0
        n_prev = len(prev_runs)
        for s, e in zip(starts, ends):
            s_i, e_i = int(s), int(e)
            # Advance prev_runs until px1 >= s_i (8-conn allows touching at diagonal px1 == s_i)
            while p_idx < n_prev and prev_runs[p_idx][1] < s_i:
                p_idx += 1
            j = p_idx
            assigned = 0
            while j < n_prev and prev_runs[j][0] <= e_i:
                lbl = find(prev_runs[j][2])
                if assigned == 0:
                    assigned = lbl
                else:
                    assigned = union(assigned, lbl)
                j += 1
            if assigned == 0:
                assigned = next_id
                parent.append(next_id)
                next_id += 1
            cur_runs.append((s_i, e_i, assigned))
        prev_runs = cur_runs
        row_runs_all.append(cur_runs)

    # Remap to contiguous 1..K using a separate array (NEVER mutate parent while calling find!)
    root_map: dict[int, int] = {}
    final_id = [0] * next_id
    k = 0
    for i in range(1, next_id):
        r = find(i)
        if r not in root_map:
            k += 1
            root_map[r] = k
        final_id[i] = root_map[r]

    stats = [
        {"id": i, "area": 0, "x0": W, "y0": H, "x1": -1, "y1": -1, "sx": 0.0, "sy": 0.0}
        for i in range(k + 1)
    ]
    for y, runs in enumerate(row_runs_all):
        for s_i, e_i, lbl in runs:
            cid = final_id[lbl]
            labels[y, s_i:e_i] = cid
            st = stats[cid]
            length = e_i - s_i
            st["area"] += length
            if s_i < st["x0"]:
                st["x0"] = s_i
            if e_i - 1 > st["x1"]:
                st["x1"] = e_i - 1
            if y < st["y0"]:
                st["y0"] = y
            if y > st["y1"]:
                st["y1"] = y
            st["sx"] += 0.5 * (s_i + e_i - 1) * length
            st["sy"] += y * length

    comps = []
    for cid in range(1, k + 1):
        st = stats[cid]
        if st["area"] > 0:
            st["cx"] = st["sx"] / st["area"]
            st["cy"] = st["sy"] / st["area"]
            comps.append(st)
    return labels, comps


def extract_grid_sprites(
    img_path: Path, rows: int, cols: int
) -> list[tuple[np.ndarray, np.ndarray]]:
    """Extract (rows * cols) clean (rgb_crop, fg_mask_crop) tuples in reading order.

    Uses connected-component clustering so wide slash arcs / capes crossing ideal grid
    lines stay 100% attached to their owning sprite without leaking into neighbors.
    """
    im = Image.open(img_path).convert("RGB")
    rgb = np.array(im)
    clean, fg = chroma_key_and_despill(rgb)
    labels, comps = connected_components_8(fg)
    expected = rows * cols

    # Sort by area descending; top `expected` huge components are the main bodies
    comps_by_area = sorted(comps, key=lambda c: c["area"], reverse=True)
    if len(comps_by_area) < expected:
        raise RuntimeError(f"{img_path.name}: found only {len(comps_by_area)} CCs, expected {expected}")

    mains = comps_by_area[:expected]
    # Sort into rows by cy, then within each row left-to-right by cx
    mains_by_y = sorted(mains, key=lambda c: c["cy"])
    ordered: list[dict] = []
    for r in range(rows):
        row_slice = sorted(mains_by_y[r * cols : (r + 1) * cols], key=lambda c: c["cx"])
        ordered.extend(row_slice)

    # Assign secondary components (sparks, dust puffs, detached blade glints) to nearest main body
    attached: list[list[int]] = [[m["id"]] for m in ordered]
    main_ids = {m["id"] for m in ordered}
    for comp in comps_by_area[expected:]:
        if comp["area"] < 14:
            continue  # drop tiny compression speckles
        # Distance from comp bbox to each main body bbox
        best_i = -1
        best_d = 1e9
        for i, m in enumerate(ordered):
            dx = max(0, m["x0"] - comp["x1"], comp["x0"] - m["x1"])
            dy = max(0, m["y0"] - comp["y1"], comp["y0"] - m["y1"])
            d = (dx * dx + dy * dy) ** 0.5
            if d < best_d:
                best_d = d
                best_i = i
        if best_i >= 0 and best_d <= 48.0:
            attached[best_i].append(comp["id"])

    results: list[tuple[np.ndarray, np.ndarray]] = []
    H, W = fg.shape
    for i, cids in enumerate(attached):
        # Compute combined bbox across all attached components
        xs0 = [c["x0"] for c in comps if c["id"] in cids]
        ys0 = [c["y0"] for c in comps if c["id"] in cids]
        xs1 = [c["x1"] for c in comps if c["id"] in cids]
        ys1 = [c["y1"] for c in comps if c["id"] in cids]
        x0 = max(0, min(xs0) - 2)
        y0 = max(0, min(ys0) - 2)
        x1 = min(W - 1, max(xs1) + 2)
        y1 = min(H - 1, max(ys1) + 2)
        sub_lbl = labels[y0 : y1 + 1, x0 : x1 + 1]
        sub_mask = np.isin(sub_lbl, cids)
        sub_rgb = clean[y0 : y1 + 1, x0 : x1 + 1].copy()
        results.append((sub_rgb, sub_mask))
    return results


def measure_upright_body_height(mask: np.ndarray) -> float:
    """Measure true head-to-sole height of an upright sprite (ignoring sword hilt if higher)."""
    ys, xs = np.where(mask)
    if len(xs) == 0:
        return 1.0
    y0, y1 = int(ys.min()), int(ys.max())
    x0, x1 = int(xs.min()), int(xs.max())
    # Head sits in the horizontal spine core (roughly x in [32%, 72%] of sprite width),
    # whereas a diagonally slung sword hilt protrudes on the far left (< 30%).
    # Check both full height and head-band height; if sword hilt protrudes slightly (<8% above head),
    # use head-band height so head aligns right to the 114px Mizu green reference line!
    w = x1 - x0 + 1
    core = mask[:, x0 + int(w * 0.32) : x0 + int(w * 0.72) + 1]
    cys, _ = np.where(core)
    if len(cys) > 0:
        head_y0 = int(cys.min())
        if head_y0 - y0 <= int((y1 - y0 + 1) * 0.14):
            return float(y1 - head_y0 + 1)
    return float(y1 - y0 + 1)


def inpaint_margin_rgb(rgb: np.ndarray, mask: np.ndarray, passes: int = 4) -> np.ndarray:
    """Dilate foreground RGB outward into transparent margin so downscaling never bleeds black/green."""
    out = rgb.copy()
    filled = mask.copy()
    for _ in range(passes):
        pad_f = np.pad(filled, 1, mode="constant", constant_values=False)
        pad_c = np.pad(out.astype(np.int32), ((1, 1), (1, 1), (0, 0)), mode="edge")
        cnt = np.zeros(mask.shape, dtype=np.int32)
        acc = np.zeros((*mask.shape, 3), dtype=np.int32)
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            nf = pad_f[1 + dy : 1 + dy + mask.shape[0], 1 + dx : 1 + dx + mask.shape[1]]
            nc = pad_c[1 + dy : 1 + dy + mask.shape[0], 1 + dx : 1 + dx + mask.shape[1]]
            cnt += nf.astype(np.int32)
            acc += nc * nf[:, :, None]
        todo = (~filled) & (cnt > 0)
        if not todo.any():
            break
        out[todo] = (acc[todo] // cnt[todo, None]).astype(np.uint8)
        filled |= todo
    return out


def quantize_to_palette(rgb: np.ndarray, mask: np.ndarray, pal: np.ndarray, pal_lab: np.ndarray) -> np.ndarray:
    """Quantize opaque pixels to nearest curated palette color in perceptual CIELAB space."""
    out = np.zeros_like(rgb)
    ys, xs = np.where(mask)
    if len(xs) == 0:
        return out
    pts = rgb[ys, xs]
    pts_lab = rgb_to_lab(pts)  # (N, 3)
    # Emphasize chroma slightly so vivid crimson eyes & golden muzzle sparks never map to grey
    weights = np.array([1.0, 1.25, 1.25], dtype=np.float32)
    diff = (pts_lab[:, None, :] - pal_lab[None, :, :]) * weights[None, None, :]
    d2 = np.sum(diff * diff, axis=-1)  # (N, K)
    idx = np.argmin(d2, axis=1)
    out[ys, xs] = pal[idx]
    return out


def apply_crisp_outline(rgb: np.ndarray, mask: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Ensure every sprite has a razor-sharp 1 px #0d0a12 exterior outline & clean binary alpha."""
    H, W = mask.shape
    # Pad by 2 px so outline never clips at edges
    m = np.pad(mask, 2, mode="constant", constant_values=False)
    c = np.pad(rgb, ((2, 2), (2, 2), (0, 0)), mode="constant", constant_values=0)

    # Fill 1px interior pinholes (transparent pixel with all 4 cardinals opaque)
    pm = np.pad(m, 1, mode="constant", constant_values=False)
    n4 = (
        pm[:-2, 1:-1].astype(np.int32)
        + pm[2:, 1:-1].astype(np.int32)
        + pm[1:-1, :-2].astype(np.int32)
        + pm[1:-1, 2:].astype(np.int32)
    )
    pinhole = (~m) & (n4 == 4)
    if pinhole.any():
        m |= pinhole
        c[pinhole] = OUTLINE_RGB

    # Clean outer rim:
    # 1. Existing interior pixels touching background that are already dark (lum < 58) snap to #0d0a12.
    # 2. Where bright interior pixels touch background (e.g. skin, white slash arc, muzzle spark),
    #    add a 1px exterior #0d0a12 outline pixel so every edge is crisply framed without doubling dark lines!
    pm = np.pad(m, 1, mode="constant", constant_values=False)
    has_bg_nbr = (~pm[:-2, 1:-1]) | (~pm[2:, 1:-1]) | (~pm[1:-1, :-2]) | (~pm[1:-1, 2:])
    inner_edge = m & has_bg_nbr
    lum = 0.299 * c[:, :, 0] + 0.587 * c[:, :, 1] + 0.114 * c[:, :, 2]
    dark_inner = inner_edge & (lum < 62.0)
    c[dark_inner] = OUTLINE_RGB

    # Exterior 4-neighbors of NON-dark inner edge pixels get a 1 px #0d0a12 outline
    light_inner = inner_edge & (~dark_inner)
    pl = np.pad(light_inner, 1, mode="constant", constant_values=False)
    need_ext = (~m) & (pl[:-2, 1:-1] | pl[2:, 1:-1] | pl[1:-1, :-2] | pl[1:-1, 2:])
    m |= need_ext
    c[need_ext] = OUTLINE_RGB

    # Crop tightly with 1 px margin
    ys, xs = np.where(m)
    if len(xs) == 0:
        return c, m
    y0, y1 = max(0, int(ys.min())), min(m.shape[0] - 1, int(ys.max()))
    x0, x1 = max(0, int(xs.min())), min(m.shape[1] - 1, int(xs.max()))
    return c[y0 : y1 + 1, x0 : x1 + 1], m[y0 : y1 + 1, x0 : x1 + 1]


def process_sprite(
    sub_rgb: np.ndarray,
    sub_mask: np.ndarray,
    scale: float,
    is_ult: bool,
    spark_filter_boot: bool = False,
) -> tuple[Image.Image, int, int]:
    """Scale-lock, quantize, outline, and compute anti-teleport sole pivots for one sprite."""
    sh, sw = sub_mask.shape
    tw = max(4, int(round(sw * scale)))
    th = max(4, int(round(sh * scale)))

    # 1. Downscale mask cleanly with BOX area filter -> crisp binary threshold
    m_im = Image.fromarray((sub_mask.astype(np.uint8) * 255), mode="L")
    m_small = np.array(m_im.resize((tw, th), Image.Resampling.BOX)) >= 122

    # Remove tiny isolated 1-3 px flecks after downscale
    lbls, comps = connected_components_8(m_small)
    if comps:
        max_area = max(c["area"] for c in comps)
        keep_ids = {c["id"] for c in comps if c["area"] >= max(5, int(max_area * 0.002))}
        m_small = np.isin(lbls, list(keep_ids))

    # 2. Inpaint margin RGB before downscale so zero dark/green bleed enters sprite edges
    rgb_inpainted = inpaint_margin_rgb(sub_rgb, sub_mask, passes=4)
    c_im = Image.fromarray(rgb_inpainted, mode="RGB")
    c_small = np.array(c_im.resize((tw, th), Image.Resampling.BOX))

    # 3. Quantize to unified master palette in CIELAB
    pal = PALETTE_ULT if is_ult else PALETTE_NORM
    pal_lab = PAL_ULT_LAB if is_ult else PAL_NORM_LAB
    c_quant = quantize_to_palette(c_small, m_small, pal, pal_lab)

    # 4. Crisp 1 px #0d0a12 outline & tight crop
    c_out, m_out = apply_crisp_outline(c_quant, m_small)

    # 5. Compute anti-teleport pivots (sole_pivot_x, sole_pivot_y)
    H, W = m_out.shape
    ys, xs = np.where(m_out)
    y_min, y_max = int(ys.min()), int(ys.max())
    body_h = max(1, y_max - y_min + 1)

    # Upper torso/head horizontal median (y in 10%..62% of frame height),
    # weighted toward thick spine/torso columns so long swords, capes, or muzzle sparks never pull pivot_x!
    y_lo = y_min + int(body_h * 0.10)
    y_hi = y_min + int(body_h * 0.62)
    band = m_out[y_lo : y_hi + 1, :]
    # Also compute full column thickness across [10%..75%] to identify torso core vs thin blade/cape
    core_band = m_out[y_lo : y_min + int(body_h * 0.78) + 1, :]
    col_thick = core_band.sum(axis=0)
    max_thick = int(col_thick.max()) if col_thick.size else 0

    if max_thick >= 16 and body_h >= 60:
        # Columns with >= 48% of max vertical thickness are strictly the torso/head core!
        core_cols = col_thick >= max(8, int(max_thick * 0.48))
        b_ys, b_xs = np.where(band & core_cols[None, :])
        if len(b_xs) >= 20:
            pivot_x = int(round(float(np.median(b_xs))))
        else:
            _, b_xs = np.where(band)
            pivot_x = int(round(float(np.median(b_xs)))) if len(b_xs) else W // 2
    else:
        # Flat lying death pose fallback
        _, b_xs = np.where(band)
        pivot_x = int(round(float(np.median(b_xs)))) if len(b_xs) else W // 2

    # Sole pivot Y: real boot sole line!
    # Exclude bright yellow/white muzzle flashes shooting below boots (e.g. shoot_down)
    # and ignore tiny floating cape/dust pixels far behind the legs.
    if spark_filter_boot:
        R = c_out[:, :, 0].astype(np.int32)
        G = c_out[:, :, 1].astype(np.int32)
        is_spark = (R > 205) & (G > 130)
        boot_mask = m_out & (~is_spark)
        # Boots live within ~36 px of spine pivot_x
        x_grid = np.arange(W)[None, :]
        boot_zone = boot_mask & (np.abs(x_grid - pivot_x) <= 38)
        bys, _ = np.where(boot_zone)
        pivot_y = int(bys.max()) if len(bys) else y_max
    else:
        # Ignore isolated far-left cape/dust specks below boots; look within +-46 px of torso pivot
        x_grid = np.arange(W)[None, :]
        foot_zone = m_out & (np.abs(x_grid - pivot_x) <= 48)
        fys, _ = np.where(foot_zone)
        pivot_y = int(fys.max()) if len(fys) else y_max

    # Build final RGBA image with 100% binary alpha (0 or 255)
    rgba = np.zeros((H, W, 4), dtype=np.uint8)
    rgba[:, :, :3] = c_out
    rgba[:, :, 3] = np.where(m_out, 255, 0).astype(np.uint8)
    return Image.fromarray(rgba, mode="RGBA"), pivot_x, pivot_y


@dataclass
class FrameItem:
    clip: str
    idx: int
    img: Image.Image
    px: int
    py: int


def pack_shelf_atlas(
    frames_by_clip: dict[str, list[tuple[Image.Image, int, int]]],
    max_width: int = 2048,
    pad: int = 2,
) -> tuple[Image.Image, dict[str, list[list[int]]]]:
    """Pack all frames into a compact RGBA shelf atlas (sorted by height for tight packing)."""
    items: list[FrameItem] = []
    for cname, seq in frames_by_clip.items():
        for i, (im, px, py) in enumerate(seq):
            items.append(FrameItem(cname, i, im, px, py))

    # Sort tallest first for high packing efficiency
    order = sorted(range(len(items)), key=lambda i: (-items[i].img.height, -items[i].img.width))
    placements: dict[int, tuple[int, int]] = {}
    x, y, shelf_h = pad, pad, 0
    for idx in order:
        w, h = items[idx].img.size
        if x + w + pad > max_width:
            x = pad
            y += shelf_h + pad
            shelf_h = 0
        placements[idx] = (x, y)
        x += w + pad
        if h > shelf_h:
            shelf_h = h

    total_h = y + shelf_h + pad
    # Round height up to multiple of 4 for clean GPU texture alignment
    total_h = ((total_h + 3) // 4) * 4
    atlas = Image.new("RGBA", (max_width, total_h), (0, 0, 0, 0))

    clips_meta: dict[str, list[list[int]]] = {c: [] for c in frames_by_clip}
    for idx, item in enumerate(items):
        ax, ay = placements[idx]
        atlas.paste(item.img, (ax, ay))
        w, h = item.img.size
        clips_meta[item.clip].append([ax, ay, w, h, item.px, item.py])
    return atlas, clips_meta


def write_atlas_gd(path: Path, clips_meta: dict[str, list[list[int]]]) -> None:
    lines = [
        "# Generated by tools/guts_grokimg_gem_cast.py (Grok Imagine Image sprite-sheet pipeline · Gemini).",
        "# One entry per frame at HD density 2.0x: [x, y, w, h, sole_pivot_x, sole_pivot_y].",
        "extends RefCounted",
        "",
        f"const DENSITY := {DENSITY:.1f}",
        "",
        "const CLIPS := {",
    ]
    for cname in sorted(clips_meta.keys()):
        frames = clips_meta[cname]
        lines.append(f'\t"{cname}": [')
        for fi, fr in enumerate(frames):
            prefix = "\t\t" if fi == 0 else "\t\t, "
            lines.append(f"{prefix}{fr} # f{fi}")
        lines.append("\t],")
    lines.append("}")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def build_portrait() -> None:
    src = RAW_DIR / "portrait.jpg"
    if not src.exists():
        raise FileNotFoundError(f"Missing portrait source: {src}")
    im = Image.open(src).convert("RGB")
    # Center-crop square if needed, then crisp Lanczos to 640x640 RGB
    w, h = im.size
    if w != h:
        side = min(w, h)
        l = (w - side) // 2
        t = (h - side) // 2
        im = im.crop((l, t, l + side, t + side))
    im = im.resize((640, 640), Image.Resampling.LANCZOS)
    OUT_PORTRAIT_PNG.parent.mkdir(parents=True, exist_ok=True)
    im.save(OUT_PORTRAIT_PNG, "PNG", optimize=True)
    print(f"Portrait saved: {OUT_PORTRAIT_PNG} ({im.size}, {im.mode})")


def calibrate_sheet_scale(
    cells: list[tuple[np.ndarray, np.ndarray]],
    ref_indices: list[int],
    target_h: float = TARGET_STAND_H,
    mult: float = 1.0,
) -> float:
    """Compute ONE locked scale factor for an entire sheet from upright reference cell(s)."""
    hs = [measure_upright_body_height(cells[i][1]) for i in ref_indices]
    ref_h = float(np.median(hs))
    return (target_h / max(1.0, ref_h)) * mult


def build_all(allow_partial: bool = False) -> None:
    DEBUG_DIR.mkdir(parents=True, exist_ok=True)

    # Load and cache extracted sheets
    sheet_cache: dict[str, list[tuple[np.ndarray, np.ndarray]]] = {}

    def get_sheet(filename: str, rows: int, cols: int) -> list[tuple[np.ndarray, np.ndarray]] | None:
        if filename in sheet_cache:
            return sheet_cache[filename]
        p = RAW_DIR / filename
        if not p.exists():
            if allow_partial:
                print(f"  [SKIP missing] {filename}")
                return None
            raise FileNotFoundError(f"Missing raw sheet: {p}")
        cells = extract_grid_sprites(p, rows, cols)
        sheet_cache[filename] = cells
        return cells

    frames_by_clip: dict[str, list[tuple[Image.Image, int, int]]] = {}
    scale_log: dict[str, float] = {}

    def add_clip(
        cname: str,
        sources: list[tuple[str, int, int, int, float]],
        is_ult: bool = False,
        spark_filter_boot: bool = False,
        airborne_tuck_lock: bool = False,
    ) -> None:
        """Build a clip from list of (filename, rows, cols, cell_idx, locked_scale)."""
        seq: list[tuple[Image.Image, int, int]] = []
        for fname, rows, cols, cidx, sc in sources:
            cells = get_sheet(fname, rows, cols)
            if cells is None:
                return
            sub_rgb, sub_mask = cells[cidx]
            im, px, py = process_sprite(
                sub_rgb, sub_mask, sc, is_ult=is_ult, spark_filter_boot=spark_filter_boot
            )
            seq.append((im, px, py))
        if airborne_tuck_lock and len(seq) > 1:
            # Keep airborne torso/head smooth when knees tuck upward mid-jump/air-dash
            heights = [im.height for im, _, _ in seq]
            ref_h = float(np.percentile(heights, 70))
            adjusted: list[tuple[Image.Image, int, int]] = []
            for im, px, py in seq:
                tuck_lift = max(0, int(round((ref_h - im.height) * 0.72)))
                adjusted.append((im, px, py + tuck_lift))
            seq = adjusted
        frames_by_clip[cname] = seq
        hs = [py - int(np.where(np.array(im)[:, :, 3] > 0)[0].min()) for im, _, py in seq]
        print(f"  {cname:16s}: {len(seq):2d}f  med_h={np.median(hs):5.1f}px  sizes={[im.size for im,_,_ in seq[:3]]}")

    # =========================================================================
    # 1. NORMAL GUTS CLIPS (22 clips)
    # =========================================================================
    print("Processing NORMAL Guts sheets...")

    # idle (8 frames) — MASTER SCALE ANCHOR (114 px head-to-sole)
    s_idle = get_sheet("norm_idle.jpg", 2, 4)
    if s_idle:
        sc_idle = calibrate_sheet_scale(s_idle, [0, 1, 2, 3, 4, 5, 6, 7], TARGET_STAND_H)
        scale_log["norm_idle"] = sc_idle
        add_clip("idle", [("norm_idle.jpg", 2, 4, i, sc_idle) for i in range(8)])

    # walk (14 genuine unique frames smoothly combining norm_walk_a + norm_walk_b!)
    # Biomechanical cycle: Contact R -> Mid R -> Settle R -> Near-Pass R -> Pass R -> Push R -> Reach L
    #                      Contact L -> Mid L -> Settle L -> Near-Pass L -> Pass L -> Push L -> Reach R
    s_wa = get_sheet("norm_walk_a.jpg", 2, 4)
    s_wb = get_sheet("norm_walk_b.jpg", 2, 4)
    if s_wa and s_wb:
        # Calibrate walk_a on upright cells [0, 2, 3, 4, 6, 7] (excluding deep lunge 1, 5)
        sc_wa = calibrate_sheet_scale(s_wa, [0, 2, 3, 4, 6, 7], TARGET_STAND_H)
        # Calibrate walk_b on upright cells [0..7]
        sc_wb = calibrate_sheet_scale(s_wb, [0, 1, 2, 3, 4, 5, 6, 7], TARGET_STAND_H)
        scale_log["norm_walk_a"] = sc_wa
        scale_log["norm_walk_b"] = sc_wb
        walk_plan = [
            ("norm_walk_a.jpg", 2, 4, 0, sc_wa),  # Contact R (wide)
            ("norm_walk_b.jpg", 2, 4, 0, sc_wb),  # Mid-stride R
            ("norm_walk_b.jpg", 2, 4, 1, sc_wb),  # Weight settle R
            ("norm_walk_b.jpg", 2, 4, 2, sc_wb),  # Approaching passing R
            ("norm_walk_a.jpg", 2, 4, 2, sc_wa),  # Passing R (legs together)
            ("norm_walk_b.jpg", 2, 4, 3, sc_wb),  # Push-off R
            ("norm_walk_a.jpg", 2, 4, 3, sc_wa),  # Forward reach L
            ("norm_walk_a.jpg", 2, 4, 4, sc_wa),  # Contact L (wide)
            ("norm_walk_b.jpg", 2, 4, 4, sc_wb),  # Mid-stride L
            ("norm_walk_b.jpg", 2, 4, 5, sc_wb),  # Weight settle L
            ("norm_walk_b.jpg", 2, 4, 6, sc_wb),  # Approaching passing L
            ("norm_walk_a.jpg", 2, 4, 6, sc_wa),  # Passing L (legs together)
            ("norm_walk_b.jpg", 2, 4, 7, sc_wb),  # Push-off L
            ("norm_walk_a.jpg", 2, 4, 7, sc_wa),  # High-step reach R
        ]
        add_clip("walk", walk_plan)

    # melee (8 frames — IMPACT AT INDEX 0; locked to standing recovery cells [6, 7]!)
    s_melee = get_sheet("norm_melee.jpg", 2, 4)
    if s_melee:
        sc_melee = calibrate_sheet_scale(s_melee, [6, 7], TARGET_STAND_H)
        scale_log["norm_melee"] = sc_melee
        add_clip("melee", [("norm_melee.jpg", 2, 4, i, sc_melee) for i in range(8)])

    # air_melee (8 frames — IMPACT AT INDEX 0; locked to same body scale as melee/idle)
    s_amelee = get_sheet("norm_air_melee.jpg", 2, 4)
    if s_amelee:
        # Cells 6, 7 have stretched airborne full-body height slightly shorter than upright standing (~0.94x)
        sc_amelee = calibrate_sheet_scale(s_amelee, [6, 7], TARGET_STAND_H * 0.96)
        scale_log["norm_air_melee"] = sc_amelee
        add_clip("air_melee", [("norm_air_melee.jpg", 2, 4, i, sc_amelee) for i in range(8)])

    # jump (6 frames — calibrated from grounded takeoff cell 0! Skip dark-arm cell 5)
    s_jump = get_sheet("norm_jump.jpg", 2, 4)
    if s_jump:
        sc_jump = calibrate_sheet_scale(s_jump, [0], TARGET_STAND_H)
        scale_log["norm_jump"] = sc_jump
        add_clip("jump", [("norm_jump.jpg", 2, 4, i, sc_jump) for i in [1, 2, 3, 4, 6, 7]], airborne_tuck_lock=True)

    # fall (8 frames — cape billows high above head while legs bend mid-air;
    # calibrated to match idle head & shoulder thickness 1.00x!)
    s_fall = get_sheet("norm_fall.jpg", 2, 4)
    if s_fall:
        sc_fall = calibrate_sheet_scale(s_fall, [1, 2, 4, 5], TARGET_STAND_H * 1.12)
        scale_log["norm_fall"] = sc_fall
        add_clip("fall", [("norm_fall.jpg", 2, 4, i, sc_fall) for i in range(8)])

    # crouch (6 frames — LOCKED strictly to standing upright cell 0!)
    s_crouch = get_sheet("norm_crouch.jpg", 2, 4)
    if s_crouch:
        sc_crouch = calibrate_sheet_scale(s_crouch, [0], TARGET_STAND_H)
        scale_log["norm_crouch"] = sc_crouch
        add_clip("crouch", [("norm_crouch.jpg", 2, 4, i, sc_crouch) for i in [2, 3, 4, 5, 6, 7]])

    # land (4 frames) & wall (4 frames) — LOCKED strictly to standing upright cell [2, 3]!
    s_lw = get_sheet("norm_land_wall.jpg", 2, 4)
    if s_lw:
        sc_lw = calibrate_sheet_scale(s_lw, [2, 3], TARGET_STAND_H)
        scale_log["norm_land_wall"] = sc_lw
        add_clip("land", [("norm_land_wall.jpg", 2, 4, i, sc_lw) for i in [0, 1, 2, 3]])
        add_clip("wall", [("norm_land_wall.jpg", 2, 4, i, sc_lw) for i in [4, 5, 6, 7]])

    # dash (7 frames — LOCKED strictly to standing upright recovery cell [7]!)
    s_dash = get_sheet("norm_dash.jpg", 2, 4)
    if s_dash:
        sc_dash = calibrate_sheet_scale(s_dash, [7], TARGET_STAND_H)
        scale_log["norm_dash"] = sc_dash
        add_clip("dash", [("norm_dash.jpg", 2, 4, i, sc_dash) for i in [1, 2, 3, 4, 5, 6, 7]])

    # air_dash (7 frames — calibrated so airborne head & torso match idle 1.00x!)
    s_adash = get_sheet("norm_air_dash.jpg", 2, 4)
    if s_adash:
        sc_adash = calibrate_sheet_scale(s_adash, [7], TARGET_STAND_H * 1.07)
        scale_log["norm_air_dash"] = sc_adash
        add_clip("air_dash", [("norm_air_dash.jpg", 2, 4, i, sc_adash) for i in [0, 1, 2, 3, 4, 5, 7]], airborne_tuck_lock=True)

    # death (8 frames — LOCKED strictly to standing stagger cell 0!)
    s_death = get_sheet("norm_death.jpg", 2, 4)
    if s_death:
        sc_death = calibrate_sheet_scale(s_death, [0], TARGET_STAND_H)
        scale_log["norm_death"] = sc_death
        add_clip("death", [("norm_death.jpg", 2, 4, i, sc_death) for i in range(8)])

    # Ranged horizontal: aim (4f) & shoot (7f) — calibrated to ~111 px so crossbow sits right on R.BOW 66px line!
    s_ah = get_sheet("norm_aim_shoot_horiz.jpg", 3, 4)
    if s_ah:
        sc_ah = calibrate_sheet_scale(s_ah, [0, 1, 2, 3], 111.0)
        scale_log["norm_aim_shoot_horiz"] = sc_ah
        add_clip("aim", [("norm_aim_shoot_horiz.jpg", 3, 4, i, sc_ah) for i in [0, 1, 2, 3]])
        add_clip("shoot", [("norm_aim_shoot_horiz.jpg", 3, 4, i, sc_ah) for i in [4, 6, 7, 8, 9, 10, 11]])

    # Ranged angled: high (+45°), up (+85°), low (-45°), down (-80°)
    s_high = get_sheet("norm_aim_shoot_high.jpg", 2, 4)
    if s_high:
        sc_high = calibrate_sheet_scale(s_high, [0, 1, 2, 3], 113.0)
        scale_log["norm_aim_shoot_high"] = sc_high
        add_clip("aim_high", [("norm_aim_shoot_high.jpg", 2, 4, i, sc_high) for i in [0, 1, 2, 3]])
        # Skip cell 5 (kick artifact); if norm_aim_shoot_high_v2 exists use it cleanly
        high_shoot_cells = [4, 7, 6, 3]
        add_clip("shoot_high", [("norm_aim_shoot_high.jpg", 2, 4, i, sc_high) for i in high_shoot_cells])

    up_file = "norm_aim_shoot_up_v2.jpg" if (RAW_DIR / "norm_aim_shoot_up_v2.jpg").exists() else "norm_aim_shoot_up.jpg"
    s_up = get_sheet(up_file, 2, 4)
    if s_up:
        # Raised crossbow extends ~30 px above head; calibrate so Guts's HEAD sits right at 114 px!
        sc_up = calibrate_sheet_scale(s_up, [0, 1, 2, 3], 144.0)
        scale_log["norm_aim_shoot_up"] = sc_up
        add_clip("aim_up", [(up_file, 2, 4, i, sc_up) for i in [0, 1, 2, 3]])
        add_clip("shoot_up", [(up_file, 2, 4, i, sc_up) for i in [4, 7, 6, 2]])

    s_low = get_sheet("norm_aim_shoot_low.jpg", 2, 4)
    if s_low:
        sc_low = calibrate_sheet_scale(s_low, [0, 1, 2, 3], 113.0)
        scale_log["norm_aim_shoot_low"] = sc_low
        add_clip("aim_low", [("norm_aim_shoot_low.jpg", 2, 4, i, sc_low) for i in [0, 1, 2, 3]])
        add_clip("shoot_low", [("norm_aim_shoot_low.jpg", 2, 4, i, sc_low) for i in [4, 5, 6, 7]])

    s_down = get_sheet("norm_aim_shoot_down.jpg", 2, 4)
    if s_down:
        sc_down = calibrate_sheet_scale(s_down, [0, 1, 2, 3], 113.0)
        scale_log["norm_aim_shoot_down"] = sc_down
        add_clip("aim_down", [("norm_aim_shoot_down.jpg", 2, 4, i, sc_down) for i in [0, 1, 2, 3]], spark_filter_boot=True)
        # Cell 6 had crossbow switched to right arm -> use clean left-arm frames [4, 5, 7, 2]
        add_clip("shoot_down", [("norm_aim_shoot_down.jpg", 2, 4, i, sc_down) for i in [4, 5, 7, 2]], spark_filter_boot=True)

    # =========================================================================
    # 2. ULTIMATE BERSERKER ARMOR CLIPS (11 clips)
    # =========================================================================
    print("Processing ULTIMATE BERSERKER sheets...")

    # ult_idle (8 frames) — Wolf ears rise ~4px above skull, target ~116 px top-to-sole
    ULT_STAND_H = 116.0
    s_uidle = get_sheet("ult_idle.jpg", 2, 4)
    if s_uidle:
        sc_uidle = calibrate_sheet_scale(s_uidle, [0, 1, 2, 3, 4, 5, 6, 7], ULT_STAND_H)
        scale_log["ult_idle"] = sc_uidle
        add_clip("ult_idle", [("ult_idle.jpg", 2, 4, i, sc_uidle) for i in range(8)], is_ult=True)

    # ult_walk (16 genuine unique frames smoothly combining ult_walk_c + ult_walk_b —
    # both share identical down-left Dragonslayer orientation behind cape, zero flicker!)
    s_uwc = get_sheet("ult_walk_c.jpg", 2, 4)
    s_uwb = get_sheet("ult_walk_b.jpg", 2, 4)
    if s_uwc and s_uwb:
        sc_uwc = calibrate_sheet_scale(s_uwc, [0, 1, 2, 3, 4, 5, 6, 7], ULT_STAND_H)
        sc_uwb = calibrate_sheet_scale(s_uwb, [0, 1, 2, 3, 4, 5, 6, 7], ULT_STAND_H)
        scale_log["ult_walk_c"] = sc_uwc
        scale_log["ult_walk_b"] = sc_uwb
        uwalk_plan = [
            ("ult_walk_c.jpg", 2, 4, 0, sc_uwc),  # Contact R (wide)
            ("ult_walk_b.jpg", 2, 4, 0, sc_uwb),  # Mid-stride R
            ("ult_walk_c.jpg", 2, 4, 1, sc_uwc),  # Weight shift R
            ("ult_walk_b.jpg", 2, 4, 1, sc_uwb),  # Balance R
            ("ult_walk_b.jpg", 2, 4, 2, sc_uwb),  # Near-passing R
            ("ult_walk_c.jpg", 2, 4, 2, sc_uwc),  # Passing R (legs together)
            ("ult_walk_b.jpg", 2, 4, 3, sc_uwb),  # Push-off R
            ("ult_walk_c.jpg", 2, 4, 3, sc_uwc),  # Forward reach L
            ("ult_walk_c.jpg", 2, 4, 4, sc_uwc),  # Contact L (wide)
            ("ult_walk_b.jpg", 2, 4, 4, sc_uwb),  # Mid-stride L
            ("ult_walk_c.jpg", 2, 4, 5, sc_uwc),  # Weight shift L
            ("ult_walk_b.jpg", 2, 4, 5, sc_uwb),  # Balance L
            ("ult_walk_b.jpg", 2, 4, 6, sc_uwb),  # Near-passing L
            ("ult_walk_c.jpg", 2, 4, 6, sc_uwc),  # Passing L (legs together)
            ("ult_walk_b.jpg", 2, 4, 7, sc_uwb),  # Push-off L
            ("ult_walk_c.jpg", 2, 4, 7, sc_uwc),  # Forward reach R
        ]
        add_clip("ult_walk", uwalk_plan, is_ult=True)

    # ult_melee (8 frames — IMPACT AT INDEX 0; locked to standing recovery cells [6, 7])
    s_umelee = get_sheet("ult_melee.jpg", 2, 4)
    if s_umelee:
        sc_umelee = calibrate_sheet_scale(s_umelee, [6, 7], ULT_STAND_H)
        scale_log["ult_melee"] = sc_umelee
        add_clip("ult_melee", [("ult_melee.jpg", 2, 4, i, sc_umelee) for i in range(8)], is_ult=True)

    # ult_air_melee (8 frames — IMPACT AT INDEX 0)
    s_uamelee = get_sheet("ult_air_melee.jpg", 2, 4)
    if s_uamelee:
        sc_uamelee = calibrate_sheet_scale(s_uamelee, [6, 7], ULT_STAND_H * 0.96)
        scale_log["ult_air_melee"] = sc_uamelee
        add_clip("ult_air_melee", [("ult_air_melee.jpg", 2, 4, i, sc_uamelee) for i in range(8)], is_ult=True)

    # ult_jump (7 frames — locked to takeoff cell 0)
    s_ujump = get_sheet("ult_jump.jpg", 2, 4)
    if s_ujump:
        sc_ujump = calibrate_sheet_scale(s_ujump, [0], ULT_STAND_H)
        scale_log["ult_jump"] = sc_ujump
        add_clip("ult_jump", [("ult_jump.jpg", 2, 4, i, sc_ujump) for i in [1, 2, 3, 4, 5, 6, 7]], is_ult=True, airborne_tuck_lock=True)

    # ult_fall (8 frames — crimson cape flares above wolf ears; calibrated so wolf helm matches ult_idle 1.00x!)
    s_ufall = get_sheet("ult_fall.jpg", 2, 4)
    if s_ufall:
        sc_ufall = calibrate_sheet_scale(s_ufall, [1, 2, 4, 5], ULT_STAND_H * 1.08)
        scale_log["ult_fall"] = sc_ufall
        add_clip("ult_fall", [("ult_fall.jpg", 2, 4, i, sc_ufall) for i in range(8)], is_ult=True)

    # ult_crouch (7 frames — sword blade rises up-right above wolf helm; calibrate helm & torso to match ult_idle!)
    s_ucrouch = get_sheet("ult_crouch.jpg", 2, 4)
    if s_ucrouch:
        sc_ucrouch = calibrate_sheet_scale(s_ucrouch, [0, 1, 2, 3], 108.0)
        scale_log["ult_crouch"] = sc_ucrouch
        add_clip("ult_crouch", [("ult_crouch.jpg", 2, 4, i, sc_ucrouch) for i in [1, 2, 3, 4, 5, 6, 7]], is_ult=True)

    # ult_land & ult_wall — LOCKED strictly to standing upright cells [2, 3]!
    s_ulw = get_sheet("ult_land_wall.jpg", 2, 4)
    if s_ulw:
        sc_ulw = calibrate_sheet_scale(s_ulw, [2, 3], ULT_STAND_H)
        scale_log["ult_land_wall"] = sc_ulw
        add_clip("ult_land", [("ult_land_wall.jpg", 2, 4, i, sc_ulw) for i in [0, 1, 2, 3]], is_ult=True)
        add_clip("ult_wall", [("ult_land_wall.jpg", 2, 4, i, sc_ulw) for i in [4, 5, 6, 7]], is_ult=True)

    # ult_dash (7 frames — LOCKED strictly to standing upright recovery cell [7]!)
    s_udash = get_sheet("ult_dash.jpg", 2, 4)
    if s_udash:
        sc_udash = calibrate_sheet_scale(s_udash, [7], ULT_STAND_H)
        scale_log["ult_dash"] = sc_udash
        add_clip("ult_dash", [("ult_dash.jpg", 2, 4, i, sc_udash) for i in [1, 2, 3, 4, 5, 6, 7]], is_ult=True)

    # ult_air_dash (8 frames — calibrated so airborne wolf helm & chest match ult_idle 1.00x!)
    s_uadash = get_sheet("ult_air_dash.jpg", 2, 4)
    if s_uadash:
        sc_uadash = calibrate_sheet_scale(s_uadash, [7], ULT_STAND_H * 1.06)
        scale_log["ult_air_dash"] = sc_uadash
        add_clip("ult_air_dash", [("ult_air_dash.jpg", 2, 4, i, sc_uadash) for i in range(8)], is_ult=True, airborne_tuck_lock=True)

    # =========================================================================
    # 3. PACK ATLAS, WRITE GDSCRIPT & PORTRAIT
    # =========================================================================
    print(f"Packing {len(frames_by_clip)} clips ({sum(len(v) for v in frames_by_clip.values())} total frames)...")
    atlas_img, clips_meta = pack_shelf_atlas(frames_by_clip, max_width=2048, pad=2)
    OUT_ATLAS_PNG.parent.mkdir(parents=True, exist_ok=True)
    atlas_img.save(OUT_ATLAS_PNG, "PNG", optimize=True)
    write_atlas_gd(OUT_ATLAS_GD, clips_meta)
    build_portrait()

    (WORK_DIR / "scales.json").write_text(json.dumps(scale_log, indent=2), encoding="utf-8")
    print(f"Atlas PNG saved: {OUT_ATLAS_PNG} ({atlas_img.size})")
    print(f"Atlas GD  saved: {OUT_ATLAS_GD} ({len(clips_meta)} clips)")


if __name__ == "__main__":
    allow_partial = "--partial" in sys.argv
    build_all(allow_partial=allow_partial)
