#!/usr/bin/env python3
"""Bake the pixel art of the five forest arenas on the 960x540 world grid.
The ice fortress has its own: tools/pixel_ice.py.

Backgrounds: game/art/bg/*.jpg -> game/art/bg_px/<map>.png (972x552, 6 px of
wrap margin around the 960x540 world). Each map gets a graded, low-contrast
palette, ordered dithering only on smooth gradients and orphan-pixel cleanup.

Tiles and decoration: game/art/tex/<map>.png (480x196), one atlas per arena
with 30x30 chiseled stone/wood tiles, tufts, hangings and props that
render/landscape.gd stitches with the collision grid once per arena.

Run from the repository root: python3 tools/pixel_arenas.py [--preview DIR]
Needs Pillow and NumPy. The output is deterministic.
"""
from __future__ import annotations

import argparse
import random
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "game/art/bg"
ARENA_SRC = ROOT / "tools/arena_src"
BG_OUT = ROOT / "game/art/bg_px"
TEX_OUT = ROOT / "game/art/tex"
MARGIN = 6
SIZE = (960 + 2 * MARGIN, 540 + 2 * MARGIN)
BAYER = (np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]) + 0.5) / 16


def hexrgb(h: str) -> tuple[int, int, int]:
	return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


# ---------------------------------------------------------------- backgrounds
# source, flip, colours, saturation, contrast, brightness, atmosphere, haze,
# bottom darkening. "fade" lists hand-picked boxes in output pixels (with the
# margin) whose painted structures must not read as playable floor.
BACKDROPS = {
	"moss": dict(src="ruins.jpg", flip=False, colors=28, sat=.70, contrast=.72, gain=.74,
			air="1c3a36", haze=.20, floor=.35),
	"totem": dict(src="templo.jpg", flip=False, colors=28, sat=.66, contrast=.70, gain=.70,
			air="0f2a3a", haze=.22, floor=.30),
	"canopy": dict(src="copas.jpg", flip=False, colors=32, sat=.74, contrast=.68, gain=.74,
			air="4a2a30", haze=.18, floor=.32, fade=[
				(398, 104, 568, 128),  # deck between the rope bridges
				(224, 120, 404, 184), (560, 120, 744, 184),  # rope bridges
				(56, 146, 240, 178), (728, 146, 908, 178),  # upper side ledges
				(112, 282, 304, 314), (376, 282, 592, 316), (656, 282, 856, 314),  # middle ledges
				(112, 374, 848, 426),  # long plank bridge
			]),
	"falls": dict(src="templo.jpg", flip=True, colors=26, sat=.60, contrast=.68, gain=.70,
			air="1a2250", haze=.30, floor=.30, hue="4a5ab8", hue_mix=.26),
	"roots": dict(src="canopy.jpg", flip=False, colors=22, sat=.64, contrast=1.0, gain=.64,
			air="123026", haze=.10, floor=.30),
	"forge": dict(src="forge.png", src_dir=ARENA_SRC, flip=False, colors=28, sat=.78, contrast=.74, gain=.70,
			air="26120c", haze=.18, floor=.36),
	"court": dict(src="court.png", src_dir=ARENA_SRC, flip=False, colors=28, sat=.72, contrast=.72, gain=.68,
			air="120e24", haze=.22, floor=.35),
	"moon": dict(src="moon.png", src_dir=ARENA_SRC, flip=False, colors=28, sat=.78, contrast=.74, gain=.66,
			air="101a38", haze=.20, floor=.34),
	"vessel": dict(src="vessel.png", src_dir=ARENA_SRC, flip=False, colors=30, sat=.74, contrast=.70, gain=.64,
			air="1d2a3d", haze=.22, floor=.34),
	"abyss": dict(src="abyss.png", src_dir=ARENA_SRC, flip=False, colors=28, sat=.80, contrast=.76, gain=.72,
			air="180d29", haze=.18, floor=.34),
}


def srgb_to_lin(c: np.ndarray) -> np.ndarray:
	return np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)


def lin_to_srgb(c: np.ndarray) -> np.ndarray:
	c = np.clip(c, 0, 1)
	return np.where(c <= .0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - .055)


def downscale(img: Image.Image) -> np.ndarray:
	# Area average in linear light keeps small bright details from smearing.
	a = srgb_to_lin(np.asarray(img.convert("RGB"), dtype=np.float64) / 255)
	lin = np.stack([np.asarray(Image.fromarray(np.float32(a[..., i])).resize(SIZE, Image.Resampling.BOX))
			for i in range(3)], -1)
	return lin_to_srgb(lin)


def luma(c: np.ndarray) -> np.ndarray:
	return c[..., 0] * .299 + c[..., 1] * .587 + c[..., 2] * .114


def grade(c: np.ndarray, o: dict) -> np.ndarray:
	y = luma(c)[..., None]
	c = y + (c - y) * o["sat"]
	c = .42 + (c - .42) * o["contrast"]
	if "hue" in o:
		tint = np.array(hexrgb(o["hue"])) / 255
		c = c * (1 - o["hue_mix"]) + (luma(c)[..., None] * 1.6 * tint) * o["hue_mix"]
	c = c * o["gain"]
	air = np.array(hexrgb(o["air"])) / 255
	c = c * (1 - o["haze"]) + air * o["haze"]
	# Darken the lowest band so floor platforms keep their silhouettes.
	h = c.shape[0]
	ramp = np.clip((np.arange(h) / h - .62) / .38, 0, 1)[:, None, None]
	c = c * (1 - o["floor"] * ramp)
	return np.clip(c, 0, 1)


def blur(a: np.ndarray, radius: float) -> np.ndarray:
	if a.ndim == 3:
		return np.stack([blur(a[..., i], radius) for i in range(a.shape[2])], -1)
	# Separable Gaussian with edge padding.
	r = int(np.ceil(radius * 3))
	k = np.exp(-.5 * (np.arange(-r, r + 1) / radius) ** 2)
	k /= k.sum()
	a = np.pad(a, r, mode="edge")
	a = np.apply_along_axis(lambda v: np.convolve(v, k, "valid"), 0, a)
	return np.apply_along_axis(lambda v: np.convolve(v, k, "valid"), 1, a)


def fade(c: np.ndarray, boxes: list) -> np.ndarray:
	# Paint out decks, bridges and ledges: fill each box from its border by
	# repeated neighbour averaging, then keep only a faint ghost of the
	# original so the scene still hints at them without a lit walking edge.
	mask = np.zeros(c.shape[:2], bool)
	for x0, y0, x1, y1 in boxes:
		mask[y0:y1, x0:x1] = True
	fill = c.copy()
	fill[mask] = blur(c, 8)[mask]
	for _ in range(900):
		pad = np.pad(fill, ((1, 1), (1, 1), (0, 0)), mode="edge")
		avg = (pad[:-2, 1:-1] + pad[2:, 1:-1] + pad[1:-1, :-2] + pad[1:-1, 2:]) / 4
		fill[mask] = avg[mask]
	ghost = fill + (c - fill) * .22
	soft = np.clip(blur(mask.astype(float), 3.0) * 1.6, 0, 1)[..., None]
	return c * (1 - soft) + ghost * soft


