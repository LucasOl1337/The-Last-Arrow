#!/usr/bin/env python3
"""Bake Itachi · Neon HD 2.0x pixel-art atlas, portrait, and visual contact sheet.

Reads the 13 4x2 chroma-key (#00FF00) sprite sheets + portrait from `.local/itachi/raw/`
(relative to the repository root — zero hardcoded absolute user paths).

Pipeline:
  1. Pure #00FF00 green chroma-key flood-fill + enclosed pocket clear (kunai ring, between legs)
     + 2-pass fringe strip + green despill (Itachi has zero green in his palette).
  2. Row-valley split (4x2) + 2D connected component extraction attaching nearby crow feathers,
     crimson glints, thrown kunai, and dropped tanto sheath cleanly to their owning frame.
  3. Body-calibrated scaling anchored to Mizu's HD 2.0x standing height (TARGET_IDLE_H = 111 px)
     using explicit standing reference frames per sheet so raised kunai/sparks NEVER shrink
     the character in aim_up / aim_high / shoot_up / ult.
  4. Perceptual quantization to a cohesive 30-color Akatsuki/Itachi HD pixel-art palette
     + crisp binary alpha + 1 px #0d0a12 exterior outline (matching Mizu & Guts SpriteGen).
  5. Anti-teleport horizontal pivot anchored on upper torso/head median X + exact sole Y lock
     (`pivot_y = bottom_y + 1`) on all grounded clips.
  6. Packs `game/dev/itachi_neon/cast.png` (top half RGBA + bottom half 1 px white rim mask),
     writes `game/dev/itachi_neon/atlas.gd`, and bakes `game/dev/itachi_neon/ui/itachi.png` (384x225).
"""

from __future__ import annotations

import argparse
import collections
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_SRC = ROOT / ".local" / "itachi_neon" / "raw"
OUT = ROOT / "game" / "dev" / "itachi_neon"
UI_OUT = OUT / "ui"

TARGET_IDLE_H = 111
PADDING = 4
SHEET_WIDTH = 1600

# (filename, row_specs, scale_rule)
# row_specs: list of (row_idx 0 or 1, clip_name, expected_cols)
# scale_rule: ("median", target_h) | ("frame", flat_idx, target_h) | ("row_median", row_idx, target_h)
SHEETS: list[tuple[str, list[tuple[int, str]], tuple]] = [
    ("sheet_idle.png", [(0, "idle_a"), (1, "idle_b")], ("median", TARGET_IDLE_H)),
    ("sheet_walk.png", [(0, "walk_a"), (1, "walk_b")], ("median", TARGET_IDLE_H)),
    ("sheet_jump_fall.png", [(0, "jump"), (1, "fall")], ("frame", 4, TARGET_IDLE_H)),
    ("sheet_crouch_wall.png", [(0, "crouch"), (1, "wall")], ("row_median", 1, TARGET_IDLE_H)),
    ("sheet_dash.png", [(0, "dash"), (1, "air_dash")], ("frame", 7, TARGET_IDLE_H)),
    ("sheet_land_death.png", [(0, "land"), (1, "death")], ("frame", 3, TARGET_IDLE_H)),
    ("sheet_melee.png", [(0, "melee"), (1, "air_melee")], ("frame", 3, TARGET_IDLE_H)),
    ("sheet_aim_shoot_horiz.png", [(0, "aim"), (1, "shoot")], ("frame", 7, TARGET_IDLE_H)),
    ("sheet_aim_shoot_high.png", [(0, "aim_high"), (1, "shoot_high")], ("frame", 0, TARGET_IDLE_H)),
    ("sheet_aim_shoot_up.png", [(0, "aim_up"), (1, "shoot_up")], ("frame", 0, TARGET_IDLE_H)),
    ("sheet_aim_shoot_low.png", [(0, "aim_low"), (1, "shoot_low")], ("frame", 0, TARGET_IDLE_H)),
    ("sheet_aim_shoot_down.png", [(0, "aim_down"), (1, "shoot_down")], ("frame", 0, TARGET_IDLE_H)),
    ("sheet_ult.png", [(0, "ult_a"), (1, "ult_b")], ("frame", 0, TARGET_IDLE_H)),
]

