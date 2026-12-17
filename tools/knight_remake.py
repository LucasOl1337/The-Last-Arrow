#!/usr/bin/env python3
"""Bake remade 4x-density illustrated sprite atlases for Guts, Ferro Negro, and Breu.

Replaces static/disproportionate Guts sprites, removes Ferro Negro's buggy back-sword
and inconsistent melee axe (replacing with his dark-iron greatsword across all poses),
and upgrades Breu from flat vector shapes to high-craft inked dark-fantasy illustration.

All three knights share one unified proportional scale (`BODY_H = 232 px @ density 4.0`,
equivalent to 116 px @ 2.0, matching Storm Dragon and sitting just above Mizu/Vyra).
"""

from __future__ import annotations

from collections import deque
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
OUT_CAST = ROOT / "game" / "dev" / "cast"
OUT_UI = ROOT / "game" / "dev" / "ui"

DENSITY = 4.0
BODY_H = 232.0          # feet-to-head-crown height in atlas px @ 4.0 (== 116 px @ 2.0)
PIXEL_UNIT = 1920.0 / 1152.0  # PixelScreen.UNIT
KNIGHT_REACH = 115.0    # R.HEROES.knight.reach
SHEET_W = 2048
PAD = 4


def key_magenta(im: Image.Image) -> Image.Image:
    """Key out #FF00FF magenta background + interior pockets + JPEG purple halo with despill."""
    rgb = np.asarray(im.convert("RGB"), dtype=np.int16)
    h, w = rgb.shape[:2]
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]

    # Broad magenta candidate connected to outer border
    cand = ((r - g) > 38) & ((b - g) > 38) & (r > 110) & (b > 110)
    bg = np.zeros((h, w), dtype=bool)
    q: deque[tuple[int, int]] = deque()
    for x in range(w):
        if cand[0, x]:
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
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            ny, nx = cy + dy, cx + dx
            if 0 <= ny < h and 0 <= nx < w and not bg[ny, nx] and cand[ny, nx]:
                bg[ny, nx] = True
                q.append((ny, nx))

    # Enclosed interior magenta holes (between legs, cape tatters, crossbow loops, arms)
    strong_mag = ((r - g) > 62) & ((b - g) > 62) & (r > 145) & (b > 145) & (g < 130)
    bg |= strong_mag

    # Peel JPEG-compressed soft magenta/purple fringe touching bg (up to 4 passes)
    fringe = ~bg & ((r - g) > 20) & ((b - g) > 20) & (r > 60) & (b > 60)
    for _ in range(4):
        p = np.pad(bg, 1)
        touch = p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:]
        grow = fringe & touch
        if not grow.any():
            break
        bg |= grow
        fringe &= ~bg

    # Soft alpha ramp + magenta despill on immediate 1-2 px border next to transparent bg
    out_rgb = rgb.astype(np.float32)
    p = np.pad(bg, 1)
    edge1 = (~bg) & (p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:])
    p2 = np.pad(bg | edge1, 1)
    edge2 = (~bg) & (~edge1) & (p2[:-2, 1:-1] | p2[2:, 1:-1] | p2[1:-1, :-2] | p2[1:-1, 2:])
    near_bg = edge1 | edge2

    # Despill any remaining purple/magenta cast on edge pixels (clamp R and B toward neutral dark)
    mag_amt = np.maximum(0.0, np.minimum(out_rgb[..., 0], out_rgb[..., 2]) - out_rgb[..., 1])
    despill = near_bg & (mag_amt > 10.0)
    out_rgb[despill, 0] -= mag_amt[despill] * 0.85
    out_rgb[despill, 2] -= mag_amt[despill] * 0.85

    alpha = np.where(bg, 0.0, 255.0)
    # Feather anti-aliased bright magenta edge pixels so zero bright halo remains
    edge_mag = edge1 & (mag_amt > 18.0)
    alpha[edge_mag] = np.clip(255.0 - mag_amt[edge_mag] * 3.5, 0.0, 255.0)

    rgba = np.zeros((h, w, 4), dtype=np.uint8)
    rgba[..., :3] = np.clip(out_rgb, 0, 255).astype(np.uint8)
    rgba[..., 3] = np.clip(alpha, 0, 255).astype(np.uint8)
    return Image.fromarray(rgba, "RGBA")


def crop_alpha(im: Image.Image, pad: int = 2, thr: int = 24) -> Image.Image:
    im = im.convert("RGBA")
    arr = np.asarray(im)
    ys, xs = np.where(arr[..., 3] > thr)
    if len(xs) == 0:
        return im
    return im.crop((
        max(0, int(xs.min()) - pad),
        max(0, int(ys.min()) - pad),
        min(im.width, int(xs.max()) + pad + 1),
        min(im.height, int(ys.max()) + pad + 1),
    ))