def to_lab(c: np.ndarray) -> np.ndarray:
	lin = srgb_to_lin(c)
	m = np.array([[.4124, .3576, .1805], [.2126, .7152, .0722], [.0193, .1192, .9505]])
	xyz = lin @ m.T / np.array([.9505, 1.0, 1.089])
	f = np.where(xyz > .008856, np.cbrt(xyz), 7.787 * xyz + 16 / 116)
	return np.stack([116 * f[..., 1] - 16, 500 * (f[..., 0] - f[..., 1]), 200 * (f[..., 1] - f[..., 2])], -1)


def kmeans(points: np.ndarray, k: int, seed: int) -> np.ndarray:
	rng = np.random.default_rng(seed)
	# Seed with luminance quantiles so dark and bright ends are both kept.
	order = np.argsort(points[:, 0])
	centers = points[order[np.linspace(0, len(points) - 1, k).astype(int)]].copy()
	for _ in range(30):
		d = ((points[:, None, :] - centers[None]) ** 2).sum(-1)
		label = d.argmin(1)
		for i in range(k):
			sel = points[label == i]
			centers[i] = sel.mean(0) if len(sel) else points[rng.integers(len(points))]
	return centers


def quantize(c: np.ndarray, colors: int, seed: int) -> np.ndarray:
	h, w, _ = c.shape
	lab = to_lab(c).reshape(-1, 3)
	sample = lab[np.random.default_rng(seed).choice(len(lab), min(len(lab), 32000), replace=False)]
	centers_lab = kmeans(sample, colors, seed)
	# Palette entries in sRGB: the pixel mean of each cluster.
	d = ((lab[:, None, :] - centers_lab[None]) ** 2).sum(-1)
	label = d.argmin(1)
	flat = c.reshape(-1, 3)
	pal = np.array([flat[label == i].mean(0) if (label == i).any() else flat[0] for i in range(colors)])
	pal = np.round(pal * 255) / 255
	pal_lab = to_lab(pal)
	# Ordered dithering between the two nearest entries, only where the
	# source is a smooth gradient. Detailed areas snap to the nearest entry.
	d = ((lab[:, None, :] - pal_lab[None]) ** 2).sum(-1)
	two = np.argsort(d, 1)[:, :2]
	a, b = pal_lab[two[:, 0]], pal_lab[two[:, 1]]
	ab = b - a
	t = np.clip(((lab - a) * ab).sum(1) / np.maximum((ab * ab).sum(1), 1e-6), 0, 1)
	gap = np.sqrt((ab * ab).sum(1))
	y = luma(c)
	gy, gx = np.gradient(y)
	edge = np.hypot(gx, gy)
	local = np.maximum.reduce([np.roll(edge, s, a) for s in (-1, 0, 1) for a in (0, 1)])
	smooth = (local < .019).reshape(-1) & (gap < 13)
	th = np.tile(BAYER, (h // 4 + 1, w // 4 + 1))[:h, :w].reshape(-1)
	pick = np.where(smooth & (t > th), two[:, 1], two[:, 0])
	# The dither pattern stays only in the middle of the blend.
	pick = np.where(smooth & ((t < .22) | (t > .78)), np.where(t < .5, two[:, 0], two[:, 1]), pick)
	idx = pick.reshape(h, w)
	idx = cleanup(idx, smooth.reshape(h, w))
	return pal[idx]


def cleanup(idx: np.ndarray, smooth: np.ndarray) -> np.ndarray:
	# Outside the dithered gradients, a pixel without an equal side neighbour
	# reads as noise when enlarged. It takes the commonest colour around it.
	h, w = idx.shape
	out = idx.copy()
	for _ in range(2):
		pad = np.pad(out, 1, mode="edge")
		neigh = np.stack([pad[1 + dy:h + 1 + dy, 1 + dx:w + 1 + dx]
				for dy in (-1, 0, 1) for dx in (-1, 0, 1) if dy or dx])
		sides = neigh[[1, 3, 4, 6]]
		lonely = (sides != out[None]).all(0) & ~smooth
		for y, x in zip(*np.nonzero(lonely)):
			vals, counts = np.unique(neigh[:, y, x], return_counts=True)
			out[y, x] = vals[counts.argmax()]
	return out


def backdrop(name: str, o: dict) -> Image.Image:
	img = Image.open(o.get("src_dir", SRC) / o["src"])
	if o["flip"]:
		img = img.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
	c = grade(downscale(img), o)
	if "fade" in o:
		c = fade(c, o["fade"])
	q = quantize(c, o["colors"], seed=sum(map(ord, name)))
	return Image.fromarray(np.uint8(np.round(q * 255)))


# ---------------------------------------------------------------- tile atlases
# Layout shared with render/landscape.gd and tools/pixel_ui.py. Every slot is 30 px wide.
#   y 0..119   tiles: x = neighbour mask * 30 (N=1 E=2 S=4 W=8), y = variant * 30
#   y 120..131 tufts drawn over the 10 rows above an open top and its first 2 rows
#   y 132..163 hangings drawn under an open bottom
#   y 164..195 props: 0 lamp, 1..4 flame frames over the lamp, 5 large plant
T = 30
TUFT_Y, TUFT_H = 120, 12
HANG_Y, HANG_H = 132, 32
PROP_Y, PROP_H = 164, 32
ATLAS = (16 * T, PROP_Y + PROP_H)
CLEAR = (0, 0, 0, 0)

# Ramp: outline, deep_dark, dark, shadow, mid_dark, base, mid_light, light, rim.
# Keeps each arena's exact original hue family while giving stone and wood real
# chiseled bevels and brick-to-brick depth at 30x30.
MATERIALS = {
	"moss": dict(kind="stone",
			ramp=["101612", "1c241f", "27312a", "344036", "414e41", "4e5c4b", "5d6c56", "738266", "9aa87c"],
			grow=["182f17", "2a4e21", "46762c", "6ca23c", "add658"],
			bloom=["f2d27a", "e7a4c4", "fff4c0"],
			top="moss", hang="vines", plant=True),
	"totem": dict(kind="stone",
			ramp=["091017", "13202b", "1c2d3a", "273d4c", "334c5b", "405c6b", "4f6e7c", "648592", "90b6bc"],
			grow=["102823", "1b4439", "2b6a55", "429072", "6bc29a"],
			bloom=["4ff0dc", "c8fff4", "2a9e9a"],
			top="tufts", hang="drips", plant=True, lamp="stone",
			flame=["1c8fb0", "3ee8ff", "c8fff8"]),
	"canopy": dict(kind="wood",
			ramp=["1a0e09", "2e1810", "452518", "5d3420", "704025", "854e2c", "9b5f36", "ba7a46", "e4aa68"],
			grow=["183016", "284f21", "43782e", "68a43e", "9ad256"],
			bloom=["e2483c", "ffd36a", "ff9a7a"],
			rope=["442d18", "6c4c2c", "9f7b4c", "d4b274"],
			top="leaves", hang="leafy", plant=False,
			lamp="paper", flame=["e0602c", "ffb347", "fff0a0"]),
	"falls": dict(kind="stone",
			ramp=["080c1c", "121834", "1d254b", "293461", "344273", "415286", "52659b", "6c82b6", "b2e8fa"],
			grow=["122a33", "1d464c", "2d6b6d", "459693", "7ed2c8"],
			bloom=["a890ff", "e8dcff", "6fe0ff"],
			crystal=["24286a", "4a44a8", "7c6be6", "b8a4ff", "f0e8ff"],
			top="wet", hang="crystals", plant=True),
	"roots": dict(kind="stone",
			ramp=["0f0c09", "1c1711", "292218", "372f21", "443b2a", "524834", "62563f", "7a6c4e", "9c8f64"],
			grow=["172f19", "274c24", "407432", "62a044", "96ca5e"],
			bloom=["f6d47e", "b8e07a", "fff4c0"],
			root=["1c110a", "362113", "54351c", "754d29", "9e6e3e"],
			top="moss", hang="roots", plant=True),
	"forge": dict(kind="stone",
			ramp=["120b09", "211512", "301f1b", "402b25", "503730", "61443c", "75544a", "926b5c", "c48c6e"],
			grow=["3b180c", "692912", "a84419", "e07224", "ffb84d"],
			bloom=["ff7a29", "ffd978", "fff4c2"],
			top="tufts", hang="drips", plant=False),
	"court": dict(kind="stone",
			ramp=["0a0814", "151226", "211c38", "2e284b", "3b345c", "4a426e", "5b5384", "746c9e", "a299cc"],
			grow=["19142b", "2a2245", "403566", "5b4d8a", "8878ba"],
			bloom=["d4485c", "f098a8", "ffe0e6"],
			top="tufts", hang="drips", plant=False),
	"moon": dict(kind="stone",
			ramp=["0a1020", "162038", "233152", "32446c", "425885", "556e9e", "6c87b8", "8eaad6", "cde4ff"],
			grow=["182848", "274270", "3d649c", "5c8dc4", "9cd4ff"],
			bloom=["8ce8ff", "e4f8ff", "ffffff"],
			crystal=["1e2c5c", "385096", "6084cc", "98c4ff", "e8f6ff"],
			top="wet", hang="crystals", plant=False),
	"vessel": dict(kind="wood",
			ramp=["170d08", "29170f", "3e2317", "543120", "693f29", "7f4e34", "966041", "b57a54", "dba378"],
			grow=["142b33", "20454f", "326670", "4b8b94", "7dc4c9"],
			bloom=["f2c879", "ffe9ad", "8be8e5"],
			rope=["3d2a18", "63472c", "947148", "c9a773"],
			top="tufts", hang="vines", plant=False),
	"abyss": dict(kind="stone",
			ramp=["0e0717", "1b0f2b", "2a1842", "3a2259", "4b2e70", "5d3c88", "734da3", "946bc4", "cca6ff"],
			grow=["241038", "3c1b5c", "5d2a8c", "8642bd", "c27aff"],
			bloom=["ff5ca8", "d896ff", "ffe0f5"],
			crystal=["2a1045", "521d80", "8536bf", "c075ff", "f2dcff"],
			top="wet", hang="crystals", plant=False),
}


def rgba(h: str, a: int = 255) -> tuple[int, int, int, int]:
	return (*hexrgb(h), a)


class Canvas:
	def __init__(self, w: int, h: int):
		self.a = np.zeros((h, w, 4), np.uint8)

	def put(self, x: int, y: int, c) -> None:
		if 0 <= y < self.a.shape[0] and 0 <= x < self.a.shape[1]:
			self.a[y, x] = rgba(c) if isinstance(c, str) else c

	def get(self, x: int, y: int) -> tuple:
		return tuple(int(v) for v in self.a[y, x])

	def rect(self, x: int, y: int, w: int, h: int, c) -> None:
		for j in range(y, y + h):
			for i in range(x, x + w):
				self.put(i, j, c)

	def line(self, x0: int, y0: int, x1: int, y1: int, c) -> None:
		dx, dy = abs(x1 - x0), abs(y1 - y0)
		sx, sy = (1 if x0 < x1 else -1), (1 if y0 < y1 else -1)
		err = dx - dy
		while True:
			self.put(x0, y0, c)
			if x0 == x1 and y0 == y1:
				break
			e2 = 2 * err
			if e2 > -dy:
				err -= dy
				x0 += sx
			if e2 < dx:
				err += dx
				y0 += sy


def draw_brick(t: Canvas, x0: int, y0: int, w: int, h: int, ramp: list[str], tone_idx: int,
		rng: random.Random, wet: bool = False) -> None:
	"""Draw one dressed chiseled stone block with wrapping across the 30 px tile width."""
	o, dd, dk, sh, mdk, base, mlt, lt, rim = ramp
	fill_col = [mdk, base, mlt][tone_idx]
	hi_col = [base, mlt, lt][tone_idx]
	lo_col = [sh, mdk, base][tone_idx]
	top_bevel = lt if tone_idx >= 1 else mlt
	bot_bevel = dk if tone_idx <= 1 else sh

	def wx(x: int) -> int:
		return x % T

	# Interior fill
	for y in range(y0 + 1, y0 + h - 1):
		for dx in range(1, w - 1):
			t.put(wx(x0 + dx), y, fill_col)

	# Soft weathered banding & stone grain inside the brick
	for dx in range(2, w - 2):
		if rng.random() < .26:
			t.put(wx(x0 + dx), y0 + 2, hi_col)
		if rng.random() < .22:
			t.put(wx(x0 + dx), y0 + h - 3, lo_col)
	# Subtle weathered pits (2-3 px horizontal micro-striations)
	for _ in range(max(1, w // 7)):
		px = rng.randrange(2, max(3, w - 3))
		py = rng.randrange(y0 + 2, max(y0 + 3, y0 + h - 2))
		pit_col = lo_col if rng.random() < .7 else hi_col
		t.put(wx(x0 + px), py, pit_col)
		if rng.random() < .55 and px + 1 < w - 2:
			t.put(wx(x0 + px + 1), py, pit_col)
			if pit_col == lo_col and py + 1 < y0 + h - 2 and rng.random() < .5:
				t.put(wx(x0 + px + 1), py + 1, hi_col)

	# Chiseled top highlight & bottom shadow bevel
	for dx in range(1, w - 1):
		# Tiny organic chips along top edge
		if dx > 2 and dx < w - 3 and rng.random() < .11:
			t.put(wx(x0 + dx), y0 + 1, fill_col)
		else:
			t.put(wx(x0 + dx), y0 + 1, top_bevel)
		if wet and dx in (2, 3, w // 2) and rng.random() < .5:
			t.put(wx(x0 + dx), y0 + 1, rim)
		t.put(wx(x0 + dx), y0 + h - 2, bot_bevel)

	# Left lit bevel & right shadow bevel
	for y in range(y0 + 2, y0 + h - 2):
		t.put(wx(x0 + 1), y, hi_col if rng.random() < .8 else fill_col)
		t.put(wx(x0 + w - 2), y, sh)

	# Bright corner catch-light on top-left chamfer
	if w >= 6:
		t.put(wx(x0 + 2), y0 + 1, lt if tone_idx < 2 else rim)

	# Deep recessed mortar lines on top and left of the brick (bottom/right belong to neighbours)
	for dx in range(w):
		t.put(wx(x0 + dx), y0, dd if (dx == 0 or dx == w - 1) else dk)
	for y in range(y0, y0 + h):
		t.put(wx(x0), y, dd if (y == y0 or y == y0 + h - 1) else dk)

	# Softly rounded brick corners (recessed corner pixels)
	t.put(wx(x0 + 1), y0 + 1, sh)
	t.put(wx(x0 + w - 1), y0 + 1, dk)
	t.put(wx(x0 + 1), y0 + h - 1, dk)


def stone_face(m: dict, variant: int, rng: random.Random) -> Canvas:
	ramp = m["ramp"]
	o, dd, dk, sh, mdk, base, mlt, lt, rim = ramp
	t = Canvas(T, T)
	t.rect(0, 0, T, T, dk)

	# Three staggered courses of unequal hand-cut stones per 30x30 tile.
	# Joint x-positions wrap cleanly across 30 px and shift per variant.
	layouts = [
		[(0, 10, [0, 14]), (10, 10, [6, 22]), (20, 10, [2, 17])],
		[(0, 10, [5, 19]), (10, 10, [0, 12, 24]), (20, 10, [8, 21])],
		[(0, 10, [3, 18]), (10, 10, [10, 25]), (20, 10, [1, 14])],
		[(0, 10, [7, 21]), (10, 10, [2, 16]), (20, 10, [11, 24])],
	]
	wet = m["top"] == "wet"
	for row_i, (y0, h, joints) in enumerate(layouts[variant]):
		n_b = len(joints)
		for bi, x0 in enumerate(joints):
			nxt = joints[(bi + 1) % n_b]
			w = (nxt - x0) % T
			if w == 0:
				w = T
			# Deterministic varied brick tones so adjacent stones differ subtly.
			tone_idx = (variant + row_i * 2 + bi) % 3
			if rng.random() < .25:
				tone_idx = rng.choice([0, 1, 2])
			draw_brick(t, x0, y0, w, h, ramp, tone_idx, rng, wet=wet)

	if variant == 2:
		# Weathered diagonal fissure cutting through two courses with a bright edge.
		cx = rng.randrange(7, 19)
		steps = [0, 0, 1, 1, 0, 1, 1, 0, -1, 0, 1, 1, 0, 1]
		for k, dx in enumerate(steps):
			cy = 2 + k
			cx = min(max(cx + dx, 3), T - 4)
			t.put(cx, cy, dd)
			if k in (3, 4, 8):
				t.put(cx - 1, cy, dk)
			if k % 2 == 0:
				t.put(cx + 1, cy, lt)
		# Small side fork off the crack
		t.put(cx - 2, 7, dk)
		t.put(cx - 3, 8, dd)
	elif variant == 3:
		accent(m, t, rng)
	return t


def accent(m: dict, t: Canvas, rng: random.Random) -> None:
	o, dd, dk, sh, mdk, base, mlt, lt, rim = m["ramp"]
	g = m["grow"]
	if "root" in m:
		# Thick gnarled ancient root weaving diagonally over the stones, with bark shadow & ridge.
		r = m["root"]
		pts = [(x, int(round(6 + x * 0.62 + np.sin(x * 0.35) * 1.6))) for x in range(T)]
		for x, y in pts:
			t.put(x, y - 2, r[0])
			t.put(x, y - 1, r[3] if (x % 4 != 0) else r[4])
			t.put(x, y, r[2])
			t.put(x, y + 1, r[1])
			t.put(x, y + 2, r[0])
			t.put(x, y + 3, dd)
		# Small offshoot twig
		for k in range(5):
			t.put(12 + k, 13 - k, r[2])
			t.put(12 + k, 12 - k, r[3])
			t.put(12 + k, 14 - k, r[0])
	elif m["hang"] == "vines":
		# Lush moss patch creeping along the mortar seam & hanging across the lower stone.
		heights = [2, 3, 5, 6, 7, 5, 4, 6, 5, 3, 2, 2, 1]
		x_start = 4
		for dx, h in enumerate(heights):
			x = x_start + dx
			y_top = 18 - h // 2
			for dy in range(h):
				col = g[3] if dy == 0 else (g[2] if dy < h - 2 else (g[1] if dy < h - 1 else g[0]))
				t.put(x, y_top + dy, col)
			t.put(x, y_top + h, dd)
		# Second smaller moss tuft tucked into upper mortar
		for x, col in [(20, g[2]), (21, g[3]), (22, g[3]), (23, g[2]), (21, g[1]), (22, g[1])]:
			t.put(x, 10 if col in (g[3], g[2]) else 11, col)
	elif "crystal" in m:
		# Water seeping from mortar + small embedded amethyst crystal glint.
		cr = m["crystal"]
		for y in range(11, 27):
			t.put(20, y, rim if y % 4 == 0 else (lt if y % 2 == 0 else mlt))
			if y in (12, 13, 18, 22):
				t.put(21, y, lt)
		# Small crystal facet emerging from the lower mortar seam
		for dx, dy, col in [
			(0, 0, cr[4]), (0, 1, cr[3]), (-1, 1, cr[2]), (1, 1, cr[2]),
			(0, 2, cr[2]), (-1, 2, cr[1]), (1, 2, cr[1]), (0, 3, cr[0]),
			(2, 2, cr[3]), (2, 3, cr[1]), (3, 3, cr[0]),
		]:
			t.put(9 + dx, 18 + dy, col)
	else:
		# Totem: recessed carved ancient temple spiral & diamond relief (chiseled in, never glowing).
		glyph = [
			"....oooooooo....",
			"..oo........oo..",
			"..o.oooooooo.o..",
			"..o.o......o.o..",
			"..o.o.oooo.o.o..",
			"..o.o.o..o.o.o..",
			"..o.o.oo...o.o..",
			"..o.o......o.o..",
			"..o.oooooooo.o..",
			"..o..........o..",
			"..oooooooooooo..",
		]
		gx, gy = 7, 11
		for j, row in enumerate(glyph):
			for i, ch in enumerate(row):
				if ch == "o":
					t.put(gx + i, gy + j, dd)
					# Bottom-right catch-light makes the carving look deeply incised.
					if i + 1 < len(row) and row[i + 1] != "o":
						t.put(gx + i + 1, gy + j, lt)
					if j + 1 < len(glyph) and glyph[j + 1][i] != "o":
						t.put(gx + i, gy + j + 1, lt)


def wood_face(m: dict, variant: int, rng: random.Random) -> Canvas:
	o, dd, dk, sh, mdk, base, mlt, lt, rim = m["ramp"]
	t = Canvas(T, T)
	t.rect(0, 0, T, T, base)

	# Three rich timber planks with beveled edges and running horizontal wood grain.
	planks = [(0, 10, 1), (10, 10, 0), (20, 10, 2)]
	for pi, (y0, h, tone) in enumerate(planks):
		fill = [mdk, base, mlt][(tone + variant) % 3]
		grain_dk = [sh, mdk, base][(tone + variant) % 3]
		grain_lt = [base, mlt, lt][(tone + variant) % 3]
		t.rect(0, y0, T, h, fill)
		# Top bevel highlight & bottom plank groove
		t.rect(0, y0, T, 1, dd)
		t.rect(0, y0 + 1, T, 1, lt if tone >= 1 else mlt)
		t.rect(0, y0 + h - 2, T, 1, sh)
		t.rect(0, y0 + h - 1, T, 1, dk)
		# Organic wood grain streaks running along the plank
		for _ in range(5):
			gy = rng.randrange(y0 + 2, y0 + h - 2)
			gx = rng.randrange(0, T)
			glen = rng.randrange(5, 13)
			gcol = grain_dk if rng.random() < .65 else grain_lt
			for k in range(glen):
				t.put((gx + k) % T, gy, gcol)

	def butt_joint(jx: int, y0: int, h: int) -> None:
		t.rect(jx, y0 + 1, 1, h - 2, dd)
		t.rect((jx + 1) % T, y0 + 2, 1, h - 4, lt)
		t.rect((jx - 1) % T, y0 + 2, 1, h - 4, sh)
		# Iron/brass bolts on either side of the joint
		for bx, by in [((jx - 3) % T, y0 + 3), ((jx - 3) % T, y0 + h - 4),
				((jx + 2) % T, y0 + 3), ((jx + 2) % T, y0 + h - 4)]:
			t.put(bx, by, o)
			t.put(bx, by - 1 if by > y0 + 2 else by, dd)
			t.put((bx + 1) % T, by, rim)

	if variant == 1:
		butt_joint(18, 0, 10)
		butt_joint(6, 20, 10)
	elif variant == 2:
		# Organic oval wood knot with swirling grain rings.
		kx, ky = 11, 14
		for dx, dy, col in [
			(-3, 0, sh), (-2, -1, dk), (-1, -1, dk), (0, -1, dk), (1, -1, dk), (2, 0, sh),
			(-2, 0, dk), (-1, 0, dd), (0, 0, dd), (1, 0, dk),
			(-2, 1, dk), (-1, 1, dk), (0, 1, sh), (1, 1, sh),
			(-1, -2, lt), (0, -2, lt), (-1, 2, mlt), (0, 2, mlt),
		]:
			t.put(kx + dx, ky + dy, col)
	elif variant == 3:
		butt_joint(9, 10, 10)
	return t


def rope_band(m: dict, t: Canvas, x: int) -> None:
	"""Woven diagonal-strand rope lashing around the ends of wooden canopy platforms."""
	o = m["ramp"][0]
	r = m["rope"]
	for y in range(2, T - 2):
		t.put(x - 1, y, o)
		t.put(x + 5, y, o)
		# Diagonal braided cord pattern across 5 pixels
		phase = y % 4
		for k in range(5):
			p = (phase + k) % 4
			col = r[3] if p == 1 and k in (1, 2) else (r[2] if p in (1, 2) else (r[1] if p == 3 else r[0]))
			t.put(x + k, y, col)
	# Rope ends tucked at top and bottom
	t.rect(x, 1, 5, 1, r[2])
	t.rect(x, T - 2, 5, 1, r[0])


def edges(m: dict, face: Canvas, mask: int, variant: int) -> Canvas:
	o, dd, dk, sh, mdk, base, mlt, lt, rim = m["ramp"]
	g = m["grow"]
	t = Canvas(T, T)
	t.a[:] = face.a
	n, e, s, w = (mask & 1) != 0, (mask & 2) != 0, (mask & 4) != 0, (mask & 8) != 0

	# Side outer edges: crisp 1 px dark outline + chiseled side bevel
	if not w:
		t.rect(0, 0, 1, T, o)
		t.rect(1, 1, 1, T - 2, lt)
		t.rect(2, 2, 1, T - 4, mlt)
		# Subtle mortar notches on left side for stone
		if m["kind"] == "stone":
			for ny in (10, 20):
				t.put(1, ny, dd)
				t.put(2, ny, dk)
	if not e:
		t.rect(T - 1, 0, 1, T, o)
		t.rect(T - 2, 1, 1, T - 2, dd)
		t.rect(T - 3, 2, 1, T - 4, dk)
		if m["kind"] == "stone":
			for ny in (10, 20):
				t.put(T - 2, ny, o)
				t.put(T - 3, ny, dd)

	# Bottom outer edge: crisp outline + 3 px underside shadow bevel
	if not s:
		t.rect(0, T - 1, T, 1, o)
		t.rect(1, T - 2, T - 2, 1, dd)
		t.rect(1, T - 3, T - 2, 1, dk)
		if m["kind"] == "stone":
			for x in range(2, T - 2):
				if (x + variant * 5) % 7 != 0:
					t.put(x, T - 4, sh)

	# Top outer edge: bright walkable rim + arena-specific turf/coping
	if not n:
		t.rect(0, 0, T, 1, rim)
		t.rect(0, 1, T, 1, lt)
		t.rect(0, 2, T, 1, mlt)
		if m["top"] == "moss":
			# Lush scalloped overhanging moss cap with highlight crest and cast shadow underneath!
			base_lip = [5, 6, 6, 4, 5, 7, 8, 6, 5, 4, 5, 6, 5, 7, 9, 8, 6, 4, 5, 6, 7, 5, 4, 6, 8, 7, 5, 4, 6, 5]
			shift = (variant * 7) % T
			drips = base_lip[shift:] + base_lip[:shift]
			for x in range(T):
				d = drips[x]
				t.put(x, 0, g[4] if (x + variant) % 3 != 0 else g[3])
				t.put(x, 1, g[4] if (x + variant) % 5 == 0 else g[3])
				t.put(x, 2, g[3] if d >= 6 else g[2])
				for y in range(3, d - 1):
					t.put(x, y, g[2] if (y < d - 2 and (x + y) % 3 != 0) else g[1])
				t.put(x, d - 1, g[0])
				# Cast shadow directly under the moss overhang makes it pop off the rock!
				t.put(x, d, dd)
				if d >= 7:
					t.put(x, d + 1, dk)
		elif m["top"] == "tufts":
			# Beveled ancient temple coping with sporadic mossy teal patches & micro-cracks.
			for x in range(T):
				if (x + variant * 4) % 11 == 0:
					t.put(x, 0, lt)
					t.put(x, 1, sh)
			for cx, cw in [((4 + variant * 6) % 22 + 2, 5), ((17 + variant * 5) % 20 + 2, 4)]:
				for dx in range(cw):
					x = min(T - 2, cx + dx)
					depth = 3 if 0 < dx < cw - 1 else 2
					t.put(x, 0, g[4] if dx == 1 else g[3])
					t.put(x, 1, g[3] if depth == 3 else g[2])
					if depth == 3:
						t.put(x, 2, g[1])
						t.put(x, 3, g[0])
						t.put(x, 4, dd)
					else:
						t.put(x, 2, g[0])
		elif m["top"] == "wet":
			# Wet glistening slate top with cyan specular shine & dripping damp edge.
			for x in range(T):
				t.put(x, 0, rim if (x + variant * 3) % 4 != 3 else lt)
				t.put(x, 1, rim if (x + variant * 5) % 6 == 0 else lt)
				if (x + variant * 7) % 9 == 2:
					t.put(x, 2, lt)
					t.put(x, 3, mlt)
		elif m["top"] == "leaves":
			# Sunlit timber rail with crisp bevel & subtle wood edge wear.
			for x in range(T):
				if (x + variant * 5) % 13 == 4:
					t.put(x, 0, lt)
					t.put(x, 1, base)
		# Keep crisp dark outline along the upper side corners
		if not w:
			t.rect(0, 1, 1, 6, o)
		if not e:
			t.rect(T - 1, 1, 1, 6, o)

	# Rope lashings on open ends of canopy wooden platforms
	if m["kind"] == "wood" and not w:
		rope_band(m, t, 4)
	if m["kind"] == "wood" and not e:
		rope_band(m, t, T - 9)

	# Chamfered outer corners for an organic hand-hewn silhouette
	if not n and not w:
		t.put(0, 0, CLEAR)
		t.put(1, 0, o)
		t.put(0, 1, o)
	if not n and not e:
		t.put(T - 1, 0, CLEAR)
		t.put(T - 2, 0, o)
		t.put(T - 1, 1, o)
	if not s and not w:
		t.put(0, T - 1, CLEAR)
		t.put(1, T - 1, o)
		t.put(0, T - 2, o)
		t.put(1, T - 2, o)
	if not s and not e:
		t.put(T - 1, T - 1, CLEAR)
		t.put(T - 2, T - 1, o)
		t.put(T - 1, T - 2, o)
		t.put(T - 2, T - 2, o)
	return t


def tufts(m: dict, rng: random.Random, i: int) -> Canvas:
	# 12 rows: 0..9 above the tile, 10..11 overlap the tile's top 2 rows.
	g, b = m["grow"], m["bloom"]
	c = Canvas(T, TUFT_H)
	kind = m["top"]
	if i % 4 == 3:
		return c
	base_y = TUFT_H - 2  # y=10 is the tile's top row

	# Multi-blade organic grass tufts with curved lit tips
	n_clusters = {"moss": 4, "tufts": 2, "wet": 1, "leaves": 2}[kind]
	for _ in range(rng.randrange(1, n_clusters + 1)):
		x = rng.randrange(3, T - 4)
		h = rng.choice([2, 3, 4, 5, 6])
		lean = rng.choice([-1, 0, 1])
		for dy in range(h):
			bx = x + (lean if dy >= h - 2 else 0)
			by = base_y - 1 - dy
			col = g[4] if dy == h - 1 else (g[3] if dy >= h - 2 else (g[2] if dy >= 1 else g[1]))
			c.put(bx, by, col)
		# Companion shorter blade next to it
		if h >= 3:
			side = -lean if lean != 0 else rng.choice([-1, 1])
			sh = max(2, h - 2)
			for dy in range(sh):
				c.put(x + side, base_y - 1 - dy, g[3] if dy == sh - 1 else g[2])
			c.put(x, base_y, g[1])

	if kind == "wet" and i % 3 == 0:
		# Faceted amethyst/cyan crystal cluster sprouting from the wet stone ledge
		cr = m["crystal"]
		x = rng.randrange(6, T - 8)
		# Main spire
		for dy, col in enumerate([cr[0], cr[1], cr[2], cr[3], cr[3], cr[4], cr[4]]):
			c.put(x, base_y - 1 - dy, col)
			if dy < 5:
				c.put(x + 1, base_y - 1 - dy, cr[1] if dy < 2 else (cr[2] if dy < 4 else cr[3]))
		# Smaller angled twin spire
		for dy, col in enumerate([cr[0], cr[1], cr[2], cr[3]]):
			c.put(x - 2, base_y - 1 - dy, col)
			if dy < 3:
				c.put(x - 1, base_y - 1 - dy, cr[2] if dy else cr[1])
		c.put(x + 2, base_y - 1, cr[1])
		c.put(x + 2, base_y - 2, cr[2])
		c.put(x + 2, base_y - 3, cr[3])

	if kind == "leaves" and i % 2 == 1:
		# Fallen leafy spray resting on the canopy planks
		x = rng.randrange(4, T - 10)
		leaf = [
			"..443...",
			".33224..",
			"2211232.",
		]
		paint(c, leaf, x, base_y - 3, {"1": g[1], "2": g[2], "3": g[3], "4": g[4]})

	if kind in ("moss", "tufts") and i % 4 == 1:
		# Delicate pixel wildflower / spirit blossom with leafy stem
		x = rng.randrange(5, T - 6)
		for dy in range(5):
			c.put(x, base_y - 1 - dy, g[1] if dy < 2 else g[2])
		c.put(x - 1, base_y - 2, g[2])
		c.put(x + 1, base_y - 3, g[3])
		# Flower head (blossom + bright center)
		c.put(x, base_y - 6, b[2])
		c.put(x - 1, base_y - 6, b[0])
		c.put(x + 1, base_y - 6, b[0])
		c.put(x, base_y - 7, b[0])
		c.put(x, base_y - 5, b[1] if kind == "moss" else b[0])
	return c


def hanging(m: dict, rng: random.Random, i: int) -> Canvas:
	c = Canvas(T, HANG_H)
	kind = m["hang"]
	g = m["grow"]
	if i % 3 == 2:
		return c
	if kind in ("vines", "leafy"):
		# Primary graceful hanging vine with paired pixel leaves
		x = rng.randrange(5, T - 6)
		length = rng.randrange(9, 28 if kind == "vines" else 22)
		for y in range(length):
			if y > 2 and y % 3 == 0:
				x += rng.choice([-1, 0, 0, 1])
			x = min(max(x, 3), T - 4)
			c.put(x, y, g[0] if y < 2 else (g[1] if y < length - 2 else g[2]))
			if y > 1 and y % 4 == 2 and y < length - 1:
				side = 1 if (y // 4) % 2 else -1
				c.put(x + side, y, g[3])
				c.put(x + side * 2, y, g[2])
				c.put(x + side, y + 1, g[2])
				c.put(x + side * 2, y + 1, g[1])
		if kind == "leafy" and i % 3 == 0 and length < HANG_H - 3:
			# Hanging tropical crimson/gold blossom tip
			c.put(x, length, m["bloom"][0])
			c.put(x - 1, length + 1, m["bloom"][0])
			c.put(x, length + 1, m["bloom"][1])
			c.put(x + 1, length + 1, m["bloom"][0])
			c.put(x, length + 2, m["bloom"][0])
		# Secondary short hanging moss tendril
		if rng.random() < .7:
			x2 = rng.randrange(3, T - 4)
			if abs(x2 - x) > 3:
				l2 = rng.randrange(4, 11)
				for y in range(l2):
					c.put(x2, y, g[1] if y < l2 - 1 else g[2])
					if y == 2:
						c.put(x2 + 1, y, g[2])
	elif kind == "roots":
		# Tapered gnarly hanging roots with bark shading & fine split rootlets
		r = m["root"]
		for n_r in range(rng.randrange(1, 3)):
			x = rng.randrange(5, T - 6)
			length = rng.randrange(10, 29)
			for y in range(length):
				if y > 3 and y % 3 == 0 and rng.random() < .45:
					x += rng.choice([-1, 1])
				x = min(max(x, 3), T - 4)
				thick = 2 if y < length // 3 else 1
				c.put(x, y, r[3] if y < length - 4 else r[2])
				if thick == 2:
					c.put(x + 1, y, r[1])
					if y < 5:
						c.put(x - 1, y, r[0])
						c.put(x + 2, y, r[0])
				elif y == length // 2 and rng.random() < .5:
					# Forking rootlet
					fx = x + rng.choice([-1, 1])
					for fy in range(y, min(HANG_H - 1, y + 5)):
						c.put(fx, fy, r[1] if fy < y + 3 else r[0])
						if fy % 2 == 1:
							fx = min(max(fx + (1 if fx > x else -1), 1), T - 2)
			c.put(x, length - 1, r[0])
	elif kind == "drips":
		# Mossy stone stalactites & hanging teal lichen wisps
		o, dd, dk, sh = m["ramp"][:4]
		for _ in range(rng.randrange(1, 3)):
			x = rng.randrange(4, T - 5)
			l = rng.randrange(4, 11)
			for y in range(l):
				c.put(x, y, g[2] if y < l - 2 else g[3])
				if y < l // 2:
					c.put(x + 1, y, g[1])
					if y < 2:
						c.put(x - 1, y, g[0])
	elif kind == "crystals":
		# Faceted hanging crystal stalactites with sharp highlights
		cr = m["crystal"]
		x = rng.randrange(5, T - 10)
		for k, length in enumerate([rng.randrange(7, 16), rng.randrange(5, 11)]):
			cx = min(T - 4, x + k * 6)
			for y in range(length):
				c.put(cx, y, cr[3] if y < length - 2 else cr[4])
				if y < length - 3:
					c.put(cx + 1, y, cr[2] if y < length - 5 else cr[1])
				if y < length - 5:
					c.put(cx - 1, y, cr[1])
				if y < 2:
					c.put(cx + 2, y, cr[0])
			c.put(cx, length, cr[4])
	return c


def paint(c: Canvas, rows: list[str], x: int, y: int, keys: dict) -> None:
	# Hand-drawn sprite rows: "." keeps the pixel, other letters map to colours.
	for j, row in enumerate(rows):
		for i, ch in enumerate(row):
			if ch in keys:
				c.put(x + i, y + j, keys[ch])


def props(m: dict) -> list[Canvas]:
	slots = [Canvas(T, PROP_H) for _ in range(6)]
	if m.get("lamp") == "stone":
		# Carved ancient stone pagoda lantern on an iron chain, with glowing window.
		o, dd, dk, sh, mdk, base, mlt, lt, rim = m["ramp"]
		lamp = slots[0]
		# Iron chain links
		for y in range(0, 6):
			lamp.put(14, y, dk if y % 2 else lt)
			lamp.put(15, y, o if y % 2 else sh)
		rows = [
			".......oooo.......",
			".....ooRRRRoo.....",
			"...ooLLLLLLSSoo...",
			".ooRRRRRRRRSSSSoo.",
			"oooooooooooooooooo",
			"..oLLwwwwwwwwSSo..",
			"..oLMwwwwwwwwSSo..",
			"..oLMwwwwwwwwDSo..",
			"..oLMwwwwwwwwDSo..",
			"..oLMwwwwwwwwDSo..",
			"..oLMwwwwwwwwDSo..",
			"..oLMwwwwwwwwDSo..",
			"..oLLwwwwwwwwSSo..",
			"oooooooooooooooooo",
			".ooRRRRRRRRSSSSoo.",
			"...ooLLLLLLSSoo...",
			".....ooMMSSoo.....",
			".......oooo.......",
		]
		paint(lamp, rows, 6, 6, {
			"o": o, "R": rim, "L": lt, "M": base, "S": sh, "D": dk, "w": "05090e",
		})
		f0, f1, f2 = m["flame"]
		shapes = [
			["...b....", "..bab...", ".baaba..", ".baccab.", "..bcca..", "..baab..", "...bb..."],
			["..b.....", ".bab....", ".baab...", ".bacca..", ".bacca..", "..baab..", "...bb..."],
			["....b...", "...bab..", "..baaba.", ".baccab.", "..acca..", "..baab..", "...bb..."],
			[".....b..", "....bab.", "...baab.", "..accab.", "..accab.", "..baab..", "...bb..."],
		]
		for k, shape in enumerate(shapes):
			paint(slots[1 + k], shape, 11, 12, {"a": f1, "b": f0, "c": f2})
	elif m.get("lamp") == "paper":
		# Ribbed warm paper lantern with wooden caps, glowing core, and hanging tassel.
		o, dd, dk, sh, mdk, base, mlt, lt, rim = m["ramp"]
		lamp = slots[0]
		for y in range(0, 5):
			lamp.put(14, y, dk)
			lamp.put(15, y, o)
		rows = [
			".....oooooooo.....",
			"....ooRRRRSSoo....",
			"..oopPPPPPPPPpoo..",
			".opPPPhhhhhhPPPpo.",
			".okkkkkkkkkkkkkko.",
			"opPPhhhhhhhhhhPPpo",
			"opPPhhhhhhhhhhPPpo",
			".okkkkkkkkkkkkkko.",
			"opPPhhhhhhhhhhPPpo",
			"opPPhhhhhhhhhhPPpo",
			".okkkkkkkkkkkkkko.",
			".opPPPhhhhhhPPPpo.",
			"..oopPPPPPPPPpoo..",
			"....ooRRRRSSoo....",
			".....oooooooo.....",
			".......oDDoo......",
			"........qqq.......",
			"........qfq.......",
			"........qqq.......",
			".........q........",
		]
		f0, f1, f2 = m["flame"]
		paint(lamp, rows, 6, 5, {
			"o": o, "R": lt, "S": sh, "D": dk, "p": "a8562e", "P": "df9450",
			"h": f1, "k": "b56836", "q": "c63824", "f": f0,
		})
		shapes = [
			["..hhhh..", ".hcccch.", "hcccccc.", ".hcccch.", "..hhhh.."],
			[".hhhh...", "hcccch..", "hcccccch", ".hcccch.", "..hhhh.."],
			["...hhhh.", "..hcccch", "hcccccch", "..hcccch", "..hhhh.."],
			["..hhhh..", ".hcccch.", ".cccccch", ".hcccch.", "..hhhh.."],
		]
		for k, shape in enumerate(shapes):
			paint(slots[1 + k], shape, 11, 10 if k % 2 else 11, {"h": f1, "c": f2})

	if m["plant"]:
		# Lush serrated jungle fern with 5-shade fronds, dark base, and delicate buds.
		g, b = m["grow"], m["bloom"]
		p = slots[5]
		fronds = [
			[(14, 31), (13, 29), (11, 27), (9, 25), (7, 24), (5, 23), (3, 23)],
			[(15, 31), (16, 29), (18, 27), (20, 25), (22, 24), (24, 23), (26, 23)],
			[(14, 31), (13, 28), (12, 25), (10, 22), (8, 20), (6, 18), (5, 17)],
			[(15, 31), (16, 28), (17, 25), (19, 22), (21, 20), (23, 18), (24, 17)],
			[(14, 31), (14, 27), (14, 24), (13, 21), (13, 18), (12, 16)],
			[(15, 31), (15, 27), (16, 24), (16, 21), (17, 18), (17, 16)],
		]
		for fi, frond in enumerate(fronds):
			for k in range(len(frond) - 1):
				x0, y0 = frond[k]
				x1, y1 = frond[k + 1]
				col = g[1] if k == 0 else (g[2] if k < 3 else g[3])
				p.line(x0, y0, x1, y1, col)
				# Leaflets branching off the frond stem
				if k >= 1:
					side = -1 if fi % 2 == 0 else 1
					p.put(x1, y1 - 1, g[4] if k >= 3 else g[3])
					p.put(x1 + side, y1, g[2])
					p.put(x1, y1 + 1, g[0])
		# Root shadow cluster
		p.rect(12, 30, 6, 2, g[0])
		p.rect(13, 29, 4, 1, g[1])
		# Three glowing/blooming flower buds
		for bx, by in [(11, 15), (18, 15), (15, 19)]:
			p.put(bx, by, b[0])
			p.put(bx - 1, by, b[0])
			p.put(bx + 1, by, b[0])
			p.put(bx, by - 1, b[2])
			p.put(bx, by + 1, b[1])
	return slots


def atlas(name: str) -> Image.Image:
	m = MATERIALS[name]
	rng = random.Random(name)
	out = Canvas(*ATLAS)
	draw = wood_face if m["kind"] == "wood" else stone_face
	faces = [draw(m, v, rng) for v in range(4)]
	for v, face in enumerate(faces):
		for mask in range(16):
			out.a[v * T:(v + 1) * T, mask * T:(mask + 1) * T] = edges(m, face, mask, v).a
	for i in range(16):
		out.a[TUFT_Y:TUFT_Y + TUFT_H, i * T:(i + 1) * T] = tufts(m, rng, i).a
		out.a[HANG_Y:HANG_Y + HANG_H, i * T:(i + 1) * T] = hanging(m, rng, i).a
	for i, slot in enumerate(props(m)):
		out.a[PROP_Y:PROP_Y + PROP_H, i * T:(i + 1) * T] = slot.a
	return Image.fromarray(out.a, "RGBA")


def main() -> int:
	ap = argparse.ArgumentParser()
	ap.add_argument("--preview", type=Path, help="also write 2x previews here")
	ap.add_argument("--only", nargs="*", default=list(BACKDROPS))
	ap.add_argument("--skip-bg", action="store_true")
	args = ap.parse_args()
	BG_OUT.mkdir(parents=True, exist_ok=True)
	for name in args.only:
		sheet = atlas(name)
		sheet.save(TEX_OUT / f"{name}.png", optimize=True)
		print(f"tex/{name}.png {sheet.size}")
		if args.preview:
			args.preview.mkdir(parents=True, exist_ok=True)
			sheet.resize((sheet.width * 2, sheet.height * 2), Image.Resampling.NEAREST).save(args.preview / f"tex-{name}.png")
		if args.skip_bg:
			continue
		out = backdrop(name, BACKDROPS[name])
		out.save(BG_OUT / f"{name}.png", optimize=True)
		colors = len(np.unique(np.asarray(out).reshape(-1, 3), axis=0))
		print(f"bg_px/{name}.png {out.size} {colors} cores")
		if args.preview:
			args.preview.mkdir(parents=True, exist_ok=True)
			out.resize((out.width * 2, out.height * 2), Image.Resampling.NEAREST).save(args.preview / f"bg-{name}.png")
	return 0


if __name__ == "__main__":
	sys.exit(main())
