#!/usr/bin/env python3
"""Bake the archers as pixel art at their final size on the 960x540 arena canvas.

Reads the large sheets from tools/cast.mjs (game/art/cast + game/render/cast_atlas.gd)
and writes game/art/cast_px/<hero>.png and game/art/cast_px/atlas.gd.
Each sheet holds the colors above a matching 1 px rim mask, like the large sheets.

    python3 tools/cast_px.py [--sheet DIR] [--hero NAME]

--sheet also writes a 6x contact sheet per hero for review. --hero bakes only that
hero and leaves the table untouched. Needs Pillow and numpy. The output is
deterministic: the same sources always give the same bytes.
"""

import argparse
import re
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SOURCE_TABLE = ROOT / "game/render/cast_atlas.gd"
SOURCE_ART = ROOT / "game/art/cast"
OUT = ROOT / "game/art/cast_px"
HEROES = ["mizu", "storm", "kaze", "akane", "tsuki"]

# Arena pixels per arena unit (960 / 1600) and the on-screen heights cast.gd used.
UNIT = 0.6
SPRITE_HEIGHT = 72.0
HEIGHTS = {"mizu": 79.0, "storm": 71.0, "kaze": 84.0, "akane": 83.0, "tsuki": 79.0}
# Crouching Unity heroes were squashed to fit the low collider (rules.gd LOW.y = 19).
LOW_HALF = 19.0
SQUASHED_CROUCH = {"mizu", "storm"}
SHEET_WIDTH = 512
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
		"materials": [
			("hair", 0.95, False, [("181624", ["080508", "14121d", "1c1a28"]), ("34364e", ["282a3b", "34364a"])]),
			("wood", 1.15, False, [("5c2f20", ["3c2016", "562c1e", "6a3622"]), ("945838", ["7c442a", "925436"])]),
			("red", 1.0, False, [("7c141d", ["4b0a0c", "600e14", "6e1218"]),
				("c4242d", ["8a0c12", "9c3638", "b81c22", "c82428"])]),
			("kimono", 1.05, False, [("213c68", ["1a3052", "243c60"]), ("39659b", ["2e527e", "355b84"]),
				("5c8ec4", ["44709e", "5684b4"])]),
			("skin", 1.5, False, [("ad6750", ["9c5d4a", "b26e58"]), ("ebb086", ["ce8e6a", "e1a87f", "ecc09c"])]),
			("cloth", 1.25, False, [("e8f0f4", ["aeb8c2", "c8d4dc", "dce6ec"])]),
			("glow", 1.45, False, [("1e74e8", ["175eb8", "207def"]), ("84dfff", ["55adeb", "79dbf9", "a8eeff"])]),
			("visor", 1.45, True, [("f29a36", ["c87e2e", "d88c38", "f09c3a"])]),
			("ghost", 1.0, False, [("e47a74", ["bc5c58", "d8847a"])]),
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
	"kaze": {
		"line": 0.21, "ink": "121a10",
		"materials": [
			("leather", 1.0, False, [("4b3526", ["574130", "69503b"]), ("7d5f42", ["7c654b"])]),
			("tunic", 1.0, False, [("5b6e26", ["586936", "607236", "5a6630"]), ("8ea845", ["6e8440", "7d974b", "87a95a"]),
				("c2dc78", ["a1cf7a", "c5f1a1"])]),
			("hair", 1.2, False, [("2e6a3c", ["485a30", "4e723c", "5a7848"]), ("58a85a", ["78a260", "8ac078", "96be69", "a6e48a"])]),
			("khaki", 1.1, False, [("8c8460", ["897e5d", "96966e"]), ("c8c08b", ["b5a278", "a1af7c", "c3bd8b", "c9d49a"])]),
			("skin", 1.8, False, [("f3c9a2", ["f1cba7"]), ("fcf4d2", ["f0e6bd", "fcfadc"])]),
		],
	},
	"akane": {
		# A dark wine armor with 1 px gold trims under bright hair, so the head reads
		# apart from the body, and a light wooden bow that survives in every aim.
		"line": 0.21, "ink": "1c0d10",
		"thin": {"radius": 3, "from": ["hakama", "gold"], "to": "bow", "split": 0.5},
		"band": {"material": "hair", "to": "armor", "depth": 24},
		"materials": [
			("hakama", 0.9, False, [("2c2026", ["3c3030", "553e3a"]), ("52403c", ["7a5144"])]),
			("armor", 1.0, False, [("681a2a", ["872829", "902430", "9c2430", "a82430", "a23030"]),
				("a02a3a", ["a52e2f", "b43036", "b04f3e", "c03535", "ba2424", "b42424"])]),
			("hair", 1.5, False, [("ec3c2a", ["cc3636", "d23636", "dc3f3d", "ea3036", "f63636"]),
				("ff7a46", ["f6534b", "fc4e48", "f18162", "fc7260", "ce654d"])]),
			("gold", 0.7, False, [("d9963c", ["9e684f", "be7e58", "d29563"]), ("f6cc5c", ["e5a86e", "f3c27d", "fddf90"])]),
			("skin", 2.4, False, [("fcdcb8", ["fef1d1", "f9d1b6", "f0b194", "fcd2ba"])]),
			("bow", 1.6, False, [("a8743c", []), ("eac27a", [])]),
		],
	},
	"tsuki": {
		"line": 0.21, "ink": "130c1e",
		"materials": [
			("coat", 0.9, False, [("251a3c", ["201932", "2d2142"]), ("4d3372", ["492f66", "61437c"])]),
			("sash", 1.2, False, [("8c2c98", ["812a91", "9f4a99"]), ("d46ec4", ["cd6bbe"])]),
			("violet", 1.0, False, [("7a6ab2", ["7d5db4", "7774a5"]), ("b8b2de", ["9f94b4", "b9b3db"])]),
			("skin", 1.5, False, [("5c3e40", ["4e393c", "735249"]), ("ac674a", ["af5e47", "98714c"])]),
			("gold", 1.3, False, [("e0964a", ["c4864c", "e0994d"]), ("fdd25a", ["faca56"])]),
			("white", 1.2, False, [("f5efe2", ["dbd2d0", "faf1d4"])]),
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


def opening(mask: np.ndarray, radius: int) -> np.ndarray:
	"""Morphological opening with a square: what survives is at least 2*radius+1 wide."""
	def sweep(m: np.ndarray, keep_all: bool) -> np.ndarray:
		p = np.pad(m, radius, constant_values=not keep_all)
		h, w = m.shape
		out = np.ones_like(m) if keep_all else np.zeros_like(m)
		for dy in range(2 * radius + 1):
			for dx in range(2 * radius + 1):
				part = p[dy:dy + h, dx:dx + w]
				out = out & part if keep_all else out | part
		return out
	return sweep(sweep(mask, True), False)


def retouch_thin(index: np.ndarray, opaque: np.ndarray, light: np.ndarray, pal: "Palette",
		rule: dict) -> None:
	"""Recolor thin strokes (a bow, a shaft) that share their colors with wide areas."""
	thin = opaque & ~opening(opaque, rule["radius"])
	sources = [pal.names.index(n) for n in rule["from"]]
	target = np.nonzero(pal.material == pal.names.index(rule["to"]))[0]
	pick = thin & (index >= 0)
	pick[pick] = np.isin(pal.material[index[pick]], sources)
	index[pick] = np.where(light[pick] < rule["split"], target[0], target[-1])


def keep_on_top(idx: np.ndarray, alpha: np.ndarray, pal: "Palette", band: dict) -> np.ndarray:
	"""Keep a material (hair) near the top of the pose only. Lower down the same colors
	belong to the clothes, which then take the given shade."""
	rows = np.nonzero((alpha > 0.5).any(1))[0]
	if not len(rows):
		return idx
	idx = idx.copy()
	own = np.nonzero(pal.material == pal.names.index(band["material"]))[0]
	target = np.nonzero(pal.material == pal.names.index(band["to"]))[0][-1]
	low = np.zeros(idx.shape, bool)
	low[rows[0] + band["depth"]:] = True
	idx[low & np.isin(idx, own)] = target
	return idx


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
		pal: Palette, ink: np.ndarray, band: dict | None = None) -> tuple:
	"""Return (rgba, rim, anchor) of one pose drawn at 1 texel per arena pixel."""
	x, y, w, h, ax, ay = frame
	alpha = weight[y:y + h, x:x + w]
	idx = index[y:y + h, x:x + w]
	if band:
		idx = keep_on_top(idx, alpha, pal, band)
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


def bake(hero: str, clips: dict, sheet_dir: Path | None) -> dict:
	style = STYLE[hero]
	pal = Palette(style)
	ink = hex_rgb(style["ink"])
	src = np.array(Image.open(SOURCE_ART / f"{hero}.png").convert("RGBA"))
	src = src[:src.shape[0] // 2]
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
	if "thin" in style:
		retouch_thin(index, opaque, light, pal, style["thin"])
	scale = UNIT * SPRITE_HEIGHT / HEIGHTS[hero]
	sprites, keys, cache = [], [], {}
	for name, seq in clips.items():
		for frame in seq:
			sy = scale
			if name.startswith("crouch") and hero in SQUASHED_CROUCH:
				sy = UNIT * LOW_HALF * 2.36 / (frame[3] - 4.0)
			key = (tuple(frame), round(sy, 6))
			if key not in cache:
				cache[key] = len(sprites)
				sprites.append(trim(*convert(weight, index, frame, scale, sy, pal, ink, style.get("band"))))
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
	img.resize((img.width * 6, img.height * 6), Image.NEAREST).save(folder / f"{hero}-6x.png")


def write_table(tables: dict) -> None:
	lines = ["# Generated by tools/cast_px.py from game/render/cast_atlas.gd.",
		"# One entry per frame in arena pixels: x, y, w, h, anchor x, anchor y.",
		"# The anchor is the point under the soles. The rim mask fills the lower half of each sheet.",
		"extends RefCounted", "", "const CLIPS := {"]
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
