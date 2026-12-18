#!/usr/bin/env python3
"""Guts · GPT Image 2.6 Sunburst (benchmark slug `gpt_opus`) — generate + bake HD 2.0x atlas.

Engine: 9Router `cx/gpt-image-2.6-sunburst` (/v1/images/generations, multi-image refs,
quality=high, background=transparent).

Pipeline
  1. `gen`  : locked anchors (Normal + Berserker) + portrait, then one sub-sheet per action,
              ALWAYS referencing [locked anchor, Mizu ref]. Every sub-sheet carries a
              CALIBRATION cell (R1C1 = the locked standing anchor pose) drawn at the same scale.
  2. `bake` : segment each sheet into figures, measure the head–sole height of the calibration
              figure only and derive ONE body scale for the whole sheet (113 px body + 1 px ink
              outline = 114 px). Action frames are never normalized by their own bbox, so melee
              cannot grow and jump/dash/crouch cannot shrink the body.
              Pixelization: OKLab majority-vote resample onto a 28-colour shared palette, binary
              alpha, 1 px #0d0a12 outer outline. sole_pivot_x = median x of the upper body band
              (10–62 % of the frame height), sole_pivot_y = boot line.

    NINEROUTER_URL=... NINEROUTER_KEY=... python3 tools/guts_gpt_opus_cast.py gen [--only idle walk] [--force]
    uv run --with scipy --with numpy --with pillow python tools/guts_gpt_opus_cast.py bake
"""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
WORK = ROOT / ".local/guts-bench/gpt_opus"
RAW = WORK / "raw"
MIZU_REF = RAW / "mizu_ref.png"  # copy of /home/lho/relatorios/guts-benchmark-20261218/mizu_idle_ref.png
ANCHOR = RAW / "anchor_lock_base.png"
ANCHOR_ULT = RAW / "anchor_lock_ult.png"
PORTRAIT_RAW = RAW / "portrait_raw.png"
OUT_ATLAS = ROOT / "game/dev/cast/knight_guts_gpt_opus.png"
OUT_GD = ROOT / "game/dev/cast/guts_gpt_opus_atlas.gd"
OUT_PORTRAIT = ROOT / "game/dev/ui/guts_gpt_opus.png"

DENSITY = 2.0
BODY_H = 113          # calibration body height (px) before the 1 px ink outline -> 114 px head–sole
BODY_H_ULT = 115      # wolf-helm ears add ~2 px
SHEET_WIDTH = 2048
INK = np.array([0x0D, 0x0A, 0x12], np.uint8)
CRIMSON = ["ff2a3a", "b0142c", "640a1c", "ff8a94"]

# --------------------------------------------------------------------------------------------
# Prompts
# --------------------------------------------------------------------------------------------
STYLE = (
    "Character: the EXACT character from Image 1 (locked design anchor) — identical face, hair, armor, colors, "
    "cloak, prosthetic arm with wrist mini-crossbow and colossal Dragonslayer greatsword. Proportions and pixel-art "
    "finish exactly like Image 2 (Mizu reference): chunky heroic ~3.5 heads tall, HD pixel art, crisp 1px very dark "
    "outline (#0d0a12), limited cohesive palette, no anti-aliasing blur. Every frame FACES RIGHT in 3/4 side profile. "
    "LOCKED SCALE: the head and torso must be EXACTLY the same size in every single cell (never zoom in or out for "
    "any pose; crouching or jumping only bends the limbs). The Dragonslayer must NEVER stand vertically behind his "
    "head and never cross over his head or face. Fully transparent background, no ground line, no shadows, no grid "
    "lines, no borders, no text, no numbers, wide empty transparent gaps between cells so no two figures touch."
)
STYLE_ULT = STYLE.replace(
    "the EXACT character from Image 1 (locked design anchor)",
    "the EXACT Berserker-Armor form from Image 1 (locked design anchor: wolf-hound helmet with pointed ears swept "
    "back, glowing crimson #ff2a3a eyes, jagged black armor with thin crimson seams, crimson-edged Dragonslayer, "
    "black cloak with crimson lining)",
) + " Only a few tiny crimson embers, no large aura blobs."

CALIB = ("Cell R1C1 is the CALIBRATION frame: an exact copy of the calm standing pose of Image 1 (both boots flat, "
         "sword resting on the right shoulder pointing back-down), drawn at the same scale as every other cell. ")


