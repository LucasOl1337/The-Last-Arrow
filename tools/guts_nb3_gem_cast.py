#!/usr/bin/env python3
"""Bake Guts (Black Swordsman · Google Flow Nano Banana 3 · nb3_gem) into HD 2.0x pixel-art atlas.

Reproducible pipeline (isolated strictly to slug `nb3_gem`):
- Source: 2K Alto native PNG RGBA multi-frame sheets + 2K portrait in `.local/guts-bench/nb3_gem/raw/`.
- Valley-projection cell splitting (`split_grid_valley`) with zero cell bleed.
- LOCKED body scale calibrated from upright standing head-to-sole references (`114 px` @ 2.0x,
  matching Mizu's `111 px` standing silhouette) — NEVER normalized per-clip by bounding-box height.
- Ink-preserving & accent-preserving HD 2.0x pixel-art quantization to a cohesive 22-color Normal /
  26-color Berserker master palette + crisp 1 px `#0d0a12` binary-alpha silhouette outline (0% semi-alpha).
- Anti-teleport upper-torso/head median horizontal anchoring (`sole_pivot_x` in `y in [10%..62%]`)
  and solid-boot-baseline `sole_pivot_y`.
- Melee impact frame locked at index 0 for `melee`, `air_melee`, `ult_melee`, `ult_air_melee`.

Outputs (ONLY `nb3_gem` files):
- `game/dev/cast/knight_guts_nb3_gem.png`
- `game/dev/cast/guts_nb3_gem_atlas.gd`
- `game/dev/ui/guts_nb3_gem.png`
"""
from __future__ import annotations

from collections import deque
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / ".local" / "guts-bench" / "nb3_gem" / "raw"
OUT_CAST = ROOT / "game" / "dev" / "cast"
OUT_UI = ROOT / "game" / "dev" / "ui"

DENSITY = 2.0
# Inner standing height before 1px top + 1px bottom outline -> 114 px exact @ 2.0x
STAND_INNER_N = 113.0
# Berserker Wolf Helmet ears add ~2 px above skull so shoulders/torso match Normal 1:1
STAND_INNER_U = 114.0
SHEET_W = 2048
PAD = 2

# Cohesive 22-color Normal palette + 4 pure Berserker crimson accents = 26 master colors total.
# Normal clips quantize strictly to the 22 Normal colors; Ultimate clips quantize to a pure
# 16-color Obsidian + Steel + Hilt + Crimson subset (ZERO orange/leather bleed onto crimson edges!).
NORMAL_PALETTE_HEX = [
    "#0d0a12",  # 0: 1px outline & deepest ink
    "#191622",  # 1: black hair / deepest cloak & armor shadow
    "#282433",  # 2: dark charcoal plate / cloak shadow
    "#3c384a",  # 3: charcoal plate mid / cloak lit fold
    "#565266",  # 4: plate bevel / Dragonslayer core dark
    "#757286",  # 5: Dragonslayer steel mid / iron arm
    "#9b98ab",  # 6: Dragonslayer bright edge / steel highlight
    "#c8c8d6",  # 7: crisp steel shine / white slash arc mid
    "#f0f2f8",  # 8: white hair forelock / bright slash core
    "#3e2018",  # 9: dark leather strap shadow
    "#6b3926",  # 10: leather strap mid
    "#995a3c",  # 11: leather strap highlight
    "#8c4c3a",  # 12: deep skin shadow / nose scar
    "#be7755",  # 13: skin shadow mid
    "#df9d74",  # 14: skin base
    "#f4c19a",  # 15: skin highlight
    "#7c6d5c",  # 16: bandage / hilt wrap shadow
    "#b4a28a",  # 17: bandage / hilt wrap mid
    "#dfd1b8",  # 18: bandage / hilt wrap highlight
    "#b84a18",  # 19: crossbow muzzle orange dark
    "#ef8824",  # 20: crossbow muzzle orange vivid
    "#ffd65c",  # 21: crossbow muzzle bright gold
]

ULT_EXTRA_HEX = [
    "#4b0a16",  # 22: dark crimson cloak lining shadow
    "#8f1324",  # 23: deep crimson cloak inner / seam base
    "#d91b32",  # 24: vivid crimson blade edge / slash arc
    "#ff2a3a",  # 25: glowing crimson Wolf Helmet eyes (#ff2a3a) & slash core
]

# Pure Berserker subset: ink/armor/steel (0..8) + hilt wrap (16..18) + pure crimson (22..25) = 16 colors!
ULT_PALETTE_HEX = NORMAL_PALETTE_HEX[:9] + NORMAL_PALETTE_HEX[16:19] + ULT_EXTRA_HEX


