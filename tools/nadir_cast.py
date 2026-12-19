#!/usr/bin/env python3
"""Bake Nadir (Arqueira do Eclipse · Google Flow) into game/dev/nadir/.

Same route as tools/guts_nb3_gem_cast.py (Google Flow 2K sheets -> HD 2x pixel art with a
master palette and a 1 px #0d0a12 outline), packed in the Sol contract of the Modo Dev
(game/dev/<id>/cast.png with the colours in the top half and the 1 px white rim mask in the
bottom half, atlas.gd with [x, y, w, h, pivot_x, pivot_y] and a 384x225 portrait).

Source sheets (default `.local/nadir/raw/`, see SHEETS below): 2 rows of poses on a
transparent background (native RGBA) or on one flat backdrop colour. Nadir's accent is
magenta, so a flat backdrop must be pure green (#00FF00), never magenta.

- Cells are split along the emptiest row/column near each grid line (valley projection).
- The body scale is LOCKED per sheet from an upright standing anchor pose on that sheet
  (111 px standing with the outline, the same as Mizu), never from a clip's bounding box.
- Pivot: soles, with X anchored on the head/upper-torso median (anti-teleport rule).

Run: python3 tools/nadir_cast.py [--src DIR] [--out DIR] [--allow-missing]
"""
from __future__ import annotations

import argparse
from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_SRC = ROOT / ".local" / "nadir" / "raw"
DEFAULT_OUT = ROOT / "game" / "dev" / "nadir"

STAND_H = 111          # standing height with the 1 px outline, same as Mizu
STAND_INNER = STAND_H - 2
PAD = 4
INK = (13, 10, 18)

# Master palette: 33 colours. Tune it against the first real anchor image, not by eye here.
PALETTE_HEX = [
    "#0d0a12",                                              # outline and deepest ink
    "#171332", "#262158", "#3a3488", "#5650b4", "#7d78d8",  # indigo coat
    "#0f0c24",                                              # starry lining
    "#6f76a6", "#a9b1d3", "#dfe4f4", "#ffffff",             # silver-white hair, moon steel
    "#5f5c8e", "#9997c6", "#cfd1ee",                        # lavender trousers
    "#571036", "#981b58", "#d33a74", "#ff82aa",             # magenta scarf and sash
    "#472624", "#74412f", "#a36243", "#c98860", "#e6ae86",  # skin
    "#6e4210", "#b87d1c", "#f0bc3c", "#fff0a0",             # gold
    "#15121e", "#262034", "#3d3552",                        # boots, gloves, straps
    "#43287a", "#6f4bb8", "#cdbfff",                        # violet bow and glowing string
]

# file, rows, cols, [(clip, cells)], scale rule, required
# scale rules: ("stand", cells, ratio) upright height of those cells = STAND_INNER * ratio
#              ("head_sole", cells, ratio) the same, measured head to sole (bow above the head)
SHEETS = [
    ("n_idle.png", 2, 3, [("idle", [0, 1, 2, 3, 4, 5])], ("stand", [0, 1, 2, 3, 4, 5], 1.0), True),
    ("n_walk.png", 2, 3, [("walk", [0, 1, 2, 3, 4, 5])], ("stand", [0, 1, 2, 3, 4, 5], 0.975), True),
    ("n_jump_fall.png", 2, 3, [("jump", [1, 2, 3]), ("fall", [4, 5])], ("stand", [0], 1.0), True),
    ("n_crouch_wall.png", 2, 3, [("crouch", [1, 2]), ("wall", [3, 4]), ("land", [5])], ("stand", [0], 1.0), True),
    ("n_crouch_walk.png", 2, 3, [("crouch_walk", [1, 2, 3, 4])], ("stand", [0], 1.0), True),
    ("n_aim_shoot.png", 2, 4, [("aim", [0, 1, 2, 3]), ("shoot", [4, 5, 6, 7])], ("head_sole", [0, 1, 2, 3], 1.0), True),
    ("n_ang_up.png", 2, 4, [("aim_up", [0, 1, 2, 3]), ("shoot_up", [4, 5, 6, 7])], ("head_sole", [0, 1, 2, 3], 1.0), False),
    ("n_ang_high.png", 2, 4, [("aim_high", [0, 1, 2, 3]), ("shoot_high", [4, 5, 6, 7])], ("head_sole", [0, 1, 2, 3], 1.0), False),
    ("n_ang_low.png", 2, 4, [("aim_low", [0, 1, 2, 3]), ("shoot_low", [4, 5, 6, 7])], ("head_sole", [0, 1, 2, 3], 1.0), False),
    ("n_ang_down.png", 2, 4, [("aim_down", [0, 1, 2, 3]), ("shoot_down", [4, 5, 6, 7])], ("head_sole", [0, 1, 2, 3], 0.96), False),
    ("n_dash.png", 2, 3, [("dash", [1, 2, 3, 4])], ("stand", [0], 1.0), True),
    ("n_dash_up.png", 2, 3, [("dash_up", [1, 2, 3, 4])], ("stand", [0], 1.0), True),
    ("n_dash_diag_up.png", 2, 3, [("dash_diag_up", [1, 2, 3, 4])], ("stand", [0], 1.0), True),
    ("n_dash_diag_down.png", 2, 3, [("dash_diag_down", [1, 2, 3, 4])], ("stand", [0], 1.0), True),
    ("n_dash_down.png", 2, 3, [("dash_down", [1, 2, 3, 4])], ("stand", [0], 1.0), True),
    ("n_melee.png", 2, 3, [("melee", [1, 2, 3, 4])], ("stand", [0], 1.0), True),
    ("n_death.png", 2, 3, [("death", [1, 2, 3, 4])], ("stand", [0], 1.0), True),
    ("n_ult.png", 2, 4, [("ult", [0, 1, 2, 3, 4, 5, 6, 7])], ("head_sole", [0], 1.0), False),
]
CLIP_ORDER = [
    "idle", "walk", "jump", "fall", "land", "crouch", "crouch_walk", "wall",
    "aim", "shoot", "aim_up", "shoot_up", "aim_high", "shoot_high", "aim_low", "shoot_low", "aim_down", "shoot_down",
    "dash", "dash_up", "dash_diag_up", "dash_diag_down", "dash_down", "melee", "death", "ult",
]
PAL = np.array([[int(h[i:i + 2], 16) for i in (1, 3, 5)] for h in PALETTE_HEX], dtype=np.float32)