def grid(cols: int, rows: int) -> str:
    return (f"Clean 2D pixel art sprite sheet in an EXACT grid of {cols} columns x {rows} rows ({cols * rows} cells, "
            f"evenly spaced, read left-to-right then top-to-bottom). ")


def seq(frames: list[str], start: int = 2) -> str:
    return " ".join(f"Frame {i + start - 1}: {f}." for i, f in enumerate(frames))


AIM_ARM = ("the iron prosthetic left arm raised and extended STRAIGHT forward to the right at CHEST height, "
           "forearm perfectly horizontal, the wrist mini-crossbow level with his chest (about 58% of his height "
           "above the soles), sword resting on the right shoulder")

DIRS = {
    "up": "pointing STRAIGHT UP (90 degrees, vertical), head tilted up",
    "high": "pointing diagonally UP-RIGHT at 45 degrees, head tilted up-right",
    "low": "pointing diagonally DOWN-RIGHT at 45 degrees, torso leaning slightly forward",
    "down": "pointing STRAIGHT DOWN (90 degrees) beside his front leg, head looking down",
}


def sheets() -> dict[str, dict]:
    S: dict[str, dict] = {}

    def add(name, cols, rows, body, ult=False):
        S[name] = {"cols": cols, "rows": rows, "ult": ult,
                   "prompt": grid(cols, rows) + (STYLE_ULT if ult else STYLE) + " " + CALIB + body}

    for u in (False, True):
        p = "ult_" if u else ""
        feral = " with a feral hunched Berserker posture" if u else ""
        add(p + "idle", 4, 2, "Cells 2-8: STANDING IDLE breathing loop (7 frames), almost identical poses" + feral +
            ", only a very subtle heavy breath: chest/shoulders rise by 1-2 pixels and the cloak hem sways gently. "
            "Boots never move, sword stays on the shoulder. No wind, no big cloak motion.", u)
        add(p + "walk", 5, 3, "Cells 2-15: a complete looping heavy WALK/MARCH cycle of 14 frames" + feral +
            ", Dragonslayer resting on the right shoulder pointing back-down the whole time. " + seq([
                "right foot contact, heel strike forward", "right foot down, weight compresses", "passing, left knee lifts",
                "rising on right foot, left leg swings forward", "left leg reaching forward high point",
                "left foot about to land", "left heel strike forward", "left foot contact (mirror of frame 1)",
                "left foot down, weight compresses", "passing, right knee lifts", "rising on left foot, right leg swings forward",
                "right leg reaching forward high point", "right foot about to land", "right heel nearly down, loops to frame 1"]) +
            " Torso height bobs by at most 2-3 pixels; cloak follows gently.", u)
        add(p + "melee", 3, 3, "Cells 2-9: Dragonslayer HEAVY HORIZONTAL SLASH (8 frames, IMPACT FIRST)" + feral + ". " + seq([
            "IMPACT: sword swung fully forward horizontally to the right at waist/chest height with a wide bright "
            "silver-white crescent slash smear in front, front knee bent, cloak whipping back",
            "follow-through: blade continues forward-down with fading smear",
            "blade low in front near the ground, torso twisted forward",
            "bracing the heavy blade low, boots planted wide",
            "pulling the sword back across the body toward the right hip",
            "lifting the sword back toward the right shoulder (stays in front of the body, below head height)",
            "sword landing back on the right shoulder pointing back-down",
            "settled ready stance like the calibration frame"]), u)
        add(p + "air_melee", 3, 3, "Cells 2-9: AIRBORNE Dragonslayer SLASH (8 frames)" + feral + ". In cells 2-9 he is "
            "JUMPING IN MID-AIR: both knees tucked up, boots clearly lifted, no foot touches any ground. The order is STRICT: "
            "the very FIRST action cell (cell 2) is already the IMPACT, there is NO wind-up at the start. " + seq([
                "IMPACT: airborne, both hands swinging the Dragonslayer forward-down to the right, a wide bright "
                "silver-white crescent slash smear in front of him, knees tucked, cloak flaring up",
                "airborne follow-through, blade pointing down-forward, fading smear", "airborne, blade low beneath "
                "his front, body curled", "airborne, arresting the heavy swing, blade angled down-right",
                "airborne, pulling the sword back toward the right hip", "airborne, lifting the sword in front of the "
                "chest (below head height)", "airborne, sword returning onto the right shoulder, knees tucked",
                "airborne ready pose, sword on shoulder, legs hanging"]), u)
        add(p + "jump", 4, 2, "Cells 2-8: JUMP ascent (7 frames)" + feral + ", sword on the shoulder. " + seq([
            "deep crouch anticipation", "explosive push-off, legs extending", "leaving the ground, knees drive up",
            "rising, legs tucked, cloak trailing down", "rising, legs tucked", "near apex, body compact",
            "apex, legs slightly extended"]), u)
        add(p + "fall", 4, 2, "Cells 2-8: FALL descent (7 frames)" + feral + ", sword on the shoulder, airborne. " + seq([
            "apex turning into fall", "falling, legs hanging, cloak rising up behind", "falling, cloak flaps up",
            "falling, knees slightly bent", "falling, cloak rising", "falling, legs reaching down",
            "legs extended down bracing for landing"]), u)
        add(p + "land", 3, 2, "Cells 2-6: HEAVY LANDING (5 frames), boots on the same ground line" + feral + ". " + seq([
            "touchdown, knees bending deep", "lowest squat absorbing impact (same head/torso size, only legs bend)",
            "rising halfway", "almost upright", "back to the calm standing pose"]), u)
        add(p + "crouch", 4, 2, "Cells 2-8: CROUCH (7 frames), boots on the same ground line" + feral + ". The head and "
            "torso keep the same size and shape; only the knees bend so the figure becomes shorter. " + seq([
                "starting to bend knees", "crouching lower", "full low crouch, sword angled back along the shoulder",
                "crouch hold breath 1", "crouch hold breath 2", "crouch hold breath 3", "crouch hold breath 4"]), u)
        add(p + "wall", 3, 2, "Cells 2-6: WALL SLIDE (5 frames)" + feral + ": back/left side pressed against an invisible "
            "vertical wall on the LEFT, boots braced against it, looking right into the arena, cloak pushed upward, "
            "sword along his back pointing down (never above the head). Subtle slide variations.", u)
        add(p + "dash", 4, 2, "Cells 2-8: GROUND DASH forward to the right (7 frames)" + feral + ", body pitched forward, "
            "same head/torso size as the calibration frame, sword held flat along the back. " + seq([
                "explosive push-off lean", "max speed forward surge, cloak stretched straight back", "gliding lunge",
                "sustained dash", "sustained dash, shoulder leading", "braking, front boot sliding",
                "recovering upright"]), u)
        add(p + "air_dash", 4, 2, "Cells 2-8: AIR DASH forward to the right (7 airborne frames)" + feral + ", horizontal body, "
            "same head/torso size as the calibration frame, legs trailing, sword flat along the back, cloak streaming "
            "straight back. Progression: burst, full speed x3, tapering, exiting, upright airborne.", u)
    add("death", 4, 2, "Cells 2-8: DEATH (7 frames) on the same ground line. " + seq([
        "hit stagger, head snapping back", "stumbling backward, grip slipping", "dropping to one knee, sword tip on the ground",
        "collapsing sideways", "falling onto his back", "lying on the ground, sword beside him",
        "motionless lying flat, cloak draped"]))
    add("aim", 3, 2, "Cells 2-6: HORIZONTAL AIM hold (5 frames), " + AIM_ARM + ", aiming right. Nearly identical frames with "
        "a subtle breath and small cloak sway; boots planted.")
    add("shoot", 4, 2, "Cells 2-8: HORIZONTAL SHOOT (7 frames), " + AIM_ARM + ". " + seq([
        "FIRING: small orange-white muzzle spark at the crossbow, bolt leaving to the right",
        "recoil, forearm kicks up slightly", "small smoke puff, arm recovering level", "reloading the bolt, arm level",
        "aim steadying", "aim settled", "arm still extended, ready"]))
    for d, desc in DIRS.items():
        add(f"dir_{d}", 5, 2, f"Cells 2-5 (rest of row 1): AIM hold (4 frames) with the iron left arm and wrist mini-crossbow "
            f"{desc}, sword on the right shoulder, subtle breathing. Row 2 (cells 6-10): SHOOT in the same direction "
            f"(5 frames): firing with a small orange-white spark, recoil, smoke puff, reload, settle. Boots planted.")
    return S