def drop_tiny_specks(im: Image.Image, min_pixels: int = 35) -> Image.Image:
    """Remove isolated JPEG dust specks while keeping sparks, halos, and arrows."""
    arr = np.array(im.convert("RGBA"))
    solid = arr[..., 3] > 24
    h, w = solid.shape
    seen = np.zeros_like(solid)
    for py, px in np.argwhere(solid):
        if seen[py, px]:
            continue
        q = deque([(int(py), int(px))])
        seen[py, px] = True
        pts = []
        while q:
            cy, cx = q.popleft()
            pts.append((cy, cx))
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    ny, nx = cy + dy, cx + dx
                    if 0 <= ny < h and 0 <= nx < w and solid[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        q.append((ny, nx))
        if len(pts) < min_pixels:
            for cy, cx in pts:
                arr[cy, cx, 3] = 0
    return crop_alpha(Image.fromarray(arr, "RGBA"), pad=2)


def extract_sheet_rows(path: Path, counts: list[int]) -> list[list[Image.Image]]:
    """Extract poses by 2D connected components so neighbor weapons/limbs NEVER bleed across poses.

    Each pose has one large main body component; small detached parts (floating halos, muzzle flashes,
    sparks) are assigned to whichever main body component is closest in Euclidean distance, while any
    component belonging to another pose is strictly excluded.
    """
    rgba_im = key_magenta(Image.open(path))
    arr = np.asarray(rgba_im)
    h, w = arr.shape[:2]
    fg = arr[..., 3] > 28
    total_expected = sum(counts)

    # Label all 8-connected components on full resolution
    labels = np.zeros((h, w), dtype=np.int32)
    comps: list[tuple[int, int, int, int, int, int]] = []  # (area, cid, x0, y0, x1, y1)
    cid = 0
    # Fast BFS via numpy-indexed coordinates
    ys_fg, xs_fg = np.nonzero(fg)
    # Downsample by 2x for fast CC labeling, then map back cleanly? No, 1344x756 is small (~1M px),
    # let's use scipy.ndimage if available, else fast 2x downsampled CC with 1px dilation check.
    try:
        from scipy import ndimage
        labels, num = ndimage.label(fg, structure=np.ones((3, 3), dtype=int))
        slices = ndimage.find_objects(labels)
        for i, sl in enumerate(slices, start=1):
            if sl is None:
                continue
            sub_m = labels[sl] == i
            area = int(sub_m.sum())
            if area < 12:
                continue
            y0, y1 = sl[0].start, sl[0].stop
            x0, x1 = sl[1].start, sl[1].stop
            comps.append((area, i, x0, y0, x1, y1))
    except ImportError:
        # Pure numpy/python 2x grid BFS (takes <0.15s on 1344x756)
        s = 2
        sh, sw = (h + s - 1) // s, (w + s - 1) // s
        small = fg[:sh * s, :sw * s]
        # Pad if needed
        pad_h, pad_w = sh * s - h, sw * s - w
        if pad_h or pad_w:
            small = np.pad(fg, ((0, pad_h), (0, pad_w)))
        small = small.reshape(sh, s, sw, s).any(axis=(1, 3))
        slabels = np.zeros((sh, sw), dtype=np.int32)
        for py in range(sh):
            for px in range(sw):
                if small[py, px] and slabels[py, px] == 0:
                    cid += 1
                    q = deque([(py, px)])
                    slabels[py, px] = cid
                    pts = []
                    while q:
                        cy, cx = q.popleft()
                        pts.append((cy, cx))
                        for dy in (-1, 0, 1):
                            for dx in (-1, 0, 1):
                                ny, nx = cy + dy, cx + dx
                                if 0 <= ny < sh and 0 <= nx < sw and small[ny, nx] and slabels[ny, nx] == 0:
                                    slabels[ny, nx] = cid
                                    q.append((ny, nx))
                    if len(pts) >= 4:
                        xs_p = [p[1] for p in pts]
                        ys_p = [p[0] for p in pts]
                        comps.append((len(pts) * s * s, cid, min(xs_p) * s, min(ys_p) * s,
                                      min(w, (max(xs_p) + 1) * s), min(h, (max(ys_p) + 1) * s)))
        labels = np.repeat(np.repeat(slabels, s, axis=0), s, axis=1)[:h, :w]

    # Pick the `total_expected` largest components as the main character bodies
    comps.sort(key=lambda c: c[0], reverse=True)
    bodies = comps[:total_expected]
    extras = comps[total_expected:]
    assert len(bodies) == total_expected, f"{path.name}: expected {total_expected} bodies, got {len(bodies)}"

    # Sort bodies into rows by vertical center, then left-to-right within each row
    bodies.sort(key=lambda c: 0.5 * (c[3] + c[5]))
    rows_bodies: list[list[tuple[int, int, int, int, int, int]]] = []
    idx = 0
    for count in counts:
        row = sorted(bodies[idx:idx + count], key=lambda c: 0.5 * (c[2] + c[4]))
        rows_bodies.append(row)
        idx += count

    # Precompute body anchor points (sampled foreground pixels per body) for exact nearest-body distance
    body_cids = [b[1] for row in rows_bodies for b in row]
    body_samples: dict[int, np.ndarray] = {}
    for _, bcid, x0, y0, x1, y1 in (b for row in rows_bodies for b in row):
        by, bx = np.nonzero(labels[y0:y1, x0:x1] == bcid)
        step = max(1, len(by) // 400)
        body_samples[bcid] = np.column_stack([bx[::step] + x0, by[::step] + y0]).astype(np.float32)

    # Assign small detached fragments (halos, muzzle flashes, sparks) ONLY to their truly nearest body
    # if within 48 px of that body's pixels and not too huge.
    owner_map: dict[int, set[int]] = {bcid: {bcid} for bcid in body_cids}
    for area, ecid, x0, y0, x1, y1 in extras:
        if area < 20:
            continue
        ecx = 0.5 * (x0 + x1)
        ecy = 0.5 * (y0 + y1)
        best_bcid = None
        best_dist = 1e9
        for bcid, pts in body_samples.items():
            d2 = np.min((pts[:, 0] - ecx) ** 2 + (pts[:, 1] - ecy) ** 2)
            if d2 < best_dist:
                best_dist = d2
                best_bcid = bcid
        # Attach halo/muzzle flash/sparks within 56 px of the body silhouette
        if best_bcid is not None and math.sqrt(best_dist) <= 56.0:
            owner_map[best_bcid].add(ecid)

    rows_out: list[list[Image.Image]] = []
    for row in rows_bodies:
        row_imgs = []
        for _, bcid, _, _, _, _ in row:
            keep_ids = owner_map[bcid]
            mask = np.isin(labels, list(keep_ids))
            ys_m, xs_m = np.nonzero(mask)
            px0, py0 = max(0, int(xs_m.min()) - 2), max(0, int(ys_m.min()) - 2)
            px1, py1 = min(w, int(xs_m.max()) + 3), min(h, int(ys_m.max()) + 3)
            sub = arr[py0:py1, px0:px1].copy()
            sub_mask = mask[py0:py1, px0:px1]
            # Keep only pixels belonging to this pose (or anti-aliased 1px halo directly around it)
            sub[~sub_mask, 3] = 0
            row_imgs.append(crop_alpha(Image.fromarray(sub, "RGBA"), pad=2))
        rows_out.append(row_imgs)
    return rows_out


def split_rgba_row_cc(im: Image.Image, expected: int = 4, alpha_thr: int = 24) -> list[Image.Image]:
    """Separate poses in a native RGBA horizontal sheet (used for Guts wall/death/aim_up)."""
    im = im.convert("RGBA")
    arr = np.array(im)
    h, w, _ = arr.shape
    s = 4
    small = np.array(im.resize((w // s, h // s), Image.Resampling.BILINEAR))[:, :, 3] > alpha_thr
    sh, sw = small.shape
    labels = np.zeros((sh, sw), dtype=np.int32)
    comps = []
    cid = 0
    for y in range(sh):
        for x in range(sw):
            if small[y, x] and labels[y, x] == 0:
                cid += 1
                q = deque([(y, x)])
                labels[y, x] = cid
                pts = []
                while q:
                    cy, cx = q.popleft()
                    pts.append((cy, cx))
                    for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, 1), (-1, 1), (1, -1)):
                        ny, nx = cy + dy, cx + dx
                        if 0 <= ny < sh and 0 <= nx < sw and small[ny, nx] and labels[ny, nx] == 0:
                            labels[ny, nx] = cid
                            q.append((ny, nx))
                if len(pts) > 250:
                    xs = [p[1] for p in pts]
                    ys = [p[0] for p in pts]
                    comps.append((float(np.mean(xs)) * s, cid, min(xs) * s, min(ys) * s, (max(xs) + 1) * s, (max(ys) + 1) * s))
    comps.sort(key=lambda c: c[0])
    assert len(comps) == expected, f"Expected {expected}, found {len(comps)}"
    lbl_full = np.array(Image.fromarray(labels.astype(np.uint8)).resize((w, h), Image.Resampling.NEAREST))
    other_all = {c[1] for c in comps}
    poses = []
    for _, cid, x0, y0, x1, y1 in comps:
        px0, py0 = max(0, x0 - 16), max(0, y0 - 16)
        px1, py1 = min(w, x1 + 16), min(h, y1 + 16)
        sub = arr[py0:py1, px0:px1].copy()
        sub_lbl = lbl_full[py0:py1, px0:px1]
        for oc in other_all - {cid}:
            sub[sub_lbl == oc, 3] = 0
        poses.append(crop_alpha(Image.fromarray(sub, "RGBA"), pad=2))
    return poses


def scale_by(im: Image.Image, factor: float) -> Image.Image:
    nw = max(1, int(round(im.width * factor)))
    nh = max(1, int(round(im.height * factor)))
    return crop_alpha(im.resize((nw, nh), Image.Resampling.LANCZOS), pad=2)


def deform(im: Image.Image, sx: float = 1.0, sy: float = 1.0, angle: float = 0.0) -> Image.Image:
    w = max(1, int(round(im.width * sx)))
    h = max(1, int(round(im.height * sy)))
    out = im.resize((w, h), Image.Resampling.LANCZOS)
    if abs(angle) > 0.05:
        out = out.rotate(angle, resample=Image.Resampling.BICUBIC, expand=True)
    return crop_alpha(out, pad=2)


def cape_wave(im: Image.Image, sway: float, breath: float = 0.0, tail_x_frac: float = 0.45) -> Image.Image:
    """Subtle organic cloth-ripple & breath warp anchored cleanly at the planted soles."""
    pad = 12
    c = Image.new("RGBA", (im.width + pad * 2, im.height + pad * 2), (0, 0, 0, 0))
    c.paste(im, (pad, pad))
    a = np.asarray(c)
    h, w = a.shape[:2]
    yy, xx = np.indices((h, w), dtype=np.float32)
    # 0 at soles (bottom), 1 at crown (top)
    v = np.clip((h - pad - yy) / max(1.0, float(im.height)), 0.0, 1.0)
    # 1 on left/trailing cape side, 0 on front torso/sword side
    tail = np.clip((w * tail_x_frac - xx) / max(1.0, w * tail_x_frac), 0.0, 1.0)
    dx = sway * tail * np.sin(v * 5.2 + 0.6)
    dy = breath * v + sway * 0.55 * tail * np.cos(xx / 32.0)
    mx = np.clip(np.rint(xx - dx).astype(int), 0, w - 1)
    my = np.clip(np.rint(yy - dy).astype(int), 0, h - 1)
    return crop_alpha(Image.fromarray(a[my, mx], "RGBA"), pad=2)


def fury_fx(im: Image.Image, aura_color: tuple[float, float, float], intensity: float = 1.0) -> Image.Image:
    """Apply Berserker Fury glowing rim aura + punchy tone shift."""
    im = im.convert("RGBA")
    margin = 10
    canvas = Image.new("RGBA", (im.width + margin * 2, im.height + margin * 2), (0, 0, 0, 0))
    canvas.paste(im, (margin, margin))
    arr = np.array(canvas, dtype=np.float32)
    alpha = arr[..., 3] / 255.0

    mask_img = Image.fromarray((alpha * 255).astype(np.uint8), "L")
    glow = np.array(mask_img.filter(ImageFilter.GaussianBlur(radius=6.0 * intensity)), dtype=np.float32) / 255.0
    aura_a = np.clip((glow - alpha * 0.82) * 1.55 * intensity, 0.0, 0.88)

    rgb = arr[..., :3].copy()
    ar, ag, ab = aura_color
    # Warm/tinted contrast punch on body
    rgb[..., 0] = np.clip(rgb[..., 0] * (1.0 + 0.12 * intensity * (ar / 255.0)) + 6.0 * intensity * (ar / 255.0), 0, 255)
    rgb[..., 1] = np.clip(rgb[..., 1] * (1.0 + 0.06 * intensity * (ag / 255.0) - 0.06 * intensity), 0, 255)
    rgb[..., 2] = np.clip(rgb[..., 2] * (1.0 - 0.10 * intensity), 0, 255)

    aura_rgb = np.zeros_like(rgb)
    aura_rgb[..., 0] = ar
    aura_rgb[..., 1] = ag
    aura_rgb[..., 2] = ab

    out_a = alpha + aura_a * (1.0 - alpha)
    safe_a = np.where(out_a > 1e-4, out_a, 1.0)
    out_rgb = (rgb * alpha[..., None] + aura_rgb * (aura_a * (1.0 - alpha))[..., None]) / safe_a[..., None]

    out = np.zeros_like(arr, dtype=np.uint8)
    out[..., :3] = np.clip(out_rgb, 0, 255).astype(np.uint8)
    out[..., 3] = np.clip(out_a * 255.0, 0, 255).astype(np.uint8)
    return crop_alpha(Image.fromarray(out, "RGBA"), pad=2)


def sole_pivot(im: Image.Image, x_bias: float = 0.5, y_offset: int = 0) -> tuple[int, int]:
    """Compute (pivot_x, pivot_y) anchored cleanly under boots."""
    arr = np.asarray(im.convert("RGBA"))
    a = arr[..., 3]
    ys, xs = np.where(a > 80)
    if len(xs) == 0:
        return im.width // 2, im.height - 1
    y_max = int(ys.max())
    foot_band = ys >= (y_max - max(10, int(im.height * 0.12)))
    fxs = xs[foot_band]
    if len(fxs) > 0:
        px = int(round(float(np.percentile(fxs, 50)) * 0.78 + (im.width * x_bias) * 0.22))
    else:
        px = int(round(im.width * x_bias))
    py = max(1, min(im.height - 1, y_max + y_offset))
    return px, py


def calibrate_melee_reach(im: Image.Image, pivot: tuple[int, int], target_reach_u: float = KNIGHT_REACH) -> tuple[Image.Image, tuple[int, int]]:
    """Ensure melee[0] forward reach (w - pivot_x) matches KNIGHT_REACH within ±3u without distorting body."""
    target_dx = int(round(target_reach_u * DENSITY / PIXEL_UNIT))
    px, py = pivot
    cur_dx = im.width - px
    if abs(cur_dx - target_dx) <= 6:
        return im, (px, py)
    # If slightly wider than target, clamp pivot slightly right (still inside front boot/stance);
    # if slightly narrower, pad transparent margin on the right or add crisp kinetic tip spark so extent matches reach.
    if cur_dx > target_dx:
        shift = min(cur_dx - target_dx, max(0, int(im.width * 0.12)))
        px += shift
        cur_dx = im.width - px
        if cur_dx > target_dx + 6:
            # Trim rightmost excess only if still over
            new_w = px + target_dx
            im = im.crop((0, 0, new_w, im.height))
    else:
        extra = target_dx - cur_dx
        canvas = Image.new("RGBA", (im.width + extra, im.height), (0, 0, 0, 0))
        canvas.paste(im, (0, 0))
        im = canvas
    return im, (px, py)


def pack_and_save(
    slug: str,
    atlas_gd_name: str,
    unique: dict[str, tuple[Image.Image, tuple[int, int]]],
    clips_spec: dict[str, list[str]],
    comment: str,
) -> None:
    items = sorted(unique.items(), key=lambda kv: (-kv[1][0].height, kv[0]))
    placed: dict[str, list[int]] = {}
    x, y, row_h = PAD, PAD, 0
    for name, (im, (px, py)) in items:
        if x + im.width + PAD > SHEET_W:
            x = PAD
            y += row_h + PAD
            row_h = 0
        placed[name] = [x, y, im.width, im.height, px, py]
        x += im.width + PAD
        row_h = max(row_h, im.height)
    sheet_h = y + row_h + PAD

    atlas_im = Image.new("RGBA", (SHEET_W, sheet_h), (0, 0, 0, 0))
    for name, (im, _) in unique.items():
        rx, ry = placed[name][0], placed[name][1]
        atlas_im.paste(im, (rx, ry))

    OUT_CAST.mkdir(parents=True, exist_ok=True)
    atlas_path = OUT_CAST / f"knight_{slug}.png"
    atlas_im.save(atlas_path, optimize=True)

    lines = [
        f"# {comment}",
        "# One entry per frame at density 4.0: x, y, w, h, sole pivot x, sole pivot y.",
        "extends RefCounted",
        "",
        "const CLIPS := {",
    ]
    for clip_name, refs in clips_spec.items():
        arr_txt = ", ".join(str(placed[r]) for r in refs)
        lines.append(f'\t"{clip_name}": [{arr_txt}],')
    lines.append("}")
    lines.append("")

    gd_path = OUT_CAST / atlas_gd_name
    gd_path.write_text("\n".join(lines), encoding="utf-8")

    m0 = placed[clips_spec["melee"][0]]
    reach_u = (m0[2] - m0[4]) * PIXEL_UNIT / DENSITY
    print(f"[{slug}] atlas={atlas_im.size}, unique={len(unique)}, clips={len(clips_spec)}, "
          f"idle_h={placed[clips_spec['idle'][0]][3]}, walk_h={placed[clips_spec['walk'][0]][3]}, "
          f"melee0_reach={reach_u:.1f}u")


def build_guts() -> None:
    src = ROOT / "tools" / "guts_src"
    # Portrait (keep existing 640x640)
    if (src / "retrato.jpg").exists():
        port = Image.open(src / "retrato.jpg").convert("RGB").resize((640, 640), Image.Resampling.LANCZOS)
        port.save(OUT_UI / "guts.png", optimize=True)

    # 1. Extract all remade sheets
    run_r1, run_r2 = extract_sheet_rows(src / "run8_v3.jpg", [4, 4])
    run_raw = run_r1 + run_r2

    idle_raw, xbow_raw = extract_sheet_rows(src / "idle_xbow_v3.jpg", [4, 4])
    # xbow_raw = [aim_h, shoot_h, aim_high, aim_low]

    cleave_raw, mob_raw = extract_sheet_rows(src / "cleave_mob_v3.jpg", [5, 4])
    # cleave_raw = [windup, overhead, impact, follow, recover]
    # mob_raw = [crouch, jump, fall, dash]

    # Native RGBA poses for wall, death, and straight-up aim from original Flow sheets
    _, orig_wall, _, orig_death = split_rgba_row_cc(Image.open(src / "sheet3_mobility.png"), 4)
    _, orig_aim_up, _, _ = split_rgba_row_cc(Image.open(src / "sheet4_aim_melee.png"), 4)

    # 2. Lock unified body scale to BODY_H = 232 px @ 4.0 (== 116 px @ 2.0, matching Storm & Ferro!)
    # On idle_xbow_v3, Row 2 aim_h has Dragonslayer hilt rising ~12% above head -> body is ~0.88 of aim_h height
    s_ix = (BODY_H / 0.87) / float(xbow_raw[0].height)
    # On run8_v3, character leans forward in sprint -> upright body ~0.92 of standing; cape doesn't rise much above head
    s_run = (BODY_H * 0.96) / float(np.mean([im.height for im in run_raw]))
    # On cleave_mob_v3, recover (cleave_raw[4]) has exact same standing+shouldered sword pose as idle_raw[0]!
    idle0_h = idle_raw[0].height * s_ix
    s_cm = idle0_h / float(cleave_raw[4].height)
    # Native Flow sheets: wall & death & aim_up
    s_wall = (BODY_H * 1.06) / float(orig_wall.height)
    s_death = (BODY_H * 0.80) / float(orig_death.height)
    s_up = (BODY_H * 1.24) / float(orig_aim_up.height)

    runs = [scale_by(im, s_run) for im in run_raw]
    idles = [scale_by(im, s_ix) for im in idle_raw]
    p_aim, p_shoot, p_high, p_low = [scale_by(im, s_ix) for im in xbow_raw]
    p_up = scale_by(orig_aim_up, s_up)
    p_down = deform(p_low, 1.0, 1.0, -16.0)

    m_windup, m_over, m_impact, m_follow, m_rec = [scale_by(im, s_cm) for im in cleave_raw]
    p_crouch, p_jump, p_fall, p_dash = [scale_by(im, s_cm) for im in mob_raw]
    p_wall = scale_by(orig_wall, s_wall)
    p_death = scale_by(orig_death, s_death)

    unique: dict[str, tuple[Image.Image, tuple[int, int]]] = {}

    def reg(name: str, im: Image.Image, x_bias: float = 0.5, y_off: int = 0) -> str:
        if name not in unique:
            unique[name] = (im, sole_pivot(im, x_bias=x_bias, y_offset=y_off))
        return name

    # Normal frames
    idle_ids = [reg(f"idle_{i}", im, 0.52) for i, im in enumerate(idles)]
    walk_ids = [reg(f"walk_{i}", im, 0.52) for i, im in enumerate(runs)]

    jump_0 = reg("jump_0", deform(p_crouch, 1.02, 0.96), 0.50)
    jump_1 = reg("jump_1", p_jump, 0.54)
    jump_2 = reg("jump_2", cape_wave(p_jump, 7.0, -2.0), 0.54)

    fall_0 = reg("fall_0", p_fall, 0.52)
    fall_1 = reg("fall_1", cape_wave(p_fall, -8.0, 2.0), 0.52)

    crouch_0 = reg("crouch_0", deform(idles[0], 1.02, 0.90), 0.50)
    crouch_1 = reg("crouch_1", p_crouch, 0.48)
    crouch_2 = reg("crouch_2", cape_wave(p_crouch, 6.0, 1.0), 0.48)

    wall_0 = reg("wall_0", p_wall, 0.62)
    wall_1 = reg("wall_1", cape_wave(p_wall, 6.0, 1.0), 0.62)

    dash_0 = reg("dash_0", p_dash, 0.54)
    dash_1 = reg("dash_1", cape_wave(deform(p_dash, 1.04, 0.96), -9.0, 0.0), 0.54)

    # Melee: frame 0 is full-reach impact cleave!
    melee_impact_im, melee_impact_piv = calibrate_melee_reach(m_impact, sole_pivot(m_impact, 0.40))
    unique["melee_0"] = (melee_impact_im, melee_impact_piv)
    melee_0 = "melee_0"
    melee_1 = reg("melee_1", cape_wave(m_impact, -7.0, 1.0), 0.40)
    melee_2 = reg("melee_2", m_follow, 0.42)
    melee_3 = reg("melee_3", m_rec, 0.50)
    melee_4 = reg("melee_4", m_windup, 0.56)
    melee_5 = reg("melee_5", m_over, 0.54)

    death_0 = reg("death_0", deform(p_death, 1.0, 1.06, 5.0), 0.50)
    death_1 = reg("death_1", p_death, 0.50)
    death_2 = reg("death_2", cape_wave(deform(p_death, 1.03, 0.96, -2.0), 5.0), 0.50)

    aim_0 = reg("aim_0", p_aim, 0.44)
    aim_1 = reg("aim_1", cape_wave(p_aim, 6.0, -1.0), 0.44)
    shoot_0 = reg("shoot_0", p_shoot, 0.42)
    shoot_1 = reg("shoot_1", cape_wave(p_shoot, -7.0, 1.0), 0.42)

    high_0 = reg("high_0", p_high, 0.44)
    high_1 = reg("high_1", cape_wave(p_high, 6.0, -1.0), 0.44)
    up_0 = reg("up_0", p_up, 0.48)
    up_1 = reg("up_1", cape_wave(p_up, 6.0, -1.0), 0.48)
    low_0 = reg("low_0", p_low, 0.44)
    low_1 = reg("low_1", cape_wave(p_low, 6.0, -1.0), 0.44)
    down_0 = reg("down_0", p_down, 0.46)
    down_1 = reg("down_1", cape_wave(p_down, 6.0, -1.0), 0.46)

    # Berserker Fury (crimson rage aura)
    crimson = (230.0, 26.0, 38.0)
    u_idles = [reg(f"u_idle_{i}", fury_fx(im, crimson, 1.0 + 0.08 * (i % 2)), 0.52) for i, im in enumerate(idles)]
    u_walks = [reg(f"u_walk_{i}", fury_fx(im, crimson, 1.05 + 0.06 * (i % 2)), 0.52) for i, im in enumerate(runs)]
    u_jump = reg("u_jump", fury_fx(p_jump, crimson, 1.1), 0.54)
    u_fall = reg("u_fall", fury_fx(p_fall, crimson, 1.1), 0.52)
    u_crouch = reg("u_crouch", fury_fx(p_crouch, crimson, 1.0), 0.48)
    u_wall = reg("u_wall", fury_fx(p_wall, crimson, 1.0), 0.62)
    u_dash = reg("u_dash", fury_fx(p_dash, crimson, 1.2), 0.54)
    u_m0_im, u_m0_piv = calibrate_melee_reach(fury_fx(m_impact, crimson, 1.25), sole_pivot(fury_fx(m_impact, crimson, 1.25), 0.40))
    unique["u_melee_0"] = (u_m0_im, u_m0_piv)
    u_m0 = "u_melee_0"
    u_m1 = reg("u_melee_1", fury_fx(m_follow, crimson, 1.15), 0.42)
    u_m2 = reg("u_melee_2", fury_fx(m_over, crimson, 1.15), 0.54)
    u_m3 = reg("u_melee_3", fury_fx(m_rec, crimson, 1.05), 0.50)

    clips_spec = {
        "idle": [idle_ids[0], idle_ids[1], idle_ids[2], idle_ids[3], idle_ids[2], idle_ids[1]],
        "walk": walk_ids,
        "jump": [jump_0, jump_1, jump_2, jump_1],
        "fall": [fall_0, fall_1, fall_0, fall_1],
        "land": [crouch_1, crouch_2, crouch_0, idle_ids[0]],
        "crouch": [crouch_0, crouch_1, crouch_2, crouch_1],
        "wall": [wall_0, wall_1, wall_0, wall_1],
        "dash": [dash_0, dash_1, dash_1, dash_0, walk_ids[3]],
        "air_dash": [dash_0, dash_1, dash_1, dash_0, fall_0],
        "melee": [melee_0, melee_1, melee_2, melee_2, melee_3, idle_ids[0]],
        "air_melee": [melee_0, melee_1, melee_2, melee_5, fall_0, fall_1],
        "death": [death_0, death_1, death_2, death_2],
        "aim": [aim_0, aim_0, aim_1, aim_1],
        "shoot": [shoot_0, shoot_1, shoot_0, aim_1, aim_0],
        "aim_high": [high_0, high_0, high_1, high_1],
        "shoot_high": [high_0, high_1, high_0, high_0, idle_ids[0]],
        "aim_up": [up_0, up_0, up_1, up_1],
        "shoot_up": [up_0, up_1, up_0, up_0, idle_ids[0]],
        "aim_low": [low_0, low_0, low_1, low_1],
        "shoot_low": [low_0, low_1, low_0, low_0, idle_ids[0]],
        "aim_down": [down_0, down_0, down_1, down_1],
        "shoot_down": [down_0, down_1, down_0, down_0, idle_ids[0]],
        "ult_idle": [u_idles[0], u_idles[1], u_idles[2], u_idles[3], u_idles[2], u_idles[1]],
        "ult_walk": u_walks,
        "ult_jump": [u_crouch, u_jump, u_m2, u_jump],
        "ult_fall": [u_fall, u_m2, u_fall, u_fall],
        "ult_land": [u_crouch, u_crouch, u_idles[1], u_idles[0]],
        "ult_crouch": [u_idles[1], u_crouch, u_crouch, u_crouch],
        "ult_wall": [u_wall, u_wall, u_wall, u_wall],
        "ult_dash": [u_dash, u_m0, u_dash, u_dash, u_walks[3]],
        "ult_air_dash": [u_dash, u_m0, u_dash, u_dash, u_fall],
        "ult_melee": [u_m0, u_m0, u_m1, u_m1, u_m3, u_idles[0]],
        "ult_air_melee": [u_m0, u_m0, u_m1, u_m2, u_fall, u_fall],
    }

    pack_and_save(
        "guts",
        "guts_atlas.gd",
        unique,
        clips_spec,
        "Generated by tools/knight_remake.py from tools/guts_src/ (full animations, dynamic cape, unified scale).",
    )


def build_two_sheet_knight(
    slug: str,
    atlas_gd_name: str,
    src_dir: Path,
    run_file: str,
    combat_file: str,
    aura_color: tuple[float, float, float],
    idle_head_ratio: float,
    run_head_ratio: float,
    comment: str,
) -> None:
    """Build Ferro Negro or Breu from (2x4 run sheet + 2x5 combat/mobility sheet)."""
    run_r1, run_r2 = extract_sheet_rows(src_dir / run_file, [4, 4])
    run_raw = run_r1 + run_r2
    c_r1, c_r2 = extract_sheet_rows(src_dir / combat_file, [5, 5])
    # c_r1 = [idle0, idle1, windup, impact, follow]
    # c_r2 = [shoot_h, aim_high, crouch, jump, dash]

    # Calibrate scales using standing height without overhead weapons
    # c_r2[0] (horizontal crossbow shoot) has head/halo at top and boots at bottom!
    s_combat = (BODY_H / idle_head_ratio) / float(c_r2[0].height)
    s_run = (BODY_H * run_head_ratio) / float(np.mean([im.height for im in run_raw]))

    runs = [scale_by(im, s_run) for im in run_raw]
    p_idle0, p_idle1, m_windup, m_impact, m_follow = [scale_by(im, s_combat) for im in c_r1]
    p_shoot, p_high, p_crouch, p_jump, p_dash = [scale_by(im, s_combat) for im in c_r2]

    # Derive crisp directional aim & mobility variants anchored to same character scale
    p_aim = cape_wave(p_shoot, 5.0, -1.0)
    p_up = deform(p_high, 1.0, 1.02, 18.0)
    p_low = deform(p_shoot, 1.0, 0.99, -16.0)
    p_down = deform(p_shoot, 1.0, 0.98, -28.0)
    p_fall = cape_wave(deform(p_jump, 1.0, 1.0, -6.0), -8.0, 2.0)
    p_wall = cape_wave(deform(p_jump, 0.96, 1.02, 5.0), 6.0, 0.0)
    p_death0 = deform(p_crouch, 1.02, 0.96, -10.0)
    p_death1 = deform(p_crouch, 1.06, 0.86, -24.0)
    p_death2 = deform(p_crouch, 1.12, 0.72, -40.0)

    unique: dict[str, tuple[Image.Image, tuple[int, int]]] = {}

    def reg(name: str, im: Image.Image, x_bias: float = 0.5, y_off: int = 0) -> str:
        if name not in unique:
            unique[name] = (im, sole_pivot(im, x_bias=x_bias, y_offset=y_off))
        return name

    idle_0 = reg("idle_0", p_idle0, 0.50)
    idle_1 = reg("idle_1", cape_wave(p_idle0, 6.0, -1.5), 0.50)
    idle_2 = reg("idle_2", p_idle1, 0.50)
    idle_3 = reg("idle_3", cape_wave(p_idle1, -6.0, 1.0), 0.50)

    walk_ids = [reg(f"walk_{i}", im, 0.52) for i, im in enumerate(runs)]

    jump_0 = reg("jump_0", deform(p_crouch, 1.02, 0.95), 0.50)
    jump_1 = reg("jump_1", p_jump, 0.52)
    jump_2 = reg("jump_2", cape_wave(p_jump, 7.0, -2.0), 0.52)

    fall_0 = reg("fall_0", p_fall, 0.52)
    fall_1 = reg("fall_1", cape_wave(p_fall, -8.0, 2.0), 0.52)

    crouch_0 = reg("crouch_0", deform(p_idle0, 1.02, 0.88), 0.50)
    crouch_1 = reg("crouch_1", p_crouch, 0.50)
    crouch_2 = reg("crouch_2", cape_wave(p_crouch, 6.0, 1.0), 0.50)

    wall_0 = reg("wall_0", p_wall, 0.62)
    wall_1 = reg("wall_1", cape_wave(p_wall, 6.0, 1.0), 0.62)

    dash_0 = reg("dash_0", p_dash, 0.54)
    dash_1 = reg("dash_1", cape_wave(deform(p_dash, 1.04, 0.96), -9.0, 0.0), 0.54)

    # Ferro's follow-through pose in combat_v2 had the blade pointing left; use a grounded forward settle instead.
    if slug == "ferro":
        m_follow = cape_wave(deform(m_impact, 1.02, 0.96, -3.0), -10.0, 2.0)

    # Melee frame 0 MUST reach KNIGHT_REACH (115u) cleanly for instant hitstop consistency!
    m0_im, m0_piv = calibrate_melee_reach(m_impact, sole_pivot(m_impact, 0.40))
    unique["melee_0"] = (m0_im, m0_piv)
    melee_0 = "melee_0"
    melee_1 = reg("melee_1", cape_wave(m_impact, -7.0, 1.0), 0.40)
    melee_2 = reg("melee_2", m_follow, 0.48)
    melee_3 = reg("melee_3", m_windup, 0.52)

    death_0 = reg("death_0", p_death0, 0.50)
    death_1 = reg("death_1", p_death1, 0.50)
    death_2 = reg("death_2", p_death2, 0.50)

    aim_0 = reg("aim_0", p_aim, 0.44)
    aim_1 = reg("aim_1", cape_wave(p_aim, -5.0, 1.0), 0.44)
    shoot_0 = reg("shoot_0", p_shoot, 0.44)
    shoot_1 = reg("shoot_1", cape_wave(p_shoot, -7.0, 1.0), 0.44)

    high_0 = reg("high_0", p_high, 0.44)
    high_1 = reg("high_1", cape_wave(p_high, 6.0, -1.0), 0.44)
    up_0 = reg("up_0", p_up, 0.48)
    up_1 = reg("up_1", cape_wave(p_up, 6.0, -1.0), 0.48)
    low_0 = reg("low_0", p_low, 0.44)
    low_1 = reg("low_1", cape_wave(p_low, 6.0, -1.0), 0.44)
    down_0 = reg("down_0", p_down, 0.46)
    down_1 = reg("down_1", cape_wave(p_down, 6.0, -1.0), 0.46)

    # Berserker Fury frames
    u_idle_0 = reg("u_idle_0", fury_fx(p_idle0, aura_color, 1.0), 0.50)
    u_idle_1 = reg("u_idle_1", fury_fx(cape_wave(p_idle0, 6.0, -1.5), aura_color, 1.12), 0.50)
    u_idle_2 = reg("u_idle_2", fury_fx(p_idle1, aura_color, 1.08), 0.50)
    u_idle_3 = reg("u_idle_3", fury_fx(cape_wave(p_idle1, -6.0, 1.0), aura_color, 1.16), 0.50)
    u_walks = [reg(f"u_walk_{i}", fury_fx(im, aura_color, 1.06 + 0.06 * (i % 2)), 0.52) for i, im in enumerate(runs)]
    u_jump = reg("u_jump", fury_fx(p_jump, aura_color, 1.1), 0.52)
    u_fall = reg("u_fall", fury_fx(p_fall, aura_color, 1.1), 0.52)
    u_crouch = reg("u_crouch", fury_fx(p_crouch, aura_color, 1.0), 0.50)
    u_wall = reg("u_wall", fury_fx(p_wall, aura_color, 1.0), 0.62)
    u_dash = reg("u_dash", fury_fx(p_dash, aura_color, 1.2), 0.54)

    u_m0_raw = fury_fx(m_impact, aura_color, 1.25)
    u_m0_im, u_m0_piv = calibrate_melee_reach(u_m0_raw, sole_pivot(u_m0_raw, 0.40))
    unique["u_melee_0"] = (u_m0_im, u_m0_piv)
    u_m0 = "u_melee_0"
    u_m1 = reg("u_melee_1", fury_fx(m_follow, aura_color, 1.15), 0.48)
    u_m2 = reg("u_melee_2", fury_fx(m_windup, aura_color, 1.15), 0.52)

    clips_spec = {
        "idle": [idle_0, idle_1, idle_2, idle_3, idle_2, idle_1],
        "walk": walk_ids,
        "jump": [jump_0, jump_1, jump_2, jump_1],
        "fall": [fall_0, fall_1, fall_0, fall_1],
        "land": [crouch_1, crouch_2, crouch_0, idle_0],
        "crouch": [crouch_0, crouch_1, crouch_2, crouch_1],
        "wall": [wall_0, wall_1, wall_0, wall_1],
        "dash": [dash_0, dash_1, dash_1, dash_0, walk_ids[3]],
        "air_dash": [dash_0, dash_1, dash_1, dash_0, fall_0],
        "melee": [melee_0, melee_1, melee_2, melee_2, melee_3, idle_0],
        "air_melee": [melee_0, melee_1, melee_2, melee_3, fall_0, fall_1],
        "death": [death_0, death_1, death_2, death_2],
        "aim": [aim_0, aim_0, aim_1, aim_1],
        "shoot": [shoot_0, shoot_1, shoot_0, aim_1, aim_0],
        "aim_high": [high_0, high_0, high_1, high_1],
        "shoot_high": [high_0, high_1, high_0, high_0, idle_0],
        "aim_up": [up_0, up_0, up_1, up_1],
        "shoot_up": [up_0, up_1, up_0, up_0, idle_0],
        "aim_low": [low_0, low_0, low_1, low_1],
        "shoot_low": [low_0, low_1, low_0, low_0, idle_0],
        "aim_down": [down_0, down_0, down_1, down_1],
        "shoot_down": [down_0, down_1, down_0, down_0, idle_0],
        "ult_idle": [u_idle_0, u_idle_1, u_idle_2, u_idle_3, u_idle_2, u_idle_1],
        "ult_walk": u_walks,
        "ult_jump": [u_crouch, u_jump, u_m2, u_jump],
        "ult_fall": [u_fall, u_m2, u_fall, u_fall],
        "ult_land": [u_crouch, u_crouch, u_idle_1, u_idle_0],
        "ult_crouch": [u_idle_1, u_crouch, u_crouch, u_crouch],
        "ult_wall": [u_wall, u_wall, u_wall, u_wall],
        "ult_dash": [u_dash, u_m0, u_dash, u_dash, u_walks[3]],
        "ult_air_dash": [u_dash, u_m0, u_dash, u_dash, u_fall],
        "ult_melee": [u_m0, u_m0, u_m1, u_m1, u_m2, u_idle_0],
        "ult_air_melee": [u_m0, u_m0, u_m1, u_m2, u_fall, u_fall],
    }

    pack_and_save(slug, atlas_gd_name, unique, clips_spec, comment)


def main() -> None:
    build_guts()
    build_two_sheet_knight(
        slug="ferro",
        atlas_gd_name="eclipse_atlas.gd",
        src_dir=ROOT / "tools" / "ferro_src",
        run_file="run8_v3.jpg",
        combat_file="combat_v2.jpg",
        aura_color=(245.0, 92.0, 28.0),   # molten eclipse ember aura
        idle_head_ratio=0.87,            # halo + sword hilt extend slightly above helmet crown
        run_head_ratio=1.02,             # halo extends slightly above helmet crown while leaning
        comment="Generated by tools/knight_remake.py from tools/ferro_src/ (greatsword melee, zero axe, zero floating back-sword).",
    )
    build_two_sheet_knight(
        slug="breu",
        atlas_gd_name="breu_atlas.gd",
        src_dir=ROOT / "tools" / "breu_src",
        run_file="run8_v3.jpg",
        combat_file="combat_v3.jpg",
        aura_color=(250.0, 188.0, 24.0),  # blazing saffron-gold fury aura
        idle_head_ratio=0.96,            # white dreads at top, clean boots at bottom
        run_head_ratio=0.95,             # athletic sprint lean
        comment="Generated by tools/knight_remake.py from tools/breu_src/ (high-craft illustrated dark-fantasy remake).",
    )


if __name__ == "__main__":
    main()