# ---------------------------------------------------------------- backdrop
def load_rgba(path: Path) -> Image.Image:
    """Native RGBA is used as it is. A sheet on one flat backdrop colour is keyed from its border."""
    im = Image.open(path).convert("RGBA")
    arr = np.array(im)
    if (arr[..., 3] < 250).mean() > 0.01:
        return im
    rgb = arr[..., :3].astype(np.int32)
    border = np.concatenate([rgb[0], rgb[-1], rgb[:, 0], rgb[:, -1]])
    key = np.median(border, axis=0)
    cand = np.abs(rgb - key).sum(axis=2) < 96
    h, w = cand.shape
    bg = np.zeros((h, w), bool)
    q: deque[tuple[int, int]] = deque()
    for x in range(w):
        for y in (0, h - 1):
            if cand[y, x] and not bg[y, x]:
                bg[y, x] = True; q.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if cand[y, x] and not bg[y, x]:
                bg[y, x] = True; q.append((y, x))
    while q:
        y, x = q.popleft()
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            ny, nx = y + dy, x + dx
            if 0 <= ny < h and 0 <= nx < w and cand[ny, nx] and not bg[ny, nx]:
                bg[ny, nx] = True; q.append((ny, nx))
    bg |= np.abs(rgb - key).sum(axis=2) < 40      # enclosed pockets of the pure key colour
    arr[bg, 3] = 0
    arr[bg, :3] = 0
    return Image.fromarray(arr, "RGBA")


# ---------------------------------------------------------------- frames
def crop_alpha(im: Image.Image, pad: int = 2, thr: int = 16) -> Image.Image:
    arr = np.array(im)
    ys, xs = np.where(arr[:, :, 3] > thr)
    if len(xs) == 0:
        return im
    return im.crop((max(0, int(xs.min()) - pad), max(0, int(ys.min()) - pad),
                    min(im.width, int(xs.max()) + pad + 1), min(im.height, int(ys.max()) + pad + 1)))


def split_grid_valley(im: Image.Image, rows: int, cols: int, thr: int = 16) -> list[Image.Image]:
    """Cells in reading order, cut along the emptiest row/column near each grid line."""
    a = np.array(im)[:, :, 3] > thr
    H, W = a.shape
    row_proj = a.sum(axis=1)
    ys = [0]
    for r in range(1, rows):
        ctr = int(H * r / rows)
        lo, hi = max(0, ctr - int(H * 0.14)), min(H, ctr + int(H * 0.14))
        ys.append(lo + int(np.argmin(row_proj[lo:hi])))
    ys.append(H)
    cells = []
    for r in range(rows):
        y0, y1 = ys[r], ys[r + 1]
        col_proj = a[y0:y1, :].sum(axis=0)
        xs = [0]
        for c in range(1, cols):
            ctr = int(W * c / cols)
            lo, hi = max(0, ctr - int(W * 0.10)), min(W, ctr + int(W * 0.10))
            xs.append(lo + int(np.argmin(col_proj[lo:hi])))
        xs.append(W)
        for c in range(cols):
            cells.append(crop_alpha(im.crop((xs[c], y0, xs[c + 1], y1))))
    return cells