SHEETS = sheets()

# clip -> (sheet, [figure indices excluding calibration (1-based figure order)], grounded)
def clip_map() -> dict[str, tuple[str, list[int], bool]]:
    M: dict[str, tuple[str, list[int], bool]] = {}
    for p in ("", "ult_"):
        M[p + "idle"] = (p + "idle", list(range(1, 8)), True)
        M[p + "walk"] = (p + "walk", list(range(1, 15)), True)
        M[p + "melee"] = (p + "melee", list(range(1, 9)), True)
        M[p + "air_melee"] = (p + "air_melee", list(range(1, 9)), False)
        M[p + "jump"] = (p + "jump", list(range(1, 8)), False)
        M[p + "fall"] = (p + "fall", list(range(1, 8)), False)
        M[p + "land"] = (p + "land", list(range(1, 6)), True)
        M[p + "crouch"] = (p + "crouch", list(range(1, 8)), True)
        M[p + "wall"] = (p + "wall", list(range(1, 6)), False)
        M[p + "dash"] = (p + "dash", list(range(1, 8)), True)
        M[p + "air_dash"] = (p + "air_dash", list(range(1, 8)), False)
    M["death"] = ("death", list(range(1, 8)), True)
    M["aim"] = ("aim", list(range(1, 6)), True)
    M["shoot"] = ("shoot", list(range(1, 8)), True)
    for d in DIRS:
        M[f"aim_{d}"] = (f"dir_{d}", [1, 2, 3, 4], True)
        M[f"shoot_{d}"] = (f"dir_{d}", [5, 6, 7, 8, 9], True)
    return M


