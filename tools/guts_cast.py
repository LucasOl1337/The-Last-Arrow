#!/usr/bin/env python3
"""Bake Guts (Cavaleiro Negro) from Google Flow Nano Banana 3 2K RGBA sheets
into isolated Modo Dev assets (`game/dev/cast/knight_guts.png`,
`game/dev/cast/guts_atlas.gd`, and `game/dev/ui/guts.png`).

Pipeline (/tla-criar-personagem):
- Pure native RGBA alpha from Nano Banana 3 (zero chroma-key artifacts).
- High-res painterly 4x density (`knight_density = 4.0`, ~240 px standing in atlas)
  so Guts stays razor-sharp on 4K TVs while matching the exact world hitbox scale
  of Ferro Negro / Grifo / Mizu.
"""

from __future__ import annotations

from collections import deque
from pathlib import Path
import numpy as np
from PIL import Image, ImageEnhance, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "tools" / "guts_src"
OUT_CAST = ROOT / "game" / "dev" / "cast"
OUT_UI = ROOT / "game" / "dev" / "ui"

# At density = 4.0, 240 atlas px = 60 world units = same standing height as Ferro/Grifo (120 px @ 2.0).
DENSITY = 4.0
STAND_H = 240
SHEET_W = 2048
PAD = 3


def crop_alpha(im: Image.Image, pad: int = 2, thr: int = 16) -> Image.Image:
    im = im.convert("RGBA")
    arr = np.array(im)
    ys, xs = np.where(arr[:, :, 3] > thr)
    if len(xs) == 0:
        return im
    return im.crop((
        max(0, int(xs.min()) - pad),
        max(0, int(ys.min()) - pad),
        min(im.width, int(xs.max()) + pad + 1),
        min(im.height, int(ys.max()) + pad + 1),
    ))


def split_row_cc(im: Image.Image, expected: int = 4, alpha_thr: int = 24) -> list[Image.Image]:
    """Separate 4 poses in a horizontal 2720x1530 sheet by connected components."""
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
    assert len(comps) == expected, f"Expected {expected} components, found {len(comps)}"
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


def split_sheet1_combat(im: Image.Image) -> list[Image.Image]:
    """Sheet 1 has Pose 3's Dragonslayer arc kissing Pose 4's cloak; split cleanly."""
    im = im.convert("RGBA")
    arr = np.array(im)

    # Pose 1 (Idle): clean zero-alpha gap at x=655..661
    p1 = crop_alpha(im.crop((0, 0, 658, 1530)))

    # Pose 2 (Horizontal crossbow shot): arrow tip ends at x~1485, y~620; clear Pose 3 cape below y=700
    a2 = arr[:, 658:1495].copy()
    a2[700:, (1245 - 658):, 3] = 0
    p2 = crop_alpha(Image.fromarray(a2, "RGBA"))

    # Pose 3 (Dragonslayer cleave): full blade tip extends to x=2200, y=1080
    x0_3, x1_3 = 1245, 2210
    a3 = arr[:, x0_3:x1_3].copy()
    # Clear Pose 2 arrow/crossbow at top-left
    a3[:730, :(1510 - x0_3), 3] = 0
    # Clear Pose 4's rear boot heel at bottom-right below Dragonslayer tip
    a3[1088:, (2140 - x0_3):, 3] = 0
    # Clear Pose 4's top sword/crimson lightning above y=620 on the right
    a3[:620, (2060 - x0_3):, 3] = 0
    # Clear Pose 4's cloak on the far right (x >= 2135, above blade tip y < 980)
    a3[:980, (2135 - x0_3):, 3] = 0
    # In the overlap band (x=1970..2135, y=620..955), keep only the bright steel slash/sparks, zero dark cloak
    sub_y0, sub_y1 = 620, 955
    sub_x0, sub_x1 = 1970 - x0_3, 2135 - x0_3
    patch = a3[sub_y0:sub_y1, sub_x0:sub_x1]
    luma = 0.299 * patch[:, :, 0] + 0.587 * patch[:, :, 1] + 0.114 * patch[:, :, 2]
    # Keep bright slash highlights and golden sparks; fade out dark cloak cloth
    dark_cloak = luma < 120
    patch[dark_cloak, 3] = 0
    # Softly clean any dark halo right outside the blade tip at x>=2090, y=910..985
    tip_band = a3[910:985, (2090 - x0_3):(2145 - x0_3)]
    tip_luma = 0.299 * tip_band[:, :, 0] + 0.587 * tip_band[:, :, 1] + 0.114 * tip_band[:, :, 2]
    tip_band[tip_luma < 95, 3] = 0
    p3 = crop_alpha(Image.fromarray(a3, "RGBA"))

    # Pose 4 (Berserker Fury): starts around x=2040 (cloak), blade/head/boots up to x=2640
    x0_4 = 2040
    a4 = arr[:, x0_4:2720].copy()
    # Clear Pose 3's Dragonslayer blade tip & sparks at bottom-left (x < 2205, y >= 945)
    a4[945:, :(2205 - x0_4), 3] = 0
    # Clear Pose 3's bright steel arc crossing left edge of cloak (x < 2135, y=620..945)
    ov4 = a4[620:945, :(2135 - x0_4)]
    ov4_luma = 0.299 * ov4[:, :, 0] + 0.587 * ov4[:, :, 1] + 0.114 * ov4[:, :, 2]
    ov4[ov4_luma > 135, 3] = 0
    # Clear faint top arc of Pose 3 above cloak (x < 2080, y < 620)
    a4[:620, :(2080 - x0_4), 3] = 0
    p4 = crop_alpha(Image.fromarray(a4, "RGBA"))
    return [p1, p2, p3, p4]


