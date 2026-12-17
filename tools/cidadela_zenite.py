#!/usr/bin/env python3
"""Bake pixel-art layers for all 7 stages of Cidadela do Zênite (Modo Dev).

Reads each `zenite_1` .. `zenite_7` 32x18 grid directly from `game/sim/maps.gd`
so every solid stone block (`#`), thin bronze one-way walkway (`-`), cracked
ash-stone slab (`x`) and blastable crypt wall (`b`) aligns 1:1 with collision.

Outputs in `game/dev/maps/zenite/`:
  zenite_N_bg.webp     972x552 lossless pixel-art backdrop (WORLD + 2*MARGIN)
  zenite_N_blocks.png  1920x1080 crisp 2x nearest-neighbor HD pixel art
  zenite_N_break.png   8-column atlas of 60x60 HD tiles (when fragile tiles exist)

Run from repository root:
  python3 tools/cidadela_zenite.py [1 ... 7]
"""
from __future__ import annotations

import math
import random
import re
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageOps

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "tools/sol_src"
OUT = ROOT / "game/dev/maps/zenite"
MAPS_GD = ROOT / "game/sim/maps.gd"

COLS, ROWS = 32, 18
T = 30  # Logical pixel-art tile size (960x540 world, upscaled 2x NEAREST -> 1920x1080)
MARGIN = 6
W, H = COLS * T, ROWS * T
BG_SIZE = (W + 2 * MARGIN, H + 2 * MARGIN)

# Unified warm charcoal-obsidian + solar gold palette across all 7 Zenite stages
INK = (14, 11, 18, 255)
OBS_DARK = (26, 22, 27, 255)
STONE_SHD = (39, 33, 38, 255)
STONE_BASE = (54, 46, 50, 255)
STONE_MID = (73, 62, 63, 255)
STONE_HI = (96, 82, 79, 255)
STONE_WARM = (122, 101, 90, 255)

BRONZE_DARK = (64, 42, 30, 255)
BRONZE_MID = (120, 80, 48, 255)
BRONZE_HI = (182, 130, 72, 255)
GOLD_TRIM = (232, 180, 88, 255)
GOLD_SPEC = (255, 229, 152, 255)

WOOD_DARK = (52, 34, 26, 255)
WOOD_MID = (96, 64, 42, 255)
WOOD_HI = (142, 98, 60, 255)

CHAIN_DARK = (20, 16, 22, 245)
CHAIN_MID = (108, 76, 48, 245)
CHAIN_HI = (194, 142, 78, 245)

FLAME_OUT = (145, 36, 22, 255)
FLAME_RED = (218, 76, 28, 255)
FLAME_ORG = (248, 144, 38, 255)
FLAME_YEL = (255, 214, 78, 255)
FLAME_CORE = (255, 248, 198, 255)

# Stage-specific altar regions (cy_set, x_min, x_max) and decorative floor braziers [(cx, floor_row)]
ALTAR_SPEC = {
    1: ({14, 15}, 11, 20),
    2: ({15}, 12, 19),
    5: ({13}, 12, 19),
    7: ({14, 15}, 10, 21),
}
BRAZIER_SPEC = {
    1: [(10, 16), (21, 16)],
    2: [(11, 16), (20, 16)],
    3: [(1, 16), (30, 16)],
    4: [(13, 16), (18, 16)],
    5: [(1, 16), (30, 16)],
    6: [(13, 16), (18, 16)],
    7: [(6, 16), (25, 16)],
}


def read_grid(level_id: str) -> list[str]:
    text = MAPS_GD.read_text(encoding="utf-8")
    block = text.split(f'"{level_id}": [', 1)[1].split("]", 1)[0]
    rows = re.findall(r'"([.#=xb-]{32})"', block)
    assert len(rows) == ROWS, f"Expected {ROWS} rows for {level_id}, got {len(rows)}"
    return rows


