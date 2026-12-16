#!/usr/bin/env python3
"""Import and proportionally calibrate the remade HD pixel-art sprites for Storm Dragon.

Reads the generated magenta-keyed sprite sheets, removes magenta & purple fringe,
peels the outer sheet outline (so tools/cast_px.py redraws one uniform 1 px ink
outline), computes foot-centered horizontal anchors so clips never jitter, scales
every clip to one unified proportional body size (~116 px standing height, sitting
naturally between Mizu at 111 px and Cavaleiro Negro at 123 px), saves clean PNGs
into tools/cast_src/storm/, and updates tools/cast_src/manifest.json.
"""

from collections import deque
import json
from pathlib import Path

import numpy as np
from PIL import Image

from cast_px import CUSTOM_SRC, oklab

ROOT = Path(__file__).resolve().parents[1]
BRAIN = Path("/home/lho/.gemini/antigravity-cli/brain/794d4af2-2cb3-404d-bcdd-5e7bf2a31014")
OUT = CUSTOM_SRC / "storm"

TARGET_IDLE_H = 116.0
# Native art pixel stride on the 1344x756 generated sheets; store trimmed crops at
# 1:1 crop resolution (or clean downsampled 2x-ish) and let cast_px.py resample with
# exact area coverage and palette quantization.
OUTLINE_L = 0.24


def key_magenta(rgb: np.ndarray) -> np.ndarray:
	"""Key out #FF00FF magenta background connected to the border + strip purple fringe."""
	h, w = rgb.shape[:2]
	r = rgb[..., 0].astype(int)
	g = rgb[..., 1].astype(int)
	b = rgb[..., 2].astype(int)
	cand = ((r - g) > 42) & ((b - g) > 42) & (r > 120) & (b > 120)
	# Flood-fill from outer border so only true background is keyed.
	bg = np.zeros((h, w), dtype=bool)
	q = deque()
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
	# Also key enclosed interior magenta holes (e.g., between legs / bowstring / arms).
	strong_mag = ((r - g) > 75) & ((b - g) > 75) & (r > 165) & (b > 165) & (g < 120)
	bg |= strong_mag
	# Grow into soft JPEG-compressed purple fringe touching bg.
	tint = ~bg & ((r - g) > 22) & ((b - g) > 22) & (r > 70) & (b > 70)
	for _ in range(4):
		p = np.pad(bg, 1)
		touch = p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:]
		bg |= tint & touch
		tint &= ~bg
	# Clean remaining isolated fringe pixels next to solid art by taking neighbour color.
	out_rgb = rgb.copy()
	for cy, cx in np.argwhere(tint):
		y0, y1 = max(0, cy - 1), min(h, cy + 2)
		x0, x1 = max(0, cx - 1), min(w, cx + 2)
		patch = out_rgb[y0:y1, x0:x1]
		mask = (~bg[y0:y1, x0:x1]) & (~tint[y0:y1, x0:x1])
		if mask.any():
			out_rgb[cy, cx] = np.median(patch[mask], axis=0)
		else:
			bg[cy, cx] = True
	alpha = np.where(bg, 0, 255).astype(np.uint8)
	return np.dstack([out_rgb, alpha])


