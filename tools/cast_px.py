#!/usr/bin/env python3
"""Bake the archers as HD 2x (+20%) pixel art on the 1920x1080 arena canvas.

Reads the large sheets from tools/cast.mjs (game/art/cast + game/render/cast_atlas.gd)
plus the custom HD source clips from tools/cast_src/ (manifest.json: idle, walk, crouch, wall
and the dodge per heading imported by tools/cast_dash.py, which replaces the old "dash"),
and writes game/art/cast_px/<hero>.png and game/art/cast_px/atlas.gd.
Each sheet holds the colors above a matching 1 px rim mask.

    python3 tools/cast_px.py [--sheet DIR] [--hero NAME]

--sheet also writes a 3x contact sheet per hero for review. --hero bakes only that
hero and leaves the table untouched. Needs Pillow and numpy. The output is
deterministic: the same sources always give the same bytes.
"""

import argparse
import json
import re
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SOURCE_TABLE = ROOT / "game/render/cast_atlas.gd"
SOURCE_ART = ROOT / "game/art/cast"
CUSTOM_SRC = ROOT / "tools/cast_src"
OUT = ROOT / "game/art/cast_px"
HEROES = ["mizu", "storm"]

# HD 2x pixel density (1920x1080 = 2 * 960x540) and +20% visual archer scale (#15).
DENSITY = 2
UNIT = 0.6 * DENSITY
SCALE_BOOST = 1.2
SPRITE_HEIGHT = 72.0 * SCALE_BOOST
HEIGHTS = {"mizu": 79.0, "storm": 71.0}
SHEET_WIDTH = 1024
# Share of a cell the source must fill to become a pixel, and the weaker share
# that still keeps a thin bow or arrow connected between two solid pixels.
COVERAGE = 0.40
BRIDGE = 0.16
# The source outline is redrawn at the new size, so its dark pixels along the
# silhouette count less. Otherwise thin bows turn into dark blobs.
LINE_WEIGHT = 0.36

# Hand-picked palette per hero. Each material lists its output shades and the source
# colors that map to each shade; boost favours small features (face, eyes, accent)
# when materials compete for a pixel, and detail protects them from the cleanup.
# line: lightness (OKLab) under which a pixel next to transparency is source outline.
STYLE = {
	"mizu": {
		"line": 0.09, "ink": "0d0a12",
		# Shares exact hex tones with tools/mizu_hd.py so all clips form one unified palette.
		# "red" and "ghost" classify the old Unity ult smear so convert() can strip it cleanly (#17).
		"materials": [
			("hair", 0.95, False, [
				("151322", ["080508", "14121d", "1c1a28"]),
				("23253b", ["242638", "2a2d40"]),
				("383d5e", ["34364a", "40445e"]),
			]),
			("wood", 1.15, False, [
				("4d2518", ["3c2016", "562c1e"]),
				("7d4429", ["6a3622", "7c442a"]),
				("b87144", ["925436", "b06c42"]),
			]),
			("red", 1.0, False, [
				("4d2518", ["4b0a0c", "600e14", "6e1218"]),
				("7d4429", ["8a0c12", "9c3638", "b81c22", "c82428"]),
			]),
			("kimono", 1.05, False, [
				("182e52", ["1a3052", "203658"]),
				("274c80", ["243c60", "2e527e"]),
				("3b6fb0", ["355b84", "44709e"]),
				("6299d6", ["5684b4", "6c9cd0"]),
			]),
			("skin", 1.5, False, [
				("9c5a44", ["9c5d4a", "b26e58"]),
				("cf8b66", ["ce8e6a", "d89872"]),
				("f0bb91", ["e1a87f", "ecc09c"]),
			]),
			("cloth", 1.25, False, [
				("99a9ba", ["9ca8b4", "aeb8c2"]),
				("d2dfe8", ["c8d4dc", "dce6ec"]),
				("f2f7fa", ["eef4f8"]),
			]),
			("glow", 1.45, False, [
				("186ce0", ["175eb8", "207def"]),
				("45beff", ["55adeb", "79dbf9"]),
				("c4f7ff", ["a8eeff", "d4f8ff"]),
			]),
			("visor", 1.45, True, [
				("b85c14", ["b86820", "c87e2e"]),
				("f29a2e", ["d88c38", "f09c3a"]),
				("ffe07a", ["ffd870"]),
			]),
			("ghost", 1.0, False, [
				("9c5a44", ["bc5c58", "d8847a"]),
			]),
		],
	},
	"storm": {
		"line": 0.10, "ink": "0b0c1c",
		"materials": [
			("navy", 0.95, False, [("16183b", ["0c0c1e", "181940", "222248"]),
				("283476", ["282f68", "303d82"]), ("3c54a6", ["384e9a", "405ca8"])]),
			("steel", 1.05, False, [("56688e", ["475376", "647698"]), ("86a2c6", ["7c96bc", "8fa8ca"]),
				("b6d0e8", ["a4bed8", "b8cde0"])]),
			("blue", 1.15, False, [("1e5fd0", ["144ec4", "1e60cc"]), ("388ef0", ["2a7de0", "388ce8"])]),
			("skin", 1.55, False, [("8c5a58", ["70505a", "8e5e5c"]), ("c48c78", ["a6786e", "bc8c7c"]),
				("e8b69e", ["d6a490", "e6b69e"])]),
			("glow", 1.35, False, [("48c6f6", ["2caae8", "56ccf4", "6dd6f8"]), ("9ef4ff", ["7ef2fa", "98f6ff"])]),
			("silver", 1.2, False, [("e6f6fc", ["cceaf4", "d8f2f8", "eaf8fc"])]),
			("trail", 0.9, False, [("96a6c2", ["9c9498", "a49ea2", "a8aeba"])]),
		],
	},
}