def bake_bg(stage_num: int) -> Image.Image:
    src = SRC / f"zenite_{stage_num}_bg_src.png"
    bg = Image.open(src).convert("RGB")
    bg = ImageOps.fit(bg, BG_SIZE, method=Image.Resampling.LANCZOS)
    bg = bg.filter(ImageFilter.UnsharpMask(radius=1.0, percent=120, threshold=2))
    bg = ImageEnhance.Contrast(bg).enhance(1.04)
    bg.save(OUT / f"zenite_{stage_num}_bg.webp", lossless=True, method=6)
    return bg


def px(img: Image.Image, x: int, y: int, color: tuple[int, int, int, int]) -> None:
    if 0 <= x < img.width and 0 <= y < img.height:
        img.putpixel((x, y), color)


def draw_stone_cell(
    img: Image.Image,
    d: ImageDraw.ImageDraw,
    cx: int,
    cy: int,
    up: bool,
    down: bool,
    left: bool,
    right: bool,
    rng: random.Random,
    is_altar: bool = False,
    altar_face_row: bool = False,
    keystone_side: int = 0,
) -> None:
    x0, y0 = cx * T, cy * T
    x1, y1 = x0 + T - 1, y0 + T - 1

    base = STONE_SHD if up else STONE_BASE
    d.rectangle((x0, y0, x1, y1), fill=base)

    # Three wide horizontal running-bond ashlar courses per 30px tile (10px each)
    courses = [(0, 9), (10, 19), (20, 29)]
    for idx, (ry0, ry1) in enumerate(courses):
        if not up and idx == 0:
            continue
        split = ((cx * 13 + cy * 17 + idx * 11) % 16) + 7
        for s0, s1 in ((0, split), (split, T)):
            bx0 = x0 + s0
            bx1 = x0 + s1 - 1
            if bx1 - bx0 < 2:
                continue
            by0 = y0 + ry0
            by1 = y0 + ry1
            if up:
                tone = rng.choice([OBS_DARK, STONE_SHD, STONE_SHD, STONE_BASE])
                hi = STONE_BASE
            else:
                tone = rng.choice([STONE_SHD, STONE_BASE, STONE_BASE, STONE_MID])
                hi = STONE_MID if tone != STONE_MID else STONE_HI
            d.rectangle((bx0, by0, bx1, by1), fill=tone)
            d.line((bx0, by0, bx1, by0), fill=hi)
            d.line((bx0, by0, bx0, by1), fill=hi)
            d.line((bx0, by1, bx1, by1), fill=OBS_DARK)
            d.line((bx1, by0, bx1, by1), fill=OBS_DARK)
            if rng.random() < 0.45 and bx1 - bx0 >= 6:
                tx = rng.randint(bx0 + 2, bx1 - 2)
                ty = rng.randint(by0 + 2, by1 - 2)
                px(img, tx, ty, STONE_HI if not up else STONE_MID)
                px(img, tx + 1, ty + 1, OBS_DARK)

    # Exposed TOP surface: crisp ink + warm gilded solar lip + carved geometric frieze
    if not up:
        d.rectangle((x0, y0 + 3, x1, y0 + 13), fill=OBS_DARK)
        d.line((x0, y0 + 4, x1, y0 + 4), fill=STONE_SHD)
        d.line((x0, y0 + 12, x1, y0 + 12), fill=STONE_MID)
        d.line((x0, y0 + 13, x1, y0 + 13), fill=INK)

        frieze_hi = BRONZE_HI if is_altar else STONE_WARM
        frieze_mid = BRONZE_MID if is_altar else STONE_MID
        for fx in range(x0, x1 + 1, 10):
            d.line((fx + 1, y0 + 6, fx + 7, y0 + 6), fill=frieze_hi)
            d.line((fx + 7, y0 + 6, fx + 7, y0 + 10), fill=frieze_mid)
            d.line((fx + 3, y0 + 10, fx + 7, y0 + 10), fill=frieze_mid)
            d.line((fx + 3, y0 + 8, fx + 3, y0 + 10), fill=frieze_hi)
            px(img, fx + 5, y0 + 8, GOLD_TRIM if is_altar else BRONZE_HI)

        d.line((x0, y0, x1, y0), fill=INK)
        d.line((x0, y0 + 1, x1, y0 + 1), fill=GOLD_TRIM if is_altar else BRONZE_HI)
        d.line((x0, y0 + 2, x1, y0 + 2), fill=BRONZE_MID if is_altar else STONE_WARM)
        d.line((x0, y0 + 3, x1, y0 + 3), fill=BRONZE_DARK)
        for gx in range(x0 + 2, x1 - 1, 5):
            px(img, gx, y0 + 1, GOLD_SPEC if is_altar else GOLD_TRIM)

    # Ornate carved solar chevron on top altar facade
    if is_altar and altar_face_row and not up:
        mid_x = x0 + T // 2
        d.rectangle((x0 + 1, y0 + 15, x1 - 1, y1 - 2), fill=STONE_SHD)
        d.line((x0, y0 + 15, x1, y0 + 15), fill=BRONZE_DARK)
        d.line((mid_x - 8, y0 + 17, mid_x, y0 + 25), fill=BRONZE_HI)
        d.line((mid_x + 8, y0 + 17, mid_x, y0 + 25), fill=BRONZE_HI)
        d.line((mid_x - 4, y0 + 17, mid_x, y0 + 21), fill=GOLD_TRIM)
        d.line((mid_x + 4, y0 + 17, mid_x, y0 + 21), fill=GOLD_TRIM)
        px(img, mid_x, y0 + 18, GOLD_SPEC)

    if not down:
        d.line((x0, y1 - 2, x1, y1 - 2), fill=BRONZE_DARK)
        d.line((x0, y1 - 1, x1, y1 - 1), fill=OBS_DARK)
        d.line((x0, y1, x1, y1), fill=INK)
        for gx in range(x0 + 3, x1 - 2, 10):
            px(img, gx, y1 - 2, BRONZE_MID)

    if not left:
        d.line((x0, y0, x0, y1), fill=INK)
        d.line((x0 + 1, y0 + 1, x0 + 1, y1 - 1), fill=STONE_HI if not up else STONE_MID)
    if not right:
        d.line((x1, y0, x1, y1), fill=INK)
        d.line((x1 - 1, y0 + 1, x1 - 1, y1 - 1), fill=OBS_DARK)

    # Square bronze keystone boss where a bronze catwalk attaches to stone
    if keystone_side != 0 and not up:
        kx0 = x1 - 11 if keystone_side > 0 else x0
        kx1 = kx0 + 11
        ky0, ky1 = y0, y0 + 15
        d.rectangle((kx0, ky0, kx1, ky1), fill=BRONZE_DARK, outline=INK)
        d.rectangle((kx0 + 1, ky0 + 1, kx1 - 1, ky1 - 1), fill=BRONZE_MID)
        d.line((kx0 + 1, ky0 + 1, kx1 - 1, ky0 + 1), fill=GOLD_TRIM)
        d.line((kx0 + 1, ky0 + 1, kx0 + 1, ky1 - 1), fill=BRONZE_HI)
        d.rectangle((kx0 + 3, ky0 + 4, kx1 - 3, ky1 - 4), fill=OBS_DARK, outline=BRONZE_HI)
        mx, my = (kx0 + kx1) // 2, (ky0 + ky1) // 2
        px(img, mx, my, GOLD_SPEC)
        for ox, oy in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            px(img, mx + ox, my + oy, GOLD_TRIM)


