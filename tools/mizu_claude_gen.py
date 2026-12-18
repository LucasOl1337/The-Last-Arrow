#!/usr/bin/env python3
"""Mizu · Claude through the SpriteGen route: generate sheets with an image model, bake HD 2x.

Same shape as tools/guts_gpt_opus_cast.py (the segmentation, pixelization and pivot code is
adapted from it) with the frame counts and timing that game/dev/mizu_claude/skin.gd reads.

Pipeline
  1. `refs`   : cut the style reference out of the repository (the official Mizu idle frame,
                enlarged with hard pixels) into .local/mizu_claude_src/.
  2. `anchor` : one locked design anchor for Mizu · Claude and the selection portrait,
                both generated with the official Mizu as the style and proportion reference.
  3. `gen`    : one sub-sheet per action (29 sheets), ALWAYS referencing [locked anchor,
                official Mizu]. Every sub-sheet carries a CALIBRATION cell (R1C1 = the locked
                standing pose) drawn at the same scale as the action cells. Long loops (idle,
                walk) are split in two sheets of 8 frames so the model never has to hold more
                than 9 figures at once.
  4. `bake`   : segment each sheet into figures, measure the head-sole height of the
                calibration figure only and derive ONE body scale per sheet (110 px body +
                1 px ink outline = 111 px, like the official Mizu). Action frames are never
                normalized by their own box, so a slash cannot grow and a crouch cannot
                shrink the body. OKLab majority-vote resample onto one shared 40-colour
                palette, binary alpha, 1 px #0d0a12 outline. Pivot: x = median column of the
                upper body band, y = last row of the frame (the soles on the ground). Writes game/dev/mizu_claude/cast.png (colours
                on top, 1 px rim mask below), atlas.gd and ui/mizu.png.
  5. `selftest`: runs the bake on stand-in sheets assembled from the official Mizu source
                frames in tools/cast_src/mizu, into a temporary folder. It proves the bake
                half without any image model; it writes nothing into game/.

Engine: any helper with `generate(out_path, prompt, reference_paths, size)`. The script looks
for .local/mizu_claude_src/api.py, then for the 9Router helper kept beside the Guts sheets
(.local/guts-bench/gpt_opus/api.py). Without either it calls an OpenAI-compatible
/v1/images/generations endpoint itself (NINEROUTER_URL, NINEROUTER_KEY, NINEROUTER_MODEL).
That built-in call has never been run; `refs`, `bake` and `selftest` have.

    python3 tools/mizu_claude_gen.py refs
    NINEROUTER_URL=... NINEROUTER_KEY=... python3 tools/mizu_claude_gen.py anchor
    NINEROUTER_URL=... NINEROUTER_KEY=... python3 tools/mizu_claude_gen.py gen [--only idle_a walk_a] [--force]
    uv run --with scipy --with numpy --with pillow python tools/mizu_claude_gen.py bake
    uv run --with scipy --with numpy --with pillow python tools/mizu_claude_gen.py selftest
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import importlib.util
import json
import os
import re
import sys
import tempfile
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / ".local" / "mizu_claude_src"
OUT = ROOT / "game" / "dev" / "mizu_claude"
DENSITY = 2.0
BODY_H = 110            # head-sole texels before the 1 px ink outline -> 111 px like the official Mizu
STAND_H = BODY_H + 1
COLORS = 39             # + ink = 40, like Itachi · Opus
SHEET_W = 1024
PAD = 4
INK = np.array([0x0D, 0x0A, 0x12], np.uint8)
KEEP = ["f5811f", "ffc660", "86e6ff"]      # glasses orange, lens amber, blade light: never despeckled
SIZE = "1536x1024"

# --------------------------------------------------------------------------------------------
# What skin.gd expects: clip -> frame count, and the timing written into atlas.gd
# --------------------------------------------------------------------------------------------
ELEV = {"_up": "STRAIGHT UP (90 degrees, vertical), head tilted up",
        "_high": "diagonally UP-RIGHT at 45 degrees, head tilted up-right",
        "": "horizontally to the RIGHT at shoulder height",
        "_low": "diagonally DOWN-RIGHT at 45 degrees, torso leaning slightly forward",
        "_down": "STRAIGHT DOWN (90 degrees) beside the front leg, head looking down"}
DASHES = {"dash": "horizontally to the RIGHT", "dash_up": "STRAIGHT UP", "dash_diag_up": "diagonally UP-RIGHT at 45 degrees",
          "dash_diag_down": "diagonally DOWN-RIGHT at 45 degrees", "dash_down": "STRAIGHT DOWN"}
TIMING = {
    "idle": {"fps": 10.0}, "walk": {"cycles": 3.0},
    "jump": {"intro": 4, "fps": 24.0, "loop_fps": 12.0}, "fall": {"intro": 4, "fps": 20.0, "loop_fps": 12.0},
    "land": {"fps": 28.0}, "crouch": {"intro": 3, "fps": 25.0, "loop_fps": 5.0}, "crouch_walk": {"cycles": 2.2},
    "wall": {"fps": 8.0}, "ult": {"wind": 3, "lunge": 5},
}
for _s in ELEV:
    TIMING["aim" + _s] = {"intro": 6, "fps": 22.0, "loop_fps": 8.0}
ORDER = ["idle", "walk", "jump", "fall", "land", "crouch", "crouch_walk", "wall",
         "aim", "aim_high", "aim_up", "aim_low", "aim_down", "shoot", "shoot_high", "shoot_up", "shoot_low", "shoot_down",
         "dash", "dash_up", "dash_diag_up", "dash_diag_down", "dash_down", "melee", "air_melee", "ult", "death"]

# --------------------------------------------------------------------------------------------
# Prompts
# --------------------------------------------------------------------------------------------
DESIGN = (
    "Mizu, a lean samurai archer: long black hair in a high ponytail tied with a white ribbon, small round "
    "glowing ORANGE glasses, calm stern face, sky-blue kimono open at the chest over white chest wraps with wide "
    "sleeves, near-black pleated hakama tied with a teal cord, dark forearm guards, straw sandals. A tall wooden "
    "longbow is ALWAYS held in the left hand (the far hand), a leather quiver of white-fletched arrows on the back, "
    "and a katana rests SHEATHED at the left hip; its blade glows water-blue only when drawn"
)
STYLE = (
    "Character: the EXACT character from Image 1 (locked design anchor): " + DESIGN + ". Identical face, hair, "
    "clothes and colours in every cell. Proportions and pixel-art finish exactly like Image 2 (official Mizu "
    "reference): chunky heroic ~4 heads tall, HD pixel art, deliberate pixel clusters, readable face and glasses, "
    "crisp 1px very dark outline (#0d0a12), limited cohesive palette, no anti-aliasing blur, no gradients. Every "
    "frame FACES RIGHT in 3/4 side profile. LOCKED SCALE: the head and torso must be EXACTLY the same size in "
    "every single cell (never zoom in or out for any pose; crouching or jumping only bends the limbs). Ponytail, "
    "ribbon, sleeves and hakama trail the motion. Fully transparent background, no ground line, no shadows, no "
    "grid lines, no borders, no text, no numbers, wide empty transparent gaps between cells so no two figures touch."
)
CALIB = ("Cell R1C1 is the CALIBRATION frame: an exact copy of the calm standing pose of Image 1 (both sandals flat, "
         "bow held low in the left hand, right hand resting on the sheathed katana's hilt), drawn at the same scale "
         "as every other cell. ")
ANCHOR_PROMPT = (
    "One single full-body character concept, standing, facing right in 3/4 side profile, in the exact proportions "
    "and HD pixel-art finish of Image 1 (official Mizu sprite) and the identity of Image 2 (her portrait): " + DESIGN +
    ". Calm ready stance, both sandals flat, bow held low in the left hand, right hand resting on the hilt of the "
    "sheathed katana. A sharper, richer second take on the same character, never a different person: every pixel "
    "placed on purpose, clear jaw, eye line and glasses, cloth folds drawn as flat clusters, crisp 1px #0d0a12 "
    "outline, limited palette. Fully transparent background, no ground, no shadow, no text."
)
PORTRAIT_PROMPT = (
    "Wide 16:9 pixel-art selection card of the EXACT character from Image 1: " + DESIGN + ". Bust shot at full draw, "
    "arrow nocked, aiming right, a huge pale moon behind and stylised seigaiha waves along the bottom, deep night "
    "blues. Same finish as Image 2. The face sits in the right-centre of the frame. No text, no border."
)


def grid(cols: int, rows: int, figures: int) -> str:
    empty = cols * rows - figures
    tail = f" Only the first {figures} cells hold a figure; the last {empty} stay empty." if empty else ""
    return (f"Clean 2D pixel art sprite sheet in an EXACT grid of {cols} columns x {rows} rows, evenly spaced, read "
            f"left-to-right then top-to-bottom, {figures} figures in total.{tail} ")


def seq(frames: list[str]) -> str:
    return " ".join(f"Frame {i + 1} (cell {i + 2}): {f}." for i, f in enumerate(frames))


AIM_BODY = ("feet planted, body turned sideways like an archer, bow arm (left) straight, right hand drawing the "
            "string to the cheek, arrow nocked, the katana stays sheathed")


def sheets() -> dict[str, dict]:
    S: dict[str, dict] = {}

    def add(name, cols, rows, frames, body):
        S[name] = {"cols": cols, "rows": rows, "frames": frames,
                   "prompt": grid(cols, rows, frames + 1) + STYLE + " " + CALIB + body}

    for half, rng in (("a", "1-8"), ("b", "9-16")):
        add("idle_" + half, 3, 3, 8, f"Cells 2-9: frames {rng} of a 16-frame STANDING IDLE breathing loop, almost identical "
            "poses: chest and shoulders rise by 1-2 pixels, the ponytail, ribbon and sleeve hems sway gently, once the "
            "glasses glint. Sandals never move. Frame 16 flows back into frame 1.")
    steps = ["right foot contact, heel strike forward", "right foot flat, weight compresses", "passing, left knee lifts",
             "push-off on the right foot, left leg swings forward", "flight, left leg reaching forward",
             "left foot about to land", "left heel strike", "left foot contact (mirror of frame 1)",
             "left foot flat, weight compresses", "passing, right knee lifts", "push-off on the left foot, right leg swings forward",
             "flight, right leg reaching forward", "right foot about to land", "right heel nearly down",
             "right heel touching", "settling into frame 1"]
    for half, part in (("a", steps[:8]), ("b", steps[8:])):
        first = 1 if half == "a" else 9
        add("walk_" + half, 3, 3, 8, f"Cells 2-9: frames {first}-{first + 7} of a 16-frame looping RUN cycle, body leaning "
            "forward, bow carried low in the left hand, right hand near the hilt, ponytail and sleeves streaming back. " +
            " ".join(f"Frame {first + i} (cell {i + 2}): {s}." for i, s in enumerate(part)) +
            " The head height bobs by at most 2-3 pixels.")
    add("jump", 3, 3, 8, "Cells 2-9: JUMP (8 frames), bow in the left hand. " + seq([
        "deep crouch anticipation", "explosive push-off, legs extending", "leaving the ground, knees drive up",
        "rising, legs tucked, hakama and sleeves trailing down", "rising hold 1", "rising hold 2 (ponytail lower)",
        "rising hold 3", "rising hold 4, flows back to frame 5"]))
    add("fall", 3, 3, 8, "Cells 2-9: FALL (8 frames), airborne, bow in the left hand. " + seq([
        "apex turning into a fall", "falling, legs hanging, hakama and ponytail rising", "falling, sleeves flap up",
        "falling, legs reaching down", "falling hold 1", "falling hold 2", "falling hold 3",
        "falling hold 4, flows back to frame 5"]))
    add("land", 3, 2, 5, "Cells 2-6: LANDING (5 frames), sandals on the same ground line. " + seq([
        "touchdown, knees bending deep", "lowest squat absorbing the impact (same head and torso size)",
        "rising halfway", "almost upright", "back to the calm standing pose"]))
    add("crouch", 4, 2, 7, "Cells 2-8: CROUCH (7 frames), sandals on the same ground line; head and torso keep their "
        "size, only the knees bend. " + seq(["starting to bend the knees", "crouching lower", "full low crouch, bow held "
        "level in front", "crouch hold breath 1", "crouch hold breath 2", "crouch hold breath 3", "crouch hold breath 4"]))
    add("crouch_walk", 3, 3, 8, "Cells 2-9: an 8-frame looping CROUCHED SNEAK walk, staying low the whole time, short "
        "careful steps: right step contact, weight on right, passing, left reaching, left step contact, weight on "
        "left, passing, right reaching.")
    add("wall", 5, 1, 4, "Cells 2-5: WALL SLIDE (4 frames): back pressed against an invisible vertical wall on the "
        "LEFT, one sandal braced against it, free hand on the wall above, looking right, hakama and ponytail pushed "
        "upward. Subtle slide variations.")
    for s, desc in ELEV.items():
        add("aim" + s, 4, 3, 10, f"Cells 2-11: AIM {desc} (10 frames), {AIM_BODY}. Frames 1-6 raise the bow and draw "
            "the string from relaxed to full draw; frames 7-10 hold the full draw with a tiny tremble and breath.")
        add("shoot" + s, 4, 2, 6, f"Cells 2-7: SHOOT {desc} (6 frames), feet planted. " + seq([
            "RELEASE: string snaps forward, arrow just leaving, small water-blue spark at the bow",
            "string vibrating, right hand flung back past the ear", "bow arm recoils slightly",
            "right hand reaching back to the quiver", "drawing a new arrow", "arrow coming to the string"]))
    for name, desc in DASHES.items():
        add(name, 3, 3, 8, f"Cells 2-9: DASH {desc} (8 frames), the whole body stretched along the dash direction, bow "
            "tucked along the left arm, right hand on the hilt, ponytail, ribbon and sleeves streaming opposite to "
            "the motion. " + seq(["coiled anticipation", "explosive burst", "full speed stretch", "full speed stretch 2",
                                  "gliding", "gliding, starting to open", "braking", "recovering upright"]))
    slash = ["wind-up: right hand grips the hilt, body coiled, blade still sheathed",
             "the draw: blade leaving the sheath, glowing water-blue",
             "IMPACT: iai cut fully extended forward-up to the right with a wide bright water-blue crescent arc",
             "follow-through, the arc fading into droplets", "blade swinging back toward the sheath",
             "blade sliding home, calm stance returning"]
    add("melee", 4, 2, 6, "Cells 2-7: IAI KATANA CUT on the ground (6 frames), the bow stays in the left hand. " + seq(slash))
    add("air_melee", 4, 2, 6, "Cells 2-7: the same IAI KATANA CUT but AIRBORNE (6 frames), knees tucked, no foot touches "
        "any ground. " + seq(slash))
    add("ult", 4, 3, 11, "Cells 2-12: the ULTIMATE dash-cut (11 frames). " + seq([
        "sinking low, right hand on the hilt", "coiled lower, blade a finger out of the sheath, blue light leaking",
        "fully coiled, about to launch", "launch: lunging to the right, blade drawing", "lunge, blade out, body low and long",
        "lunge at full extension, blade pointing forward, water trail", "lunge, same pose, trail longer",
        "lunge ending, front foot braking", "rising from the lunge, blade held out to the side",
        "standing tall, blade lowered", "final pose held, blade down at the side, hair settling"]))
    add("death", 3, 3, 8, "Cells 2-9: DEATH (8 frames) on the same ground line. " + seq([
        "hit stagger, head snapping back", "stumbling backward, the glasses fly off", "dropping to one knee, bow slipping",
        "kneeling, head down", "tipping forward", "falling", "lying on the ground, bow beside her",
        "motionless, hair and sleeves settled"]))
    return S


SHEETS = sheets()


def clip_map() -> dict[str, list[tuple[str, int]]]:
    """clip -> [(sheet, figure index)], figure 0 being the calibration cell."""
    M: dict[str, list[tuple[str, int]]] = {}
    for name in ORDER:
        if name in ("idle", "walk"):
            M[name] = [(name + "_a", i) for i in range(1, 9)] + [(name + "_b", i) for i in range(1, 9)]
        else:
            M[name] = [(name, i) for i in range(1, SHEETS[name]["frames"] + 1)]
    return M


# --------------------------------------------------------------------------------------------
# Generation
# --------------------------------------------------------------------------------------------
def _builtin_generate(out: Path, prompt: str, refs: list[Path], size: str) -> None:
    url = os.environ["NINEROUTER_URL"].rstrip("/") + "/v1/images/generations"
    body = {"model": os.environ.get("NINEROUTER_MODEL", "cx/gpt-image-2.6-sunburst"), "prompt": prompt, "size": size,
            "quality": "high", "background": "transparent", "n": 1,
            "image": ["data:image/png;base64," + base64.b64encode(p.read_bytes()).decode() for p in refs]}
    req = urllib.request.Request(url, json.dumps(body).encode(), {"Content-Type": "application/json",
                                                                 "Authorization": "Bearer " + os.environ["NINEROUTER_KEY"]})
    with urllib.request.urlopen(req, timeout=600) as r:
        item = json.load(r)["data"][0]
    data = base64.b64decode(item["b64_json"]) if item.get("b64_json") else urllib.request.urlopen(item["url"], timeout=600).read()
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(data)


def engine():
    for helper in (SRC / "api.py", ROOT / ".local/guts-bench/gpt_opus/api.py"):
        if helper.exists():
            spec = importlib.util.spec_from_file_location("mizu_claude_api", helper)
            mod = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(mod)
            print("engine:", helper.relative_to(ROOT), flush=True)
            return mod.generate
    print("engine: built-in /v1/images/generations call", flush=True)
    return _builtin_generate


def cmd_refs(args) -> None:
    """The official Mizu idle frame, enlarged 6x with hard pixels, as the style reference."""
    src = (ROOT / "game/art/cast_px/atlas.gd").read_text()
    block = src[src.index('"mizu": {'):]
    x, y, w, h = (int(v) for v in re.search(r'"idle": \[\s*\[(\d+), (\d+), (\d+), (\d+)', block).groups())
    frame = Image.open(ROOT / "game/art/cast_px/mizu.png").convert("RGBA").crop((x, y, x + w, y + h))
    SRC.mkdir(parents=True, exist_ok=True)
    frame.resize((w * 6, h * 6), Image.NEAREST).save(SRC / "mizu_ref.png")
    Image.open(ROOT / "game/art/ui/raw/portrait_mizu.jpg").convert("RGB").save(SRC / "mizu_portrait_ref.png")
    print("wrote", SRC / "mizu_ref.png", "and mizu_portrait_ref.png")


def cmd_anchor(args) -> None:
    gen = engine()
    if args.force or not (SRC / "anchor.png").exists():
        gen(SRC / "anchor.png", ANCHOR_PROMPT, [SRC / "mizu_ref.png", SRC / "mizu_portrait_ref.png"], "1024x1536")
    if args.force or not (SRC / "portrait.png").exists():
        gen(SRC / "portrait.png", PORTRAIT_PROMPT, [SRC / "anchor.png", SRC / "mizu_ref.png"], SIZE)
    print("anchor and portrait are in", SRC, "- look at anchor.png before running gen: every sheet copies it")


def cmd_gen(args) -> None:
    gen = engine()
    todo = []
    for name, spec in SHEETS.items():
        if args.only and name not in args.only:
            continue
        out = SRC / f"sheet_{name}.png"
        if out.exists() and not args.force:
            continue
        todo.append((out, spec["prompt"]))
    print(f"generating {len(todo)} sheets", flush=True)
    errs = []
    with ThreadPoolExecutor(args.workers) as ex:
        futs = {ex.submit(gen, o, p, [SRC / "anchor.png", SRC / "mizu_ref.png"], SIZE): o.name for o, p in todo}
        for f in as_completed(futs):
            try:
                f.result()
                print("[ok]", futs[f], flush=True)
            except Exception as e:  # noqa: BLE001
                errs.append(futs[f])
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


def build_palette(samples: np.ndarray, k: int, seed: int = 7) -> np.ndarray:
    """Deterministic OKLab k-means palette + the ink colour, sorted from dark to light."""
    rng = np.random.default_rng(seed)
    X = oklab(samples) * np.array([1.0, 1.6, 1.6])      # chroma weighs more so small accents survive
    cent = [X[rng.integers(len(X))]]
    for _ in range(1, k):
        d = np.min(((X[:, None] - np.array(cent)[None]) ** 2).sum(-1), 1)
        cent.append(X[rng.choice(len(X), p=d / d.sum())])
    cent = np.array(cent)
    for _ in range(30):
        own = np.argmin(((X[:, None] - cent[None]) ** 2).sum(-1), 1)
        for j in range(k):
            m = own == j
            if m.any():
                cent[j] = X[m].mean(0)
    near = np.argmin(((X[None] - cent[:, None]) ** 2).sum(-1), 1)
    pal = np.vstack([INK.astype(np.float64)[None], samples[near]])
    pal = np.unique(np.round(pal).astype(int), axis=0).astype(np.float64)
    return pal[np.argsort(oklab(pal)[:, 0])]


# --------------------------------------------------------------------------------------------
# Segmentation
# --------------------------------------------------------------------------------------------
def load_sheet(path: Path) -> np.ndarray:
    a = np.array(Image.open(path).convert("RGBA"))
    a[a[..., 3] < 40] = 0
    return a


def segment(rgba: np.ndarray, rows: int, n: int) -> list[np.ndarray]:
    """The n largest figures of a sheet as crops, in reading order. Loose bits join the nearest figure."""
    from scipy import ndimage as ndi
    op = rgba[..., 3] >= 100
    lab, cnt = ndi.label(ndi.binary_dilation(op, iterations=5))
    if cnt < n:
        raise SystemExit(f"   [seg] expected {n} figures, found {cnt}: figures are touching or missing")
    sizes = ndi.sum(op, lab, range(1, cnt + 1))
    big = [int(i) + 1 for i in np.argsort(-sizes)[:n]]
    if sizes[big[-1] - 1] < 0.18 * np.median([sizes[b - 1] for b in big]):
        raise SystemExit(f"   [seg] expected {n} figures, the smallest is a fragment: a cell is empty or two figures touch")
    bb = ndi.find_objects(lab)
    owner = np.zeros(cnt + 1, int)
    for b in big:
        owner[b] = b
    for i in range(1, cnt + 1):
        if owner[i] or sizes[i - 1] < 40:
            continue
        sl = bb[i - 1]
        cy, cx = (sl[0].start + sl[0].stop) / 2, (sl[1].start + sl[1].stop) / 2
        dists = [np.hypot(max(bb[b - 1][1].start - cx, 0, cx - bb[b - 1][1].stop),
                          max(bb[b - 1][0].start - cy, 0, cy - bb[b - 1][0].stop)) for b in big]
        if min(dists) < 30:
            owner[i] = big[int(np.argmin(dists))]
    figs = []
    for b, (cy, cx) in zip(big, ndi.center_of_mass(op, lab, big)):
        figs.append((cy, cx, np.isin(lab, np.nonzero(owner == b)[0]) & (rgba[..., 3] > 0)))
    figs.sort(key=lambda f: f[0])
    ys = np.array([f[0] for f in figs])
    cuts = sorted(int(g) + 1 for g in np.argsort(-np.diff(ys))[:rows - 1]) if rows > 1 else []
    out, prev = [], 0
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
def overlap(n_src: int, step: float, n_dst: int) -> np.ndarray:
    edges = step * np.arange(n_dst + 1)
    px = np.arange(n_src)[None]
    return (np.clip(edges[1:, None], px, px + 1) - np.clip(edges[:-1, None], px, px + 1)) / step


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
    """One figure at the sheet's body scale: majority vote per texel, binary alpha, 1 px ink outline."""
    from scipy import ndimage as ndi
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
    line = seen & near_edge & (lab[..., 0] < 0.22)        # the model's own outline: redrawn below, so it weighs little
    weight = a * np.where(line, 0.36, 1.0)
    idx = np.full(src.shape[:2], -1)
    sel = seen & ~line
    if sel.any():
        L = lab[sel]
        got = np.empty(len(L), int)
        for i in range(0, len(L), 40000):
            got[i:i + 40000] = np.argmin(((L[i:i + 40000, None] - pal_lab[None]) ** 2).sum(-1), 1)
        idx[sel] = got
    H, W = src.shape[:2]
    th, tw = int(np.ceil(H * scale)) + 1, int(np.ceil(W * scale)) + 1
    wy, wx = overlap(H, 1 / scale, th), overlap(W, 1 / scale, tw)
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
    lb, nc = ndi.label(solid, structure=np.ones((3, 3)))
    if nc:
        sz = ndi.sum(solid, lb, range(1, nc + 1))
        solid &= np.isin(lb, 1 + np.nonzero(sz >= 5)[0])
    pick = np.argmax(votes, 0)
    known = solid & (votes.sum(0) > 0.03)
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
    keep = {int(np.argmin(((pal - hex_rgb(c)) ** 2).sum(1))) for c in KEEP}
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
    edge = (n4(body) > 0) & ~body
    out[body, :3] = pal[col[body]].astype(np.uint8)
    out[body, 3] = 255
    out[edge, :3] = INK
    out[edge, 3] = 255
    ys, xs = np.nonzero(out[..., 3])
    return out[ys.min():ys.max() + 1, xs.min():xs.max() + 1]


