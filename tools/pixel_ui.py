#!/usr/bin/env python3
"""Bake the interface art into small pixel images with short palettes.

The menus and the scoreboard draw on a 480x270 grid, so every picture is
reduced here once, at its final size, instead of being scaled at runtime.
Run from the repository root:  python3 tools/pixel_ui.py
Requires Pillow. The output is deterministic for the same sources.
"""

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
MAPS = {"moss": "ruins", "totem": "templo", "canopy": "copas", "falls": "templo", "roots": "canopy"}
GRID = (480, 270)
MAP_CARD = (172, 66)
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


def maps() -> None:
	for map_id, file in MAPS.items():
		source = punch(Image.open(ART / f"bg/{file}.jpg").convert("RGB"), 1.1, 1.05)
		save(quantize(reduce(cover(source, GRID), GRID), 24), f"px/map_{map_id}.png")
		w, h = source.size
		band = source.crop((0, round(h * .14), w, round(h * .86)))
		save(quantize(reduce(cover(band, MAP_CARD), MAP_CARD), 20), f"px/card_{map_id}.png")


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
