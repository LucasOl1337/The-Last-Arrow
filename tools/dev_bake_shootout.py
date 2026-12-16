#!/usr/bin/env python3
"""Bake all Modo Dev visual shootout assets for The Last Arrow (isolated in game/dev/).

Produces:
  1) Fortaleza de Gelo (ice_hall) map shootout — 3 engines x 2 styles:
     game/dev/maps/ice_hall/{sunburst,nanobanana,threejs}_{pixel,25d}_{bg,blocks}.png
  2) Cavaleiro Negro animation shootout — 2 pipelines x 2 styles:
     game/dev/cast/knight_{threejs,ai}_{pixel,25d}.png + game/dev/cast/knight_atlas.gd
  3) Selection portraits:
     game/dev/ui/splash_knight_{pixel,25d}.png
  4) 4K Comparison Gallery:
     /home/lho/relatorios/the-last-arrow-modo-dev-20261216/{comparativo-mapas-4k.png,comparativo-cavaleiro-4k.png,galeria.html}
"""
from __future__ import annotations

import json
import math
import re
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "tools/dev_src"
OUT_MAPS = ROOT / "game/dev/maps/ice_hall"
OUT_CAST = ROOT / "game/dev/cast"
OUT_UI = ROOT / "game/dev/ui"
REPORT_DIR = Path("/home/lho/relatorios/the-last-arrow-modo-dev-20261216")

for d in (OUT_MAPS, OUT_CAST, OUT_UI, REPORT_DIR):
    d.mkdir(parents=True, exist_ok=True)

COLS, ROWS = 32, 18
T = 60  # HD 2x tile size (1920x1080)
MARGIN = 12
GRID = (COLS * T, ROWS * T)  # 1920x1080
BACK = (GRID[0] + 2 * MARGIN, GRID[1] + 2 * MARGIN)  # 1944x1104

RIM_NAVY = np.array([9, 18, 32], dtype=np.uint8)
RIM_CHARCOAL = np.array([10, 10, 14], dtype=np.uint8)


def load_ice_hall() -> list[str]:
    text = (ROOT / "game/sim/maps.gd").read_text()
    block = text[text.index("const LAYOUTS"):text.index("const STARTS")]
    m = re.search(r'"ice_hall": \[(.*?)\]', block, re.S)
    assert m, "ice_hall not found in maps.gd"
    rows = re.findall(r'"([.#=x]+)"', m.group(1))
    assert len(rows) == ROWS and all(len(r) == COLS for r in rows)
    return rows


def fit_cover(im: Image.Image, target: tuple[int, int]) -> Image.Image:
    tw, th = target
    w, h = im.size
    scale = max(tw / w, th / h)
    nw, nh = round(w * scale), round(h * scale)
    r = im.resize((nw, nh), Image.Resampling.LANCZOS)
    x0 = (nw - tw) // 2
    y0 = (nh - th) // 2
    return r.crop((x0, y0, x0 + tw, y0 + th))