def read_clips(path: Path) -> dict:
	clips: dict = {}
	hero = clip = None
	for line in path.read_text().splitlines():
		if m := re.match(r'\t"(\w+)": \{', line):
			hero = m.group(1)
			clips[hero] = {}
		elif m := re.match(r'\t\t"(\w+)": \[', line):
			clip = m.group(1)
			clips[hero][clip] = []
		elif m := re.match(r"\t\t\t\[([-\d, ]+)\],", line):
			clips[hero][clip].append([int(v) for v in m.group(1).split(",")])
	return clips


def hex_rgb(code: str) -> np.ndarray:
	return np.array([int(code[i:i + 2], 16) for i in (0, 2, 4)], dtype=np.float64)


def oklab(rgb: np.ndarray) -> np.ndarray:
	c = rgb / 255.0
	c = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
	m1 = np.array([[0.4122214708, 0.5363325363, 0.0514459929],
		[0.2119034982, 0.6806995451, 0.1073969566],
		[0.0883024619, 0.2817188376, 0.6299787005]])
	lms = np.cbrt(c @ m1.T)
	m2 = np.array([[0.2104542553, 0.7936177850, -0.0040720468],
		[1.9779984951, -2.4285922050, 0.4505937099],
		[0.0259040371, 0.7827717662, -0.8086757660]])
	return lms @ m2.T


class Palette:
	"""Output shades grouped in materials, and the source anchors that select them."""

	def __init__(self, style: dict):
		self.colors = []
		self.material = []
		self.boost = []
		self.detail = []
		self.names = []
		anchors, owners = [], []
		for m, (name, boost, detail, shades) in enumerate(style["materials"]):
			self.names.append(name)
			self.boost.append(boost)
			self.detail.append(detail)
			for out, sources in shades:
				for code in sources:
					anchors.append(hex_rgb(code))
					owners.append(len(self.colors))
				self.colors.append(hex_rgb(out))
				self.material.append(m)
		self.colors = np.array(self.colors)
		self.tone = oklab(self.colors)[:, 0]
		self.material = np.array(self.material)
		self.boost = np.array(self.boost)
		self.detail = np.array(self.detail)
		self.anchors = oklab(np.array(anchors))
		self.owners = np.array(owners)

	def index(self, rgb: np.ndarray) -> np.ndarray:
		lab = oklab(rgb.astype(np.float64))
		out = np.empty(len(lab), int)
		for i in range(0, len(lab), 50000):
			part = lab[i:i + 50000]
			near = np.argmin(((part[:, None, :] - self.anchors[None]) ** 2).sum(-1), axis=1)
			out[i:i + 50000] = self.owners[near]
		return out


