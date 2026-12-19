#!/usr/bin/env python3
"""Bake Sol (Eclipse Dourado · Castanho-Âmbar Quente) animations into game/dev/sol/.

Reads the 9 base animation sprite sheets + portrait and the 5 directional/crouch-walk
sheets (all re-proportioned to Mizu's 111 px compact build, broader torso/arms, shorter legs,
with the official Option D sharp-jawline Castanho-Âmbar Quente face) from:
    /home/isa/Pictures/the-last-arrow-previas/sol-lol/sol-oficial-D-tla-1/

Pipeline:
1. Removes the solid magenta (#FF00FF) backdrop cleanly via border flood-fill,
   enclosed pure-magenta hole clearing, 2-pass adjacent fringe stripping, and
   warm golden despill on any remaining pink backdrop-bleed on glowing solar energy.
2. Extracts frames via 2D connected components (handling horizontal X-projection
   overlaps between adjacent bows/scarves/feet cleanly, and automatically severing
   narrow 2D bridges such as an arrow tip touching the next frame's elbow).
3. Normalizes every sheet to Mizu's 2x HD pixel-art standing height
   (TARGET_IDLE_H = 111 px) using per-sheet standing reference frames so crouch,
   dash, death, and raised-bow poses keep true body proportions.
4. Packs game/dev/sol/cast.png (top half RGBA + bottom half 1 px white rim mask),
   writes game/dev/sol/atlas.gd, and saves the 384x225 portrait to
   game/dev/sol/ui/sol.png.
"""

from __future__ import annotations

import argparse
import collections
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_SRC = Path("/home/isa/Pictures/the-last-arrow-previas/sol-lol/sol-oficial-D-tla-1")
DEFAULT_EXTRA_SRC = Path("/home/isa/Pictures/the-last-arrow-previas/sol-lol/sol-oficial-D-tla-1")
OUT = ROOT / "game" / "dev" / "sol"
UI_OUT = OUT / "ui"

# Target standing height in sprite texels (2x HD pixel art), matching Mizu (111 px)
# per Isa's visual proportion request (same height, wider torso/arms, shorter legs).
TARGET_IDLE_H = 111
SCALE_RATIO = TARGET_IDLE_H / 111.0
PADDING = 4


def _scaled(px: int) -> int:
    return int(round(px * SCALE_RATIO))


# Sheet specification:
# (filename, total_frames, [(clip_name, start_idx, end_idx_exclusive), ...], scale_rule)
SHEETS = [
    ("sheet_idle.png", 4, [("idle", 0, 4)], ("per_frame_exact", TARGET_IDLE_H)),
    ("sheet_walk.png", 6, [("walk", 0, 6)], ("walk_equalized", TARGET_IDLE_H)),
    ("sheet_jump_fall.png", 5, [("jump", 0, 3), ("fall", 3, 5)], ("head_match",)),
    ("sheet_crouch_wall.png", 4, [("crouch", 0, 2), ("wall", 2, 4)], ("frame", 2, TARGET_IDLE_H)),
    ("sheet_aim.png", 4, [("aim", 0, 4)], ("head_match_max",)),
    ("sheet_aim_high.png", 4, [("aim_high", 0, 4)], ("head_match_max",)),
    ("sheet_aim_up.png", 4, [("aim_up", 0, 4)], ("head_match_max",)),
    ("sheet_aim_low.png", 4, [("aim_low", 0, 4)], ("head_match_max",)),
    ("sheet_aim_down.png", 4, [("aim_down", 0, 4)], ("head_match_max",)),
    ("sheet_shoot.png", 4, [("shoot", 0, 4)], ("frame", 3, TARGET_IDLE_H)),
    ("sheet_shoot_high.png", 4, [("shoot_high", 0, 4)], ("frame", 3, TARGET_IDLE_H)),
    ("sheet_shoot_up.png", 4, [("shoot_up", 0, 4)], ("frame", 3, TARGET_IDLE_H)),
    ("sheet_shoot_low.png", 4, [("shoot_low", 0, 4)], ("frame", 3, TARGET_IDLE_H)),
    ("sheet_shoot_down.png", 4, [("shoot_down", 0, 4)], ("frame", 3, TARGET_IDLE_H)),
    ("sheet_dash.png", 4, [("dash", 0, 4)], ("frame", 0, _scaled(88))),
    ("sheet_melee.png", 4, [("melee", 0, 4)], ("frame", 3, _scaled(108))),
    ("sheet_death.png", 4, [("death", 0, 4)], ("frame", 0, TARGET_IDLE_H)),
]

