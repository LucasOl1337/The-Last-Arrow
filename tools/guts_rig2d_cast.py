#!/usr/bin/env python3
"""Rig 2D Hierárquico em Pixel Art HD 2x (+ Capa Física + Re-Outline 1px) para Guts (rig2d).

Constrói todas as 33 animações do Cavaleiro Negro (Guts) + Forma Ultimate (Armadura Berserker)
a partir das peças modulares geradas via Sunburst em `.local/guts-lab/rig2d/raw/`,
usando esqueleto 2D articulado com cinemática direta, capa esfarrapada em cadeia física de
9 segmentos, smears dinâmicos da Dragonslayer, downscale por cobertura de área (estilo cast_px.py),
quantização OKLab unificada, remoção de costuras internas e re-outline único de 1 px (#0d0a12).

Saídas:
  - game/dev/cast/knight_guts_rig2d.png
  - game/dev/cast/guts_rig2d_atlas.gd (density = 2.0, 33 clipes)
  - /home/lho/relatorios/guts-lab-20261217/rig2d/{comparativo-mizu.png,ciclos.png,preview.gif}
"""

from __future__ import annotations

import math
from collections import deque
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
RAW_DIR = ROOT / ".local/guts-lab/rig2d/raw"
OUT_PNG = ROOT / "game/dev/cast/knight_guts_rig2d.png"
OUT_GD = ROOT / "game/dev/cast/guts_rig2d_atlas.gd"
MIZU_PNG = ROOT / "game/art/cast_px/mizu.png"
MIZU_ATLAS = ROOT / "game/art/cast_px/atlas.gd"
REPORT_DIR = Path("/home/lho/relatorios/guts-lab-20261217/rig2d")

DENSITY = 2.0
SS = 3  # Supersampling factor before box-area downscale to HD 2.0x grid
INK_HEX = "0d0a12"
INK_RGB = np.array([13, 10, 18], dtype=np.uint8)
SHEET_WIDTH = 2048

# Unified OKLab palette for Guts (23 fill shades + 1 ink = 24 total, cohesive with Mizu's 22).
# Format: (material_name, boost, is_detail, [(out_hex, [source_anchor_hexes...]), ...])
GUTS_STYLE = {
    "ink": INK_HEX,
    "materials": [
        ("armor", 1.00, False, [
            ("161522", ["0e0d16", "161522", "1c1a28"]),
            ("242336", ["222132", "29283c"]),
            ("393952", ["35354b", "40405a"]),
            ("575975", ["52546e", "60627e"]),
            ("8085a2", ["787d99", "8a8faa"]),
        ]),
        ("steel", 1.12, False, [
            ("464c60", ["404658", "4e5468"]),
            ("6f788f", ["687086", "7c849c"]),
            ("a4afc4", ["9aa6bc", "b2bcd0"]),
            ("dce6f2", ["cfdbe8", "e6eef8"]),
        ]),
        ("leather", 1.15, False, [
            ("4a271a", ["3c1e14", "542d1e"]),
            ("78432b", ["6b3a24", "864c32"]),
            ("ab6a44", ["9b5e3a", "b8744c"]),
        ]),
        ("skin", 1.48, False, [
            ("94543e", ["8b4c38", "a25f48"]),
            ("c7825c", ["bc7954", "d28c64"]),
            ("ebb286", ["dfa57a", "f2bd94"]),
        ]),
        ("bandage", 1.25, True, [
            ("9ea3ae", ["9498a2", "a8adb8"]),
            ("cfd3d8", ["c4c8ce", "d8dce0"]),
            ("f2f5f8", ["e8ecf0", "ffffff"]),
        ]),
        ("crimson", 1.75, True, [
            ("8c1424", ["760c1a", "9e182a"]),
            ("e02438", ["c81c2e", "ee2c40"]),
            ("ff6e64", ["ff524c", "ff8678"]),
        ]),
        ("spark", 1.70, True, [
            ("f29a2e", ["e0821e", "faaa3c"]),
            ("ffe484", ["ffd460", "fff0a8"]),
        ]),
    ],
}

# Frame counts (ALL strictly >= CONTRACT.md minimums; every frame is uniquely posed!)
CLIP_FRAMES: dict[str, int] = {
    "idle": 12,
    "walk": 16,
    "jump": 8,
    "fall": 8,
    "land": 6,
    "crouch": 8,
    "wall": 6,
    "dash": 8,
    "air_dash": 8,
    "melee": 10,
    "air_melee": 10,
    "death": 8,
    "aim": 4,
    "shoot": 8,
    "aim_high": 4,
    "shoot_high": 6,
    "aim_up": 4,
    "shoot_up": 6,
    "aim_low": 4,
    "shoot_low": 6,
    "aim_down": 4,
    "shoot_down": 6,
    "ult_idle": 12,
    "ult_walk": 16,
    "ult_jump": 8,
    "ult_fall": 8,
    "ult_land": 6,
    "ult_crouch": 8,
    "ult_wall": 6,
    "ult_dash": 8,
    "ult_air_dash": 8,
    "ult_melee": 10,
    "ult_air_melee": 10,
}


# ---------------------------------------------------------------------------
# Color / OKLab Palette & Pixel-Art Post-Processing (adapted from cast_px.py)
# ---------------------------------------------------------------------------

def hex_rgb(code: str) -> np.ndarray:
    return np.array([int(code[i:i + 2], 16) for i in (0, 2, 4)], dtype=np.float64)


def oklab(rgb: np.ndarray) -> np.ndarray:
    c = np.clip(rgb, 0.0, 255.0) / 255.0
    c = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    m1 = np.array([
        [0.4122214708, 0.5363325363, 0.0514459929],
        [0.2119034982, 0.6806995451, 0.1073969566],
        [0.0883024619, 0.2817188376, 0.6299787005],
    ])
    lms = np.cbrt(np.maximum(c @ m1.T, 0.0))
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
        self.colors = np.array(self.colors, dtype=np.float64)
        self.colors_u8 = np.round(self.colors).astype(np.uint8)
        self.tone = oklab(self.colors)[:, 0]
        self.material = np.array(self.material, dtype=np.int32)
        self.boost = np.array(self.boost, dtype=np.float64)
        self.detail = np.array(self.detail, dtype=bool)
        self.anchors = oklab(np.array(anchors, dtype=np.float64))
        self.owners = np.array(owners, dtype=np.int32)

    def index(self, rgb: np.ndarray) -> np.ndarray:
        lab = oklab(rgb.astype(np.float64))
        out = np.empty(len(lab), dtype=np.int32)
        for i in range(0, len(lab), 40000):
            part = lab[i:i + 40000]
            near = np.argmin(((part[:, None, :] - self.anchors[None]) ** 2).sum(-1), axis=1)
            out[i:i + 40000] = self.owners[near]
        return out


def neighbors4(mask: np.ndarray) -> np.ndarray:
    p = np.pad(mask, 1).astype(np.int32)
    return p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]


def neighbors8(mask: np.ndarray) -> np.ndarray:
    p = np.pad(mask, 1).astype(np.int32)
    h, w = mask.shape
    return sum(p[dy:dy + h, dx:dx + w] for dy in range(3) for dx in range(3)) - p[1:-1, 1:-1]


def grow4(mask: np.ndarray) -> np.ndarray:
    return mask | (neighbors4(mask) > 0)


def erode4(mask: np.ndarray) -> np.ndarray:
    return mask & (neighbors4(mask) == 4)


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
            around = [
                pick[j + dy, i + dx]
                for dy in (-1, 0, 1)
                for dx in (-1, 0, 1)
                if 0 <= j + dy < h and 0 <= i + dx < w and known[j + dy, i + dx]
            ]
            if around:
                vals, cnts = np.unique(around, return_counts=True)
                pick[j, i] = vals[np.argmax(cnts)]
                done.append((j, i))
        for j, i in done:
            known[j, i] = True
    return pick


def clean_map(pick: np.ndarray, solid: np.ndarray, detail: np.ndarray, same=None) -> np.ndarray:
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
        vals, cnts = np.unique(around, return_counts=True)
        best = vals[np.argmax(cnts)]
        if cnts.max() >= 3 and (same is None or same[best] == same[value]):
            result[j, i] = best
    return result


def despeckle_map(pick: np.ndarray, solid: np.ndarray, detail: np.ndarray) -> np.ndarray:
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