CLIP_ORDER = [
    "idle",
    "walk",
    "jump",
    "fall",
    "land",
    "crouch",
    "wall",
    "dash",
    "air_dash",
    "melee",
    "air_melee",
    "death",
    "aim",
    "shoot",
    "aim_high",
    "shoot_high",
    "aim_up",
    "shoot_up",
    "aim_low",
    "shoot_low",
    "aim_down",
    "shoot_down",
    "ult",
]

# Cohesive 30-color Akatsuki/Itachi HD 2x pixel-art palette (anchored on concept_anchor.png).
PALETTE_HEX = [
    "#0d0a12",  # 1px crisp dark outline & deepest ink
    "#171421",  # jet-black hair & cloak deepest shadow
    "#232030",  # Akatsuki cloak base charcoal-black
    "#322e42",  # Akatsuki cloak mid highlight / pants shadow
    "#444058",  # Akatsuki cloak lit rim / hair highlight
    "#25283d",  # dark indigo shinobi pants shadow
    "#363b57",  # dark blue-slate shinobi pants / sandals mid
    "#4e5575",  # shinobi pants / headband cloth highlight
    "#585d6c",  # kunai / headband dark steel
    "#828999",  # kunai / headband mid steel
    "#b5bcc9",  # kunai / headband bright steel
    "#e6ebf2",  # razor blade edge / white cloud trim / highlight
    "#c2c0cc",  # ankle bandage mid shadow
    "#dcdce3",  # ankle bandage bright white
    "#520f1a",  # dark crimson inner collar shadow
    "#7c1724",  # deep Akatsuki red shadow
    "#a81f30",  # Akatsuki cloud crimson base
    "#d42c3e",  # vibrant Uchiha crimson highlight
    "#f24b59",  # Sharingan glow / crimson slash mid
    "#ff8c94",  # crimson flash / slash core highlight
    "#fff2f2",  # pure flash spark core
    "#8a5440",  # skin deepest shadow
    "#b5765c",  # skin warm shadow
    "#d99b7c",  # skin midtone
    "#f2bc9b",  # skin highlight
    "#ffd9be",  # skin bright specular
    "#2a1b24",  # sheath / dark leather
    "#4a2b34",  # sheath / crimson wrap shadow
    "#6b473a",  # sandal / warm shadow accent
    "#9c2432",  # kunai handle crimson wrap
]


def _hex_to_rgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))


PALETTE_RGB = np.array([_hex_to_rgb(h) for h in PALETTE_HEX], dtype=np.float32)
OUTLINE_RGB = np.array(_hex_to_rgb("#0d0a12"), dtype=np.uint8)


def is_green(r: np.ndarray, g: np.ndarray, b: np.ndarray, strict: bool = True) -> np.ndarray:
    mx = np.maximum(r, b)
    if strict:
        return (g > 110) & ((g - mx) > 48)
    return (g > 75) & ((g - mx) > 22)


def remove_backdrop(rgb: np.ndarray) -> np.ndarray:
    """Cleanly key pure #00FF00 background via exterior flood-fill, pocket clear, fringe strip, and despill."""
    h, w, _ = rgb.shape
    arr = rgb.astype(np.int32)
    r, g, b = arr[..., 0], arr[..., 1], arr[..., 2]
    cand = is_green(r, g, b, strict=True)

    bg = np.zeros((h, w), dtype=bool)
    q: collections.deque[tuple[int, int]] = collections.deque()

    for x in range(w):
        if cand[0, x] and not bg[0, x]:
            bg[0, x] = True
            q.append((0, x))
        if cand[h - 1, x] and not bg[h - 1, x]:
            bg[h - 1, x] = True
            q.append((h - 1, x))
    for y in range(h):
        if cand[y, 0] and not bg[y, 0]:
            bg[y, 0] = True
            q.append((y, 0))
        if cand[y, w - 1] and not bg[y, w - 1]:
            bg[y, w - 1] = True
            q.append((y, w - 1))

    while q:
        cy, cx = q.popleft()
        for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
            if 0 <= ny < h and 0 <= nx < w and not bg[ny, nx] and cand[ny, nx]:
                bg[ny, nx] = True
                q.append((ny, nx))

    # Clear enclosed bright-green pockets (kunai pommel ring, between legs/arms/cloak folds).
    mx = np.maximum(r, b)
    enclosed_green = (g > 155) & ((g - mx) > 65)
    bg |= enclosed_green

    # Strip 2 passes of JPEG-compressed green fringe strictly adjacent to cleared background.
    fringe_cand = is_green(r, g, b, strict=False)
    for _ in range(2):
        adj = np.zeros_like(bg)
        adj[1:, :] |= bg[:-1, :]
        adj[:-1, :] |= bg[1:, :]
        adj[:, 1:] |= bg[:, :-1]
        adj[:, :-1] |= bg[:, 1:]
        bg |= adj & fringe_cand

    clean_rgb = rgb.copy()
    # Despill any residual green tint along anti-aliased JPEG edges (Itachi wears zero green).
    spill = (~bg) & (g > mx + 8)
    if spill.any():
        clean_rgb[spill, 1] = np.minimum(arr[spill, 1], mx[spill]).astype(np.uint8)

    alpha = np.where(bg, 0, 255).astype(np.uint8)
    out = np.dstack([clean_rgb, alpha])
    out[bg, :3] = 0
    return out


