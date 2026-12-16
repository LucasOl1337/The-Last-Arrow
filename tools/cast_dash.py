#!/usr/bin/env python3
"""Import the directional dodge poses into tools/cast_src/ for tools/cast_px.py.

Each source is a generated sheet (1344x756, magenta #FF00FF background) holding
four poses in time order on one row, facing right, body only. The sheets are
upscaled pixel art on a 256x144 grid (5.25 px per art pixel), so each cell is
read back at its centre, the magenta keyed out and the sheet's own dark outline
peeled off (tools/cast_px.py draws the 1 px ink outline of every clip). Each pose
is stored 3x nearest, like the other custom clips, with a manifest scale that
gives the body the area of the hero's standing frame in the atlas.

    python3 tools/cast_dash.py [--from DIR]
    python3 tools/cast_px.py

Writes tools/cast_src/<hero>/dash*_NN.png and the dash entries of manifest.json:
dash (sideways), dash_up, dash_diag_up, dash_diag_down, dash_down and their
mirrored _left versions. Needs Pillow and numpy.
"""

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image

from cast_px import CUSTOM_SRC, oklab

SHEETS = Path.home() / "Pictures/the-last-arrow-previas/dash-diferencas/direcoes"
GRID = 1344 / 256
UPSCALE = 3
POSES = 4
# Clip -> sheet chosen for it (the "a"/"b" suffix is the variant picked).
CLIPS = {
	"mizu": {
		"dash": "mizu-lado-b", "dash_up": "mizu-cima-b", "dash_diag_up": "mizu-diag-cima-b",
		"dash_diag_down": "mizu-diag-baixo-b", "dash_down": "mizu-baixo-a",
	},
	"storm": {
		"dash": "storm-lado-b", "dash_up": "storm-cima-b", "dash_diag_up": "storm-diag-cima-b",
		"dash_diag_down": "storm-diag-baixo-b", "dash_down": "storm-baixo-a",
	},
}
# Opaque texels of the standing frame in game/art/cast_px (outline included).
# Each sheet is scaled so its four poses cover that area on average.
BODY_AREA = {"mizu": 4413, "storm": 3490}
# Sheets where the area misleads: drawn larger or with more cloth and hair.
# Measured on the head (visor and skin) against the sideways sheet.
SIZE_FIX = {"mizu-baixo-a": 0.95}
# OKLab lightness under which an edge pixel is the sheet's own outline.
OUTLINE = 0.3


def native(path: Path) -> np.ndarray:
	"""The sheet at one pixel per art pixel, magenta keyed to transparent."""
	im = np.asarray(Image.open(path).convert("RGB")).astype(int)
	rows = round(im.shape[0] / GRID)
	cols = round(im.shape[1] / GRID)
	cells = np.zeros((rows, cols, 3), int)
	for j in range(rows):
		y0, y1 = int(j * GRID + 1), int((j + 1) * GRID - 1)
		for i in range(cols):
			x0, x1 = int(i * GRID + 1), int((i + 1) * GRID - 1)
			cells[j, i] = np.median(im[y0:y1, x0:x1].reshape(-1, 3), axis=0)
	r, g, b = cells[..., 0], cells[..., 1], cells[..., 2]
	# Magenta: red and blue well above green.
	key = ((r - g) > 60) & ((b - g) > 60)
	# Edge cells blended with it keep a purple tint the heroes never use. Those
	# touching the background go with it; the few inside take a clean neighbour.
	tint = ~key & ((r - g) > 25) & ((b - g) > 25)
	for _ in range(3):
		p = np.pad(key, 1)
		touch = p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:]
		key |= tint & touch
		tint &= ~key
	for j, i in np.argwhere(tint):
		around = [cells[y, x] for y in range(j - 1, j + 2) for x in range(i - 1, i + 2)
			if 0 <= y < rows and 0 <= x < cols and not key[y, x] and not tint[y, x]]
		if around:
			cells[j, i] = np.median(around, axis=0)
	return np.dstack([cells, np.where(key, 0, 255)]).astype(np.uint8)


