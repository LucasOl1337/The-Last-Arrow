#!/usr/bin/env python3
"""Bake Itachi · Opus 5.5 into HD 2x pixel art for the Modo Dev (density 2.0).

Sources (reproducible with tools/itachi_sheets.py, kept out of git in
.local/itachi_src/): one anchor concept, 14 multi-frame RGBA sheets generated
in the same pixel-art style, and the selection portrait.

Pipeline:
  1. Frame split per sheet by horizontal alpha valleys (touching frames are cut
     at the thinnest column), alpha-cropped with the sole row kept.
  2. One uniform scale per sheet. Standing sheets (idle, the five aim/shoot
     elevations, the Ultimate) are calibrated by the real head-to-sole body
     height, measured on rows at least 8.5 % of the frame height wide, so a
     raised kunai or a thin arm never counts and aiming up or diagonally never
     shrinks the body: every standing frame is 111 px like Mizu at 2x. Action
     sheets with no upright pose (run, jump, crouch, dash, melee, death) use a
     head match against the standing anchor instead.
  3. Pixel downsample: alpha-weighted box filter to 2x texels, binary alpha,
     one shared 40-colour palette (median cut over every frame), no halo.
  4. Crisp 1 px #0d0a12 outline outside the silhouette; isolated specks removed.
  5. Sole pivot: lowest opaque row of the feet (ground clips) at x = the
     torso/head median column, so frames never slide or teleport.
  6. Melee impact on frame 0 (melee, air_melee, ult_melee); the atlas is packed
     with a 4 px transparent gutter and written as cast.png (colours on top,
     1 px rim mask below, like every other hero) + atlas.gd + ui/itachi.png.
"""
from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np
from numpy.lib.stride_tricks import sliding_window_view
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / ".local" / "itachi_src"
OUT = ROOT / "game" / "dev" / "itachi_opus"
DENSITY = 2.0
STAND_H = 111          # head-to-sole texels at 2x, same as Mizu
OUTLINE = (13, 10, 18)  # #0d0a12
COLORS = 40
PAD = 4
SHEET_W = 1024

# sheet -> (frame count, [(clip, first, end, ground?)])
SHEETS = {
    "idle": (6, [("idle", 0, 6, True)]),
    "walk": (8, [("walk", 0, 8, True)]),
    "jump_fall": (7, [("jump", 0, 4, False), ("fall", 4, 7, False)]),
    "crouch_wall_land": (7, [("crouch", 0, 3, True), ("wall", 3, 5, False), ("land", 5, 7, True)]),
    "dash": (5, [("dash", 0, 5, True)]),
    "melee": (6, [("melee", 0, 6, True)]),
    "air_melee": (5, [("air_melee", 0, 5, False)]),
    "aim_side": (8, [("aim", 0, 4, True), ("shoot", 4, 8, True)]),
    "aim_high": (8, [("aim_high", 0, 4, True), ("shoot_high", 4, 8, True)]),
    "aim_up": (8, [("aim_up", 0, 4, True), ("shoot_up", 4, 8, True)]),
    "aim_low": (8, [("aim_low", 0, 4, True), ("shoot_low", 4, 8, True)]),
    "aim_down": (8, [("aim_down", 0, 4, True), ("shoot_down", 4, 8, True)]),
    "ult": (6, [("ult", 0, 6, True)]),
    "death": (5, [("death", 0, 5, True)]),
}
CLIP_ORDER = ["idle", "walk", "jump", "fall", "land", "crouch", "wall", "dash", "air_dash", "melee", "air_melee",
              "ult_melee", "aim", "aim_high", "aim_up", "aim_low", "aim_down", "shoot", "shoot_high", "shoot_up",
              "shoot_low", "shoot_down", "ult", "death"]


# --- 1. frames -----------------------------------------------------------------

