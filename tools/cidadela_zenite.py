#!/usr/bin/env python3
"""Bake pixel-art layers for Cidadela do Zênite (Modo Dev).

Reads the 32x18 grid for `cidadela_zenite` directly from `game/sim/maps.gd`
so every solid stone block (`#`) and thin bronze one-way walkway (`-`) aligns
1:1 with simulation collision.

Outputs in `game/dev/maps/cidadela_zenite/`:
  cidadela_zenite_bg.webp     972x552 lossless pixel-art backdrop (WORLD + 2*MARGIN)
  cidadela_zenite_blocks.png  1920x1080 crisp 2x nearest-neighbor HD pixel art
"""
from __future__ import annotations

import math
import random
import re
from pathlib import Path
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageOps

ROOT = Path(__file__).resolve().parents[1]
SRC_BG = ROOT / "tools/sol_src/cidadela_zenite_bg.png"
OUT = ROOT / "game/dev/maps/cidadela_zenite"
MAPS_GD = ROOT / "game/sim/maps.gd"

COLS, ROWS = 32, 18
T = 30  # Logical pixel-art tile size (960x540 world, upscaled 2x NEAREST -> 1920x1080)
MARGIN = 6
W, H = COLS * T, ROWS * T
BG_SIZE = (W + 2 * MARGIN, H + 2 * MARGIN)

# Warm charcoal-obsidian palette matched directly to cidadela_zenite_bg_src.png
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


def read_grid(level_id: str) -> list[str]:
    text = MAPS_GD.read_text(encoding="utf-8")
    block = text.split(f'"{level_id}": [', 1)[1].split("]", 1)[0]
    rows = re.findall(r'"([.#=xb-]{32})"', block)
    assert len(rows) == ROWS, f"Expected {ROWS} rows for {level_id}, got {len(rows)}"
    return rows


def bake_bg() -> Image.Image:
    bg = Image.open(SRC_BG).convert("RGB")
    bg = ImageOps.fit(bg, BG_SIZE, method=Image.Resampling.LANCZOS)
    bg = bg.filter(ImageFilter.UnsharpMask(radius=1.0, percent=120, threshold=2))
    bg = ImageEnhance.Contrast(bg).enhance(1.04)
    bg.save(OUT / "cidadela_zenite_bg.webp", lossless=True, method=6)
    return bg


def px(img: Image.Image, x: int, y: int, color: tuple[int, int, int, int]) -> None:
    if 0 <= x < W and 0 <= y < H:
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
        # Wide stone slabs (18..24 px wide) staggered per course & tile
        split = ((cx * 13 + cy * 17 + idx * 11) % 16) + 7
        spans = [(0, split), (split, T)]
        for s0, s1 in spans:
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
            # Subtle weathered pixel chips / warm highlight flecks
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

        # Top landing rim (warm bronze-gold highlight for immediate visual clarity)
        d.line((x0, y0, x1, y0), fill=INK)
        d.line((x0, y0 + 1, x1, y0 + 1), fill=GOLD_TRIM if is_altar else BRONZE_HI)
        d.line((x0, y0 + 2, x1, y0 + 2), fill=BRONZE_MID if is_altar else STONE_WARM)
        d.line((x0, y0 + 3, x1, y0 + 3), fill=BRONZE_DARK)
        for gx in range(x0 + 2, x1 - 1, 5):
            px(img, gx, y0 + 1, GOLD_SPEC if is_altar else GOLD_TRIM)

    # Ornate carved solar chevron & bronze border on the central altar face
    if is_altar and cy == 14:
        mid_x = x0 + T // 2
        d.rectangle((x0 + 1, y0 + 15, x1 - 1, y1 - 2), fill=STONE_SHD)
        d.line((x0, y0 + 15, x1, y0 + 15), fill=BRONZE_DARK)
        d.line((mid_x - 8, y0 + 17, mid_x, y0 + 25), fill=BRONZE_HI)
        d.line((mid_x + 8, y0 + 17, mid_x, y0 + 25), fill=BRONZE_HI)
        d.line((mid_x - 4, y0 + 17, mid_x, y0 + 21), fill=GOLD_TRIM)
        d.line((mid_x + 4, y0 + 17, mid_x, y0 + 21), fill=GOLD_TRIM)
        px(img, mid_x, y0 + 18, GOLD_SPEC)

    # Exposed BOTTOM edge
    if not down:
        d.line((x0, y1 - 2, x1, y1 - 2), fill=BRONZE_DARK)
        d.line((x0, y1 - 1, x1, y1 - 1), fill=OBS_DARK)
        d.line((x0, y1, x1, y1), fill=INK)
        for gx in range(x0 + 3, x1 - 2, 10):
            px(img, gx, y1 - 2, BRONZE_MID)

    # Exposed LEFT / RIGHT edges
    if not left:
        d.line((x0, y0, x0, y1), fill=INK)
        d.line((x0 + 1, y0 + 1, x0 + 1, y1 - 1), fill=STONE_HI if not up else STONE_MID)
    if not right:
        d.line((x1, y0, x1, y1), fill=INK)
        d.line((x1 - 1, y0 + 1, x1 - 1, y1 - 1), fill=OBS_DARK)

    # Carved square bronze keystone block where long bronze catwalks anchor to stone galleries
    if keystone_side != 0:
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
        px(img, mx - 1, my, GOLD_TRIM)
        px(img, mx + 1, my, GOLD_TRIM)
        px(img, mx, my - 1, GOLD_TRIM)
        px(img, mx, my + 1, GOLD_TRIM)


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

    # End brackets (extra triangular iron bracket on standalone floating steps)
    for edge_x, side in [(ax, 1), (bx - 4, -1)]:
        d.rectangle((edge_x, by, edge_x + 4, by + 8), fill=INK)
        d.rectangle((edge_x + 1, by + 1, edge_x + 3, by + 7), fill=BRONZE_MID)
        px(img, edge_x + 2, by + 2, GOLD_SPEC)
        px(img, edge_x + 2, by + 5, BRONZE_HI)
        if not touch_left and not touch_right:
            # Small under-strut on floating bronze side steps
            sx = edge_x + (3 if side == 1 else 1)
            d.line((sx, by + 8, sx + side * 4, by + 12), fill=INK, width=2)
            d.line((sx, by + 8, sx + side * 3, by + 11), fill=BRONZE_MID, width=1)