def scale_pose(im: Image.Image, target_h: int) -> Image.Image:
    im = crop_alpha(im, pad=2)
    ratio = target_h / im.height
    nw = max(1, int(round(im.width * ratio)))
    return im.resize((nw, target_h), Image.Resampling.LANCZOS)


def deform(im: Image.Image, sx: float = 1.0, sy: float = 1.0, angle: float = 0.0) -> Image.Image:
    w = max(1, int(round(im.width * sx)))
    h = max(1, int(round(im.height * sy)))
    out = im.resize((w, h), Image.Resampling.LANCZOS)
    if abs(angle) > 0.05:
        out = out.rotate(angle, resample=Image.Resampling.BICUBIC, expand=True)
    return crop_alpha(out, pad=2)


def berserk_fx(im: Image.Image, intensity: float = 1.0) -> Image.Image:
    """Apply dark-crimson Berserker Fury aura + contrast punch for ult_* clips."""
    im = im.convert("RGBA")
    # Expand canvas slightly for glowing crimson edge aura
    margin = 10
    canvas = Image.new("RGBA", (im.width + margin * 2, im.height + margin * 2), (0, 0, 0, 0))
    canvas.paste(im, (margin, margin))
    arr = np.array(canvas, dtype=np.float32)
    alpha = arr[:, :, 3] / 255.0

    # Soft crimson aura behind the character
    mask_img = Image.fromarray((alpha * 255).astype(np.uint8), "L")
    glow = np.array(mask_img.filter(ImageFilter.GaussianBlur(radius=6.0 * intensity)), dtype=np.float32) / 255.0
    aura_a = np.clip((glow - alpha * 0.85) * 1.45 * intensity, 0.0, 0.85)

    # Slightly darker, punchier armor with subtle warm crimson rim on body
    rgb = arr[:, :, :3].copy()
    rgb[:, :, 0] = np.clip(rgb[:, :, 0] * (1.0 + 0.14 * intensity) + 10.0 * intensity, 0, 255)
    rgb[:, :, 1] = np.clip(rgb[:, :, 1] * (1.0 - 0.10 * intensity), 0, 255)
    rgb[:, :, 2] = np.clip(rgb[:, :, 2] * (1.0 - 0.12 * intensity), 0, 255)

    # Composite body over crimson aura
    aura_rgb = np.zeros_like(rgb)
    aura_rgb[:, :, 0] = 225.0
    aura_rgb[:, :, 1] = 28.0
    aura_rgb[:, :, 2] = 38.0

    out_a = alpha + aura_a * (1.0 - alpha)
    safe_a = np.where(out_a > 1e-4, out_a, 1.0)
    out_rgb = (rgb * alpha[:, :, None] + aura_rgb * (aura_a * (1.0 - alpha))[:, :, None]) / safe_a[:, :, None]

    out = np.zeros_like(arr, dtype=np.uint8)
    out[:, :, :3] = np.clip(out_rgb, 0, 255).astype(np.uint8)
    out[:, :, 3] = np.clip(out_a * 255.0, 0, 255).astype(np.uint8)
    return crop_alpha(Image.fromarray(out, "RGBA"), pad=2)


