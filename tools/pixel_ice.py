#!/usr/bin/env python3
"""Bake the pixel art of the ice fortress, the arena with seven layouts.

For every ice layout in game/sim/maps.gd this writes, in game/art/ice/:
  <id>_bg.png      backdrop, 972x552 (6 px of margin around the 960x540 world)
  <id>_blocks.png  stone and smooth ice on the 960x540 grid, transparent elsewhere
  <id>_cracks.png  only the cracked ice, drawn per intact cell by the game
and the menu pictures game/art/ui/px/map_ice.png and card_ice.png.

The blocks are cut from tools/ice_src/blocos.png, a painted fortress whose
platforms follow LAYOUT_A below: every cell takes a painted cell with the same
material and the same open sides, as in the approved previews, then the
whole layer is reduced to 15 px per tile with a short palette. Backdrops are
the painted scenes in tools/ice_src, reduced and limited to 40 colours.

Run from the repository root: python3 tools/pixel_ice.py
Needs Pillow and NumPy. The output is deterministic.
"""
from __future__ import annotations

import hashlib
import re
from pathlib import Path

import numpy as np
from PIL import Image, ImageEnhance

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "tools/ice_src"
OUT = ROOT / "game/art/ice"
UI = ROOT / "game/art/ui/px"
COLS, ROWS, T, MARGIN = 32, 18, 30, 6
GRID = (COLS * T, ROWS * T)
BACK = (GRID[0] + 2 * MARGIN, GRID[1] + 2 * MARGIN)
BACK_COLORS = 48
BLOCK_COLORS = 56
## The menu shows this layout for the whole arena.
CARD = "ice_hall"
THUMB = 3
THUMB_ROWS = (16, 172)
BACKDROPS = {
	"ice_hall": "hall.jpg", "ice_cave": "cave.jpg", "ice_chapel": "chapel.jpg", "ice_wall": "wall.jpg",
	"ice_mine": "mine.jpg", "ice_night": "night.jpg", "ice_storm": "storm.jpg",
}
## Layout painted in blocos.png, cell for cell.
LAYOUT_A = [
	"##########............##########",
	"##............................##",
	"##............................##",
	"##...####..............####...##",
	"##............................##",
	"##.......==============.......##",
	"##............................##",
	"................................",
	"................................",
	"#####.....############.....#####",
	"##........x..........x........##",
	"##........x..........x........##",
	"##..###...############...###..##",
	"##............................##",
	"##............................##",
	"##............................##",
	"#############xxxxxx#############",
	"##############....##############",
]
## Snow caps above open tops and icicles below open bottoms reach this far
## out of the cell, in tiles.
OVERHANG = .8


def layouts() -> dict[str, list[str]]:
	text = (ROOT / "game/sim/maps.gd").read_text()
	block = text[text.index("const LAYOUTS"):text.index("const STARTS")]
	found = {}
	for name, body in re.findall(r'"(ice_\w+)": \[(.*?)\]', block, re.S):
		rows = re.findall(r'"([.#=x]+)"', body)
		assert len(rows) == ROWS and all(len(r) == COLS for r in rows), name
		found[name] = rows
	return found


class Painter:
	def __init__(self) -> None:
		self.orig = Image.open(SRC / "blocos.png").convert("RGB")
		self.w, self.h = self.orig.size
		lum = np.asarray(self.orig.convert("L")).astype(int)
		mask = np.asarray(Image.open(SRC / "mascara.png").convert("L")) > 0
		# Only the bright snow and ice of the overhangs, never the backdrop.
		self.overhang = Image.fromarray(((mask & (lum > 105)) * 255).astype("uint8"))
		self.tw, self.th = self.w / COLS, self.h / ROWS
		self.lib: dict[tuple, list] = {}
		for y in range(ROWS):
			for x in range(COLS):
				if LAYOUT_A[y][x] != ".":
					self.lib.setdefault(self.key(LAYOUT_A, x, y), []).append((x, y))

	@staticmethod
	def key(rows: list[str], x: int, y: int) -> tuple:
		def empty(dx: int, dy: int) -> bool:
			if not 0 <= y + dy < ROWS:
				return False
			return rows[(y + dy) % ROWS][(x + dx) % COLS] == "."
		return rows[y][x], empty(0, -1), empty(0, 1), empty(-1, 0), empty(1, 0)

	def pick(self, k: tuple, x: int, y: int) -> tuple[int, int]:
		c, top, bottom, left, right = k
		for cand in [k, (c, top, bottom, False, False), (c, top, bottom, left, False), (c, top, bottom, False, right)]:
			if cand in self.lib:
				found = self.lib[cand]
				break
		else:
			found = [p for kk, v in self.lib.items() if kk[0] == c and kk[1] == top for p in v] \
				or [p for kk, v in self.lib.items() if kk[0] == c for p in v]
		h = int(hashlib.md5(f"{x},{y}".encode()).hexdigest(), 16)
		return found[h % len(found)]

	def box(self, x: int, y: int, up=0.0, down=0.0) -> tuple[int, int, int, int]:
		return (round(x * self.tw), round((y - up) * self.th), round((x + 1) * self.tw), round((y + 1 + down) * self.th))

	def layer(self, rows: list[str], cells) -> Image.Image:
		"""Paint the chosen cells of a layout at source size, transparent elsewhere."""
		out = Image.new("RGBA", (self.w, self.h), (0, 0, 0, 0))
		for full in (False, True):
			for y in range(ROWS):
				for x in range(COLS):
					if rows[y][x] == "." or not cells(rows[y][x]):
						continue
					k = self.key(rows, x, y)
					sx, sy = self.pick(k, x, y)
					if not full:
						up = OVERHANG if k[1] else 0
						down = OVERHANG if k[2] else 0
						sb, db = self.box(sx, sy, up, down), self.box(x, y, up, down)
						if sb[1] < 0 or sb[3] > self.h:
							sb, db = self.box(sx, sy), self.box(x, y)
						region, mask = self.orig.crop(sb), self.overhang.crop(sb)
					else:
						sb, db = self.box(sx, sy), self.box(x, y)
						region, mask = self.orig.crop(sb), None
					size = (db[2] - db[0], db[3] - db[1])
					if region.size != size:
						region = region.resize(size)
						mask = mask.resize(size) if mask else None
					# Overhangs that cross the top or bottom edge wrap like the world.
					for dy in (-self.h, 0, self.h):
						out.paste(region, (db[0], db[1] + dy), mask)
		return out


