#!/usr/bin/env python3
"""Bake Kai'Sa (Filha do Vazio) from Google Flow Nano Banana 3 2K RGBA multi-frame sheets
into isolated Modo Dev assets (`game/dev/cast/knight_kaisa.png`,
`game/dev/cast/kaisa_atlas.gd`, and `game/dev/ui/kaisa.png`).

Pipeline (/tla-criar-personagem · upgraded multi-frame edition):
- 7 pure native RGBA 2K sheets (54 zero-overlap frames total!) + locked anchor + portrait.
- Valley-projection cell splitting preserves floating Void shoulder pods & plasma sparks
  with zero bleed between adjacent sprites.
- Uniform per-sheet body scaling keeps head/torso/boot proportions 100% locked across
  all 33 clips and matched to Mizu's exact standing height (~220 px head-to-sole @ 4x).
- Genuine multi-frame cycles: 6 real idle frames, 8 real run frames, 4 real shoot frames,
  4 real melee frames, 4 real jump/fall frames, 4 real land/dash frames, 4 real crouch/wall
  frames, 4 real death frames, 4 directional aim frames, and 11 real Void-Helmeted Ultimate frames.
"""

from __future__ import annotations

from pathlib import Path
import numpy as np
from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "tools" / "kaisa_src"
OUT_CAST = ROOT / "game" / "dev" / "cast"
OUT_UI = ROOT / "game" / "dev" / "ui"

# At density = 4.0, Mizu's standing head-to-sole height is 222 px (111 px @ 2x).
# Kai'Sa's floating Void shoulder pods rise ~12% above her head, so 246 px standing total
# aligns her head, shoulders, and boots pixel-for-pixel with Mizu and Vyra!
DENSITY = 4.0
STAND_TOTAL_H = 246.0
SHEET_W = 2048
PAD = 3


def crop_alpha(im: Image.Image, pad: int = 2, thr: int = 14) -> Image.Image:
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


def split_grid_valley(path: Path, rows: int, cols: int, thr: int = 16) -> list[list[Image.Image]]:
    """Split a clean RGBA sprite sheet by zero-alpha valley projections, preserving
    disconnected floating shoulder pods and plasma sparks inside each cell."""
    im = Image.open(path).convert("RGBA")
    arr = np.array(im)
    a = arr[:, :, 3] > thr
    H, W = a.shape

    row_proj = a.sum(axis=1)
    y_splits = [0]
    for r in range(1, rows):
        ctr = int(H * r / rows)
        lo, hi = max(0, ctr - int(H * 0.10)), min(H, ctr + int(H * 0.10))
        y_splits.append(lo + int(np.argmin(row_proj[lo:hi])))
    y_splits.append(H)

    grid: list[list[Image.Image]] = []
    for r in range(rows):
        y0, y1 = y_splits[r], y_splits[r + 1]
        col_proj = a[y0:y1, :].sum(axis=0)
        x_splits = [0]
        for c in range(1, cols):
            ctr = int(W * c / cols)
            lo, hi = max(0, ctr - 160), min(W, ctr + 160)
            x_splits.append(lo + int(np.argmin(col_proj[lo:hi])))
        x_splits.append(W)
        row_imgs: list[Image.Image] = []
        for c in range(cols):
            cell = im.crop((x_splits[c], y0, x_splits[c + 1], y1))
            row_imgs.append(crop_alpha(cell, pad=2))
        grid.append(row_imgs)
    return grid


def scale_uniform(im: Image.Image, factor: float) -> Image.Image:
    nw = max(1, int(round(im.width * factor)))
    nh = max(1, int(round(im.height * factor)))
    return crop_alpha(im.resize((nw, nh), Image.Resampling.LANCZOS), pad=2)