def split_runs(alpha: np.ndarray, count: int) -> list[tuple[int, int]]:
    col = alpha.sum(0)
    runs: list[list[int]] = []
    x, w = 0, col.size
    while x < w:
        if col[x] > 0:
            s = x
            while x < w and col[x] > 0:
                x += 1
            if x - s > 6:
                runs.append([s, x])
        else:
            x += 1
    while len(runs) < count:
        i = max(range(len(runs)), key=lambda k: runs[k][1] - runs[k][0])
        s, e = runs[i]
        lo, hi = s + (e - s) // 4, e - (e - s) // 4
        cut = lo + int(np.argmin(col[lo:hi]))
        runs[i:i + 1] = [[s, cut], [cut, e]]
    if len(runs) > count:
        runs = sorted(sorted(runs, key=lambda r: r[1] - r[0])[-count:])
    return [(s, e) for s, e in runs]


def sheet_frames(name: str) -> list[Image.Image]:
    im = Image.open(SRC / f"{name}.png").convert("RGBA")
    a = np.array(im)[:, :, 3] > 100
    frames = []
    for s, e in split_runs(a, SHEETS[name][0]):
        rows = np.where(a[:, s:e].any(1))[0]
        frames.append(im.crop((s, int(rows.min()), e, int(rows.max()) + 1)))
    return frames


# --- 2. scale --------------------------------------------------------------------

def _prep(im: Image.Image) -> np.ndarray:
    a = np.asarray(im, dtype=np.float32) / 255.0
    return np.concatenate([a[:, :, :3] * a[:, :, 3:4], a[:, :, 3:4]], 2)


def head_template(stand: Image.Image) -> Image.Image:
    head = stand.crop((0, 0, stand.width, int(stand.height * 0.24)))
    cols = np.where((np.array(head)[:, :, 3] > 100).any(0))[0]
    return head.crop((int(cols.min()), 0, int(cols.max()) + 1, head.height))