def hex_to_rgb(hexes: list[str]) -> np.ndarray:
    return np.array(
        [[int(h[1:3], 16), int(h[3:5], 16), int(h[5:7], 16)] for h in hexes],
        dtype=np.float32,
    )


PAL_N = hex_to_rgb(NORMAL_PALETTE_HEX)
PAL_U = hex_to_rgb(ULT_PALETTE_HEX)
INK_RGB = np.array([13, 10, 18], dtype=np.uint8)


def crop_alpha(im: Image.Image, pad: int = 2, thr: int = 16) -> Image.Image:
    im = im.convert("RGBA")
    arr = np.array(im)
    ys, xs = np.where(arr[:, :, 3] > thr)
    if len(xs) == 0:
        return im
    return im.crop((
        max(0, int(xs.min()) - pad),
        max(0, int(ys.min()) - pad),
        min(im.width, int(xs.max()) + pad + 1),
        min(im.height, int(ys.max()) + pad + 1),
    ))


def split_grid_valley(
    path: Path, rows: int, cols: int, thr: int = 16
) -> list[list[Image.Image]]:
    """Split a native RGBA sprite sheet along minimum-alpha projection valleys."""
    im = Image.open(path).convert("RGBA")
    arr = np.array(im)
    a = arr[:, :, 3] > thr
    H, W = a.shape

    row_proj = a.sum(axis=1)
    y_splits = [0]
    for r in range(1, rows):
        ctr = int(H * r / rows)
        lo, hi = max(0, ctr - int(H * 0.14)), min(H, ctr + int(H * 0.14))
        y_splits.append(lo + int(np.argmin(row_proj[lo:hi])))
    y_splits.append(H)

    grid: list[list[Image.Image]] = []
    for r in range(rows):
        y0, y1 = y_splits[r], y_splits[r + 1]
        col_proj = a[y0:y1, :].sum(axis=0)
        x_splits = [0]
        for c in range(1, cols):
            ctr = int(W * c / cols)
            lo, hi = max(0, ctr - int(W * 0.10)), min(W, ctr + int(W * 0.10))
            x_splits.append(lo + int(np.argmin(col_proj[lo:hi])))
        x_splits.append(W)

        row_imgs: list[Image.Image] = []
        for c in range(cols):
            cell = im.crop((x_splits[c], y0, x_splits[c + 1], y1))
            row_imgs.append(crop_alpha(cell, pad=2, thr=thr))
        grid.append(row_imgs)
    return grid


def raw_height(im: Image.Image, thr: int = 80) -> int:
    arr = np.array(im.convert("RGBA"))
    ys = np.where(arr[:, :, 3] > thr)[0]
    return int(ys.max() - ys.min() + 1) if len(ys) else im.height


def raw_head_to_sole(im: Image.Image, thr: int = 128) -> int:
    """Measure head-to-sole height in central torso column (ignores raised weapon/arm above skull)."""
    arr = np.array(im.convert("RGBA"))
    a = arr[:, :, 3] > thr
    ys, xs = np.where(a)
    if len(xs) == 0:
        return im.height
    row_counts = np.bincount(ys, minlength=im.height)
    solid_rows = np.where(row_counts >= 12)[0]
    sole_y = int(solid_rows[-1]) if len(solid_rows) else int(ys.max())
    torso = (ys >= im.height * 0.35) & (ys <= im.height * 0.78)
    tx = int(np.median(xs[torso])) if np.any(torso) else int(np.median(xs))
    half_w = max(12, int(round(im.width * 0.08)))
    band = a[:, max(0, tx - half_w) : min(im.width, tx + half_w + 1)]
    head_ys = np.where(band.any(axis=1))[0]
    head_y = int(head_ys[0]) if len(head_ys) else int(ys.min())
    return max(1, sole_y - head_y)


def remove_tiny_specks(mask: np.ndarray, min_area: int = 4) -> np.ndarray:
    """Keep main sprite body and valid slash/spark clusters (>= min_area px), drop isolated dust."""
    H, W = mask.shape
    visited = np.zeros((H, W), dtype=bool)
    out = np.zeros((H, W), dtype=bool)
    for y in range(H):
        for x in range(W):
            if mask[y, x] and not visited[y, x]:
                comp = []
                q = deque([(y, x)])
                visited[y, x] = True
                while q:
                    cy, cx = q.popleft()
                    comp.append((cy, cx))
                    for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                        ny, nx = cy + dy, cx + dx
                        if 0 <= ny < H and 0 <= nx < W and mask[ny, nx] and not visited[ny, nx]:
                            visited[ny, nx] = True
                            q.append((ny, nx))
                if len(comp) >= min_area:
                    for cy, cx in comp:
                        out[cy, cx] = True
    return out