def draw_oneway_span(
    img: Image.Image,
    d: ImageDraw.ImageDraw,
    x_start: int,
    x_end: int,
    cy: int,
    touch_left: bool,
    touch_right: bool,
) -> None:
    """Thin bronze-and-dark-wood one-way catwalk (exact 6 logical px = TILE/5)."""
    ax = x_start * T
    bx = x_end * T - 1
    by = cy * T

    d.rectangle((ax, by, bx, by + 5), fill=INK)
    d.line((ax + 1, by + 1, bx - 1, by + 1), fill=GOLD_TRIM)
    d.rectangle((ax + 1, by + 2, bx - 1, by + 3), fill=WOOD_MID)
    d.line((ax + 1, by + 4, bx - 1, by + 4), fill=WOOD_DARK)

    for x in range(ax + 3, bx - 2, 6):
        px(img, x, by + 1, GOLD_SPEC)
        px(img, x + 2, by + 2, WOOD_HI)
        px(img, x + 4, by + 2, WOOD_DARK)
        px(img, x + 4, by + 3, WOOD_DARK)
        px(img, x + 1, by + 3, BRONZE_HI)

    for cx in range(x_start, x_end):
        mx = cx * T + T // 2
        d.rectangle((mx - 2, by + 5, mx + 2, by + 7), fill=INK)
        d.line((mx - 1, by + 6, mx + 1, by + 6), fill=BRONZE_MID)

    for edge_x, side in [(ax, 1), (bx - 4, -1)]:
        d.rectangle((edge_x, by, edge_x + 4, by + 8), fill=INK)
        d.rectangle((edge_x + 1, by + 1, edge_x + 3, by + 7), fill=BRONZE_MID)
        px(img, edge_x + 2, by + 2, GOLD_SPEC)
        px(img, edge_x + 2, by + 5, BRONZE_HI)
        if not touch_left and not touch_right:
            sx = edge_x + (3 if side == 1 else 1)
            d.line((sx, by + 8, sx + side * 4, by + 12), fill=INK, width=2)
            d.line((sx, by + 8, sx + side * 3, by + 11), fill=BRONZE_MID, width=1)


