#!/usr/bin/env python3
"""Guts · Video2Sprite with Grok Imagine Video 1.5 (benchmark slug `grokvid_opus`).

Pipeline
  1. anchors (already in .local/guts-bench/grokvid_opus/raw): clean still poses from 9Router
     `cx/gpt-image-2.6-sunburst` (Normal + Berserker anchors, key poses drawn next to a calibration copy of the
     standing anchor so every key pose shares ONE body scale). Stills are only used as first/last/keyframes.
  2. `prep`  : composes every still onto a 1280x720 flat #00FF00 canvas with ONE fixed body scale
               (standing head-to-sole = STAND_H px, soles on BASE_Y, torso centred on TORSO_X).
  3. `video` : Grok Imagine Video 1.5 (`si-grok-video/scripts/grok-video.sh`, 720p, 16:9) with image + last_frame
               (+ --keyframe) and a locked static camera prompt. All motion comes from these videos.
  4. `bake`  : ffmpeg frame dump -> chroma key + despill -> frame selection per clip -> ONE global scale
               (114 / STAND_H, never per-clip bbox normalisation) -> OKLab palette quantisation, binary alpha,
               1 px #0d0a12 outline -> torso-median sole_pivot_x, boot-line sole_pivot_y -> atlas + .gd + portrait.

    PY=.local/guts-lab/vid2spr/venv/bin/python
    $PY tools/guts_grokvid_opus_cast.py prep
    $PY tools/guts_grokvid_opus_cast.py video [--only idle walk] [--jobs 3]
    $PY tools/guts_grokvid_opus_cast.py bake
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
WORK = ROOT / ".local/guts-bench/grokvid_opus"
RAW = WORK / "raw"
KEYS = WORK / "keys"
VIDEOS = WORK / "videos"
FRAMES = WORK / "frames"
PREVIEW = WORK / "preview"
OUT_ATLAS = ROOT / "game/dev/cast/knight_guts_grokvid_opus.png"
OUT_GD = ROOT / "game/dev/cast/guts_grokvid_opus_atlas.gd"
OUT_PORTRAIT = ROOT / "game/dev/ui/guts_grokvid_opus.png"
GROK = Path.home() / ".agents/skills/si-grok-video/scripts/grok-video.sh"

CANVAS = (1280, 720)
GREEN = (0, 255, 0)
STAND_H = 400        # standing anchor head-to-sole in the video canvas (px)
BASE_Y = 650         # sole line in the video canvas
TORSO_X = 600        # torso median x in the video canvas
DENSITY = 2.0
TARGET_H = 114       # head-to-sole at density 2.0 (incl. 1 px outline)
SHEET_WIDTH = 2048
INK = np.array([0x0D, 0x0A, 0x12], np.uint8)
CRIMSON = ["ff2a3a", "b0142c"]


# --------------------------------------------------------------------------------------------
# Still segmentation + key-frame composition
# --------------------------------------------------------------------------------------------
def components(rgba: np.ndarray, n_fig: int = 2) -> list[np.ndarray]:
    from scipy import ndimage as ndi
    op = rgba[..., 3] >= 128
    lab, n = ndi.label(ndi.binary_dilation(op, iterations=6))
    sizes = ndi.sum(op, lab, range(1, n + 1))
    keep = [i + 1 for i in np.argsort(-sizes)[:n_fig] if sizes[i] > 0.05 * sizes.max()]
    out = []
    for k in keep:
        m = (lab == k) & (rgba[..., 3] > 0)
        out.append(m)
    out.sort(key=lambda m: np.nonzero(m)[1].mean())
    return out


def bbox(m: np.ndarray) -> tuple[int, int, int, int]:
    ys, xs = np.nonzero(m)
    return int(ys.min()), int(ys.max()) + 1, int(xs.min()), int(xs.max()) + 1


def torso_x(m: np.ndarray, top: int, h: float) -> float:
    """Median x of the upper body band (10%..62% of the standing height from the top of the head)."""
    band = m[int(top + 0.10 * h):int(top + 0.62 * h)]
    xs = np.nonzero(band)[1]
    return float(np.median(xs))


def head_x(m: np.ndarray, top: int, h: float) -> float:
    band = m[int(top):int(top + 0.22 * h)]
    xs = np.nonzero(band)[1]
    return float(np.median(xs))


def place(rgba: np.ndarray, m: np.ndarray, scale: float, dst_x: float, dst_base: float,
          src_x: float, src_base: float) -> Image.Image:
    """Paste the masked figure onto the green canvas: (src_x, src_base) lands on (dst_x, dst_base)."""
    y0, y1, x0, x1 = bbox(m)
    crop = rgba[y0:y1, x0:x1].copy()
    crop[~m[y0:y1, x0:x1]] = 0
    im = Image.fromarray(crop)
    w, h = max(1, round((x1 - x0) * scale)), max(1, round((y1 - y0) * scale))
    im = im.resize((w, h), Image.Resampling.LANCZOS)
    a = np.array(im)
    a[..., 3] = np.where(a[..., 3] >= 128, 255, 0)
    im = Image.fromarray(a)
    canvas = Image.new("RGBA", CANVAS, GREEN + (255,))
    ox = round(dst_x - (src_x - x0) * scale)
    oy = round(dst_base - (src_base - y0) * scale)
    canvas.alpha_composite(im, (ox, oy))
    return canvas.convert("RGB")


# key image name -> (source still, figure index (-1 = single), airborne lift handled by sheet offset)
KEY_SPECS = {
    "stand": ("anchor_base_v2", None),
    "ult_stand": ("anchor_ult_v2", None),
}
for _n in ["melee", "aim", "aim_up", "aim_high", "aim_low", "aim_down", "crouch", "dash", "jump", "fall", "wall",
           "air_melee", "death"]:
    KEY_SPECS[_n] = (f"pose_{_n}", 1)
KEY_SPECS["ult_melee"] = ("pose_melee_ult", 1)
for _p in ("", "ult_"):
    KEY_SPECS[f"{_p}walk_a"] = (f"pose_{_p}walk", 1)
    KEY_SPECS[f"{_p}walk_b"] = (f"pose_{_p}walk", 2)
for _n in ["crouch", "dash", "jump", "fall", "wall", "air_melee"]:
    KEY_SPECS[f"ult_{_n}"] = (f"pose_ult_{_n}", 1)


def cmd_prep(_args) -> None:
    KEYS.mkdir(parents=True, exist_ok=True)
    info = {}
    for key, (src, idx) in KEY_SPECS.items():
        rgba = np.array(Image.open(RAW / f"{src}.png").convert("RGBA"))
        comps = components(rgba, 3 if "walk" in key else 2)
        calib = comps[0] if idx is not None else max(comps, key=lambda m: m.sum())
        cy0, cy1, _, _ = bbox(calib)
        ch = cy1 - cy0
        scale = STAND_H / ch
        tx = torso_x(calib, cy0, ch)
        if idx is None:
            img = place(rgba, calib, scale, TORSO_X, BASE_Y, tx, cy1)
        else:
            fig = comps[idx]
            fy0, fy1, _, _ = bbox(fig)
            # horizontal: align the figure's head column with the calibration's head column, then put the
            # calibration torso on TORSO_X; vertical: keep the sheet-relative offset to the calibration sole line.
            fx = head_x(fig, fy0, ch) - (head_x(calib, cy0, ch) - tx)
            if key.endswith("death"):
                fx = (bbox(fig)[2] + bbox(fig)[3]) / 2
            img = place(rgba, fig, scale, TORSO_X if not key.endswith("death") else 640, BASE_Y, fx, cy1)
        img.save(KEYS / f"{key}.png")
        info[key] = {"src": src, "calib_h": ch, "scale": round(scale, 4)}
        print(f"{key:14s} calib_h={ch} scale={scale:.4f}", flush=True)
    (KEYS / "keys.json").write_text(json.dumps(info, indent=1))


# --------------------------------------------------------------------------------------------
# Grok Imagine Video 1.5 clips
# --------------------------------------------------------------------------------------------
CAM = ("Locked static orthographic side-view camera, NO camera zoom, NO camera pan, NO camera shake, the framing "
       "never changes. Solid flat pure #00FF00 green background the whole time, no floor, no shadow, no particles, "
       "no text. 2D HD pixel-art sprite animation, crisp pixels, the character keeps exactly the same size, design "
       "and colors in every frame, always facing right. The Dragonslayer greatsword stays rigid and never wobbles "
       "or bends, and never passes over or behind his head. ")

# name -> (first, last, [(key, t)], duration, prompt)
VIDEO_SPECS: dict[str, tuple] = {}


def _v(name, first, last, kfs, dur, body):
    VIDEO_SPECS[name] = (first, last, kfs, dur, CAM + body)


for _p, _who in (("", "The armored swordsman Guts"), ("ult_", "Guts in the black wolf-helmet Berserker Armor")):
    _s = _p + "stand"
    _v(_p + "idle", _s, _s, [], 4, f"{_who} stands still in place, a calm heavy idle: only a slow subtle breath, "
       "chest and shoulders rise and fall slightly, the cape hem sways very gently. Boots never move, the sword stays "
       "resting on his shoulder. No wind.")
    _v(_p + "walk", _p + "walk_a", _p + "walk_a", [(_p + "walk_b", 1.0), (_p + "walk_a", 2.0), (_p + "walk_b", 3.0)], 4, f"{_who} walks IN PLACE like on a treadmill, a steady heavy marching walk cycle "
       "facing right: alternate legs stepping forward and back, arms and cape swinging naturally, the Dragonslayer "
       "resting on his right shoulder with the blade pointing down and back behind him the whole time (it never rises). His body stays at the same spot in the center of the frame, "
       "he does not travel across the screen.")
    _v(_p + "melee", _s, _s, [(_p + "melee", 1.6)], 4, f"{_who} performs one heavy horizontal Dragonslayer slash: "
       "he quickly lifts the sword off his shoulder, swings it forward in a powerful horizontal arc to the right at "
       "waist height into a wide lunge, holds the impact, then pulls the sword back onto his shoulder and returns to "
       "the calm standing pose. He stays in place.")
    _v(_p + "air", _s, _s, [(_p + "jump", 1.2), (_p + "fall", 2.6)], 5, f"{_who} crouches and jumps straight up in "
       "place, rises with knees tucked, reaches the apex, falls back down with legs reaching down and the cape "
       "flaring up, lands heavily on the same spot with bent knees and stands back up. Sword stays on the shoulder.")
    _v(_p + "crouch", _s, _p + "crouch", [], 3, f"{_who} bends his knees and sinks into a deep low crouch in place, "
       "then holds the crouch breathing slowly. Head and torso keep the same size, only the legs fold.")
    _v(_p + "dash", _s, _s, [(_p + "dash", 1.2)], 4, f"{_who} bursts into a fast forward dash lunge to the right "
       "staying near the same spot: body pitched forward, back leg extended, cape streaming straight back, sword "
       "flat along his back; then brakes and recovers to the calm standing pose.")
    _v(_p + "air_dash", _p + "jump", _p + "fall", [(_p + "dash", 1.5)], 4, f"{_who} is in mid-air and does a fast "
       "horizontal AIR DASH to the right staying in the same area of the frame: body stretched horizontally forward, "
       "legs trailing, cape streaming straight back, sword flat along his back, then starts to fall.")
    _v(_p + "air_melee", _p + "jump", _p + "fall", [(_p + "air_melee", 1.4)], 4, f"{_who} is in mid-air and swings "
       "the Dragonslayer in a powerful forward-downward cleave in front of him, follows through, then pulls the sword "
       "back toward his shoulder while starting to fall. He stays in the same area of the frame.")
    _v(_p + "wall", _p + "wall", _p + "wall", [], 3, f"{_who} clings with his back against an invisible wall on the "
       "left, sliding down very slowly, the cape fluttering slightly upward, the sword vertical along his back.")

_v("death", "stand", "death", [], 4, "The armored swordsman Guts is struck, staggers backward, drops to one knee, "
   "then collapses onto his back and lies motionless on the ground with the Dragonslayer beside him.")
for _d, _desc in (("aim", "straight forward to the right"), ("aim_up", "straight up"), ("aim_high", "diagonally up-right"),
                  ("aim_low", "diagonally down-right"), ("aim_down", "straight down")):
    _v(_d, _d, _d, [], 4, f"The armored swordsman Guts holds his iron left arm with the wrist mini-crossbow aimed "
       f"{_desc}, perfectly steady with a subtle breath for a moment, then fires one bolt: a small orange-white spark "
       "at the crossbow, a short recoil kick of the forearm and a tiny smoke puff, then the arm settles back to exactly "
       "the same aim. The arm direction never changes. Boots planted, sword stays on the right shoulder.")
# v2 of aim_down: the first take lifted the sword over the head; pin the aim pose in the middle as well.
VIDEO_SPECS["aim_down"] = ("aim_down", "aim_down", [("aim_down", 2.0)], 4, CAM + "The armored swordsman Guts keeps "
    "his iron left arm pointing straight DOWN at the floor with the wrist mini-crossbow, perfectly steady, fires one "
    "bolt downward with a small orange-white spark and a tiny recoil, then settles. His RIGHT hand never moves: the "
    "Dragonslayer stays resting on his right shoulder with the blade pointing DOWN and BACK behind him the entire "
    "time; the sword never lifts, never rotates and never points up. Boots planted, only a subtle breath.")


def run_video(name: str) -> tuple[str, int, str]:
    first, last, kfs, dur, prompt = VIDEO_SPECS[name]
    out = VIDEOS / f"{name}.mp4"
    cmd = [str(GROK), str(out), prompt, str(KEYS / f"{first}.png"), str(dur), "16:9", "720p", str(KEYS / f"{last}.png")]
    for k, t in kfs:
        cmd += ["--keyframe", f"{KEYS / (k + '.png')}@{t}"]
    p = subprocess.run(cmd, capture_output=True, text=True)
    (VIDEOS / f"{name}.log").write_text(p.stdout + p.stderr)
    return name, p.returncode, (p.stderr.strip().splitlines() or [""])[-1]


def cmd_video(args) -> None:
    VIDEOS.mkdir(parents=True, exist_ok=True)
    todo = [n for n in VIDEO_SPECS if (not args.only or n in args.only) and (args.force or not (VIDEOS / f"{n}.mp4").exists())]
    print(f"{len(todo)} clips: {todo}", flush=True)
    quota = False
    with ThreadPoolExecutor(args.jobs) as ex:
        futs = [ex.submit(run_video, n) for n in todo]
        for f in as_completed(futs):
            n, rc, msg = f.result()
            print(f"[{'OK' if rc == 0 else 'FAIL'} rc={rc}] {n}: {msg}", flush=True)
            if rc == 42:
                quota = True
    if quota:
        print("QUOTA: grok-video.sh exited 42 (subscription limit)", flush=True)
        sys.exit(42)


# --------------------------------------------------------------------------------------------
# Bake
# --------------------------------------------------------------------------------------------
REQUIRED = ["idle", "walk", "jump", "fall", "crouch", "land", "wall", "dash", "air_dash", "melee", "air_melee",
            "death", "aim", "shoot", "aim_up", "aim_high", "aim_low", "aim_down", "shoot_up", "shoot_high",
            "shoot_low", "shoot_down", "ult_idle", "ult_walk", "ult_jump", "ult_fall", "ult_crouch", "ult_land",
            "ult_wall", "ult_dash", "ult_air_dash", "ult_melee", "ult_air_melee"]
AIRBORNE = {"jump", "fall", "air_dash", "air_melee", "wall"}


def _even(a: int, b: int, n: int) -> list[int]:
    return [int(round(a + (b - a) * i / n)) for i in range(n)]


# clip -> (video, [0-based video frame indices]). Chosen by eye on the contact sheets in preview/:
# impact first for every melee, sword never above/behind the head, blurred transition frames skipped.
SELECT: dict[str, tuple[str, list[int]]] = {
    "idle": ("idle", _even(0, 96, 8)),
    "walk": ("walk", _even(0, 48, 16)),          # measured loop period: 48 frames (frame 48 ~= frame 0)
    "melee": ("melee", [26, 28, 40, 64, 79, 81, 90, 95]),  # 84-88 skipped: blade crosses over the head
    "air_melee": ("air_melee", [27, 33, 40, 45, 63, 69, 78, 90]),
    "jump": ("air", [30, 33, 36, 39, 42, 45, 48]),
    "fall": ("air", [51, 54, 57, 60, 63, 66, 69]),
    "land": ("air", [72, 78, 102, 106, 111]),
    "crouch": ("crouch", [6, 12, 16, 20, 26, 48, 72]),
    "dash": ("dash", [14, 16, 19, 22, 25, 28, 34]),
    "air_dash": ("air_dash", _even(8, 84, 7)),
    "wall": ("wall", _even(0, 72, 5)),
    "death": ("death", [3, 9, 24, 33, 48, 54, 63, 75]),
    "ult_idle": ("ult_idle", _even(0, 96, 8)),
    "ult_walk": ("ult_walk", _even(0, 49, 16)),  # measured loop period: ~49 frames
    "ult_melee": ("ult_melee", [26, 28, 44, 66, 72, 74, 88, 94]),
    "ult_air_melee": ("ult_air_melee", [24, 36, 54, 69, 75, 87, 93, 96]),
    "ult_jump": ("ult_air", [24, 28, 32, 36, 40, 44, 48]),
    "ult_fall": ("ult_air", [51, 54, 57, 60, 63, 66, 69]),
    "ult_land": ("ult_air", [72, 78, 96, 102, 106]),
    "ult_crouch": ("ult_crouch", [6, 12, 16, 20, 26, 48, 72]),
    "ult_dash": ("ult_dash", None),               # auto: widest (lunge) frames
    "ult_air_dash": ("ult_air_dash", _even(12, 88, 7)),
    "ult_wall": ("ult_wall", _even(0, 72, 5)),
}
SHOOT_DIRS = {"": "aim", "_up": "aim_up", "_high": "aim_high", "_low": "aim_low", "_down": "aim_down"}


def load_frame(video: str, idx: int) -> np.ndarray:
    return np.array(Image.open(FRAMES / video / f"{idx + 1:03d}.png").convert("RGB"))


def chroma(rgb: np.ndarray) -> np.ndarray:
    """Chroma key + despill -> RGBA (binary alpha). Background = any saturated green (the Grok backdrop flickers
    between #00ff00 and a lighter mint); tiny specks / translucent smoke puffs are dropped."""
    import cv2
    from scipy import ndimage as ndi
    hsv = cv2.cvtColor(rgb, cv2.COLOR_RGB2HSV).astype(int)
    a = rgb.astype(int)
    mx = np.maximum(a[..., 0], a[..., 2])
    bg = (hsv[..., 0] >= 38) & (hsv[..., 0] <= 88) & (hsv[..., 1] >= 50) & (a[..., 1] > mx + 25)
    fg = ndi.binary_opening(~bg, iterations=1)
    lab, n = ndi.label(fg)
    if n:
        sz = ndi.sum(fg, lab, range(1, n + 1))
        fg = np.isin(lab, 1 + np.nonzero(sz >= 150)[0])
    # 1 px fringe erosion only where the pixel is still green-tinted
    edge = fg & ~ndi.binary_erosion(fg)
    fg &= ~(edge & (a[..., 1] > mx + 8))
    out = np.zeros(rgb.shape[:2] + (4,), np.uint8)
    g = np.minimum(a[..., 1], np.maximum(mx, (a[..., 0] + a[..., 2]) // 2 + 6))  # despill
    out[..., 0], out[..., 1], out[..., 2] = a[..., 0], g, a[..., 2]
    out[..., 3] = np.where(fg, 255, 0)
    return out


def hex_rgb(c: str) -> np.ndarray:
    return np.array([int(c[i:i + 2], 16) for i in (0, 2, 4)], np.float64)


def oklab(rgb: np.ndarray) -> np.ndarray:
    c = np.asarray(rgb, np.float64) / 255.0
    c = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    m1 = np.array([[0.4122214708, 0.5363325363, 0.0514459929],
                   [0.2119034982, 0.6806995451, 0.1073969566],
                   [0.0883024619, 0.2817188376, 0.6299787005]])
    lms = np.cbrt(c @ m1.T)
    m2 = np.array([[0.2104542553, 0.7936177850, -0.0040720468],
                   [1.9779984951, -2.4285922050, 0.4505937099],
                   [0.0259040371, 0.7827717662, -0.8086757660]])
    return lms @ m2.T


def build_palette(samples: np.ndarray, k: int = 24, seed: int = 7) -> np.ndarray:
    rng = np.random.default_rng(seed)
    X = oklab(samples) * np.array([1.0, 1.7, 1.7])
    cent = [X[rng.integers(len(X))]]
    for _ in range(1, k):
        d = np.min(((X[:, None] - np.array(cent)[None]) ** 2).sum(-1), 1)
        cent.append(X[rng.choice(len(X), p=d / d.sum())])
    cent = np.array(cent)
    for _ in range(30):
        lab_idx = np.argmin(((X[:, None] - cent[None]) ** 2).sum(-1), 1)
        for j in range(k):
            m = lab_idx == j
            if m.any():
                cent[j] = X[m].mean(0)
    near = np.argmin(((X[None] - cent[:, None]) ** 2).sum(-1), 1)
    pal = np.vstack([[INK.astype(np.float64)], [hex_rgb(c) for c in CRIMSON], samples[near]])
    pal = np.unique(np.round(pal).astype(int), axis=0).astype(np.float64)
    return pal[np.argsort(oklab(pal)[:, 0])]


def overlap(n_src: int, start: float, step: float, n_dst: int) -> np.ndarray:
    edges = start + step * np.arange(n_dst + 1)
    px = np.arange(n_src)[None]
    lo = np.clip(edges[:-1, None], px, px + 1)
    hi = np.clip(edges[1:, None], px, px + 1)
    return (hi - lo) / step


def n4(m):
    p = np.pad(m, 1).astype(int)
    return p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]


def n8(m):
    p = np.pad(m, 1).astype(int)
    h, w = m.shape
    return sum(p[dy:dy + h, dx:dx + w] for dy in range(3) for dx in range(3)) - p[1:-1, 1:-1]


def pixelize(rgba: np.ndarray, x0: int, y0: int, S: float, pal: np.ndarray, pal_lab: np.ndarray):
    """Resample a canvas region on the ABSOLUTE canvas grid (cell j covers [j/S, (j+1)/S)), so the pixel grid
    never slides between frames (no shimmer). Returns (sprite RGBA with 1px ink outline, grid col0, grid row0)."""
    from scipy import ndimage as ndi
    H, W = rgba.shape[:2]
    a = rgba[..., 3] / 255.0
    seen = a > 0
    lab = np.zeros((H, W, 3))
    lab[seen] = oklab(rgba[seen][:, :3])
    near_edge = seen & ~ndi.binary_erosion(seen, iterations=3)
    line = near_edge & (lab[..., 0] < 0.24)
    weight = a * np.where(line, 0.4, 1.0)
    idx = np.full((H, W), -1)
    if seen.any():
        L = lab[seen]
        out = np.empty(len(L), int)
        for i in range(0, len(L), 40000):
            out[i:i + 40000] = np.argmin(((L[i:i + 40000, None] - pal_lab[None]) ** 2).sum(-1), 1)
        idx[seen] = out
    j0, i0 = int(np.floor(x0 * S)), int(np.floor(y0 * S))
    tw, th = int(np.ceil((x0 + W) * S)) - j0, int(np.ceil((y0 + H) * S)) - i0
    wx = overlap(W, j0 / S - x0, 1 / S, tw)
    wy = overlap(H, i0 / S - y0, 1 / S, th)
    cov = wy @ a @ wx.T
    votes = np.zeros((len(pal), th, tw))
    for k in np.unique(idx[idx >= 0]):
        votes[k] = wy @ (weight * (idx == k)) @ wx.T
    solid = cov >= 0.5
    p = np.pad(solid, 1)
    bridge = ((p[1:-1, :-2] & p[1:-1, 2:]) | (p[:-2, 1:-1] & p[2:, 1:-1]) |
              (p[:-2, :-2] & p[2:, 2:]) | (p[:-2, 2:] & p[2:, :-2]))
    solid |= (cov >= 0.2) & bridge
    solid &= n8(solid) > 1
    solid |= n4(solid) == 4
    lb, nc = ndi.label(solid, structure=np.ones((3, 3)))
    if nc:
        sz = ndi.sum(solid, lb, range(1, nc + 1))
        solid &= np.isin(lb, 1 + np.nonzero(sz >= 6)[0])
    pick = np.argmax(votes, 0)
    known = solid & (votes.sum(0) > 0.02)
    for _ in range(6):
        todo = solid & ~known
        if not todo.any():
            break
        for j, i in np.argwhere(todo):
            nb = [pick[j + dy, i + dx] for dy in (-1, 0, 1) for dx in (-1, 0, 1)
                  if 0 <= j + dy < th and 0 <= i + dx < tw and known[j + dy, i + dx]]
            if nb:
                v, c = np.unique(nb, return_counts=True)
                pick[j, i] = v[np.argmax(c)]
                known[j, i] = True
    keep = {int(np.argmin(((pal - hex_rgb(CRIMSON[0])) ** 2).sum(1)))}
    res = pick.copy()
    for j, i in np.argwhere(solid):
        v = pick[j, i]
        if v in keep:
            continue
        nb = [pick[j + dy, i + dx] for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1))
              if 0 <= j + dy < th and 0 <= i + dx < tw and solid[j + dy, i + dx]]
        if len(nb) >= 3 and v not in nb:
            vv, cc = np.unique(nb, return_counts=True)
            if cc.max() >= 3:
                res[j, i] = vv[np.argmax(cc)]
    out = np.zeros((th + 2, tw + 2, 4), np.uint8)
    body = np.zeros((th + 2, tw + 2), bool)
    body[1:-1, 1:-1] = solid
    col = np.zeros((th + 2, tw + 2), int)
    col[1:-1, 1:-1] = res
    outline = (n4(body) > 0) & ~body
    out[body, :3] = pal[col[body]].astype(np.uint8)
    out[body, 3] = 255
    out[outline, :3] = INK
    out[outline, 3] = 255
    return out, j0 - 1, i0 - 1