def peel(rgba: np.ndarray) -> np.ndarray:
	"""Drop the dark outline ring and any isolated speck left by the key."""
	out = rgba.copy()
	solid = out[..., 3] > 0
	p = np.pad(solid, 1)
	inner = p[:-2, 1:-1] & p[2:, 1:-1] & p[1:-1, :-2] & p[1:-1, 2:]
	edge = solid & ~inner
	light = np.ones(solid.shape)
	light[solid] = oklab(out[solid][:, :3].astype(np.float64))[:, 0]
	out[edge & (light < OUTLINE), 3] = 0
	solid = out[..., 3] > 0
	p = np.pad(solid, 1).astype(int)
	around = sum(p[1 + dy:1 + dy + solid.shape[0], 1 + dx:1 + dx + solid.shape[1]]
		for dy in (-1, 0, 1) for dx in (-1, 0, 1) if dy or dx)
	out[solid & (around == 0), 3] = 0
	return out


def split(rgba: np.ndarray) -> list:
	"""The four poses left to right, cut at empty columns (or the emptiest one)."""
	solid = rgba[..., 3] > 0
	used = solid.sum(0)
	runs, x = [], 0
	while x < len(used):
		if used[x]:
			start = x
			while x < len(used) and used[x]:
				x += 1
			runs.append([start, x])
		x += 1
	runs = [r for r in runs if r[1] - r[0] > 1]
	while len(runs) > POSES:
		gaps = [runs[i + 1][0] - runs[i][1] for i in range(len(runs) - 1)]
		i = int(np.argmin(gaps))
		runs[i:i + 2] = [[runs[i][0], runs[i + 1][1]]]
	while len(runs) < POSES:
		i = max(range(len(runs)), key=lambda k: runs[k][1] - runs[k][0])
		a, b = runs[i]
		lo, hi = a + (b - a) // 5, b - (b - a) // 5
		cut = lo + int(np.argmin(used[lo:hi]))
		runs[i:i + 1] = [[a, cut], [cut, b]]
	poses = []
	for a, b in runs:
		part = rgba[:, a:b]
		ys = np.nonzero((part[..., 3] > 0).any(1))[0]
		poses.append(part[ys.min():ys.max() + 1])
	return poses


def anchor_x(rgba: np.ndarray) -> float:
	"""Middle of the body: the mean column of the opaque pixels."""
	return float(np.nonzero(rgba[..., 3] > 0)[1].mean())


def main() -> None:
	parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
	parser.add_argument("--from", dest="folder", type=Path, default=SHEETS,
		help="folder with the chosen sheets (<hero>-<direction>-<variant>.png)")
	args = parser.parse_args()
	manifest_path = CUSTOM_SRC / "manifest.json"
	manifest = json.loads(manifest_path.read_text())
	for hero, clips in CLIPS.items():
		folder = CUSTOM_SRC / hero
		for old in folder.glob("dash*.png"):
			old.unlink()
		for clip, sheet in clips.items():
			poses = [peel(p) for p in split(native(args.folder / f"{sheet}.png"))]
			area = np.mean([(p[..., 3] > 0).sum() for p in poses])
			# Texels per art pixel, then per stored (3x) pixel.
			texel = (BODY_AREA[hero] / area) ** 0.5 * SIZE_FIX.get(sheet, 1.0)
			scale = round(texel / UPSCALE, 4)
			right, left = [], []
			for n, pose in enumerate(poses):
				ys, xs = np.nonzero(pose[..., 3] > 0)
				pose = pose[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
				big = np.repeat(np.repeat(pose, UPSCALE, 0), UPSCALE, 1)
				name = f"{clip}_{n:02d}.png"
				Image.fromarray(big).save(folder / name, optimize=True)
				ax = round((anchor_x(pose) + 0.5) * UPSCALE)
				entry = {"file": name, "ax": ax, "ay": big.shape[0], "scale": scale}
				right.append(entry)
				left.append({**entry, "flip_x": True})
			manifest[hero][clip] = right
			manifest[hero][clip + "_left"] = left
			sizes = ", ".join(f"{round(p.shape[0] * texel)}" for p in poses)
			print(f"{hero} {clip}: {sheet}, {texel:.3f} texel por pixel, alturas {sizes}")
	manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n")


if __name__ == "__main__":
	main()
