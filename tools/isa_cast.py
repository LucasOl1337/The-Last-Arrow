#!/usr/bin/env python3
"""Bake Isa's 10 prototype archers from tools/isa_src/ into game/dev/isa/.

Reads each 3-pose sheet (idle, aim, dash on a magenta background), removes only
the exterior magenta backdrop via border flood-fill (preserving legitimate
purple/pink pixels on Ameixa and Coral), scales every archer to the same 2x
pixel-art height as Mizu (~111 px standing), packs a unified atlas with its
bottom-half rim mask, writes game/dev/isa/atlas.gd, and crops 384x225 portraits
into game/dev/isa/ui/<name>.png.
"""

from __future__ import annotations

import collections
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "tools" / "isa_src"
OUT = ROOT / "game" / "dev" / "isa"
UI_OUT = OUT / "ui"

# Target standing height in sprite texels (2x HD pixel art, matching Mizu).
TARGET_IDLE_H = 111
PADDING = 4

ORDER = [
    ("brasa", "Brasa", "ff5a36", (46, 18, 16)),
    ("musgo", "Musgo", "6ec856", (18, 38, 22)),
    ("sol", "Sol", "f2c94c", (46, 36, 16)),
    ("ameixa", "Ameixa", "a864ff", (30, 18, 44)),
    ("coral", "Coral", "ff7ea8", (44, 22, 30)),
    ("cinza", "Cinza", "cfd6dc", (28, 31, 36)),
    ("ambar", "Âmbar", "e09145", (42, 26, 16)),
    ("veneno", "Veneno", "8ce838", (22, 40, 16)),
    ("rubi", "Rubi", "e83850", (44, 16, 22)),
    ("ferrugem", "Ferrugem", "d97036", (42, 24, 18)),
]


def is_magenta(r: np.ndarray, g: np.ndarray, b: np.ndarray, strict: bool = True) -> np.ndarray:
    if strict:
        return ((r - g) > 65) & ((b - g) > 65) & (np.abs(r - b) < 95) & (g < 140)
    # Slightly wider fringe check for pixels directly touching the cleared backdrop.
    return ((r - g) > 35) & ((b - g) > 35) & (np.abs(r - b) < 110) & (g < 165)


def remove_backdrop(rgb: np.ndarray) -> np.ndarray:
    """Flood-fill exterior magenta from image edges and strip 1-pass magenta fringe."""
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

    # Also clear interior enclosed magenta holes (e.g., between bow string and body)
    # using a very tight pure-magenta threshold so Ameixa's purple clothes stay untouched.
    pure_magenta = (r > 210) & (b > 210) & (g < 70)
    bg |= pure_magenta

    # Clear 2 passes of soft magenta fringe strictly adjacent to background.
    fringe_cand = is_magenta(r, g, b, strict=False)
    for _ in range(2):
        adj = np.zeros_like(bg)
        adj[1:, :] |= bg[:-1, :]
        adj[:-1, :] |= bg[1:, :]
        adj[:, 1:] |= bg[:, :-1]
        adj[:, :-1] |= bg[:, 1:]
        bg |= adj & fringe_cand

    alpha = np.where(bg, 0, 255).astype(np.uint8)
    out = np.dstack([rgb, alpha])
    out[bg, :3] = 0
    return out