def draw_fragile_tile(kind: str, rng: random.Random) -> Image.Image:
    """Crisp 30x30 pixel-art fragile tile (`x` cracked ash-stone or `b` blastable crypt wall)."""
    tile = Image.new("RGBA", (T, T), (0, 0, 0, 0))
    d = ImageDraw.Draw(tile)
    if kind == "x":
        # Cracked volcanic ash-stone with glowing ember fissures (breaks underfoot)
        d.rectangle((0, 0, T - 1, T - 1), fill=STONE_SHD, outline=INK)
        d.rectangle((1, 3, T - 2, T - 2), fill=STONE_BASE)
        # Fiery warning top lip
        d.line((1, 1, T - 2, 1), fill=FLAME_YEL)
        d.line((1, 2, T - 2, 2), fill=FLAME_ORG)
        d.line((1, T - 2, T - 2, T - 2), fill=OBS_DARK)
        # Jagged glowing ember fault lines
        s = rng.randint(10, 19)
        main_crack = [(s, 1), (s - 3, 8), (s + 2, 14), (s - 2, 21), (s + 1, T - 2)]
        branch_l = [(s - 3, 8), (6, 12), (2, 10)]
        branch_r = [(s + 2, 14), (22, 17), (27, 15)]
        for path in (main_crack, branch_l, branch_r):
            d.line(path, fill=INK, width=3)
            d.line(path, fill=FLAME_RED, width=2)
            d.line(path, fill=FLAME_YEL, width=1)
        px(tile, s, 2, FLAME_CORE)
        px(tile, s + 2, 14, FLAME_CORE)
    else:
        # Blastable bronze-braced solar crypt masonry (`b`)
        d.rectangle((0, 0, T - 1, T - 1), fill=OBS_DARK, outline=INK)
        d.rectangle((1, 1, T - 2, T - 2), fill=BRONZE_DARK, outline=BRONZE_MID)
        # Vertical iron-bronze crypt bars
        for bx in (5, 11, 17, 23):
            d.rectangle((bx, 2, bx + 2, T - 3), fill=STONE_MID, outline=INK)
            d.line((bx + 1, 3, bx + 1, T - 4), fill=BRONZE_HI)
        # Diagonal cross-braces
        d.line((2, 2, T - 3, T - 3), fill=INK, width=5)
        d.line((2, T - 3, T - 3, 2), fill=INK, width=5)
        d.line((3, 3, T - 4, T - 4), fill=BRONZE_MID, width=3)
        d.line((3, T - 4, T - 4, 3), fill=BRONZE_MID, width=3)
        d.line((3, 3, T - 4, T - 4), fill=GOLD_TRIM, width=1)
        d.line((3, T - 4, T - 4, 3), fill=GOLD_TRIM, width=1)
        # Central glowing solar diamond boss
        mid = T // 2
        for r, col in ((7, INK), (5, FLAME_RED), (3, GOLD_TRIM), (1, FLAME_CORE)):
            d.polygon([(mid, mid - r), (mid + r, mid), (mid, mid + r), (mid - r, mid)], fill=col)
        for rx, ry in ((3, 3), (T - 4, 3), (3, T - 4), (T - 4, T - 4)):
            px(tile, rx, ry, GOLD_SPEC)
    return tile