def body_metrics(spr: np.ndarray, grounded: bool, sole_row: int | None) -> tuple[int, int]:
    """sole_pivot_x = median x of the upper body band (10%..62% of the standing height below the head line);
    sole_pivot_y = boot line on the locked camera floor for grounded clips. Airborne clips: the game already moves
    the body, so the in-video jump arc must not leak in; the virtual sole sits one standing height below the head
    top (found around the torso column, ignoring a sword swung above), so head/torso stay put and limbs move."""
    op = spr[..., 3] > 0
    h, w = op.shape
    rows = np.nonzero(op.any(1))[0]
    if grounded:
        top = max(int(rows.min()), sole_row - (TARGET_H - 1))  # ignore a sword raised above the head line
    else:
        cx = int(np.median(np.nonzero(op)[1]))
        top = int(rows.min())
        for _ in range(3):
            y0, y1 = top + int(0.10 * TARGET_H), top + int(0.62 * TARGET_H)
            xs = np.nonzero(op[y0:y1])[1]
            cx = int(np.median(xs)) if len(xs) else cx
            col = np.nonzero(op[:, max(0, cx - 12):cx + 13].any(1))[0]
            top = int(col.min()) if len(col) else top
    y0, y1 = top + int(0.10 * TARGET_H), top + int(0.62 * TARGET_H)
    ys, xs = np.nonzero(op[y0:y1])
    px = int(round(float(np.median(xs)))) if len(xs) else w // 2
    py = sole_row if grounded else top + TARGET_H - 1
    return px, py


