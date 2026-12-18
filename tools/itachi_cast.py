#!/usr/bin/env python3
"""Bake Itachi (Shinobi das Sombras / Susanoo Carmesim) from Google Flow
Nano Banana 3 2K RGBA multi-frame sheets into isolated Modo Dev assets:
- `game/dev/cast/knight_itachi.png`
- `game/dev/cast/itachi_atlas.gd`
- `game/dev/ui/itachi.png`

Pipeline (/tla-criar-personagem · multi-frame edition):
- 7 native RGBA 2K sheets (54 hand-drawn frames) + locked anchor + 2K portrait.
- Valley-projection cell splitting (`split_grid_valley`) preserves detached crow
  feathers, crimson kunai chakra arcs, and Susanoo flames with zero cell bleed.
- Uniform per-sheet/row body scaling calibrated to Mizu's standing head-to-sole
  height (222 px @ density 4.0) keeps proportions locked across all 33 clips.
- Melee impact frame placed at index 0 of `melee`, `air_melee`, `ult_melee`,
  and `ult_air_melee` to match `combat.gd` hitboxes on frame 0.
- Exact sole-aligned pivot (`sole_pivot`) prevents floating or sinking into tiles.
"""

from __future__ import annotations

from pathlib import Path
import numpy as np
from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "tools" / "itachi_src"
OUT_CAST = ROOT / "game" / "dev" / "cast"
OUT_UI = ROOT / "game" / "dev" / "ui"

# At density = 4.0, Mizu's standing head-to-sole height is 222 px (111 px @ 2x).
DENSITY = 4.0
STAND_H = 222.0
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


def split_grid_valley(
    path: Path, rows: int, cols: int, thr: int = 16, col_search: int = 200
) -> list[list[Image.Image]]:
    """Split a clean RGBA sprite sheet by minimum-alpha valley projections,
    preserving detached crow feathers, chakra arcs, and Susanoo flames."""
    im = Image.open(path).convert("RGBA")
    arr = np.array(im)
    a = arr[:, :, 3] > thr
    H, W = a.shape

    row_proj = a.sum(axis=1)
    y_splits = [0]
    for r in range(1, rows):
        ctr = int(H * r / rows)
        lo, hi = max(0, ctr - int(H * 0.12)), min(H, ctr + int(H * 0.12))
        y_splits.append(lo + int(np.argmin(row_proj[lo:hi])))
    y_splits.append(H)

    grid: list[list[Image.Image]] = []
    for r in range(rows):
        y0, y1 = y_splits[r], y_splits[r + 1]
        col_proj = a[y0:y1, :].sum(axis=0)
        x_splits = [0]
        for c in range(1, cols):
            ctr = int(W * c / cols)
            lo, hi = max(0, ctr - col_search), min(W, ctr + col_search)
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


def crimson_chakra_fx(im: Image.Image, intensity: float = 0.75) -> Image.Image:
    """Subtle blazing crimson Sharingan/Susanoo rim pulse for charged shots and Ultimate frames."""
    im = im.convert("RGBA")
    margin = 8
    canvas = Image.new("RGBA", (im.width + margin * 2, im.height + margin * 2), (0, 0, 0, 0))
    canvas.paste(im, (margin, margin))
    arr = np.array(canvas, dtype=np.float32)
    alpha = arr[:, :, 3] / 255.0

    mask_img = Image.fromarray((alpha * 255).astype(np.uint8), "L")
    glow = np.array(mask_img.filter(ImageFilter.GaussianBlur(radius=4.8 * intensity)), dtype=np.float32) / 255.0
    aura_a = np.clip((glow - alpha * 0.88) * 1.32 * intensity, 0.0, 0.70)

    rgb = arr[:, :, :3].copy()
    rgb[:, :, 0] = np.clip(rgb[:, :, 0] * (1.0 + 0.08 * intensity) + 7.0 * intensity, 0, 255)
    rgb[:, :, 1] = np.clip(rgb[:, :, 1] * (1.0 + 0.02 * intensity), 0, 255)

    aura_rgb = np.zeros_like(rgb)
    aura_rgb[:, :, 0] = 245.0
    aura_rgb[:, :, 1] = 44.0
    aura_rgb[:, :, 2] = 58.0

    out_a = alpha + aura_a * (1.0 - alpha)
    safe_a = np.where(out_a > 1e-4, out_a, 1.0)
    out_rgb = (rgb * alpha[:, :, None] + aura_rgb * (aura_a * (1.0 - alpha))[:, :, None]) / safe_a[:, :, None]

    out = np.zeros_like(arr, dtype=np.uint8)
    out[:, :, :3] = np.clip(out_rgb, 0, 255).astype(np.uint8)
    out[:, :, 3] = np.clip(out_a * 255.0, 0, 255).astype(np.uint8)
    return crop_alpha(Image.fromarray(out, "RGBA"), pad=2)


