#!/usr/bin/env python3
"""Import and bake Vyra (Caçadora de Jade) into isolated Modo Dev HD 2x pixel art.

Pipeline:
1. Optional `--import-brain DIR` extracts cleaned magenta-keyed source PNGs from
   the approved Nano Banana reference-anchored sheets into `tools/vyra_src/` and
   converts the splash portrait into `game/dev/vyra/splash.png`.
2. Default run (`python3 -I tools/vyra_cast.py [--sheet DIR]`) bakes every clip
   through the exact same OKLab material palette quantizer, 1 px `#0d0a12` ink
   outline, and lower-half rim mask as Mizu/Storm (`tools/cast_px.py`), writing
   `game/dev/vyra/cast.png` and `game/dev/vyra/atlas.gd`.
"""

from __future__ import annotations

import argparse
from collections import deque
import json
from pathlib import Path

import numpy as np
from PIL import Image

from cast_px import (
	DENSITY,
	Palette,
	SHEET_WIDTH,
	bake_custom_frame,
	contact,
	hex_rgb,
	oklab,
	pack,
)

ROOT = Path(__file__).resolve().parents[1]
SRC_DIR = ROOT / "tools" / "vyra_src"
OUT_DIR = ROOT / "game" / "dev" / "vyra"

TARGET_IDLE_H = 111.0
OUTLINE_L = 0.25

VYRA_STYLE = {
	"line": 0.04,
	"ink": "0d0a12",
	"materials": [
		("cloak", 1.08, False, [
			("1e463a", ["1c3d35", "224b40", "254941"]),
			("2f6e4e", ["2d684a", "376e50", "3b7654"]),
			("48965d", ["468c58", "518c56", "559e64"]),
			("6ec077", ["639e76", "70ba78"]),
		]),
		("tunic", 0.95, False, [
			("1f2928", ["202f32", "272223", "242c2a"]),
			("333d33", ["383a2f", "364236"]),
			("4a5442", ["484e3b", "525b48", "69654c"]),
		]),
		("leather", 1.05, False, [
			("431e1c", ["451612", "4a2126", "3a1816"]),
			("6e3528", ["5c2928", "703930", "6b3326"]),
			("985536", ["8a4b33", "9c5838", "aa653f"]),
		]),
		("hair", 1.32, False, [
			("7c221d", ["831f21", "7a221c"]),
			("b84426", ["b24024", "c24a28"]),
			("de7236", ["d66c32", "e07a3c"]),
		]),
		("gold", 1.25, False, [
			("a26424", ["9c6024", "ad6b2c"]),
			("d6923c", ["d28f50", "d8943c"]),
			("f3c260", ["efb97a", "f5c458"]),
			("fff0a8", ["fceea2", "fff2b4"]),
		]),
		("skin", 1.50, False, [
			("a05e44", ["9e5c44", "ae6a4e"]),
			("d28e68", ["ce8b66", "d8946e"]),
			("f2be94", ["efb890", "f4c29a"]),
		]),
		("jade", 1.45, True, [
			("28a67c", ["2ea07c", "42b48c"]),
			("5ee6ae", ["6fbbb4", "5ce4ac", "72eab8"]),
			("a8f8d4", ["a0edc9", "aefad6"]),
			("ecfff7", ["dff7eb", "eefef8"]),
		]),
		("feather", 1.15, False, [
			("a4b0b8", ["9ea8b0", "aeb8c0"]),
			("dce4e8", ["d4dce2", "e2eaee"]),
			("f6fafc", ["f0f6fa"]),
		]),
	],
}