def draw_hanging_chain(img: Image.Image, x: int, y_top: int, length: int) -> None:
    """Crisp bronze vertical chain hanging beneath overhanging stone galleries."""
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
    """Curved bronze chain looping beneath a stone gallery overhang."""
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
    """Stepped stone corbel bracket under gallery overhangs."""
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
    """Heroic decorative lit solar brazier resting on solid floor at (cx_px, floor_y)."""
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

    # Pedestal & wide ornate bronze bowl (seated flush at floor_y - 1)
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

    # Tall vivid pixel-art solar flame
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
    # Subtle outline & rising golden sparks
    px(img, cx_px - 4, top_y - 2, FLAME_YEL)
    px(img, cx_px + 5, top_y - 4, FLAME_ORG)
    px(img, cx_px + 1, top_y - 7, FLAME_CORE)
    px(img, cx_px - 2, top_y - 10, FLAME_YEL)


def bake_blocks(rows: list[str]) -> Image.Image:
    rng = random.Random(20261217)
    decor = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    solid_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d_dec = ImageDraw.Draw(decor)
    d_sol = ImageDraw.Draw(solid_layer)

    def at(x: int, y: int) -> str:
        return rows[y % ROWS][x % COLS]

    # 1. Under-platform pixel drop-shadow & decorative corbels/chains
    for cy in range(ROWS):
        for cx in range(COLS):
            if at(cx, cy) == "#" and at(cx, cy + 1) != "#":
                x0, y_bot = cx * T, (cy + 1) * T
                for step, alpha in enumerate((125, 80, 38)):
                    d_dec.line((x0, y_bot + step, x0 + T - 1, y_bot + step), fill=(10, 8, 16, alpha))

    draw_corbel_arch(d_dec, 0, 7 * T, +1)
    draw_corbel_arch(d_dec, W - 1, 7 * T, -1)
    draw_corbel_arch(d_dec, 0, 12 * T, +1)
    draw_corbel_arch(d_dec, W - 1, 12 * T, -1)

    for chain_x, y_row, length in [
        (7 * T + 12, 7 * T, 25),
        (24 * T + 18, 7 * T, 25),
        (8 * T + 12, 12 * T, 30),
        (23 * T + 18, 12 * T, 30),
    ]:
        draw_hanging_chain(decor, chain_x, y_row, length)

    draw_catenary_chain(decor, 18, 6 * T - 6, 7 * T + 1, 13)
    draw_catenary_chain(decor, 26 * T + 6, W - 18, 7 * T + 1, 13)
    draw_catenary_chain(decor, 18, 7 * T - 6, 12 * T + 1, 15)
    draw_catenary_chain(decor, 25 * T + 6, W - 18, 12 * T + 1, 15)

    # 2. Solid stone cells (`#`)
    for cy in range(ROWS):
        for cx in range(COLS):
            if at(cx, cy) != "#":
                continue
            is_altar = cy in (14, 15) and 11 <= cx <= 20
            keystone_side = 0
            if cy in (6, 11):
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
                keystone_side=keystone_side,
            )

    # 3. One-way bronze/wood catwalk spans (`-`)
    for cy in range(ROWS):
        cx = 0
        while cx < COLS:
            if at(cx, cy) != "-":
                cx += 1
                continue
            end = cx + 1
            while end < COLS and at(end, cy) == "-":
                end += 1
            touch_left = cx > 0 and at(cx - 1, cy) == "#"
            touch_right = end < COLS and at(end, cy) == "#"
            draw_oneway_span(solid_layer, d_sol, cx, end, cy, touch_left, touch_right)
            cx = end

    # 4. Two heroic decorative solar braziers flanking the central altar on Row 16 floor
    draw_brazier(decor, d_dec, 10 * T + T // 2, 16 * T)
    draw_brazier(decor, d_dec, 21 * T + T // 2, 16 * T)

    final_logical = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    final_logical.alpha_composite(decor)
    final_logical.alpha_composite(solid_layer)

    hd = final_logical.resize((W * 2, H * 2), Image.Resampling.NEAREST)
    hd.save(OUT / "cidadela_zenite_blocks.png", compress_level=6)
    return final_logical


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    rows = read_grid("cidadela_zenite")
    bg = bake_bg()
    blocks = bake_blocks(rows)
    print(f"Baked cidadela_zenite_bg.webp {bg.size} and cidadela_zenite_blocks.png {(blocks.width * 2, blocks.height * 2)}")


if __name__ == "__main__":
    main()