def sole_pivot(
    im: Image.Image, x_mode: str = "feet", x_bias: float = 0.5, y_offset: int = 0
) -> tuple[int, int]:
    """Compute (sole_pivot_x, sole_pivot_y) anchored cleanly under the shinobi sandals."""
    arr = np.array(im.convert("RGBA"))
    a = arr[:, :, 3]
    # Use high-opacity pixels (> 130) so faint feathers or flame glow below soles do not sink pivot_y
    ys, xs = np.where(a > 130)
    if len(xs) == 0:
        ys, xs = np.where(a > 40)
    if len(xs) == 0:
        return im.width // 2, im.height - 1

    # Ignore tiny isolated specks (e.g. a lone drifting feather below the boots) when finding sole y_max:
    # take the lowest row that still has at least 6 opaque pixels (or fallback to ys.max()).
    row_counts = np.bincount(ys, minlength=im.height)
    solid_rows = np.where(row_counts >= 6)[0]
    y_max = int(solid_rows[-1]) if len(solid_rows) > 0 else int(ys.max())

    if x_mode == "center":
        px = int(round(float(np.percentile(xs, 50)) * 0.72 + (im.width * x_bias) * 0.28))
    elif x_mode == "wall":
        px = int(round(im.width * x_bias))
    else:
        # Anchor pivot_x to the upper-torso/head median X (10%..62% height) so walking/dashing
        # frames never teleport horizontally when alternating feet touch the floor.
        lo, hi = int(im.height * 0.10), int(im.height * 0.62)
        torso = (ys >= lo) & (ys <= hi)
        if np.any(torso):
            px = int(round(float(np.median(xs[torso]))))
        else:
            px = int(round(float(np.median(xs))))

    py = max(1, min(im.height - 1, y_max + y_offset))
    return px, py


def head_to_sole_height(im: Image.Image) -> int:
    """Measure standing body height from crown of head to solid sole,
    ignoring weapons or chakra arcs raised laterally above head height."""
    arr = np.array(im.convert("RGBA"))
    a = arr[:, :, 3] > 130
    ys, xs = np.where(a)
    if len(xs) == 0:
        return im.height
    row_counts = np.bincount(ys, minlength=im.height)
    solid_rows = np.where(row_counts >= 6)[0]
    sole_y = int(solid_rows[-1]) if len(solid_rows) > 0 else int(ys.max())
    torso = (ys >= im.height * 0.40) & (ys <= im.height * 0.80)
    tx = int(np.median(xs[torso])) if np.any(torso) else int(np.median(xs))
    half_w = max(8, int(round(im.width * 0.08)))
    band = a[:, max(0, tx - half_w) : min(im.width, tx + half_w + 1)]
    head_ys = np.where(band.any(axis=1))[0]
    head_y = int(head_ys[0]) if len(head_ys) > 0 else int(ys.min())
    return max(1, sole_y - head_y)


