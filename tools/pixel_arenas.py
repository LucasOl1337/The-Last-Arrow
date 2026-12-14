#!/usr/bin/env python3
"""Bake the pixel art of the five forest arenas. The ice fortress has its own: tools/pixel_ice.py.

Backgrounds: game/art/bg/*.jpg -> game/art/bg_px/<map>.png (486x276, 3 px of
wrap margin around the 480x270 world). Each map gets a graded, low-contrast
palette, ordered dithering only on smooth gradients and orphan-pixel cleanup.

Tiles and decoration: game/art/tex/<map>.png, one atlas per arena that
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
	"moss": dict(src="ruins.jpg", flip=False, colors=22, sat=.70, contrast=.72, gain=.74,
			air="1c3a36", haze=.20, floor=.35),
	"totem": dict(src="templo.jpg", flip=False, colors=22, sat=.66, contrast=.70, gain=.70,
			air="0f2a3a", haze=.22, floor=.30),
	"canopy": dict(src="copas.jpg", flip=False, colors=26, sat=.74, contrast=.68, gain=.74,
			air="4a2a30", haze=.18, floor=.32, fade=[
				(398, 104, 568, 128),  # deck between the rope bridges
				(224, 120, 404, 184), (560, 120, 744, 184),  # rope bridges
				(56, 146, 240, 178), (728, 146, 908, 178),  # upper side ledges
				(112, 282, 304, 314), (376, 282, 592, 316), (656, 282, 856, 314),  # middle ledges
				(112, 374, 848, 426),  # long plank bridge
			]),
	"falls": dict(src="templo.jpg", flip=True, colors=20, sat=.60, contrast=.68, gain=.70,
			air="1a2250", haze=.30, floor=.30, hue="4a5ab8", hue_mix=.26),
	"roots": dict(src="canopy.jpg", flip=False, colors=16, sat=.64, contrast=1.0, gain=.64,
			air="123026", haze=.10, floor=.30),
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
	sample = lab[np.random.default_rng(seed).choice(len(lab), min(len(lab), 24000), replace=False)]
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
	smooth = (local < .028).reshape(-1) & (gap < 14)
	th = np.tile(BAYER, (h // 4 + 1, w // 4 + 1))[:h, :w].reshape(-1)
	pick = np.where(smooth & (t > th), two[:, 1], two[:, 0])
	# The dither pattern stays only in the middle of the blend.
	pick = np.where(smooth & ((t < .2) | (t > .8)), np.where(t < .5, two[:, 0], two[:, 1]), pick)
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
	img = Image.open(SRC / o["src"])
	if o["flip"]:
		img = img.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
	c = grade(downscale(img), o)
	if "fade" in o:
		c = fade(c, o["fade"])
	q = quantize(c, o["colors"], seed=sum(map(ord, name)))
	return Image.fromarray(np.uint8(np.round(q * 255)))


# ---------------------------------------------------------------- tile atlases
# Layout shared with render/landscape.gd. Every slot is 15 px wide.
#   y 0..59   tiles: x = neighbour mask * 15 (N=1 E=2 S=4 W=8), y = variant * 15
#   y 60..65  tufts drawn over the 5 rows above an open top and its first row
#   y 66..81  hangings drawn under an open bottom
#   y 82..97  props: 0 lamp, 1..4 flame frames over the lamp, 5 large plant
T = 15
ATLAS = (16 * T, 98)
TUFT_Y, HANG_Y, PROP_Y = 60, 66, 82
CLEAR = (0, 0, 0, 0)

# Ramp: outline, dark, shadow, base, light, rim. Then growth and accents.
MATERIALS = {
	"moss": dict(kind="stone", ramp=["121814", "232c26", "343f36", "4a5647", "63705a", "8f9a72"],
			grow=["1f3a1d", "3a6428", "629437", "a8d052"], bloom=["f2d27a", "e7a4c4", "fff4c0"],
			top="moss", hang="vines", plant=True),
	"totem": dict(kind="stone", ramp=["0a1118", "182733", "273c4a", "3a5462", "53717c", "86aab0"],
			grow=["14322b", "215545", "357e62", "5fae86"], bloom=["4ff0dc", "c8fff4", "2a9e9a"],
			top="tufts", hang="drips", plant=True, lamp="stone",
			flame=["1c8fb0", "3ee8ff", "c8fff8"]),
	"canopy": dict(kind="wood", ramp=["1c100b", "3a2016", "5c3420", "7e4829", "a6663a", "dc9e5e"],
			grow=["1e3a1b", "34662a", "589836", "90c64c"], bloom=["e2483c", "ffd36a", "ff9a7a"],
			rope=["5e4226", "9a7646", "c8a468"], top="leaves", hang="leafy", plant=False,
			lamp="paper", flame=["e0602c", "ffb347", "fff0a0"]),
	"falls": dict(kind="stone", ramp=["0a0e20", "182042", "27325c", "3a4878", "566a9e", "a6e2f6"],
			grow=["17343e", "24585c", "377e7e", "72c2ba"], bloom=["a890ff", "e8dcff", "6fe0ff"],
			crystal=["2a2f7a", "6a5ad8", "a890ff", "e8dcff"], top="wet", hang="crystals", plant=True),
	"roots": dict(kind="stone", ramp=["110e0a", "221d15", "352d20", "4a412f", "655a40", "8a7e57"],
			grow=["1d3a20", "335f2e", "56923c", "8ec058"], bloom=["f6d47e", "b8e07a", "fff4c0"],
			root=["24160d", "452b18", "6a4424", "946638"], top="moss", hang="roots", plant=True),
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


def stone_face(m: dict, variant: int, rng) -> Canvas:
	o, dk, sh, base, lt, rim = m["ramp"]
	t = Canvas(T, T)
	t.rect(0, 0, T, T, base)
	# Two courses of blocks. Odd variants move the joints so long platforms
	# do not repeat every 15 px.
	top_joint, low_joint = (14, 6) if variant % 2 == 0 else (8, 2)
	t.rect(0, 7, T, 1, sh)
	t.rect(top_joint, 0, 1, 7, sh)
	t.rect(low_joint, 8, 1, 7, sh)
	for x in range(T):
		if x not in (low_joint, low_joint - 1) and (x + variant) % 6 != 4:
			t.put(x, 8, lt)
	t.put((top_joint + 1) % T, 0, lt)
	for _ in range(3):
		t.put(rng.randrange(1, 13), rng.choice([2, 3, 4, 5, 10, 11, 12]), sh)
	t.put(rng.randrange(1, 12), rng.choice([3, 11]), lt)
	if variant == 2:
		# A short crack down from the top course.
		x = rng.randrange(3, 9)
		for y, dx in zip(range(1, 7), [0, 0, 1, 1, 0, 1]):
			x += dx
			t.put(x, y, dk)
			if y == 3:
				t.put(x - 1, y, dk)
		t.put(x + 1, 6, lt)
	elif variant == 3:
		accent(m, t)
	return t


def accent(m: dict, t: Canvas) -> None:
	o, dk, sh, base, lt, rim = m["ramp"]
	g = m["grow"]
	if "root" in m:
		r = m["root"]
		pts = [(0, 4), (1, 4), (2, 5), (3, 5), (4, 6), (5, 6), (6, 7), (7, 8), (8, 9), (9, 9), (10, 10),
				(11, 10), (12, 11), (13, 11), (14, 12)]
		for x, y in pts:
			t.put(x, y, r[2])
			t.put(x, y + 1, r[1])
		for x, y in pts[2:10:3]:
			t.put(x, y - 1, r[3])
	elif m["hang"] == "vines":
		# Moss creeping over the lower blocks.
		for x, h in zip(range(2, 9), [1, 2, 3, 2, 2, 1, 1]):
			for y in range(T - 2 - h, T - 2):
				t.put(x, y, g[1] if y > T - 2 - h else g[2])
		t.put(4, 9, g[1])
	elif "crystal" in m:
		# Water seeping from the mortar.
		for y in range(8, 14):
			t.put(10, y, lt if y % 3 else rim)
		t.put(11, 9, lt)
	else:
		# Carved spiral, never glowing: the background keeps the bright runes.
		for x, y in [(4, 2), (5, 2), (6, 2), (7, 2), (8, 3), (8, 4), (7, 5), (6, 5), (5, 4), (6, 4)]:
			t.put(x, y, dk)
		for x, y in [(4, 3), (9, 4), (8, 5)]:
			t.put(x, y, lt)


def wood_face(m: dict, variant: int, rng) -> Canvas:
	o, dk, sh, base, lt, rim = m["ramp"]
	t = Canvas(T, T)
	t.rect(0, 0, T, T, base)
	# Two long planks. Grain runs along them; joints and nails are rare.
	for top in (0, 7):
		t.rect(0, top + 6, T, 1, dk)
		t.rect(0, top, T, 1, lt)
	t.rect(0, 14, T, 1, dk)
	for _ in range(4):
		y = rng.choice([2, 3, 4, 9, 10, 11])
		x = rng.randrange(0, 11)
		for i in range(rng.randrange(3, 6)):
			if t.get(x + i, y)[:3] == hexrgb(base):
				t.put(x + i, y, sh)
	if variant == 1:
		# Butt joint on the upper plank, nailed on both sides.
		t.rect(9, 0, 1, 6, dk)
		t.put(8, 2, rim)
		t.put(10, 3, rim)
	elif variant == 2:
		# Knot.
		t.rect(5, 3, 2, 2, dk)
		t.put(4, 3, sh)
		t.put(7, 4, sh)
		t.put(5, 2, lt)
	elif variant == 3:
		t.rect(3, 7, 1, 7, dk)
		t.put(2, 10, rim)
		t.put(4, 9, rim)
	return t


def edges(m: dict, face: Canvas, mask: int, variant: int) -> Canvas:
	o, dk, sh, base, lt, rim = m["ramp"]
	g = m["grow"]
	t = Canvas(T, T)
	t.a[:] = face.a
	n, e, s, w = (mask & 1) != 0, (mask & 2) != 0, (mask & 4) != 0, (mask & 8) != 0
	if not w:
		t.rect(0, 0, 1, T, o)
		t.rect(1, 1, 1, T - 2, lt)
	if not e:
		t.rect(14, 0, 1, T, o)
		t.rect(13, 1, 1, T - 2, dk)
	if not s:
		t.rect(0, 14, T, 1, o)
		t.rect(1, 13, T - 2, 1, dk)
		if m["kind"] == "stone":
			t.rect(1, 12, T - 2, 1, sh)
	if not n:
		t.rect(0, 0, T, 1, rim)
		t.rect(0, 1, T, 1, lt)
		if m["top"] == "moss":
			# Moss cap: bright 1 px edge, then a ragged lower lip.
			t.rect(0, 0, T, 1, g[3])
			t.rect(0, 1, T, 1, g[2])
			lip = [3, 3, 2, 3, 4, 3, 2, 3, 3, 5, 3, 2, 3, 4, 3]
			drips = lip[variant * 4:] + lip[:variant * 4]
			for x in range(T):
				for y in range(2, drips[x]):
					t.put(x, y, g[1])
				if drips[x] > 3:
					t.put(x, drips[x] - 1, g[0])
		elif m["top"] == "tufts":
			for x in (3, 4, 5, 10, 11):
				t.put(x, 1, g[2])
			t.put(4, 2, g[1])
		elif m["top"] == "wet":
			for x in (2, 7, 12):
				t.put(x, 1, rim)
		if not w:
			t.rect(0, 1, 1, 3, o)
		if not e:
			t.rect(14, 1, 1, 3, o)
	if m["kind"] == "wood" and not w:
		rope_band(m, t, 2)
	if m["kind"] == "wood" and not e:
		rope_band(m, t, 10)
	# Rounded outer corners.
	if not n and not w:
		t.put(0, 0, CLEAR)
	if not n and not e:
		t.put(14, 0, CLEAR)
	if not s and not w:
		t.put(0, 14, CLEAR)
	if not s and not e:
		t.put(14, 14, CLEAR)
	return t


def rope_band(m: dict, t: Canvas, x: int) -> None:
	r = m["rope"]
	for y in range(1, 14):
		t.put(x, y, r[2] if y % 3 else r[1])
		t.put(x + 1, y, r[1] if y % 3 else r[0])
		t.put(x + 2, y, r[0])


def tufts(m: dict, rng, i: int) -> Canvas:
	# 6 rows: 0..4 above the tile, 5 is the tile's first row.
	g, b = m["grow"], m["bloom"]
	c = Canvas(T, 6)
	kind = m["top"]
	if i % 4 == 3:
		return c
	blades = {"moss": 4, "tufts": 2, "wet": 1, "leaves": 1}[kind]
	for _ in range(rng.randrange(1, blades + 1)):
		x = rng.randrange(1, 14)
		h = rng.choice([1, 1, 2, 2, 3])
		for y in range(5 - h, 5):
			c.put(x, y, g[2] if y > 5 - h else g[3])
		if h > 1 and rng.random() < .5:
			c.put(x + rng.choice([-1, 1]), 4, g[2])
	if kind == "wet" and i % 3 == 0:
		# A small crystal cluster on the ledge.
		cr = m["crystal"]
		x = rng.randrange(3, 11)
		for y, col in enumerate([cr[3], cr[2], cr[2], cr[1]]):
			c.put(x, 1 + y, col)
		c.put(x + 1, 3, cr[1])
		c.put(x + 1, 4, cr[0])
		c.put(x - 1, 4, cr[1])
	if kind == "leaves" and i % 3 == 1:
		x = rng.randrange(2, 11)
		for dx, dy, col in [(0, 4, g[1]), (1, 3, g[2]), (2, 3, g[3]), (3, 4, g[2]), (1, 4, g[1]), (2, 4, g[2])]:
			c.put(x + dx, dy, col)
	if kind in ("moss", "tufts") and i % 5 == 1:
		x = rng.randrange(2, 12)
		c.put(x, 4, g[1])
		c.put(x, 3, g[1])
		c.put(x, 2, b[0])
		c.put(x + 1, 2, b[2] if kind == "moss" else b[1])
		if kind == "moss":
			c.put(x - 1, 2, b[0])
			c.put(x, 1, b[0])
	return c


def hanging(m: dict, rng, i: int) -> Canvas:
	c = Canvas(T, 16)
	kind = m["hang"]
	g = m["grow"]
	if i % 3 == 2:
		return c
	if kind in ("vines", "leafy"):
		x = rng.randrange(2, 13)
		length = rng.randrange(4, 15 if kind == "vines" else 11)
		for y in range(length):
			x += rng.choice([0, 0, 0, 1, -1]) if y > 1 else 0
			x = min(max(x, 1), 13)
			c.put(x, y, g[1] if y < length - 1 else g[2])
			if y % 3 == 2:
				side = 1 if (y // 3) % 2 else -1
				c.put(x + side, y, g[2])
				c.put(x + side, y + 1, g[1])
		if kind == "leafy" and i % 4 == 0:
			c.put(x, length, m["bloom"][0])
			c.put(x, length + 1, m["bloom"][0])
		if rng.random() < .6:
			x2 = rng.randrange(1, 14)
			for y in range(rng.randrange(1, 4)):
				c.put(x2, y, g[0])
	elif kind == "roots":
		r = m["root"]
		for _ in range(rng.randrange(1, 3)):
			x = rng.randrange(2, 13)
			length = rng.randrange(4, 15)
			for y in range(length):
				if y > 1 and rng.random() < .3:
					x += rng.choice([-1, 1])
				x = min(max(x, 1), 13)
				c.put(x, y, r[2] if y < length - 2 else r[1])
				if y < 3:
					c.put(x + 1, y, r[1])
			c.put(x, length - 1, r[0])
	elif kind == "drips":
		for _ in range(rng.randrange(1, 3)):
			x = rng.randrange(1, 14)
			for y in range(rng.randrange(1, 5)):
				c.put(x, y, g[1] if y else g[2])
	elif kind == "crystals":
		cr = m["crystal"]
		x = rng.randrange(2, 11)
		for k, length in enumerate([rng.randrange(3, 8), rng.randrange(2, 5)]):
			cx = x + k * 3
			for y in range(length):
				c.put(cx, y, cr[2] if y < length - 1 else cr[3])
				if y < length - 2:
					c.put(cx + 1, y, cr[1])
			c.put(cx - 1, 0, cr[0])
	return c


def paint(c: Canvas, rows: list[str], x: int, y: int, keys: dict) -> None:
	# Hand-drawn sprite rows: "." keeps the pixel, other letters map to colours.
	for j, row in enumerate(rows):
		for i, ch in enumerate(row):
			if ch in keys:
				c.put(x + i, y + j, keys[ch])


def props(m: dict) -> list[Canvas]:
	slots = [Canvas(T, 16) for _ in range(6)]
	if m.get("lamp") == "stone":
		# Carved stone lantern on a chain, with an open window for the flame.
		o, dk, sh, base, lt, rim = m["ramp"]
		lamp = slots[0]
		for y in range(0, 3):
			lamp.put(7, y, dk if y % 2 else lt)
		rows = ["....ooo....", "..oRRRRRo..", ".ooooooooo.", "..oLwwwSo..", "..oLwwwSo..",
				"..oLwwwSo..", "..oLwwwSo..", ".ooooooooo.", "..oRRRRRo..", "....oSo...."]
		paint(lamp, rows, 2, 3, {"o": o, "R": lt, "L": base, "S": sh, "w": "05080c"})
		f0, f1, f2 = m["flame"]
		shapes = [["..b..", ".bab.", ".aca.", ".bab."], [".b...", ".ab..", ".acb.", ".bab."],
				["..b..", "..ab.", ".aca.", ".bab."], ["...b.", "..ba.", ".bca.", ".bab."]]
		for k, shape in enumerate(shapes):
			paint(slots[1 + k], shape, 5, 6, {"a": f1, "b": f0, "c": f2})
	elif m.get("lamp") == "paper":
		# Paper lantern; the flame frames only relight its inside.
		o, dk, sh, base, lt, rim = m["ramp"]
		lamp = slots[0]
		for y in range(0, 3):
			lamp.put(7, y, dk)
		rows = ["...ooooo...", "..pPPPPPp..", ".pPPhhhPPp.", ".kkkkkkkkk.", ".pPhhhhhPp.",
				".kkkkkkkkk.", ".pPPhhhPPp.", "..pPPPPPp..", "...ooooo...", ".....r.....", ".....q....."]
		f0, f1, f2 = m["flame"]
		paint(lamp, rows, 2, 3, {"o": o, "p": "b8683a", "P": "e09a58", "h": f1, "k": "c07a44",
				"r": dk, "q": f0})
		shapes = [[".hh.", "hcch", ".hh."], ["hh..", "hcch", ".hhh"], [".hch", "hhch", ".hh."],
				["..hh", "hcch", "hh.."]]
		for k, shape in enumerate(shapes):
			paint(slots[1 + k], shape, 5, 5 if k % 2 else 6, {"h": f1, "c": f2})
	if m["plant"]:
		g, b = m["grow"], m["bloom"]
		p = slots[5]
		# A fern rooted on the bottom row, with three buds.
		fronds = [[(7, 15), (6, 14), (5, 13), (4, 12), (3, 11), (2, 11)],
				[(7, 15), (8, 14), (9, 13), (10, 12), (11, 11), (12, 11)],
				[(7, 15), (7, 14), (6, 13), (6, 12), (6, 11), (5, 10), (5, 9)],
				[(7, 15), (8, 13), (8, 12), (9, 11), (9, 10), (10, 9)]]
		for frond in fronds:
			for k, (x, y) in enumerate(frond):
				p.put(x, y, g[1] if k < 2 else g[2])
				if k % 2 == 1 and k > 1:
					p.put(x, y - 1, g[3])
		for x, y in [(5, 8), (10, 8), (7, 10)]:
			p.put(x, y, b[0])
			p.put(x, y - 1, b[1])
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
		out.a[TUFT_Y:TUFT_Y + 6, i * T:(i + 1) * T] = tufts(m, rng, i).a
		out.a[HANG_Y:HANG_Y + 16, i * T:(i + 1) * T] = hanging(m, rng, i).a
	for i, slot in enumerate(props(m)):
		out.a[PROP_Y:PROP_Y + 16, i * T:(i + 1) * T] = slot.a
	img = Image.fromarray(out.a, "RGBA")
	return img.resize((img.width * 2, img.height * 2), Image.Resampling.NEAREST)


def main() -> int:
	ap = argparse.ArgumentParser()
	ap.add_argument("--preview", type=Path, help="also write 4x previews here")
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
			sheet.resize((sheet.width * 4, sheet.height * 4), Image.Resampling.NEAREST).save(args.preview / f"tex-{name}.png")
		if args.skip_bg:
			continue
		out = backdrop(name, BACKDROPS[name])
		out.save(BG_OUT / f"{name}.png", optimize=True)
		colors = len(np.unique(np.asarray(out).reshape(-1, 3), axis=0))
		print(f"bg_px/{name}.png {out.size} {colors} cores")
		if args.preview:
			args.preview.mkdir(parents=True, exist_ok=True)
			out.resize((out.width * 4, out.height * 4), Image.Resampling.NEAREST).save(args.preview / f"bg-{name}.png")
	return 0


if __name__ == "__main__":
	sys.exit(main())