# Muzzle-flash frame of each aim clip (orange spark that is absent from frame 0; aim_up 41-42 has an arm glitch,
# so its fire sequence starts at 43). Measured with the hot-pixel diff in preview/ and checked by eye.
FIRE = {"aim": 68, "aim_up": 44, "aim_high": 68, "aim_low": 39, "aim_down": 54}


def shoot_frames(video: str) -> tuple[list[int], list[int]]:
    f = FIRE[video]
    n = len(list((FRAMES / video).glob("*.png")))
    aim = _even(6, f - 6, 5)
    shoot = [f, f + 2, f + 4, f + 7, f + 11, f + 16, f + 22]
    return aim, [min(n - 1, s) for s in shoot]


def ult_dash_frames() -> list[int]:
    n = len(list((FRAMES / "ult_dash").glob("*.png")))
    width = []
    for i in range(n):
        m = chroma(load_frame("ult_dash", i))[..., 3] > 0
        xs = np.nonzero(m.any(0))[0]
        width.append(int(xs.max() - xs.min()) if len(xs) else 0)
    wide = [i for i in range(n) if width[i] > 1.3 * width[0]]
    run = wide[0], wide[0]
    # longest consecutive lunge run
    best, cur = (wide[0], wide[0]), [wide[0], wide[0]]
    for i in wide[1:]:
        if i == cur[1] + 1:
            cur[1] = i
        else:
            cur = [i, i]
        if cur[1] - cur[0] > best[1] - best[0]:
            best = tuple(cur)
    a, b = best
    return _even(a, b, 7)


