#!/usr/bin/env python3
"""Bake the interface art into small pixel images with short palettes.

The menus and the scoreboard draw on a 480x270 grid, so every picture is
reduced here once, at its final size, instead of being scaled at runtime.
Arena pictures are built from the same art as the game: the pixel backdrops
(art/bg_px), the platform atlases (art/tex) and the layouts in sim/maps.gd,
so run tools/pixel_arenas.py first when those change.
Run from the repository root:  python3 tools/pixel_ui.py
Requires Pillow. The output is deterministic for the same sources.
"""

import random
import re
from pathlib import Path

from PIL import Image, ImageEnhance, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / "game/art"
SOURCE = ART / "ui/raw"
OUT = ART / "ui"

HEROES = ["mizu", "storm", "kaze", "akane", "tsuki"]
# Face crop inside the 384x384 portraits: left, top, size.
FACES = {
	"mizu": (148, 52, 164), "storm": (62, 14, 164), "kaze": (94, 30, 164),
	"akane": (100, 28, 164), "tsuki": (72, 42, 164),
}
PORTRAITS = {"card": 26, "row": 16}
MAPS = ["moss", "totem", "canopy", "falls", "roots"]
GRID = (480, 270)
# Arena thumbnail: a third of the arena, rows 8..86 (the playable height).
THUMB = 3
THUMB_ROWS = (8, 86)
# Atlas layout shared with tools/pixel_arenas.py and render/landscape.gd.
T = 15
MARGIN = 3
TUFT_Y = 60
HANG_Y = 66
LOGO = {"logo": 184, "logo_small": 92}
INK = (3, 11, 13)


def quantize(image: Image.Image, colors: int) -> Image.Image:
	"""Short palette without dithering, so flat areas stay flat."""
	rgb = image.convert("RGB")
	return rgb.quantize(colors=colors, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).convert("RGB")


def punch(image: Image.Image, color=1.18, contrast=1.12) -> Image.Image:
	image = ImageEnhance.Color(image).enhance(color)
	return ImageEnhance.Contrast(image).enhance(contrast)


def reduce(image: Image.Image, size: tuple[int, int]) -> Image.Image:
	# A box filter averages whole source areas and keeps edges readable.
	return image.resize(size, Image.Resampling.BOX)


def cover(image: Image.Image, size: tuple[int, int], top=0.5) -> Image.Image:
	"""Crop to the target aspect ratio, keeping `top` of the spare height above."""
	w, h = image.size
	scale = max(size[0] / w, size[1] / h)
	cw, ch = round(size[0] / scale), round(size[1] / scale)
	x = (w - cw) // 2
	y = round((h - ch) * top)
	return image.crop((x, y, x + cw, y + ch))


def outline(image: Image.Image) -> Image.Image:
	"""Add a one pixel ink border around opaque pixels."""
	alpha = image.getchannel("A")
	grown = alpha.filter(ImageFilter.MaxFilter(3))
	border = Image.new("RGBA", image.size, INK + (255,))
	result = Image.new("RGBA", image.size, (0, 0, 0, 0))
	result.paste(border, (0, 0), grown)
	result.alpha_composite(image)
	return result


def save(image: Image.Image, name: str) -> None:
	path = OUT / name
	path.parent.mkdir(parents=True, exist_ok=True)
	image.save(path, optimize=True)
	print(path.relative_to(ROOT), image.size)


def portraits() -> None:
	for hero in HEROES:
		source = Image.open(SOURCE / f"portrait_{hero}.jpg").convert("RGB")
		x, y, side = FACES[hero]
		# A median pass removes painted texture that turns into noise when reduced.
		face = punch(source.crop((x, y, x + side, y + side)).filter(ImageFilter.MedianFilter(7)), 1.2, 1.2)
		for kind, size in PORTRAITS.items():
			colors = 12 if size > 20 else 9
			save(quantize(reduce(face, (size, size)), colors), f"px/{hero}_{kind}.png")


def layouts() -> dict[str, list[str]]:
	"""Read the collision grids from sim/maps.gd."""
	text = (ROOT / "game/sim/maps.gd").read_text()
	block = text[text.index("const LAYOUTS"):]
	found = {}
	for name, body in re.findall(r'"(\w+)": \[(.*?)\]', block, re.S):
		rows = re.findall(r'"([.#]+)"', body)
		if rows:
			found[name] = rows
	return found


