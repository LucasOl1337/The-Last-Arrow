#!/usr/bin/env python3
"""Reproducible Blender 5.3 (3D->2D) HD 2.0x Dead Cells Pixel Art Atlas Baker for Guts (slug = 3d_gem).

Pipeline:
  1. Invokes Blender 5.3.1 headless (`--background`, Cycles OptiX GPU, no display) to render:
     - All 33 required clips (214 frames) at 4x supersampling (1040x1040 -> 260x260 @2x)
       with a SINGLE locked orthographic camera (100% locked body scale across all actions!)
       outputting both PBR Cycles Lit RGBA and bit-exact Raw AOV (MaterialID, PartID, Depth).
     - Dramatic 640x640 Eclipse Bust Portrait (`game/dev/ui/guts_3d_gem.png`).
  2. Downsamples 4x -> 2x with coverage voting, material priority voting, same-material
     luminance smoothing, depth/part internal ink creases, curated ~29-color Mizu-harmonized
     palette quantization, and crisp 1px #0d0a12 outline with strict binary alpha (0/255).
  3. Computes anti-teleport sole_pivot_x (upper-torso/head median excluding sword/cape/VFX)
     and sole_pivot_y (true boot-sole baseline).
  4. Packs all frames cleanly into `game/dev/cast/knight_guts_3d_gem.png` and emits
     `game/dev/cast/guts_3d_gem_atlas.gd`.

Usage:
  python3 tools/guts_3d_gem_cast.py --all        # Full render (sprites + portrait) + bake
  python3 tools/guts_3d_gem_cast.py --bake-only  # Re-bake atlas from cached Blender renders
  python3 tools/guts_3d_gem_cast.py --portrait   # Re-render & composite 640x640 portrait only
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
WORK_DIR = ROOT / ".local/guts-bench/3d_gem"
RENDERS_DIR = WORK_DIR / "renders"
OUT_ATLAS_PNG = ROOT / "game/dev/cast/knight_guts_3d_gem.png"
OUT_ATLAS_GD = ROOT / "game/dev/cast/guts_3d_gem_atlas.gd"
OUT_PORTRAIT = ROOT / "game/dev/ui/guts_3d_gem.png"
BLENDER_BIN = Path("/home/lho/.local/bin/blender")

DENSITY = 2.0
SHEET_WIDTH = 2048
PAD_GUTTER = 2
COVERAGE = 0.42
BRIDGE = 0.18
INK_HEX = "0d0a12"


def hex_rgb(code: str) -> np.ndarray:
    return np.array([int(code[i:i + 2], 16) for i in (0, 2, 4)], dtype=np.uint8)


INK_RGB = hex_rgb(INK_HEX)

# Curated cohesive ~28-color Dead Cells / Mizu-harmonized palette!
# Ramp endpoints are shared across materials so the entire atlas stays tight (<= 30 colors total!).
# (id, name, vote_boost, is_detail, lum_thresholds, hex_shades)
MATERIALS = [
    (1,  "hair_black",      1.05, False, [0.10, 0.22],             ["141322", "24273d", "3c4461"]),
    (2,  "hair_white",      2.80, True,  [0.52],                   ["9eb0cc", "eef5ff"]),
    (3,  "skin",            1.80, False, [0.28, 0.50, 0.72],       ["7d4434", "b86f4e", "e3a278", "f4c49c"]),
    (4,  "scar",            2.90, True,  [],                       ["592420"]),
    (5,  "eye_white",       4.20, True,  [],                       ["eef5ff"]),
    (6,  "armor_dark",      1.05, False, [0.11, 0.22, 0.36, 0.56], ["141322", "24273d", "3c4461", "636e8c", "9eb0cc"]),
    (7,  "cape",            0.90, False, [0.06, 0.14],             ["12101e", "1f1d33", "333052"]),
    (8,  "leather",         1.45, False, [0.13, 0.28],             ["3b1e14", "663623", "965438"]),
    (9,  "bandage",         1.50, False, [0.36, 0.62],             ["9eb0cc", "c7d4e6", "eef5ff"]),
    (10, "steel_blade",     1.15, False, [0.18, 0.34],             ["24273d", "3c4461", "636e8c"]),
    (11, "steel_edge",      1.65, False, [0.38, 0.64],             ["9eb0cc", "c7d4e6", "eef5ff"]),
    (12, "iron_arm",        1.30, False, [0.14, 0.28, 0.48],       ["24273d", "3c4461", "636e8c", "9eb0cc"]),
    (13, "crossbow",        1.60, False, [0.16, 0.32],             ["3b1e14", "663623", "965438"]),
    (14, "bolt_glow",       4.00, True,  [0.55, 0.80],             ["d96214", "ffa62b", "fff099"]),
    (15, "berserk_crimson", 4.50, True,  [0.35, 0.58, 0.82],       ["8a0d22", "e01937", "ff2a3a", "ff7a88"]),
    (16, "smear_steel",     1.75, True,  [0.45, 0.72],             ["636e8c", "c7d4e6", "eef5ff"]),
    (17, "smear_crimson",   1.75, True,  [0.40, 0.68],             ["8a0d22", "ff2a3a", "ff7a88"]),
    (18, "eye_pupil",       3.80, True,  [],                       ["12101e"]),
    (19, "cape_crimson",    1.30, False, [0.12, 0.24],             ["540818", "8a0d22", "e01937"]),
    (20, "metal_buckle",    2.20, False, [0.35, 0.60],             ["636e8c", "c7d4e6", "eef5ff"]),
]

MAX_MAT = 20
MAT_BOOST = np.ones(MAX_MAT + 1, dtype=np.float32)
MAT_DETAIL = np.zeros(MAX_MAT + 1, dtype=bool)
MAT_THRESH: dict[int, list[float]] = {}
MAT_SHADES: dict[int, np.ndarray] = {}

for mid, _name, boost, det, thresh, shades in MATERIALS:
    MAT_BOOST[mid] = boost
    MAT_DETAIL[mid] = det
    MAT_THRESH[mid] = thresh
    MAT_SHADES[mid] = np.array([hex_rgb(s) for s in shades], dtype=np.uint8)

# Part IDs matching sculpt_rig.py
TORSO_HEAD_PARTS = {10, 11, 20, 22, 24, 25}
BOOT_PARTS = {41, 43}
VFX_PART = 70


def neighbors4(mask: np.ndarray) -> np.ndarray:
    p = np.pad(mask, 1).astype(np.int32)
    return p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]


def neighbors8(mask: np.ndarray) -> np.ndarray:
    p = np.pad(mask, 1).astype(np.int32)
    h, w = mask.shape
    return sum(p[dy:dy + h, dx:dx + w] for dy in range(3) for dx in range(3)) - p[1:-1, 1:-1]


def grow4(mask: np.ndarray) -> np.ndarray:
    return mask | (neighbors4(mask) > 0)


def clean_material(mat: np.ndarray, solid: np.ndarray) -> np.ndarray:
    """Remove isolated single-pixel non-detail specks when 3+ cardinal neighbors agree."""
    h, w = mat.shape
    out = mat.copy()
    ys, xs = np.nonzero(solid)
    for j, i in zip(ys, xs):
        v = int(mat[j, i])
        if v <= 0 or MAT_DETAIL[v]:
            continue
        around = []
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            nj, ni = j + dy, i + dx
            if 0 <= nj < h and 0 <= ni < w and solid[nj, ni]:
                nv = int(mat[nj, ni])
                if nv > 0:
                    around.append(nv)
        if len(around) >= 3 and v not in around:
            best = max(set(around), key=around.count)
            if around.count(best) >= 3:
                out[j, i] = best
    return out


def bake_frame(
    lit_path: Path,
    id_path: Path,
    ss: int,
    center_x: int,
    floor_y: int,
    grounded: bool,
    clip_name: str,
) -> tuple[np.ndarray, list[int]]:
    """Convert 4x supersampled (lit, id) Blender renders into crisp HD 2x pixel art + sole pivot."""
    lit = np.array(Image.open(lit_path).convert("RGBA"))
    idp = np.array(Image.open(id_path).convert("RGBA"))
    rh, rw = lit.shape[:2]
    fh, fw = rh // ss, rw // ss

    lit_b = lit.reshape(fh, ss, fw, ss, 4).transpose(0, 2, 1, 3, 4).reshape(fh, fw, ss * ss, 4)
    id_b = idp.reshape(fh, ss, fw, ss, 4).transpose(0, 2, 1, 3, 4).reshape(fh, fw, ss * ss, 4)

    # Opacity from Cycles Lit alpha (clean binary subpixels due to BOX 0.01 filter!)
    opaque = (lit_b[..., 3] >= 128) & (id_b[..., 0] > 0)
    cov = opaque.mean(axis=2)

    solid = cov >= COVERAGE
    p = np.pad(solid, 1)
    bridge = (
        (p[1:-1, :-2] & p[1:-1, 2:])
        | (p[:-2, 1:-1] & p[2:, 1:-1])
        | (p[:-2, :-2] & p[2:, 2:])
        | (p[:-2, 2:] & p[2:, :-2])
    )
    solid |= (cov >= BRIDGE) & bridge
    solid &= neighbors8(solid) > 0
    solid |= neighbors4(solid) == 4

    # Bit-exact Material ID voting (AOV R = exact mat_id!)
    mat_sub = np.where(opaque, np.clip(id_b[..., 0].astype(np.int32), 0, MAX_MAT), 0)
    scores = np.zeros((MAX_MAT + 1, fh, fw), dtype=np.float32)
    for mid in range(1, MAX_MAT + 1):
        cnt = (mat_sub == mid).sum(axis=2)
        if cnt.any():
            scores[mid] = cnt * MAT_BOOST[mid]

    mat = np.argmax(scores[1:], axis=0) + 1
    mat = np.where(solid & (scores[1:].max(axis=0) > 0), mat, 0)

    missing = solid & (mat == 0)
    if missing.any():
        ys, xs = np.nonzero(missing)
        for j, i in zip(ys, xs):
            nb = [
                int(mat[j + dy, i + dx])
                for dy in (-1, 0, 1)
                for dx in (-1, 0, 1)
                if 0 <= j + dy < fh and 0 <= i + dx < fw and mat[j + dy, i + dx] > 0
            ]
            mat[j, i] = max(set(nb), key=nb.count) if nb else 6

    mat = clean_material(mat, solid)

    # Bit-exact Part ID (AOV G) and Normalized Depth (AOV B, 0 = nearest, 1 = farthest)
    part_sub = np.where(opaque, id_b[..., 1].astype(np.int32), 0)
    dep_sub = id_b[..., 2].astype(np.float32) / 255.0

    same_mat = opaque & (mat_sub == mat[..., None])
    use_sub = np.where(same_mat.any(axis=2, keepdims=True), same_mat, opaque)

    # Perceived luminance from Cycles PBR lit render
    lum_sub = (
        0.299 * lit_b[..., 0].astype(np.float32)
        + 0.587 * lit_b[..., 1].astype(np.float32)
        + 0.114 * lit_b[..., 2].astype(np.float32)
    ) / 255.0
    lum_sum = (lum_sub * use_sub).sum(axis=2)
    lum_cnt = np.maximum(use_sub.sum(axis=2), 1)
    raw_lum = lum_sum / lum_cnt

    dep_val = np.where(use_sub, dep_sub, 1.0).min(axis=2)
    closest_idx = np.argmin(np.where(use_sub, dep_sub, 2.0), axis=2)
    part = np.take_along_axis(part_sub, closest_idx[..., None], axis=2)[..., 0]
    part = np.where(solid, part, 0)

    # Same-material spatial light smoothing -> clean hand-pixelled Dead Cells clusters (zero Cycles grain!)
    pl = np.pad(raw_lum, 1)
    pm = np.pad(mat, 1, constant_values=-1)
    ps = np.pad(solid, 1)
    blur_l = np.zeros((fh, fw), dtype=np.float32)
    blur_w = np.zeros((fh, fw), dtype=np.float32)
    for dy in range(3):
        for dx in range(3):
            w = (6.0, 1.4, 0.45)[abs(dy - 1) + abs(dx - 1)]
            same = (pm[dy:dy + fh, dx:dx + fw] == mat) & ps[dy:dy + fh, dx:dx + fw]
            blur_l += w * same * pl[dy:dy + fh, dx:dx + fw]
            blur_w += w * same
    smooth_l = blur_l / np.maximum(blur_w, 1e-6)

    # Depth-crease & part-overlap internal ink line detection (Mizu / Dead Cells hand-inked clarity!)
    dep_jump = np.zeros((fh, fw), dtype=np.float32)
    part_edge = np.zeros((fh, fw), dtype=bool)
    pdep = np.pad(dep_val, 1, constant_values=1.0)
    ppart = np.pad(part, 1, constant_values=0)
    for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
        nb_s = ps[1 + dy:1 + dy + fh, 1 + dx:1 + dx + fw]
        nb_p = ppart[1 + dy:1 + dy + fh, 1 + dx:1 + dx + fw]
        nb_d = pdep[1 + dy:1 + dy + fh, 1 + dx:1 + dx + fw]
        diff_part = solid & nb_s & (nb_p != part) & (nb_p != VFX_PART) & (part != VFX_PART)
        closer_nb = diff_part & ((dep_val - nb_d) > 0.022)
        dep_jump = np.maximum(dep_jump, np.where(closer_nb, dep_val - nb_d, 0.0))
        part_edge |= closer_nb

    # Quantize smooth luminance to curated ~29-color palette
    rgb = np.zeros((fh, fw, 3), dtype=np.uint8)
    internal_ink = np.zeros((fh, fw), dtype=bool)

    for mid in range(1, MAX_MAT + 1):
        mask = solid & (mat == mid)
        if not mask.any():
            continue
        shades = MAT_SHADES[mid]
        thresh = MAT_THRESH[mid]
        lv = smooth_l[mask]
        if len(shades) == 1:
            idx = np.zeros(lv.shape, dtype=np.int32)
        else:
            idx = np.digitize(lv, thresh)
            idx = np.clip(idx, 0, len(shades) - 1)

        # Crisp step-down shading & 1px internal ink at true part overlaps (never erasing detail features!)
        if not MAT_DETAIL[mid] and mid not in (16, 17):
            pe = part_edge[mask]
            dj = dep_jump[mask]
            idx = np.where(pe & (dj > 0.028), np.maximum(idx - 1, 0), idx)
            ink_here = pe & (dj > 0.060)
            if ink_here.any():
                ys_m, xs_m = np.nonzero(mask)
                internal_ink[ys_m[ink_here], xs_m[ink_here]] = True

        rgb[mask] = shades[idx]

    # Protect face details from accidental internal ink darkening
    rgb[internal_ink] = INK_RGB

    # Build padded output with crisp 1px #0d0a12 outer outline & STRICT binary alpha (0 or 255)!
    out = np.zeros((fh + 2, fw + 2, 4), dtype=np.uint8)
    body = np.zeros((fh + 2, fw + 2), dtype=bool)
    body[1:-1, 1:-1] = solid
    line = grow4(body) & (~body)

    out[1:-1, 1:-1, :3][solid] = rgb[solid]
    out[body, 3] = 255
    out[line, :3] = INK_RGB
    out[line, 3] = 255

    # Trim tightly to non-transparent bounding box
    ys, xs = np.nonzero(out[..., 3] > 0)
    y0, y1 = int(ys.min()), int(ys.max()) + 1
    x0, x1 = int(xs.min()), int(xs.max()) + 1
    trimmed = out[y0:y1, x0:x1]

    # Anti-teleport pivot calculation (strictly compliant with CONTRACT.md!):
    # 1. sole_pivot_x: horizontal median of upper torso & head (y in 10%..62% of body height,
    #    excluding sword/cape/VFX!). Never anchor on the foot!
    body_core = solid & np.isin(part, list(TORSO_HEAD_PARTS))
    if body_core.any():
        cy_all, cx_all = np.nonzero(body_core)
        by_min, by_max = int(cy_all.min()), int(cy_all.max())
        bh = max(1, by_max - by_min)
        band = body_core.copy()
        band[:by_min + int(0.10 * bh), :] = False
        band[by_min + int(0.62 * bh) + 1:, :] = False
        _, bxs = np.nonzero(band)
        if len(bxs) >= 12:
            torso_med_x = float(np.median(bxs))
        else:
            torso_med_x = float(np.median(cx_all))
        # Keep tightly anchored to the torso/head median (+1 for padding shift!)
        piv_x = int(round(torso_med_x + 1.0)) - x0
    else:
        piv_x = (center_x + 1) - x0

    # 2. sole_pivot_y: real boot sole baseline (ignoring cape/sword/VFX below!)
    if grounded:
        boot_mask = solid & np.isin(part, list(BOOT_PARTS))
        if boot_mask.any() and clip_name != "death":
            # Lowest boot pixel + 1px outer outline underneath
            boot_bot_y = int(np.nonzero(boot_mask)[0].max()) + 2  # +1 pad, +1 outline
            piv_y = boot_bot_y - y0
        else:
            piv_y = min(y1 - y0 - 1, (floor_y + 1) - y0)
    else:
        # Airborne clips use exact projected world floor so height & scale remain 100% locked!
        piv_y = (floor_y + 1) - y0

    return trimmed, [int(piv_x), int(piv_y)]


def pack_sprites(sprites: list[tuple[np.ndarray, list[int]]]) -> tuple[list[tuple[int, int]], int]:
    """Shelf-pack sprites tightly into SHEET_WIDTH with 2px gutter."""
    order = sorted(range(len(sprites)), key=lambda i: (-sprites[i][0].shape[0], -sprites[i][0].shape[1]))
    spots: list[tuple[int, int]] = [(0, 0)] * len(sprites)
    x = PAD_GUTTER
    y = PAD_GUTTER
    shelf = 0
    for idx in order:
        h, w = sprites[idx][0].shape[:2]
        if x + w + PAD_GUTTER > SHEET_WIDTH:
            x = PAD_GUTTER
            y += shelf + PAD_GUTTER
            shelf = 0
        spots[idx] = (x, y)
        x += w + PAD_GUTTER
        shelf = max(shelf, h)
    total_h = y + shelf + PAD_GUTTER
    return spots, total_h


def run_blender_headless(script_path: Path, extra_args: list[str] | None = None) -> None:
    env = os.environ.copy()
    env.pop("DISPLAY", None)
    env.pop("WAYLAND_DISPLAY", None)
    cmd = [str(BLENDER_BIN), "--background", "--python", str(script_path)]
    if extra_args:
        cmd += ["--"] + extra_args
    print("Running:", " ".join(cmd), flush=True)
    subprocess.run(cmd, env=env, check=True)


def bake_atlas() -> None:
    t0 = time.time()
    meta_path = RENDERS_DIR / "meta.json"
    if not meta_path.exists():
        raise FileNotFoundError(f"Missing {meta_path}; run with --render first!")
    meta = json.loads(meta_path.read_text())
    ss = int(meta["ss"])
    center_x = int(meta["center_x"])
    floor_y = int(meta["floor_y"])

    sprites: list[tuple[np.ndarray, list[int]]] = []
    clip_slices: list[tuple[str, int, int]] = []

    for cinfo in meta["clips"]:
        cname = cinfo["name"]
        cnt = int(cinfo["count"])
        grounded = bool(cinfo["grounded"])
        start = len(sprites)
        for fi in range(cnt):
            lit_p = RENDERS_DIR / f"{cname}_{fi:02d}_lit.png"
            id_p = RENDERS_DIR / f"{cname}_{fi:02d}_id.png"
            spr, piv = bake_frame(lit_p, id_p, ss, center_x, floor_y, grounded, cname)
            sprites.append((spr, piv))
        clip_slices.append((cname, start, len(sprites)))

    spots, total_h = pack_sprites(sprites)
    sheet = np.zeros((total_h, SHEET_WIDTH, 4), dtype=np.uint8)
    for (spr, _piv), (sx, sy) in zip(sprites, spots):
        h, w = spr.shape[:2]
        sheet[sy:sy + h, sx:sx + w] = spr

    OUT_ATLAS_PNG.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(sheet, mode="RGBA").save(OUT_ATLAS_PNG, format="PNG", optimize=True)

    # Count actual unique colors in final sheet
    alpha_mask = sheet[..., 3] > 0
    unique_cols = len(np.unique(sheet[alpha_mask, :3].reshape(-1, 3), axis=0))

    # Emit exact GDScript atlas module matching The Last Arrow contract!
    lines = [
        "# Generated by tools/guts_3d_gem_cast.py (Blender 5.3 sculpted 3D -> HD 2.0x Dead Cells pixel art).",
        "# One entry per frame at density 2.0: x, y, w, h, sole pivot x, sole pivot y.",
        "extends RefCounted",
        "",
        f"const DENSITY := {DENSITY:.1f}",
        "",
        "const CLIPS := {",
    ]
    for cname, s_idx, e_idx in sorted(clip_slices, key=lambda item: item[0]):
        entries = []
        for idx in range(s_idx, e_idx):
            spr, (px, py) = sprites[idx]
            h, w = spr.shape[:2]
            sx, sy = spots[idx]
            entries.append(f"[{sx}, {sy}, {w}, {h}, {px}, {py}]")
        lines.append(f'\t"{cname}": [{", ".join(entries)}],')
    lines.append("}")
    lines.append("")
    OUT_ATLAS_GD.write_text("\n".join(lines))

    print(
        f"BAKED {len(sprites)} frames ({len(clip_slices)} clips) in {time.time() - t0:.2f}s -> "
        f"{OUT_ATLAS_PNG.name} ({SHEET_WIDTH}x{total_h}, {unique_cols} colors) + {OUT_ATLAS_GD.name}",
        flush=True,
    )


def build_portrait() -> None:
    port_script = WORK_DIR / "portrait_render.py"
    run_blender_headless(port_script)
    # Run composite via system python3 (guarantees PIL + numpy)
    subprocess.run([sys.executable, str(port_script), "--composite-only"], check=True)


def main() -> None:
    ap = argparse.ArgumentParser(description="Bake 3D->2D Blender 5.3 HD pixel art atlas for Guts (3d_gem).")
    ap.add_argument("--all", action="store_true", help="Render all clips + portrait in Blender and bake atlas")
    ap.add_argument("--render", action="store_true", help="Render all 33 clips in Blender headless")
    ap.add_argument("--bake-only", action="store_true", help="Re-bake atlas from cached Blender renders")
    ap.add_argument("--portrait", action="store_true", help="Render & composite 640x640 Eclipse portrait")
    ap.add_argument("--clips", nargs="*", help="Optional subset of clip names to re-render in Blender")
    args = ap.parse_args()

    if not any([args.all, args.render, args.bake_only, args.portrait]):
        args.all = True

    if args.all or args.render:
        run_blender_headless(WORK_DIR / "render_all.py", extra_args=args.clips)
    if args.all or args.portrait:
        build_portrait()
    if args.all or args.render or args.bake_only:
        bake_atlas()


if __name__ == "__main__":
    main()