def overlap(n_src: int, start: float, step: float, n_dst: int) -> np.ndarray:
	"""Share of each source pixel inside each destination cell (cell k = [start+k*step, ...))."""
	edges = start + step * np.arange(n_dst + 1)
	pixels = np.arange(n_src)[None]
	lo = np.clip(edges[:-1, None], pixels, pixels + 1)
	hi = np.clip(edges[1:, None], pixels, pixels + 1)
	return (hi - lo) / step


def neighbors4(mask: np.ndarray) -> np.ndarray:
	p = np.pad(mask, 1).astype(int)
	return p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]


def neighbors8(mask: np.ndarray) -> np.ndarray:
	p = np.pad(mask, 1).astype(int)
	h, w = mask.shape
	return sum(p[dy:dy + h, dx:dx + w] for dy in range(3) for dx in range(3)) - p[1:-1, 1:-1]


def grow4(mask: np.ndarray) -> np.ndarray:
	return mask | (neighbors4(mask) > 0)


def convert(weight: np.ndarray, index: np.ndarray, frame: list, sx: float, sy: float,
		pal: Palette, ink: np.ndarray, strip_materials: tuple[str, ...] = ()) -> tuple:
	"""Return (rgba, rim, anchor) of one pose drawn at 1 texel per HD arena pixel."""
	x, y, w, h, ax, ay = frame
	alpha = weight[y:y + h, x:x + w]
	idx = index[y:y + h, x:x + w]
	if strip_materials:
		# Strip legacy baked red/ghost smears and translucent afterimages (Mizu ult, #17).
		drop = {pal.names.index(m) for m in strip_materials if m in pal.names}
		if drop:
			alpha = alpha.copy()
			idx = idx.copy()
			valid = idx >= 0
			bad = np.zeros_like(valid)
			bad[valid] = np.isin(pal.material[idx[valid]], list(drop))
			# Also strip translucent ghost afterimages behind Mizu (alpha < 0.92).
			translucent = (alpha > 0.0) & (alpha < 0.92) & (~((alpha > 0) & (~valid)))
			bad |= translucent
			# In ult frame 0 (narrow windup, w < 120), the baked pink afterimage sits behind Mizu's back.
			if w < 120:
				xs_grid = np.arange(w)[None, :]
				ys_grid = np.arange(h)[:, None]
				if ax >= w // 2:
					bad |= (xs_grid < ax - 21) & (ys_grid < ay - 16)
				else:
					bad |= (xs_grid > ax + 21) & (ys_grid < ay - 16)
			# Strip dark outline pixels bordering stripped red/ghost blobs.
			bad_near = grow4(grow4(bad))
			non_bad = valid & (~bad)
			dark_edge = (alpha > 0) & (~valid)
			remove = bad | (dark_edge & bad_near & (~grow4(non_bad)))
			alpha[remove] = 0.0
			idx[remove] = -1
			# Keep ONLY the single main character body connected component (no detached blobs).
			pos = alpha > 0.25
			if pos.any():
				ys_b, xs_b = np.nonzero(pos)
				from collections import deque
				seen_cc = np.zeros_like(pos)
				comps = []
				ch, cw = pos.shape
				for py, px in zip(ys_b, xs_b):
					if seen_cc[py, px]:
						continue
					q = deque([(int(py), int(px))])
					seen_cc[py, px] = True
					pts = []
					while q:
						cy, cx = q.popleft()
						pts.append((cy, cx))
						for dy in (-1, 0, 1):
							for dx in (-1, 0, 1):
								ny, nx = cy + dy, cx + dx
								if 0 <= ny < ch and 0 <= nx < cw and pos[ny, nx] and not seen_cc[ny, nx]:
									seen_cc[ny, nx] = True
									q.append((ny, nx))
					comps.append(pts)
				if comps:
					# Pick the component closest to anchor x with substantial body area.
					comps.sort(key=len, reverse=True)
					keep_mask = np.zeros_like(pos)
					for cy, cx in comps[0]:
						keep_mask[cy, cx] = True
					alpha[~grow4(keep_mask)] = 0.0
					idx[~grow4(keep_mask)] = -1
	# The 1-2 px below the authored soles are only the old outline. The soles end at the anchor.
	grounded = h - ay <= 3
	if grounded:
		alpha = alpha.copy()
		alpha[ay:] = 0
	# Destination grid with a cell corner exactly at the anchor, so every pose shares
	# the same phase relative to the feet and neighbouring frames do not shimmer.
	left = int(np.ceil(ax * sx)) + 1
	top = int(np.ceil(ay * sy)) + 1
	tw = left + int(np.ceil((w - ax) * sx)) + 1
	th = top + int(np.ceil((h - ay) * sy)) + 1
	wx = overlap(w, ax - left / sx, 1 / sx, tw)
	wy = overlap(h, ay - top / sy, 1 / sy, th)
	coverage = wy @ alpha @ wx.T
	votes = np.zeros((len(pal.colors), th, tw))
	for k in range(len(pal.colors)):
		m = alpha * (idx == k)
		if m.any():
			votes[k] = wy @ m @ wx.T
	solid = coverage >= COVERAGE
	# Thin lines cover less than the threshold. Keep a cell that bridges two solid
	# cells, so a bow limb or an arrow stays connected.
	p = np.pad(solid, 1)
	bridge = (p[1:-1, :-2] & p[1:-1, 2:]) | (p[:-2, 1:-1] & p[2:, 1:-1]) \
		| (p[:-2, :-2] & p[2:, 2:]) | (p[:-2, 2:] & p[2:, :-2])
	solid |= (coverage >= BRIDGE) & bridge
	# Remove specks and fill pinholes.
	solid &= neighbors8(solid) > 0
	solid |= neighbors4(solid) == 4
	# First the material with most weight in the cell, then its dominant shade.
	count = pal.material.max() + 1
	mats = np.zeros((count, th, tw))
	for k in range(len(pal.colors)):
		mats[pal.material[k]] += votes[k]
	# Keep only the main non-stripped materials when stripping legacy smears.
	if strip_materials:
		for m_name in strip_materials:
			if m_name in pal.names:
				mats[pal.names.index(m_name)] = 0.0
	known = solid & (mats.sum(0) > 0.04)
	mats *= pal.boost[:, None, None]
	material = np.argmax(mats, axis=0)
	material = fill(material, solid, known)
	material = clean(material, solid, pal.detail)
	material = despeckle(material, solid, pal.detail)
	# Shade from the mean tone of the material inside the cell, blurred over its
	# neighbours of the same material: shading forms areas instead of salt and pepper.
	tone = np.zeros((th, tw))
	mass = np.zeros((th, tw))
	for k in range(len(pal.colors)):
		v = votes[k] * (pal.material[k] == material)
		tone += v * pal.tone[k]
		mass += v
	pt, pm = np.pad(tone, 1), np.pad(mass, 1)
	pmat, psolid = np.pad(material, 1, constant_values=-1), np.pad(solid, 1)
	blur_t = np.zeros((th, tw))
	blur_m = np.zeros((th, tw))
	for dy in range(3):
		for dx in range(3):
			w = (8.0, 1.0, 0.25)[abs(dy - 1) + abs(dx - 1)]
			same = (pmat[dy:dy + th, dx:dx + tw] == material) & psolid[dy:dy + th, dx:dx + tw]
			blur_t += w * same * pt[dy:dy + th, dx:dx + tw]
			blur_m += w * same * pm[dy:dy + th, dx:dx + tw]
	level = blur_t / np.maximum(blur_m, 1e-9)
	shade = np.zeros((th, tw), int)
	for m in range(count):
		own = np.nonzero(pal.material == m)[0]
		near = own[np.argmin(np.abs(level[..., None] - pal.tone[own]), axis=-1)]
		near = np.where(blur_m > 1e-6, near, own[len(own) // 2])
		shade = np.where(material == m, near, shade)
	shade = clean(shade, solid, pal.detail[pal.material], same=pal.material)
	# One empty row and column around the cells hold the outline, one more the rim.
	# The anchor sits under the outline, so the outline of the soles rests on the floor.
	out = np.zeros((th + 2, tw + 2, 4), np.uint8)
	body = np.zeros((th + 2, tw + 2), bool)
	body[1:-1, 1:-1] = solid
	colors = np.zeros((th + 2, tw + 2), int)
	colors[1:-1, 1:-1] = shade
	line = grow4(body) & ~body
	rim = grow4(body | line)
	out[body, :3] = pal.colors[colors[body]]
	out[body, 3] = 255
	out[line, :3] = ink
	out[line, 3] = 255
	# Soft source edges can leave the lowest row under the threshold. Standing poses
	# still rest on the floor, as the source frames do.
	gap = top - 1 - np.nonzero(solid.any(1))[0].max() if grounded and solid.any() else 0
	return out, rim, [left + 1, top + 2 - max(gap, 0)]


def fill(pick: np.ndarray, solid: np.ndarray, known: np.ndarray) -> np.ndarray:
	"""Cells kept only to close a shape take the most common value around them."""
	pick = pick.copy()
	known = known & solid
	h, w = pick.shape
	for _ in range(6):
		todo = np.argwhere(solid & ~known)
		if not len(todo):
			break
		done = []
		for j, i in todo:
			around = [pick[j + dy, i + dx] for dy in (-1, 0, 1) for dx in (-1, 0, 1)
				if 0 <= j + dy < h and 0 <= i + dx < w and known[j + dy, i + dx]]
			if around:
				values, counts = np.unique(around, return_counts=True)
				pick[j, i] = values[np.argmax(counts)]
				done.append((j, i))
		for j, i in done:
			known[j, i] = True
	return pick


def clean(pick: np.ndarray, solid: np.ndarray, detail: np.ndarray, same=None) -> np.ndarray:
	"""Replace lone pixels when three or four neighbours agree on another value.
	Details (eyes, visor) stay. With `same`, only swap within one group."""
	h, w = pick.shape
	result = pick.copy()
	for j, i in np.argwhere(solid):
		value = pick[j, i]
		if detail[value]:
			continue
		around = [pick[j + dy, i + dx] for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1))
			if 0 <= j + dy < h and 0 <= i + dx < w and solid[j + dy, i + dx]]
		if len(around) < 3 or value in around:
			continue
		values, counts = np.unique(around, return_counts=True)
		best = values[np.argmax(counts)]
		if counts.max() >= 3 and (same is None or same[best] == same[value]):
			result[j, i] = best
	return result