EXTRA_SHEETS = [
    ("crouch_walk_agil.png", 4, [("crouch_walk", 0, 4)], ("frame", 0, _scaled(96))),
    ("dash_up_impulso.png", 4, [("dash_up", 0, 4)], ("frame", 3, _scaled(114))),
    ("dash_diag_up.png", 4, [("dash_diag_up", 0, 4)], ("frame", 3, _scaled(114))),
    ("dash_diag_down.png", 4, [("dash_diag_down", 0, 4)], ("frame", 0, _scaled(112))),
    ("dash_down_meteoro.png", 4, [("dash_down", 0, 4)], ("frame", 2, _scaled(118))),
]

CLIP_ORDER = [
    "idle",
    "walk",
    "jump",
    "fall",
    "crouch",
    "crouch_walk",
    "wall",
    "aim",
    "aim_high",
    "aim_up",
    "aim_low",
    "aim_down",
    "shoot",
    "shoot_high",
    "shoot_up",
    "shoot_low",
    "shoot_down",
    "dash",
    "dash_up",
    "dash_diag_up",
    "dash_diag_down",
    "dash_down",
    "melee",
    "death",
]


def is_magenta(r: np.ndarray, g: np.ndarray, b: np.ndarray, strict: bool = True) -> np.ndarray:
    if strict:
        return ((r - g) > 65) & ((b - g) > 65) & (np.abs(r - b) < 95) & (g < 140)
    return ((r - g) > 35) & ((b - g) > 35) & (np.abs(r - b) < 110) & (g < 175)


def remove_backdrop(rgb: np.ndarray) -> np.ndarray:
    """Flood-fill exterior magenta, clear enclosed magenta pockets, strip fringe, despill pink glow."""
    h, w, _ = rgb.shape
    arr = rgb.astype(np.int32)
    r, g, b = arr[..., 0], arr[..., 1], arr[..., 2]
    cand = is_magenta(r, g, b, strict=True)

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

    # Clear enclosed magenta pockets (inside bow curves, between bowstring and body, between legs).
    pure_magenta = (r > 205) & (b > 205) & (g < 85)
    bg |= pure_magenta

    # Clear 2 passes of soft magenta fringe strictly adjacent to cleared background.
    fringe_cand = is_magenta(r, g, b, strict=False)
    for _ in range(2):
        adj = np.zeros_like(bg)
        adj[1:, :] |= bg[:-1, :]
        adj[:-1, :] |= bg[1:, :]
        adj[:, 1:] |= bg[:, :-1]
        adj[:, :-1] |= bg[:, 1:]
        bg |= adj & fringe_cand

    clean_rgb = rgb.copy()
    # Despill any remaining pink/magenta backdrop bleed on glowing solar energy (bow/arrow glow).
    # Sol's palette has zero blue/magenta (warm gold, ivory, sand, bronze, terracotta, obsidian).
    pink_spill = (~bg) & (r > 155) & (b > g + 12) & (r > g + 20)
    if pink_spill.any():
        pr = arr[pink_spill, 0]
        pg = arr[pink_spill, 1]
        # Remap magenta-tainted glow smoothly into warm golden solar light.
        new_g = np.clip((pr * 0.82 + pg * 0.18).astype(np.int32), pg, 250)
        new_b = np.clip((pg * 0.42).astype(np.int32), 20, 125)
        clean_rgb[pink_spill, 1] = new_g.astype(np.uint8)
        clean_rgb[pink_spill, 2] = new_b.astype(np.uint8)

    alpha = np.where(bg, 0, 255).astype(np.uint8)
    out = np.dstack([clean_rgb, alpha])
    out[bg, :3] = 0
    return out