def pixelize_supersampled(
    ss_rgba: np.ndarray,
    ss: int,
    pal: Palette,
    keep_disconnected_vfx: bool = True,
) -> np.ndarray:
    """Downscale supersampled RGBA (H*ss, W*ss, 4) to HD 2.0x pixel art with unified OKLab palette
    and a single crisp 1px #0d0a12 external silhouette outline (binary alpha 0/255)."""
    sh, sw = ss_rgba.shape[:2]
    th, tw = sh // ss, sw // ss
    ss_rgba = ss_rgba[: th * ss, : tw * ss]

    # Classify supersampled pixels into shade indices; ignore near-transparent.
    alpha_f = ss_rgba[..., 3].astype(np.float64) / 255.0
    seen = ss_rgba[..., 3] > 24
    idx = np.full((sh, sw), -1, dtype=np.int32)
    if seen.any():
        idx[seen] = pal.index(ss_rgba[seen][:, :3])

    # Downscale via exact ss x ss cell area average (same principle as cast_px.py overlap).
    cell_cov = alpha_f.reshape(th, ss, tw, ss).mean(axis=(1, 3))
    solid = cell_cov >= 0.42
    # Keep thin 1px bridges (crossbow bolt, sword tip, torn cloak tips)
    p = np.pad(solid, 1)
    bridge = (
        (p[1:-1, :-2] & p[1:-1, 2:])
        | (p[:-2, 1:-1] & p[2:, 1:-1])
        | (p[:-2, :-2] & p[2:, 2:])
        | (p[:-2, 2:] & p[2:, :-2])
    )
    solid |= (cell_cov >= 0.20) & bridge
    # Remove isolated 1px specks & close pinholes
    solid &= neighbors8(solid) > 0
    solid |= neighbors4(solid) == 4

    # Vote per palette color inside each destination cell
    n_col = len(pal.colors)
    votes = np.zeros((n_col, th, tw), dtype=np.float64)
    idx_rs = idx.reshape(th, ss, tw, ss)
    af_rs = alpha_f.reshape(th, ss, tw, ss)
    for k in range(n_col):
        mk = (idx_rs == k)
        if mk.any():
            votes[k] = (af_rs * mk).mean(axis=(1, 3))

    # Dominant material per pixel (with boost for small important features: skin, crimson, spark, white)
    n_mat = int(pal.material.max()) + 1
    mats = np.zeros((n_mat, th, tw), dtype=np.float64)
    for k in range(n_col):
        mats[pal.material[k]] += votes[k]
    known = solid & (mats.sum(0) > 0.04)
    mats *= pal.boost[:, None, None]
    material = np.argmax(mats, axis=0)
    material = fill_unknown(material, solid, known)
    material = clean_map(material, solid, pal.detail)
    material = despeckle_map(material, solid, pal.detail)

    # Smooth tone within same material to eliminate salt-and-pepper noise
    tone = np.zeros((th, tw), dtype=np.float64)
    mass = np.zeros((th, tw), dtype=np.float64)
    for k in range(n_col):
        v = votes[k] * (pal.material[k] == material)
        tone += v * pal.tone[k]
        mass += v
    pt, pm = np.pad(tone, 1), np.pad(mass, 1)
    pmat, psolid = np.pad(material, 1, constant_values=-1), np.pad(solid, 1)
    blur_t = np.zeros((th, tw), dtype=np.float64)
    blur_m = np.zeros((th, tw), dtype=np.float64)
    for dy in range(3):
        for dx in range(3):
            w = (8.0, 1.0, 0.25)[abs(dy - 1) + abs(dx - 1)]
            same = (pmat[dy:dy + th, dx:dx + tw] == material) & psolid[dy:dy + th, dx:dx + tw]
            blur_t += w * same * pt[dy:dy + th, dx:dx + tw]
            blur_m += w * same * pm[dy:dy + th, dx:dx + tw]
    level = blur_t / np.maximum(blur_m, 1e-9)
    shade = np.zeros((th, tw), dtype=np.int32)
    for m in range(n_mat):
        own = np.nonzero(pal.material == m)[0]
        near = own[np.argmin(np.abs(level[..., None] - pal.tone[own]), axis=-1)]
        near = np.where(blur_m > 1e-6, near, own[len(own) // 2])
        shade = np.where(material == m, near, shade)
    shade = clean_map(shade, solid, pal.detail[pal.material], same=pal.material)

    # Single crisp 1px dark outline (#0d0a12) around the entire unified silhouette
    out = np.zeros((th, tw, 4), dtype=np.uint8)
    line = grow4(solid) & ~solid
    out[solid, :3] = pal.colors_u8[shade[solid]]
    out[solid, 3] = 255
    out[line, :3] = INK_RGB
    out[line, 3] = 255
    return out


# ---------------------------------------------------------------------------
# Modular Part Loader & Pre-Processor (Removes External Seam Outlines)
# ---------------------------------------------------------------------------

@dataclass
class Part:
    img: Image.Image  # Supersampled RGBA (ready to rotate & stamp)
    pivot: tuple[float, float]  # (px, py) in supersampled pixel coordinates
    dark_img: Image.Image | None = None  # Slightly darkened copy for back limbs


def strip_outer_dark_border(arr: np.ndarray, erode_px: int = 8) -> np.ndarray:
    """Soften/remove the thick black cutout border from generated source parts so overlapping
    joints fuse cleanly without paper-doll cut seams. Preserves internal features (eyes, scars, knives)."""
    out = arr.copy()
    opaque = out[..., 3] > 60
    # Compute outer band up to erode_px pixels from transparency
    inner = opaque.copy()
    for _ in range(erode_px):
        inner = erode4(inner)
    outer_band = opaque & ~inner
    # Dark pixels in the outer band are the AI-drawn cutout outline
    lum = (
        0.299 * out[..., 0].astype(np.float32)
        + 0.587 * out[..., 1].astype(np.float32)
        + 0.114 * out[..., 2].astype(np.float32)
    )
    # Trim the outermost 4px of pure black rim so parts don't double-border
    very_outer = opaque.copy()
    for _ in range(max(2, erode_px // 2)):
        very_outer = erode4(very_outer)
    rim_kill = (opaque & ~very_outer) & (lum < 34)
    out[rim_kill, 3] = 0

    # Replace remaining dark outline pixels inside outer_band with slightly lighter charcoal/neighbor
    # so limb overlaps blend smoothly instead of drawing black cutout stripes across joints.
    rem_dark = outer_band & (out[..., 3] > 60) & (lum < 36)
    if rem_dark.any():
        # Shift dark seam pixels slightly toward dark graphite so OKLab quantizer picks armor/leather
        # rather than bleeding pure black seams.
        out[rem_dark, 0] = np.maximum(out[rem_dark, 0], 34)
        out[rem_dark, 1] = np.maximum(out[rem_dark, 1], 32)
        out[rem_dark, 2] = np.maximum(out[rem_dark, 2], 48)
    return out


def crop_tight(arr: np.ndarray, box: tuple[int, int, int, int]) -> np.ndarray:
    x0, y0, x1, y1 = box
    sub = arr[y0:y1, x0:x1]
    ys, xs = np.nonzero(sub[..., 3] > 24)
    return sub[ys.min(): ys.max() + 1, xs.min(): xs.max() + 1].copy()


def lengthen_dragonslayer(arr: np.ndarray, extra_ratio: float = 0.36) -> np.ndarray:
    """Keep handle, guard and spear-tip proportions chunky while extending the massive iron slab blade."""
    h, w = arr.shape[:2]
    cut_a = int(w * 0.34)
    cut_b = int(w * 0.72)
    left = arr[:, :cut_a]
    mid = arr[:, cut_a:cut_b]
    right = arr[:, cut_b:]
    new_mid_w = int(round((cut_b - cut_a) * (1.0 + extra_ratio)))
    mid_img = Image.fromarray(mid).resize((new_mid_w, h), Image.Resampling.BICUBIC)
    return np.concatenate([left, np.array(mid_img), right], axis=1)


def make_berserk_arm(arm_arr: np.ndarray) -> np.ndarray:
    """Convert Guts's right arm into Berserker Armor black jagged plating with crimson seams."""
    out = arm_arr.copy()
    r = out[..., 0].astype(np.float32)
    g = out[..., 1].astype(np.float32)
    b = out[..., 2].astype(np.float32)
    a = out[..., 3] > 40
    # Skin pixels (warm reddish/orange) -> dark obsidian iron plating
    skin_like = a & (r > g + 16) & (g > b + 6)
    out[skin_like, 0] = np.clip(r[skin_like] * 0.24, 24, 65).astype(np.uint8)
    out[skin_like, 1] = np.clip(g[skin_like] * 0.28, 24, 65).astype(np.uint8)
    out[skin_like, 2] = np.clip(b[skin_like] * 0.48 + 20, 36, 92).astype(np.uint8)
    # Bandage pixels (bright warm neutral) -> dark steel with crimson rune accent in creases
    band_like = a & (~skin_like) & (r > 140) & (g > 130) & (b > 110)
    out[band_like, 0] = np.clip(r[band_like] * 0.28, 30, 74).astype(np.uint8)
    out[band_like, 1] = np.clip(g[band_like] * 0.28, 30, 74).astype(np.uint8)
    out[band_like, 2] = np.clip(b[band_like] * 0.38, 44, 102).astype(np.uint8)
    # Add thin crimson fissure stripe across forearm armor
    h, w = out.shape[:2]
    for x in range(int(w * 0.45), int(w * 0.78)):
        y = int(h * 0.70 + 8 * math.sin(x * 0.08))
        for dy in range(-5, 6):
            yy = y + dy
            if 0 <= yy < h and out[yy, x, 3] > 100:
                if abs(dy) <= 3:
                    out[yy, x, :3] = (224, 36, 56)
    return out


def make_berserk_limb(limb_arr: np.ndarray, stripe_y_frac: float = 0.45) -> np.ndarray:
    """Darken leg/boot armor slightly and add subtle glowing crimson berserker seam."""
    out = limb_arr.copy()
    a = out[..., 3] > 60
    out[a, 0] = np.clip(out[a, 0].astype(np.float32) * 0.84, 18, 255).astype(np.uint8)
    out[a, 1] = np.clip(out[a, 1].astype(np.float32) * 0.82, 18, 255).astype(np.uint8)
    out[a, 2] = np.clip(out[a, 2].astype(np.float32) * 0.90, 26, 255).astype(np.uint8)
    h, w = out.shape[:2]
    y0 = int(h * stripe_y_frac)
    for dx in range(int(w * 0.25), int(w * 0.78)):
        yy = y0 + int((dx - w * 0.5) * 0.22)
        for dy in range(-4, 5):
            y = yy + dy
            if 0 <= y < h and out[y, dx, 3] > 140:
                out[y, dx, :3] = (224, 36, 56)
    return out


def make_dark_variant(img: Image.Image, factor: float = 0.74) -> Image.Image:
    arr = np.array(img).copy()
    a = arr[..., 3] > 0
    # Preserve bright crimson eye/fissure glow, darken armor/leather/skin for depth separation
    is_red = (arr[..., 0] > 170) & (arr[..., 1] < 80)
    mask = a & ~is_red
    arr[mask, 0] = np.clip(arr[mask, 0].astype(np.float32) * factor, 18, 255).astype(np.uint8)
    arr[mask, 1] = np.clip(arr[mask, 1].astype(np.float32) * factor, 18, 255).astype(np.uint8)
    arr[mask, 2] = np.clip(arr[mask, 2].astype(np.float32) * (factor + 0.05), 24, 255).astype(np.uint8)
    return Image.fromarray(arr)


def build_parts() -> dict[str, Part]:
    u = np.array(Image.open(RAW_DIR / "parts_upper.png").convert("RGBA"))
    l = np.array(Image.open(RAW_DIR / "parts_lower.png").convert("RGBA"))

    raw = {
        "head_normal": crop_tight(u, (130, 88, 535, 515)),
        "head_berserk": crop_tight(u, (688, 80, 1146, 542)),
        "torso_normal": crop_tight(u, (64, 598, 578, 1210)),
        "arm_crossbow": crop_tight(u, (614, 738, 1194, 1058)),
        "dragonslayer": lengthen_dragonslayer(crop_tight(l, (24, 198, 734, 422)), extra_ratio=0.34),
        "arm_right": crop_tight(l, (778, 126, 1202, 434)),
        "thigh": crop_tight(l, (68, 742, 282, 1094)),
        "shin_boot": crop_tight(l, (366, 742, 594, 1142)),
        "torso_berserk": crop_tight(l, (722, 630, 1186, 1146)),
    }
    raw["arm_right_berserk"] = make_berserk_arm(raw["arm_right"])
    raw["thigh_berserk"] = make_berserk_limb(raw["thigh"], 0.42)
    raw["shin_boot_berserk"] = make_berserk_limb(raw["shin_boot"], 0.34)
    raw["arm_crossbow_berserk"] = make_berserk_limb(raw["arm_crossbow"], 0.68)

    # Target heights in final HD 2.0x pixels (tuned to exact Mizu 111px chunky 3.5-head ratio -> Guts ~113-115px!)
    # Format: (target_h_px, (pivot_x_frac, pivot_y_frac), erode_px, width_mult)
    specs: dict[str, tuple[float, tuple[float, float], int, float]] = {
        "head_normal": (36.5, (0.44, 0.88), 6, 1.00),
        "head_berserk": (40.0, (0.44, 0.86), 6, 1.00),
        "torso_normal": (48.0, (0.49, 0.78), 8, 1.04),
        "torso_berserk": (49.0, (0.49, 0.78), 8, 1.04),
        "arm_crossbow": (22.0, (0.14, 0.66), 5, 1.00),
        "arm_crossbow_berserk": (22.0, (0.14, 0.66), 5, 1.00),
        "arm_right": (26.5, (0.21, 0.28), 6, 1.00),
        "arm_right_berserk": (26.5, (0.21, 0.28), 6, 1.00),
        "dragonslayer": (24.0, (0.12, 0.50), 5, 1.00),  # ~102 px long x 24 px wide chunky colossal blade!
        "thigh": (23.0, (0.50, 0.16), 8, 1.12),
        "thigh_berserk": (23.0, (0.50, 0.16), 8, 1.12),
        "shin_boot": (28.5, (0.46, 0.14), 6, 1.10),
        "shin_boot_berserk": (28.5, (0.46, 0.14), 6, 1.10),
    }

    parts: dict[str, Part] = {}
    for name, (target_h, (pxf, pyf), er, wmul) in specs.items():
        cleaned = strip_outer_dark_border(raw[name], erode_px=er)
        h0, w0 = cleaned.shape[:2]
        ss_h = max(8, int(round(target_h * SS)))
        ss_w = max(8, int(round(ss_h * (w0 / h0) * wmul)))
        im = Image.fromarray(cleaned).resize((ss_w, ss_h), Image.Resampling.BICUBIC)
        dark = make_dark_variant(im, 0.73)
        parts[name] = Part(img=im, pivot=(ss_w * pxf, ss_h * pyf), dark_img=dark)
    return parts


# ---------------------------------------------------------------------------
# 2D Hierarchical Skeleton & Physics Cape Engine
# ---------------------------------------------------------------------------

def rot_vec(x: float, y: float, deg: float) -> tuple[float, float]:
    """Rotate vector (x, y) by deg clockwise in screen coordinates (+y down)."""
    r = math.radians(deg)
    c, s = math.cos(r), math.sin(r)
    return (x * c - y * s, x * s + y * c)


def stamp_part(
    canvas: Image.Image,
    part: Part,
    wx: float,
    wy: float,
    angle_deg: float,
    origin: tuple[float, float],
    dark: bool = False,
    flip_x: bool = False,
    scale_x: float = 1.0,
    scale_y: float = 1.0,
) -> None:
    """Stamp a supersampled part onto canvas with its pivot at world (wx, wy) rotated by angle_deg."""
    src = part.dark_img if (dark and part.dark_img is not None) else part.img
    px, py = part.pivot
    if flip_x:
        src = src.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        px = src.width - px
    if abs(scale_x - 1.0) > 1e-3 or abs(scale_y - 1.0) > 1e-3:
        nw = max(4, int(round(src.width * scale_x)))
        nh = max(4, int(round(src.height * scale_y)))
        src = src.resize((nw, nh), Image.Resampling.BICUBIC)
        px *= scale_x
        py *= scale_y

    # PIL rotate is counter-clockwise; screen clockwise = -angle_deg.
    # Pad image symmetrically around pivot so rotation center IS the pivot!
    w, h = src.size
    rad = int(math.ceil(math.hypot(max(px, w - px), max(py, h - py)))) + 2
    box_sz = rad * 2
    buf = Image.new("RGBA", (box_sz, box_sz), (0, 0, 0, 0))
    buf.paste(src, (int(round(rad - px)), int(round(rad - py))))
    if abs(angle_deg) > 0.05:
        buf = buf.rotate(-angle_deg, resample=Image.Resampling.BICUBIC, expand=False)
    cx = int(round((origin[0] + wx) * SS - rad))
    cy = int(round((origin[1] + wy) * SS - rad))
    canvas.alpha_composite(buf, (cx, cy))


def draw_physics_cape(
    canvas: Image.Image,
    anchor: tuple[float, float],
    origin: tuple[float, float],
    phase: float,
    wind_x: float,
    wind_y: float,
    flutter_amp: float,
    length: float,
    width_top: float,
    width_bot: float,
    berserk: bool = False,
    curl: float = 0.0,
    gravity: float = 0.0,
) -> None:
    """Simulate a 9-segment tattered cloak chain with catenary drape, travelling wind waves,
    inertia, layered pixel-art shading folds and asymmetric torn tatters."""
    n_seg = 9
    seg_len = length / (n_seg - 1)
    pts: list[tuple[float, float]] = [anchor]

    for i in range(1, n_seg):
        t = i / (n_seg - 1)
        # Progressive gravity drape bends idle/hanging cape smoothly downward (organic cloth curve!)
        wx = wind_x * (1.0 - 0.35 * gravity * t)
        wy = wind_y + gravity * 1.15 * (t ** 1.1)
        base_angle = math.atan2(wy, wx)
        # Travelling wave + second harmonic for authentic cloth billow
        wave1 = math.sin(phase * math.tau - i * 0.82) * flutter_amp * (0.25 + 0.95 * t)
        wave2 = math.sin(phase * math.tau * 2.0 - i * 1.45) * (flutter_amp * 0.36) * (t ** 1.25)
        ang = base_angle + math.radians(wave1 + wave2 + curl * t * t)
        px, py = pts[-1]
        pts.append((px + math.cos(ang) * seg_len, py + math.sin(ang) * seg_len))

    # Build top & bottom ribbon edges perpendicular to chain tangent
    top_edge: list[tuple[float, float]] = []
    bot_edge: list[tuple[float, float]] = []
    for i, (px, py) in enumerate(pts):
        t = i / (n_seg - 1)
        if i == 0:
            tx, ty = pts[1][0] - pts[0][0], pts[1][1] - pts[0][1]
        elif i == n_seg - 1:
            tx, ty = pts[-1][0] - pts[-2][0], pts[-1][1] - pts[-2][1]
        else:
            tx, ty = pts[i + 1][0] - pts[i - 1][0], pts[i + 1][1] - pts[i - 1][1]
        ln = max(1e-5, math.hypot(tx, ty))
        tx, ty = tx / ln, ty / ln
        nx, ny = -ty, tx
        if ny > 0:
            nx, ny = -nx, -ny
        # Organic flaring skirt silhouette
        flare = t ** 0.85
        half_w = 0.5 * (width_top * (1.0 - flare) + width_bot * flare)
        rip = math.sin(phase * math.tau - i * 1.05) * 1.8 * t
        top_edge.append((px + nx * (half_w * 0.45 + rip), py + ny * (half_w * 0.45 + rip)))
        bot_edge.append((px - nx * (half_w * 1.15 - rip * 0.5), py - ny * (half_w * 1.15 - rip * 0.5)))

    # Asymmetric organic torn tatters along the trailing hem (varied lengths, never regular sawtooth!)
    tatter_pts: list[tuple[float, float]] = []
    ex0, ey0 = top_edge[-1]
    ex1, ey1 = bot_edge[-1]
    tx, ty = pts[-1][0] - pts[-2][0], pts[-1][1] - pts[-2][1]
    ln = max(1e-5, math.hypot(tx, ty))
    tx, ty = tx / ln, ty / ln
    tatter_profile = [
        (0.00, 1.5),
        (0.11, 7.5),
        (0.24, -4.0),
        (0.41, 10.5),
        (0.56, -2.5),
        (0.73, 6.0),
        (0.86, -3.5),
        (1.00, 3.0),
    ]
    for k, (u, base_ext) in enumerate(tatter_profile):
        bx = ex0 * (1 - u) + ex1 * u
        by = ey0 * (1 - u) + ey1 * u
        wob = math.sin(phase * math.tau + k * 1.9) * (2.6 if base_ext > 0 else 0.8)
        bx += tx * (base_ext + wob)
        by += ty * (base_ext + wob)
        tatter_pts.append((bx, by))

    def to_ss(p: tuple[float, float]) -> tuple[float, float]:
        return ((origin[0] + p[0]) * SS, (origin[1] + p[1]) * SS)

    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)

    # Full cape base (deep charcoal shadow)
    poly_full = [to_ss(p) for p in top_edge] + [to_ss(p) for p in tatter_pts] + [to_ss(p) for p in reversed(bot_edge)]
    base_col = (24, 22, 34, 255) if not berserk else (20, 18, 28, 255)
    draw.polygon(poly_full, fill=base_col)

    # Mid-fold lit ridge along upper-middle half
    mid_bot = [
        (top_edge[i][0] * 0.44 + bot_edge[i][0] * 0.56, top_edge[i][1] * 0.44 + bot_edge[i][1] * 0.56)
        for i in range(n_seg)
    ]
    mid_top = [
        (top_edge[i][0] * 0.90 + bot_edge[i][0] * 0.10, top_edge[i][1] * 0.90 + bot_edge[i][1] * 0.10)
        for i in range(n_seg)
    ]
    poly_mid = [to_ss(p) for p in mid_top] + [to_ss(p) for p in reversed(mid_bot)]
    mid_col = (44, 43, 62, 255) if not berserk else (38, 36, 54, 255)
    draw.polygon(poly_mid, fill=mid_col)

    # Secondary wave fold ribbon for crisp pixel-art shading bands
    fold_a = [
        (top_edge[i][0] * 0.95 + bot_edge[i][0] * 0.05, top_edge[i][1] * 0.95 + bot_edge[i][1] * 0.05)
        for i in range(n_seg)
    ]
    fold_b = [
        (top_edge[i][0] * 0.74 + bot_edge[i][0] * 0.26, top_edge[i][1] * 0.74 + bot_edge[i][1] * 0.26)
        for i in range(n_seg)
    ]
    poly_hi = [to_ss(p) for p in fold_a] + [to_ss(p) for p in reversed(fold_b)]
    hi_col = (64, 66, 90, 255) if not berserk else (58, 56, 80, 255)
    draw.polygon(poly_hi, fill=hi_col)

    # In Berserker form, dark crimson-ember veins & glowing tip sparks (organic, never plastic!)
    if berserk:
        # Subtle dark-crimson inner aura streak along central fold
        vein = [
            to_ss((top_edge[i][0] * 0.65 + bot_edge[i][0] * 0.35, top_edge[i][1] * 0.65 + bot_edge[i][1] * 0.35))
            for i in range(2, n_seg)
        ]
        draw.line(vein, fill=(140, 20, 36, 255), width=max(2, int(2.4 * SS)))
        # Glowing crimson embers on the protruding torn tips only
        for k in (1, 3, 5):
            tp = tatter_pts[k]
            p_tip = to_ss(tp)
            p_in = to_ss((tp[0] - tx * 5.0, tp[1] - ty * 5.0))
            draw.line([p_in, p_tip], fill=(224, 36, 56, 255), width=max(2, int(2.2 * SS)))

    canvas.alpha_composite(layer)


def draw_melee_smear(
    canvas: Image.Image,
    center: tuple[float, float],
    origin: tuple[float, float],
    radius_outer: float,
    radius_inner: float,
    start_deg: float,
    end_deg: float,
    berserk: bool,
    intensity: float = 1.0,
) -> None:
    """Draw a bold layered pixel-art crescent sword smear with speed-cut streaks (inspired by Mizu's arc)."""
    if intensity <= 0.05:
        return
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    steps = 26
    cx, cy = center
    outer_pts = []
    inner_pts = []
    mid_pts = []
    core_pts = []
    for i in range(steps + 1):
        u = i / steps
        ang = math.radians(start_deg + (end_deg - start_deg) * u)
        # Sharp tapered tail at u=0, full heavy sweep near leading blade edge
        thick = (math.sin(u * math.pi * 0.86) ** 0.95) * (0.35 + 0.65 * u)
        ro = radius_outer * (0.85 + 0.15 * u)
        span = (radius_outer - radius_inner) * thick * intensity
        ri = ro - span
        rm = ro - span * 0.58
        rc = ro - span * 0.24
        outer_pts.append(((origin[0] + cx + math.cos(ang) * ro) * SS, (origin[1] + cy + math.sin(ang) * ro) * SS))
        inner_pts.append(((origin[0] + cx + math.cos(ang) * ri) * SS, (origin[1] + cy + math.sin(ang) * ri) * SS))
        mid_pts.append(((origin[0] + cx + math.cos(ang) * rm) * SS, (origin[1] + cy + math.sin(ang) * rm) * SS))
        core_pts.append(((origin[0] + cx + math.cos(ang) * rc) * SS, (origin[1] + cy + math.sin(ang) * rc) * SS))

    poly_outer = outer_pts + list(reversed(inner_pts))
    poly_mid = outer_pts + list(reversed(mid_pts))
    poly_core = outer_pts + list(reversed(core_pts))
    if berserk:
        draw.polygon(poly_outer, fill=(140, 20, 36, 255))
        draw.polygon(poly_mid, fill=(224, 36, 56, 255))
        draw.polygon(poly_core, fill=(255, 110, 100, 255))
        draw.line(outer_pts[steps // 3:], fill=(242, 245, 248, 255), width=max(2, int(2.2 * SS)))
    else:
        draw.polygon(poly_outer, fill=(72, 78, 98, 255))
        draw.polygon(poly_mid, fill=(164, 175, 196, 255))
        draw.polygon(poly_core, fill=(220, 230, 242, 255))
        draw.line(outer_pts[steps // 3:], fill=(244, 248, 252, 255), width=max(2, int(2.0 * SS)))
    canvas.alpha_composite(layer)


def draw_crossbow_flash(
    canvas: Image.Image,
    muzzle: tuple[float, float],
    aim_deg: float,
    origin: tuple[float, float],
    flash_strength: float,
    bolt_offset: float,
) -> None:
    """Draw pixel-art muzzle spark and firing bolt from Guts's wrist mini-crossbow."""
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    dx, dy = rot_vec(1.0, 0.0, aim_deg)
    nx, ny = -dy, dx

    def to_ss(x: float, y: float) -> tuple[float, float]:
        return ((origin[0] + x) * SS, (origin[1] + y) * SS)

    if flash_strength > 0.1:
        mx, my = muzzle
        r1 = 11.0 * flash_strength
        r2 = 5.5 * flash_strength
        star = [
            to_ss(mx + dx * r1 * 1.45, my + dy * r1 * 1.45),
            to_ss(mx + dx * r2 * 0.5 + nx * r2 * 0.9, my + dy * r2 * 0.5 + ny * r2 * 0.9),
            to_ss(mx + nx * r1 * 0.95, my + ny * r1 * 0.95),
            to_ss(mx - dx * r2 * 0.6 + nx * r2 * 0.35, my - dy * r2 * 0.6 + ny * r2 * 0.35),
            to_ss(mx - dx * r2 * 0.7 - nx * r2 * 0.35, my - dy * r2 * 0.7 - ny * r2 * 0.35),
            to_ss(mx - nx * r1 * 0.95, my - ny * r1 * 0.95),
            to_ss(mx + dx * r2 * 0.5 - nx * r2 * 0.9, my + dy * r2 * 0.5 - ny * r2 * 0.9),
        ]
        draw.polygon(star, fill=(242, 154, 46, 255))
        core = [
            to_ss(mx + dx * r1 * 0.95, my + dy * r1 * 0.95),
            to_ss(mx + nx * r2 * 0.75, my + ny * r2 * 0.75),
            to_ss(mx - dx * r2 * 0.35, my - dy * r2 * 0.35),
            to_ss(mx - nx * r2 * 0.75, my - ny * r2 * 0.75),
        ]
        draw.polygon(core, fill=(255, 228, 132, 255))

    if bolt_offset > 0.0:
        bx = muzzle[0] + dx * bolt_offset
        by = muzzle[1] + dy * bolt_offset
        p0 = to_ss(bx - dx * 9.0, by - dy * 9.0)
        p1 = to_ss(bx + dx * 6.0, by + dy * 6.0)
        draw.line([p0, p1], fill=(220, 230, 242, 255), width=max(2, int(2.6 * SS)))
        # Arrowhead tip
        tip = [
            to_ss(bx + dx * 10.5, by + dy * 10.5),
            to_ss(bx + dx * 4.5 + nx * 3.0, by + dy * 4.5 + ny * 3.0),
            to_ss(bx + dx * 4.5 - nx * 3.0, by + dy * 4.5 - ny * 3.0),
        ]
        draw.polygon(tip, fill=(244, 248, 252, 255))

    canvas.alpha_composite(layer)


def draw_berserk_eye_trail(
    canvas: Image.Image,
    head_pos: tuple[float, float],
    head_rot: float,
    origin: tuple[float, float],
    phase: float,
    trail_vx: float,
    trail_vy: float,
) -> None:
    """Signature Berserker Armor glowing crimson eye trail flickering behind the wolf visor."""
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    # Eye position relative to head neck pivot
    ex, ey = rot_vec(7.5, -18.5, head_rot)
    x0, y0 = head_pos[0] + ex, head_pos[1] + ey
    pts = []
    for k in range(5):
        t = k / 4.0
        wob = math.sin(phase * math.tau * 2.0 + k * 1.4) * 2.6 * t
        px = x0 + trail_vx * t
        py = y0 + trail_vy * t + wob
        pts.append(((origin[0] + px) * SS, (origin[1] + py) * SS))
    for k in range(len(pts) - 1):
        w = max(2, int((3.2 - k * 0.65) * SS))
        col = (255, 110, 100, 255) if k == 0 else (224, 36, 56, 255)
        draw.line([pts[k], pts[k + 1]], fill=col, width=w)
    canvas.alpha_composite(layer)


# ---------------------------------------------------------------------------
# Pose Specification & Forward-Kinematics Renderer
# ---------------------------------------------------------------------------

@dataclass
class Pose:
    # Pelvis position in HD 2.0x pixels (y=0 is floor line, y<0 is up)
    pelvis_x: float = 0.0
    pelvis_y: float = -46.0
    torso_rot: float = 0.0
    head_rot: float = 0.0
    # Legs (degrees clockwise from straight down; positive = backward, negative = forward!)
    # Wait: let's make convention intuitive: +deg swings leg FORWARD (right), -deg swings leg BACKWARD (left)!
    # We'll convert in render_pose: screen_rot = -swing_deg (since rotating a downward vector clockwise goes LEFT).
    front_thigh: float = 8.0
    front_knee: float = -10.0  # relative bend backward (negative bends calf back)
    back_thigh: float = -14.0
    back_knee: float = -8.0
    # Arms (degrees clockwise from pointing RIGHT: 0=right, -90=up, +90=down, 180=left)
    arm_r_rot: float = 18.0
    arm_r_off: tuple[float, float] = (0.0, 0.0)
    arm_l_rot: float = 14.0
    arm_l_off: tuple[float, float] = (0.0, 0.0)
    # Dragonslayer placement:
    # mode = "hand" (held in right hand at hand_rot), "shoulder" (rested on shoulder held by right hand),
    #        "back" (slung diagonally across back), "low_hand" (held low/ready)
    sword_mode: str = "shoulder"
    sword_rot: float = -146.0
    sword_off: tuple[float, float] = (0.0, 0.0)
    sword_in_front: bool = False
    crossbow_in_front: bool = False
    # Cape physics parameters
    cape_phase: float = 0.0
    cape_wind_x: float = -1.0
    cape_wind_y: float = 0.72
    cape_flutter: float = 9.0
    cape_len: float = 58.0
    cape_w_top: float = 18.0
    cape_w_bot: float = 38.0
    cape_curl: float = 10.0
    cape_gravity: float = 0.0
    # Effects
    smear: tuple[float, float, float, float, float] | None = None  # (r_out, r_in, start_deg, end_deg, intensity)
    flash: float = 0.0
    bolt_offset: float = 0.0
    # Grounded flag (auto-snaps lowest boot sole exactly to y=0!)
    grounded: bool = True
    # Whole-body rotation (for death/fall collapse)
    body_rot: float = 0.0
    # Berserker eye trail velocity
    eye_trail: tuple[float, float] = (-14.0, -3.0)


def compute_sole_y(pose: Pose) -> float:
    """Compute the lowest boot sole y in world coords for exact floor grounding."""
    thigh_len = 18.0
    shin_len = 24.5
    best_y = -999.0
    for hip_dx, hip_dy, th_sw, kn_sw in (
        (-5.5, 1.0, pose.front_thigh, pose.front_knee),
        (5.5, 0.0, pose.back_thigh, pose.back_knee),
    ):
        hx = pose.pelvis_x + hip_dx
        hy = pose.pelvis_y + hip_dy
        # Downward vector (0, len) rotated by -th_sw deg (positive swing = forward/+x)
        kx, ky = rot_vec(0.0, thigh_len, -th_sw)
        kx += hx
        ky += hy
        sx, sy = rot_vec(0.0, shin_len, -(th_sw + kn_sw))
        sole_y = ky + sy
        if sole_y > best_y:
            best_y = sole_y
    return best_y


def render_pose(
    pose: Pose,
    parts: dict[str, Part],
    pal: Palette,
    berserk: bool = False,
) -> tuple[np.ndarray, list[int]]:
    """Render one Pose into cropped pixel-art RGBA (HD 2.0x) and [sole_pivot_x, sole_pivot_y]."""
    # Working grid size in HD 2.0x pixels (plenty of room for colossal Dragonslayer & smears!)
    W, H = 260, 220
    origin = (128.0, 178.0)  # floor line is y=178 in grid coords
    canvas = Image.new("RGBA", (W * SS, H * SS), (0, 0, 0, 0))

    # Auto-ground soles for grounded poses so feet NEVER float or jitter vertically!
    pelvis_y = pose.pelvis_y
    if pose.grounded and abs(pose.body_rot) < 5.0:
        cur_sole = compute_sole_y(pose)
        pelvis_y -= cur_sole  # shifts entire skeleton so lowest sole sits precisely at y = 0!

    px, py = pose.pelvis_x, pelvis_y

    def body_xform(lx: float, ly: float) -> tuple[float, float]:
        if abs(pose.body_rot) < 0.05:
            return (px + lx, py + ly)
        rx, ry = rot_vec(lx, ly, pose.body_rot)
        return (px + rx, py + ry)

    br = pose.body_rot
    tr = pose.torso_rot + br

    # Compute key joint world coordinates
    # Neck top relative to pelvis along torso
    nx_rel, ny_rel = rot_vec(1.0, -33.5, pose.torso_rot)
    neck_x, neck_y = body_xform(nx_rel, ny_rel)

    # Cape anchor behind shoulders
    cx_rel, cy_rel = rot_vec(-8.5, -29.5, pose.torso_rot)
    cape_x, cape_y = body_xform(cx_rel, cy_rel)

    # Shoulders
    srx_rel, sry_rel = rot_vec(-10.5, -26.5, pose.torso_rot)
    sh_r_x, sh_r_y = body_xform(srx_rel, sry_rel)
    sh_r_x += pose.arm_r_off[0]
    sh_r_y += pose.arm_r_off[1]

    slx_rel, sly_rel = rot_vec(8.5, -25.0, pose.torso_rot)
    sh_l_x, sh_l_y = body_xform(slx_rel, sly_rel)
    sh_l_x += pose.arm_l_off[0]
    sh_l_y += pose.arm_l_off[1]

    # Hips & knees
    thigh_len = 18.0
    fhx, fhy = body_xform(-5.5, 1.5)
    fkdx, fkdy = rot_vec(0.0, thigh_len, -(pose.front_thigh - br))
    fkx, fky = fhx + fkdx, fhy + fkdy

    bhx, bhy = body_xform(5.5, 0.5)
    bkdx, bkdy = rot_vec(0.0, thigh_len, -(pose.back_thigh - br))
    bkx, bky = bhx + bkdx, bhy + bkdy

    # Right hand world position (for Dragonslayer attachment)
    hand_dx, hand_dy = rot_vec(24.0, 6.0, pose.arm_r_rot + br)
    hand_r_x, hand_r_y = sh_r_x + hand_dx, sh_r_y + hand_dy

    # Sword anchor & rotation
    if pose.sword_mode == "back":
        sbx, sby = rot_vec(-4.0, -24.0, pose.torso_rot)
        sw_x, sw_y = body_xform(sbx + pose.sword_off[0], sby + pose.sword_off[1])
        sw_rot = pose.sword_rot + tr
    elif pose.sword_mode == "shoulder":
        sw_x = hand_r_x + pose.sword_off[0]
        sw_y = hand_r_y + pose.sword_off[1]
        sw_rot = pose.sword_rot + br
    else:  # "hand" / "low_hand"
        sw_x = hand_r_x + pose.sword_off[0]
        sw_y = hand_r_y + pose.sword_off[1]
        sw_rot = pose.sword_rot + br

    # Select normal vs Berserker parts
    p_head = parts["head_berserk" if berserk else "head_normal"]
    p_torso = parts["torso_berserk" if berserk else "torso_normal"]
    p_arm_r = parts["arm_right_berserk" if berserk else "arm_right"]
    p_arm_l = parts["arm_crossbow_berserk" if berserk else "arm_crossbow"]
    p_thigh = parts["thigh_berserk" if berserk else "thigh"]
    p_shin = parts["shin_boot_berserk" if berserk else "shin_boot"]
    p_sword = parts["dragonslayer"]

    # 1. Physics tattered cloak (behind everything)
    draw_physics_cape(
        canvas,
        anchor=(cape_x, cape_y),
        origin=origin,
        phase=pose.cape_phase,
        wind_x=pose.cape_wind_x,
        wind_y=pose.cape_wind_y,
        flutter_amp=pose.cape_flutter,
        length=pose.cape_len,
        width_top=pose.cape_w_top,
        width_bot=pose.cape_w_bot,
        berserk=berserk,
        curl=pose.cape_curl,
        gravity=pose.cape_gravity,
    )

    # 2. Dragonslayer (behind body when slung on back or rested on shoulder)
    if not pose.sword_in_front:
        stamp_part(canvas, p_sword, sw_x, sw_y, sw_rot, origin)

    # 3. Back leg (slightly darkened for depth clarity)
    stamp_part(canvas, p_thigh, bhx, bhy, -(pose.back_thigh - br), origin, dark=True)
    stamp_part(canvas, p_shin, bkx, bky, -(pose.back_thigh + pose.back_knee - br), origin, dark=True)

    # 4. Left prosthetic arm + mini-crossbow (behind torso unless aiming/shooting!)
    if not pose.crossbow_in_front:
        stamp_part(canvas, p_arm_l, sh_l_x, sh_l_y, pose.arm_l_rot + br, origin, dark=False)

    # 5. Front leg (drawn before torso waist skirt so skirt plates overlap hips naturally!)
    stamp_part(canvas, p_thigh, fhx, fhy, -(pose.front_thigh - br), origin, dark=False)
    stamp_part(canvas, p_shin, fkx, fky, -(pose.front_thigh + pose.front_knee - br), origin, dark=False)

    # 6. Torso (chunky armor + scarf collar + belt/skirt)
    stamp_part(canvas, p_torso, px, py, tr, origin, dark=False)

    # 7. Head (Guts or Berserker Wolf Helm)
    stamp_part(canvas, p_head, neck_x, neck_y, pose.head_rot + tr * 0.45, origin, dark=False)

    # 7b. Berserker crimson eye trail
    if berserk:
        draw_berserk_eye_trail(
            canvas,
            head_pos=(neck_x, neck_y),
            head_rot=pose.head_rot + tr * 0.45,
            origin=origin,
            phase=pose.cape_phase,
            trail_vx=pose.eye_trail[0],
            trail_vy=pose.eye_trail[1],
        )

    # 8. Front right arm + Dragonslayer if swinging in front
    if pose.sword_in_front:
        stamp_part(canvas, p_sword, sw_x, sw_y, sw_rot, origin)
    stamp_part(canvas, p_arm_r, sh_r_x, sh_r_y, pose.arm_r_rot + br, origin, dark=False)

    # 9. Mini-crossbow on top when aiming/shooting!
    if pose.crossbow_in_front:
        stamp_part(canvas, p_arm_l, sh_l_x, sh_l_y, pose.arm_l_rot + br, origin, dark=False)

    # 10. Dynamic pixel-art combat VFX (sword smear, crossbow muzzle flash + bolt)
    if pose.smear is not None:
        r_out, r_in, s_deg, e_deg, inten = pose.smear
        draw_melee_smear(
            canvas,
            center=(px + 8.0, py - 22.0),
            origin=origin,
            radius_outer=r_out,
            radius_inner=r_in,
            start_deg=s_deg,
            end_deg=e_deg,
            berserk=berserk,
            intensity=inten,
        )

    if pose.flash > 0.05 or pose.bolt_offset > 0.0:
        aim_d = pose.arm_l_rot + br
        mdx, mdy = rot_vec(38.0, -4.5, aim_d)
        draw_crossbow_flash(
            canvas,
            muzzle=(sh_l_x + mdx, sh_l_y + mdy),
            aim_deg=aim_d,
            origin=origin,
            flash_strength=pose.flash,
            bolt_offset=pose.bolt_offset,
        )

    # Convert supersampled canvas -> unified OKLab HD 2.0x pixel art + single 1px #0d0a12 outline!
    px_rgba = pixelize_supersampled(np.array(canvas), SS, pal)

    # Trim tightly and compute exact [sole_pivot_x, sole_pivot_y]
    ys, xs = np.nonzero(px_rgba[..., 3] > 0)
    x0, x1 = int(xs.min()), int(xs.max()) + 1
    y0, y1 = int(ys.min()), int(ys.max()) + 1
    cropped = px_rgba[y0:y1, x0:x1].copy()

    pivot_x = int(round(origin[0] + pose.pelvis_x)) - x0
    if pose.grounded and abs(pose.body_rot) < 5.0:
        # Clamp pivot_y to actual bottom of soles (origin[1] + 1 for the 1px sole outline),
        # never exceeding cropped height - 1.
        floor_y = int(round(origin[1])) + 1
        # Check lowest boot pixels near center x to align exact sole contact
        foot_band = cropped[:, max(0, pivot_x - 24): min(cropped.shape[1], pivot_x + 26), 3] > 0
        if foot_band.any():
            foot_bottom = int(np.nonzero(foot_band.any(axis=1))[0].max())
            pivot_y = foot_bottom
        else:
            pivot_y = min(cropped.shape[0] - 1, max(0, floor_y - y0))
    else:
        floor_y = int(round(origin[1])) + 1
        pivot_y = min(cropped.shape[0] - 1, max(0, floor_y - y0))

    pivot_x = max(0, min(cropped.shape[1] - 1, pivot_x))
    return cropped, [pivot_x, pivot_y]


# ---------------------------------------------------------------------------
# All 33 Action Curves (High Frame Counts, Smooth & Expressive)
# ---------------------------------------------------------------------------

def ease_out(t: float) -> float:
    return 1.0 - (1.0 - t) ** 2.4


def ease_in_out(t: float) -> float:
    return 0.5 - 0.5 * math.cos(t * math.pi)


def make_clip_poses(clip: str, n: int) -> list[Pose]:
    berserk = clip.startswith("ult_")
    base = clip[4:] if berserk else clip
    poses: list[Pose] = []

    for i in range(n):
        u = i / max(1, n - 1)  # 0..1 inclusive for one-shot clips
        p = i / n              # 0..1 cyclic phase for looping clips

        if base == "idle":
            br = math.sin(p * math.tau)
            br2 = math.cos(p * math.tau)
            if berserk:
                # Berserker idle: wide predatory feral stance, heavy planted boots, cape billowing!
                poses.append(Pose(
                    pelvis_x=0.0,
                    pelvis_y=-41.0 + br * 1.5,
                    torso_rot=9.0 + br * 2.4,
                    head_rot=-5.0 - br * 2.2,
                    front_thigh=-18.0 - br * 1.8,
                    front_knee=-6.0 + br * 1.5,
                    back_thigh=24.0 + br * 2.0,
                    back_knee=-20.0 - br * 2.2,
                    arm_r_rot=14.0 + br * 3.5,
                    arm_l_rot=26.0 - br2 * 3.5,
                    sword_mode="shoulder",
                    sword_rot=-140.0 + br * 3.2,
                    sword_off=(-5.0, -4.0),
                    cape_phase=p,
                    cape_wind_x=-0.95,
                    cape_wind_y=0.38 + 0.10 * br2,
                    cape_flutter=14.0,
                    cape_len=66.0,
                    cape_w_bot=42.0,
                    cape_gravity=0.45,
                    eye_trail=(-16.0 - 4.0 * br, -4.0 + 2.0 * br2),
                ))
            else:
                # Classic wide heroic stance matching Mizu's planted two-foot base!
                poses.append(Pose(
                    pelvis_x=0.0,
                    pelvis_y=-42.5 + br * 1.2,
                    torso_rot=2.5 + br * 1.6,
                    head_rot=-1.5 - br * 1.4,
                    front_thigh=-16.0 - br * 1.2,
                    front_knee=-4.0 + br * 1.0,
                    back_thigh=20.0 + br * 1.4,
                    back_knee=-14.0 - br * 1.4,
                    arm_r_rot=12.0 + br * 2.5,
                    arm_l_rot=18.0 - br2 * 2.8,
                    sword_mode="shoulder",
                    sword_rot=-146.0 + br * 2.4,
                    sword_off=(-5.0, -5.0),
                    cape_phase=p,
                    cape_wind_x=-0.86,
                    cape_wind_y=0.45 + 0.08 * br2,
                    cape_flutter=11.0,
                    cape_len=62.0,
                    cape_w_bot=40.0,
                    cape_gravity=0.68,
                ))

        elif base == "walk":
            # Full 16-frame heavy heroic run/stride cycle with hip/knee/ankle & torso bounce
            s1 = math.sin(p * math.tau)
            c1 = math.cos(p * math.tau)
            s2 = math.sin(p * math.tau * 2.0)  # double frequency vertical bob (contact vs passing)
            lean = 16.0 if berserk else 11.5
            stride = 40.0 if berserk else 34.0
            f_th = s1 * stride + 6.0
            # Knee bends strongly during swing-through (when leg moves forward) and extends on strike
            f_kn = -26.0 - 20.0 * max(0.0, -c1) - 6.0 * max(0.0, -s1)
            b_th = -s1 * stride + 6.0
            b_kn = -26.0 - 20.0 * max(0.0, c1) - 6.0 * max(0.0, s1)
            poses.append(Pose(
                pelvis_x=0.0,
                pelvis_y=(-42.5 if berserk else -44.5) - abs(s2) * 3.0,
                torso_rot=lean + s2 * 2.8,
                head_rot=-lean * 0.48 - s2 * 1.8,
                front_thigh=f_th,
                front_knee=f_kn,
                back_thigh=b_th,
                back_knee=b_kn,
                arm_r_rot=16.0 - s1 * 12.0,
                arm_l_rot=24.0 + s1 * 24.0,
                sword_mode="shoulder",
                sword_rot=(-152.0 if berserk else -150.0) - s1 * 7.5 + s2 * 3.5,
                sword_off=(-5.0, -4.0),
                cape_phase=p,
                cape_wind_x=-1.0,
                cape_wind_y=0.14 + 0.08 * s2,
                cape_flutter=18.0 if berserk else 15.0,
                cape_len=74.0 if berserk else 68.0,
                cape_w_bot=42.0,
                cape_curl=-8.0,
                eye_trail=(-24.0, -2.0 + 3.0 * s2),
            ))

        elif base in ("melee", "air_melee"):
            # 10 real frames! Frame 0-1 = DEVASTATING Dragonslayer impact + giant smear arc!
            # Frame 2-4 = heavy follow-through; Frame 5-9 = momentum recovery back to shoulder!
            air = (base == "air_melee")
            # Keyframe schedule across 10 frames (u in 0..1)
            if i == 0:
                # IMPACT FRAME 0: blade slashing diagonally forward-down, massive smear!
                sw_rot, ar_rot, t_rot = -16.0, -14.0, 22.0
                smear = (76.0, 40.0, -125.0, 12.0, 1.0)
                f_th, f_kn, b_th, b_kn = 34.0, -34.0, -32.0, -16.0
                cape_wx, cape_wy = -1.0, -0.15
                sw_front = True
            elif i == 1:
                # IMPACT FRAME 1: peak extension at horizontal-low cleave + full arc smear!
                sw_rot, ar_rot, t_rot = 22.0, 20.0, 28.0
                smear = (80.0, 42.0, -98.0, 44.0, 0.95)
                f_th, f_kn, b_th, b_kn = 40.0, -42.0, -36.0, -14.0
                cape_wx, cape_wy = -1.0, -0.25
                sw_front = True
            elif i == 2:
                # Follow-through deep cleave with fading smear
                sw_rot, ar_rot, t_rot = 48.0, 42.0, 30.0
                smear = (74.0, 52.0, -52.0, 62.0, 0.55)
                f_th, f_kn, b_th, b_kn = 38.0, -44.0, -34.0, -18.0
                cape_wx, cape_wy = -1.0, -0.10
                sw_front = True
            elif i == 3:
                # Heavy slam deceleration at bottom of swing
                sw_rot, ar_rot, t_rot = 62.0, 52.0, 26.0
                smear = None
                f_th, f_kn, b_th, b_kn = 35.0, -40.0, -30.0, -20.0
                cape_wx, cape_wy = -1.0, 0.12
                sw_front = True
            elif i == 4:
                # Weight absorbed, beginning heave upward
                sw_rot, ar_rot, t_rot = 54.0, 44.0, 20.0
                smear = None
                f_th, f_kn, b_th, b_kn = 30.0, -34.0, -26.0, -18.0
                cape_wx, cape_wy = -0.96, 0.30
                sw_front = True
            else:
                # Frames 5..9: smooth heavy heave swinging Dragonslayer back over shoulder
                k = (i - 4) / (n - 5)  # 0.2 .. 1.0
                ek = ease_in_out(k)
                # Sweep upward cleanly back onto shoulder
                sw_rot = 54.0 * (1.0 - ek) + (-146.0) * ek
                ar_rot = 44.0 * (1.0 - ek) + 12.0 * ek
                t_rot = 20.0 * (1.0 - ek) + (8.0 if berserk else 3.0) * ek
                smear = None
                f_th = 30.0 * (1.0 - ek) + (-14.0) * ek
                f_kn = -34.0 * (1.0 - ek) + (-5.0) * ek
                b_th = -26.0 * (1.0 - ek) + 18.0 * ek
                b_kn = -18.0 * (1.0 - ek) + (-14.0) * ek
                cape_wx, cape_wy = -0.95, 0.30 + 0.35 * ek
                sw_front = k < 0.35

            if air:
                f_th += 10.0
                f_kn -= 22.0
                b_th -= 8.0
                b_kn -= 26.0

            poses.append(Pose(
                pelvis_x=8.0 * max(0.0, 1.0 - i * 0.18),
                pelvis_y=-41.0 if not air else -50.0,
                torso_rot=t_rot,
                head_rot=-t_rot * 0.55,
                front_thigh=f_th,
                front_knee=f_kn,
                back_thigh=b_th,
                back_knee=b_kn,
                arm_r_rot=ar_rot,
                arm_r_off=(4.0 if i <= 2 else 0.0, -2.0 if i <= 1 else 0.0),
                arm_l_rot=145.0 - i * 11.0,  # counterbalance left arm pulled back during slash!
                sword_mode="hand" if sw_front else "shoulder",
                sword_rot=sw_rot,
                sword_off=(-4.0, -2.0),
                sword_in_front=sw_front,
                cape_phase=u * 0.85,
                cape_wind_x=cape_wx,
                cape_wind_y=cape_wy,
                cape_flutter=20.0,
                cape_len=74.0,
                cape_w_bot=44.0,
                smear=smear,
                grounded=not air,
                eye_trail=(-28.0, -6.0),
            ))

        elif base in ("aim", "aim_high", "aim_up", "aim_low", "aim_down"):
            ang_map = {"aim": 0.0, "aim_high": -38.0, "aim_up": -78.0, "aim_low": 34.0, "aim_down": 68.0}
            aim_deg = ang_map[base]
            settle = math.sin(u * math.pi * 0.85)
            t_rot = 4.0 + aim_deg * 0.14
            poses.append(Pose(
                pelvis_x=0.0,
                pelvis_y=-42.0 - settle * 1.2,
                torso_rot=t_rot,
                head_rot=aim_deg * 0.36,
                front_thigh=-18.0,
                front_knee=-6.0,
                back_thigh=24.0,
                back_knee=-18.0,
                arm_r_rot=aim_deg * 0.68 + 8.0 - settle * 3.0,  # right hand bracing beneath the crossbow!
                arm_r_off=(5.0, 2.0),
                arm_l_rot=aim_deg + (1.0 - ease_out(u)) * 10.0,
                arm_l_off=(-2.0, 1.5),
                sword_mode="back",
                sword_rot=-124.0,
                sword_off=(-4.0, 2.0),
                sword_in_front=False,
                crossbow_in_front=True,
                cape_phase=p * 0.6,
                cape_wind_x=-0.92,
                cape_wind_y=0.45,
                cape_flutter=10.0,
                cape_len=60.0,
                cape_w_bot=38.0,
                cape_gravity=0.55,
            ))

        elif base in ("shoot", "shoot_high", "shoot_up", "shoot_low", "shoot_down"):
            ang_map = {
                "shoot": 0.0,
                "shoot_high": -38.0,
                "shoot_up": -78.0,
                "shoot_low": 34.0,
                "shoot_down": 68.0,
            }
            aim_deg = ang_map[base]
            # Sharp recoil on frames 0..2, bolt flying out, smooth re-aim on frames 3..n-1
            recoil = math.exp(-i * 0.85)
            flash = 1.0 if i == 0 else (0.55 if i == 1 else 0.0)
            bolt = 10.0 + i * 16.0 if i <= 2 else 0.0
            kick_dx, kick_dy = rot_vec(-5.5 * recoil, 0.0, aim_deg)
            poses.append(Pose(
                pelvis_x=-2.5 * recoil,
                pelvis_y=-42.0 + 1.5 * recoil,
                torso_rot=3.0 + aim_deg * 0.14 - 7.5 * recoil,
                head_rot=aim_deg * 0.34 - 4.0 * recoil,
                front_thigh=-20.0 - 3.0 * recoil,
                front_knee=-8.0,
                back_thigh=24.0 + 4.0 * recoil,
                back_knee=-20.0 - 4.0 * recoil,
                arm_r_rot=aim_deg * 0.68 + 6.0 - 8.0 * recoil,  # bracing arm recoils with crossbow!
                arm_r_off=(5.0 + kick_dx * 0.6, 2.0 + kick_dy * 0.6),
                arm_l_rot=aim_deg - 10.0 * recoil,
                arm_l_off=(kick_dx - 1.5, kick_dy + 1.5),
                sword_mode="back",
                sword_rot=-124.0 - 4.0 * recoil,
                sword_off=(-4.0, 2.0),
                sword_in_front=False,
                crossbow_in_front=True,
                cape_phase=u * 0.9,
                cape_wind_x=-1.0,
                cape_wind_y=0.35 + 0.25 * u,
                cape_flutter=15.0 + 8.0 * recoil,
                cape_len=64.0,
                cape_w_bot=40.0,
                cape_gravity=0.42,
                flash=flash,
                bolt_offset=bolt,
            ))

        elif base == "jump":
            # 8 frames: explosive spring launch -> tucked aerial ascent
            ek = ease_out(u)
            poses.append(Pose(
                pelvis_x=0.0,
                pelvis_y=-48.0 - 6.0 * math.sin(u * math.pi),
                torso_rot=14.0 - 8.0 * ek,
                head_rot=-10.0 - 6.0 * ek,
                front_thigh=16.0 + 36.0 * ek,
                front_knee=-18.0 - 46.0 * ek,
                back_thigh=-28.0 + 14.0 * ek,
                back_knee=-14.0 - 26.0 * ek,
                arm_r_rot=24.0 - 28.0 * ek,
                arm_l_rot=35.0 - 52.0 * ek,
                sword_mode="shoulder",
                sword_rot=-138.0 - 18.0 * ek,
                sword_off=(-5.0, -4.0),
                cape_phase=u,
                cape_wind_x=-0.65,
                cape_wind_y=1.0,  # cape streams downward during upward jump!
                cape_flutter=16.0,
                cape_len=70.0,
                cape_w_bot=40.0,
                grounded=False,
                eye_trail=(-16.0, 12.0),
            ))

        elif base == "fall":
            # 8 frames: heavy cape billowing UPWARD against air rush, knees poised to land
            s = math.sin(p * math.tau)
            poses.append(Pose(
                pelvis_x=0.0,
                pelvis_y=-50.0,
                torso_rot=10.0 + 3.0 * s,
                head_rot=10.0 - 2.0 * s,  # looking down at landing spot
                front_thigh=32.0 + 6.0 * s,
                front_knee=-42.0 - 6.0 * s,
                back_thigh=-18.0 - 5.0 * s,
                back_knee=-32.0 + 6.0 * s,
                arm_r_rot=4.0 + 5.0 * s,
                arm_l_rot=-24.0 - 8.0 * s,
                sword_mode="shoulder",
                sword_rot=-158.0 + 6.0 * s,
                sword_off=(-5.0, -5.0),
                cape_phase=p,
                cape_wind_x=-0.78,
                cape_wind_y=-0.88,  # cape flies UP behind him while falling!
                cape_flutter=20.0,
                cape_len=72.0,
                cape_w_bot=44.0,
                cape_curl=14.0,
                grounded=False,
                eye_trail=(-16.0, -16.0),
            ))

        elif base == "land":
            # 6 frames: heavy superhero crouch impact -> rising smoothly to stance
            ek = ease_in_out(u)
            dip = math.sin((1.0 - u) * math.pi * 0.65)
            poses.append(Pose(
                pelvis_x=0.0,
                pelvis_y=-34.0 - 11.5 * ek,
                torso_rot=26.0 * (1.0 - ek) + 4.0 * ek,
                head_rot=-14.0 * (1.0 - ek),
                front_thigh=50.0 * (1.0 - ek) + 12.0 * ek,
                front_knee=-64.0 * (1.0 - ek) + (-12.0) * ek,
                back_thigh=-36.0 * (1.0 - ek) + (-12.0) * ek,
                back_knee=-44.0 * (1.0 - ek) + (-9.0) * ek,
                arm_r_rot=34.0 * (1.0 - ek) + 12.0 * ek,
                arm_l_rot=52.0 * (1.0 - ek) + 18.0 * ek,
                sword_mode="shoulder",
                sword_rot=-162.0 * (1.0 - ek) + (-146.0) * ek,
                sword_off=(-5.0, -4.0),
                cape_phase=u * 0.85,
                cape_wind_x=-0.95,
                cape_wind_y=-0.35 + 1.05 * ek,  # cape settles from high back down
                cape_flutter=16.0,
                cape_len=66.0,
                cape_w_bot=42.0,
                eye_trail=(-18.0, -6.0 * dip),
            ))

        elif base == "crouch":
            # 8 frames: low guarded crouch with breathing & undulating cape
            br = math.sin(p * math.tau)
            poses.append(Pose(
                pelvis_x=0.0,
                pelvis_y=-33.0 + br * 1.2,
                torso_rot=24.0 + br * 2.0,
                head_rot=-16.0 - br * 1.8,
                front_thigh=52.0 + br * 1.8,
                front_knee=-66.0 - br * 2.2,
                back_thigh=-34.0 - br * 1.5,
                back_knee=-46.0 + br * 1.5,
                arm_r_rot=28.0 + br * 2.5,
                arm_l_rot=34.0 - br * 3.0,
                sword_mode="shoulder",
                sword_rot=-162.0 + br * 2.5,
                sword_off=(-6.0, -4.0),
                cape_phase=p,
                cape_wind_x=-1.0,
                cape_wind_y=0.36 + 0.1 * br,
                cape_flutter=12.0,
                cape_len=62.0,
                cape_w_bot=40.0,
                eye_trail=(-16.0, -2.0),
            ))

        elif base == "wall":
            # 6 frames: braced vertically against wall on right/left, Dragonslayer on back, cape hanging/rippling
            br = math.sin(p * math.tau)
            poses.append(Pose(
                pelvis_x=0.0,
                pelvis_y=-46.0 + br * 1.0,
                torso_rot=-8.0 + br * 1.5,
                head_rot=6.0 - br * 1.2,
                front_thigh=38.0 + br * 2.0,
                front_knee=-58.0 - br * 2.0,
                back_thigh=12.0 - br * 1.5,
                back_knee=-32.0 + br * 1.5,
                arm_r_rot=-38.0 + br * 3.0,
                arm_l_rot=-12.0 - br * 3.0,
                sword_mode="back",
                sword_rot=-116.0 + br * 2.0,
                sword_off=(-5.0, 0.0),
                cape_phase=p,
                cape_wind_x=-0.45,
                cape_wind_y=-0.95,  # wall-slide updraft lifts cape upward!
                cape_flutter=16.0,
                cape_len=66.0,
                cape_w_bot=38.0,
                grounded=False,
                eye_trail=(-10.0, -14.0),
            ))

        elif base in ("dash", "air_dash"):
            # 8 frames: explosive horizontal blitz lean, Dragonslayer trailing back, cape straight horizontal!
            air = (base == "air_dash")
            surge = math.sin(u * math.pi)
            poses.append(Pose(
                pelvis_x=6.0 * surge,
                pelvis_y=-39.0 if not air else -48.0,
                torso_rot=34.0 + 6.0 * surge,
                head_rot=-24.0 - 4.0 * surge,
                front_thigh=44.0 + 10.0 * surge,
                front_knee=-54.0 - 12.0 * surge,
                back_thigh=-48.0 - 8.0 * surge,
                back_knee=-18.0 - 12.0 * surge,
                arm_r_rot=142.0 + 12.0 * surge,  # right arm swept back gripping Dragonslayer horizontally
                arm_l_rot=18.0 - 10.0 * surge,   # iron arm driving forward
                sword_mode="hand",
                sword_rot=174.0 + 5.0 * math.sin(u * math.tau),
                sword_off=(-4.0, 2.0),
                sword_in_front=False,
                cape_phase=u * 1.4,
                cape_wind_x=-1.0,
                cape_wind_y=-0.04 + 0.08 * math.sin(u * math.tau),
                cape_flutter=22.0,
                cape_len=84.0,
                cape_w_top=16.0,
                cape_w_bot=36.0,
                cape_curl=-4.0,
                grounded=not air,
                eye_trail=(-34.0, -2.0),
            ))

        elif base == "death":
            # 8 frames: stagger -> recoil -> collapse backwards onto floor!
            if i == 0:
                b_rot, py = -10.0, -45.0
                f_th, f_kn, b_th, b_kn = 14.0, -20.0, -18.0, -18.0
                t_rot, h_rot, ar, al = -14.0, -22.0, 48.0, -28.0
            elif i == 1:
                b_rot, py = -24.0, -41.0
                f_th, f_kn, b_th, b_kn = 26.0, -34.0, -24.0, -28.0
                t_rot, h_rot, ar, al = -18.0, -26.0, 68.0, -42.0
            elif i == 2:
                b_rot, py = -42.0, -34.0
                f_th, f_kn, b_th, b_kn = 34.0, -42.0, -18.0, -36.0
                t_rot, h_rot, ar, al = -12.0, -18.0, 88.0, -20.0
            elif i == 3:
                b_rot, py = -62.0, -25.0
                f_th, f_kn, b_th, b_kn = 28.0, -32.0, -8.0, -28.0
                t_rot, h_rot, ar, al = -6.0, -10.0, 108.0, 12.0
            elif i == 4:
                b_rot, py = -78.0, -17.0
                f_th, f_kn, b_th, b_kn = 18.0, -22.0, 4.0, -18.0
                t_rot, h_rot, ar, al = 0.0, -4.0, 122.0, 34.0
            else:
                # Frames 5..7: settle & bounce slightly on ground, cape draping over floor
                k = (i - 5) / 2.0
                b_rot = -86.0 - 2.0 * k
                py = -14.0 + 2.0 * k
                f_th, f_kn = 10.0 - 4.0 * k, -14.0 + 4.0 * k
                b_th, b_kn = 6.0 - 2.0 * k, -10.0 + 3.0 * k
                t_rot, h_rot = 2.0 * k, 4.0 * k
                ar, al = 132.0 + 6.0 * k, 44.0 + 8.0 * k

            poses.append(Pose(
                pelvis_x=-i * 2.2,
                pelvis_y=py,
                torso_rot=t_rot,
                head_rot=h_rot,
                front_thigh=f_th,
                front_knee=f_kn,
                back_thigh=b_th,
                back_knee=b_kn,
                arm_r_rot=ar,
                arm_l_rot=al,
                sword_mode="back",
                sword_rot=-130.0 + i * 5.0,
                sword_off=(-4.0, 2.0),
                cape_phase=u * 0.75,
                cape_wind_x=-1.0,
                cape_wind_y=0.55 - 0.45 * u,
                cape_flutter=10.0 * (1.0 - 0.6 * u),
                cape_len=60.0,
                cape_w_bot=38.0,
                grounded=False,
                body_rot=b_rot,
            ))
        else:
            raise ValueError(f"Unknown clip base: {base}")

    return poses


# ---------------------------------------------------------------------------
# Shelf Packing & GDScript Atlas Output
# ---------------------------------------------------------------------------

def pack_sprites(sprites: list[tuple[np.ndarray, list[int]]], sheet_w: int = SHEET_WIDTH) -> tuple[list[tuple[int, int]], int]:
    """Shelf packing with 2px safety gutter between sprites."""
    pad = 2
    x = pad
    y = pad
    shelf = 0
    spots: list[tuple[int, int]] = []
    for rgba, _anchor in sprites:
        h, w = rgba.shape[:2]
        if x + w + pad > sheet_w:
            x = pad
            y += shelf + pad
            shelf = 0
        spots.append((x, y))
        x += w + pad
        shelf = max(shelf, h)
    total_h = y + shelf + pad
    return spots, total_h


def write_atlas_gd(table: dict[str, list[list[int]]], out_path: Path) -> None:
    lines = [
        "# Generated by tools/guts_rig2d_cast.py (Rig 2D Hierarquico em Pixel Art HD 2x + Capa Fisica + Re-Outline 1px).",
        f"# One entry per frame at density {DENSITY}: x, y, w, h, sole pivot x, sole pivot y.",
        "extends RefCounted",
        "",
        f"const DENSITY := {DENSITY}",
        "",
        "const CLIPS := {",
    ]
    for clip_name, frames in table.items():
        lines.append(f'\t"{clip_name}": [')
        for f in frames:
            lines.append(f"\t\t[{', '.join(str(int(v)) for v in f)}],")
        lines.append("\t],")
    lines.append("}")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text("\n".join(lines) + "\n")


# ---------------------------------------------------------------------------
# Visual Proof Sheets (comparativo-mizu.png, ciclos.png, preview.gif)
# ---------------------------------------------------------------------------

def read_mizu_clips() -> dict[str, list[list[int]]]:
    import re
    clips: dict[str, list[list[int]]] = {}
    in_mizu = False
    cur = None
    for line in MIZU_ATLAS.read_text().splitlines():
        if line.strip() == '"mizu": {':
            in_mizu = True
            continue
        if in_mizu and line.strip().startswith('"storm":'):
            break
        if not in_mizu:
            continue
        if m := re.match(r'\t\t"(\w+)": \[', line):
            cur = m.group(1)
            clips[cur] = []
        elif cur and (m := re.match(r"\t\t\t\[([-\d, ]+)\],", line)):
            clips[cur].append([int(v) for v in m.group(1).split(",")])
    return clips


def blit_aligned(dst: Image.Image, src: Image.Image, cx: int, floor_y: int, ax: int, ay: int) -> None:
    dst.alpha_composite(src, (cx - ax, floor_y - ay))


def generate_proofs(
    atlas_img: Image.Image,
    table: dict[str, list[list[int]]],
    report_dir: Path,
) -> None:
    report_dir.mkdir(parents=True, exist_ok=True)
    mizu_sheet = Image.open(MIZU_PNG).convert("RGBA")
    mizu_clips = read_mizu_clips()

    def get_frame(sheet: Image.Image, rect: list[int]) -> tuple[Image.Image, int, int]:
        x, y, w, h, ax, ay = rect
        return sheet.crop((x, y, x + w, y + h)), ax, ay

    # 1) comparativo-mizu.png: side-by-side 1:1 on shared floor line (1x top row, 3x nearest bottom row!)
    pairs = [
        ("idle", "idle", 0, 0),
        ("walk", "walk", 0, 2),
        ("melee", "melee", 1, 1),
        ("shoot", "shoot", 0, 0),
        ("ult_idle", "ult", 0, 0),
        ("ult_melee", "ult", 1, 1),
    ]
    slot_w = 248
    strip_w = slot_w * len(pairs) + 20
    strip_h = 190
    floor_1x = 168
    row1 = Image.new("RGBA", (strip_w, strip_h), (28, 36, 44, 255))
    d1 = ImageDraw.Draw(row1)
    d1.rectangle([0, floor_1x, strip_w, strip_h], fill=(56, 72, 68, 255))
    d1.line([0, floor_1x, strip_w, floor_1x], fill=(120, 165, 145, 255), width=1)
    # Height ruler lines (Mizu 111px & contract ceiling 118px)
    d1.line([0, floor_1x - 111, strip_w, floor_1x - 111], fill=(80, 140, 175, 160), width=1)
    d1.line([0, floor_1x - 118, strip_w, floor_1x - 118], fill=(140, 110, 90, 120), width=1)

    for idx_p, (g_clip, m_clip, g_fi, m_fi) in enumerate(pairs):
        bx = 14 + idx_p * slot_w
        m_seq = mizu_clips.get(m_clip, mizu_clips["idle"])
        m_im, max_, may_ = get_frame(mizu_sheet, m_seq[m_fi % len(m_seq)])
        g_im, gax, gay = get_frame(atlas_img, table[g_clip][g_fi % len(table[g_clip])])
        blit_aligned(row1, m_im, bx + 44, floor_1x, max_, may_)
        blit_aligned(row1, g_im, bx + 162, floor_1x, gax, gay)
        d1.text((bx + 6, 4), f"Mizu vs Guts:{g_clip}", fill=(215, 230, 240, 255))

    # Build combined 1x + 3x nearest sheet
    row3 = row1.resize((strip_w * 3, strip_h * 3), Image.Resampling.NEAREST)
    comp = Image.new("RGBA", (row3.width, strip_h + 16 + row3.height), (18, 24, 30, 255))
    comp.paste(row1, (0, 0))
    dc = ImageDraw.Draw(comp)
    dc.text((strip_w + 16, 16), "Top: 1x HD 2.0x (1:1 exact arena scale)\nBottom: 3x NEAREST zoom\nBlue dashed guide = 111px Mizu height", fill=(210, 225, 235, 255))
    comp.paste(row3, (0, strip_h + 16))
    comp.convert("RGB").save(report_dir / "comparativo-mizu.png", optimize=True)

    # 2) ciclos.png: grid showing ALL real frames of idle, walk, melee, shoot, dash, jump, death, ult_walk
    show_clips = ["idle", "walk", "melee", "shoot", "dash", "jump", "death", "ult_walk"]
    rows_imgs = []
    for cname in show_clips:
        seq = table[cname]
        up = max(f[5] for f in seq) + 18
        dn = max(f[3] - f[5] for f in seq) + 8
        rh = up + dn
        rw = 110 + sum(f[2] + 8 for f in seq)
        r_im = Image.new("RGBA", (rw, rh), (30, 38, 46, 255))
        dr = ImageDraw.Draw(r_im)
        dr.rectangle([0, up, rw, rh], fill=(54, 68, 66, 255))
        dr.line([0, up, rw, up], fill=(112, 152, 138, 255), width=1)
        dr.text((8, 6), f"{cname}\n({len(seq)}f)", fill=(235, 240, 248, 255))
        x = 104
        for rect in seq:
            im, ax, ay = get_frame(atlas_img, rect)
            r_im.alpha_composite(im, (x, up - ay))
            x += rect[2] + 8
        rows_imgs.append(r_im)

    tot_w = max(r.width for r in rows_imgs)
    tot_h = sum(r.height + 4 for r in rows_imgs)
    grid = Image.new("RGBA", (tot_w, tot_h), (18, 24, 30, 255))
    yy = 0
    for r in rows_imgs:
        grid.paste(r, (0, yy))
        yy += r.height + 4
    grid_2x = grid.resize((grid.width * 2, grid.height * 2), Image.Resampling.NEAREST)
    grid_2x.convert("RGB").save(report_dir / "ciclos.png", optimize=True)

    # 3) preview.gif (16 fps): idle, walk, melee, shoot, ult_walk side-by-side with Mizu!
    gif_sections = [
        ("IDLE (12f)", "idle", "idle", 24),
        ("WALK (16f)", "walk", "walk", 32),
        ("MELEE (10f)", "melee", "melee", 20),
        ("SHOOT (8f)", "shoot", "shoot", 16),
        ("ULT WALK (16f)", "ult_walk", "walk", 32),
    ]
    gw, gh = 260, 185
    gfloor = 162
    gif_frames: list[Image.Image] = []
    for label, g_clip, m_clip, count in gif_sections:
        g_seq = table[g_clip]
        m_seq = mizu_clips.get(m_clip, mizu_clips["idle"])
        for t_idx in range(count):
            fr = Image.new("RGBA", (gw, gh), (28, 36, 46, 255))
            df = ImageDraw.Draw(fr)
            df.rectangle([0, gfloor, gw, gh], fill=(56, 72, 68, 255))
            df.line([0, gfloor, gw, gfloor], fill=(125, 170, 150, 255), width=1)
            df.text((10, 6), f"Mizu vs Guts Rig2D | {label}", fill=(230, 240, 248, 255))
            m_im, max_, may_ = get_frame(mizu_sheet, m_seq[t_idx % len(m_seq)])
            g_im, gax, gay = get_frame(atlas_img, g_seq[t_idx % len(g_seq)])
            blit_aligned(fr, m_im, 72, gfloor, max_, may_)
            blit_aligned(fr, g_im, 182, gfloor, gax, gay)
            big = fr.resize((gw * 2, gh * 2), Image.Resampling.NEAREST).convert("P", palette=Image.Palette.ADAPTIVE, colors=64)
            gif_frames.append(big)

    gif_frames[0].save(
        report_dir / "preview.gif",
        save_all=True,
        append_images=gif_frames[1:],
        duration=62,  # ~16 fps
        loop=0,
        disposal=2,
    )


# ---------------------------------------------------------------------------
# Main Bake & Strict Self-Audit
# ---------------------------------------------------------------------------

def main() -> None:
    pal = Palette(GUTS_STYLE)
    parts = build_parts()

    sprites: list[tuple[np.ndarray, list[int]]] = []
    clip_indices: dict[str, list[int]] = {}
    unique_hashes: dict[str, int] = {}

    for clip_name, n_frames in CLIP_FRAMES.items():
        berserk = clip_name.startswith("ult_")
        poses = make_clip_poses(clip_name, n_frames)
        idxs = []
        seen_clip_hashes = set()
        for pose in poses:
            rgba, anchor = render_pose(pose, parts, pal, berserk=berserk)
            hsh = rgba.tobytes()
            seen_clip_hashes.add(hsh)
            idxs.append(len(sprites))
            sprites.append((rgba, anchor))
        clip_indices[clip_name] = idxs
        unique_hashes[clip_name] = len(seen_clip_hashes)

    spots, sheet_h = pack_sprites(sprites, SHEET_WIDTH)
    atlas = np.zeros((sheet_h, SHEET_WIDTH, 4), dtype=np.uint8)
    for (rgba, _anchor), (x, y) in zip(sprites, spots):
        h, w = rgba.shape[:2]
        atlas[y:y + h, x:x + w] = rgba

    OUT_PNG.parent.mkdir(parents=True, exist_ok=True)
    atlas_img = Image.fromarray(atlas)
    atlas_img.save(OUT_PNG, optimize=True)

    table: dict[str, list[list[int]]] = {}
    for clip_name, idxs in clip_indices.items():
        frames = []
        for idx in idxs:
            rgba, anchor = sprites[idx]
            x, y = spots[idx]
            h, w = rgba.shape[:2]
            assert x >= 0 and y >= 0 and w > 0 and h > 0 and x + w <= SHEET_WIDTH and y + h <= sheet_h
            frames.append([x, y, w, h, anchor[0], anchor[1]])
        table[clip_name] = frames

    write_atlas_gd(table, OUT_GD)
    generate_proofs(atlas_img, table, REPORT_DIR)

    # Audit metrics
    used_colors = len(np.unique(atlas[atlas[..., 3] > 0][:, :3], axis=0))
    alphas = np.unique(atlas[..., 3])
    idle0_rgba = sprites[clip_indices["idle"][0]][0]
    idle0_anchor = sprites[clip_indices["idle"][0]][1]
    # Measure head-to-sole height on idle0 (exclude sword extending far left/up)
    ax0 = idle0_anchor[0]
    head_band = idle0_rgba[:, max(0, ax0 - 14): min(idle0_rgba.shape[1], ax0 + 18), 3] > 0
    hy0 = int(np.nonzero(head_band.any(axis=1))[0].min())
    head_to_sole = idle0_anchor[1] - hy0 + 1

    print(f"=== GUTS RIG2D BAKE COMPLETE ===")
    print(f"Sheet: {OUT_PNG} ({SHEET_WIDTH}x{sheet_h}, colors={used_colors}, alphas={alphas.tolist()})")
    print(f"Atlas: {OUT_GD} ({len(table)} clips, {len(sprites)} total frames)")
    print(f"Idle frame 0: size={idle0_rgba.shape[1]}x{idle0_rgba.shape[0]}, pivot={idle0_anchor}, head-to-sole={head_to_sole} px")
    for k, v in unique_hashes.items():
        print(f"  {k:15s}: {len(table[k]):2d} frames ({v:2d} unique)")


if __name__ == "__main__":
    main()