def pivots(spr: np.ndarray) -> list[int]:
    """Pivot: x = median column of the upper body band, y = the frame's last row, the sole row on the
    ground (anti-teleport rule). skin.gd and tests/modo_dev.gd expect the last row in every clip."""
    from scipy import ndimage as ndi
    op = spr[..., 3] > 0
    h, w = op.shape
    thick = ndi.binary_opening(op, structure=np.ones((9, 9)))        # bow, blade and slash arcs never pull the pivot
    core = thick if thick.any() else op
    y0, y1 = int(h * 0.10), max(int(h * 0.62), int(h * 0.10) + 1)
    _, xs = np.nonzero(core[y0:y1])
    px = int(round(float(np.median(xs)))) if len(xs) else w // 2
    return [px, h - 1]


# --------------------------------------------------------------------------------------------
# Bake
# --------------------------------------------------------------------------------------------
def bake(src: Path, out: Path, portrait: bool = True) -> dict:
    cmap = clip_map()
    crops: dict[str, list[np.ndarray]] = {}
    for name, spec in SHEETS.items():
        path = src / f"sheet_{name}.png"
        if not path.exists():
            raise SystemExit(f"missing {path}: run `gen` first")
        print(f"  segment {name}", flush=True)
        crops[name] = segment(load_sheet(path), spec["rows"], spec["frames"] + 1)
    samp = []
    rng = np.random.default_rng(3)
    for figs in crops.values():
        for c in figs:
            px = c[c[..., 3] >= 200][:, :3]
            if len(px):
                samp.append(px[rng.choice(len(px), min(600, len(px)), replace=False)])
    samp = np.vstack(samp).astype(np.float64)
    samp = samp[oklab(samp)[:, 0] > 0.14]                 # outlines are handled by the ink colour
    pal = build_palette(samp, COLORS)
    pal_lab = oklab(pal)
    print(f"palette: {len(pal)} colours", flush=True)

    sprites: dict[str, list[np.ndarray]] = {}
    report = {}
    for name, figs in crops.items():
        calib = body_height(figs[0])
        scale = BODY_H / calib
        sprites[name] = [pixelize(c, scale, pal, pal_lab) for c in figs]
        hs = [s.shape[0] for s in sprites[name]]
        report[name] = {"calib_src_h": calib, "scale": round(scale, 4), "heights": hs}
        print(f"  {name:15s} figs={len(figs):2d} calib_h={calib} scale={scale:.4f} h={hs}", flush=True)

    frames: dict[str, list[tuple[np.ndarray, list[int]]]] = {}
    for clip in ORDER:
        frames[clip] = [(sprites[s][i], pivots(sprites[s][i])) for s, i in cmap[clip]]
    # pack: colours on top, the 1 px rim mask below
    x = y = PAD
    shelf = 0
    rects: dict[str, list[list[int]]] = {}
    placed = []
    for clip in ORDER:
        for spr, (px, py) in frames[clip]:
            h, w = spr.shape[:2]
            if x + w + PAD > SHEET_W:
                x, y, shelf = PAD, y + shelf + PAD, 0
            placed.append((spr, x, y))
            rects.setdefault(clip, []).append([x, y, w, h, px, py])
            x += w + PAD
            shelf = max(shelf, h)
    height = y + shelf + PAD
    sheet = np.zeros((height * 2, SHEET_W, 4), np.uint8)
    for spr, x0, y0 in placed:
        h, w = spr.shape[:2]
        sheet[y0:y0 + h, x0:x0 + w] = spr
        m = spr[..., 3] > 0
        q = np.pad(m, 1)
        inner = q[:-2, 1:-1] & q[2:, 1:-1] & q[1:-1, :-2] & q[1:-1, 2:]
        sheet[height + y0:height + y0 + h, x0:x0 + w][m & ~inner] = (255, 255, 255, 255)
    (out / "ui").mkdir(parents=True, exist_ok=True)
    Image.fromarray(sheet, "RGBA").save(out / "cast.png", optimize=True)

    face = (136, 56, 112, 112)
    if portrait:
        im = Image.open(src / "portrait.png").convert("RGB")
        w, h = im.size
        cw = min(w, int(h * 384 / 225))
        ch = int(cw * 225 / 384)
        x0 = max(0, min(w - cw, int(w * 0.5) - cw // 2))
        card = im.crop((x0, 0, x0 + cw, ch)).resize((384, 225), Image.BOX)
        card = card.quantize(colors=48, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).convert("RGBA")
        card.save(out / "ui" / "mizu.png")
    lines = [
        "extends RefCounted",
        "",
        "## Baked by tools/mizu_claude_gen.py (Mizu · Claude) in HD 2x pixel art from generated sheets.",
        "## Frame format: [x, y, width, height, pivot_x, pivot_y]; the pivot is under the soles,",
        "## at the centre of the body. The colours fill the top half of cast.png and a 1 px rim",
        "## mask the bottom half. TIMING is read by skin.gd: frames per second, strides per",
        "## second at Mizu's run speed, and how many frames lead into a held loop.",
        "const DENSITY := %.1f" % DENSITY,
        "const STAND_HEIGHT := %d" % STAND_H,
        "## Square crop of the face in ui/mizu.png for the small HUD and score icons.",
        "const FACE := Rect2(%d, %d, %d, %d)" % face,
        "const TIMING := {",
    ]
    for name in ORDER:
        meta = TIMING.get(name)
        if meta:
            body = ", ".join('"%s": %s' % (k, ("%d" % v) if isinstance(v, int) else ("%.1f" % v)) for k, v in meta.items())
            lines.append('\t"%s": {%s},' % (name, body))
    lines += ["}", "const CLIPS := {"]
    for name in ORDER:
        lines.append('\t"%s": [%s],' % (name, ", ".join("[" + ", ".join(str(int(v)) for v in r) + "]" for r in rects[name])))
    lines.append("}")
    (out / "atlas.gd").write_text("\n".join(lines) + "\n")
    top = sheet[:height]
    ncol = len(np.unique(top[top[..., 3] == 255][:, :3], axis=0))
    total = sum(len(v) for v in rects.values())
    summary = {"sheets": report, "colors": ncol, "frames": total, "atlas": [SHEET_W, height * 2],
               "partial_alpha": int(((sheet[..., 3] > 0) & (sheet[..., 3] < 255)).sum()),
               "idle_heights": [r[3] for r in rects["idle"]]}
    (src / "bake_report.json").write_text(json.dumps(summary, indent=1))
    print(f"atlas {SHEET_W}x{height * 2}, {total} frames, {ncol} colours", flush=True)
    return summary


def cmd_bake(args) -> None:
    bake(SRC, OUT)


# --------------------------------------------------------------------------------------------
# Self-test of the bake half, with stand-in sheets made of the official Mizu source frames
# --------------------------------------------------------------------------------------------
def standin_sheets(dst: Path, factor: float = 1.55) -> None:
    src = ROOT / "tools" / "cast_src" / "mizu"
    pool = {k: sorted(src.glob(k + "_[0-9][0-9].png")) for k in ("idle", "walk", "dash", "crouch", "wall")}
    pick = lambda name: pool["walk"] if name.startswith(("walk", "crouch_walk")) else pool["dash"] if name.startswith("dash") \
        else pool["crouch"] if name.startswith("crouch") else pool["wall"] if name == "wall" else pool["idle"]
    big = lambda p: (lambda im: im.resize((round(im.width * factor), round(im.height * factor)), Image.LANCZOS))(Image.open(p).convert("RGBA"))
    calib = big(pool["idle"][0])
    for name, spec in SHEETS.items():
        cols, rows = spec["cols"], spec["rows"]
        cw, ch = 1536 // cols, 1024 // rows
        if ch < calib.height + 20:                          # five-in-a-row sheets get a taller canvas
            ch = calib.height + 40
        sheet = Image.new("RGBA", (cw * cols, ch * rows), (0, 0, 0, 0))
        figs = [calib] + [big(pick(name)[i % len(pick(name))]) for i in range(spec["frames"])]
        for i, fig in enumerate(figs):
            cx, cy = (i % cols) * cw + cw // 2, (i // cols) * ch + ch - 14
            sheet.alpha_composite(fig, (cx - fig.width // 2, cy - fig.height))
        sheet.save(dst / f"sheet_{name}.png")


def cmd_selftest(args) -> None:
    with tempfile.TemporaryDirectory() as tmp:
        src, out = Path(tmp) / "src", Path(tmp) / "out"
        src.mkdir()
        standin_sheets(src)
        rep = bake(src, out, portrait=False)
        gd = (out / "atlas.gd").read_text()
        counts = {m.group(1): m.group(2).count("[") for m in re.finditer(r'"(\w+)": \[(\[.*\])\],', gd)}
        want = {c: len(v) for c, v in clip_map().items()}
        problems = []
        if counts != want:
            problems.append("clip frame counts differ from what skin.gd expects")
        if rep["frames"] != 223:
            problems.append(f"{rep['frames']} frames, expected 223")
        if rep["colors"] > COLORS + 1:
            problems.append(f"{rep['colors']} colours")
        if rep["partial_alpha"]:
            problems.append("partial alpha in the sheet")
        if any(abs(h - STAND_H) > 1 for h in rep["idle_heights"]):
            problems.append(f"idle heights {rep['idle_heights']} are not {STAND_H} px")
        if args.keep:
            keep = Path(args.keep)
            keep.mkdir(parents=True, exist_ok=True)
            for p in list(out.rglob("*.*")) + [src / "sheet_walk_a.png", src / "sheet_aim.png"]:
                (keep / p.name).write_bytes(p.read_bytes())
        if problems:
            sys.exit("selftest FAILED: " + "; ".join(problems))
        print(f"selftest ok: 27 clips, {rep['frames']} frames, {rep['colors']} colours, idle {min(rep['idle_heights'])}-"
              f"{max(rep['idle_heights'])} px, binary alpha")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("refs")
    a = sub.add_parser("anchor")
    a.add_argument("--force", action="store_true")
    g = sub.add_parser("gen")
    g.add_argument("--only", nargs="*")
    g.add_argument("--force", action="store_true")
    g.add_argument("--workers", type=int, default=4)
    sub.add_parser("bake")
    s = sub.add_parser("selftest")
    s.add_argument("--keep", help="also copy the test atlas and two stand-in sheets to this folder")
    args = ap.parse_args()
    {"refs": cmd_refs, "anchor": cmd_anchor, "gen": cmd_gen, "bake": cmd_bake, "selftest": cmd_selftest}[args.cmd](args)


if __name__ == "__main__":
    main()