def pixelize_hd2x(im: Image.Image, scale: float, is_ult: bool = False) -> Image.Image:
    """Downsample cleanly to HD 2.0x pixel art with cohesive palette, ink/accent preservation,
    binary alpha (0/255), and crisp 1 px `#0d0a12` external silhouette outline."""
    src = im.convert("RGBA")
    arr = np.array(src, dtype=np.float32)

    # Pre-multiply RGB by alpha so transparent pixels never bleed dark halos during resize
    a_f = arr[:, :, 3:4] / 255.0
    pm_rgb = arr[:, :, :3] * a_f

    nw = max(4, int(round(src.width * scale)))
    nh = max(4, int(round(src.height * scale)))

    # Premultiplied resize via LANCZOS gives crisp, artifact-free pixel cluster averages
    rgb_im = Image.fromarray(np.clip(pm_rgb, 0, 255).astype(np.uint8), "RGB").resize(
        (nw, nh), Image.Resampling.LANCZOS
    )
    a_im = Image.fromarray(arr[:, :, 3].astype(np.uint8), "L").resize(
        (nw, nh), Image.Resampling.LANCZOS
    )

    # Also compute a sharp BOX/NEAREST accent probe for tiny bright highlights (crimson eyes, white forelock, gold sparks)
    box_im = src.resize((nw, nh), Image.Resampling.BOX)
    box_arr = np.array(box_im, dtype=np.float32)

    a_ds = np.array(a_im, dtype=np.float32)
    mask = a_ds >= 122.0
    mask = remove_tiny_specks(mask, min_area=4)

    # Un-premultiply RGB cleanly inside opaque mask
    rgb_ds = np.array(rgb_im, dtype=np.float32)
    safe_a = np.maximum(a_ds / 255.0, 0.25)[:, :, None]
    rgb_clean = np.clip(rgb_ds / safe_a, 0.0, 255.0)

    # Preserve tiny vivid accents (crimson wolf eyes/seams, golden crossbow muzzle flash, white hair forelock)
    # when LANCZOS slightly softens them against dark armor
    box_rgb = box_arr[:, :, :3]
    if is_ult:
        # Vivid crimson eyes / glowing seams
        crimson_probe = (box_rgb[:, :, 0] > 145) & ((box_rgb[:, :, 0] - box_rgb[:, :, 1]) > 55) & mask
        rgb_clean[crimson_probe] = np.maximum(rgb_clean[crimson_probe], box_rgb[crimson_probe])
    else:
        # Golden muzzle flash sparks & white hair forelock
        gold_probe = (box_rgb[:, :, 0] > 185) & (box_rgb[:, :, 1] > 95) & (box_rgb[:, :, 2] < 115) & mask
        white_probe = (box_rgb[:, :, 0] > 205) & (box_rgb[:, :, 1] > 205) & (box_rgb[:, :, 2] > 205) & mask
        rgb_clean[gold_probe] = np.maximum(rgb_clean[gold_probe], box_rgb[gold_probe])
        rgb_clean[white_probe] = np.maximum(rgb_clean[white_probe], box_rgb[white_probe])

    # Perceptually weighted nearest-color mapping to cohesive Master Palette (22 Normal / 26 Ult)
    pal = PAL_U if is_ult else PAL_N
    out = np.zeros((nh + 2, nw + 2, 4), dtype=np.uint8)

    if np.any(mask):
        pix = rgb_clean[mask]  # (N, 3)
        # Redmean-inspired perceptual weights + chroma preservation so warm skin/leather/crimson stay vivid
        diff = pix[:, None, :] - pal[None, :, :]  # (N, P, 3)
        # Weight RGB channels (2, 4, 3) + chroma penalty
        w = np.array([2.2, 4.0, 2.8], dtype=np.float32)
        dist = np.sum((diff ** 2) * w[None, None, :], axis=2)

        # Slightly boost chroma match so saturated skin/leather/crimson/gold pixels prefer saturated palette entries
        pix_sat = pix.max(axis=1) - pix.min(axis=1)
        pal_sat = pal.max(axis=1) - pal.min(axis=1)
        sat_diff = pix_sat[:, None] - pal_sat[None, :]
        dist += 1.4 * (sat_diff ** 2)

        nearest = np.argmin(dist, axis=1)
        mapped = pal[nearest].astype(np.uint8)

        # Place inside 1px-padded canvas for external 1px #0d0a12 outline
        canvas_mask = np.zeros((nh + 2, nw + 2), dtype=bool)
        canvas_mask[1:-1, 1:-1] = mask
        out[1:-1, 1:-1, :3][mask] = mapped
        out[1:-1, 1:-1, 3][mask] = 255

        # Crisp 1 px 4-connected external silhouette outline in exact #0d0a12 (binary alpha 255)
        dil = canvas_mask.copy()
        dil[1:, :] |= canvas_mask[:-1, :]
        dil[:-1, :] |= canvas_mask[1:, :]
        dil[:, 1:] |= canvas_mask[:, :-1]
        dil[:, :-1] |= canvas_mask[:, 1:]
        outline = dil & (~canvas_mask)
        out[outline, :3] = INK_RGB
        out[outline, 3] = 255

    return crop_alpha(Image.fromarray(out, "RGBA"), pad=0, thr=127)