def raw_height(im: Image.Image, thr: int = 80) -> int:
    ys = np.where(np.array(im)[:, :, 3] > thr)[0]
    return int(ys.max() - ys.min() + 1) if len(ys) else im.height


def raw_head_to_sole(im: Image.Image, thr: int = 128) -> int:
    """Head to sole in the torso column, so a bow raised above the head does not count."""
    a = np.array(im)[:, :, 3] > thr
    ys, xs = np.where(a)
    if len(xs) == 0:
        return im.height
    counts = np.bincount(ys, minlength=im.height)
    solid = np.where(counts >= 12)[0]
    sole_y = int(solid[-1]) if len(solid) else int(ys.max())
    torso = (ys >= im.height * 0.35) & (ys <= im.height * 0.78)
    tx = int(np.median(xs[torso])) if np.any(torso) else int(np.median(xs))
    half_w = max(12, int(round(im.width * 0.08)))
    band = a[:, max(0, tx - half_w): min(im.width, tx + half_w + 1)]
    head = np.where(band.any(axis=1))[0]
    return max(1, sole_y - (int(head[0]) if len(head) else int(ys.min())))


def sheet_scale(cells: list[Image.Image], rule: tuple) -> float:
    kind, idx, ratio = rule
    measure = raw_head_to_sole if kind == "head_sole" else raw_height
    return STAND_INNER * ratio / float(np.median([measure(cells[i]) for i in idx]))


# ---------------------------------------------------------------- pixel art
def remove_specks(mask: np.ndarray, min_area: int = 4) -> np.ndarray:
    H, W = mask.shape
    seen = np.zeros((H, W), bool)
    out = np.zeros((H, W), bool)
    for y in range(H):
        for x in range(W):
            if mask[y, x] and not seen[y, x]:
                comp, q = [], deque([(y, x)])
                seen[y, x] = True
                while q:
                    cy, cx = q.popleft(); comp.append((cy, cx))
                    for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                        ny, nx = cy + dy, cx + dx
                        if 0 <= ny < H and 0 <= nx < W and mask[ny, nx] and not seen[ny, nx]:
                            seen[ny, nx] = True; q.append((ny, nx))
                if len(comp) >= min_area:
                    for cy, cx in comp:
                        out[cy, cx] = True
    return out


def pixelize(im: Image.Image, scale: float) -> Image.Image:
    """HD 2x pixel art: master palette, binary alpha and a 1 px #0d0a12 outline."""
    arr = np.array(im.convert("RGBA"), dtype=np.float32)
    pm = arr[:, :, :3] * (arr[:, :, 3:4] / 255.0)            # premultiplied, no dark halos
    nw, nh = max(4, int(round(im.width * scale))), max(4, int(round(im.height * scale)))
    rgb = np.array(Image.fromarray(np.clip(pm, 0, 255).astype(np.uint8), "RGB").resize((nw, nh), Image.Resampling.LANCZOS), dtype=np.float32)
    a = np.array(Image.fromarray(arr[:, :, 3].astype(np.uint8), "L").resize((nw, nh), Image.Resampling.LANCZOS), dtype=np.float32)
    box = np.array(im.resize((nw, nh), Image.Resampling.BOX), dtype=np.float32)[:, :, :3]
    mask = remove_specks(a >= 122.0)
    clean = np.clip(rgb / np.maximum(a / 255.0, 0.25)[:, :, None], 0, 255)
    # small bright accents that the resize softens: gold trim, white hair glints, magenta scarf, the glowing string
    gold = (box[:, :, 0] > 185) & (box[:, :, 1] > 120) & (box[:, :, 2] < 115) & mask
    white = (box.min(axis=2) > 205) & mask
    pink = (box[:, :, 0] > 170) & ((box[:, :, 0] - box[:, :, 1]) > 80) & (box[:, :, 2] > 70) & mask
    for probe in (gold, white, pink):
        clean[probe] = np.maximum(clean[probe], box[probe])
    out = np.zeros((nh + 2, nw + 2, 4), dtype=np.uint8)
    if mask.any():
        pix = clean[mask]
        diff = pix[:, None, :] - PAL[None, :, :]
        dist = np.sum((diff ** 2) * np.array([2.2, 4.0, 2.8], dtype=np.float32), axis=2)
        dist += 1.4 * ((pix.max(axis=1) - pix.min(axis=1))[:, None] - (PAL.max(axis=1) - PAL.min(axis=1))[None, :]) ** 2
        inner = np.zeros((nh + 2, nw + 2), bool)
        inner[1:-1, 1:-1] = mask
        out[inner, :3] = PAL[np.argmin(dist, axis=1)].astype(np.uint8)
        out[inner, 3] = 255
        dil = inner.copy()
        dil[1:, :] |= inner[:-1, :]; dil[:-1, :] |= inner[1:, :]
        dil[:, 1:] |= inner[:, :-1]; dil[:, :-1] |= inner[:, 1:]
        edge = dil & ~inner
        out[edge, :3] = INK
        out[edge, 3] = 255
    return crop_alpha(Image.fromarray(out, "RGBA"), pad=0, thr=127)