def despeckle(pick: np.ndarray, solid: np.ndarray, detail: np.ndarray) -> np.ndarray:
	"""A material without any neighbour of its own takes the most common one around it."""
	h, w = pick.shape
	result = pick.copy()
	for j, i in np.argwhere(solid):
		value = pick[j, i]
		if detail[value]:
			continue
		around = [pick[j + dy, i + dx] for dy in (-1, 0, 1) for dx in (-1, 0, 1)
			if (dy or dx) and 0 <= j + dy < h and 0 <= i + dx < w and solid[j + dy, i + dx]]
		if len(around) >= 4 and value not in around:
			result[j, i] = max(set(around), key=around.count)
	return result


def trim(rgba: np.ndarray, rim: np.ndarray, anchor: list) -> tuple:
	ys, xs = np.nonzero(rim)
	y0, y1, x0, x1 = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
	return rgba[y0:y1, x0:x1], rim[y0:y1, x0:x1], [anchor[0] - x0, anchor[1] - y0]


def pack(sprites: list) -> tuple:
	"""Shelf packing in input order. Returns positions and the height of the color half."""
	x = y = shelf = 0
	spots = []
	for rgba, _rim, _anchor in sprites:
		h, w = rgba.shape[:2]
		if x + w > SHEET_WIDTH:
			x, y, shelf = 0, y + shelf, 0
		spots.append((x, y))
		x += w
		shelf = max(shelf, h)
	return spots, y + shelf