def _label_components(mask: np.ndarray) -> tuple[np.ndarray, list[dict]]:
    """Fast 8-connected component labeling using numpy-assisted BFS."""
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


def _split_merged_body(
    rgba: np.ndarray, mask: np.ndarray, num_parts: int
) -> list[np.ndarray]:
    """Sever a 2D-touching multi-frame blob (e.g. arrow tip touching next elbow) at its narrowest bridges."""
    ys, xs = np.where(mask)
    x_min, x_max = int(xs.min()), int(xs.max()) + 1
    span = x_max - x_min
    slot = span / float(num_parts)
    col_counts = mask.sum(axis=0)

    cuts = [x_min]
    for i in range(1, num_parts):
        expected = x_min + slot * i
        lo = max(cuts[-1] + 24, int(round(expected - slot * 0.15)))
        hi = min(x_max - 24, int(round(expected + slot * 0.15)))
        window = col_counts[lo:hi]
        min_val = int(window.min())
        idxs = np.where(window == min_val)[0]
        cut = lo + int(idxs[len(idxs) // 2])
        cuts.append(cut)
    cuts.append(x_max)

    parts: list[np.ndarray] = []
    for i in range(num_parts):
        part = np.zeros_like(mask)
        part[:, cuts[i] : cuts[i + 1]] = mask[:, cuts[i] : cuts[i + 1]]
        parts.append(part)
    return parts


def split_frames(rgba: np.ndarray, count: int, name: str) -> list[np.ndarray]:
    """Extract exactly `count` frames via 2D connected components (no X-overlap bow clipping)."""
    mask = rgba[..., 3] > 0
    labels, comps = _label_components(mask)
    assert comps, f"{name}: no opaque pixels"

    # Identify major body blobs (at least 18% of the largest component's area).
    max_area = max(c["area"] for c in comps)
    major = [c for c in comps if c["area"] >= max_area * 0.18]
    major.sort(key=lambda c: c["cx"])

    body_masks: list[np.ndarray] = []
    if len(major) == count:
        body_masks = [labels == c["id"] for c in major]
    elif len(major) < count:
        # One or more adjacent frames physically touch (e.g. arrow tip touching elbow).
        # Determine how many frames are merged inside each wide blob.
        min_w = min(c["bbox"][2] - c["bbox"][0] for c in major)
        splits_needed = count - len(major)
        # Allocate extra splits to the widest blobs proportionally.
        parts_per = [1] * len(major)
        for _ in range(splits_needed):
            idx = max(
                range(len(major)),
                key=lambda i: (major[i]["bbox"][2] - major[i]["bbox"][0]) / float(parts_per[i]),
            )
            parts_per[idx] += 1
        for c, n_parts in zip(major, parts_per):
            bm = labels == c["id"]
            if n_parts == 1:
                body_masks.append(bm)
            else:
                body_masks.extend(_split_merged_body(rgba, bm, n_parts))
    else:
        # More major components than expected (e.g. a detached large bow/slash arc).
        # Take the `count` largest by area sorted left-to-right; remaining attach by 2D distance below.
        major = sorted(comps, key=lambda c: -c["area"])[:count]
        major.sort(key=lambda c: c["cx"])
        body_masks = [labels == c["id"] for c in major]

    assert len(body_masks) == count, f"{name}: expected {count} bodies, got {len(body_masks)}"

    # Assign all leftover small islands (detached bowstrings, sparks, floating motes)
    # to the closest main body in 2D Euclidean distance.
    used_mask = np.zeros_like(mask)
    for bm in body_masks:
        used_mask |= bm
    leftover = mask & ~used_mask

    # Precompute subsampled boundary points of each body for fast exact 2D distance.
    body_pts: list[np.ndarray] = []
    for bm in body_masks:
        bys, bxs = np.where(bm)
        step = max(1, len(bys) // 400)
        body_pts.append(np.stack([bxs[::step], bys[::step]], axis=1).astype(np.float32))

    if leftover.any():
        _, small_comps = _label_components(leftover)
        small_labels, _ = _label_components(leftover)
        for sc in small_comps:
            if sc["area"] <= 2:
                # Ignore 1-2 px stray dust specks far from sprites.
                pass
            pt = np.array([sc["cx"], sc["cy"]], dtype=np.float32)
            dists = [float(np.min(np.sum((pts - pt) ** 2, axis=1))) for pts in body_pts]
            nearest = int(np.argmin(dists))
            # Only attach specks reasonably close to the character (< 95 px away).
            if dists[nearest] <= 95.0 * 95.0:
                body_masks[nearest] |= small_labels == sc["id"]

    # Sort final body masks left-to-right by X centroid and crop each tightly.
    body_masks.sort(key=lambda bm: float(np.mean(np.where(bm)[1])))
    frames: list[np.ndarray] = []
    for idx, bm in enumerate(body_masks):
        ys, xs = np.where(bm)
        assert len(ys) > 0, f"{name}: empty frame #{idx}"
        y0, y1 = int(ys.min()), int(ys.max()) + 1
        x0, x1 = int(xs.min()), int(xs.max()) + 1
        crop = rgba[y0:y1, x0:x1].copy()
        crop[~bm[y0:y1, x0:x1]] = 0
        frames.append(crop)
    return frames


def measure_hood_top_to_feet(rgba: np.ndarray) -> float:
    """Measure real body height (hood top to soles), ignoring thin bow/arrow tips above the head."""
    mask = rgba[..., 3] > 128
    h, w = mask.shape
    ys, xs = np.where(mask)
    if len(ys) == 0:
        return float(h)
    y_bot = int(ys.max())
    mid_mask = (ys >= int(h * 0.35)) & (ys <= int(h * 0.78))
    cx = float(np.median(xs[mid_mask])) if mid_mask.any() else float(np.median(xs))
    band_lo = max(0, int(cx - w * 0.28))
    band_hi = min(w, int(cx + w * 0.28))
    min_run = max(10, int(w * 0.08))
    y_head = int(ys.min())
    for y in range(int(ys.min()), y_bot):
        row = mask[y, band_lo:band_hi]
        if int(row.sum()) >= min_run:
            y_head = y
            break
    return float(max(1, y_bot - y_head + 1))


def measure_head_width(rgba: np.ndarray) -> float:
    """Measure solid hood/head width (6%..22% below top) to lock crouch/crouch_walk 1:1 with idle."""
    mask = rgba[..., 3] > 128
    ys, xs = np.where(mask)
    if len(ys) == 0:
        return 1.0
    h = rgba.shape[0]
    y_top = int(ys.min())
    band = mask[y_top + max(1, int(h * 0.06)) : y_top + max(2, int(h * 0.22)), :]
    widths = []
    for r in range(band.shape[0]):
        row = band[r]
        in_r, s, best = False, 0, 0
        for x in range(len(row)):
            if row[x]:
                if not in_r:
                    s, in_r = x, True
            elif in_r:
                best = max(best, x - s)
                in_r = False
        if in_r:
            best = max(best, len(row) - s)
        if best > 0:
            widths.append(best)
    return float(np.median(widths)) if widths else 1.0


def compute_frame_scales(
    raw_frames: list[np.ndarray], rule: tuple, idle_scale: float, ref_head_w: float
) -> list[float]:
    """Compute per-frame anatomical scale-lock factors so Sol never changes size across actions."""
    kind = rule[0]
    heights = [float(f.shape[0]) for f in raw_frames]
    if kind == "per_frame_exact":
        return [rule[1] / h for h in heights]
    if kind == "walk_equalized":
        max_h = max(heights)
        base_sc = rule[1] / max_h
        return [
            base_sc if (h / max_h) >= 0.965 else (rule[1] * 0.972) / h
            for h in heights
        ]
    if kind == "body_height":
        bhs = [measure_hood_top_to_feet(f) for f in raw_frames]
        # Use median body height across the sheet if all frames are standing-scale,
        # or per-frame body height clamped gently to prevent sudden height spikes on crouch-aim f0
        med_bh = float(np.median(bhs))
        return [rule[1] / max(bh, med_bh * 0.88) for bh in bhs]
    if kind == "head_match":
        hws = [measure_head_width(f) for f in raw_frames]
        sc = ref_head_w / float(np.median(hws))
        return [sc] * len(raw_frames)
    if kind == "head_match_max":
        # Lock sheet scale to the widest unobstructed hood/head frame (immune to overhead bow/arrow tips).
        hws = [measure_head_width(f) for f in raw_frames]
        sc = ref_head_w / float(max(hws))
        return [sc] * len(raw_frames)
    if kind == "median":
        sc = rule[1] / float(np.median(heights))
        return [sc] * len(raw_frames)
    if kind == "frame":
        sc = rule[2] / heights[rule[1]]
        return [sc] * len(raw_frames)
    if kind == "max":
        sc = rule[2] / max(heights[i] for i in rule[1])
        return [sc] * len(raw_frames)
    if kind == "idle_ratio":
        return [idle_scale] * len(raw_frames)
    raise ValueError(f"Unknown scale rule: {rule}")


def scale_pose(crop: np.ndarray, scale: float) -> Image.Image:
    h, w, _ = crop.shape
    nw = max(1, round(w * scale))
    nh = max(1, round(h * scale))
    im = Image.fromarray(crop, "RGBA").resize((nw, nh), Image.BOX)
    arr = np.asarray(im).copy()
    mask = arr[..., 3] >= 128
    arr[..., 3] = np.where(mask, 255, 0)
    arr[~mask, :3] = 0
    ys, xs = np.where(arr[..., 3] > 0)
    if len(ys) > 0:
        arr = arr[ys.min() : ys.max() + 1, xs.min() : xs.max() + 1]
    return Image.fromarray(arr, "RGBA")


def find_pivot(im: Image.Image, clip_name: str) -> tuple[int, int]:
    """Compute soles pivot (x, bottom_y) anchored by torso/head median (anti-teleport rule)."""
    arr = np.asarray(im)
    ys, xs = np.where(arr[..., 3] > 0)
    top = int(ys.min())
    bottom = int(ys.max())
    py = bottom + 1
    if clip_name.startswith("dash"):
        px = int(round(float(np.median(xs))))
        return px, py
    if clip_name in ("idle", "walk", "crouch", "crouch_walk", "jump", "fall"):
        # Anchor X on the upper torso/head band to prevent foot-to-foot lateral jitter.
        torso_xs = xs[ys <= top + max(4, int((bottom - top) * 0.58))]
        if len(torso_xs) > 0:
            return int(round(float(np.median(torso_xs)))), py
    foot_band = xs[ys >= bottom - max(2, int(im.height * 0.14))]
    px = int(round((int(foot_band.min()) + int(foot_band.max())) * 0.5))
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
    """Crop/resize the 16:9 Sol portrait cleanly to 384x225 (crisp pixel art)."""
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
        y0 = max(0, int(round((sh - new_h) * 0.25)))
        im = im.crop((0, y0, sw, y0 + new_h))
    out = im.resize((target_w, target_h), Image.BOX)
    dst_path.parent.mkdir(parents=True, exist_ok=True)
    out.save(dst_path, optimize=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--src",
        type=Path,
        default=DEFAULT_SRC,
        help="Directory with the 9 base sheets + retrato_sol.png",
    )
    parser.add_argument(
        "--extra-src",
        type=Path,
        default=DEFAULT_EXTRA_SRC,
        help="Directory with crouch_walk and directional dash sheets",
    )
    args = parser.parse_args()
    src_dir: Path = args.src
    extra_dir: Path = args.extra_src

    missing = [str(src_dir / fn) for fn, _, _, _ in SHEETS if not (src_dir / fn).exists()]
    if not (src_dir / "retrato_sol.png").exists():
        missing.append(str(src_dir / "retrato_sol.png"))
    missing.extend(
        str(extra_dir / fn) for fn, _, _, _ in EXTRA_SHEETS if not (extra_dir / fn).exists()
    )
    if missing:
        raise SystemExit(f"Arquivos ausentes: {', '.join(missing)}")

    OUT.mkdir(parents=True, exist_ok=True)
    UI_OUT.mkdir(parents=True, exist_ok=True)

    baked_clips: dict[str, list[tuple[Image.Image, tuple[int, int]]]] = {}
    idle_scale = 1.0
    ref_head_w = 29.0

    all_sheets = [(src_dir, *spec) for spec in SHEETS] + [
        (extra_dir, *spec) for spec in EXTRA_SHEETS
    ]
    for folder, filename, count, ranges, scale_rule in all_sheets:
        rgb = np.asarray(Image.open(folder / filename).convert("RGB"))
        rgba = remove_backdrop(rgb)
        raw_frames = split_frames(rgba, count, filename)
        scales = compute_frame_scales(raw_frames, scale_rule, idle_scale, ref_head_w)
        if filename == "sheet_idle.png":
            idle_scale = float(np.median(scales))

        raw_hs = [f.shape[0] for f in raw_frames]
        print(f"{filename:24s} count={count} raw_h={raw_hs} scale={np.median(scales):.4f}")
        for clip_name, start, end in ranges:
            entries: list[tuple[Image.Image, tuple[int, int]]] = []
            for raw, sc in zip(raw_frames[start:end], scales[start:end]):
                im = scale_pose(raw, sc)
                piv = find_pivot(im, clip_name)
                entries.append((im, piv))
            if clip_name == "idle":
                ref_head_w = float(np.median([measure_head_width(np.asarray(im)) for im, _ in entries]))
            baked_clips[clip_name] = entries
            sizes = [(im.width, im.height) for im, _ in entries]
            hws = [round(measure_head_width(np.asarray(im)), 1) for im, _ in entries]
            print(f"  -> {clip_name:14s}: {len(entries)} frames {sizes} head_w={hws}")

    max_row_w = 0
    total_h = PADDING
    row_dims: dict[str, tuple[int, int]] = {}
    for clip_name in CLIP_ORDER:
        entries = baked_clips[clip_name]
        rw = PADDING + sum(im.width + PADDING for im, _ in entries)
        rh = max(im.height for im, _ in entries)
        row_dims[clip_name] = (rw, rh)
        max_row_w = max(max_row_w, rw)
        total_h += rh + PADDING

    top_half = Image.new("RGBA", (max_row_w, total_h), (0, 0, 0, 0))
    atlas_clips: dict[str, list[list[int]]] = {}
    y = PADDING
    for clip_name in CLIP_ORDER:
        x = PADDING
        atlas_clips[clip_name] = []
        for im, (px, py) in baked_clips[clip_name]:
            top_half.paste(im, (x, y))
            atlas_clips[clip_name].append([x, y, im.width, im.height, px, py])
            x += im.width + PADDING
        y += row_dims[clip_name][1] + PADDING

    rim_half = build_rim_mask(top_half)
    atlas_img = Image.new("RGBA", (max_row_w, total_h * 2), (0, 0, 0, 0))
    atlas_img.paste(top_half, (0, 0))
    atlas_img.paste(rim_half, (0, total_h))
    atlas_img.save(OUT / "cast.png", optimize=True)

    bake_portrait(src_dir / "retrato_sol.png", UI_OUT / "sol.png")

    lines = [
        "extends RefCounted",
        "",
        "## Baked by tools/sol_cast.py from Sol (Eclipse Dourado · Castanho-Âmbar Quente) animation sheets.",
        "## Frame format: [x, y, width, height, pivot_x, pivot_y] at 2x HD pixel art density.",
        "const CLIPS := {",
    ]
    for clip_name in CLIP_ORDER:
        lines.append(f'\t"{clip_name}": {atlas_clips[clip_name]},')
    lines.append("}")
    lines.append("")
    (OUT / "atlas.gd").write_text("\n".join(lines), encoding="utf-8")

    total_frames = sum(len(v) for v in atlas_clips.values())
    print(
        f"Baked Sol ({len(CLIP_ORDER)} clips, {total_frames} frames) into "
        f"{OUT / 'cast.png'} ({atlas_img.size}), {OUT / 'atlas.gd'}, and {UI_OUT / 'sol.png'}."
    )


if __name__ == "__main__":
    main()