def sole_pivot(
    im: Image.Image,
    x_mode: str = "torso",
    x_bias: float = 0.5,
    y_offset: int = 0,
    min_sole_row_px: int = 6,
) -> tuple[int, int]:
    """Anti-teleport pivot:
    - sole_pivot_x: horizontal median of upper torso & head (y in 10%..62%), ignoring long swords/capes.
    - sole_pivot_y: lowest solid boot row (>= min_sole_row_px opaque pixels), ignoring sparks/cape wisps.
    """
    arr = np.array(im.convert("RGBA"))
    a = arr[:, :, 3] > 127
    # Exclude bright golden/crimson muzzle-spark pixels when finding solid armored boot soles
    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]
    is_spark = (r > 180) & (g > 110) & (b < 110)
    solid_body = a & (~is_spark)
    ys_sole, _ = np.where(solid_body)
    ys, xs = np.where(a)
    if len(xs) == 0:
        return im.width // 2, im.height - 1

    row_counts = np.bincount(ys_sole if len(ys_sole) else ys, minlength=im.height)
    solid_rows = np.where(row_counts >= min_sole_row_px)[0]
    y_max = int(solid_rows[-1]) if len(solid_rows) > 0 else int(ys.max())

    if x_mode == "wall":
        px = int(round(im.width * x_bias))
    elif x_mode == "death":
        px = int(round(float(np.median(xs))))
    else:
        # Strict contract rule: upper torso / head median X (10%..62% height)
        lo = int(round(im.height * 0.10))
        hi = int(round(im.height * 0.62))
        torso = (ys >= lo) & (ys <= hi)
        if np.any(torso):
            txs = xs[torso]
            # Trim extreme horizontal outliers (extended sword blade / streaming cape tips)
            # by focusing on the core body cluster [p15..p85] before taking median!
            q15, q85 = np.percentile(txs, [15, 85])
            core = txs[(txs >= q15) & (txs <= q85)]
            px = int(round(float(np.median(core)) if len(core) else float(np.median(txs))))
        else:
            px = int(round(float(np.median(xs))))

    py = max(1, min(im.height - 1, y_max + y_offset))
    return px, py


def smooth_cycle_pivots(
    frames: list[tuple[Image.Image, tuple[int, int]]],
    max_step_px: float = 7.0,
) -> list[tuple[Image.Image, tuple[int, int]]]:
    """Verify consecutive full-centroid shift in a looping cycle and gently nudge pivot_x
    by at most a few pixels ONLY if sword/cloak sway causes centroid jitter > max_step_px."""
    if len(frames) < 2:
        return frames
    cxs = []
    for im, (px, py) in frames:
        arr = np.array(im)
        _, xs = np.where(arr[:, :, 3] > 80)
        cxs.append(float(xs.mean()) - px if len(xs) else 0.0)
    med_cx = float(np.median(cxs))
    adjusted = []
    for (im, (px, py)), cx in zip(frames, cxs):
        # Clamp extreme horizontal centroid outlier smoothly toward cycle median
        delta = cx - med_cx
        if abs(delta) > max_step_px * 0.45:
            shift = int(round(delta - np.sign(delta) * (max_step_px * 0.40)))
            px = max(1, min(im.width - 2, px + shift))
        adjusted.append((im, (px, py)))
    return adjusted