def key_magenta(rgb: np.ndarray) -> np.ndarray:
	"""Key out #FF00FF magenta connected to border + interior holes + JPEG purple fringe."""
	h, w = rgb.shape[:2]
	r = rgb[..., 0].astype(int)
	g = rgb[..., 1].astype(int)
	b = rgb[..., 2].astype(int)
	cand = ((r - g) > 40) & ((b - g) > 40) & (r > 115) & (b > 115)
	bg = np.zeros((h, w), dtype=bool)
	q: deque[tuple[int, int]] = deque()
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
	# Clear enclosed interior magenta pockets (between legs, bowstring, arms).
	strong_mag = ((r - g) > 68) & ((b - g) > 68) & (r > 155) & (b > 155) & (g < 125)
	bg |= strong_mag
	# Strip JPEG-compressed purple halo touching background without eating dark mahogany bow wood.
	tint = ~bg & ((r - g) > 32) & ((b - g) > 32) & (r > 85) & (b > 85)
	for _ in range(2):
		p = np.pad(bg, 1)
		touch = p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:]
		bg |= tint & touch
		tint &= ~bg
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


def clean_sprite(rgba: np.ndarray, keep_sparks: bool = True, peel: int = 2) -> np.ndarray:
	"""Drop tiny JPEG dust specks and peel upscaled outer ink so cast_px draws 1 px uniform ink."""
	out = rgba.copy()
	solid = out[..., 3] > 0
	h, w = solid.shape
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
		min_area = 16 if keep_sparks else max(220, len(comps[0]) // 25)
		for comp in comps[1:]:
			if len(comp) < min_area:
				for cy, cx in comp:
					out[cy, cx, 3] = 0
	# Peel dark outer sheet outline so cast_px redraws one clean 1 px ink border.
	for _ in range(peel):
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


def extract_rows(path: Path, expected_counts: list[int], merge_gap: int = 12,
		keep_sparks: bool = True, peel: int = 2) -> list[list[np.ndarray]]:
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
	assert len(row_bands) == len(expected_counts), (
		f"{path.name}: expected {len(expected_counts)} rows, got {len(row_bands)} ({row_bands})"
	)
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
		merged = []
		for r in runs:
			if merged and (r[0] - merged[-1][1] <= merge_gap) and (
				(r[1] - r[0]) < 44 or (merged[-1][1] - merged[-1][0]) < 44
			):
				merged[-1][1] = r[1]
			else:
				merged.append(r)
		while len(merged) > count:
			gaps = [merged[i + 1][0] - merged[i][1] for i in range(len(merged) - 1)]
			i = int(np.argmin(gaps))
			merged[i:i + 2] = [[merged[i][0], merged[i + 1][1]]]
		assert len(merged) == count, (
			f"{path.name} row {y0}..{y1}: expected {count} sprites, got {len(merged)}"
		)
		sprites = []
		for x0, x1 in merged:
			crop = band[:, x0:x1]
			ys = np.nonzero((crop[..., 3] > 0).any(1))[0]
			xs = np.nonzero((crop[..., 3] > 0).any(0))[0]
			crop = crop[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
			sprites.append(clean_sprite(crop, keep_sparks=keep_sparks, peel=peel))
		rows_out.append(sprites)
	return rows_out


def hood_to_sole_height(rgba: np.ndarray) -> int:
	"""Measure feet-to-emerald-hood-crown height so tall overhead bows/sparks never shrink Vyra."""
	solid = rgba[..., 3] > 0
	r, g, b = rgba[..., 0].astype(int), rgba[..., 1].astype(int), rgba[..., 2].astype(int)
	# Emerald hood pixels: green clearly dominates red & blue, not bright neon jade (b < 110).
	hood = solid & ((g - r) > 16) & ((g - b) > 8) & (g > 55) & (b < 115)
	ys_all = np.nonzero(solid.any(1))[0]
	y_bot = int(ys_all.max())
	if hood.any():
		hood_rows = np.nonzero(hood.sum(1) >= 8)[0]
		if len(hood_rows):
			return y_bot - int(hood_rows.min()) + 1
	return y_bot - int(ys_all.min()) + 1


def foot_anchor_x(rgba: np.ndarray, grounded: bool = True) -> int:
	"""Anchor on stance midpoint (boots) for grounded clips, or torso core for air/melee/wall."""
	h, w = rgba.shape[:2]
	solid = rgba[..., 3] > 0
	if grounded:
		band = solid[max(0, h - max(6, int(h * 0.14))):]
		xs = np.nonzero(band.any(0))[0]
		if len(xs):
			return int(round(0.5 * (xs.min() + xs.max())))
	# Weight non-jade body pixels so forward slash arcs don't pull the anchor forward.
	r, g, b = rgba[..., 0].astype(int), rgba[..., 1].astype(int), rgba[..., 2].astype(int)
	body = solid & ~((g > 175) & (b > 135))
	xs_all = np.nonzero(body if body.any() else solid)[1]
	return int(round(xs_all.mean()))


def import_from_brain(brain: Path) -> None:
	SRC_DIR.mkdir(parents=True, exist_ok=True)
	OUT_DIR.mkdir(parents=True, exist_ok=True)

	# 1. Convert 1:1 splash portrait to crisp 384x384 RGB PNG (matches splash_mizu.png).
	splash_src = brain / "splash_vyra_1797469102418.jpg"
	splash_im = Image.open(splash_src).convert("RGB").resize((384, 384), Image.Resampling.LANCZOS)
	splash_im.save(OUT_DIR / "splash.png", optimize=True)
	print("Saved splash portrait:", OUT_DIR / "splash.png", splash_im.size)

	# 2. Extract every approved row cleanly.
	idle_frames, _ = extract_rows(brain / "vyra_idle_run_sheet_v3_1797469531551.jpg", [4, 7], merge_gap=8)
	(run_frames,) = extract_rows(brain / "vyra_run_6frame_row_final_1797470452979.jpg", [6], merge_gap=8)
	melee_frames, air_melee_frames, ult_frames = extract_rows(
		brain / "vyra_melee_ultimate_spritesheet_v3_1797469551185.jpg", [5, 4, 5], merge_gap=24
	)
	crouch_frames, jump_fall_frames, wall_frames = extract_rows(
		brain / "vyra_movement_sheet_v2_1797469971230.jpg", [4, 5, 3], merge_gap=16
	)
	dash_frames, dash_up_frames, dash_dn_frames = extract_rows(
		brain / "vyra_dash_sheet_v3_1797469971352.jpg", [4, 4, 4], merge_gap=16
	)
	bow_side, bow_high, bow_up = extract_rows(
		brain / "vyra_bow_aim_shoot_sheet_final_1797469944056.jpg", [4, 4, 4], merge_gap=32, peel=0
	)
	bow_low, bow_down, death_frames = extract_rows(
		brain / "vyra_bow_down_death_sheet_v3_1797469911863.jpg", [4, 4, 5], merge_gap=32, peel=0
	)

	# 3. Lock unified body scale to TARGET_IDLE_H = 113 px (measured hood-crown to soles!).
	idle_body_px = float(np.mean([hood_to_sole_height(f) for f in idle_frames]))
	s_idle = TARGET_IDLE_H / idle_body_px
	s_run = (TARGET_IDLE_H * 0.96) / float(np.mean([hood_to_sole_height(f) for f in run_frames]))
	s_melee = (TARGET_IDLE_H * 0.96) / float(np.mean([hood_to_sole_height(f) for f in (melee_frames[0], melee_frames[4], ult_frames[4])]))
	s_crouch = (TARGET_IDLE_H * 0.80) / float(np.mean([hood_to_sole_height(f) for f in crouch_frames]))
	# Jump/fall/wall come from the same sheet as crouch -> lock to jump_fall_frames[0] upright body.
	s_move = (TARGET_IDLE_H * 0.96) / float(np.mean([hood_to_sole_height(f) for f in (jump_fall_frames[0], wall_frames[0])]))
	s_dash = (TARGET_IDLE_H * 0.96) / float(np.mean([hood_to_sole_height(f) for f in (dash_frames[0], dash_frames[3], dash_up_frames[0])]))
	s_bow_up = (TARGET_IDLE_H * 0.99) / float(np.mean([hood_to_sole_height(f) for f in (bow_side[0], bow_side[3], bow_high[0], bow_up[0])]))
	s_bow_dn = (TARGET_IDLE_H * 0.99) / float(np.mean([hood_to_sole_height(f) for f in (bow_low[0], bow_low[3], death_frames[0])]))

	print("Unified proportional scales (locked to 113 px hood-to-sole):")
	for k, v in [
		("idle", s_idle), ("run", s_run), ("melee/ult", s_melee), ("crouch", s_crouch),
		("move", s_move), ("dash", s_dash), ("bow_up", s_bow_up), ("bow_dn/death", s_bow_dn),
	]:
		print(f"  {k:12s}: {v:.5f}")

	for old in SRC_DIR.glob("*.png"):
		old.unlink()

	manifest: dict[str, list[dict]] = {}

	def save_clip(clip_name: str, frames: list[np.ndarray], scale: float, grounded: bool = True,
			register: bool = True) -> tuple[list[dict], list[dict]]:
		right, left = [], []
		for i, sp in enumerate(frames):
			fname = f"{clip_name}_{i:02d}.png"
			Image.fromarray(sp).save(SRC_DIR / fname, optimize=True)
			ax = foot_anchor_x(sp, grounded=grounded)
			ay = sp.shape[0]
			entry = {"file": fname, "ax": int(ax), "ay": int(ay), "scale": round(scale, 5)}
			right.append(entry)
			left.append({**entry, "flip_x": True})
		if register:
			manifest[clip_name] = right
			manifest[clip_name + "_left"] = left
		return right, left

	save_clip("idle", idle_frames, s_idle, grounded=True)
	save_clip("walk", run_frames, s_run, grounded=True)
	manifest["running"] = list(manifest["walk"])
	manifest["running_left"] = list(manifest["walk_left"])

	save_clip("crouch_walk", crouch_frames, s_crouch, grounded=True)
	# Crouch hold uses entry -> low stance -> subtle breathe frames.
	manifest["crouch"] = [manifest["crouch_walk"][0], manifest["crouch_walk"][1], manifest["crouch_walk"][3]]
	manifest["crouch_left"] = [manifest["crouch_walk_left"][0], manifest["crouch_walk_left"][1], manifest["crouch_walk_left"][3]]

	save_clip("jump", jump_fall_frames[:2], s_move, grounded=False)
	save_clip("fall", jump_fall_frames[2:], s_move, grounded=False)
	save_clip("wall", wall_frames, s_move, grounded=False)

	# Directional dodges (clean body silhouettes; engine adds dynamic jade rastro leve).
	save_clip("dash", dash_frames, s_dash, grounded=False)
	r_du, l_du = save_clip("dash_diag_up", dash_up_frames, s_dash, grounded=False)
	manifest["dash_up"] = list(r_du)
	manifest["dash_up_left"] = list(l_du)
	r_dd, l_dd = save_clip("dash_diag_down", dash_dn_frames, s_dash, grounded=False)
	manifest["dash_down"] = list(r_dd)
	manifest["dash_down_left"] = list(l_dd)

	save_clip("melee", melee_frames, s_melee, grounded=True)
	save_clip("air_melee", air_melee_frames, s_melee, grounded=False)
	save_clip("ult", ult_frames, s_melee, grounded=True)
	save_clip("death", death_frames, s_bow_dn, grounded=True)

	# All 5 bow elevations: aim (raise -> half -> full -> full hold) & shoot (empty recoil -> idle).
	for suffix, seq, sc in [
		("", bow_side, s_bow_up),
		("_high", bow_high, s_bow_up),
		("_up", bow_up, s_bow_up),
		("_low", bow_low, s_bow_dn),
		("_down", bow_down, s_bow_dn),
	]:
		r_all, l_all = save_clip("bow" + suffix, seq, sc, grounded=(suffix != "_down"), register=False)
		manifest["aim" + suffix] = [r_all[0], r_all[1], r_all[2], r_all[2]]
		manifest["aim" + suffix + "_left"] = [l_all[0], l_all[1], l_all[2], l_all[2]]
		manifest["shoot" + suffix] = [r_all[3], r_all[3], r_all[3], manifest["idle"][0]]
		manifest["shoot" + suffix + "_left"] = [l_all[3], l_all[3], l_all[3], manifest["idle_left"][0]]

	(SRC_DIR / "manifest.json").write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n")
	print(f"Imported {len(list(SRC_DIR.glob('*.png')))} source PNGs and {len(manifest)} clips.")


def bake_atlas(sheet_dir: Path | None) -> None:
	manifest = json.loads((SRC_DIR / "manifest.json").read_text())
	pal = Palette(VYRA_STYLE)
	ink = hex_rgb(VYRA_STYLE["ink"])
	sprites, keys, cache = [], [], {}

	for name, entries in manifest.items():
		grounded_feet = not name.startswith(("wall", "jump", "fall", "dash", "air_melee", "aim_down", "shoot_down"))
		for entry in entries:
			ckey = (
				entry["file"], entry["ax"], entry["ay"], round(float(entry["scale"]), 6),
				bool(entry.get("flip_x", False)), grounded_feet,
			)
			if ckey not in cache:
				rgba, rim, anchor = bake_custom_frame(
					SRC_DIR / entry["file"], entry, pal, VYRA_STYLE, ink, grounded_feet
				)
				cache[ckey] = len(sprites)
				sprites.append((rgba, rim, anchor))
			keys.append((name, cache[ckey]))

	spots, half = pack(sprites)
	atlas = np.zeros((half * 2, SHEET_WIDTH, 4), np.uint8)
	for (rgba, rim, _), (x, y) in zip(sprites, spots):
		h, w = rgba.shape[:2]
		atlas[y:y + h, x:x + w] = rgba
		atlas[half + y:half + y + h, x:x + w][rim] = 255

	OUT_DIR.mkdir(parents=True, exist_ok=True)
	Image.fromarray(atlas).save(OUT_DIR / "cast.png", optimize=True)

	table: dict[str, list[list[int]]] = {}
	for name, idx in keys:
		rgba, _rim, anchor = sprites[idx]
		x, y = spots[idx]
		table.setdefault(name, []).append([x, y, rgba.shape[1], rgba.shape[0], *anchor])

	lines = [
		"# Generated by tools/vyra_cast.py from tools/vyra_src/.",
		f"# One entry per frame in HD {DENSITY}x arena pixels: x, y, w, h, anchor x, anchor y.",
		"# The anchor is the point under the soles. The rim mask fills the lower half of cast.png.",
		"extends RefCounted",
		"",
		f"const DENSITY := {DENSITY}",
		"",
		"const CLIPS := {",
	]
	for name, seq in table.items():
		lines.append(f'\t"{name}": [')
		lines.extend(f"\t\t[{', '.join(str(int(v)) for v in f)}]," for f in seq)
		lines.append("\t],")
	lines.append("}")
	(OUT_DIR / "atlas.gd").write_text("\n".join(lines) + "\n")

	if sheet_dir:
		contact("vyra", table, atlas, half, np.vstack([ink, pal.colors]), sheet_dir)

	used = len(np.unique(atlas[:half][atlas[:half, ..., 3] > 0][:, :3], axis=0))
	idle_hs = [f[3] for f in table["idle"]]
	walk_hs = [f[3] for f in table["walk"]]
	print(
		f"vyra: {len(keys)} poses, {len(sprites)} distintas, {used} cores, "
		f"{SHEET_WIDTH}x{half * 2}, idle_h={idle_hs}, walk_h={walk_hs}"
	)


def main() -> None:
	parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
	parser.add_argument("--import-brain", type=Path, help="import approved raw sheets from brain folder")
	parser.add_argument("--sheet", type=Path, help="folder for 3x contact sheet review")
	args = parser.parse_args()
	if args.import_brain:
		import_from_brain(args.import_brain)
	bake_atlas(args.sheet)


if __name__ == "__main__":
	main()