def head_scale(frame: Image.Image, head: Image.Image, step: int = 6) -> float:
    """Relative size of the frame's head against the anchor head (best of 46 scales, both facings)."""
    top = frame.crop((0, 0, frame.width, max(8, int(frame.height * 0.62))))
    s_img = _prep(top.resize((max(1, top.width // step), max(1, top.height // step)), Image.BOX))
    best = (1e9, 1.0)
    for s in np.linspace(0.55, 1.45, 46):
        tw, th = int(head.width * s / step), int(head.height * s / step)
        if tw < 4 or th < 4 or tw > s_img.shape[1] or th > s_img.shape[0]:
            continue
        for t in (head, head.transpose(Image.FLIP_LEFT_RIGHT)):
            tmpl = _prep(t.resize((tw, th), Image.BOX))
            win = sliding_window_view(s_img, (th, tw, 4))[:, :, 0]
            d = float(np.abs(win - tmpl).mean(axis=(2, 3, 4)).min())
            if d < best[0]:
                best = (d, float(s))
    return best[1]


STANDING = {"idle", "aim_side", "aim_high", "aim_up", "aim_low", "aim_down", "ult"}


def body_height(frame: Image.Image) -> int:
    """Head-to-sole rows, skipping thin rows on top (a raised hand or kunai)."""
    m = np.array(frame)[:, :, 3] > 100
    wide = m.sum(1) >= 0.085 * m.shape[0]
    top = int(np.argmax(wide))
    bottom = int(np.where(m.any(1))[0].max())
    return bottom - top + 1


# --- 3/4. pixel art ----------------------------------------------------------------

def downsample(frame: Image.Image, scale: float) -> np.ndarray:
    """Alpha-weighted box filter to the texel grid, binary alpha (no halo)."""
    w = max(1, round(frame.width * scale))
    h = max(1, round(frame.height * scale))
    a = np.asarray(frame, dtype=np.float32) / 255.0
    pre = np.concatenate([a[:, :, :3] * a[:, :, 3:4], a[:, :, 3:4]], 2)
    big = Image.fromarray((pre * 255).astype(np.uint8), "RGBA")
    small = np.asarray(big.resize((w, h), Image.BOX), dtype=np.float32) / 255.0
    alpha = small[:, :, 3]
    rgb = small[:, :, :3] / np.maximum(alpha[:, :, None], 1e-4)
    keep = alpha >= 0.5
    out = np.zeros((h, w, 4), np.float32)
    out[:, :, :3] = np.clip(rgb, 0, 1)
    out[:, :, 3] = keep
    return out


def despeckle(mask: np.ndarray) -> np.ndarray:
    """Drop isolated opaque texels with fewer than 2 opaque 4-neighbours."""
    p = np.pad(mask, 1)
    n = p[:-2, 1:-1].astype(int) + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]
    return mask & (n >= 2)


def outline(rgba: np.ndarray) -> np.ndarray:
    """Add a 1 px dark border outside the silhouette (4-connected), enlarging the canvas by 1."""
    h, w = rgba.shape[:2]
    out = np.zeros((h + 2, w + 2, 4), np.uint8)
    out[1:-1, 1:-1] = rgba
    m = out[:, :, 3] > 0
    p = np.pad(m, 1)
    ring = (p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:]) & ~m
    out[ring, :3] = OUTLINE
    out[ring, 3] = 255
    return out


def palette(frames: list[np.ndarray], colors: int) -> Image.Image:
    px = np.concatenate([f[f[:, :, 3] > 0][:, :3] for f in frames])
    rng = np.random.default_rng(7)
    px = px[rng.choice(px.shape[0], min(px.shape[0], 200000), replace=False)]
    strip = Image.fromarray((px[None] * 255).astype(np.uint8), "RGB")
    return strip.quantize(colors=colors, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)


def quantize(frame: np.ndarray, pal: Image.Image) -> np.ndarray:
    rgb = Image.fromarray((frame[:, :, :3] * 255).astype(np.uint8), "RGB")
    q = np.array(rgb.quantize(palette=pal, dither=Image.Dither.NONE).convert("RGB"))
    out = np.zeros(frame.shape[:2] + (4,), np.uint8)
    mask = despeckle(frame[:, :, 3] > 0)
    out[mask, :3] = q[mask]
    out[mask, 3] = 255
    return out


# --- 5. pivots ---------------------------------------------------------------------

def pivot(rgba: np.ndarray, ground: bool) -> tuple[int, int]:
    """Sole pivot: lowest opaque row; x = median of the upper body (torso + head)."""
    m = rgba[:, :, 3] > 0
    rows = np.where(m.any(1))[0]
    bottom, top = int(rows.max()), int(rows.min())
    upper = m[top: top + max(4, int((bottom - top) * 0.45))]
    xs = np.where(upper)[1]
    px = int(np.median(xs)) if xs.size else rgba.shape[1] // 2
    return px, bottom


# --- 6. pack -----------------------------------------------------------------------

def pack(clips: dict[str, list[np.ndarray]], pivots: dict[str, list[tuple[int, int]]]):
    x = y = PAD
    row_h = 0
    rects: dict[str, list[list[int]]] = {}
    placed = []
    for name in CLIP_ORDER:
        if name not in clips:
            continue
        for img, (px, py) in zip(clips[name], pivots[name]):
            h, w = img.shape[:2]
            if x + w + PAD > SHEET_W:
                x, y = PAD, y + row_h + PAD
                row_h = 0
            placed.append((img, x, y))
            rects.setdefault(name, []).append([x, y, w, h, px, py])
            x += w + PAD
            row_h = max(row_h, h)
    height = y + row_h + PAD
    sheet = np.zeros((height * 2, SHEET_W, 4), np.uint8)
    for img, x0, y0 in placed:
        h, w = img.shape[:2]
        sheet[y0:y0 + h, x0:x0 + w] = img
        m = img[:, :, 3] > 0
        p = np.pad(m, 1)
        ring = (p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:]) & m & ~(
            p[:-2, 1:-1] & p[2:, 1:-1] & p[1:-1, :-2] & p[1:-1, 2:])
        rim = sheet[height + y0:height + y0 + h, x0:x0 + w]
        rim[ring] = (255, 255, 255, 255)
    return sheet, rects


def write_atlas(rects: dict[str, list[list[int]]], path: Path) -> None:
    lines = [
        "extends RefCounted",
        "",
        "## Baked by tools/itachi_opus_cast.py (Itachi · Opus 5.5) in HD 2x pixel art.",
        "## Frame format: [x, y, width, height, pivot_x, pivot_y]; the pivot is under the soles.",
        "## The colours fill the top half of cast.png and a 1 px rim mask the bottom half.",
        "const DENSITY := 2.0",
        "const STAND_HEIGHT := %d" % STAND_H,
        "const CLIPS := {",
    ]
    for name in CLIP_ORDER:
        frames = ", ".join("[" + ", ".join(str(int(v)) for v in r) + "]" for r in rects[name])
        lines.append(f'\t"{name}": [{frames}],')
    lines.append("}")
    path.write_text("\n".join(lines) + "\n")


def portrait() -> None:
    src = Image.open(SRC / "portrait.png").convert("RGB")
    # 16:9 card at 384x225 like the other dev heroes; crop centred on the face.
    w, h = src.size
    target = 384 / 225
    cw = min(w, int(h * target))
    ch = int(cw / target)
    x0 = max(0, min(w - cw, int(w * 0.62) - cw // 2))
    card = src.crop((x0, 0, x0 + cw, ch)).resize((384, 225), Image.BOX)
    # Pixel-art finish: shared 48-colour palette, no dithering.
    card = card.quantize(colors=48, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).convert("RGBA")
    (OUT / "ui").mkdir(parents=True, exist_ok=True)
    card.save(OUT / "ui" / "itachi.png")


def bake() -> None:
    anchor_frames = sheet_frames("idle")
    head = head_template(anchor_frames[0])
    anchor_h = float(np.median([f.height for f in anchor_frames]))
    raw: dict[str, list[np.ndarray]] = {}
    ground: dict[str, bool] = {}
    report = []
    for sheet, (count, splits) in SHEETS.items():
        frames = sheet_frames(sheet)
        # The head is measured on the standing poses only: a body lying on the floor
        # (death 3-5) would match a tilted head at the wrong size.
        if sheet in STANDING:
            body = float(np.median([body_height(f) for f in frames]))
            scale = (STAND_H - 2) / body   # the 1 px outline adds a row above and below
            report.append(f"{sheet:17s} body {body:.0f} px -> {STAND_H} px")
        else:
            probe = frames[:2] if sheet == "death" else frames
            rel = float(np.max([head_scale(f, head) for f in probe])) if sheet == "death" \
                else float(np.median([head_scale(f, head) for f in probe]))
            scale = (STAND_H - 2) / (anchor_h * rel)
            report.append(f"{sheet:17s} head x{rel:.2f} -> {STAND_H} px standing")
        for clip, a, b, on_ground in splits:
            raw[clip] = [downsample(f, scale) for f in frames[a:b]]
            ground[clip] = on_ground
    pal = palette([f for fs in raw.values() for f in fs], COLORS)
    clips: dict[str, list[np.ndarray]] = {}
    for clip, frames in raw.items():
        clips[clip] = [outline(quantize(f, pal)) for f in frames]
    # Derived clips sharing painted poses (impact first for every melee variant).
    clips["air_dash"] = clips["dash"][:3]
    ground["air_dash"] = False
    ground["ult_melee"] = True
    pivots = {name: [pivot(f, ground[name]) for f in clips[name]] for name in CLIP_ORDER if name != "ult_melee"}
    sheet, rects = pack(clips, pivots)
    # ult_melee reuses the painted melee cells (impact on frame 0), no duplicate pixels.
    rects["ult_melee"] = [list(r) for r in rects["melee"]]
    OUT.mkdir(parents=True, exist_ok=True)
    Image.fromarray(sheet, "RGBA").save(OUT / "cast.png")
    write_atlas(rects, OUT / "atlas.gd")
    portrait()
    print("\n".join(report))
    print(f"atlas {sheet.shape[1]}x{sheet.shape[0]} · {sum(len(v) for v in rects.values())} frames · palette {COLORS}")


if __name__ == "__main__":
    argparse.ArgumentParser(description=__doc__.splitlines()[0]).parse_args()
    bake()