def build() -> None:
    # 1. Selection portrait (640x640 RGB matching game/dev/ui/kaisa.png)
    OUT_UI.mkdir(parents=True, exist_ok=True)
    portrait_src = next(
        (SRC / name for name in ("retrato.jpg", "retrato.png", "retrato.jpeg") if (SRC / name).exists()),
        None,
    )
    if portrait_src is None:
        raise FileNotFoundError(f"Portrait not found in {SRC}")
    port = Image.open(portrait_src).convert("RGB").resize((640, 640), Image.Resampling.LANCZOS)
    port.save(OUT_UI / "itachi.png", optimize=True)
    print(f"Portrait saved: {OUT_UI / 'itachi.png'} ({port.size})")

    # 2. Extract all 54 source frames across 7 native RGBA 2K sheets
    s1 = split_grid_valley(SRC / "sheet1_idle.png", 2, 3)               # 6 idle frames
    s2 = split_grid_valley(SRC / "sheet2_run.png", 2, 4)                # 8 run frames
    s3 = split_grid_valley(SRC / "sheet3_combat.png", 2, 4)             # 4 shoot + 4 melee
    s4 = split_grid_valley(SRC / "sheet4_air_dash.png", 2, 4)           # 2 jump, 2 fall, 1 land, 3 dash
    s5 = split_grid_valley(SRC / "sheet5_crouch_wall_death.png", 2, 4)  # 2 crouch, 2 wall, 4 death
    s6 = split_grid_valley(SRC / "sheet6_aim_ult.png", 2, 4)            # 4 dir aim + 4 ult Susanoo
    s7 = split_grid_valley(SRC / "sheet7_ult_bonus.png", 2, 4)          # 8 ult Susanoo bonus frames

    # Sheet 3 row 0 boundary cleanup: the crimson chakra tip of fire_recoil (col 2)
    # slightly enters the upper-left empty margin of follow_through (col 3) at y=160..300.
    # Re-crop col 2 with its full chakra tip intact and clear that detached tip from col 3.
    s3_im = Image.open(SRC / "sheet3_combat.png").convert("RGBA")
    s3_arr = np.array(s3_im)
    y_mid_s3 = int(s3_im.height * 0.48)
    s3_a0 = s3_arr[:y_mid_s3, :, 3] > 16
    s3_x1 = 680 - 200 + int(np.argmin(s3_a0.sum(axis=0)[480:880]))
    s3_x2 = 1360 - 200 + int(np.argmin(s3_a0.sum(axis=0)[1160:1560]))
    s3_x3 = 2040 - 200 + int(np.argmin(s3_a0.sum(axis=0)[1840:2240]))
    # Col 2 (fire_recoil): include full kunai tip up to x=s3_x3+50 in upper band only
    c2_arr = s3_arr[:y_mid_s3, s3_x2 : min(s3_im.width, s3_x3 + 55)].copy()
    # Zero lower-right corner past s3_x3 so col 3's cloak hem never bleeds into col 2
    c2_arr[320:, (s3_x3 - s3_x2) :] = 0
    s3[0][2] = crop_alpha(Image.fromarray(c2_arr, "RGBA"), pad=2)
    # Col 3 (follow_through): clear detached upper-left kunai aura bleed
    c3_arr = s3_arr[:y_mid_s3, s3_x3:].copy()
    c3_arr[:310, :65] = 0
    s3[0][3] = crop_alpha(Image.fromarray(c3_arr, "RGBA"), pad=2)

    # Sheet 3 row 1 boundary cleanup: around x~1393 (col 1 melee_slash vs col 2 melee_follow),
    # col 1's upper crimson arc glow reaches x~1405 (y<1140) while col 2's lower cloak hem tip
    # reaches left to x~1377 (y~1304..1322). Split cleanly with a stepped seam at y_band=400.
    s3_row_proj = (s3_arr[:, :, 3] > 16).sum(axis=1)
    y_ctr_s3 = s3_im.height // 2
    y_lo_s3, y_hi_s3 = max(0, y_ctr_s3 - int(s3_im.height * 0.12)), min(s3_im.height, y_ctr_s3 + int(s3_im.height * 0.12))
    y_split_s3 = y_lo_s3 + int(np.argmin(s3_row_proj[y_lo_s3:y_hi_s3]))
    s3_a1 = s3_arr[y_split_s3:, :, 3] > 16
    s3_r1_proj = s3_a1.sum(axis=0)
    r1_x1 = 680 - 200 + int(np.argmin(s3_r1_proj[480:880]))
    r1_x2 = 1360 - 200 + int(np.argmin(s3_r1_proj[1160:1560]))
    r1_x3 = 2040 - 200 + int(np.argmin(s3_r1_proj[1840:2240]))
    y_band_r1 = 400
    # Col 1 (melee_slash -> melee[0]): preserve full upper crimson arc up to r1_x2+15, clear lower cloak tip past r1_x2-35
    r1_c1_end = min(s3_im.width, r1_x2 + 15)
    r1_c1 = s3_arr[y_split_s3:, r1_x1:r1_c1_end].copy()
    r1_c1[y_band_r1:, max(0, (r1_x2 - 35) - r1_x1) :] = 0
    s3[1][1] = crop_alpha(Image.fromarray(r1_c1, "RGBA"), pad=2)
    # Col 2 (melee_follow -> melee[2]): preserve full lower cloak hem tip from r1_x2-35, clear upper arc bleed up to r1_x2+15
    r1_c2_start = max(0, r1_x2 - 35)
    r1_c2 = s3_arr[y_split_s3:, r1_c2_start : min(s3_im.width, r1_x3 + 10)].copy()
    r1_c2[:y_band_r1, : max(0, (r1_x2 + 15) - r1_c2_start)] = 0
    s3[1][2] = crop_alpha(Image.fromarray(r1_c2, "RGBA"), pad=2)

    # 3. Uniform per-sheet / per-row scale factors calibrated to Mizu's 222 px standing height @ 4x
    idle_raw = s1[0] + s1[1]
    # Combat stance has knees slightly bent (~98% of upright standing height = ~218 px)
    k_s1 = (STAND_H - 4.0) / float(np.median([im.height for im in idle_raw]))

    run_raw = s2[0] + s2[1]
    # Forward-leaning ninja sprint contact frames (0, 3, 4, 7) ~216 px
    k_s2 = (STAND_H - 6.0) / float(np.median([run_raw[i].height for i in (0, 3, 4, 7)]))

    # Sheet 3: row 0 shoot (4 standing combat frames), row 1 melee (coiled combat stance)
    k_s3_shoot = STAND_H / float(np.median([im.height for im in s3[0]]))
    k_s3_melee = (STAND_H - 4.0) / float(np.median([s3[1][0].height, s3[1][1].height, s3[1][3].height]))

    # Sheet 4: dash_brake (s4[1][3]) is upright standing reference
    k_s4 = STAND_H / float(s4[1][3].height)

    # Sheet 5: death_1 (s5[1][0]) is upright standing reference
    k_s5 = STAND_H / float(s5[1][0].height)

    # Sheet 6 row 0: calibrate by aim_high's actual head-to-sole body height (excluding raised kunai above head)
    k_s6_aim = STAND_H / float(head_to_sole_height(s6[0][0]))

    # Sheet 6 row 1 (Susanoo Ultimate): ult_activate raises sword ~24% above head -> total ~276 px for 222 px head-to-sole body
    k_s6_ult = (STAND_H + 54.0) / float(s6[1][0].height)

    # Sheet 7 (Susanoo bonus): calibrate upright Susanoo frames to match exact head-to-sole height of Mizu/base Itachi
    k_s7_ult = (STAND_H + 8.0) / float(np.median([s7[0][0].height, s7[1][1].height]))

    print(
        f"Uniform scales: s1={k_s1:.3f} s2={k_s2:.3f} s3_sh={k_s3_shoot:.3f} s3_me={k_s3_melee:.3f} "
        f"s4={k_s4:.3f} s5={k_s5:.3f} s6_aim={k_s6_aim:.3f} s6_ult={k_s6_ult:.3f} s7_ult={k_s7_ult:.3f}"
    )

    unique: dict[str, tuple[Image.Image, tuple[int, int]]] = {}

    def reg(name: str, im: Image.Image, x_mode: str = "feet", x_bias: float = 0.5, y_off: int = 0) -> str:
        if name not in unique:
            unique[name] = (im, sole_pivot(im, x_mode=x_mode, x_bias=x_bias, y_offset=y_off))
        return name

    # --- IDLE: 6 genuine hand-drawn frames ---
    idle = [reg(f"idle_{i}", scale_uniform(idle_raw[i], k_s1)) for i in range(6)]

    # --- WALK / RUN: 8 genuine alternating shinobi sprint frames ---
    walk = [reg(f"walk_{i}", scale_uniform(run_raw[i], k_s2)) for i in range(8)]

    # --- RANGED KUNAI THROW: 4 genuine frames ---
    sh_aim = reg("shoot_0", scale_uniform(s3[0][0], k_s3_shoot))
    sh_chg = reg("shoot_1", scale_uniform(s3[0][1], k_s3_shoot))
    sh_fire = reg("shoot_2", scale_uniform(s3[0][2], k_s3_shoot))
    sh_rec = reg("shoot_3", scale_uniform(s3[0][3], k_s3_shoot))

    # --- DIRECTIONAL AIM & SHOOT (5 angles) ---
    aim_high_im = scale_uniform(s6[0][0], k_s6_aim)
    aim_up_im = scale_uniform(s6[0][1], k_s6_aim)
    aim_low_im = scale_uniform(s6[0][2], k_s6_aim)
    aim_down_im = scale_uniform(s6[0][3], k_s6_aim)

    aim_high = reg("aim_high", aim_high_im)
    aim_up = reg("aim_up", aim_up_im)
    aim_low = reg("aim_low", aim_low_im)
    aim_down = reg("aim_down", aim_down_im, x_mode="center")

    shoot_high = reg("shoot_high", crimson_chakra_fx(aim_high_im, 0.55))
    shoot_up = reg("shoot_up", crimson_chakra_fx(aim_up_im, 0.55))
    shoot_low = reg("shoot_low", crimson_chakra_fx(aim_low_im, 0.55))
    shoot_down = reg("shoot_down", crimson_chakra_fx(aim_down_im, 0.55), x_mode="center")

    # --- TANTO / WAKIZASHI MELEE: 4 genuine frames (impact leads at index 0!) ---
    me_wind = reg("melee_0", scale_uniform(s3[1][0], k_s3_melee))
    me_slash = reg("melee_1", scale_uniform(s3[1][1], k_s3_melee))
    me_follow = reg("melee_2", scale_uniform(s3[1][2], k_s3_melee))
    me_rec = reg("melee_3", scale_uniform(s3[1][3], k_s3_melee))

    # --- JUMP, FALL, LAND, CROW SHUNSHIN DASH: 8 genuine frames ---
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
    wl_0 = reg("wall_0", scale_uniform(s5[0][2], k_s5), x_mode="wall", x_bias=0.64)
    wl_1 = reg("wall_1", scale_uniform(s5[0][3], k_s5), x_mode="wall", x_bias=0.64)
    dt_0 = reg("death_0", scale_uniform(s5[1][0], k_s5))
    dt_1 = reg("death_1", scale_uniform(s5[1][1], k_s5), x_mode="center")
    dt_2 = reg("death_2", scale_uniform(s5[1][2], k_s5))
    dt_3 = reg("death_3", scale_uniform(s5[1][3], k_s5), x_mode="center")

    # --- ULTIMATE CRIMSON SUSANOO FORM (12 GENUINE HAND-DRAWN SUSANOO FRAMES!) ---
    u_act_im = scale_uniform(s6[1][0], k_s6_ult)
    u_idle_0 = reg("u_idle_0", u_act_im)
    u_idle_1 = reg("u_idle_1", crimson_chakra_fx(u_act_im, 0.65))
    u_idle_2 = reg("u_idle_2", crimson_chakra_fx(u_act_im, 1.00))

    u_run_a_im = scale_uniform(s6[1][1], k_s6_ult)
    u_run_p_im = scale_uniform(s7[0][0], k_s7_ult)
    u_run_d_im = scale_uniform(s7[0][1], k_s7_ult)
    u_run_b_im = scale_uniform(s6[1][2], k_s6_ult)

    u_run_a = reg("u_run_0", u_run_a_im)
    u_run_p = reg("u_run_1", u_run_p_im)
    u_run_d = reg("u_run_2", u_run_d_im)
    u_run_b = reg("u_run_3", u_run_b_im)
    u_run_a2 = reg("u_run_4", crimson_chakra_fx(u_run_a_im, 0.70))
    u_run_p2 = reg("u_run_5", crimson_chakra_fx(u_run_p_im, 0.70))
    u_run_d2 = reg("u_run_6", crimson_chakra_fx(u_run_d_im, 0.80))
    u_run_b2 = reg("u_run_7", crimson_chakra_fx(u_run_b_im, 0.70))

    u_jump_im = scale_uniform(s7[0][2], k_s7_ult)
    u_fall_im = scale_uniform(s7[0][3], k_s7_ult)
    u_cr_im = scale_uniform(s7[1][0], k_s7_ult)
    u_wl_im = scale_uniform(s7[1][1], k_s7_ult)
    u_dash_im = scale_uniform(s7[1][2], k_s7_ult)
    u_slash_im = scale_uniform(s6[1][3], k_s6_ult)
    u_follow_im = scale_uniform(s7[1][3], k_s7_ult)

    u_jump_0 = reg("u_jump_0", u_jump_im, x_mode="center")
    u_jump_1 = reg("u_jump_1", crimson_chakra_fx(u_jump_im, 0.80), x_mode="center")
    u_fall_0 = reg("u_fall_0", u_fall_im, x_mode="center")
    u_fall_1 = reg("u_fall_1", crimson_chakra_fx(u_fall_im, 0.75), x_mode="center")
    u_cr_0 = reg("u_crouch_0", u_cr_im)
    u_cr_1 = reg("u_crouch_1", crimson_chakra_fx(u_cr_im, 0.80))
    u_wl_0 = reg("u_wall_0", u_wl_im, x_mode="wall", x_bias=0.64)
    u_wl_1 = reg("u_wall_1", crimson_chakra_fx(u_wl_im, 0.75), x_mode="wall", x_bias=0.64)
    u_dash_0 = reg("u_dash_0", u_dash_im, x_mode="center")
    u_dash_1 = reg("u_dash_1", crimson_chakra_fx(u_dash_im, 0.90), x_mode="center")
    u_slash_0 = reg("u_slash_0", u_slash_im)
    u_slash_1 = reg("u_slash_1", crimson_chakra_fx(u_slash_im, 0.95))
    u_follow_0 = reg("u_follow_0", u_follow_im)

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
    atlas_path = OUT_CAST / "knight_itachi.png"
    atlas_im.save(atlas_path, optimize=True)
    print(f"Atlas saved: {atlas_path} ({atlas_im.size}, {len(unique)} unique frames)")

    # 5. Complete 33-clip dictionary for Modo Dev (density 4.0)
    # Melee impact leads at frame 0 to match combat.gd active hitbox immediately.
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
        "ult_melee": [u_slash_1, u_slash_1, u_slash_0, u_follow_0, u_follow_0, u_idle_0],
        "ult_air_melee": [u_slash_1, u_slash_1, u_slash_0, u_follow_0, u_fall_0, u_fall_1],
    }

    lines = [
        "# Generated by tools/itachi_cast.py from tools/itachi_src/ (Google Flow Nano Banana 3 · 2K RGBA).",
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

    gd_path = OUT_CAST / "itachi_atlas.gd"
    gd_path.write_text("\n".join(lines), encoding="utf-8")
    print(f"Atlas script saved: {gd_path} ({len(clips_spec)} clips)")

    for key in (
        "idle", "walk", "aim", "shoot", "aim_high", "aim_up", "aim_low", "aim_down",
        "melee", "jump", "fall", "crouch", "dash", "death", "ult_idle", "ult_walk", "ult_melee",
    ):
        hs = [placed[r][3] for r in clips_spec[key]]
        pys = [placed[r][5] for r in clips_spec[key]]
        uniq = len(set(clips_spec[key]))
        h2s0 = head_to_sole_height(unique[clips_spec[key][0]][0])
        print(f"  {key:10s}: {len(hs)} slots ({uniq} unique) | h={min(hs)}..{max(hs)} | pivot_y={min(pys)}..{max(pys)} | head_to_sole[0]={h2s0}")


if __name__ == "__main__":
    build()