def _label_components(mask: np.ndarray) -> tuple[np.ndarray, list[dict]]:
    h, w = mask.shape
    labels = np.zeros((h, w), dtype=np.int32)
    comps: list[dict] = []
    cur = 0
    ys, xs = np.where(mask)
    for y0, x0 in zip(ys.tolist(), xs.tolist()):
        if labels[y0, x0] != 0:
            continue
        cur += 1
        q = collections.deque([(y0, x0)])
        labels[y0, x0] = cur
        min_x = max_x = x0
        min_y = max_y = y0
        sum_x = 0
        sum_y = 0
        area = 0
        while q:
            cy, cx = q.popleft()
            area += 1
            sum_x += cx
            sum_y += cy
            if cx < min_x:
                min_x = cx
            if cx > max_x:
                max_x = cx
            if cy < min_y:
                min_y = cy
            if cy > max_y:
                max_y = cy
            y_lo = cy - 1 if cy > 0 else 0
            y_hi = cy + 1 if cy + 1 < h else h - 1
            x_lo = cx - 1 if cx > 0 else 0
            x_hi = cx + 1 if cx + 1 < w else w - 1
            for ny in range(y_lo, y_hi + 1):
                for nx in range(x_lo, x_hi + 1):
                    if mask[ny, nx] and labels[ny, nx] == 0:
                        labels[ny, nx] = cur
                        q.append((ny, nx))
        comps.append({
            "id": cur,
            "area": area,
            "bbox": (min_x, min_y, max_x + 1, max_y + 1),
            "cx": sum_x / float(area),
            "cy": sum_y / float(area),
        })
    return labels, comps