def clean_sprite(rgba: np.ndarray, keep_sparks: bool = True) -> np.ndarray:
	"""Drop tiny JPEG dust specks and peel 1-2 px of dark outer outline so cast_px draws 1 px clean ink."""
	out = rgba.copy()
	solid = out[..., 3] > 0
	h, w = solid.shape
	# Remove tiny isolated specks (< 16 px) that aren't part of the main body or nearby sparks.
	seen = np.zeros_like(solid)
	comps = []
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
		comps.append(pts)
	if comps:
		comps.sort(key=len, reverse=True)
		min_area = 18 if keep_sparks else max(250, len(comps[0]) // 20)
		for comp in comps[1:]:
			if len(comp) < min_area:
				for cy, cx in comp:
					out[cy, cx, 3] = 0
	# Peel 2 passes of very dark outer edge pixels (the sheet's upscaled outline).
	for _ in range(2):
		solid = out[..., 3] > 0
		if not solid.any():
			break
		p = np.pad(solid, 1)
		inner = p[:-2, 1:-1] & p[2:, 1:-1] & p[1:-1, :-2] & p[1:-1, 2:]
		edge = solid & ~inner
		light = np.ones(solid.shape)
		light[edge] = oklab(out[edge][:, :3].astype(np.float64))[:, 0]
		out[edge & (light < OUTLINE_L), 3] = 0
	ys, xs = np.nonzero(out[..., 3] > 0)
	return out[ys.min():ys.max() + 1, xs.min():xs.max() + 1]


def extract_rows(path: Path, expected_counts: list[int], merge_gap: int = 8, keep_sparks: bool = True) -> list[list[np.ndarray]]:
	"""Extract rows of sprites from a magenta-keyed sheet."""
	rgb = np.asarray(Image.open(path).convert("RGB"))
	rgba = key_magenta(rgb)
	fg = rgba[..., 3] > 0
	row_used = fg.sum(axis=1) > 8
	row_bands = []
	y = 0
	while y < len(row_used):
		if row_used[y]:
			y0 = y
			while y < len(row_used) and row_used[y]:
				y += 1
			if y - y0 > 30:
				row_bands.append((y0, y))
		y += 1
	assert len(row_bands) == len(expected_counts), f"{path.name}: expected {len(expected_counts)} rows, got {len(row_bands)} ({row_bands})"
	rows_out = []
	for (y0, y1), count in zip(row_bands, expected_counts):
		band = rgba[y0:y1]
		col_used = (band[..., 3] > 0).sum(axis=0) > 2
		runs = []
		x = 0
		while x < len(col_used):
			if col_used[x]:
				x0 = x
				while x < len(col_used) and col_used[x]:
					x += 1
				runs.append([x0, x])
			x += 1
		# Merge tiny detached fragments (e.g., arrow tip or fist spark < 36 px wide) into their neighbour.
		merged = []
		for r in runs:
			if merged and (r[0] - merged[-1][1] <= merge_gap) and ((r[1] - r[0]) < 36 or (merged[-1][1] - merged[-1][0]) < 36):
				merged[-1][1] = r[1]
			else:
				merged.append(r)
		# Drop tiny noise runs if we have more than expected.
		while len(merged) > count:
			gaps = [merged[i + 1][0] - merged[i][1] for i in range(len(merged) - 1)]
			i = int(np.argmin(gaps))
			merged[i:i + 2] = [[merged[i][0], merged[i + 1][1]]]
		assert len(merged) == count, f"{path.name} row {y0}..{y1}: expected {count} sprites, got {len(merged)}"
		sprites = []
		for x0, x1 in merged:
			crop = band[:, x0:x1]
			ys = np.nonzero((crop[..., 3] > 0).any(1))[0]
			xs = np.nonzero((crop[..., 3] > 0).any(0))[0]
			crop = crop[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
			sprites.append(clean_sprite(crop, keep_sparks=keep_sparks))
		rows_out.append(sprites)
	return rows_out


def foot_anchor_x(rgba: np.ndarray, grounded: bool = True) -> int:
	"""Center anchor on the feet/stance midpoint for grounded poses, or body center for air."""
	h, w = rgba.shape[:2]
	solid = rgba[..., 3] > 0
	if grounded:
		# Bottom 12% holds the sandals; take midpoint of leftmost & rightmost foot pixels.
		band = solid[max(0, h - max(6, int(h * 0.12))):]
		xs = np.nonzero(band.any(0))[0]
		if len(xs):
			return int(round(0.5 * (xs.min() + xs.max())))
	# Body core x: ignore extreme thin cyan bow/spark pixels by weighting darker/clothing pixels.
	xs_all = np.nonzero(solid)[1]
	return int(round(xs_all.mean()))


def body_height_no_bow(rgba: np.ndarray) -> int:
	"""Estimate character height from soles to crown of head (white hair), ignoring overhead bow."""
	solid = rgba[..., 3] > 0
	r, g, b = rgba[..., 0].astype(int), rgba[..., 1].astype(int), rgba[..., 2].astype(int)
	# Silver-white hair & head pixels: bright and neutral/cool (r > 170, g > 180, b > 195).
	hair = solid & (r > 170) & (g > 185) & (b > 200)
	ys_all = np.nonzero(solid.any(1))[0]
	y_bot = int(ys_all.max())
	if hair.any():
		ys_hair = np.nonzero(hair.any(1))[0]
		# Ignore tiny 1-2px cyan arrow sparkle cores above the head by requiring >= 8 hair px in row.
		hair_rows = np.nonzero(hair.sum(1) >= 8)[0]
		if len(hair_rows):
			return y_bot - int(hair_rows.min()) + 1
	return y_bot - int(ys_all.min()) + 1


def save_clip(clip_name: str, frames: list[np.ndarray], scale: float, grounded: bool = True,
		ax_override: list[int] | None = None) -> tuple[list[dict], list[dict]]:
	right, left = [], []
	for i, sp in enumerate(frames):
		fname = f"{clip_name}_{i:02d}.png"
		Image.fromarray(sp).save(OUT / fname, optimize=True)
		ax = ax_override[i] if ax_override is not None else foot_anchor_x(sp, grounded=grounded)
		ay = sp.shape[0]
		entry = {"file": fname, "ax": int(ax), "ay": int(ay), "scale": round(scale, 5)}
		right.append(entry)
		left.append({**entry, "flip_x": True})
	return right, left


def main() -> None:
	manifest_path = CUSTOM_SRC / "manifest.json"
	manifest = json.loads(manifest_path.read_text())
	storm = manifest.get("storm", {})

	# 1. Extract all remade sheets.
	idle_frames, run_frames = extract_rows(BRAIN / "storm_idle_walk_1797461962427.jpg", [4, 8])
	crouch_walk_frames, jump_fall_frames = extract_rows(BRAIN / "storm_crouch_jump_1797461873196.jpg", [6, 6])
	melee_frames, air_melee_frames, ult_frames = extract_rows(BRAIN / "storm_melee_ult_1797461774603.jpg", [5, 4, 5])
	(death_frames,) = extract_rows(BRAIN / "storm_death_1797461784312.jpg", [5])
	bow_side, bow_high, bow_up = extract_rows(BRAIN / "storm_bow_side_up_1797461836451.jpg", [4, 4, 4], merge_gap=32)
	_, bow_down = extract_rows(BRAIN / "storm_bow_down_1797461883643.jpg", [4, 4], merge_gap=32)
	(bow_low,) = extract_rows(BRAIN / "storm_bow_down_right_4frames_v2_1797462219214.png", [4], merge_gap=32)

	# 2. Compute exact unified proportional scales (locked to TARGET_IDLE_H = 116 px).
	s_idle = TARGET_IDLE_H / np.mean([f.shape[0] for f in idle_frames])
	s_run = (TARGET_IDLE_H * 0.965) / np.mean([f.shape[0] for f in run_frames])
	s_crouch = (TARGET_IDLE_H * 0.81) / np.mean([f.shape[0] for f in crouch_walk_frames])
	s_melee = (TARGET_IDLE_H * 0.97) / np.mean([melee_frames[0].shape[0], melee_frames[4].shape[0]])
	s_death = (TARGET_IDLE_H * 0.98) / death_frames[0].shape[0]

	# Bow elevations: all 3 rows of bow_side_up share one drawing scale; lock feet-to-crown to idle!
	idle_crown = np.mean([body_height_no_bow(f) for f in idle_frames]) * s_idle
	s_bow_side_up = (idle_crown * 0.99) / np.mean([body_height_no_bow(f) for f in (bow_high + bow_up)])
	s_bow_side = s_bow_side_up
	s_bow_high = s_bow_side_up
	s_bow_up = s_bow_side_up
	s_bow_low = (idle_crown * 0.99) / np.mean([body_height_no_bow(f) for f in bow_low])
	s_bow_down = (idle_crown * 0.99) / np.mean([body_height_no_bow(f) for f in bow_down])

	print("Computed proportional scales:")
	for k, v in [("idle", s_idle), ("run", s_run), ("crouch", s_crouch), ("melee/ult", s_melee),
			("death", s_death), ("bow_side", s_bow_side), ("bow_high", s_bow_high),
			("bow_up", s_bow_up), ("bow_low", s_bow_low), ("bow_down", s_bow_down)]:
		print(f"  {k:10s}: {v:.5f}")

	# Remove stale generated PNGs (keep wall_00..01 and dash*_00..03!)
	for old in OUT.glob("*.png"):
		if not old.name.startswith(("wall_", "dash")):
			old.unlink()

	# 3. Save all clips and register in manifest.
	def reg(name: str, frames: list[np.ndarray], scale: float, grounded: bool = True) -> None:
		r, l = save_clip(name, frames, scale, grounded=grounded)
		storm[name] = r
		storm[name + "_left"] = l

	reg("idle", idle_frames, s_idle, grounded=True)
	reg("walk", run_frames, s_run, grounded=True)
	# Share the exact same crisp 8-frame run cycle for "running" (zero transition pop).
	storm["running"] = list(storm["walk"])
	storm["running_left"] = list(storm["walk_left"])

	# Crouch (3 frames: squat entry -> low stance -> subtle breathe) + crouch_walk (6 frames).
	reg("crouch_walk", crouch_walk_frames, s_crouch, grounded=True)
	crouch_entry = jump_fall_frames[0]  # low squat launch pose matches crouch entry naturally
	crouch_r, crouch_l = save_clip("crouch", [crouch_entry, crouch_walk_frames[0], crouch_walk_frames[5]], s_crouch, grounded=True)
	storm["crouch"] = crouch_r
	storm["crouch_left"] = crouch_l

	# Jump (3 frames) & Fall (3 frames) using same scale as crouch_jump sheet.
	reg("jump", jump_fall_frames[:3], s_crouch, grounded=True)
	reg("fall", jump_fall_frames[3:], s_crouch, grounded=True)

	# Martial arts melee (ground punch/kick) & air_melee (flying kick / voadora) & ult (thunder slam).
	reg("melee", melee_frames, s_melee, grounded=True)
	reg("air_melee", air_melee_frames, s_melee, grounded=False)
	reg("ult", ult_frames, s_melee, grounded=True)
	reg("death", death_frames, s_death, grounded=True)

	# All 5 bow elevations: aim (raise -> half -> full -> full hold) & shoot (release recoil -> hold -> return).
	for suffix, seq, sc in [
		("", bow_side, s_bow_side),
		("_high", bow_high, s_bow_high),
		("_up", bow_up, s_bow_up),
		("_low", bow_low, s_bow_low),
		("_down", bow_down, s_bow_down),
	]:
		# Save the 4 unique frames once under bow<suffix>_00..03, then reference them cleanly!
		r_all, l_all = save_clip("bow" + suffix, seq, sc, grounded=True)
		storm["aim" + suffix] = [r_all[0], r_all[1], r_all[2], r_all[2]]
		storm["aim" + suffix + "_left"] = [l_all[0], l_all[1], l_all[2], l_all[2]]
		# Release recoil (empty bow, never flashing a phantom arrow) -> settle back to ready idle.
		storm["shoot" + suffix] = [r_all[3], r_all[3], r_all[3], storm["idle"][0]]
		storm["shoot" + suffix + "_left"] = [l_all[3], l_all[3], l_all[3], storm["idle_left"][0]]

	# 4. Proportionally upscale preserved `wall` and `dash*` clips to match Storm's new 116 px body!
	for wclip in ("wall", "wall_left"):
		for e in storm.get(wclip, []):
			e["scale"] = 0.53

	# Deterministic proportional scales for Storm's directional dodge clips (matching 118-120 px standing height).
	dash_scales = {
		"dash": 0.62, "dash_left": 0.62,
		"dash_up": 0.55, "dash_up_left": 0.55,
		"dash_diag_up": 0.60, "dash_diag_up_left": 0.60,
		"dash_diag_down": 0.58, "dash_diag_down_left": 0.58,
		"dash_down": 0.51, "dash_down_left": 0.51,
	}
	for dclip, dscale in dash_scales.items():
		for e in storm.get(dclip, []):
			e["scale"] = dscale

	manifest["storm"] = storm
	manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n")
	print(f"Updated manifest with {len(storm)} storm clips.")


if __name__ == "__main__":
	main()
