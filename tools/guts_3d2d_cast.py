#!/usr/bin/env python3
"""Bake 3D->2D HD 2.0x Dead Cells pixel art atlas for Guts (slug = 3d2d).

Reads 4x supersampled Lit+Depth and MaterialID+PartID orthographic renders produced by
.local/guts-lab/3d2d/godot_proj/render_baker.gd, downsamples with coverage/material voting,
applies curated pixel-art shading + depth-based internal ink creases + solid 1px #0d0a12 outline,
and outputs:
  - game/dev/cast/knight_guts_3d2d.png
  - game/dev/cast/guts_3d2d_atlas.gd (33 clips, density = 2.0)
  - Optional proof sheets in /home/lho/relatorios/guts-lab-20261217/3d2d/
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
RENDERS_DIR = ROOT / ".local/guts-lab/3d2d/renders"
OUT_ATLAS_PNG = ROOT / "game/dev/cast/knight_guts_3d2d.png"
OUT_ATLAS_GD = ROOT / "game/dev/cast/guts_3d2d_atlas.gd"
OUT_PORTRAIT = ROOT / "game/dev/ui/guts_3d2d.png"
MIZU_PNG = ROOT / "game/art/cast_px/mizu.png"
MIZU_ATLAS = ROOT / "game/art/cast_px/atlas.gd"
PROOFS_DIR = Path("/home/lho/relatorios/guts-lab-20261217/3d2d")

DENSITY = 2.0
SHEET_WIDTH = 2048
PAD_GUTTER = 2
COVERAGE = 0.40
BRIDGE = 0.16

INK_HEX = "0d0a12"


def hex_rgb(code: str) -> np.ndarray:
	return np.array([int(code[i:i + 2], 16) for i in (0, 2, 4)], dtype=np.uint8)


INK_RGB = hex_rgb(INK_HEX)

# Curated cohesive ~26-color Dead Cells / Mizu-harmonized palette!
# Materials share harmonious ramp endpoints so the entire sheet stays tight (~26 colors total).
MATERIALS = [
	(1,  "hair_black",      1.00, False, ["141220", "22243a", "353a59"]),
	(2,  "hair_white",      3.00, True,  ["92a2ba", "edf5ff"]),
	(3,  "skin",            1.80, False, ["8f523e", "c47d5a", "e8ad82"]),
	(4,  "scar",            2.10, True,  ["5e2a24"]),
	(5,  "eye_white",       3.60, True,  ["edf5ff"]),
	(6,  "armor_dark",      1.05, False, ["141220", "22243a", "353a59", "515b70"]),
	(7,  "cape",            0.90, False, ["141220", "1e1c2e", "2e2b45"]),
	(8,  "leather",         1.40, False, ["3d2117", "693a27", "995a3c"]),
	(9,  "bandage",         1.35, False, ["92a2ba", "c8d6e8"]),
	(10, "steel_blade",     1.15, False, ["353a59", "515b70", "737f99"]),
	(11, "steel_edge",      1.50, False, ["92a2ba", "c8d6e8", "edf5ff"]),
	(12, "iron_arm",        1.30, False, ["22243a", "353a59", "515b70"]),
	(13, "crossbow",        1.50, False, ["3d2117", "693a27", "995a3c"]),
	(14, "bolt_glow",       3.80, True,  ["d96b14", "ffa82e", "fff099"]),
	(15, "berserk_crimson", 4.20, True,  ["8c0f24", "e01f3d", "ff6b7a"]),
	(16, "smear_steel",     1.70, True,  ["737f99", "c8d6e8", "edf5ff"]),
	(17, "smear_crimson",   1.70, True,  ["8c0f24", "e01f3d", "ff6b7a"]),
	(18, "eye_pupil",       2.40, True,  ["141220"]),
]

MAX_MAT = 18
MAT_BOOST = np.ones(MAX_MAT + 1, dtype=np.float32)
MAT_DETAIL = np.zeros(MAX_MAT + 1, dtype=bool)
MAT_SHADES: dict[int, np.ndarray] = {}

for mid, _name, boost, det, shades in MATERIALS:
	MAT_BOOST[mid] = boost
	MAT_DETAIL[mid] = det
	MAT_SHADES[mid] = np.array([hex_rgb(s) for s in shades], dtype=np.uint8)

GROUNDED_CLIPS = {
	"idle", "walk", "land", "crouch", "dash", "melee",
	"aim", "shoot", "aim_high", "shoot_high", "aim_up", "shoot_up",
	"aim_low", "shoot_low", "aim_down", "shoot_down",
	"ult_idle", "ult_walk", "ult_land", "ult_crouch", "ult_dash", "ult_melee",
}

VFX_PARTS = {70}


def neighbors4(mask: np.ndarray) -> np.ndarray:
	p = np.pad(mask, 1).astype(np.int32)
	return p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]


def neighbors8(mask: np.ndarray) -> np.ndarray:
	p = np.pad(mask, 1).astype(np.int32)
	h, w = mask.shape
	return sum(p[dy:dy + h, dx:dx + w] for dy in range(3) for dx in range(3)) - p[1:-1, 1:-1]


def grow4(mask: np.ndarray) -> np.ndarray:
	return mask | (neighbors4(mask) > 0)


def clean_material(mat: np.ndarray, solid: np.ndarray) -> np.ndarray:
	"""Remove isolated single-pixel non-detail specks when 3+ cardinal neighbors agree."""
	h, w = mat.shape
	out = mat.copy()
	ys, xs = np.nonzero(solid)
	for j, i in zip(ys, xs):
		v = int(mat[j, i])
		if v <= 0 or MAT_DETAIL[v]:
			continue
		around = []
		for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
			nj, ni = j + dy, i + dx
			if 0 <= nj < h and 0 <= ni < w and solid[nj, ni]:
				nv = int(mat[nj, ni])
				if nv > 0:
					around.append(nv)
		if len(around) >= 3 and v not in around:
			best = max(set(around), key=around.count)
			if around.count(best) >= 3:
				out[j, i] = best
	return out


def bake_frame(lit_path: Path, id_path: Path, ss: int, center_x: int, floor_y: int,
		grounded: bool) -> tuple[np.ndarray, list[int]]:
	"""Convert 4x supersampled (lit, id) renders into crisp HD 2x pixel art + sole pivot."""
	lit = np.array(Image.open(lit_path).convert("RGBA"))
	idp = np.array(Image.open(id_path).convert("RGBA"))
	rh, rw = lit.shape[:2]
	fh, fw = rh // ss, rw // ss

	# Reshape into (fh, fw, ss*ss) subpixel blocks
	lit_b = lit.reshape(fh, ss, fw, ss, 4).transpose(0, 2, 1, 3, 4).reshape(fh, fw, ss * ss, 4)
	id_b = idp.reshape(fh, ss, fw, ss, 4).transpose(0, 2, 1, 3, 4).reshape(fh, fw, ss * ss, 4)

	opaque = id_b[..., 3] >= 128
	cov = opaque.mean(axis=2)

	solid = cov >= COVERAGE
	p = np.pad(solid, 1)
	bridge = (p[1:-1, :-2] & p[1:-1, 2:]) | (p[:-2, 1:-1] & p[2:, 1:-1]) \
		| (p[:-2, :-2] & p[2:, 2:]) | (p[:-2, 2:] & p[2:, :-2])
	solid |= (cov >= BRIDGE) & bridge
	solid &= neighbors8(solid) > 0
	solid |= neighbors4(solid) == 4

	# Material voting per cell (encoded at mat_id * 12 in Pass 1 R channel!)
	mat_sub = np.where(opaque, np.rint(id_b[..., 0].astype(np.float32) / 12.0).astype(np.int32), 0)
	mat_sub = np.clip(mat_sub, 0, MAX_MAT)

	scores = np.zeros((MAX_MAT + 1, fh, fw), dtype=np.float32)
	for mid in range(1, MAX_MAT + 1):
		cnt = (mat_sub == mid).sum(axis=2)
		if cnt.any():
			scores[mid] = cnt * MAT_BOOST[mid]

	mat = np.argmax(scores[1:], axis=0) + 1
	mat = np.where(solid & (scores[1:].max(axis=0) > 0), mat, 0)
	# Fill any solid cell that fell on empty subpixels
	missing = solid & (mat == 0)
	if missing.any():
		ys, xs = np.nonzero(missing)
		for j, i in zip(ys, xs):
			nb = [int(mat[j + dy, i + dx]) for dy in (-1, 0, 1) for dx in (-1, 0, 1)
				if 0 <= j + dy < fh and 0 <= i + dx < fw and mat[j + dy, i + dx] > 0]
			if nb:
				mat[j, i] = max(set(nb), key=nb.count)
			else:
				mat[j, i] = 6 # armor_dark fallback
	mat = clean_material(mat, solid)

	# Dominant part_id & mean depth per cell (encoded at part_id * 2 in Pass 1 B channel!)
	part_sub = np.where(opaque, np.rint(id_b[..., 2].astype(np.float32) / 2.0).astype(np.int32), 0)
	same_mat = opaque & (mat_sub == mat[..., None])
	use_sub = np.where(same_mat.any(axis=2, keepdims=True), same_mat, opaque)

	# Light level from Pass 0 R channel (0..1)
	lit_r = lit_b[..., 0].astype(np.float32) / 255.0
	lit_sum = (lit_r * use_sub).sum(axis=2)
	lit_cnt = np.maximum(use_sub.sum(axis=2), 1)
	raw_light = lit_sum / lit_cnt

	# Depth from Pass 0 G channel (0..1, smaller = closer to camera!)
	dep_g = lit_b[..., 1].astype(np.float32) / 255.0
	dep_val = np.where(use_sub, dep_g, 1.0).min(axis=2)

	# Part ID from the closest opaque subpixel matching the winning material
	closest_idx = np.argmin(np.where(use_sub, dep_g, 2.0), axis=2)
	part = np.take_along_axis(part_sub, closest_idx[..., None], axis=2)[..., 0]
	part = np.where(solid, part, 0)

	# Same-material spatial smoothing of light (eliminates 3D aliasing / salt-and-pepper!)
	pl = np.pad(raw_light, 1)
	pm = np.pad(mat, 1, constant_values=-1)
	ps = np.pad(solid, 1)
	blur_l = np.zeros((fh, fw), dtype=np.float32)
	blur_w = np.zeros((fh, fw), dtype=np.float32)
	for dy in range(3):
		for dx in range(3):
			w = (8.0, 1.2, 0.3)[abs(dy - 1) + abs(dx - 1)]
			same = (pm[dy:dy + fh, dx:dx + fw] == mat) & ps[dy:dy + fh, dx:dx + fw]
			blur_l += w * same * pl[dy:dy + fh, dx:dx + fw]
			blur_w += w * same
	smooth_l = blur_l / np.maximum(blur_w, 1e-6)

	# Internal depth-crease & part-boundary detection (Dead Cells / Mizu hand-inked look!)
	# If a solid pixel borders a CLOSER solid pixel of a DIFFERENT body part, darken or ink!
	dep_jump = np.zeros((fh, fw), dtype=np.float32)
	part_edge = np.zeros((fh, fw), dtype=bool)
	pdep = np.pad(dep_val, 1, constant_values=1.0)
	ppart = np.pad(part, 1, constant_values=0)
	for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
		nb_s = ps[1 + dy:1 + dy + fh, 1 + dx:1 + dx + fw]
		nb_p = ppart[1 + dy:1 + dy + fh, 1 + dx:1 + dx + fw]
		nb_d = pdep[1 + dy:1 + dy + fh, 1 + dx:1 + dx + fw]
		diff_part = solid & nb_s & (nb_p != part) & (nb_p != 70) & (part != 70)
		closer_nb = diff_part & ((dep_val - nb_d) > 0.035)
		dep_jump = np.maximum(dep_jump, np.where(closer_nb, dep_val - nb_d, 0.0))
		part_edge |= closer_nb

	# Quantize smooth light to discrete pixel art palette shades
	rgb = np.zeros((fh, fw, 3), dtype=np.uint8)
	internal_ink = np.zeros((fh, fw), dtype=bool)

	for mid in range(1, MAX_MAT + 1):
		mask = solid & (mat == mid)
		if not mask.any():
			continue
		shades = MAT_SHADES[mid]
		n = len(shades)
		lv = smooth_l[mask]
		if n == 1:
			idx = np.zeros(lv.shape, dtype=np.int32)
		elif n == 2:
			idx = (lv >= 0.48).astype(np.int32)
		elif n == 3:
			if mid == 3: # skin: crisp Mizu-like 3-tone cheekbone/jaw shading!
				idx = np.digitize(lv, [0.46, 0.76])
			else:
				idx = np.digitize(lv, [0.36, 0.67])
		else: # 4 shades (armor_dark — keep deep Black Swordsman metal with crisp specular rims!)
			idx = np.digitize(lv, [0.34, 0.62, 0.84])

		# Subtle shading step-down at part overlap boundaries (keeps non-detail forms crisp!)
		if not MAT_DETAIL[mid] and mid not in (16, 17):
			pe = part_edge[mask]
			dj = dep_jump[mask]
			idx = np.where(pe & (dj > 0.045), np.maximum(idx - 1, 0), idx)
			# Strong occlusion jump -> crisp 1px dark internal line (just like Mizu!)
			ink_here = pe & (dj > 0.095)
			if ink_here.any():
				ys_m, xs_m = np.nonzero(mask)
				internal_ink[ys_m[ink_here], xs_m[ink_here]] = True

		rgb[mask] = shades[idx]

	# Apply internal dark ink creases (protected from erasing eyes/scars/white lock!)
	rgb[internal_ink] = INK_RGB

	# Build padded output with crisp 1px solid #0d0a12 outer outline & strict binary alpha!
	out = np.zeros((fh + 2, fw + 2, 4), dtype=np.uint8)
	body = np.zeros((fh + 2, fw + 2), dtype=bool)
	body[1:-1, 1:-1] = solid
	line = grow4(body) & (~body)

	out[1:-1, 1:-1, :3][solid] = rgb[solid]
	out[body, 3] = 255
	out[line, :3] = INK_RGB
	out[line, 3] = 255

	# Trim tightly to non-transparent bounding box
	ys, xs = np.nonzero(out[..., 3] > 0)
	y0, y1 = int(ys.min()), int(ys.max()) + 1
	x0, x1 = int(xs.min()), int(xs.max()) + 1
	trimmed = out[y0:y1, x0:x1]

	# World (0, 0) sits at (center_x + 1, floor_y + 1) in padded grid.
	piv_x = (center_x + 1) - x0
	if grounded:
		# Place sole_pivot_y right at the exact world floor row (or h - 1 if soles are lowest row)!
		world_floor_piv = (floor_y + 1) - y0
		h_trim = y1 - y0
		piv_y = min(h_trim - 1, world_floor_piv)
	else:
		piv_y = (floor_y + 1) - y0

	return trimmed, [int(piv_x), int(piv_y)]


def pack_sprites(sprites: list[tuple[np.ndarray, list[int]]]) -> tuple[list[tuple[int, int]], int]:
	"""Shelf-pack sprites cleanly into SHEET_WIDTH with 2px gutter."""
	# Sort by height descending for tight compact packing, mapping back to original indices
	order = sorted(range(len(sprites)), key=lambda i: -sprites[i][0].shape[0])
	spots: list[tuple[int, int]] = [(0, 0)] * len(sprites)
	x = PAD_GUTTER
	y = PAD_GUTTER
	shelf = 0
	for idx in order:
		h, w = sprites[idx][0].shape[:2]
		if x + w + PAD_GUTTER > SHEET_WIDTH:
			x = PAD_GUTTER
			y += shelf + PAD_GUTTER
			shelf = 0
		spots[idx] = (x, y)
		x += w + PAD_GUTTER
		shelf = max(shelf, h)
	total_h = y + shelf + PAD_GUTTER
	return spots, total_h


def read_mizu_clips() -> dict:
	clips: dict = {}
	in_mizu = False
	clip = None
	for line in MIZU_ATLAS.read_text().splitlines():
		if re.match(r'\t"mizu": \{', line):
			in_mizu = True
		elif in_mizu and re.match(r'\t"\w+": \{', line):
			break
		elif in_mizu:
			if m := re.match(r'\t\t"(\w+)": \[', line):
				clip = m.group(1)
				clips[clip] = []
			elif m := re.match(r"\t\t\t\[([-\d, ]+)\],", line):
				clips[clip].append([int(v) for v in m.group(1).split(",")])
	return clips


def generate_proofs(atlas: np.ndarray, table: dict, out_dir: Path) -> None:
	out_dir.mkdir(parents=True, exist_ok=True)
	mizu_img = np.array(Image.open(MIZU_PNG).convert("RGBA"))
	mizu_clips = read_mizu_clips()

	def get_frame(sheet: np.ndarray, rect: list[int]) -> tuple[np.ndarray, int, int]:
		x, y, w, h, px, py = rect
		return sheet[y:y + h, x:x + w], px, py

	def paste_aligned(canvas: Image.Image, arr: np.ndarray, cx: int, floor_y: int, px: int, py: int, zoom: int = 1) -> None:
		im = Image.fromarray(arr)
		if zoom > 1:
			im = im.resize((im.width * zoom, im.height * zoom), Image.NEAREST)
		canvas.alpha_composite(im, (cx - px * zoom, floor_y - py * zoom))

	# 1. comparativo-mizu.png (1x top strip + 3x nearest bottom strip on shared floor baseline!)
	comp_items = [
		("Mizu idle", mizu_img, mizu_clips["idle"][0]),
		("Mizu walk", mizu_img, mizu_clips["walk"][2]),
		("Guts idle", atlas, table["idle"][0]),
		("Guts walk", atlas, table["walk"][3]),
		("Guts melee", atlas, table["melee"][0]),
		("Guts shoot", atlas, table["shoot"][0]),
		("Guts ult", atlas, table["ult_idle"][0]),
		("Guts ult_walk", atlas, table["ult_walk"][3]),
	]

	# Build 1x strip + 3x strip with generous non-overlapping spacing
	cell_w3 = 560
	total_w = cell_w3 * len(comp_items) + 120
	h_1x = 240
	h_3x = 640
	comp = Image.new("RGBA", (total_w, h_1x + h_3x), (22, 26, 36, 255))
	draw = ImageDraw.Draw(comp)

	# 1x row (centered nicely across top)
	floor_1x = 195
	draw.rectangle([0, floor_1x, total_w, h_1x], fill=(38, 46, 62, 255))
	draw.line([0, floor_1x, total_w, floor_1x], fill=(114, 219, 255, 255), width=1)
	draw.line([0, floor_1x - 111, total_w, floor_1x - 111], fill=(255, 190, 90, 140), width=1)
	draw.text((16, 12), "1x HD (density = 2.0) — amarelo = 111 px altura Mizu | ciano = linha de chao (sole_pivot_y)", fill=(220, 232, 245, 255))
	for i, (label, sheet, rect) in enumerate(comp_items):
		arr, px, py = get_frame(sheet, rect)
		cx = 190 + i * 240
		paste_aligned(comp, arr, cx, floor_1x, px, py, zoom=1)
		draw.text((cx - 48, floor_1x + 8), f"{label} ({rect[2]}x{rect[3]})", fill=(210, 222, 238, 255))

	# 3x nearest row
	floor_3x = h_1x + 565
	draw.rectangle([0, floor_3x, total_w, h_1x + h_3x], fill=(38, 46, 62, 255))
	draw.line([0, floor_3x, total_w, floor_3x], fill=(114, 219, 255, 255), width=2)
	draw.line([0, floor_3x - 111 * 3, total_w, floor_3x - 111 * 3], fill=(255, 190, 90, 150), width=2)
	draw.text((16, h_1x + 14), "3x NEAREST — Comparativo 1:1 com Mizu (mesma escala e linha de chao)", fill=(235, 242, 252, 255))
	for i, (label, sheet, rect) in enumerate(comp_items):
		arr, px, py = get_frame(sheet, rect)
		cx = 280 + i * cell_w3
		paste_aligned(comp, arr, cx, floor_3x, px, py, zoom=3)
		draw.text((cx - 70, floor_3x + 14), label, fill=(235, 242, 252, 255))

	comp.convert("RGB").save(out_dir / "comparativo-mizu.png")

	# 2. ciclos.png — ALL frames of idle, walk, melee, shoot, dash, jump, death, ult_walk at 2x nearest!
	cycle_names = ["idle", "walk", "melee", "shoot", "dash", "jump", "death", "ult_walk"]
	zoom = 2
	row_h = 340
	max_cols = max(len(table[c]) for c in cycle_names)
	# Compute row width dynamically
	row_widths = []
	for cname in cycle_names:
		w_sum = 180 + sum(r[2] * zoom + 16 for r in table[cname])
		row_widths.append(w_sum)
	grid_w = max(row_widths) + 40
	grid_h = row_h * len(cycle_names) + 30
	grid = Image.new("RGBA", (grid_w, grid_h), (20, 24, 34, 255))
	gdraw = ImageDraw.Draw(grid)

	for r_idx, cname in enumerate(cycle_names):
		seq = table[cname]
		y_top = 15 + r_idx * row_h
		floor_y = y_top + row_h - 46
		gdraw.rectangle([0, floor_y, grid_w, y_top + row_h - 4], fill=(34, 42, 56, 255))
		gdraw.line([0, floor_y, grid_w, floor_y], fill=(114, 219, 255, 200), width=1)
		gdraw.text((16, y_top + 12), f"{cname} ({len(seq)}f)", fill=(240, 245, 255, 255))
		x_cur = 165
		for fi, rect in enumerate(seq):
			arr, px, py = get_frame(atlas, rect)
			im = Image.fromarray(arr).resize((rect[2] * zoom, rect[3] * zoom), Image.NEAREST)
			grid.alpha_composite(im, (x_cur, floor_y - py * zoom))
			gdraw.text((x_cur + 4, floor_y + 6), f"f{fi}", fill=(175, 195, 215, 255))
			x_cur += rect[2] * zoom + 16

	grid.convert("RGB").save(out_dir / "ciclos.png")

	# 3. preview.gif — 16 fps animated side-by-side comparison with Mizu!
	gif_w, gif_h = 1120, 440
	floor_g = 375
	gz = 2
	gif_frames = []
	sections = [
		("IDLE (12f)", "idle", "idle", 24),
		("WALK (16f)", "walk", "walk", 32),
		("MELEE (10f)", "melee", "melee", 20),
		("SHOOT (8f)", "aim", "shoot", 16),
		("ULT WALK (16f)", "walk", "ult_walk", 32),
	]
	for title, m_clip, g_clip, n_steps in sections:
		m_seq = mizu_clips[m_clip]
		g_seq = table[g_clip]
		for k in range(n_steps):
			fr = Image.new("RGBA", (gif_w, gif_h), (24, 28, 40, 255))
			fd = ImageDraw.Draw(fr)
			fd.rectangle([0, floor_g, gif_w, gif_h], fill=(40, 50, 68, 255))
			fd.line([0, floor_g, gif_w, floor_g], fill=(114, 219, 255, 255), width=2)
			fd.line([0, floor_g - 111 * gz, gif_w, floor_g - 111 * gz], fill=(255, 190, 90, 120), width=1)
			fd.text((24, 16), f"GUTS 3D-2D (HD 2x) vs MIZU — {title}  [{k % len(g_seq) + 1}/{len(g_seq)}]", fill=(235, 242, 255, 255))
			# Mizu on left
			m_rect = m_seq[(k // 2) % len(m_seq)]
			m_arr, mpx, mpy = get_frame(mizu_img, m_rect)
			paste_aligned(fr, m_arr, 310, floor_g, mpx, mpy, zoom=gz)
			fd.text((260, floor_g + 16), "Mizu (ref)", fill=(160, 210, 255, 255))
			# Guts 3D-2D on right
			g_rect = g_seq[k % len(g_seq)]
			g_arr, gpx, gpy = get_frame(atlas, g_rect)
			paste_aligned(fr, g_arr, 760, floor_g, gpx, gpy, zoom=gz)
			fd.text((690, floor_g + 16), "Guts 3D-2D", fill=(255, 160, 150, 255))
			gif_frames.append(fr.convert("P", palette=Image.ADAPTIVE, colors=256))

	gif_frames[0].save(
		out_dir / "preview.gif",
		save_all=True,
		append_images=gif_frames[1:],
		duration=62, # ~16 fps
		loop=0,
		optimize=True,
	)
	print(f"Wrote proofs to {out_dir}")


def write_gd_table(table: dict, out_path: Path) -> None:
	lines = [
		"# Generated by tools/guts_3d2d_cast.py (3D Godot -> 2D HD pixel art pipeline).",
		f"# One entry per frame at density {DENSITY:.1f}: x, y, w, h, sole pivot x, sole pivot y.",
		"extends RefCounted",
		"",
		f"const DENSITY := {DENSITY:.1f}",
		"",
		"const CLIPS := {",
	]
	for clip_name, seq in table.items():
		entries = ", ".join(f"[{', '.join(str(int(v)) for v in f)}]" for f in seq)
		lines.append(f'\t"{clip_name}": [{entries}],')
	lines.append("}")
	out_path.parent.mkdir(parents=True, exist_ok=True)
	out_path.write_text("\n".join(lines) + "\n")


def bake_portrait(renders_dir: Path, out_path: Path) -> None:
	"""Compose a crisp 640x640 RGB pixel-art Eclipse portrait from the 3D portrait passes."""
	lit_p = renders_dir / "portrait/portrait_lit.png"
	id_p = renders_dir / "portrait/portrait_id.png"
	# Downsample 1280x1280 by 8x -> crisp 160x160 pixel art hero bust, then scale 4x NEAREST -> 640x640!
	fg_rgba, _piv = bake_frame(lit_p, id_p, ss=8, center_x=80, floor_y=159, grounded=False)

	# Build dramatic 160x160 pixel-art Eclipse crimson background (matches guts.png mood + 3D-2D style!)
	W = H = 160
	yy, xx = np.mgrid[0:H, 0:W]
	bg = np.zeros((H, W, 3), dtype=np.uint8)
	# Quantized vertical blood-sky gradient (dark obsidian top -> deep crimson horizon -> dark ruin ground)
	sky_t = yy / float(H)
	bg[sky_t < 0.24] = hex_rgb("140c18")
	bg[(sky_t >= 0.24) & (sky_t < 0.44)] = hex_rgb("26111e")
	bg[(sky_t >= 0.44) & (sky_t < 0.64)] = hex_rgb("421521")
	bg[(sky_t >= 0.64) & (sky_t < 0.80)] = hex_rgb("661b26")
	bg[sky_t >= 0.80] = hex_rgb("24121c")

	# Glowing Blood Eclipse sun in upper-left sky!
	ex, ey = 40.0, 38.0
	dist = np.hypot(xx - ex, yy - ey)
	bg[(dist >= 14.0) & (dist < 28.0)] = hex_rgb("591422")
	bg[(dist >= 14.0) & (dist < 21.0)] = hex_rgb("991b2e")
	bg[(dist >= 13.5) & (dist < 17.5)] = hex_rgb("e03538")
	bg[(dist >= 13.5) & (dist < 15.6)] = hex_rgb("ffa82e")
	bg[dist < 13.5] = hex_rgb("0d0a12")

	# Distant gothic castle spires silhouette on left & right horizon
	spire_mask = np.zeros((H, W), dtype=bool)
	for cx, base_y, w_sp, h_sp in [
		(16, 132, 16, 46), (28, 134, 10, 28), (138, 132, 22, 34), (148, 128, 12, 42)
	]:
		spire_mask |= (np.abs(xx - cx) <= w_sp // 2) & (yy >= base_y - h_sp) & (yy <= base_y)
		# Pointed roof
		roof_y = base_y - h_sp
		spire_mask |= (yy >= roof_y - 16) & (yy < roof_y) & (np.abs(xx - cx) <= (yy - (roof_y - 16)) * (w_sp / 32.0))
	bg[spire_mask] = hex_rgb("14101c")

	# Floating glowing embers & subtle Bayer-like atmospheric bands
	rng = np.random.default_rng(7)
	for _ in range(42):
		px = int(rng.integers(4, W - 4))
		py = int(rng.integers(8, H - 8))
		col = hex_rgb("ffa82e") if rng.random() > 0.4 else hex_rgb("e01f3d")
		bg[py:py + 2, px:px + 1] = col

	# Composite trimmed Guts 3D-2D bust anchored cleanly to bottom-center!
	canvas = Image.fromarray(bg).convert("RGBA")
	fg_im = Image.fromarray(fg_rgba)
	# Fit bust cleanly into 160x160 bottom-aligned
	fx = (W - fg_im.width) // 2 + 4
	fy = H - fg_im.height + 2
	canvas.alpha_composite(fg_im, (fx, fy))

	# Foreground sparks
	cdraw = ImageDraw.Draw(canvas)
	for _ in range(18):
		px = int(rng.integers(6, W - 6))
		py = int(rng.integers(14, H - 10))
		cdraw.rectangle([px, py, px + 1, py], fill=(255, 196, 88, 255))

	# Dark inner frame vignette border (2px at 160x160 = 8px at 640x640)
	cdraw.rectangle([0, 0, W - 1, H - 1], outline=(13, 10, 18, 255), width=2)

	out_640 = canvas.convert("RGB").resize((640, 640), Image.NEAREST)
	out_path.parent.mkdir(parents=True, exist_ok=True)
	out_640.save(out_path, optimize=True)
	print(f"Saved portrait: {out_path} ({out_640.size}, {out_640.mode})")


def main() -> None:
	parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
	parser.add_argument("--renders", type=Path, default=RENDERS_DIR)
	parser.add_argument("--proofs", action="store_true", help="also generate comparativo-mizu, ciclos, preview.gif")
	parser.add_argument("--portrait", action="store_true", help="bake 640x640 RGB portrait from portrait passes")
	parser.add_argument("--only-clip", type=str, default="", help="bake preview for a single clip only")
	args = parser.parse_args()

	if args.portrait:
		bake_portrait(args.renders, OUT_PORTRAIT)
		return

	manifest_path = args.renders / "manifest.json"
	if args.only_clip:
		clip_dir = args.renders / args.only_clip
		lit_files = sorted(clip_dir.glob("f*_lit.png"))
		ss = 4
		center_x, floor_y = 113, 186
		grounded = args.only_clip in GROUNDED_CLIPS
		frames = []
		for lf in lit_files:
			idf = lf.with_name(lf.name.replace("_lit.png", "_id.png"))
			rgba, piv = bake_frame(lf, idf, ss, center_x, floor_y, grounded)
			frames.append((rgba, piv))
		# Save quick 3x strip for inspection
		zoom = 3
		max_up = max(p[1] for _, p in frames)
		max_dn = max(r.shape[0] - p[1] for r, p in frames)
		strip_w = sum(r.shape[1] * zoom + 12 for r, _ in frames) + 12
		strip_h = (max_up + max_dn) * zoom + 40
		canvas = Image.new("RGBA", (strip_w, strip_h), (24, 28, 40, 255))
		draw = ImageDraw.Draw(canvas)
		fy = 20 + max_up * zoom
		draw.line([0, fy, strip_w, fy], fill=(114, 219, 255, 255), width=2)
		draw.line([0, fy - 111 * zoom, strip_w, fy - 111 * zoom], fill=(255, 190, 90, 180), width=1)
		x = 12
		for idx, (rgba, piv) in enumerate(frames):
			im = Image.fromarray(rgba).resize((rgba.shape[1] * zoom, rgba.shape[0] * zoom), Image.NEAREST)
			canvas.alpha_composite(im, (x, fy - piv[1] * zoom))
			draw.text((x, 4), f"f{idx} {rgba.shape[1]}x{rgba.shape[0]} p={piv}", fill=(225, 235, 245, 255))
			x += rgba.shape[1] * zoom + 12
		PROOFS_DIR.mkdir(parents=True, exist_ok=True)
		out_p = PROOFS_DIR / f"test_{args.only_clip}.png"
		canvas.convert("RGB").save(out_p)
		print(f"Saved test strip: {out_p} ({len(frames)} frames)")
		return

	manifest = json.loads(manifest_path.read_text())
	ss = int(manifest["supersample"])
	center_x = int(manifest["center_final_x"])
	floor_y = int(manifest["floor_final_y"])

	sprites: list[tuple[np.ndarray, list[int]]] = []
	clip_refs: dict[str, list[int]] = {}
	unique_hashes_per_clip: dict[str, set[str]] = {}

	for clip_name, entries in manifest["clips"].items():
		grounded = clip_name in GROUNDED_CLIPS
		clip_refs[clip_name] = []
		unique_hashes_per_clip[clip_name] = set()
		for entry in entries:
			lit_p = args.renders / entry["lit"]
			id_p = args.renders / entry["id"]
			rgba, piv = bake_frame(lit_p, id_p, ss, center_x, floor_y, grounded)
			h_key = hashlib.md5(rgba.tobytes()).hexdigest()
			unique_hashes_per_clip[clip_name].add(h_key)
			clip_refs[clip_name].append(len(sprites))
			sprites.append((rgba, piv))

	spots, total_h = pack_sprites(sprites)
	atlas = np.zeros((total_h, SHEET_WIDTH, 4), dtype=np.uint8)
	for (rgba, _piv), (x, y) in zip(sprites, spots):
		h, w = rgba.shape[:2]
		atlas[y:y + h, x:x + w] = rgba

	OUT_ATLAS_PNG.parent.mkdir(parents=True, exist_ok=True)
	Image.fromarray(atlas).save(OUT_ATLAS_PNG, optimize=True)

	table: dict[str, list[list[int]]] = {}
	for clip_name, idxs in clip_refs.items():
		seq = []
		for idx in idxs:
			rgba, piv = sprites[idx]
			x, y = spots[idx]
			h, w = rgba.shape[:2]
			assert x >= 0 and y >= 0 and w > 0 and h > 0 and x + w <= SHEET_WIDTH and y + h <= total_h
			seq.append([x, y, w, h, piv[0], piv[1]])
		table[clip_name] = seq

	write_gd_table(table, OUT_ATLAS_GD)

	# Verify alpha binary & color count
	alpha = atlas[..., 3]
	assert set(np.unique(alpha).tolist()).issubset({0, 255}), "Non-binary alpha detected!"
	used_colors = len(np.unique(atlas[alpha > 0][:, :3], axis=0))
	print(f"Baked {len(table)} clips, {len(sprites)} total frames, {used_colors} colors, atlas {SHEET_WIDTH}x{total_h}")
	for cname in table:
		print(f"  {cname:16s}: {len(table[cname]):2d} frames ({len(unique_hashes_per_clip[cname]):2d} unique)  f0={table[cname][0]}")

	if args.proofs:
		generate_proofs(atlas, table, PROOFS_DIR)


if __name__ == "__main__":
	main()