def split_row_frames(rgba: np.ndarray, count: int, name: str) -> list[np.ndarray]:
    """Extract `count` frames left-to-right from a single horizontal row strip."""
    mask = rgba[..., 3] > 0
    labels, comps = _label_components(mask)
    assert comps, f"{name}: empty row"

    max_area = max(c["area"] for c in comps)
    major = [c for c in comps if c["area"] >= max_area * 0.16]
    if len(major) > count:
        major = sorted(comps, key=lambda c: -c["area"])[:count]
    major.sort(key=lambda c: c["cx"])

    if len(major) == count:
        body_masks = [labels == c["id"] for c in major]
    else:
        # Fallback: split wide merged blobs at narrowest column valley
        body_masks = []
        splits_needed = count - len(major)
        parts_per = [1] * len(major)
        for _ in range(max(0, splits_needed)):
            idx = max(range(len(major)), key=lambda i: (major[i]["bbox"][2] - major[i]["bbox"][0]) / float(parts_per[i]))
            parts_per[idx] += 1
        for c, n_parts in zip(major, parts_per):
            bm = labels == c["id"]
            if n_parts == 1:
                body_masks.append(bm)
            else:
                ys, xs = np.where(bm)
                x_min, x_max = int(xs.min()), int(xs.max()) + 1
                slot = (x_max - x_min) / float(n_parts)
                cols = bm.sum(axis=0)
                cuts = [x_min]
                for i in range(1, n_parts):
                    exp = x_min + slot * i
                    lo = max(cuts[-1] + 20, int(round(exp - slot * 0.18)))
                    hi = min(x_max - 20, int(round(exp + slot * 0.18)))
                    win = cols[lo:hi]
                    idxs = np.where(win == win.min())[0]
                    cuts.append(lo + int(idxs[len(idxs) // 2]))
                cuts.append(x_max)
                for i in range(n_parts):
                    part = np.zeros_like(bm)
                    part[:, cuts[i] : cuts[i + 1]] = bm[:, cuts[i] : cuts[i + 1]]
                    body_masks.append(part)

    assert len(body_masks) == count, f"{name}: expected {count} bodies, got {len(body_masks)}"

    # Attach nearby detached elements (crow feathers, crimson glints, thrown kunai, dropped sheath).
    used = np.zeros_like(mask)
    for bm in body_masks:
        used |= bm
    leftover = mask & ~used
    if leftover.any():
        body_pts = []
        for bm in body_masks:
            bys, bxs = np.where(bm)
            step = max(1, len(bys) // 400)
            body_pts.append(np.stack([bxs[::step], bys[::step]], axis=1).astype(np.float32))
        small_labels, small_comps = _label_components(leftover)
        for sc in small_comps:
            if sc["area"] <= 3:
                continue
            pt = np.array([sc["cx"], sc["cy"]], dtype=np.float32)
            dists = [float(np.min(np.sum((pts - pt) ** 2, axis=1))) for pts in body_pts]
            nearest = int(np.argmin(dists))
            if dists[nearest] <= 115.0 * 115.0:
                body_masks[nearest] |= small_labels == sc["id"]

    body_masks.sort(key=lambda bm: float(np.mean(np.where(bm)[1])))
    frames: list[np.ndarray] = []
    for bm in body_masks:
        ys, xs = np.where(bm)
        y0, y1 = int(ys.min()), int(ys.max()) + 1
        x0, x1 = int(xs.min()), int(xs.max()) + 1
        crop = rgba[y0:y1, x0:x1].copy()
        crop[~bm[y0:y1, x0:x1]] = 0
        frames.append(crop)
    return frames


def split_4x2_sheet(rgba: np.ndarray, name: str) -> tuple[list[np.ndarray], list[np.ndarray]]:
    """Split a 4x2 sheet cleanly at the horizontal valley near the middle row."""
    row_sums = (rgba[..., 3] > 0).sum(axis=1)
    h = rgba.shape[0]
    lo, hi = int(h * 0.36), int(h * 0.64)
    valley_slice = row_sums[lo:hi]
    min_val = int(valley_slice.min())
    idxs = np.where(valley_slice == min_val)[0]
    split_y = lo + int(idxs[len(idxs) // 2])
    top = split_row_frames(rgba[:split_y], 4, f"{name}[row0]")
    bot = split_row_frames(rgba[split_y:], 4, f"{name}[row1]")
    return top, bot


def quantize_and_outline(im: Image.Image) -> Image.Image:
    """Snap to the cohesive 30-color Itachi palette and enforce a crisp 1px #0d0a12 outline."""
    arr = np.asarray(im, dtype=np.uint8).copy()
    opaque = arr[..., 3] >= 128
    arr[..., 3] = np.where(opaque, 255, 0)
    arr[~opaque, :3] = 0

    if opaque.any():
        pix = arr[opaque, :3].astype(np.float32)
        # Weighted perceptual distance (red/green/blue) for crisp shading steps.
        weights = np.array([2.0, 4.0, 3.0], dtype=np.float32)
        diff = pix[:, None, :] - PALETTE_RGB[None, :, :]
        dist = np.sum((diff * diff) * weights[None, None, :], axis=2)
        nearest = np.argmin(dist, axis=1)
        arr[opaque, :3] = PALETTE_RGB[nearest].astype(np.uint8)

    # Pad 1px around so exterior silhouette pixels can hold crisp 1px outline without clipping.
    h, w, _ = arr.shape
    padded = np.zeros((h + 2, w + 2, 4), dtype=np.uint8)
    padded[1:-1, 1:-1] = arr
    op = padded[..., 3] > 0
    # Erode 1px (4-connected): interior pixels stay shaded; outer 1px shell becomes crisp dark outline
    # unless it's already a bright crimson slash/spark accent on melee/shoot frames.
    eroded = np.zeros_like(op)
    eroded[1:-1, 1:-1] = op[1:-1, 1:-1] & op[:-2, 1:-1] & op[2:, 1:-1] & op[1:-1, :-2] & op[1:-1, 2:]
    border = op & ~eroded
    # Keep bright crimson/white VFX glints (r > 200 and r - g > 70 or all > 230) intact, ink everything else.
    r = padded[..., 0].astype(np.int32)
    g = padded[..., 1].astype(np.int32)
    b = padded[..., 2].astype(np.int32)
    is_vfx = ((r > 210) & ((r - g) > 80)) | ((r > 235) & (g > 230) & (b > 230))
    # Only darken non-VFX outer border pixels that aren't already dark ink.
    dark_enough = (r < 42) & (g < 42) & (b < 52)
    ink_mask = border & ~is_vfx & ~dark_enough
    # Actually add a clean 1px exterior outline outside non-dark borders instead of eating into hands/feet!
    # Check 4-neighbors of opaque pixels that are transparent:
    dil = np.zeros_like(op)
    dil[1:, :] |= op[:-1, :]
    dil[:-1, :] |= op[1:, :]
    dil[:, 1:] |= op[:, :-1]
    dil[:, :-1] |= op[:, 1:]
    ext_ring = dil & ~op
    # Only put exterior 1px dark outline next to non-dark/non-VFX border pixels where outline was thinned by resize.
    need_ext = np.zeros_like(op)
    need_ext[1:, :] |= ink_mask[:-1, :]
    need_ext[:-1, :] |= ink_mask[1:, :]
    need_ext[:, 1:] |= ink_mask[:, :-1]
    need_ext[:, :-1] |= ink_mask[:, 1:]
    ext_outline = ext_ring & need_ext
    padded[ext_outline, :3] = OUTLINE_RGB
    padded[ext_outline, 3] = 255

    # Tight crop cleanly.
    ys, xs = np.where(padded[..., 3] > 0)
    if len(ys) > 0:
        padded = padded[ys.min() : ys.max() + 1, xs.min() : xs.max() + 1]
    return Image.fromarray(padded, "RGBA")


def scale_pose(crop: np.ndarray, scale: float) -> Image.Image:
    h, w, _ = crop.shape
    nw = max(1, round(w * scale))
    nh = max(1, round(h * scale))
    im = Image.fromarray(crop, "RGBA").resize((nw, nh), Image.BOX)
    return quantize_and_outline(im)


def find_pivot(im: Image.Image, clip_name: str) -> tuple[int, int]:
    """Anti-teleport pivot: upper-torso/head horizontal median X + exact soles Y."""
    arr = np.asarray(im)
    ys, xs = np.where(arr[..., 3] > 0)
    top = int(ys.min())
    bottom = int(ys.max())
    height = max(1, bottom - top + 1)
    py = bottom + 1

    # Anchor X on the upper torso/head core (top 12%..56% of body) so swinging legs,
    # trailing cloaks, or extended slashes NEVER teleport the body centroid left/right!
    if clip_name in ("dash", "air_dash", "death"):
        px = int(round(float(np.median(xs))))
        return px, py
    if clip_name in ("melee", "air_melee"):
        # Exclude wide forward slash arc on the right by using the denser body core (leftmost 65% or median of upper-mid).
        torso_mask = (ys >= top + int(height * 0.14)) & (ys <= top + int(height * 0.52))
        tx = xs[torso_mask]
        if len(tx) > 0:
            # Take 42nd percentile so extended forward sword/arc doesn't pull pivot right.
            px = int(round(float(np.percentile(tx, 42))))
            return px, py
    torso_mask = (ys >= top + int(height * 0.10)) & (ys <= top + int(height * 0.58))
    tx = xs[torso_mask]
    px = int(round(float(np.median(tx)))) if len(tx) > 0 else int(round(float(np.median(xs))))
    return px, py


def build_rim_mask(sheet: Image.Image) -> Image.Image:
    """1 px white outline mask in the lower half of the atlas (cast.gd convention)."""
    arr = np.asarray(sheet)
    opaque = arr[..., 3] > 0
    dilated = opaque.copy()
    for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
        shifted = np.zeros_like(opaque)
        sy0, sy1 = max(0, dy), opaque.shape[0] + min(0, dy)
        sx0, sx1 = max(0, dx), opaque.shape[1] + min(0, dx)
        shifted[sy0:sy1, sx0:sx1] = opaque[sy0 - dy : sy1 - dy, sx0 - dx : sx1 - dx]
        dilated |= shifted
    rim = dilated & ~opaque
    out = np.zeros_like(arr)
    out[rim] = (255, 255, 255, 255)
    return Image.fromarray(out, "RGBA")


def bake_portrait(src_path: Path, dst_path: Path) -> None:
    """Crop/resize the 16:9 Itachi portrait cleanly to 384x225 HD pixel-art UI card."""
    target_w, target_h = 384, 225
    im = Image.open(src_path).convert("RGBA")
    sw, sh = im.size
    target_aspect = target_w / float(target_h)
    src_aspect = sw / float(sh)
    if src_aspect > target_aspect:
        new_w = int(round(sh * target_aspect))
        x0 = (sw - new_w) // 2
        im = im.crop((x0, 0, x0 + new_w, sh))
    elif src_aspect < target_aspect:
        new_h = int(round(sw / target_aspect))
        y0 = max(0, int(round((sh - new_h) * 0.18)))
        im = im.crop((0, y0, sw, y0 + new_h))
    out = im.resize((target_w, target_h), Image.BOX)
    dst_path.parent.mkdir(parents=True, exist_ok=True)
    out.save(dst_path, optimize=True)


def render_prancha(
    baked_clips: dict[str, list[tuple[Image.Image, tuple[int, int]]]],
    dst_path: Path,
) -> None:
    """Render a labelled visual contact sheet (`prancha.png`) of all HD 2.0x clips with ground lines."""
    cell_w = 156
    cell_h = 148
    max_cols = max(len(baked_clips[c]) for c in CLIP_ORDER)
    label_w = 128
    w = label_w + max_cols * cell_w + 24
    h = 56 + len(CLIP_ORDER) * cell_h + 16
    canvas = Image.new("RGBA", (w, h), (18, 16, 26, 255))
    draw = ImageDraw.Draw(canvas)
    draw.text((16, 16), "ITACHI · NEON  —  ATLAS HD 2.0x (111 px head-to-sole, 1 px #0d0a12 outline)", fill=(242, 232, 232, 255))

    for row_idx, cname in enumerate(CLIP_ORDER):
        y0 = 52 + row_idx * cell_h
        ground_y = y0 + cell_h - 16
        draw.line([(label_w, ground_y), (w - 16, ground_y)], fill=(70, 44, 58, 255), width=1)
        draw.text((14, y0 + cell_h // 2 - 6), f"{cname} ({len(baked_clips[cname])})", fill=(230, 88, 98, 255))
        for col_idx, (im, (px, py)) in enumerate(baked_clips[cname]):
            cx = label_w + col_idx * cell_w + cell_w // 2
            dx = cx - px
            dy = ground_y - py
            canvas.paste(im, (dx, dy), im)
            # Mark sole pivot dot
            draw.rectangle([cx - 1, ground_y - 1, cx + 1, ground_y + 1], fill=(255, 220, 120, 255))
    dst_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(dst_path, optimize=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--src", type=Path, default=DEFAULT_SRC, help="Directory containing raw sheets & portrait")
    parser.add_argument("--prancha", type=Path, default=None, help="Optional path to save visual contact sheet PNG")
    args = parser.parse_args()
    src_dir: Path = args.src

    missing = [fn for fn, _, _ in SHEETS if not (src_dir / fn).exists()]
    if not (src_dir / "portrait_raw.png").exists():
        missing.append("portrait_raw.png")
    if missing:
        raise SystemExit(f"Arquivos ausentes em {src_dir}: {', '.join(missing)}")

    OUT.mkdir(parents=True, exist_ok=True)
    UI_OUT.mkdir(parents=True, exist_ok=True)

    raw_clips: dict[str, list[tuple[Image.Image, tuple[int, int]]]] = {}

    for filename, row_specs, scale_rule in SHEETS:
        rgb = np.asarray(Image.open(src_dir / filename).convert("RGB"))
        rgba = remove_backdrop(rgb)
        top, bot = split_4x2_sheet(rgba, filename)
        all_raw = top + bot
        heights = [f.shape[0] for f in all_raw]

        rule_kind = scale_rule[0]
        if rule_kind == "median":
            scale = scale_rule[1] / float(np.median(heights))
        elif rule_kind == "frame":
            scale = scale_rule[2] / float(heights[scale_rule[1]])
        elif rule_kind == "row_median":
            row_h = [f.shape[0] for f in (top if scale_rule[1] == 0 else bot)]
            scale = scale_rule[2] / float(np.median(row_h))
        else:
            raise ValueError(f"Unknown scale rule: {scale_rule}")

        print(f"{filename:26s} raw_h={heights} scale={scale:.4f}")
        for row_idx, cname in row_specs:
            src_row = top if row_idx == 0 else bot
            entries: list[tuple[Image.Image, tuple[int, int]]] = []
            base_cname = cname.removesuffix("_a").removesuffix("_b")
            for raw in src_row:
                im = scale_pose(raw, scale)
                piv = find_pivot(im, base_cname)
                entries.append((im, piv))
            raw_clips[cname] = entries

    # Merge 8-frame clips
    baked_clips: dict[str, list[tuple[Image.Image, tuple[int, int]]]] = {}
    for cname in CLIP_ORDER:
        if cname in ("idle", "walk", "ult"):
            baked_clips[cname] = raw_clips[f"{cname}_a"] + raw_clips[f"{cname}_b"]
        else:
            baked_clips[cname] = raw_clips[cname]
        sizes = [(im.width, im.height) for im, _ in baked_clips[cname]]
        print(f"  -> {cname:12s}: {len(baked_clips[cname])} frames {sizes}")

    # Anti-teleport check on idle and walk right during baking
    for check_clip in ("idle", "walk"):
        pts = []
        for im, (px, py) in baked_clips[check_clip]:
            arr = np.asarray(im)
            ys, xs = np.where(arr[..., 3] > 16)
            cx = (float(np.mean(xs)) - px) / 2.0
            cy = (float(np.mean(ys)) - py) / 2.0
            pts.append((cx, cy))
        max_jump = 0.0
        for i in range(len(pts)):
            a, b = pts[i], pts[(i + 1) % len(pts)]
            d = ((a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2) ** 0.5
            max_jump = max(max_jump, d)
        print(f"  [anti-teleport] {check_clip}: max_jump={max_jump:.2f}u (limit <= 7.5u)")

    # Pack rows cleanly into top half RGBA + bottom half 1px white rim mask
    max_row_w = 0
    total_h = PADDING
    row_dims: dict[str, tuple[int, int]] = {}
    for cname in CLIP_ORDER:
        entries = baked_clips[cname]
        rw = PADDING + sum(im.width + PADDING for im, _ in entries)
        rh = max(im.height for im, _ in entries)
        row_dims[cname] = (rw, rh)
        max_row_w = max(max_row_w, rw)
        total_h += rh + PADDING

    top_half = Image.new("RGBA", (max_row_w, total_h), (0, 0, 0, 0))
    atlas_clips: dict[str, list[list[int]]] = {}
    y = PADDING
    for cname in CLIP_ORDER:
        x = PADDING
        atlas_clips[cname] = []
        for im, (px, py) in baked_clips[cname]:
            top_half.paste(im, (x, y))
            atlas_clips[cname].append([x, y, im.width, im.height, px, py])
            x += im.width + PADDING
        y += row_dims[cname][1] + PADDING

    rim_half = build_rim_mask(top_half)
    atlas_img = Image.new("RGBA", (max_row_w, total_h * 2), (0, 0, 0, 0))
    atlas_img.paste(top_half, (0, 0))
    atlas_img.paste(rim_half, (0, total_h))
    atlas_img.save(OUT / "cast.png", optimize=True)

    bake_portrait(src_dir / "portrait_raw.png", UI_OUT / "itachi.png")

    lines = [
        "extends RefCounted",
        "",
        "## Baked by tools/itachi_neon_cast.py for Itachi · Neon (HD 2.0x pixel art, 111 px head-to-sole).",
        "## Frame format: [x, y, width, height, pivot_x, pivot_y] at 2.0x density.",
        "const CLIPS := {",
    ]
    for cname in CLIP_ORDER:
        lines.append(f'\t"{cname}": {atlas_clips[cname]},')
    lines.append("}")
    lines.append("")
    (OUT / "atlas.gd").write_text("\n".join(lines), encoding="utf-8")

    if args.prancha is not None:
        render_prancha(baked_clips, args.prancha)
        print(f"Saved visual contact sheet: {args.prancha}")

    total_frames = sum(len(v) for v in atlas_clips.values())
    print(
        f"Baked Itachi · Neon ({len(CLIP_ORDER)} clips, {total_frames} frames) into "
        f"{OUT / 'cast.png'} ({atlas_img.size}), {OUT / 'atlas.gd'}, and {UI_OUT / 'itachi.png'}."
    )


if __name__ == "__main__":
    main()