REQUIRED = ["idle", "walk", "jump", "fall", "crouch", "land", "wall", "dash", "air_dash", "melee", "air_melee",
            "death", "aim", "shoot", "aim_up", "aim_high", "aim_low", "aim_down", "shoot_up", "shoot_high",
            "shoot_low", "shoot_down", "ult_idle", "ult_walk", "ult_jump", "ult_fall", "ult_crouch", "ult_land",
            "ult_wall", "ult_dash", "ult_air_dash", "ult_melee", "ult_air_melee"]


# --------------------------------------------------------------------------------------------
# Generation
# --------------------------------------------------------------------------------------------
def cmd_gen(args) -> None:
    sys.path.insert(0, str(WORK))
    from api import generate  # noqa: E402  (9Router call helper, kept beside the raw sheets)

    todo = []
    for name, spec in SHEETS.items():
        if args.only and name not in args.only:
            continue
        out = RAW / f"sheet_{name}.png"
        if out.exists() and not args.force:
            continue
        refs = [ANCHOR_ULT if spec["ult"] else ANCHOR, MIZU_REF]
        todo.append((out, spec["prompt"], refs))
    print(f"generating {len(todo)} sheets", flush=True)
    errs = []
    with ThreadPoolExecutor(args.workers) as ex:
        futs = {ex.submit(generate, o, p, r, "1536x1024"): o.name for o, p, r in todo}
        for f in as_completed(futs):
            try:
                f.result()
            except Exception as e:  # noqa: BLE001
                errs.append((futs[f], str(e)))
                print("[FAIL]", futs[f], e, flush=True)
    if errs:
        sys.exit(1)


# --------------------------------------------------------------------------------------------
# Colour helpers
# --------------------------------------------------------------------------------------------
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


def build_palette(samples: np.ndarray, k: int = 23, seed: int = 7) -> np.ndarray:
    """Deterministic OKLab k-means palette + fixed ink and crimson shades (= 28 colours)."""
    rng = np.random.default_rng(seed)
    lab = oklab(samples)
    # weight chroma a bit so small accent hues (skin, leather, crimson) survive
    w = np.array([1.0, 1.6, 1.6])
    X = lab * w
    cent = X[rng.choice(len(X), k, replace=False)]
    # k-means++ init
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
    # map back to the nearest real sample colour (keeps genuine hues)
    near = np.argmin(((X[None] - cent[:, None]) ** 2).sum(-1), 1)
    pal = samples[near]
    fixed = np.array([INK.astype(np.float64)] + [hex_rgb(c) for c in CRIMSON])
    pal = np.vstack([fixed, pal])
    pal = np.unique(np.round(pal).astype(int), axis=0).astype(np.float64)
    order = np.argsort(oklab(pal)[:, 0])
    return pal[order]