def sole_pivot(im: Image.Image, clip: str) -> tuple[int, int]:
    """Soles pivot. X is the median of the head/upper-torso core, so a bow, a scarf or a
    stride never moves it (anti-teleport rule). Y is the row under the lowest solid row."""
    a = np.array(im)[:, :, 3] > 127
    ys, xs = np.where(a)
    if len(xs) == 0:
        return im.width // 2, im.height
    counts = np.bincount(ys, minlength=im.height)
    solid = np.where(counts >= 6)[0]
    py = (int(solid[-1]) if len(solid) else int(ys.max())) + 1
    if clip == "death" or clip.startswith("dash"):
        return int(round(float(np.median(xs)))), py
    band = (ys >= im.height * 0.10) & (ys <= im.height * 0.62)
    txs = xs[band] if band.any() else xs
    lo, hi = np.percentile(txs, [15, 85])
    core = txs[(txs >= lo) & (txs <= hi)]
    return int(round(float(np.median(core if len(core) else txs)))), py


def rim_mask(sheet: Image.Image) -> Image.Image:
    a = np.array(sheet)[:, :, 3] > 0
    dil = a.copy()
    dil[1:, :] |= a[:-1, :]; dil[:-1, :] |= a[1:, :]
    dil[:, 1:] |= a[:, :-1]; dil[:, :-1] |= a[:, 1:]
    out = np.zeros((*a.shape, 4), dtype=np.uint8)
    out[dil & ~a] = (255, 255, 255, 255)
    return Image.fromarray(out, "RGBA")


def bake_portrait(src: Path, dst: Path) -> None:
    tw, th = 384, 225
    im = Image.open(src).convert("RGBA")
    sw, sh = im.size
    if sw / sh > tw / th:
        nw = int(round(sh * tw / th)); x0 = (sw - nw) // 2
        im = im.crop((x0, 0, x0 + nw, sh))
    else:
        nh = int(round(sw * th / tw)); y0 = max(0, int(round((sh - nh) * 0.25)))
        im = im.crop((0, y0, sw, y0 + nh))
    dst.parent.mkdir(parents=True, exist_ok=True)
    im.resize((tw, th), Image.Resampling.BOX).save(dst, optimize=True)


def centroid_steps(frames: list[tuple[Image.Image, tuple[int, int]]]) -> float:
    """Largest jump of the opaque centroid, relative to the pivot, between consecutive frames of a loop."""
    cs = []
    for im, (px, py) in frames:
        ys, xs = np.where(np.array(im)[:, :, 3] > 0)
        cs.append((float(xs.mean()) - px, float(ys.mean()) - py))
    return max(float(np.hypot(cs[i][0] - cs[i - 1][0], cs[i][1] - cs[i - 1][1])) for i in range(len(cs)))