def split_three_poses(rgba: np.ndarray) -> list[np.ndarray]:
    """Find the two cleanest vertical valleys splitting idle, aim and dash."""
    h, w, _ = rgba.shape
    col_counts = (rgba[..., 3] > 0).sum(axis=0)

    def best_split(lo: int, hi: int) -> int:
        window = col_counts[lo:hi]
        min_val = int(window.min())
        # Pick the midpoint of the widest contiguous run at min_val (usually 0).
        zeros = np.where(window == min_val)[0]
        return lo + int(zeros[len(zeros) // 2])

    s1 = best_split(int(w * 0.28), int(w * 0.40))
    s2 = best_split(int(w * 0.60), int(w * 0.72))
    slices = [(0, s1), (s1, s2), (s2, w)]

    poses: list[np.ndarray] = []
    for x0, x1 in slices:
        sub = rgba[:, x0:x1]
        ys, xs = np.where(sub[..., 3] > 0)
        assert len(ys) > 0, f"Empty pose slice {(x0, x1)}"
        crop = sub[ys.min() : ys.max() + 1, xs.min() : xs.max() + 1]
        poses.append(crop)
    return poses


def scale_pose(crop: np.ndarray, scale: float) -> Image.Image:
    h, w, _ = crop.shape
    nw = max(1, round(w * scale))
    nh = max(1, round(h * scale))
    im = Image.fromarray(crop, "RGBA").resize((nw, nh), Image.BOX)
    arr = np.asarray(im).copy()
    mask = arr[..., 3] >= 128
    arr[..., 3] = np.where(mask, 255, 0)
    arr[~mask, :3] = 0
    return Image.fromarray(arr, "RGBA")


def find_pivot(im: Image.Image) -> tuple[int, int]:
    """Compute soles pivot (foot centre x, bottom y) from the lower 15% of opaque pixels."""
    arr = np.asarray(im)
    ys, xs = np.where(arr[..., 3] > 0)
    bottom = int(ys.max())
    foot_band = xs[ys >= bottom - max(2, int(im.height * 0.14))]
    px = int(round((int(foot_band.min()) + int(foot_band.max())) * 0.5))
    py = bottom + 1
    return px, py


def make_portrait(idle_crop: np.ndarray, bg_rgb: tuple[int, int, int], accent_hex: str) -> Image.Image:
    """Create a 384x225 portrait card matching official SPLASH proportions."""
    w, h = 384, 225
    canvas = Image.new("RGBA", (w, h), (*bg_rgb, 255))
    draw = ImageDraw.Draw(canvas)
    ar = int(accent_hex[0:2], 16)
    ag = int(accent_hex[2:4], 16)
    ab = int(accent_hex[4:6], 16)
    # Subtle vertical gradient + soft halo behind head.
    for y in range(h):
        t = y / max(1, h - 1)
        c = (
            int(bg_rgb[0] * (1.15 - 0.55 * t)),
            int(bg_rgb[1] * (1.15 - 0.55 * t)),
            int(bg_rgb[2] * (1.15 - 0.55 * t)),
            255,
        )
        draw.line([(0, y), (w, y)], fill=c)
    halo = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    hdraw = ImageDraw.Draw(halo)
    hdraw.ellipse((w // 2 - 115, 8, w // 2 + 115, 215), fill=(ar, ag, ab, 44))
    hdraw.ellipse((w // 2 - 75, 28, w // 2 + 75, 175), fill=(ar, ag, ab, 56))
    canvas = Image.alpha_composite(canvas, halo)

    # Crop upper 68% of the idle pose (head + shoulders + bow) and scale crisply.
    ch, cw, _ = idle_crop.shape
    bust = idle_crop[: max(1, int(ch * 0.72)), :]
    ys, xs = np.where(bust[..., 3] > 0)
    bust = bust[ys.min() : ys.max() + 1, xs.min() : xs.max() + 1]
    bh, bw, _ = bust.shape
    k = min((w - 28) / bw, (h - 14) / bh)
    scaled = Image.fromarray(bust, "RGBA").resize((max(1, round(bw * k)), max(1, round(bh * k))), Image.BOX)
    sarr = np.asarray(scaled).copy()
    mask = sarr[..., 3] >= 120
    sarr[..., 3] = np.where(mask, 255, 0)
    sarr[~mask, :3] = 0
    scaled = Image.fromarray(sarr, "RGBA")

    ox = (w - scaled.width) // 2
    oy = h - scaled.height + 6
    canvas.alpha_composite(scaled, (ox, max(4, oy)))
    return canvas.convert("RGBA")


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


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    UI_OUT.mkdir(parents=True, exist_ok=True)

    rows: list[tuple[str, list[tuple[str, Image.Image, tuple[int, int]]]]] = []
    max_row_w = 0
    total_h = PADDING

    for key, _label, tint_hex, bg_rgb in ORDER:
        src_path = SRC / f"{key}.png"
        rgb = np.asarray(Image.open(src_path).convert("RGB"))
        rgba = remove_backdrop(rgb)
        raw_poses = split_three_poses(rgba)
        idle_h = raw_poses[0].shape[0]
        scale = TARGET_IDLE_H / float(idle_h)

        pose_entries = []
        row_w = PADDING
        row_h = 0
        for name, raw in zip(("idle", "aim", "dash"), raw_poses):
            im = scale_pose(raw, scale)
            piv = find_pivot(im)
            pose_entries.append((name, im, piv))
            row_w += im.width + PADDING
            row_h = max(row_h, im.height)

        portrait = make_portrait(raw_poses[0], bg_rgb, tint_hex)
        portrait.save(UI_OUT / f"{key}.png", optimize=True)

        rows.append((key, pose_entries))
        max_row_w = max(max_row_w, row_w)
        total_h += row_h + PADDING

    top_half = Image.new("RGBA", (max_row_w, total_h), (0, 0, 0, 0))
    clips: dict[str, dict[str, list[list[int]]]] = {}

    y = PADDING
    for key, pose_entries in rows:
        clips[key] = {}
        x = PADDING
        row_h = 0
        for name, im, (px, py) in pose_entries:
            top_half.paste(im, (x, y))
            clips[key][name] = [[x, y, im.width, im.height, px, py]]
            x += im.width + PADDING
            row_h = max(row_h, im.height)
        y += row_h + PADDING

    rim_half = build_rim_mask(top_half)
    atlas_img = Image.new("RGBA", (max_row_w, total_h * 2), (0, 0, 0, 0))
    atlas_img.paste(top_half, (0, 0))
    atlas_img.paste(rim_half, (0, total_h))
    atlas_img.save(OUT / "cast.png", optimize=True)

    lines = [
        "extends RefCounted",
        "",
        "## Baked by tools/isa_cast.py from tools/isa_src/ (10 Isa prototype archers).",
        "## Frame format: [x, y, width, height, pivot_x, pivot_y] at 2x HD pixel art density.",
        "const CLIPS := {",
    ]
    for key, _, _, _ in ORDER:
        c = clips[key]
        lines.append(
            f'\t"{key}": {{"idle": {c["idle"]}, "aim": {c["aim"]}, "dash": {c["dash"]}}},'
        )
    lines.append("}")
    lines.append("")
    (OUT / "atlas.gd").write_text("\n".join(lines), encoding="utf-8")
    print(f"Baked {len(ORDER)} archers into {OUT / 'cast.png'} ({atlas_img.size}) and {UI_OUT}")


if __name__ == "__main__":
    main()