def quantize_pixel_art(
    im: Image.Image,
    pixel_scale: int = 2,
    colors: int = 56,
    add_rim: bool = False,
    rim_color: np.ndarray = RIM_NAVY,
    alpha_thresh: int = 115,
) -> Image.Image:
    """Convert an RGBA/RGB image into crisp Blasphemous/Sea-of-Stars HD 2x pixel art."""
    w, h = im.size
    lw, lh = max(1, w // pixel_scale), max(1, h // pixel_scale)
    has_alpha = im.mode == "RGBA"

    if has_alpha:
        rgba = im.resize((lw, lh), Image.Resampling.LANCZOS)
        rgb = rgba.convert("RGB")
        rgb = ImageEnhance.Contrast(rgb).enhance(1.12)
        rgb = ImageEnhance.Color(rgb).enhance(1.10)
        rgb = rgb.filter(ImageFilter.UnsharpMask(radius=1.0, percent=130, threshold=2))
        a = np.asarray(rgba.getchannel("A"))
        mask = a >= alpha_thresh
        # Palette quantization only on RGB
        q = rgb.quantize(colors=colors, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).convert("RGB")
        qarr = np.asarray(q).copy()
        out = np.zeros((lh, lw, 4), dtype=np.uint8)
        out[mask, :3] = qarr[mask]
        out[mask, 3] = 255
        if add_rim:
            # 1px crisp dark outline around opaque silhouette
            up = np.pad(mask[:-1, :], ((1, 0), (0, 0)), constant_values=False)
            dn = np.pad(mask[1:, :], ((0, 1), (0, 0)), constant_values=False)
            lf = np.pad(mask[:, :-1], ((0, 0), (1, 0)), constant_values=False)
            rt = np.pad(mask[:, 1:], ((0, 0), (0, 1)), constant_values=False)
            border = (~mask) & (up | dn | lf | rt)
            out[border, :3] = rim_color
            out[border, 3] = 255
        res = Image.fromarray(out, "RGBA")
    else:
        rgb = im.convert("RGB").resize((lw, lh), Image.Resampling.LANCZOS)
        rgb = ImageEnhance.Contrast(rgb).enhance(1.10)
        rgb = ImageEnhance.Color(rgb).enhance(1.08)
        rgb = rgb.filter(ImageFilter.UnsharpMask(radius=1.0, percent=120, threshold=2))
        q = rgb.quantize(colors=colors, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.FLOYDSTEINBERG).convert("RGB")
        res = q

    if pixel_scale > 1:
        res = res.resize((w, h), Image.Resampling.NEAREST)
    return res


def extract_band_rgba(img: Image.Image, y0_frac: float, y1_frac: float, dark_thresh: int = 16, fill_core: bool = True) -> Image.Image:
    """Extract a horizontal tile strip from a pure-black background cleanly trimmed before core fill."""
    w, h = img.size
    crop = img.crop((0, int(h * y0_frac), w, int(h * y1_frac))).convert("RGB")
    arr = np.asarray(crop)
    mx = arr.max(axis=2)
    mask = mx > dark_thresh

    rows_on = np.where(mask.sum(axis=1) > w * 0.25)[0]
    if len(rows_on) == 0:
        return crop.convert("RGBA")
    top_r, bot_r = int(rows_on[0]), int(rows_on[-1])
    # Crop tightly to actual non-black band first so no black margin enters the strip!
    crop = crop.crop((0, top_r, w, bot_r + 1))
    mask = mask[top_r:bot_r + 1, :].copy()
    bh = mask.shape[0]
    if fill_core:
        # Fill dark mortar seams inside the solid stone core only
        core_y0 = int(bh * 0.22)
        core_y1 = int(bh * 0.68)
        mask[core_y0:core_y1, :] = True

    alpha = (mask.astype(np.uint8) * 255)
    alpha_im = Image.fromarray(alpha, "L").filter(ImageFilter.GaussianBlur(radius=0.5))
    rgba = crop.convert("RGBA")
    rgba.putalpha(alpha_im)
    return rgba


def compose_tiles_on_grid(rows: list[str], tile_sheet_path: Path) -> Image.Image:
    """Compose an AI material strip sheet cell-for-cell onto the 32x18 ice_hall collision grid (1920x1080 RGBA)."""
    sheet = Image.open(tile_sheet_path).convert("RGB")
    stone_strip = extract_band_rgba(sheet, 0.0, 0.58, dark_thresh=18, fill_core=True)
    ice_strip = extract_band_rgba(sheet, 0.56, 1.0, dark_thresh=24, fill_core=False)

    sw, sh = stone_strip.size
    # Split stone strip into: snow cap (top 26%), solid carved stone body (24%..74%), icicles (bottom 26%)
    snow_cap = stone_strip.crop((0, 0, sw, int(sh * 0.30)))
    stone_body = stone_strip.crop((0, int(sh * 0.24), sw, int(sh * 0.72)))
    icicles = stone_strip.crop((0, int(sh * 0.72), sw, sh))

    iw, ih = ice_strip.size
    ice_body = ice_strip.crop((0, 0, iw, int(ih * 0.62)))
    ice_under = ice_strip.crop((0, int(ih * 0.58), iw, ih))

    # Scale tile strips to match T=60px cleanly
    tile_w_stone = max(T * 4, int(round(stone_body.width * (T / max(1, stone_body.height)))))
    stone_body_r = stone_body.resize((tile_w_stone, T), Image.Resampling.LANCZOS)
    snow_cap_r = snow_cap.resize((tile_w_stone, int(T * 0.48)), Image.Resampling.LANCZOS)
    icicles_r = icicles.resize((tile_w_stone, int(T * 0.58)), Image.Resampling.LANCZOS)

    tile_w_ice = max(T * 4, int(round(ice_body.width * (T / max(1, ice_body.height)))))
    ice_body_r = ice_body.resize((tile_w_ice, T), Image.Resampling.LANCZOS)
    ice_under_r = ice_under.resize((tile_w_ice, int(T * 0.56)), Image.Resampling.LANCZOS)

    def empty(x: int, y: int) -> bool:
        if not 0 <= y < ROWS:
            return False
        return rows[y][x % COLS] == "."

    canvas = Image.new("RGBA", GRID, (0, 0, 0, 0))
    draw = ImageDraw.Draw(canvas)

    # Pass 1: Solid stone & ice cores
    for y in range(ROWS):
        for x in range(COLS):
            ch = rows[y][x]
            if ch == ".":
                continue
            dx, dy = x * T, y * T
            if ch == "=":
                ox = (x * T) % max(1, tile_w_ice - T)
                patch = ice_body_r.crop((ox, 0, ox + T, T)).convert("RGBA")
                # Force solid opaque interior on ice block
                pa = np.asarray(patch).copy()
                pa[:, :, 3] = 248
                patch = Image.fromarray(pa, "RGBA")
                canvas.alpha_composite(patch, (dx, dy))
            else:
                ox = ((x * T) + (y % 2) * (T // 2)) % max(1, tile_w_stone - T)
                patch = stone_body_r.crop((ox, 0, ox + T, T)).convert("RGBA")
                # Slight depth darkening on interior cells surrounded on all sides
                if not empty(x, y - 1) and not empty(x, y + 1) and not empty(x - 1, y) and not empty(x + 1, y):
                    patch = ImageEnhance.Brightness(patch).enhance(0.76)
                pa = np.asarray(patch).copy()
                pa[:, :, 3] = 255
                patch = Image.fromarray(pa, "RGBA")
                canvas.alpha_composite(patch, (dx, dy))

    # Pass 2: Beveled icy rims on exposed side/bottom edges
    for y in range(ROWS):
        for x in range(COLS):
            ch = rows[y][x]
            if ch == ".":
                continue
            dx, dy = x * T, y * T
            rim_col = (180, 245, 255, 220) if ch == "=" else (130, 170, 205, 160)
            dark_col = (12, 22, 36, 210)
            if empty(x - 1, y):
                draw.rectangle([dx, dy, dx + 3, dy + T - 1], fill=rim_col)
                draw.rectangle([dx, dy, dx + 1, dy + T - 1], fill=dark_col)
            if empty(x + 1, y):
                draw.rectangle([dx + T - 4, dy, dx + T - 1, dy + T - 1], fill=(55, 85, 115, 170))
                draw.rectangle([dx + T - 2, dy, dx + T - 1, dy + T - 1], fill=dark_col)
            if empty(x, y + 1):
                draw.rectangle([dx, dy + T - 3, dx + T - 1, dy + T - 1], fill=dark_col)

    # Pass 3: Overhanging snow caps (top) and hanging icicles (bottom)
    for y in range(ROWS):
        for x in range(COLS):
            ch = rows[y][x]
            if ch == ".":
                continue
            dx, dy = x * T, y * T
            if ch == "=":
                if empty(x, y - 1):
                    # Gleaming white-cyan top highlight along slippery ice
                    draw.rectangle([dx, dy, dx + T - 1, dy + 4], fill=(225, 252, 255, 235))
                    draw.rectangle([dx, dy + 4, dx + T - 1, dy + 7], fill=(120, 230, 255, 180))
                if empty(x, y + 1):
                    ox = (x * T) % max(1, tile_w_ice - T)
                    ic = ice_under_r.crop((ox, 0, ox + T, ice_under_r.height))
                    iy = dy + T - 6
                    if iy + ic.height <= GRID[1]:
                        canvas.alpha_composite(ic, (dx, iy))
            else:
                if empty(x, y - 1):
                    ox = (x * T) % max(1, tile_w_stone - T)
                    cap = snow_cap_r.crop((ox, 0, ox + T, snow_cap_r.height))
                    cy = dy - int(T * 0.24)
                    if cy >= 0:
                        canvas.alpha_composite(cap, (dx, cy))
                if empty(x, y + 1):
                    ox = ((x * T) + 17) % max(1, tile_w_stone - T)
                    ic = icicles_r.crop((ox, 0, ox + T, icicles_r.height))
                    iy = dy + T - 4
                    if iy + ic.height <= GRID[1]:
                        canvas.alpha_composite(ic, (dx, iy))

    return canvas


def prepare_bg_25d(src_path: Path, darken: float = 0.84) -> Image.Image:
    im = Image.open(src_path).convert("RGB")
    bg = fit_cover(im, BACK)
    bg = ImageEnhance.Brightness(bg).enhance(darken)
    bg = ImageEnhance.Contrast(bg).enhance(1.06)
    bg = bg.filter(ImageFilter.UnsharpMask(radius=1.0, percent=85, threshold=2))
    return bg


def bake_maps(rows: list[str]) -> None:
    print("=== Baking Fortaleza de Gelo (ice_hall) map shootout ===")
    # 1) Sunburst layered
    sb_bg_25d = prepare_bg_25d(SRC / "sunburst_ice_bg.png", darken=0.80)
    sb_blk_25d = compose_tiles_on_grid(rows, SRC / "sunburst_ice_tiles.png")
    sb_bg_25d.save(OUT_MAPS / "sunburst_25d_bg.png", optimize=True)
    sb_blk_25d.save(OUT_MAPS / "sunburst_25d_blocks.png", optimize=True)
    quantize_pixel_art(sb_bg_25d, pixel_scale=2, colors=64).save(OUT_MAPS / "sunburst_pixel_bg.png", optimize=True)
    quantize_pixel_art(sb_blk_25d, pixel_scale=2, colors=64, add_rim=True, rim_color=RIM_NAVY).save(
        OUT_MAPS / "sunburst_pixel_blocks.png", optimize=True
    )
    print("  OK sunburst (pixel + 25d)")

    # 2) Nano Banana layered
    nb_bg_25d = prepare_bg_25d(SRC / "nb_ice_bg.jpg", darken=0.88)
    nb_blk_25d = compose_tiles_on_grid(rows, SRC / "nb_ice_tiles.jpg")
    nb_bg_25d.save(OUT_MAPS / "nanobanana_25d_bg.png", optimize=True)
    nb_blk_25d.save(OUT_MAPS / "nanobanana_25d_blocks.png", optimize=True)
    quantize_pixel_art(nb_bg_25d, pixel_scale=2, colors=64).save(OUT_MAPS / "nanobanana_pixel_bg.png", optimize=True)
    quantize_pixel_art(nb_blk_25d, pixel_scale=2, colors=64, add_rim=True, rim_color=RIM_NAVY).save(
        OUT_MAPS / "nanobanana_pixel_blocks.png", optimize=True
    )
    print("  OK nanobanana (pixel + 25d)")

    # 3) Three.js + AI Hybrid
    t3_bg_25d = prepare_bg_25d(SRC / "threejs_ice_bg.png", darken=0.95)
    t3_blk_25d = Image.open(SRC / "threejs_ice_blocks.png").convert("RGBA").resize(GRID, Image.Resampling.LANCZOS)
    t3_blk_25d = ImageEnhance.Contrast(t3_blk_25d).enhance(1.12)
    t3_bg_25d.save(OUT_MAPS / "threejs_25d_bg.png", optimize=True)
    t3_blk_25d.save(OUT_MAPS / "threejs_25d_blocks.png", optimize=True)
    quantize_pixel_art(t3_bg_25d, pixel_scale=2, colors=64).save(OUT_MAPS / "threejs_pixel_bg.png", optimize=True)
    quantize_pixel_art(t3_blk_25d, pixel_scale=2, colors=64, add_rim=True, rim_color=RIM_NAVY).save(
        OUT_MAPS / "threejs_pixel_blocks.png", optimize=True
    )
    print("  OK threejs hybrid (pixel + 25d)")


# =========================================================================
# CAVALEIRO NEGRO SPRITE SHEETS (THREE.JS 3D->2D vs SUNBURST+NANOBANANA+CODE)
# =========================================================================

def chroma_key_magenta(im: Image.Image) -> Image.Image:
    """Clean magenta (#FF00FF) chroma-key removal with spill suppression."""
    arr = np.asarray(im.convert("RGB")).astype(np.float32)
    r, g, b = arr[..., 0], arr[..., 1], arr[..., 2]
    # Magenta distance: high R, low G, high B
    mag_score = np.minimum(r, b) - g
    # Soft matte around magenta edges
    alpha = np.clip((115.0 - mag_score) / 55.0, 0.0, 1.0)
    # Hard kill pure magenta background
    is_bg = (r > 180) & (b > 180) & (g < 120) & (np.abs(r - b) < 75)
    alpha[is_bg] = 0.0
    # Despill magenta fringe on edge pixels
    fringe = (alpha > 0.0) & (mag_score > 30.0)
    if np.any(fringe):
        cap = g[fringe] + 18.0
        arr[fringe, 0] = np.minimum(r[fringe], cap)
        arr[fringe, 2] = np.minimum(b[fringe], cap)
    out = np.dstack([np.clip(arr, 0, 255).astype(np.uint8), (alpha * 255).astype(np.uint8)])
    return Image.fromarray(out, "RGBA")


def split_5_poses(sheet_path: Path) -> list[Image.Image]:
    """Extract the 5 full-body poses by finding exact horizontal zero-alpha gaps between figures."""
    rgba = chroma_key_magenta(Image.open(sheet_path))
    arr = np.asarray(rgba)
    col_counts = (arr[..., 3] > 60).sum(axis=0)
    # Find contiguous opaque horizontal runs (ignoring tiny 1-3px dust)
    runs = []
    in_run = False
    start = 0
    for x, cnt in enumerate(col_counts):
        if cnt > 4 and not in_run:
            start = x
            in_run = True
        elif cnt <= 4 and in_run:
            if x - start >= 12:
                runs.append([start, x])
            in_run = False
    if in_run and len(col_counts) - start >= 12:
        runs.append([start, len(col_counts)])

    # Merge tiny internal gaps (e.g., floating slash tip / ember next to its own pose) until 5 figures remain
    while len(runs) > 5:
        # Merge the pair with the smallest gap between them
        gaps = [(runs[i + 1][0] - runs[i][1], i) for i in range(len(runs) - 1)]
        _, idx = min(gaps)
        runs[idx][1] = runs[idx + 1][1]
        runs.pop(idx + 1)

    # If two wide poses touch slightly (e.g., crossbow bolt tip near next cloak), split the widest run at its thinnest vertical valley
    while len(runs) < 5:
        widest_i = max(range(len(runs)), key=lambda i: runs[i][1] - runs[i][0])
        a, b = runs[widest_i]
        lo = a + int((b - a) * 0.30)
        hi = a + int((b - a) * 0.70)
        cut = lo + int(np.argmin(col_counts[lo:hi]))
        runs[widest_i:widest_i + 1] = [[a, cut], [cut + 1, b]]

    assert len(runs) == 5, f"Expected 5 poses in {sheet_path.name}, got {len(runs)}: {runs}"
    poses = []
    for x0, x1 in runs:
        sub = rgba.crop((max(0, x0 - 2), 0, min(rgba.width, x1 + 2), rgba.height))
        # Remove tiny stray neighbor tips touching the far-left edge (e.g., previous pose's bolt or slash edge)
        sa = np.asarray(sub).copy()
        col_mass = (sa[..., 3] > 60).sum(axis=0)
        # Keep only the main body and adjacent components; zero out disconnected fragments on left 18% separated by a thin gap
        peak = int(np.argmax(col_mass))
        # Scan left from peak for a clean zero column
        for lx in range(peak, 0, -1):
            if col_mass[lx] <= 2 and lx < int(sa.shape[1] * 0.28):
                sa[:, :lx, 3] = 0
                break
        sub = Image.fromarray(sa, "RGBA")
        bb = sub.getbbox()
        poses.append(sub.crop(bb) if bb else sub)
    return poses


def normalize_pose(im: Image.Image, target_h: int = 116) -> tuple[Image.Image, int]:
    """Scale pose so standing height matches HD 2x roster (~116px) and return (image, foot_cx)."""
    w, h = im.size
    scale = target_h / max(1, h)
    nw, nh = max(8, round(w * scale)), max(8, round(h * scale))
    r = im.resize((nw, nh), Image.Resampling.LANCZOS)
    arr = np.asarray(r)
    # Foot center = weighted x of bottom 12% opaque pixels
    bot = arr[int(nh * 0.86):, :, 3] > 90
    xs = np.where(bot)[1]
    cx = int(np.median(xs)) if len(xs) > 0 else nw // 2
    return r, cx


def add_crimson_embers(im: Image.Image, phase: float, intensity: float = 1.0) -> Image.Image:
    """Add crisp glowing Berserker crimson aura sparks around silhouette."""
    pad = 14
    out = Image.new("RGBA", (im.width + pad * 2, im.height + pad * 2), (0, 0, 0, 0))
    # Crimson outer glow behind silhouette
    alpha = im.getchannel("A")
    glow_a = alpha.filter(ImageFilter.GaussianBlur(radius=4.0))
    ga = np.asarray(glow_a).astype(np.float32) * (0.55 * intensity)
    glow = Image.new("RGBA", im.size, (225, 28, 48, 0))
    glow.putalpha(Image.fromarray(np.clip(ga, 0, 255).astype(np.uint8), "L"))
    out.alpha_composite(glow, (pad, pad))
    out.alpha_composite(im, (pad, pad))

    draw = ImageDraw.Draw(out)
    cx, cy = out.width // 2, out.height // 2
    for i in range(10):
        ang = phase * 6.283 + i * 0.628
        rx = cx + int(math.cos(ang) * (im.width * 0.36 + (i % 3) * 4))
        ry = cy + int(math.sin(ang * 1.3) * (im.height * 0.38)) - int((phase * 14 + i * 5) % 18)
        sz = 2 + (i % 2)
        draw.ellipse([rx - sz, ry - sz, rx + sz, ry + sz], fill=(255, 65, 85, 220))
        draw.point((rx, ry), fill=(255, 215, 200, 255))
    return out


def make_motion_variant(
    base: Image.Image,
    foot_cx: int,
    dx: int = 0,
    dy: int = 0,
    sx: float = 1.0,
    sy: float = 1.0,
    rot_deg: float = 0.0,
    bolt_flash: bool = False,
    slash_phase: float = -1.0,
) -> tuple[Image.Image, int, int]:
    """Create a grounded animated frame from a key pose with clean foot anchor."""
    nw = max(8, round(base.width * sx))
    nh = max(8, round(base.height * sy))
    im = base.resize((nw, nh), Image.Resampling.LANCZOS)
    cx = round(foot_cx * sx)
    cy = nh - 1

    pad = 24
    canvas = Image.new("RGBA", (nw + pad * 2, nh + pad * 2), (0, 0, 0, 0))
    canvas.alpha_composite(im, (pad + dx, pad + dy))
    acx = pad + cx + dx
    acy = pad + cy

    if abs(rot_deg) > 0.1:
        canvas = canvas.rotate(rot_deg, resample=Image.Resampling.BICUBIC, center=(acx, acy))

    if bolt_flash:
        draw = ImageDraw.Draw(canvas)
        fx = min(canvas.width - 6, acx + int(nw * 0.48))
        fy = max(8, acy - int(nh * 0.62))
        draw.ellipse([fx - 9, fy - 6, fx + 9, fy + 6], fill=(255, 210, 110, 210))
        draw.ellipse([fx - 4, fy - 3, fx + 4, fy + 3], fill=(255, 252, 230, 255))

    if slash_phase >= 0.0:
        draw = ImageDraw.Draw(canvas)
        rx = acx + 12
        ry = acy - int(nh * 0.50)
        rad = int(nh * 0.68)
        a0 = int(-70 + slash_phase * 95)
        a1 = a0 + 115
        draw.arc([rx - rad, ry - rad, rx + rad, ry + rad], start=a0, end=a1, fill=(220, 35, 55, 225), width=8)
        draw.arc([rx - rad + 5, ry - rad + 5, rx + rad - 5, ry + rad - 5], start=a0 + 8, end=a1 - 10, fill=(255, 235, 230, 240), width=3)

    bb = canvas.getbbox()
    if not bb:
        return im, cx, cy
    cropped = canvas.crop(bb)
    return cropped, acx - bb[0], min(cropped.height - 1, acy - bb[1])


def pack_hero_sheet(
    clips: dict[str, list[tuple[Image.Image, int, int]]],
    pixel_art: bool,
    out_png: Path,
) -> dict[str, list[list[int]]]:
    """Pack frames into a sprite sheet whose lower half is a 1px white rim mask (cast.gd contract)."""
    processed: dict[str, list[tuple[Image.Image, int, int]]] = {}
    max_w = 0
    for cname, frames in clips.items():
        plist = []
        for im, ax, ay in frames:
            if pixel_art:
                # Crisp pixel art 2x (work on 1x texels -> nearest 2x)
                im2 = quantize_pixel_art(im, pixel_scale=2, colors=30, add_rim=True, rim_color=RIM_CHARCOAL, alpha_thresh=105)
            else:
                # Smooth 2.5D high-res sprite with subtle sharpen
                im2 = im.copy()
            # Ensure even dimensions cleanly
            plist.append((im2, max(0, min(im2.width - 1, ax)), max(0, min(im2.height - 1, ay))))
            max_w = max(max_w, im2.width)
        processed[cname] = plist

    sheet_w = max(1024, max_w * 4)
    x, y, row_h = 0, 0, 0
    layout: dict[str, list[list[int]]] = {}
    placements: list[tuple[Image.Image, int, int]] = []
    for cname, plist in processed.items():
        layout[cname] = []
        for im, ax, ay in plist:
            w, h = im.size
            if x + w > sheet_w:
                x = 0
                y += row_h + 2
                row_h = 0
            placements.append((im, x, y))
            layout[cname].append([x, y, w, h, ax, ay])
            x += w + 2
            row_h = max(row_h, h)

    half_h = y + row_h + 2
    sheet = Image.new("RGBA", (sheet_w, half_h * 2), (0, 0, 0, 0))
    for im, px, py in placements:
        sheet.alpha_composite(im, (px, py))

    # Build 1px white rim mask in lower half of sheet (used by cast.gd for player-slot color rim!)
    top_arr = np.asarray(sheet.crop((0, 0, sheet_w, half_h)))
    opaque = top_arr[..., 3] > 90
    up = np.pad(opaque[:-1, :], ((1, 0), (0, 0)), constant_values=False)
    dn = np.pad(opaque[1:, :], ((0, 1), (0, 0)), constant_values=False)
    lf = np.pad(opaque[:, :-1], ((0, 0), (1, 0)), constant_values=False)
    rt = np.pad(opaque[:, 1:], ((0, 0), (0, 1)), constant_values=False)
    rim = opaque & ~(up & dn & lf & rt)
    rim_rgba = np.zeros((half_h, sheet_w, 4), dtype=np.uint8)
    rim_rgba[rim] = [255, 255, 255, 255]
    sheet.paste(Image.fromarray(rim_rgba, "RGBA"), (0, half_h))
    sheet.save(out_png, optimize=True)
    return layout


def build_threejs_clips() -> dict[str, list[tuple[Image.Image, int, int]]]:
    sheet = Image.open(SRC / "threejs_knight_sheet.png").convert("RGBA")
    meta = json.loads((SRC / "threejs_knight_meta.json").read_text())
    # Measure idle standing height to calibrate exact 118px HD 2x height
    rx, ry, rw, rh = meta["clips"]["idle"][0]
    sample = sheet.crop((rx, ry, rx + rw, ry + rh))
    sbb = sample.getbbox()
    assert sbb, "empty Three.js knight idle frame"
    scale = 118.0 / max(1, (sbb[3] - sbb[1]))

    clips: dict[str, list[tuple[Image.Image, int, int]]] = {}
    for cname, rects in meta["clips"].items():
        frames = []
        for x, y, w, h in rects:
            cell = sheet.crop((x, y, x + w, y + h))
            nw, nh = round(w * scale), round(h * scale)
            scaled = cell.resize((nw, nh), Image.Resampling.LANCZOS)
            bb = scaled.getbbox()
            if not bb:
                continue
            cropped = scaled.crop(bb)
            # Compute grounded anchor X from lower body
            arr = np.asarray(cropped)
            bot = arr[int(cropped.height * 0.82):, :, 3] > 80
            xs = np.where(bot)[1]
            ax = int(np.median(xs)) if len(xs) > 0 else cropped.width // 2
            ay = cropped.height - 1
            frames.append((cropped, ax, ay))
        clips[cname] = frames
    return clips


def build_ai_code_clips() -> dict[str, list[tuple[Image.Image, int, int]]]:
    """Build animated clips from Sunburst + Nano Banana pose sheets refined in Python."""
    sb_poses = split_5_poses(SRC / "sunburst_knight_poses.png")
    nb_poses = split_5_poses(SRC / "nb_knight_poses.jpg")

    # Use Sunburst for ultra-gritty dark-steel idle/walk/aim/melee, and Nano Banana's fiery Wolf-Helm Berserker pose!
    p_idle, cx_idle = normalize_pose(sb_poses[0], target_h=118)
    p_walk, cx_walk = normalize_pose(sb_poses[1], target_h=116)
    p_walk2, cx_walk2 = normalize_pose(nb_poses[1], target_h=116)
    p_aim, cx_aim = normalize_pose(sb_poses[2], target_h=114)
    p_melee, cx_melee = normalize_pose(sb_poses[3], target_h=120)
    p_melee_nb, cx_melee_nb = normalize_pose(nb_poses[3], target_h=120)
    p_berserk, cx_berserk = normalize_pose(nb_poses[4], target_h=126)
    p_berserk_sb, cx_berserk_sb = normalize_pose(sb_poses[4], target_h=122)

    clips: dict[str, list[tuple[Image.Image, int, int]]] = {}

    # idle (4f)
    clips["idle"] = [
        make_motion_variant(p_idle, cx_idle, dy=0, sx=1.00, sy=1.00),
        make_motion_variant(p_idle, cx_idle, dy=-1, sx=1.01, sy=0.99),
        make_motion_variant(p_idle, cx_idle, dy=-2, sx=1.02, sy=0.98),
        make_motion_variant(p_idle, cx_idle, dy=-1, sx=1.01, sy=0.99),
    ]

    # walk (8f)
    clips["walk"] = [
        make_motion_variant(p_walk, cx_walk, dy=0, sx=1.00, sy=1.00, rot_deg=-2.0),
        make_motion_variant(p_walk, cx_walk, dy=-3, sx=0.97, sy=1.03, rot_deg=-4.0),
        make_motion_variant(p_idle, cx_idle, dy=-1, sx=1.02, sy=0.98, rot_deg=-3.0),
        make_motion_variant(p_walk, cx_walk, dy=1, sx=1.04, sy=0.96, rot_deg=-5.0),
        make_motion_variant(p_walk, cx_walk, dy=0, sx=1.01, sy=1.00, rot_deg=-2.5),
        make_motion_variant(p_walk, cx_walk, dy=-4, sx=0.96, sy=1.04, rot_deg=-4.5),
        make_motion_variant(p_idle, cx_idle, dy=-1, sx=1.01, sy=0.99, rot_deg=-2.5),
        make_motion_variant(p_walk, cx_walk, dy=1, sx=1.03, sy=0.97, rot_deg=-4.0),
    ]

    # aim across 5 elevations
    for name, ang in [("aim_up", 18.0), ("aim_high", 9.0), ("aim", 0.0), ("aim_low", -9.0), ("aim_down", -16.0)]:
        clips[name] = [
            make_motion_variant(p_aim, cx_aim, rot_deg=ang),
            make_motion_variant(p_aim, cx_aim, dy=-1, sx=1.01, sy=0.99, rot_deg=ang),
        ]

    # shoot (3f)
    clips["shoot"] = [
        make_motion_variant(p_aim, cx_aim, dx=-2, sx=0.98, sy=1.01, rot_deg=3.0, bolt_flash=True),
        make_motion_variant(p_aim, cx_aim, dx=-4, sx=0.97, sy=1.01, rot_deg=5.0),
        make_motion_variant(p_aim, cx_aim, dx=-1, rot_deg=1.5),
    ]

    # melee — Varredura Colossal (6f) — uses Sunburst's built-in steel-crimson slash cleanly!
    clips["melee"] = [
        make_motion_variant(p_idle, cx_idle, dx=-4, sx=0.96, sy=1.02, rot_deg=10.0),
        make_motion_variant(p_melee, cx_melee, dx=2, sx=1.00, sy=1.00, rot_deg=3.0),
        make_motion_variant(p_melee, cx_melee, dx=8, sx=1.05, sy=0.98, rot_deg=-4.0),
        make_motion_variant(p_melee, cx_melee, dx=10, sx=1.06, sy=0.97, rot_deg=-7.0),
        make_motion_variant(p_melee, cx_melee, dx=5, sx=1.01, sy=0.99, rot_deg=-2.0),
        make_motion_variant(p_idle, cx_idle, dx=1, rot_deg=-1.0),
    ]

    # jump / fall / crouch / dash / death
    clips["jump"] = [
        make_motion_variant(p_walk, cx_walk, dy=-4, sx=0.95, sy=1.06, rot_deg=-3.0),
        make_motion_variant(p_walk, cx_walk, dy=-6, sx=0.94, sy=1.07, rot_deg=-5.0),
    ]
    clips["fall"] = [
        make_motion_variant(p_walk, cx_walk, dy=-2, sx=0.98, sy=1.03, rot_deg=5.0),
        make_motion_variant(p_walk, cx_walk, dy=0, sx=1.00, sy=1.02, rot_deg=8.0),
    ]
    clips["crouch"] = [
        make_motion_variant(p_aim, cx_aim, dy=4, sx=1.10, sy=0.68, rot_deg=-6.0),
    ]
    clips["dash"] = [
        make_motion_variant(p_walk, cx_walk, dx=6, sx=1.14, sy=0.88, rot_deg=-15.0),
        make_motion_variant(p_walk, cx_walk, dx=8, sx=1.18, sy=0.86, rot_deg=-18.0),
    ]
    clips["death"] = [
        make_motion_variant(p_idle, cx_idle, rot_deg=24.0),
        make_motion_variant(p_idle, cx_idle, dy=12, rot_deg=58.0),
        make_motion_variant(p_idle, cx_idle, dy=26, rot_deg=86.0),
    ]

    # Fúria do Berserker (Wolf-Helm + Crimson Aura)
    clips["ult_idle"] = []
    for i in range(4):
        em = add_crimson_embers(p_berserk, i / 4.0, intensity=1.1)
        clips["ult_idle"].append(make_motion_variant(em, cx_berserk + 14, dy=-(i % 2), sx=1.01, sy=0.99))

    clips["ult_walk"] = []
    for i in range(6):
        base_b = p_berserk if i % 2 == 0 else p_berserk_sb
        cx_b = cx_berserk if i % 2 == 0 else cx_berserk_sb
        em = add_crimson_embers(base_b, i / 6.0, intensity=1.2)
        clips["ult_walk"].append(
            make_motion_variant(em, cx_b + 14, dy=-3 if i in (1, 4) else 0, sx=1.03, sy=0.98, rot_deg=-7.0 - (i % 3) * 2.0)
        )

    clips["ult_melee"] = []
    for i in range(6):
        em = add_crimson_embers(p_berserk if i in (0, 5) else p_melee_nb, i / 6.0, intensity=1.35)
        cx_b = (cx_berserk if i in (0, 5) else cx_melee_nb) + 14
        clips["ult_melee"].append(make_motion_variant(em, cx_b, dx=i * 2, sx=1.06, sy=0.98, rot_deg=-6.0 if i > 0 else 8.0))

    return clips


def write_knight_atlas_gd(layouts: dict[str, dict[str, list[list[int]]]]) -> None:
    lines = [
        "# Generated by tools/dev_bake_shootout.py — isolated Cavaleiro Negro Modo Dev atlas.",
        "extends RefCounted",
        "",
        "const DENSITY := 2",
        "",
        "const SHEETS := {",
    ]
    for key, clips in layouts.items():
        lines.append(f'\t"{key}": {{')
        for cname, rects in clips.items():
            lines.append(f'\t\t"{cname}": [')
            for r in rects:
                lines.append(f"\t\t\t{r},")
            lines.append("\t\t],")
        lines.append("\t},")
    lines.append("}")
    (OUT_CAST / "knight_atlas.gd").write_text("\n".join(lines) + "\n")


def bake_knight() -> None:
    print("=== Baking Cavaleiro Negro animation shootout ===")
    t3_clips = build_threejs_clips()
    ai_clips = build_ai_code_clips()

    layouts = {}
    layouts["threejs_pixel"] = pack_hero_sheet(t3_clips, True, OUT_CAST / "knight_threejs_pixel.png")
    layouts["threejs_25d"] = pack_hero_sheet(t3_clips, False, OUT_CAST / "knight_threejs_25d.png")
    layouts["ai_pixel"] = pack_hero_sheet(ai_clips, True, OUT_CAST / "knight_ai_pixel.png")
    layouts["ai_25d"] = pack_hero_sheet(ai_clips, False, OUT_CAST / "knight_ai_25d.png")
    write_knight_atlas_gd(layouts)
    print("  OK 4 Cavaleiro Negro sheets + knight_atlas.gd")

    # Selection portraits (384x384)
    p25 = fit_cover(Image.open(SRC / "sunburst_knight_portrait.png").convert("RGB"), (384, 384))
    p25.save(OUT_UI / "splash_knight_25d.png", optimize=True)
    ppx = fit_cover(Image.open(SRC / "nb_knight_portrait.jpg").convert("RGB"), (384, 384))
    ppx = quantize_pixel_art(ppx, pixel_scale=3, colors=48)
    ppx.save(OUT_UI / "splash_knight_pixel.png", optimize=True)
    print("  OK splash_knight_{pixel,25d}.png")


def build_4k_gallery() -> None:
    print("=== Building 4K Comparison Gallery ===")
    try:
        font_lg = ImageFont.truetype("/usr/share/fonts/TTF/LiberationSans-Bold.ttf", 44)
        font_md = ImageFont.truetype("/usr/share/fonts/TTF/LiberationSans-Bold.ttf", 30)
        font_sm = ImageFont.truetype("/usr/share/fonts/TTF/LiberationSans-Regular.ttf", 24)
    except Exception:
        font_lg = font_md = font_sm = ImageFont.load_default()

    # 1) Map Shootout 4K Board (3840x2160) — 4 columns x 2 rows
    board = Image.new("RGB", (3840, 2160), (10, 14, 22))
    draw = ImageDraw.Draw(board)
    draw.text((48, 28), "THE LAST ARROW · DUELO VISUAL DE MAPAS (FORTALEZA DE GELO · 4K)", fill=(235, 245, 255), font=font_lg)
    draw.text((48, 86), "Linha superior: Estilo A (Pixel Art HD 2x AAA)  |  Linha inferior: Estilo B (Arte Pintada 2.5D 4K)  |  Esquerda: Atual (Referência)", fill=(150, 185, 215), font=font_sm)

    def compose_preview(bg_p: Path, blk_p: Path, tw: int, th: int) -> Image.Image:
        bg = Image.open(bg_p).convert("RGB").crop((MARGIN, MARGIN, MARGIN + GRID[0], MARGIN + GRID[1])).convert("RGBA")
        blk = Image.open(blk_p).convert("RGBA").resize(GRID, Image.Resampling.NEAREST)
        bg.alpha_composite(blk, (0, 0))
        return bg.convert("RGB").resize((tw, th), Image.Resampling.LANCZOS)

    cw, ch = 910, 512
    gap_x, gap_y = 32, 92
    x0, y0 = 48, 150
    specs = [
        ("Atual (Referência HD 2x)", ROOT / "game/art/ice/ice_hall_bg.png", ROOT / "game/art/ice/ice_hall_blocks.png",
         "Atual (Referência HD 2x)", ROOT / "game/art/ice/ice_hall_bg.png", ROOT / "game/art/ice/ice_hall_blocks.png"),
        ("Sunburst · Pixel HD 2x", OUT_MAPS / "sunburst_pixel_bg.png", OUT_MAPS / "sunburst_pixel_blocks.png",
         "Sunburst · 2.5D 4K", OUT_MAPS / "sunburst_25d_bg.png", OUT_MAPS / "sunburst_25d_blocks.png"),
        ("Nano Banana 3 · Pixel HD 2x", OUT_MAPS / "nanobanana_pixel_bg.png", OUT_MAPS / "nanobanana_pixel_blocks.png",
         "Nano Banana 3 · 2.5D 4K", OUT_MAPS / "nanobanana_25d_bg.png", OUT_MAPS / "nanobanana_25d_blocks.png"),
        ("Híbrido Three.js+IA · Pixel HD 2x", OUT_MAPS / "threejs_pixel_bg.png", OUT_MAPS / "threejs_pixel_blocks.png",
         "Híbrido Three.js+IA · 2.5D 4K", OUT_MAPS / "threejs_25d_bg.png", OUT_MAPS / "threejs_25d_blocks.png"),
    ]
    for i, (lt, bgt, blt, lb, bgb, blb) in enumerate(specs):
        px = x0 + i * (cw + gap_x)
        # Top row (Pixel)
        board.paste(compose_preview(bgt, blt, cw, ch), (px, y0))
        draw.rectangle([px, y0, px + cw, y0 + ch], outline=(70, 120, 165), width=3)
        draw.text((px + 12, y0 + ch + 10), lt, fill=(220, 240, 255), font=font_md)
        # Bottom row (2.5D)
        py2 = y0 + ch + gap_y + 320
        board.paste(compose_preview(bgb, blb, cw, ch), (px, py2))
        draw.rectangle([px, py2, px + cw, py2 + ch], outline=(210, 165, 95), width=3)
        draw.text((px + 12, py2 + ch + 10), lb, fill=(255, 232, 185), font=font_md)

    board.save(REPORT_DIR / "comparativo-mapas-4k.png", optimize=True)

    # 2) Cavaleiro Negro 4K Board (3840x2160)
    kb = Image.new("RGB", (3840, 2160), (12, 12, 18))
    kdraw = ImageDraw.Draw(kb)
    kdraw.text((48, 28), "THE LAST ARROW · CAVALEIRO NEGRO — DUELO DE PIPELINES & ESTILOS (4K)", fill=(245, 240, 240), font=font_lg)
    kdraw.text((48, 86), "Idle · Corrida · Mira (Besta) · Varredura Colossal (Melee) · Fúria do Berserker (Elmo Lupino)", fill=(210, 140, 150), font=font_sm)

    # Portraits on right
    p_px = Image.open(OUT_UI / "splash_knight_pixel.png").resize((520, 520), Image.Resampling.NEAREST)
    p_25 = Image.open(OUT_UI / "splash_knight_25d.png").resize((520, 520), Image.Resampling.LANCZOS)
    kb.paste(p_px, (3240, 220))
    kdraw.rectangle([3240, 220, 3760, 740], outline=(90, 160, 220), width=4)
    kdraw.text((3240, 755), "Retrato · Pixel HD 2x (NB3)", fill=(200, 230, 255), font=font_md)

    kb.paste(p_25, (3240, 1140))
    kdraw.rectangle([3240, 1140, 3760, 1660], outline=(230, 95, 110), width=4)
    kdraw.text((3240, 1675), "Retrato · 2.5D 4K (Sunburst)", fill=(255, 200, 205), font=font_md)

    # 4 pipeline rows on the left
    atlas_text = (OUT_CAST / "knight_atlas.gd").read_text()
    # Re-read using simple regex or direct sheet inspection
    row_specs = [
        ("1. Three.js 3D→2D · Pixel HD 2x", "threejs_pixel", OUT_CAST / "knight_threejs_pixel.png", True),
        ("2. Three.js 3D→2D · 2.5D 4K", "threejs_25d", OUT_CAST / "knight_threejs_25d.png", False),
        ("3. Sunburst + NB3 + Código · Pixel HD 2x", "ai_pixel", OUT_CAST / "knight_ai_pixel.png", True),
        ("4. Sunburst + NB3 + Código · 2.5D 4K", "ai_25d", OUT_CAST / "knight_ai_25d.png", False),
    ]
    sample_clips = [("idle", 0), ("walk", 1), ("aim", 0), ("melee", 2), ("ult_idle", 0)]
    # Parse frames cleanly from atlas_gd
    # Recompute directly from file lines
    parsed: dict[str, dict[str, list[list[int]]]] = {}
    cur_s, cur_c = None, None
    for line in atlas_text.splitlines():
        ms = re.match(r'^\t"(\w+)": \{$', line)
        mc = re.match(r'^\t\t"(\w+)": \[$', line)
        mr = re.match(r'^\t\t\t\[(.*?)\],$', line)
        if ms:
            cur_s = ms.group(1)
            parsed[cur_s] = {}
        elif mc and cur_s:
            cur_c = mc.group(1)
            parsed[cur_s][cur_c] = []
        elif mr and cur_s and cur_c:
            parsed[cur_s][cur_c].append([int(v.strip()) for v in mr.group(1).split(",")])

    for r_idx, (title, key, sheet_p, is_px) in enumerate(row_specs):
        ry = 165 + r_idx * 485
        kdraw.rectangle([48, ry, 3160, ry + 445], fill=(22, 26, 36), outline=(85, 110, 145) if is_px else (180, 90, 105), width=3)
        kdraw.text((72, ry + 14), title, fill=(235, 240, 250), font=font_md)
        sh = Image.open(sheet_p).convert("RGBA")
        for c_idx, (cname, fidx) in enumerate(sample_clips):
            frames = parsed[key].get(cname, [])
            if not frames:
                continue
            fx, fy, fw, fh, ax, ay = frames[min(fidx, len(frames) - 1)]
            crop = sh.crop((fx, fy, fx + fw, fy + fh))
            scale = 2.6
            tw, th = round(fw * scale), round(fh * scale)
            rs = crop.resize((tw, th), Image.Resampling.NEAREST if is_px else Image.Resampling.LANCZOS)
            cx = 360 + c_idx * 590
            by = ry + 410
            kb.paste(rs, (cx - round(ax * scale), by - round(ay * scale)), rs)
            kdraw.text((cx - 75, ry + 412), cname, fill=(145, 165, 190), font=font_sm)

    kb.save(REPORT_DIR / "comparativo-cavaleiro-4k.png", optimize=True)

    # 3) HTML gallery for TV / browser inspection
    html = """<!doctype html>
<html lang="pt-BR">
<head>
<meta charset="utf-8">
<title>The Last Arrow · Duelo Visual Modo Dev (4K)</title>
<style>
  body { margin: 0; background: #0a0e16; color: #eef5ff; font-family: system-ui, sans-serif; padding: 28px; }
  h1 { margin: 0 0 8px; font-size: 32px; }
  p { color: #9eb8d4; margin: 0 0 24px; }
  .card { background: #121926; border: 1px solid #283a54; border-radius: 12px; padding: 18px; margin-bottom: 28px; }
  img { width: 100%; height: auto; border-radius: 8px; display: block; image-rendering: auto; }
  h2 { margin: 0 0 12px; font-size: 22px; color: #ffd996; }
</style>
</head>
<body>
  <h1>The Last Arrow · Galeria Comparativa 4K (Modo Dev)</h1>
  <p>Todas as combinações abaixo também estão jogáveis e alternáveis em tempo real dentro do <strong>Modo Dev</strong> do jogo.</p>
  <div class="card">
    <h2>1. Fortaleza de Gelo — Atual × Sunburst × Nano Banana 3 × Híbrido Three.js + IA (Pixel HD 2× vs 2.5D 4K)</h2>
    <img src="comparativo-mapas-4k.png" alt="Comparativo de mapas 4K">
  </div>
  <div class="card">
    <h2>2. Cavaleiro Negro — Three.js 3D→2D × Sunburst + Nano Banana 3 + Código (Pixel HD 2× vs 2.5D 4K)</h2>
    <img src="comparativo-cavaleiro-4k.png" alt="Comparativo Cavaleiro Negro 4K">
  </div>
</body>
</html>
"""
    (REPORT_DIR / "galeria.html").write_text(html)
    print(f"  OK 4K gallery written to {REPORT_DIR}")


if __name__ == "__main__":
    rows = load_ice_hall()
    bake_maps(rows)
    bake_knight()
    build_4k_gallery()
    print("ALL MODO DEV SHOOTOUT ASSETS BAKED SUCCESSFULLY.")