def prepare_layer(src: np.ndarray, pal: Palette, style: dict) -> tuple[np.ndarray, np.ndarray]:
	"""Classify source pixels into coverage weight and palette shade index."""
	seen = src[..., 3] > 0
	opaque = src[..., 3] >= 128
	light = np.zeros(src.shape[:2])
	light[seen] = oklab(src[seen][:, :3].astype(np.float64))[:, 0]
	near = np.zeros_like(opaque)
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			near |= np.roll(~opaque, (dy, dx), (0, 1))
	line = seen & near & (light < style["line"])
	weight = src[..., 3] / 255.0 * np.where(line, LINE_WEIGHT, 1.0)
	index = np.full(src.shape[:2], -1)
	index[seen & ~line] = pal.index(src[seen & ~line][:, :3])
	return weight, index


def load_custom(hero: str) -> dict:
	manifest_path = CUSTOM_SRC / "manifest.json"
	if not manifest_path.exists():
		return {}
	data = json.loads(manifest_path.read_text())
	return data.get(hero, {})


def bake_custom_frame(path: Path, entry: dict, pal: Palette, style: dict, ink: np.ndarray,
		grounded_feet: bool) -> tuple:
	"""Bake one custom HD source PNG through the same palette + 1 px outline pipeline."""
	img = np.array(Image.open(path).convert("RGBA"))
	h, w = img.shape[:2]
	ax_raw = int(entry["ax"])
	if entry.get("flip_x", False):
		img = img[:, ::-1].copy()
		ax_raw = w - ax_raw
	# Pad by 2 px transparent border so edge line detection treats sprite boundaries cleanly.
	pad = 2
	padded = np.zeros((h + pad * 2, w + pad * 2, 4), np.uint8)
	padded[pad:pad + h, pad:pad + w] = img
	weight, index = prepare_layer(padded, pal, style)
	ax = ax_raw + pad
	ay = int(entry["ay"]) + pad
	sc = float(entry["scale"])
	frame = [0, 0, padded.shape[1], padded.shape[0], ax, ay]
	rgba, rim, anchor = trim(*convert(weight, index, frame, sc, sc, pal, ink))
	if grounded_feet:
		# Standing/crouching clips rest directly on the floor line (anchor y = h - 1).
		anchor[1] = rgba.shape[0] - 1
	return rgba, rim, anchor