def draw_hanging_chain(img: Image.Image, x: int, y_top: int, length: int) -> None:
    for dy in range(0, length, 5):
        y = y_top + dy
        if (dy // 5) % 2 == 0:
            for ox in (-1, 0, 1):
                px(img, x + ox, y, CHAIN_DARK)
                px(img, x + ox, y + 4, CHAIN_DARK)
            for oy in (1, 2, 3):
                px(img, x - 2, y + oy, CHAIN_DARK)
                px(img, x + 2, y + oy, CHAIN_DARK)
                px(img, x - 1, y + oy, CHAIN_MID)
                px(img, x + 1, y + oy, CHAIN_HI)
        else:
            for oy in range(5):
                px(img, x - 1, y + oy, CHAIN_DARK)
                px(img, x + 1, y + oy, CHAIN_DARK)
                px(img, x, y + oy, CHAIN_HI if oy in (1, 2) else CHAIN_MID)


def draw_catenary_chain(img: Image.Image, x0: int, x1: int, y0: int, sag: int) -> None:
    span = max(1, x1 - x0)
    for x in range(x0, x1 + 1, 2):
        t = (x - x0) / span
        y = int(round(y0 + sag * 4.0 * t * (1.0 - t)))
        px(img, x, y - 1, CHAIN_DARK)
        px(img, x + 1, y - 1, CHAIN_DARK)
        px(img, x, y, CHAIN_HI if (x // 2) % 2 == 0 else CHAIN_MID)
        px(img, x + 1, y, CHAIN_MID if (x // 2) % 2 == 0 else CHAIN_DARK)
        px(img, x, y + 1, CHAIN_DARK)
        px(img, x + 1, y + 1, CHAIN_DARK)


def draw_corbel_arch(d: ImageDraw.ImageDraw, x_wall: int, y_top: int, facing: int) -> None:
    steps = [(18, 4), (13, 9), (8, 15), (4, 22)]
    for width, height in steps:
        if facing > 0:
            rect = (x_wall, y_top, x_wall + width, y_top + height)
            hi_x = x_wall + width - 1
        else:
            rect = (x_wall - width, y_top, x_wall, y_top + height)
            hi_x = x_wall - width + 1
        d.rectangle(rect, fill=OBS_DARK, outline=INK)
        d.line((hi_x, y_top + 1, hi_x, y_top + height - 1), fill=STONE_MID)


def draw_brazier(img: Image.Image, d: ImageDraw.ImageDraw, cx_px: int, floor_y: int) -> None:
    flame_cy = floor_y - 24
    for dy in range(-20, 14):
        for dx in range(-20, 21):
            dist = math.hypot(dx, dy)
            if 5 < dist < 19 and ((dx + dy) & 1) == 0:
                alpha = int(max(0.0, (1.0 - dist / 19.0)) * 72)
                if alpha > 8:
                    tx, ty = cx_px + dx, flame_cy + dy
                    if 0 <= tx < W and 0 <= ty < H:
                        cur = img.getpixel((tx, ty))
                        if cur[3] == 0:
                            img.putpixel((tx, ty), (250, 148, 42, alpha))

    d.rectangle((cx_px - 8, floor_y - 4, cx_px + 8, floor_y - 1), fill=STONE_MID, outline=INK)
    d.line((cx_px - 7, floor_y - 3, cx_px + 7, floor_y - 3), fill=STONE_HI)
    d.rectangle((cx_px - 5, floor_y - 9, cx_px + 5, floor_y - 4), fill=BRONZE_DARK, outline=INK)
    d.line((cx_px - 3, floor_y - 8, cx_px - 3, floor_y - 5), fill=BRONZE_HI)
    d.polygon(
        [
            (cx_px - 11, floor_y - 16),
            (cx_px + 11, floor_y - 16),
            (cx_px + 7, floor_y - 9),
            (cx_px - 7, floor_y - 9),
        ],
        fill=BRONZE_MID,
        outline=INK,
    )
    d.line((cx_px - 10, floor_y - 15, cx_px + 10, floor_y - 15), fill=GOLD_TRIM)
    d.line((cx_px - 9, floor_y - 14, cx_px + 9, floor_y - 14), fill=GOLD_SPEC)
    d.line((cx_px - 7, floor_y - 12, cx_px + 7, floor_y - 12), fill=BRONZE_DARK)

    flame_art = [
        "......r......",
        ".....ror.....",
        "....rroor....",
        "....royor....",
        "...rroyorr...",
        "...royyyor...",
        "..rroycyorr..",
        "..roycccyor..",
        ".rroycccyorr.",
        ".royycccyyor.",
        ".rroyyccyorr.",
        "..rrooyyoor..",
    ]
    cmap = {"r": FLAME_RED, "o": FLAME_ORG, "y": FLAME_YEL, "c": FLAME_CORE}
    top_y = floor_y - 16 - len(flame_art)
    half_w = len(flame_art[0]) // 2
    for ry, line in enumerate(flame_art):
        for rx, ch in enumerate(line):
            if ch != ".":
                px(img, cx_px + rx - half_w, top_y + ry, cmap[ch])
    px(img, cx_px - 4, top_y - 2, FLAME_YEL)
    px(img, cx_px + 5, top_y - 4, FLAME_ORG)
    px(img, cx_px + 1, top_y - 7, FLAME_CORE)
    px(img, cx_px - 2, top_y - 10, FLAME_YEL)


def bake_stage(stage_num: int) -> None:
    level = f"zenite_{stage_num}"
    rows = read_grid(level)
    bg = bake_bg(stage_num)

    rng = random.Random(20261217 + stage_num * 97)
    decor = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    solid_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d_dec = ImageDraw.Draw(decor)
    d_sol = ImageDraw.Draw(solid_layer)

    def at(x: int, y: int) -> str:
        return rows[y % ROWS][x % COLS]

    # 1. Drop-shadows beneath exposed stone overhangs + automatic corbels & chains
    for cy in range(ROWS):
        for cx in range(COLS):
            if at(cx, cy) == "#" and at(cx, cy + 1) != "#":
                x0, y_bot = cx * T, (cy + 1) * T
                for step, alpha in enumerate((125, 80, 38)):
                    d_dec.line((x0, y_bot + step, x0 + T - 1, y_bot + step), fill=(10, 8, 16, alpha))

    # Automatic side corbels & hanging chains under wide horizontal stone overhangs
    for cy in range(2, ROWS - 3):
        if at(0, cy) == "#" and at(0, cy + 1) == "." and at(0, cy + 2) == ".":
            draw_corbel_arch(d_dec, 0, (cy + 1) * T, +1)
        if at(COLS - 1, cy) == "#" and at(COLS - 1, cy + 1) == "." and at(COLS - 1, cy + 2) == ".":
            draw_corbel_arch(d_dec, W - 1, (cy + 1) * T, -1)
        cx = 0
        while cx < COLS:
            if at(cx, cy) != "#":
                cx += 1
                continue
            end = cx + 1
            while end < COLS and at(end, cy) == "#":
                end += 1
            span = end - cx
            clear_below = all(at(x, cy + 1) == "." and at(x, cy + 2) == "." for x in range(cx, end))
            if clear_below and span >= 5:
                # Hanging bronze chains near exposed inner corners
                if cx == 0 and end < COLS:
                    draw_hanging_chain(decor, (end - 1) * T + 12, (cy + 1) * T, 24)
                    if span >= 6:
                        draw_catenary_chain(decor, 18, (end - 2) * T + 20, (cy + 1) * T + 1, 13)
                elif end == COLS and cx > 0:
                    draw_hanging_chain(decor, cx * T + 18, (cy + 1) * T, 24)
                    if span >= 6:
                        draw_catenary_chain(decor, (cx + 2) * T - 20, W - 18, (cy + 1) * T + 1, 13)
                else:
                    draw_hanging_chain(decor, cx * T + 10, (cy + 1) * T, 20)
                    draw_hanging_chain(decor, (end - 1) * T + 20, (cy + 1) * T, 20)
            cx = end

    # 2. Solid stone cells (`#`) and fragile cells (`b`, `x`)
    altar_rows, altar_x0, altar_x1 = ALTAR_SPEC.get(stage_num, (set(), -1, -1))
    altar_top_row = min(altar_rows) if altar_rows else -1

    fragile_tiles: list[Image.Image] = []
    for cy in range(ROWS):
        for cx in range(COLS):
            ch = at(cx, cy)
            if ch in ("x", "b"):
                fragile_tiles.append(draw_fragile_tile(ch, rng))
                continue
            if ch != "#":
                continue
            is_altar = cy in altar_rows and altar_x0 <= cx <= altar_x1
            keystone_side = 0
            if cx < COLS - 1 and at(cx + 1, cy) == "-":
                keystone_side = +1
            elif cx > 0 and at(cx - 1, cy) == "-":
                keystone_side = -1
            draw_stone_cell(
                solid_layer,
                d_sol,
                cx,
                cy,
                up=at(cx, cy - 1) == "#",
                down=at(cx, cy + 1) == "#",
                left=at(cx - 1, cy) == "#",
                right=at(cx + 1, cy) == "#",
                rng=rng,
                is_altar=is_altar,
                altar_face_row=(cy == altar_top_row),
                keystone_side=keystone_side,
            )

    # 3. Thin bronze one-way catwalk spans (`-`)
    for cy in range(ROWS):
        cx = 0
        while cx < COLS:
            if at(cx, cy) != "-":
                cx += 1
                continue
            end = cx + 1
            while end < COLS and at(end, cy) == "-":
                end += 1
            touch_left = cx > 0 and at(cx - 1, cy) in ("#", "x", "b")
            touch_right = end < COLS and at(end, cy) in ("#", "x", "b")
            draw_oneway_span(solid_layer, d_sol, cx, end, cy, touch_left, touch_right)
            cx = end

    # 4. Decorative floor braziers (strictly verified on solid floor with open air above)
    for bx, by in BRAZIER_SPEC.get(stage_num, []):
        assert at(bx, by) == "#" and at(bx, by - 1) == ".", f"Bad brazier spot {(bx, by)} in {level}"
        draw_brazier(decor, d_dec, bx * T + T // 2, by * T)

    final_logical = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    final_logical.alpha_composite(decor)
    final_logical.alpha_composite(solid_layer)
    hd = final_logical.resize((W * 2, H * 2), Image.Resampling.NEAREST)
    hd.save(OUT / f"{level}_blocks.png", compress_level=6)

    # 5. Fragile atlas (`zenite_N_break.png`) in exact reading order of Maps.fragile
    assert len(fragile_tiles) <= 31, f"{level} has {len(fragile_tiles)} fragile tiles (> 31)"
    break_path = OUT / f"{level}_break.png"
    if fragile_tiles:
        atlas_rows = math.ceil(len(fragile_tiles) / 8)
        atlas = Image.new("RGBA", (8 * T, atlas_rows * T), (0, 0, 0, 0))
        for idx, tile in enumerate(fragile_tiles):
            atlas.paste(tile, ((idx % 8) * T, (idx // 8) * T))
        atlas_hd = atlas.resize((atlas.width * 2, atlas.height * 2), Image.Resampling.NEAREST)
        atlas_hd.save(break_path, compress_level=6)
    elif break_path.exists():
        break_path.unlink()

    print(f"{level}: bg={bg.size} blocks={hd.size} fragile={len(fragile_tiles)}", flush=True)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    nums = [int(a) for a in sys.argv[1:]] if len(sys.argv) > 1 else list(range(1, 8))
    for num in nums:
        bake_stage(num)


if __name__ == "__main__":
    main()