def void_overdrive_fx(im: Image.Image, intensity: float = 0.75) -> Image.Image:
    """Subtle glowing magenta-violet Void overdrive rim pulse for helmeted Ultimate frames."""
    im = im.convert("RGBA")
    margin = 8
    canvas = Image.new("RGBA", (im.width + margin * 2, im.height + margin * 2), (0, 0, 0, 0))
    canvas.paste(im, (margin, margin))
    arr = np.array(canvas, dtype=np.float32)
    alpha = arr[:, :, 3] / 255.0

    mask_img = Image.fromarray((alpha * 255).astype(np.uint8), "L")
    glow = np.array(mask_img.filter(ImageFilter.GaussianBlur(radius=5.0 * intensity)), dtype=np.float32) / 255.0
    aura_a = np.clip((glow - alpha * 0.88) * 1.35 * intensity, 0.0, 0.72)

    rgb = arr[:, :, :3].copy()
    # Slight magenta-violet energy lift on the symbiote suit
    rgb[:, :, 0] = np.clip(rgb[:, :, 0] * (1.0 + 0.07 * intensity) + 6.0 * intensity, 0, 255)
    rgb[:, :, 2] = np.clip(rgb[:, :, 2] * (1.0 + 0.09 * intensity) + 8.0 * intensity, 0, 255)

    aura_rgb = np.zeros_like(rgb)
    aura_rgb[:, :, 0] = 228.0
    aura_rgb[:, :, 1] = 68.0
    aura_rgb[:, :, 2] = 250.0

    out_a = alpha + aura_a * (1.0 - alpha)
    safe_a = np.where(out_a > 1e-4, out_a, 1.0)
    out_rgb = (rgb * alpha[:, :, None] + aura_rgb * (aura_a * (1.0 - alpha))[:, :, None]) / safe_a[:, :, None]

    out = np.zeros_like(arr, dtype=np.uint8)
    out[:, :, :3] = np.clip(out_rgb, 0, 255).astype(np.uint8)
    out[:, :, 3] = np.clip(out_a * 255.0, 0, 255).astype(np.uint8)
    return crop_alpha(Image.fromarray(out, "RGBA"), pad=2)


def sole_pivot(im: Image.Image, x_mode: str = "feet", x_bias: float = 0.5, y_offset: int = 0) -> tuple[int, int]:
    """Compute (pivot_x, pivot_y) cleanly anchored under the boots."""
    arr = np.array(im.convert("RGBA"))
    a = arr[:, :, 3]
    ys, xs = np.where(a > 90)
    if len(xs) == 0:
        return im.width // 2, im.height - 1
    y_max = int(ys.max())
    if x_mode == "center":
        px = int(round(np.percentile(xs, 50) * 0.7 + (im.width * x_bias) * 0.3))
    elif x_mode == "wall":
        # Anchor near her right edge / torso against the wall
        px = int(round(im.width * x_bias))
    else:
        # Look at bottom 15% of solid pixels (boots) to lock X cleanly under stance center
        foot_band = ys >= (y_max - max(12, int(im.height * 0.15)))
        fxs = xs[foot_band]
        if len(fxs) > 0:
            # Midpoint between front and rear boot prevents jitter during wide stances
            boot_mid = 0.5 * (float(fxs.min()) + float(fxs.max()))
            body_mid = float(np.percentile(xs, 50))
            px = int(round(boot_mid * 0.65 + body_mid * 0.35))
        else:
            px = int(round(im.width * x_bias))
    py = max(1, min(im.height - 1, y_max + y_offset))
    return px, py