def bake(hero: str, clips: dict, sheet_dir: Path | None) -> dict:
	style = STYLE[hero]
	pal = Palette(style)
	ink = hex_rgb(style["ink"])
	src = np.array(Image.open(SOURCE_ART / f"{hero}.png").convert("RGBA"))
	src = src[:src.shape[0] // 2]
	weight, index = prepare_layer(src, pal, style)
	scale = UNIT * SPRITE_HEIGHT / HEIGHTS[hero]
	custom = load_custom(hero)
	ordered_names = list(clips.keys()) + [k for k in custom.keys() if k not in clips]
	sprites, keys, cache = [], [], {}
	for name in ordered_names:
		if name in custom:
			grounded_feet = not name.startswith("wall")
			for entry in custom[name]:
				ckey = ("custom", entry["file"], entry["ax"], entry["ay"], round(float(entry["scale"]), 6), bool(entry.get("flip_x", False)), grounded_feet)
				if ckey not in cache:
					rgba, rim, anchor = bake_custom_frame(
						CUSTOM_SRC / hero / entry["file"], entry, pal, style, ink, grounded_feet)
					cache[ckey] = len(sprites)
					sprites.append((rgba, rim, anchor))
				keys.append((name, cache[ckey]))
			continue
		seq = clips[name]
		strip = ("red", "ghost") if hero == "mizu" and name.startswith("ult") else ()
		for frame in seq:
			key = (tuple(frame), round(scale, 6), strip)
			if key not in cache:
				cache[key] = len(sprites)
				sprites.append(trim(*convert(weight, index, frame, scale, scale, pal, ink, strip)))
			keys.append((name, cache[key]))
	spots, half = pack(sprites)
	atlas = np.zeros((half * 2, SHEET_WIDTH, 4), np.uint8)
	for (rgba, rim, _), (x, y) in zip(sprites, spots):
		h, w = rgba.shape[:2]
		atlas[y:y + h, x:x + w] = rgba
		atlas[half + y:half + y + h, x:x + w][rim] = 255
	OUT.mkdir(parents=True, exist_ok=True)
	Image.fromarray(atlas).save(OUT / f"{hero}.png", optimize=True)
	table: dict = {}
	for name, i in keys:
		rgba, _rim, anchor = sprites[i]
		x, y = spots[i]
		table.setdefault(name, []).append([x, y, rgba.shape[1], rgba.shape[0], *anchor])
	if sheet_dir:
		contact(hero, table, atlas, half, np.vstack([ink, pal.colors]), sheet_dir)
	used = len(np.unique(atlas[:half][atlas[:half, ..., 3] > 0][:, :3], axis=0))
	print(f"{hero}: {len(keys)} poses, {len(sprites)} distintas, {used} cores, "
		f"{SHEET_WIDTH}x{half * 2}")
	return table


def contact(hero: str, table: dict, atlas: np.ndarray, half: int, colors: np.ndarray,
		folder: Path) -> None:
	"""Palette, then every clip on a shared baseline with a slot-colored rim, enlarged 6x."""
	folder.mkdir(parents=True, exist_ok=True)
	swatch = np.zeros((8, 8 * len(colors) + 6, 4), np.uint8)
	swatch[...] = (34, 52, 58, 255)
	for k, color in enumerate(colors):
		swatch[1:7, 3 + 8 * k:9 + 8 * k, :3] = color
	rows = [swatch]
	for seq in table.values():
		up = max(f[5] for f in seq)
		down = max(f[3] - f[5] for f in seq)
		row = np.zeros((up + down + 4, sum(f[2] + 3 for f in seq) + 3, 4), np.uint8)
		row[...] = (34, 52, 58, 255)
		row[2 + up:, :, :3] = (70, 96, 88)
		x = 3
		for fx, fy, fw, fh, _ax, ay in seq:
			cell = row[2 + up - ay:2 + up - ay + fh, x:x + fw]
			cell[atlas[half + fy:half + fy + fh, fx:fx + fw, 3] > 0] = (114, 219, 255, 255)
			color = atlas[fy:fy + fh, fx:fx + fw]
			cell[color[..., 3] > 0] = color[color[..., 3] > 0]
			x += fw + 3
		rows.append(row)
	sheet = np.zeros((sum(r.shape[0] for r in rows), max(r.shape[1] for r in rows), 4), np.uint8)
	sheet[...] = (20, 30, 34, 255)
	y = 0
	for r in rows:
		sheet[y:y + r.shape[0], :r.shape[1]] = r
		y += r.shape[0]
	img = Image.fromarray(sheet)
	zoom = 3 if DENSITY >= 2 else 6
	img.resize((img.width * zoom, img.height * zoom), Image.NEAREST).save(folder / f"{hero}-{zoom}x.png")


def write_table(tables: dict) -> None:
	lines = ["# Generated by tools/cast_px.py from game/render/cast_atlas.gd and tools/cast_src/.",
		f"# One entry per frame in HD {DENSITY}x arena pixels: x, y, w, h, anchor x, anchor y.",
		"# The anchor is the point under the soles. The rim mask fills the lower half of each sheet.",
		"extends RefCounted", "", f"const DENSITY := {DENSITY}", "", "const CLIPS := {"]
	for hero, clips in tables.items():
		lines.append(f'\t"{hero}": {{')
		for name, seq in clips.items():
			lines.append(f'\t\t"{name}": [')
			lines.extend(f"\t\t\t[{', '.join(str(int(v)) for v in f)}]," for f in seq)
			lines.append("\t\t],")
		lines.append("\t},")
	lines.append("}")
	(OUT / "atlas.gd").write_text("\n".join(lines) + "\n")


def main() -> None:
	parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
	parser.add_argument("--sheet", type=Path, help="folder for 6x contact sheets")
	parser.add_argument("--hero", choices=HEROES, action="append")
	args = parser.parse_args()
	clips = read_clips(SOURCE_TABLE)
	tables = {hero: bake(hero, clips[hero], args.sheet) for hero in args.hero or HEROES}
	if not args.hero:
		write_table(tables)


if __name__ == "__main__":
	main()