def sole_pivot(im: Image.Image, x_bias: float = 0.5, y_offset: int = 0) -> tuple[int, int]:
    """Compute (pivot_x, pivot_y) anchored right under the boots."""
    arr = np.array(im.convert("RGBA"))
    a = arr[:, :, 3]
    ys, xs = np.where(a > 80)
    if len(xs) == 0:
        return im.width // 2, im.height - 1
    y_max = int(ys.max())
    # Look at bottom 12% of solid pixels (boots!) to anchor X cleanly under feet
    foot_band = ys >= (y_max - max(10, int(im.height * 0.12)))
    fxs = xs[foot_band]
    if len(fxs) > 0:
        # Use weighted blend between boot center and horizontal bias
        px = int(round(np.percentile(fxs, 50) * 0.75 + (im.width * x_bias) * 0.25))
    else:
        px = int(round(im.width * x_bias))
    py = max(1, min(im.height - 1, y_max + y_offset))
    return px, py


def build() -> None:
    # 1. Selection portrait (640x640 RGB matching game/dev/ui/grifo.png)
    OUT_UI.mkdir(parents=True, exist_ok=True)
    port = Image.open(SRC / "retrato.jpg").convert("RGB").resize((640, 640), Image.Resampling.LANCZOS)
    port.save(OUT_UI / "guts.png", optimize=True)
    print(f"Portrait saved: {OUT_UI / 'guts.png'} ({port.size})")

    # 2. Load and extract all 18 source poses
    ancora = crop_alpha(Image.open(SRC / "ancora.png"))
    corrida = crop_alpha(Image.open(SRC / "corrida.png"))
    s1_idle, s1_shoot, s1_melee, s1_ult = split_sheet1_combat(Image.open(SRC / "sheet1_combat.png"))
    s2_run1, s2_run2, s2_jump, s2_fall = split_row_cc(Image.open(SRC / "sheet2_locomotion.png"), 4)
    s3_crouch, s3_wall, s3_dash, s3_death = split_row_cc(Image.open(SRC / "sheet3_mobility.png"), 4)
    s4_high, s4_up, s4_low, s4_windup = split_row_cc(Image.open(SRC / "sheet4_aim_melee.png"), 4)

    # 3. Normalize heights to consistent game body scale (STAND_H = 240 px @ density 4.0)
    # Taller poses (raised sword/aim up) get proportional height so body stays constant!
    p_idle = scale_pose(s1_idle, 276)          # sword extends slightly above head
    p_ancora = scale_pose(ancora, 278)         # sword + horizontal crossbow aim
    p_shoot = scale_pose(s1_shoot, 256)        # horizontal bolt shot
    p_high = scale_pose(s4_high, 274)          # 45° up bolt shot
    p_up = scale_pose(s4_up, 316)              # 90° straight up arm + bolt
    p_low = scale_pose(s4_low, 256)            # 45° down bolt shot
    p_down = deform(p_low, 1.0, 1.0, -14.0)    # steeper down shot
    p_windup = scale_pose(s4_windup, 318)      # overhead Dragonslayer windup
    p_melee = scale_pose(s1_melee, 290)        # colossal cleave with steel arc
    p_ult = scale_pose(s1_ult, 304)            # berserker fury crimson charge
    p_run_a = scale_pose(s2_run1, 244)
    p_run_b = scale_pose(s2_run2, 240)
    p_run_c = scale_pose(corrida, 250)
    p_jump = scale_pose(s2_jump, 294)
    p_fall = scale_pose(s2_fall, 286)
    p_crouch = scale_pose(s3_crouch, 200)
    p_wall = scale_pose(s3_wall, 270)
    p_dash = scale_pose(s3_dash, 224)
    p_death = scale_pose(s3_death, 212)

    # 4. Pack unique frames into a shelf-packed RGBA atlas, referencing by name
    unique: dict[str, tuple[Image.Image, tuple[int, int]]] = {}

    def reg(name: str, im: Image.Image, x_bias: float = 0.5, y_off: int = 0) -> str:
        if name not in unique:
            unique[name] = (im, sole_pivot(im, x_bias=x_bias, y_offset=y_off))
        return name

    # Normal frames
    idle_0 = reg("idle_0", p_idle, 0.50)
    idle_1 = reg("idle_1", deform(p_idle, 1.006, 0.990), 0.50)
    idle_2 = reg("idle_2", deform(p_idle, 1.012, 0.982), 0.50)

    walk_0 = reg("walk_0", p_run_a, 0.52)
    walk_1 = reg("walk_1", p_run_b, 0.52)
    walk_2 = reg("walk_2", p_run_c, 0.54)
    walk_3 = reg("walk_3", deform(p_run_b, 1.02, 0.97, -2.0), 0.52)
    walk_4 = reg("walk_4", deform(p_run_a, 0.99, 1.01, 1.5), 0.52)
    walk_5 = reg("walk_5", deform(p_run_c, 1.01, 0.98, -1.5), 0.54)

    jump_0 = reg("jump_0", deform(p_crouch, 1.03, 0.95), 0.50)
    jump_1 = reg("jump_1", p_jump, 0.54)
    jump_2 = reg("jump_2", deform(p_jump, 0.98, 1.03, -3.0), 0.54)

    fall_0 = reg("fall_0", p_fall, 0.52)
    fall_1 = reg("fall_1", deform(p_fall, 1.02, 0.98, 2.5), 0.52)

    crouch_0 = reg("crouch_0", deform(p_idle, 1.03, 0.92), 0.50)
    crouch_1 = reg("crouch_1", p_crouch, 0.48)
    crouch_2 = reg("crouch_2", deform(p_crouch, 1.02, 0.97), 0.48)

    wall_0 = reg("wall_0", p_wall, 0.62)
    wall_1 = reg("wall_1", deform(p_wall, 1.01, 0.99), 0.62)

    dash_0 = reg("dash_0", p_dash, 0.55)
    dash_1 = reg("dash_1", deform(p_dash, 1.05, 0.95, -3.0), 0.55)

    melee_0 = reg("melee_0", p_windup, 0.58)
    melee_1 = reg("melee_1", deform(p_windup, 1.03, 0.97, -6.0), 0.58)
    melee_2 = reg("melee_2", p_melee, 0.42)  # IMPACT_FRAME.knight == 2!
    melee_3 = reg("melee_3", deform(p_melee, 1.02, 0.98, -3.0), 0.42)

    death_0 = reg("death_0", deform(p_death, 1.0, 1.06, 5.0), 0.50)
    death_1 = reg("death_1", p_death, 0.50)
    death_2 = reg("death_2", deform(p_death, 1.03, 0.96, -2.0), 0.50)

    aim_0 = reg("aim_0", p_ancora, 0.48)
    aim_1 = reg("aim_1", deform(p_ancora, 1.01, 0.99), 0.48)
    shoot_0 = reg("shoot_0", p_shoot, 0.44)
    shoot_1 = reg("shoot_1", deform(p_shoot, 0.99, 1.01, 1.5), 0.44)

    high_0 = reg("high_0", p_high, 0.46)
    high_1 = reg("high_1", deform(p_high, 0.99, 1.01, 2.0), 0.46)
    up_0 = reg("up_0", p_up, 0.48)
    up_1 = reg("up_1", deform(p_up, 0.99, 1.01, 1.5), 0.48)
    low_0 = reg("low_0", p_low, 0.46)
    low_1 = reg("low_1", deform(p_low, 1.01, 0.99, -2.0), 0.46)
    down_0 = reg("down_0", p_down, 0.46)
    down_1 = reg("down_1", deform(p_down, 1.01, 0.99, -2.0), 0.46)

    # Berserker Fury (ult_*) frames: glowing crimson aura + dedicated Fury pose!
    u_idle_0 = reg("u_idle_0", berserk_fx(p_idle, 1.0), 0.50)
    u_idle_1 = reg("u_idle_1", berserk_fx(deform(p_idle, 1.015, 0.985), 1.15), 0.50)
    u_walk_0 = reg("u_walk_0", berserk_fx(p_run_a, 1.0), 0.52)
    u_walk_1 = reg("u_walk_1", berserk_fx(p_run_b, 1.1), 0.52)
    u_walk_2 = reg("u_walk_2", berserk_fx(p_run_c, 1.15), 0.54)
    u_jump = reg("u_jump", berserk_fx(p_jump, 1.1), 0.54)
    u_fall = reg("u_fall", berserk_fx(p_fall, 1.1), 0.52)
    u_crouch = reg("u_crouch", berserk_fx(p_crouch, 1.0), 0.48)
    u_wall = reg("u_wall", berserk_fx(p_wall, 1.0), 0.62)
    u_dash = reg("u_dash", berserk_fx(p_dash, 1.2), 0.55)
    u_fury_0 = reg("u_fury_0", berserk_fx(p_ult, 0.8), 0.56)
    u_fury_1 = reg("u_fury_1", berserk_fx(p_melee, 1.25), 0.42)
    u_windup = reg("u_windup", berserk_fx(p_windup, 1.15), 0.58)

    # Shelf-pack all unique frames into SHEET_W width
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
    atlas_path = OUT_CAST / "knight_guts.png"
    atlas_im.save(atlas_path, optimize=True)
    print(f"Atlas saved: {atlas_path} ({atlas_im.size}, {len(unique)} unique frames)")

    # 5. Build complete 33-clip dictionary matching grifo_atlas.gd / modo_dev.gd
    clips_spec = {
        "idle": [idle_0, idle_1, idle_2, idle_1, idle_0, idle_1],
        "walk": [walk_0, walk_1, walk_2, walk_3, walk_4, walk_1, walk_5, walk_3],
        "jump": [jump_0, jump_1, jump_2, jump_1],
        "fall": [fall_0, fall_1, fall_0, fall_1],
        "land": [crouch_1, crouch_2, crouch_0, idle_0],
        "crouch": [crouch_0, crouch_1, crouch_2, crouch_1],
        "wall": [wall_0, wall_1, wall_0, wall_1],
        "dash": [dash_0, dash_1, dash_1, dash_0, walk_2],
        "air_dash": [dash_0, dash_1, dash_1, dash_0, fall_0],
        "melee": [melee_2, melee_3, melee_3, melee_1, melee_0, idle_0],
        "air_melee": [melee_2, melee_3, melee_3, melee_0, fall_0, fall_1],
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
        "ult_idle": [u_idle_0, u_idle_1, u_idle_0, u_idle_1, u_idle_0, u_idle_1],
        "ult_walk": [u_walk_0, u_walk_1, u_walk_2, u_walk_1, u_walk_0, u_walk_1, u_walk_2, u_walk_1],
        "ult_jump": [u_crouch, u_jump, u_fury_0, u_jump],
        "ult_fall": [u_fall, u_fury_0, u_fall, u_fall],
        "ult_land": [u_crouch, u_crouch, u_idle_1, u_idle_0],
        "ult_crouch": [u_idle_1, u_crouch, u_crouch, u_crouch],
        "ult_wall": [u_wall, u_wall, u_wall, u_wall],
        "ult_dash": [u_dash, u_fury_0, u_dash, u_dash, u_walk_2],
        "ult_air_dash": [u_dash, u_fury_0, u_dash, u_dash, u_fall],
        "ult_melee": [u_fury_1, u_fury_1, u_fury_0, u_fury_0, u_windup, u_idle_0],
        "ult_air_melee": [u_fury_1, u_fury_1, u_fury_0, u_windup, u_fall, u_fall],
    }

    lines = [
        "# Generated by tools/guts_cast.py from tools/guts_src/ (Google Flow Nano Banana 3 · 2K RGBA).",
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

    gd_path = OUT_CAST / "guts_atlas.gd"
    gd_path.write_text("\n".join(lines), encoding="utf-8")
    print(f"Atlas script saved: {gd_path} ({len(clips_spec)} clips)")


if __name__ == "__main__":
    build()