def ensure_frames() -> None:
    for v in VIDEO_SPECS:
        d = FRAMES / v
        mp4 = VIDEOS / f"{v}.mp4"
        if mp4.exists() and not (d / "001.png").exists():
            d.mkdir(parents=True, exist_ok=True)
            subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(mp4), str(d / "%03d.png")], check=True)


def cmd_bake(_args) -> None:
    ensure_frames()
    sel = dict(SELECT)
    sel["ult_dash"] = ("ult_dash", ult_dash_frames())
    for suf, vid in SHOOT_DIRS.items():
        aim, shoot = shoot_frames(vid)
        sel["aim" + suf] = (vid, aim)
        sel["shoot" + suf] = (vid, shoot)
    missing = [c for c in REQUIRED if c not in sel]
    assert not missing, missing

    # ONE global scale for every clip: the locked camera keeps the standing body at the same canvas size.
    stand = chroma(np.array(Image.open(KEYS / "stand.png").convert("RGB")))[..., 3] > 0
    rows = np.nonzero(stand.any(1))[0]
    stand_h = int(rows.max() - rows.min() + 1)
    S = (TARGET_H - 1) / stand_h
    sole_canvas = int(rows.max())
    print(f"standing canvas height {stand_h}px -> global scale {S:.5f} (all 33 clips)", flush=True)

    keyed: dict[tuple[str, int], np.ndarray] = {}
    for clip, (vid, idxs) in sel.items():
        for i in idxs:
            if (vid, i) not in keyed:
                keyed[(vid, i)] = chroma(load_frame(vid, i))
    # palette from eroded interiors of every selected frame
    from scipy import ndimage as ndi
    rng = np.random.default_rng(3)
    samp = []
    for k, fr in keyed.items():
        m = ndi.binary_erosion(fr[..., 3] > 0, iterations=3)
        px = fr[m][:, :3]
        if len(px):
            samp.append(px[rng.choice(len(px), min(500, len(px)), replace=False)])
    samp = np.vstack(samp).astype(np.float64)
    samp = samp[oklab(samp)[:, 0] > 0.16]
    pal = build_palette(samp)
    pal_lab = oklab(pal)
    print(f"palette {len(pal)} colours", flush=True)

    frames: list[tuple[np.ndarray, int, int]] = []
    table: dict[str, list[int]] = {}
    for clip in REQUIRED:
        vid, idxs = sel[clip]
        base = clip.removeprefix("ult_")
        grounded = base not in AIRBORNE
        table[clip] = []
        for i in idxs:
            fr = keyed[(vid, i)]
            ys, xs = np.nonzero(fr[..., 3])
            y0, y1 = max(0, ys.min() - 4), min(CANVAS[1], ys.max() + 5)
            x0, x1 = max(0, xs.min() - 4), min(CANVAS[0], xs.max() + 5)
            spr, gx, gy = pixelize(fr[y0:y1, x0:x1], x0, y0, S, pal, pal_lab)
            sole_row = int(np.floor(sole_canvas * S)) + 1 - gy  # +1: ink outline row under the boots
            op = spr[..., 3] > 0
            r = np.nonzero(op.any(1))[0]
            c = np.nonzero(op.any(0))[0]
            spr = spr[r.min():r.max() + 1, c.min():c.max() + 1]
            sole_row -= int(r.min())
            px, py = body_metrics(spr, grounded, sole_row)
            table[clip].append(len(frames))
            frames.append((spr, px, py))
        print(f"  {clip:14s} {vid:13s} {idxs}", flush=True)
    (WORK / "selection.json").write_text(json.dumps({c: sel[c] for c in REQUIRED}, indent=1))

    gap, x, y, shelf = 2, 2, 2, 0
    spots = []
    for spr, _, _ in frames:
        h, w = spr.shape[:2]
        if x + w + gap > SHEET_WIDTH:
            x, y, shelf = gap, y + shelf + gap, 0
        spots.append((x, y))
        x += w + gap
        shelf = max(shelf, h)
    atlas = np.zeros((y + shelf + gap, SHEET_WIDTH, 4), np.uint8)
    for (spr, _, _), (sx, sy) in zip(frames, spots):
        atlas[sy:sy + spr.shape[0], sx:sx + spr.shape[1]] = spr
    OUT_ATLAS.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(atlas).save(OUT_ATLAS, optimize=True)
    lines = ["# Generated by tools/guts_grokvid_opus_cast.py (Video2Sprite: Grok Imagine Video 1.5 720p clips with",
             "# image/last_frame/keyframes, locked static camera, ONE global body scale, OKLab palette, 1 px #0d0a12 outline).",
             f"# One entry per frame at density {DENSITY}: [x, y, w, h, sole_pivot_x, sole_pivot_y].",
             "extends RefCounted", "", f"const DENSITY := {DENSITY}", "", "const CLIPS := {"]
    for clip in REQUIRED:
        items = []
        for fi in table[clip]:
            spr, px, py = frames[fi]
            sx, sy = spots[fi]
            items.append(f"[{sx}, {sy}, {spr.shape[1]}, {spr.shape[0]}, {px}, {py}]")
        lines.append(f'\t"{clip}": [{", ".join(items)}],')
    lines.append("}")
    OUT_GD.write_text("\n".join(lines) + "\n")

    # portrait: transparent-background bust composited on a dark navy/crimson backdrop, 640x640 RGB
    im = Image.open(RAW / "portrait.png").convert("RGBA")
    s = min(im.size)
    im = im.crop(((im.width - s) // 2, (im.height - s) // 2, (im.width + s) // 2, (im.height + s) // 2)).resize((640, 640), Image.Resampling.LANCZOS)
    yy, xx = np.mgrid[0:640, 0:640]
    glow = np.clip(1 - np.hypot(xx - 400, yy - 260) / 420, 0, 1)[..., None]
    bg = (np.array([16, 20, 32]) * (1 - glow) + np.array([86, 16, 30]) * glow).astype(np.uint8)
    canvas = Image.fromarray(np.dstack([bg, np.full((640, 640), 255, np.uint8)]))
    canvas.alpha_composite(im)
    OUT_PORTRAIT.parent.mkdir(parents=True, exist_ok=True)
    canvas.convert("RGB").save(OUT_PORTRAIT, optimize=True)

    ncol = len(np.unique(atlas[atlas[..., 3] == 255][:, :3], axis=0))
    uniq = {c: len({hashlib.md5(frames[i][0].tobytes()).hexdigest() for i in table[c]}) for c in REQUIRED}
    (WORK / "bake_report.json").write_text(json.dumps({"scale": S, "stand_h_canvas": stand_h, "colors": ncol,
                                                       "unique": uniq}, indent=1))
    print(f"atlas {atlas.shape[1]}x{atlas.shape[0]}, {len(frames)} frames, {ncol} colours", flush=True)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("cmd", choices=["prep", "video", "bake"])
    ap.add_argument("--only", nargs="*")
    ap.add_argument("--jobs", type=int, default=3)
    ap.add_argument("--force", action="store_true")
    a = ap.parse_args()
    {"prep": cmd_prep, "video": cmd_video, "bake": cmd_bake}[a.cmd](a)