def build() -> None:
    # 1. Selection portrait: 640x640 RGB PNG in game/dev/ui/guts_nb3_gem.png
    OUT_UI.mkdir(parents=True, exist_ok=True)
    port_src = next(
        (SRC / n for n in ("portrait.jpg", "portrait.png", "portrait.jpeg") if (SRC / n).exists()),
        None,
    )
    if port_src is None:
        raise FileNotFoundError(f"Portrait missing in {SRC}")
    port = Image.open(port_src).convert("RGB").resize((640, 640), Image.Resampling.LANCZOS)
    port_out = OUT_UI / "guts_nb3_gem.png"
    port.save(port_out, format="PNG", optimize=True)
    print(f"Portrait saved: {port_out} ({port.size} {port.mode})")

    # 2. Split all 29 native RGBA 2K sheets by valley projection
    s_n_idle = split_grid_valley(SRC / "n_idle.png", 2, 4)
    s_n_walk_a = split_grid_valley(SRC / "n_walk_a.png", 2, 3)
    s_n_walk_b = split_grid_valley(SRC / "n_walk_b.png", 2, 3)
    s_n_melee = split_grid_valley(SRC / "n_melee.png", 2, 4)
    s_n_air_melee = split_grid_valley(SRC / "n_air_melee.png", 2, 3)
    s_n_aim_land = split_grid_valley(SRC / "n_aim_land.png", 2, 4)
    s_n_shoot = split_grid_valley(SRC / "n_shoot.png", 2, 3)
    s_n_ang_high = split_grid_valley(SRC / "n_ang_high.png", 2, 4)
    s_n_ang_up = split_grid_valley(SRC / "n_ang_up.png", 2, 4)
    s_n_ang_low = split_grid_valley(SRC / "n_ang_low.png", 2, 4)
    s_n_ang_down = split_grid_valley(SRC / "n_ang_down.png", 2, 4)
    s_n_jump = split_grid_valley(SRC / "n_jump.png", 2, 3)
    s_n_fall = split_grid_valley(SRC / "n_fall.png", 2, 3)
    s_n_crouch = split_grid_valley(SRC / "n_crouch.png", 2, 3)
    s_n_dash = split_grid_valley(SRC / "n_dash.png", 2, 3)
    s_n_air_dash = split_grid_valley(SRC / "n_air_dash.png", 2, 3)
    s_n_wall = split_grid_valley(SRC / "n_wall.png", 2, 2)
    s_n_death = split_grid_valley(SRC / "n_death.png", 2, 3)

    s_u_idle = split_grid_valley(SRC / "u_idle.png", 2, 4)
    s_u_walk_a = split_grid_valley(SRC / "u_walk_a.png", 2, 3)
    s_u_walk_b = split_grid_valley(SRC / "u_walk_b.png", 2, 3)
    s_u_melee = split_grid_valley(SRC / "u_melee.png", 2, 4)
    s_u_air_melee = split_grid_valley(SRC / "u_air_melee.png", 2, 3)
    s_u_jump = split_grid_valley(SRC / "u_jump.png", 2, 3)
    s_u_fall = split_grid_valley(SRC / "u_fall.png", 2, 3)
    s_u_crouch = split_grid_valley(SRC / "u_crouch.png", 2, 3)
    s_u_dash = split_grid_valley(SRC / "u_dash.png", 2, 3)
    s_u_air_dash = split_grid_valley(SRC / "u_air_dash.png", 2, 3)
    s_u_land_wall = split_grid_valley(SRC / "u_land_wall.png", 2, 4)

    flat = lambda g: [im for row in g for im in row]

    # 3. LOCKED BODY SCALE CALIBRATION (calibrated ONLY from upright standing frames!)
    # Normal sheets
    k_n_idle = STAND_INNER_N / float(np.median([raw_height(im) for im in flat(s_n_idle)]))
    # Running strides lean slightly forward (~97% of standing vertical height -> 109 px inner + 2px outline = 111 px)
    n_wa_tall = [raw_height(flat(s_n_walk_a)[i]) for i in (0, 2, 3, 4, 5)]
    n_wb_tall = [raw_height(flat(s_n_walk_b)[i]) for i in (0, 2, 3, 4, 5)]
    k_n_walk_a = (STAND_INNER_N * 0.985) / float(np.median(n_wa_tall))
    k_n_walk_b = (STAND_INNER_N * 0.985) / float(np.median(n_wb_tall))

    # Melee calibrated strictly from upright standing recovery frame 7 (NEVER from wide swing bbox!)
    k_n_melee = STAND_INNER_N / float(raw_height(flat(s_n_melee)[7]))

    # Aim / Land calibrated from upright Row 0 aim frames + upright land[3]
    k_n_aim_land = STAND_INNER_N / float(np.median([raw_height(im) for im in s_n_aim_land[0]] + [raw_height(s_n_aim_land[1][3])]))
    k_n_shoot = STAND_INNER_N / float(np.median([raw_height(im) for im in flat(s_n_shoot)]))

    # Directional aim/shoot calibrated by head-to-sole on Row 0 (ignores crossbow raised above head!)
    k_n_ang_high = STAND_INNER_N / float(np.median([raw_head_to_sole(im) for im in s_n_ang_high[0]]))
    k_n_ang_up = STAND_INNER_N / float(np.median([raw_head_to_sole(im) for im in s_n_ang_up[0]]))
    k_n_ang_low = STAND_INNER_N / float(np.median([raw_head_to_sole(im) for im in s_n_ang_low[0]]))
    # aim_down leans slightly forward (~96% vertical height)
    k_n_ang_down = (STAND_INNER_N * 0.96) / float(np.median([raw_head_to_sole(im) for im in s_n_ang_down[0]]))

    # Crouch, Dash, Death each have an upright standing anchor frame RIGHT ON THE SHEET!
    k_n_crouch = STAND_INNER_N / float(raw_height(flat(s_n_crouch)[0]))
    k_n_dash = STAND_INNER_N / float(raw_height(flat(s_n_dash)[5]))
    k_n_death = STAND_INNER_N / float(raw_height(flat(s_n_death)[0]))

    # Airborne 2x3 Normal sheets (no straight standing frame) inherit the LOCKED 2x3 standing body scale!
    k_n_2x3_locked = float(np.median([k_n_walk_a, k_n_walk_b, k_n_crouch, k_n_dash, k_n_death]))
    k_n_jump = k_n_2x3_locked
    k_n_fall = k_n_2x3_locked
    k_n_air_melee = k_n_2x3_locked
    k_n_air_dash = k_n_2x3_locked

    # Wall sheet is 2x2 in 2048x2048 (cell height 1024 vs 765 in 16:9 -> ratio 0.747; braced crouch ~95% standing)
    k_n_wall = (STAND_INNER_N * 0.96) / float(np.median([raw_height(im) for im in flat(s_n_wall)]))

    # Ultimate Berserker sheets
    k_u_idle = STAND_INNER_U / float(np.median([raw_height(im) for im in flat(s_u_idle)]))
    u_wa_tall = [raw_height(flat(s_u_walk_a)[i]) for i in (0, 2, 3, 4, 5)]
    u_wb_tall = [raw_height(flat(s_u_walk_b)[i]) for i in (0, 2, 3, 4, 5)]
    k_u_walk_a = (STAND_INNER_U * 0.985) / float(np.median(u_wa_tall))
    k_u_walk_b = (STAND_INNER_U * 0.985) / float(np.median(u_wb_tall))
    k_u_melee = STAND_INNER_U / float(raw_height(flat(s_u_melee)[7]))
    k_u_crouch = STAND_INNER_U / float(raw_height(flat(s_u_crouch)[0]))
    k_u_dash = STAND_INNER_U / float(raw_height(flat(s_u_dash)[5]))
    k_u_land_wall = STAND_INNER_U / float(raw_height(s_u_land_wall[0][3]))

    # Airborne 2x3 Ultimate sheets inherit the LOCKED 2x3 Ultimate standing body scale!
    k_u_2x3_locked = float(np.median([k_u_walk_a, k_u_walk_b, k_u_crouch, k_u_dash]))
    k_u_jump = k_u_2x3_locked
    k_u_fall = k_u_2x3_locked
    k_u_air_melee = k_u_2x3_locked
    k_u_air_dash = k_u_2x3_locked

    print(
        f"Locked scales Normal: idle={k_n_idle:.4f} walk={k_n_walk_a:.4f}/{k_n_walk_b:.4f} "
        f"melee={k_n_melee:.4f} shoot={k_n_shoot:.4f} crouch={k_n_crouch:.4f} dash={k_n_dash:.4f} "
        f"air_2x3={k_n_2x3_locked:.4f} wall={k_n_wall:.4f}"
    )
    print(
        f"Locked scales Ult:    idle={k_u_idle:.4f} walk={k_u_walk_a:.4f}/{k_u_walk_b:.4f} "
        f"melee={k_u_melee:.4f} crouch={k_u_crouch:.4f} dash={k_u_dash:.4f} "
        f"land_wall={k_u_land_wall:.4f} air_2x3={k_u_2x3_locked:.4f}"
    )

    # 4. Bake all 33 clips with crisp HD 2.0x pixel art & anti-teleport pivots
    clips_imgs: dict[str, list[tuple[Image.Image, tuple[int, int]]]] = {}

    def bake_list(
        imgs: list[Image.Image],
        scale: float,
        is_ult: bool = False,
        x_mode: str = "torso",
        x_bias: float = 0.5,
        smooth_loop: bool = False,
    ) -> list[tuple[Image.Image, tuple[int, int]]]:
        res = []
        for raw_im in imgs:
            px_im = pixelize_hd2x(raw_im, scale, is_ult=is_ult)
            piv = sole_pivot(px_im, x_mode=x_mode, x_bias=x_bias)
            res.append((px_im, piv))
        if smooth_loop:
            res = smooth_cycle_pivots(res, max_step_px=7.0)
        return res

    # Normal clips (22)
    clips_imgs["idle"] = bake_list(flat(s_n_idle), k_n_idle, smooth_loop=True)
    walk_a_baked = bake_list(flat(s_n_walk_a), k_n_walk_a)
    walk_b_baked = bake_list(flat(s_n_walk_b), k_n_walk_b)
    clips_imgs["walk"] = smooth_cycle_pivots(walk_a_baked + walk_b_baked, max_step_px=7.0)
    clips_imgs["melee"] = bake_list(flat(s_n_melee), k_n_melee)
    clips_imgs["air_melee"] = bake_list(flat(s_n_air_melee), k_n_air_melee)
    # Aim: use all 4 fully extended horizontal crossbow frames (n_aim_land Row 0 cols 1,2,3 + n_shoot[5])
    # so aim[0]..aim[3] stay locked dead-on the R.BOW red line (~66 px above soles) and match shoot[0] 1:1!
    aim_raw = [s_n_aim_land[0][1], s_n_aim_land[0][2], s_n_aim_land[0][3], flat(s_n_shoot)[5]]
    aim_scales = [k_n_aim_land, k_n_aim_land, k_n_aim_land, k_n_shoot]
    aim_baked = []
    for raw_im, sc in zip(aim_raw, aim_scales):
        px_im = pixelize_hd2x(raw_im, sc, is_ult=False)
        aim_baked.append((px_im, sole_pivot(px_im)))
    clips_imgs["aim"] = smooth_cycle_pivots(aim_baked, max_step_px=7.0)
    clips_imgs["land"] = bake_list(s_n_aim_land[1], k_n_aim_land)
    clips_imgs["shoot"] = bake_list(flat(s_n_shoot), k_n_shoot, smooth_loop=True)
    clips_imgs["aim_high"] = bake_list(s_n_ang_high[0], k_n_ang_high, smooth_loop=True)
    clips_imgs["shoot_high"] = bake_list(s_n_ang_high[1], k_n_ang_high, smooth_loop=True)
    clips_imgs["aim_up"] = bake_list(s_n_ang_up[0], k_n_ang_up, smooth_loop=True)
    clips_imgs["shoot_up"] = bake_list(s_n_ang_up[1], k_n_ang_up, smooth_loop=True)
    clips_imgs["aim_low"] = bake_list(s_n_ang_low[0], k_n_ang_low, smooth_loop=True)
    clips_imgs["shoot_low"] = bake_list(s_n_ang_low[1], k_n_ang_low, smooth_loop=True)
    clips_imgs["aim_down"] = bake_list(s_n_ang_down[0], k_n_ang_down, smooth_loop=True)
    clips_imgs["shoot_down"] = bake_list(s_n_ang_down[1], k_n_ang_down, smooth_loop=True)
    clips_imgs["jump"] = bake_list(flat(s_n_jump), k_n_jump)
    clips_imgs["fall"] = bake_list(flat(s_n_fall), k_n_fall)
    # Crouch: calibrated on standing frame 0, then start immediately in visibly crouched poses [1,2,3,4,5]
    # + deep landing crouch (n_aim_land[1][1]) at locked scale so frame 0 is already crouched and frame 5 holds deepest crouch!
    crouch_baked = bake_list(flat(s_n_crouch)[1:], k_n_crouch)
    crouch_deep_im = pixelize_hd2x(s_n_aim_land[1][1], k_n_aim_land, is_ult=False)
    crouch_baked.append((crouch_deep_im, sole_pivot(crouch_deep_im)))
    clips_imgs["crouch"] = crouch_baked
    clips_imgs["wall"] = bake_list(flat(s_n_wall), k_n_wall, x_mode="wall", x_bias=0.62)
    clips_imgs["dash"] = bake_list(flat(s_n_dash), k_n_dash)
    clips_imgs["air_dash"] = bake_list(flat(s_n_air_dash), k_n_air_dash)
    clips_imgs["death"] = bake_list(flat(s_n_death), k_n_death, x_mode="death")

    # Ultimate Berserker clips (11)
    clips_imgs["ult_idle"] = bake_list(flat(s_u_idle), k_u_idle, is_ult=True, smooth_loop=True)
    u_walk_a_baked = bake_list(flat(s_u_walk_a), k_u_walk_a, is_ult=True)
    u_walk_b_baked = bake_list(flat(s_u_walk_b), k_u_walk_b, is_ult=True)
    clips_imgs["ult_walk"] = smooth_cycle_pivots(u_walk_a_baked + u_walk_b_baked, max_step_px=7.0)
    clips_imgs["ult_melee"] = bake_list(flat(s_u_melee), k_u_melee, is_ult=True)
    clips_imgs["ult_air_melee"] = bake_list(flat(s_u_air_melee), k_u_air_melee, is_ult=True)
    clips_imgs["ult_jump"] = bake_list(flat(s_u_jump), k_u_jump, is_ult=True)
    clips_imgs["ult_fall"] = bake_list(flat(s_u_fall), k_u_fall, is_ult=True)
    clips_imgs["ult_land"] = bake_list(s_u_land_wall[0], k_u_land_wall, is_ult=True)
    # Ult crouch: calibrated on standing frame 0, then start immediately in visibly crouched poses [1..5] + deep land crouch[1]
    u_crouch_baked = bake_list(flat(s_u_crouch)[1:], k_u_crouch, is_ult=True)
    u_crouch_deep = pixelize_hd2x(s_u_land_wall[0][1], k_u_land_wall, is_ult=True)
    u_crouch_baked.append((u_crouch_deep, sole_pivot(u_crouch_deep)))
    clips_imgs["ult_crouch"] = u_crouch_baked
    clips_imgs["ult_wall"] = bake_list(s_u_land_wall[1], k_u_land_wall, is_ult=True, x_mode="wall", x_bias=0.62)
    clips_imgs["ult_dash"] = bake_list(flat(s_u_dash), k_u_dash, is_ult=True)
    clips_imgs["ult_air_dash"] = bake_list(flat(s_u_air_dash), k_u_air_dash, is_ult=True)

    # 5. Shelf-pack all unique frames into SHEET_W RGBA PNG atlas
    entries: list[tuple[str, int, Image.Image, tuple[int, int]]] = []
    for cname, seq in clips_imgs.items():
        for idx, (im, piv) in enumerate(seq):
            entries.append((cname, idx, im, piv))

    # Sort tallest first for compact shelf packing
    order = sorted(range(len(entries)), key=lambda i: (-entries[i][2].height, entries[i][0], entries[i][1]))
    placed: dict[tuple[str, int], list[int]] = {}
    x, y, row_h = PAD, PAD, 0
    for i in order:
        cname, idx, im, (px, py) = entries[i]
        if x + im.width + PAD > SHEET_W:
            x = PAD
            y += row_h + PAD
            row_h = 0
        placed[(cname, idx)] = [x, y, im.width, im.height, px, py]
        x += im.width + PAD
        row_h = max(row_h, im.height)
    sheet_h = y + row_h + PAD

    atlas_im = Image.new("RGBA", (SHEET_W, sheet_h), (0, 0, 0, 0))
    for cname, idx, im, _ in entries:
        rx, ry = placed[(cname, idx)][0], placed[(cname, idx)][1]
        atlas_im.paste(im, (rx, ry))

    OUT_CAST.mkdir(parents=True, exist_ok=True)
    atlas_png = OUT_CAST / "knight_guts_nb3_gem.png"
    atlas_im.save(atlas_png, optimize=True)

    # Verify palette & binary alpha on final atlas
    arr = np.array(atlas_im)
    a = arr[:, :, 3]
    semi = int(((a > 0) & (a < 255)).sum())
    uniq_cols = len(np.unique(arr[a == 255, :3].reshape(-1, 3), axis=0))
    print(f"Atlas PNG saved: {atlas_png} ({atlas_im.size}, {len(entries)} unique frames, {uniq_cols} colors, semi_alpha={semi})")

    # 6. Write GDScript atlas descriptor matching Dev Mode contract (`const DENSITY := 2.0`)
    clip_order = [
        "idle", "walk", "melee", "air_melee",
        "shoot", "aim",
        "aim_high", "shoot_high", "aim_up", "shoot_up",
        "aim_low", "shoot_low", "aim_down", "shoot_down",
        "jump", "fall", "land", "crouch", "wall", "dash", "air_dash", "death",
        "ult_idle", "ult_walk", "ult_melee", "ult_air_melee",
        "ult_jump", "ult_fall", "ult_land", "ult_crouch", "ult_wall", "ult_dash", "ult_air_dash",
    ]
    lines = [
        "# Generated by tools/guts_nb3_gem_cast.py (Google Flow Nano Banana 3 · 2K Alto Native RGBA).",
        "# One entry per frame at HD density 2.0x: [x, y, w, h, sole_pivot_x, sole_pivot_y].",
        "extends RefCounted",
        "",
        "const DENSITY := 2.0",
        "",
        "const CLIPS := {",
    ]
    for cname in clip_order:
        seq_rects = [placed[(cname, i)] for i in range(len(clips_imgs[cname]))]
        arr_txt = ", ".join(str(r) for r in seq_rects)
        lines.append(f'\t"{cname}": [{arr_txt}],')
    lines.append("}")
    lines.append("")

    atlas_gd = OUT_CAST / "guts_nb3_gem_atlas.gd"
    atlas_gd.write_text("\n".join(lines), encoding="utf-8")
    print(f"Atlas GD saved:  {atlas_gd} ({len(clip_order)} clips)")


if __name__ == "__main__":
    build()