# --------------------------------------------------------------------------------------------
# Segmentation
# --------------------------------------------------------------------------------------------
def load_sheet(path: Path) -> np.ndarray:
    a = np.array(Image.open(path).convert("RGBA"))
    a[a[..., 3] < 40] = 0
    return a


def segment(rgba: np.ndarray, cols: int, rows: int) -> list[np.ndarray]:
    """Return figure crops (same-size masks, full alpha) in reading order."""
    from scipy import ndimage as ndi
    n = cols * rows
    op = rgba[..., 3] >= 100
    lab, cnt = ndi.label(ndi.binary_dilation(op, iterations=5))
    sizes = ndi.sum(op, lab, range(1, cnt + 1))
    order = np.argsort(-sizes)
    big = [int(i) + 1 for i in order[:n]] if cnt >= n else []
    ok = len(big) == n and sizes[big[-1] - 1] > 0.18 * np.median([sizes[b - 1] for b in big])
    H, W = op.shape
    figs: list[tuple[float, float, np.ndarray]] = []
    if ok:
        coms = ndi.center_of_mass(op, lab, big)
        owner = np.zeros(cnt + 1, int)
        bb = ndi.find_objects(lab)
        for b in big:
            owner[b] = b
        for i in range(1, cnt + 1):
            if owner[i]:
                continue
            if sizes[i - 1] < 40:
                continue
            sl = bb[i - 1]
            cy, cx = (sl[0].start + sl[0].stop) / 2, (sl[1].start + sl[1].stop) / 2
            dists = []
            for b in big:
                s2 = bb[b - 1]
                dy = max(s2[0].start - cy, 0, cy - s2[0].stop)
                dx = max(s2[1].start - cx, 0, cx - s2[1].stop)
                dists.append(np.hypot(dx, dy))
            if min(dists) < 30:
                owner[i] = big[int(np.argmin(dists))]
        for b, (cy, cx) in zip(big, coms):
            m = (np.isin(lab, np.nonzero(owner == b)[0])) & (rgba[..., 3] > 0)
            figs.append((cy, cx, m))
    else:
        # fallback: even grid
        print("   [seg] fallback to even grid", flush=True)
        for r in range(rows):
            for c in range(cols):
                m = np.zeros_like(op)
                m[r * H // rows:(r + 1) * H // rows, c * W // cols:(c + 1) * W // cols] = True
                m &= rgba[..., 3] > 0
                ys, xs = np.nonzero(m & op)
                figs.append((float(ys.mean()), float(xs.mean()), m))
    # reading order: split into rows by largest y gaps
    figs.sort(key=lambda f: f[0])
    ys = np.array([f[0] for f in figs])
    gaps = np.argsort(-np.diff(ys))[:rows - 1]
    cuts = sorted(int(g) + 1 for g in gaps)
    out = []
    prev = 0
    for c in cuts + [len(figs)]:
        out.extend(sorted(figs[prev:c], key=lambda f: f[1]))
        prev = c
    crops = []
    for _, _, m in out:
        ys_, xs_ = np.nonzero(m)
        y0, y1, x0, x1 = ys_.min(), ys_.max() + 1, xs_.min(), xs_.max() + 1
        crop = rgba[y0:y1, x0:x1].copy()
        crop[~m[y0:y1, x0:x1]] = 0
        crops.append(crop)
    return crops


# --------------------------------------------------------------------------------------------
# Pixelization
# --------------------------------------------------------------------------------------------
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


def body_height(crop: np.ndarray) -> int:
    ys, _ = np.nonzero(crop[..., 3] >= 128)
    return int(ys.max() - ys.min() + 1)


def pixelize(crop: np.ndarray, scale: float, pal: np.ndarray, pal_lab: np.ndarray) -> np.ndarray:
    pad = 4
    h0, w0 = crop.shape[:2]
    src = np.zeros((h0 + 2 * pad, w0 + 2 * pad, 4), np.uint8)
    src[pad:pad + h0, pad:pad + w0] = crop
    a = src[..., 3] / 255.0
    seen = a > 0
    opaque = a >= 0.5
    lab = np.zeros(src.shape[:2] + (3,))
    lab[seen] = oklab(src[seen][:, :3])
    near_edge = np.zeros_like(opaque)
    for dy in range(-3, 4):
        for dx in range(-3, 4):
            near_edge |= np.roll(~opaque, (dy, dx), (0, 1))
    line = seen & near_edge & (lab[..., 0] < 0.22)
    weight = a * np.where(line, 0.36, 1.0)
    idx = np.full(src.shape[:2], -1)
    sel = seen & ~line
    if sel.any():
        L = lab[sel]
        out = np.empty(len(L), int)
        for i in range(0, len(L), 40000):
            out[i:i + 40000] = np.argmin(((L[i:i + 40000, None] - pal_lab[None]) ** 2).sum(-1), 1)
        idx[sel] = out
    H, W = src.shape[:2]
    th, tw = int(np.ceil(H * scale)) + 1, int(np.ceil(W * scale)) + 1
    wy = overlap(H, 0.0, 1 / scale, th)
    wx = overlap(W, 0.0, 1 / scale, tw)
    cov = wy @ weight @ wx.T
    votes = np.zeros((len(pal), th, tw))
    for k in range(len(pal)):
        m = weight * (idx == k)
        if m.any():
            votes[k] = wy @ m @ wx.T
    solid = cov >= 0.45
    p = np.pad(solid, 1)
    bridge = ((p[1:-1, :-2] & p[1:-1, 2:]) | (p[:-2, 1:-1] & p[2:, 1:-1]) |
              (p[:-2, :-2] & p[2:, 2:]) | (p[:-2, 2:] & p[2:, :-2]))
    solid |= (cov >= 0.18) & bridge
    solid &= n8(solid) > 1
    solid |= n4(solid) == 4
    # drop specks (< 5 px components)
    from scipy import ndimage as ndi
    lb, nc = ndi.label(solid, structure=np.ones((3, 3)))
    if nc:
        sz = ndi.sum(solid, lb, range(1, nc + 1))
        solid &= np.isin(lb, 1 + np.nonzero(sz >= 5)[0])
    pick = np.argmax(votes, 0)
    known = solid & (votes.sum(0) > 0.03)
    # fill unknown solid pixels from neighbours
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
    # despeckle isolated single pixels (keep bright crimson eyes)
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
    ys, xs = np.nonzero(out[..., 3])
    return out[ys.min():ys.max() + 1, xs.min():xs.max() + 1]


def pivots(spr: np.ndarray, grounded: bool) -> list[int]:
    op = spr[..., 3] > 0
    h, w = op.shape
    y0, y1 = int(h * 0.10), max(int(h * 0.62), int(h * 0.10) + 1)
    ys, xs = np.nonzero(op[y0:y1])
    px = int(round(float(np.median(xs)))) if len(xs) else w // 2
    if grounded:
        py = h - 1
    else:
        # lowest boot row near the torso column. A morphological opening removes thin parts
        # (hanging Dragonslayer blade, slash smear arcs, cloak shreds) so they never become the "sole".
        from scipy import ndimage as ndi
        thick = ndi.binary_opening(op, structure=np.ones((11, 11)))
        lo, hi = max(0, px - 30), min(w, px + 34)
        rows = np.nonzero(thick[:, lo:hi].any(1))[0]
        py = min(h - 1, int(rows.max()) + 1) if len(rows) else h - 1
    return [px, py]


# --------------------------------------------------------------------------------------------
# Bake
# --------------------------------------------------------------------------------------------
def cmd_bake(args) -> None:
    cmap = clip_map()
    used = sorted({s for s, _, _ in cmap.values()})
    sheets_px: dict[str, list[np.ndarray]] = {}
    for name in used:
        spec = SHEETS[name]
        crops = segment(load_sheet(RAW / f"sheet_{name}.png"), spec["cols"], spec["rows"])
        sheets_px[name] = crops
    # palette from anchors + all sheets
    samp = []
    rng = np.random.default_rng(3)
    for crops in list(sheets_px.values()):
        for c in crops:
            m = c[..., 3] >= 200
            px = c[m][:, :3]
            if len(px):
                samp.append(px[rng.choice(len(px), min(600, len(px)), replace=False)])
    samp = np.vstack(samp).astype(np.float64)
    samp = samp[oklab(samp)[:, 0] > 0.14]  # outlines handled by the ink colour
    pal = build_palette(samp)
    pal_lab = oklab(pal)
    print(f"palette: {len(pal)} colours", flush=True)

    sprites: dict[str, list[np.ndarray]] = {}
    report = {}
    cache_dir = WORK / "cache"
    cache_dir.mkdir(exist_ok=True)
    for name, crops in sheets_px.items():
        ult = SHEETS[name]["ult"]
        calib_h = body_height(crops[0])
        scale = (BODY_H_ULT if ult else BODY_H) / calib_h
        key = hashlib.md5((RAW / f"sheet_{name}.png").read_bytes() + pal.tobytes() + str(scale).encode()).hexdigest()
        cache = cache_dir / f"{name}_{key[:12]}.npz"
        if cache.exists():
            z = np.load(cache)
            sprites[name] = [z[f"f{i}"] for i in range(len(z.files))]
        else:
            sprites[name] = [pixelize(c, scale, pal, pal_lab) for c in crops]
            np.savez_compressed(cache, **{f"f{i}": s for i, s in enumerate(sprites[name])})
        hs = [s.shape[0] for s in sprites[name]]
        report[name] = {"calib_src_h": calib_h, "scale": round(scale, 4), "heights": hs}
        print(f"  {name:14s} figs={len(crops):2d} calib_h={calib_h} scale={scale:.4f} h={hs}", flush=True)

    frames: list[tuple[np.ndarray, list[int]]] = []
    table: dict[str, list[int]] = {}
    for clip in REQUIRED:
        sheet, idxs, grounded = cmap[clip]
        table[clip] = []
        for i in idxs:
            spr = sprites[sheet][i]
            table[clip].append(len(frames))
            frames.append((spr, pivots(spr, grounded)))
    # pack
    gap, x, y, shelf = 2, 2, 2, 0
    spots = []
    for spr, _ in frames:
        h, w = spr.shape[:2]
        if x + w + gap > SHEET_WIDTH:
            x, y, shelf = gap, y + shelf + gap, 0
        spots.append((x, y))
        x += w + gap
        shelf = max(shelf, h)
    atlas = np.zeros((y + shelf + gap, SHEET_WIDTH, 4), np.uint8)
    for (spr, _), (sx, sy) in zip(frames, spots):
        atlas[sy:sy + spr.shape[0], sx:sx + spr.shape[1]] = spr
    OUT_ATLAS.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(atlas).save(OUT_ATLAS, optimize=True)
    lines = ["# Generated by tools/guts_gpt_opus_cast.py (9Router cx/gpt-image-2.6-sunburst sub-sheets,",
             "# calibration-cell body scale lock, OKLab 28-colour palette, 1 px #0d0a12 outline).",
             f"# One entry per frame at density {DENSITY}: x, y, w, h, sole pivot x, sole pivot y.",
             "extends RefCounted", "", f"const DENSITY := {DENSITY}", "", "const CLIPS := {"]
    for clip in REQUIRED:
        items = []
        for fi in table[clip]:
            spr, (px, py) = frames[fi]
            sx, sy = spots[fi]
            items.append(f"[{sx}, {sy}, {spr.shape[1]}, {spr.shape[0]}, {px}, {py}]")
        lines.append(f'\t"{clip}": [{", ".join(items)}],')
    lines.append("}")
    OUT_GD.write_text("\n".join(lines) + "\n")
    # portrait
    im = Image.open(PORTRAIT_RAW).convert("RGB")
    s = min(im.size)
    im = im.crop(((im.width - s) // 2, (im.height - s) // 2, (im.width + s) // 2, (im.height + s) // 2))
    OUT_PORTRAIT.parent.mkdir(parents=True, exist_ok=True)
    im.resize((640, 640), Image.Resampling.LANCZOS).save(OUT_PORTRAIT, optimize=True)
    ncol = len(np.unique(atlas[atlas[..., 3] == 255][:, :3], axis=0))
    uniq = {c: len({hashlib.md5(frames[i][0].tobytes()).hexdigest() for i in table[c]}) for c in REQUIRED}
    (WORK / "bake_report.json").write_text(json.dumps({"sheets": report, "colors": ncol, "unique": uniq}, indent=1))
    print(f"atlas {atlas.shape[1]}x{atlas.shape[0]}, {len(frames)} frames, {ncol} colours", flush=True)


def main() -> None:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    g = sub.add_parser("gen")
    g.add_argument("--only", nargs="*")
    g.add_argument("--force", action="store_true")
    g.add_argument("--workers", type=int, default=6)
    sub.add_parser("bake")
    a = ap.parse_args()
    {"gen": cmd_gen, "bake": cmd_bake}[a.cmd](a)


if __name__ == "__main__":
    main()