def build() -> None:
    # 1. Selection portrait (640x640 RGB matching game/dev/ui/guts.png)
    OUT_UI.mkdir(parents=True, exist_ok=True)
    port = Image.open(SRC / "retrato.jpg").convert("RGB").resize((640, 640), Image.Resampling.LANCZOS)
    port.save(OUT_UI / "kaisa.png", optimize=True)
    print(f"Portrait saved: {OUT_UI / 'kaisa.png'} ({port.size})")

    # 2. Extract all 54 source frames across 7 clean RGBA sheets
    s1 = split_grid_valley(SRC / "sheet1_idle6.png", 2, 3)         # 6 idle frames
    s2 = split_grid_valley(SRC / "sheet2_run8.png", 2, 4)          # 8 run frames
    s3 = split_grid_valley(SRC / "sheet3_combat.png", 2, 4)        # 4 shoot + 4 melee
    s4 = split_grid_valley(SRC / "sheet4_air_dash.png", 2, 4)      # 2 jump, 2 fall, 1 land, 3 dash
    s5 = split_grid_valley(SRC / "sheet5_crouch_wall_death.png", 2, 4)  # 2 crouch, 2 wall, 4 death
    s6 = split_grid_valley(SRC / "sheet6_aim_ult_helmet.png", 2, 4)     # 4 dir aim + 4 ult helmet
    s7 = split_grid_valley(SRC / "sheet7_ult_bonus.png", 2, 4)          # melee follow-through + 7 ult helmet

    # 3. Compute uniform per-sheet scale factors locked to STAND_TOTAL_H (~246 px @ 4x)
    # Using reference standing frames in each sheet keeps body size 100% consistent!
    idle_raw = s1[0] + s1[1]
    k_s1 = STAND_TOTAL_H / float(np.median([im.height for im in idle_raw]))

    run_raw = s2[0] + s2[1]
    # Use the tall contact frames (indices 0, 3, 4, 7) to lock stride height = ~242 px
    k_s2 = (STAND_TOTAL_H - 4.0) / float(np.median([run_raw[i].height for i in (0, 3, 4, 7)]))

    # Sheet 3: row 0 shoot (4 standing frames ~674 px), row 1 melee (coiled ~648 px)
    k_s3_shoot = STAND_TOTAL_H / float(np.median([im.height for im in s3[0]]))
    k_s3_melee = (STAND_TOTAL_H - 6.0) / float(np.median([s3[1][0].height, s3[1][1].height, s3[1][3].height]))

    # Sheet 4: dash_start (s4[1][1], ~625) and dash_brake (s4[1][3], ~648) are standing upright refs!
    k_s4 = STAND_TOTAL_H / float(s4[1][3].height)

    # Sheet 5: death_1 (s5[1][0], ~658) is upright standing reference!
    k_s5 = STAND_TOTAL_H / float(s5[1][0].height)

    # Sheet 6: row 0 aim_high (~633) & aim_low (~617) are standing refs (aim_up is taller only because arm+beam goes straight up!)
    k_s6_aim = STAND_TOTAL_H / float(np.mean([s6[0][0].height, s6[0][2].height]))
    # Sheet 6 row 1: ult_activate (s6[1][0], ~673) is upright standing helmeted ref!
    k_s6_ult = (STAND_TOTAL_H + 4.0) / float(s6[1][0].height)

    # Sheet 7: melee follow-through (s7[0][0]) matches sheet 3 melee height; helmeted sprint frames match sheet 6 ult!
    k_s7_melee = (STAND_TOTAL_H - 4.0) / float(s7[0][0].height)
    k_s7_ult = (STAND_TOTAL_H - 2.0) / float(np.median([s7[0][1].height, s7[0][2].height]))

    print(
        f"Uniform scales: s1={k_s1:.3f} s2={k_s2:.3f} s3_sh={k_s3_shoot:.3f} s3_me={k_s3_melee:.3f} "
        f"s4={k_s4:.3f} s5={k_s5:.3f} s6_aim={k_s6_aim:.3f} s6_ult={k_s6_ult:.3f} s7_ult={k_s7_ult:.3f}"
    )

    unique: dict[str, tuple[Image.Image, tuple[int, int]]] = {}

    def reg(name: str, im: Image.Image, x_mode: str = "feet", x_bias: float = 0.5, y_off: int = 0) -> str:
        if name not in unique:
            unique[name] = (im, sole_pivot(im, x_mode=x_mode, x_bias=x_bias, y_offset=y_off))
        return name

    # --- IDLE: 6 genuine hand-drawn frames (breathing + hair sway + pod hover) ---
    idle = [reg(f"idle_{i}", scale_uniform(idle_raw[i], k_s1)) for i in range(6)]

    # --- WALK / RUN: 8 genuine hand-drawn frames (full alternating cycle!) ---
    walk = [reg(f"walk_{i}", scale_uniform(run_raw[i], k_s2)) for i in range(8)]

    # --- RANGED PLASMA SHOOT: 4 genuine frames ---
    sh_aim = reg("shoot_0", scale_uniform(s3[0][0], k_s3_shoot))
    sh_chg = reg("shoot_1", scale_uniform(s3[0][1], k_s3_shoot))
    sh_fire = reg("shoot_2", scale_uniform(s3[0][2], k_s3_shoot))
    sh_rec = reg("shoot_3", scale_uniform(s3[0][3], k_s3_shoot))

    # --- DIRECTIONAL AIM & SHOOT (5 angles) ---
    aim_high = reg("aim_high", scale_uniform(s6[0][0], k_s6_aim))
    aim_up = reg("aim_up", scale_uniform(s6[0][1], k_s6_aim))
    aim_low = reg("aim_low", scale_uniform(s6[0][2], k_s6_aim))
    aim_down = reg("aim_down", scale_uniform(s6[0][3], k_s6_aim))
    # Subtle charged flare for directional shoot impact (preserving exact body!)
    shoot_high = reg("shoot_high", void_overdrive_fx(scale_uniform(s6[0][0], k_s6_aim), 0.55))
    shoot_up = reg("shoot_up", void_overdrive_fx(scale_uniform(s6[0][1], k_s6_aim), 0.55))
    shoot_low = reg("shoot_low", void_overdrive_fx(scale_uniform(s6[0][2], k_s6_aim), 0.55))
    shoot_down = reg("shoot_down", void_overdrive_fx(scale_uniform(s6[0][3], k_s6_aim), 0.55))

    # --- VOID BLADE MELEE: 4 genuine frames (with Sheet 7 pod-fixed follow-through!) ---
    me_wind = reg("melee_0", scale_uniform(s3[1][0], k_s3_melee))
    me_slash = reg("melee_1", scale_uniform(s3[1][1], k_s3_melee))
    me_follow = reg("melee_2", scale_uniform(s7[0][0], k_s7_melee))
    me_rec = reg("melee_3", scale_uniform(s3[1][3], k_s3_melee))

    # --- JUMP, FALL, LAND, DASH: 8 genuine frames ---
    j_launch = reg("jump_0", scale_uniform(s4[0][0], k_s4), x_mode="center")
    j_apex = reg("jump_1", scale_uniform(s4[0][1], k_s4), x_mode="center")
    f_1 = reg("fall_0", scale_uniform(s4[0][2], k_s4), x_mode="center")
    f_2 = reg("fall_1", scale_uniform(s4[0][3], k_s4), x_mode="center")
    land_0 = reg("land_0", scale_uniform(s4[1][0], k_s4))
    d_start = reg("dash_0", scale_uniform(s4[1][1], k_s4))
    d_burst = reg("dash_1", scale_uniform(s4[1][2], k_s4), x_mode="center")
    d_brake = reg("dash_2", scale_uniform(s4[1][3], k_s4))

    # --- CROUCH, WALL, DEATH: 8 genuine frames ---
    cr_0 = reg("crouch_0", scale_uniform(s5[0][0], k_s5))
    cr_1 = reg("crouch_1", scale_uniform(s5[0][1], k_s5))
    wl_0 = reg("wall_0", scale_uniform(s5[0][2], k_s5), x_mode="wall", x_bias=0.62)
    wl_1 = reg("wall_1", scale_uniform(s5[0][3], k_s5), x_mode="wall", x_bias=0.62)
    dt_0 = reg("death_0", scale_uniform(s5[1][0], k_s5))
    dt_1 = reg("death_1", scale_uniform(s5[1][1], k_s5), x_mode="center")
    dt_2 = reg("death_2", scale_uniform(s5[1][2], k_s5))
    dt_3 = reg("death_3", scale_uniform(s5[1][3], k_s5), x_mode="center")

    # --- ULTIMATE / KILLER INSTINCT (ALL 11 GENUINE VOID-HELMETED FRAMES!) ---
    u_act_im = scale_uniform(s6[1][0], k_s6_ult)
    u_idle_0 = reg("u_idle_0", u_act_im)
    u_idle_1 = reg("u_idle_1", void_overdrive_fx(u_act_im, 0.70))
    u_idle_2 = reg("u_idle_2", void_overdrive_fx(u_act_im, 1.05))

    u_run_a = reg("u_run_0", scale_uniform(s6[1][1], k_s6_ult))
    u_run_p = reg("u_run_1", scale_uniform(s7[0][1], k_s7_ult))
    u_run_d = reg("u_run_2", scale_uniform(s7[0][2], k_s7_ult))
    u_run_b = reg("u_run_3", scale_uniform(s6[1][2], k_s6_ult))
    u_run_a2 = reg("u_run_4", void_overdrive_fx(scale_uniform(s6[1][1], k_s6_ult), 0.75))
    u_run_p2 = reg("u_run_5", void_overdrive_fx(scale_uniform(s7[0][1], k_s7_ult), 0.75))
    u_run_d2 = reg("u_run_6", void_overdrive_fx(scale_uniform(s7[0][2], k_s7_ult), 0.85))
    u_run_b2 = reg("u_run_7", void_overdrive_fx(scale_uniform(s6[1][2], k_s6_ult), 0.75))

    u_jump_0 = reg("u_jump_0", scale_uniform(s7[0][3], k_s7_ult), x_mode="center")
    u_jump_1 = reg("u_jump_1", void_overdrive_fx(scale_uniform(s7[0][3], k_s7_ult), 0.85), x_mode="center")
    u_fall_0 = reg("u_fall_0", scale_uniform(s7[1][0], k_s7_ult), x_mode="center")
    u_fall_1 = reg("u_fall_1", void_overdrive_fx(scale_uniform(s7[1][0], k_s7_ult), 0.80), x_mode="center")
    u_cr_0 = reg("u_crouch_0", scale_uniform(s7[1][1], k_s7_ult))
    u_cr_1 = reg("u_crouch_1", void_overdrive_fx(scale_uniform(s7[1][1], k_s7_ult), 0.85))
    u_wl_0 = reg("u_wall_0", scale_uniform(s7[1][2], k_s7_ult), x_mode="wall", x_bias=0.62)
    u_wl_1 = reg("u_wall_1", void_overdrive_fx(scale_uniform(s7[1][2], k_s7_ult), 0.80), x_mode="wall", x_bias=0.62)
    u_dash_0 = reg("u_dash_0", scale_uniform(s7[1][3], k_s7_ult), x_mode="center")
    u_dash_1 = reg("u_dash_1", void_overdrive_fx(scale_uniform(s7[1][3], k_s7_ult), 0.95), x_mode="center")
    u_slash_0 = reg("u_slash_0", scale_uniform(s6[1][3], k_s6_ult))
    u_slash_1 = reg("u_slash_1", void_overdrive_fx(scale_uniform(s6[1][3], k_s6_ult), 1.0))

    # 4. Shelf-pack all unique frames into SHEET_W RGBA atlas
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
    atlas_path = OUT_CAST / "knight_kaisa.png"
    atlas_im.save(atlas_path, optimize=True)
    print(f"Atlas saved: {atlas_path} ({atlas_im.size}, {len(unique)} unique frames)")

    # 5. Complete 33-clip dictionary for Modo Dev (density 4.0)
    # Note: Melee impact happens on frame 0 in combat.gd, so slash impact leads cleanly!
    clips_spec = {
        "idle": [idle[0], idle[1], idle[2], idle[3], idle[4], idle[5]],
        "walk": [walk[0], walk[1], walk[2], walk[3], walk[4], walk[5], walk[6], walk[7]],
        "jump": [j_launch, j_launch, j_apex, j_apex],
        "fall": [f_1, f_1, f_2, f_2],
        "land": [land_0, land_0, d_brake, idle[0]],
        "crouch": [cr_0, cr_1, cr_0, cr_1],
        "wall": [wl_0, wl_1, wl_0, wl_1],
        "dash": [d_start, d_burst, d_burst, d_burst, d_brake],
        "air_dash": [d_start, d_burst, d_burst, d_burst, f_1],
        "melee": [me_slash, me_slash, me_follow, me_follow, me_rec, me_wind],
        "air_melee": [me_slash, me_slash, me_follow, me_follow, f_1, f_2],
        "death": [dt_0, dt_1, dt_2, dt_3],
        "aim": [sh_aim, sh_aim, sh_chg, sh_chg],
        "shoot": [sh_fire, sh_fire, sh_rec, sh_aim, idle[0]],
        "aim_high": [aim_high, aim_high, shoot_high, shoot_high],
        "shoot_high": [shoot_high, shoot_high, aim_high, aim_high, idle[0]],
        "aim_up": [aim_up, aim_up, shoot_up, shoot_up],
        "shoot_up": [shoot_up, shoot_up, aim_up, aim_up, idle[0]],
        "aim_low": [aim_low, aim_low, shoot_low, shoot_low],
        "shoot_low": [shoot_low, shoot_low, aim_low, aim_low, idle[0]],
        "aim_down": [aim_down, aim_down, shoot_down, shoot_down],
        "shoot_down": [shoot_down, shoot_down, aim_down, aim_down, idle[0]],
        "ult_idle": [u_idle_0, u_idle_1, u_idle_2, u_idle_1, u_idle_0, u_idle_1],
        "ult_walk": [u_run_a, u_run_p, u_run_d, u_run_b, u_run_a2, u_run_p2, u_run_d2, u_run_b2],
        "ult_jump": [u_jump_0, u_jump_1, u_jump_1, u_dash_0],
        "ult_fall": [u_fall_0, u_fall_1, u_fall_0, u_fall_1],
        "ult_land": [u_cr_0, u_cr_1, u_idle_1, u_idle_0],
        "ult_crouch": [u_cr_0, u_cr_1, u_cr_0, u_cr_1],
        "ult_wall": [u_wl_0, u_wl_1, u_wl_0, u_wl_1],
        "ult_dash": [u_dash_0, u_dash_1, u_dash_1, u_dash_0, u_run_d],
        "ult_air_dash": [u_dash_0, u_dash_1, u_dash_1, u_dash_0, u_fall_0],
        "ult_melee": [u_slash_1, u_slash_1, u_slash_0, u_slash_0, u_dash_0, u_idle_0],
        "ult_air_melee": [u_slash_1, u_slash_1, u_slash_0, u_dash_0, u_fall_0, u_fall_1],
    }

    lines = [
        "# Generated by tools/kaisa_cast.py from tools/kaisa_src/ (Google Flow Nano Banana 3 · 2K RGBA).",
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

    gd_path = OUT_CAST / "kaisa_atlas.gd"
    gd_path.write_text("\n".join(lines), encoding="utf-8")
    print(f"Atlas script saved: {gd_path} ({len(clips_spec)} clips)")

    # Print height diagnostic for core clips
    for key in ("idle", "walk", "shoot", "melee", "jump", "fall", "crouch", "dash", "death", "ult_idle", "ult_walk", "ult_melee"):
        hs = [placed[r][3] for r in clips_spec[key]]
        pys = [placed[r][5] for r in clips_spec[key]]
        uniq = len(set(clips_spec[key]))
        print(f"  {key:10s}: {len(hs)} slots ({uniq} unique) | h={min(hs)}..{max(hs)} | pivot_y={min(pys)}..{max(pys)}")


if __name__ == "__main__":
    build()