def reduce_layer(image: Image.Image) -> Image.Image:
	"""Source-size layer to 30 px tiles: area average, hard alpha, short palette."""
	small = image.convert("RGBa").resize(GRID, Image.Resampling.BOX).convert("RGBA")
	arr = np.asarray(small).copy()
	mask = arr[..., 3] >= 112
	arr[..., 3] = np.where(mask, 255, 0)
	if mask.any():
		# Quantize only opaque pixels so transparent background never steals palette entries.
		opaque = arr[mask, :3]
		strip = Image.fromarray(opaque.reshape(1, -1, 3), "RGB")
		quant = strip.quantize(BLOCK_COLORS, method=Image.Quantize.MEDIANCUT,
				dither=Image.Dither.NONE).convert("RGB")
		arr[mask, :3] = np.asarray(quant).reshape(-1, 3)
	arr[~mask, :3] = 0
	return Image.fromarray(arr, "RGBA")


def backdrop(name: str) -> Image.Image:
	img = Image.open(SRC / name).convert("RGB")
	w, h = img.size
	ch = round(w * BACK[1] / BACK[0])
	if ch <= h:
		img = img.crop((0, (h - ch) // 2, w, (h - ch) // 2 + ch))
	else:
		cw = round(h * BACK[0] / BACK[1])
		img = img.crop(((w - cw) // 2, 0, (w - cw) // 2 + cw, h))
	# Area average in linear light so fine snow, icicles and window highlights stay crisp.
	c = np.asarray(img, dtype=np.float64) / 255.0
	lin = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
	resized = np.stack([np.asarray(Image.fromarray(np.float32(lin[..., i])).resize(BACK, Image.Resampling.BOX))
			for i in range(3)], -1)
	resized = np.clip(resized, 0.0, 1.0)
	srgb = np.where(resized <= 0.0031308, resized * 12.92, 1.055 * (resized ** (1.0 / 2.4)) - 0.055)
	small = Image.fromarray(np.uint8(np.round(srgb * 255.0)), "RGB")
	return small.quantize(BACK_COLORS, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).convert("RGB")


def save(image: Image.Image, path: Path) -> None:
	path.parent.mkdir(parents=True, exist_ok=True)
	image.save(path, optimize=True)
	print(path.relative_to(ROOT), image.size)


def main() -> None:
	painter = Painter()
	grids = layouts()
	assert set(grids) == set(BACKDROPS), sorted(grids)
	for level, rows in grids.items():
		back = backdrop(BACKDROPS[level])
		blocks = reduce_layer(painter.layer(rows, lambda c: c != "x"))
		save(back, OUT / f"{level}_bg.png")
		save(blocks, OUT / f"{level}_blocks.png")
		cracks = None
		if any("x" in r for r in rows):
			cracks = reduce_layer(painter.layer(rows, lambda c: c == "x"))
			save(cracks, OUT / f"{level}_cracks.png")
		if level == CARD:
			world = back.crop((MARGIN, MARGIN, MARGIN + GRID[0], MARGIN + GRID[1])).convert("RGBA")
			thumb = ImageEnhance.Brightness(world).enhance(.68)
			for top in [blocks] + ([cracks] if cracks else []):
				world.alpha_composite(top)
				thumb.alpha_composite(top)
			save(world.convert("RGB"), UI / "map_ice.png")
			small = thumb.convert("RGB").resize((GRID[0] // THUMB, GRID[1] // THUMB), Image.Resampling.BOX)
			card = small.crop((0, THUMB_ROWS[0], small.width, THUMB_ROWS[1]))
			save(card.quantize(40, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).convert("RGB"),
					UI / "card_ice.png")


if __name__ == "__main__":
	main()