def arena(map_id: str, rows: list[str]) -> tuple[Image.Image, Image.Image]:
	"""Backdrop and platforms on the 480x270 grid, stitched like the game.

	Joints and growth use their own seed, so details differ from a match but
	shapes, materials and layout are the same."""
	back = Image.open(ART / f"bg_px/{map_id}.png").convert("RGBA")
	world = back.crop((MARGIN, MARGIN, MARGIN + GRID[0], MARGIN + GRID[1]))
	sheet = Image.open(ART / f"tex/{map_id}.png").convert("RGBA")
	h, w = len(rows), len(rows[0])
	solid = lambda x, y: rows[y % h][x % w] == "#"
	layer = Image.new("RGBA", GRID, (0, 0, 0, 0))
	shade = Image.new("RGBA", (T, 2), (0, 0, 0, 107))
	shade.paste((0, 0, 0, 54), (0, 1, T, 2))
	rng = random.Random(map_id)
	for y in range(h):
		for x in range(w):
			if solid(x, y) and not solid(x, y + 1):
				layer.alpha_composite(shade, (x * T, y * T + T))
	for y in range(h):
		for x in range(w):
			if not solid(x, y):
				continue
			mask = solid(x, y - 1) | solid(x + 1, y) << 1 | solid(x, y + 1) << 2 | solid(x - 1, y) << 3
			roll = rng.random()
			variant = 0 if roll < .44 else 1 if roll < .78 else 2 if roll < .89 else 3
			tile = sheet.crop((mask * T, variant * T, mask * T + T, variant * T + T))
			layer.alpha_composite(tile, (x * T, y * T))
	for y in range(h):
		for x in range(w):
			if not solid(x, y):
				continue
			if not solid(x, y - 1):
				i = rng.randrange(16)
				layer.alpha_composite(sheet.crop((i * T, TUFT_Y, i * T + T, TUFT_Y + 6)), (x * T, y * T - 5))
			if not solid(x, y + 1):
				i = rng.randrange(16)
				layer.alpha_composite(sheet.crop((i * T, HANG_Y, i * T + T, HANG_Y + T)), (x * T, y * T + T))
	return world, layer


def maps() -> None:
	grids = layouts()
	for map_id in MAPS:
		back, layer = arena(map_id, grids[map_id])
		world = back.copy()
		world.alpha_composite(layer)
		save(world.convert("RGB"), f"px/map_{map_id}.png")
		# The thumbnail dims the scenery so the platforms read at a third of the size.
		thumb = ImageEnhance.Brightness(back).enhance(.68)
		thumb.alpha_composite(layer)
		small = reduce(thumb.convert("RGB"), (GRID[0] // THUMB, GRID[1] // THUMB))
		top, bottom = THUMB_ROWS
		save(quantize(small.crop((0, top, small.width, bottom)), 32), f"px/card_{map_id}.png")


def title() -> None:
	source = punch(Image.open(ART / "bg/key.jpg").convert("RGB"), 1.12, 1.08)
	save(quantize(reduce(cover(source, GRID), GRID), 32), "px/title.png")


def logos() -> None:
	# The full logo stays in art/ui because the README shows it.
	source = Image.open(ART / "ui/logo.png").convert("RGBA")
	for name, width in LOGO.items():
		height = round(source.height * width / source.width)
		small = source.resize((width, height), Image.Resampling.BOX)
		alpha = small.getchannel("A").point(lambda a: 255 if a >= 120 else 0)
		color = quantize(punch(small.convert("RGB"), 1.15, 1.2), 12 if width > 100 else 8)
		color.putalpha(alpha)
		# Leave room for the border on every side.
		framed = Image.new("RGBA", (width + 2, height + 2), (0, 0, 0, 0))
		framed.paste(color, (1, 1))
		save(outline(framed), f"px/{name}.png")


def icon() -> None:
	source = Image.open(SOURCE / "icon.png").convert("RGBA")
	small = source.resize((64, 64), Image.Resampling.BOX)
	alpha = small.getchannel("A").point(lambda a: 255 if a >= 128 else 0)
	color = quantize(punch(small.convert("RGB"), 1.2, 1.15), 16)
	color.putalpha(alpha)
	big = color.resize((512, 512), Image.Resampling.NEAREST)
	big.save(ART / "icon.png", optimize=True)
	print((ART / "icon.png").relative_to(ROOT), big.size)


if __name__ == "__main__":
	portraits()
	maps()
	title()
	logos()
	icon()