# ---------------------------------------------------------------- build
def build(src: Path, out: Path, allow_missing: bool) -> None:
    clips: dict[str, list[tuple[Image.Image, tuple[int, int]]]] = {}
    for name, rows, cols, mapping, rule, required in SHEETS:
        path = src / name
        if not path.exists():
            if required and not allow_missing:
                raise FileNotFoundError(f"Missing required sheet: {path}")
            print(f"skip   {name} (not found)")
            continue
        cells = split_grid_valley(load_rgba(path), rows, cols)
        k = sheet_scale(cells, rule)
        if rule[0] == "stand":   # one correction pass so the baked anchor lands on the exact height
            got = float(np.median([pixelize(cells[i], k).height for i in rule[1]]))
            k *= (STAND_H * rule[2]) / got
        for clip, idx in mapping:
            baked = []
            for i in idx:
                px_im = pixelize(cells[i], k)
                baked.append((px_im, sole_pivot(px_im, clip)))
            clips[clip] = baked
        sizes = ", ".join(f"{c}:{len(i)}" for c, i in mapping)
        print(f"baked  {name} scale={k:.4f} -> {sizes}")
    if not clips:
        raise SystemExit("No sheets found.")

    order = [c for c in CLIP_ORDER if c in clips]
    width = max(sum(im.width + PAD for im, _ in clips[c]) + PAD for c in order)
    width = max(256, width)
    placed: dict[str, list[list[int]]] = {}
    y = PAD
    for c in order:
        x = PAD
        placed[c] = []
        for im, (px, py) in clips[c]:
            placed[c].append([x, y, im.width, im.height, px, py])
            x += im.width + PAD
        y += max(im.height for im, _ in clips[c]) + PAD
    top_h = max(256, y)
    top = Image.new("RGBA", (width, top_h), (0, 0, 0, 0))
    for c in order:
        for (im, _), rect in zip(clips[c], placed[c]):
            top.paste(im, (rect[0], rect[1]))
    sheet = Image.new("RGBA", (width, top_h * 2), (0, 0, 0, 0))
    sheet.paste(top, (0, 0))
    sheet.paste(rim_mask(top), (0, top_h))
    out.mkdir(parents=True, exist_ok=True)
    sheet.save(out / "cast.png", optimize=True)

    lines = [
        "extends RefCounted",
        "",
        "## Baked by tools/nadir_cast.py from Nadir (Arqueira do Eclipse · Google Flow) animation sheets.",
        "## Frame format: [x, y, width, height, pivot_x, pivot_y] at 2x HD pixel art density.",
        "const CLIPS := {",
    ]
    for c in order:
        lines.append(f'\t"{c}": [{", ".join(str(r) for r in placed[c])}],')
    lines += ["}", ""]
    (out / "atlas.gd").write_text("\n".join(lines), encoding="utf-8")

    portrait = next((src / n for n in ("portrait.png", "portrait.jpg", "portrait.jpeg") if (src / n).exists()), None)
    if portrait:
        bake_portrait(portrait, out / "ui" / "nadir.png")
    elif not allow_missing:
        raise FileNotFoundError(f"Portrait missing in {src}")

    arr = np.array(top)
    alpha = arr[:, :, 3]
    colours = len(np.unique(arr[alpha == 255, :3].reshape(-1, 3), axis=0))
    semi = int(((alpha > 0) & (alpha < 255)).sum())
    frames = sum(len(v) for v in clips.values())
    print(f"cast.png {sheet.size}: {len(order)} clips, {frames} frames, {colours} colours, semi_alpha={semi}")
    if "idle" in clips:
        print("idle heights:", [im.height for im, _ in clips["idle"]])
    for c in ("idle", "walk"):
        if c in clips and len(clips[c]) > 1:
            step = centroid_steps(clips[c] + clips[c][:1])
            print(f"anti-teleport {c}: largest centroid step {step:.1f} px (limit 9.0)" + ("" if step <= 9.0 else "  <-- FAIL"))


def palette_from(path: Path, colours: int = 31) -> np.ndarray:
    """Master palette taken from an approved anchor image: the ink plus the anchor's own colours
    at game size, so the bake keeps the skin, gold and cloth the model actually painted."""
    cells = split_grid_valley(load_rgba(path), 1, 1)
    im = cells[0]
    k = STAND_INNER / float(raw_height(im))
    small = im.resize((max(4, int(round(im.width * k))), max(4, int(round(im.height * k)))), Image.Resampling.BOX)
    arr = np.array(small)
    solid = arr[arr[:, :, 3] >= 250][:, :3]
    strip = Image.fromarray(solid.reshape(1, -1, 3), "RGB")
    q = strip.quantize(colors=colours, method=Image.Quantize.MEDIANCUT, kmeans=4)
    pal = np.array(q.getpalette()[: colours * 3], dtype=np.float32).reshape(-1, 3)
    used = sorted(set(np.array(q).ravel().tolist()))
    return np.vstack([np.array([INK], dtype=np.float32), pal[used]])


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", type=Path, default=DEFAULT_SRC)
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT)
    ap.add_argument("--allow-missing", action="store_true", help="bake whatever sheets exist (first tests)")
    ap.add_argument("--palette-from", type=Path, help="derive the master palette from this approved anchor image")
    args = ap.parse_args()
    if args.palette_from:
        PAL = palette_from(args.palette_from)
        print("palette:", " ".join("#%02x%02x%02x" % tuple(int(v) for v in c) for c in PAL))
    build(args.src, args.out, args.allow_missing)
