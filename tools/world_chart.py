#!/usr/bin/env python3
"""Generate the pixel-art overworld map for The Last Arrow (434x144 pixel canvas, saved at 2x = 868x288).

The map depicts the archipelago of The Last Arrow:
- Western mossy ruins & bridge (rift1)
- Twin gates & highlands (rift2)
- Ancient canopy forest (rift3)
- Sacred falls & cliffs (rift4)
- Northern frozen citadel — Fortaleza de Gelo / Coroa de Geada (ice / rift5)

Deterministic output for the same seed. Run from repository root:
    python3 tools/world_chart.py
"""

from math import cos, hypot, sin
from pathlib import Path
from random import Random

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "game/art/ui/px/world_map.png"
W, H = 434, 144


def hex_rgb(value: str) -> tuple[int, int, int]:
	value = value.lstrip("#")
	return (int(value[0:2], 16), int(value[2:4], 16), int(value[4:6], 16))


def paint() -> Image.Image:
	rng = Random(20261216)
	img = Image.new("RGB", (W, H), hex_rgb("#0b2333"))
	px = img.load()

	# Landmasses: (cx, cy, rx, ry, biome)
	# Biomes: moss (west), stone (central-south), canopy (east-south), falls (east), ice (north)
	blobs = [
		(68, 96, 56, 36, "moss"),
		(120, 74, 46, 32, "moss"),
		(164, 102, 48, 30, "stone"),
		(220, 92, 44, 34, "stone"),
		(286, 106, 54, 32, "canopy"),
		(356, 94, 52, 34, "falls"),
		(394, 62, 34, 26, "falls"),
		# Northern glacial peninsula & citadel peak (Fortaleza de Gelo)
		(224, 38, 86, 31, "ice"),
		(154, 42, 48, 22, "ice"),
		(296, 44, 52, 23, "ice"),
		# Small decorative islets
		(36, 44, 18, 12, "ice"),
		(386, 126, 20, 11, "canopy"),
		(126, 126, 18, 10, "moss"),
	]

	palettes = {
		"moss":   ["#639c64", "#467f58", "#2f604d", "#c8b274", "#2c6d75", "#164257"],
		"stone":  ["#8c7d63", "#70624f", "#52493f", "#c5ae78", "#2c6d75", "#164257"],
		"canopy": ["#4f8f59", "#346e4b", "#224f3e", "#baa66e", "#2b6c75", "#164257"],
		"falls":  ["#5c8d84", "#427171", "#2d535c", "#b8b08a", "#2e7382", "#17465c"],
		"ice":    ["#dff4f8", "#b4dce8", "#7ea9be", "#99bdcc", "#3b7e96", "#1b4e68"],
	}
	pal_rgb = {k: [hex_rgb(c) for c in v] for k, v in palettes.items()}

	sea_deep = hex_rgb("#0b2333")
	sea_mid = hex_rgb("#0f2f42")
	sea_wave = hex_rgb("#1c4a61")
	ice_floe = hex_rgb("#cce9f2")

	# Track land height and biome per pixel for props
	biome_grid: list[list[str]] = [["sea"] * W for _ in range(H)]
	elev_grid: list[list[float]] = [[2.0] * W for _ in range(H)]

	for y in range(H):
		for x in range(W):
			# Organic coastline distortion
			u = x + 4.5 * sin(y * 0.14) + 2.2 * sin(x * 0.27 + y * 0.21)
			v = y + 3.4 * cos(x * 0.13) + 2.0 * cos(y * 0.31 - x * 0.19)
			best_h = 9.0
			best_b = "moss"
			for cx, cy, rx, ry, biome in blobs:
				d = hypot((u - cx) / rx, (v - cy) / ry)
				if d < best_h:
					best_h = d
					best_b = biome
			# Slight north bias makes northern peaks crisp
			jitter = 0.055 * sin(0.24 * x + 0.17 * y) + 0.03 * cos(0.41 * x - 0.29 * y)
			h = best_h + jitter
			elev_grid[y][x] = h

			if h > 1.24:
				# Deep ocean with subtle scan-band depth and drifting ice floes up north
				if y < 28 and h < 1.55 and ((x * 7 + y * 13) % 97 == 0):
					px[x, y] = ice_floe
				elif (x + y * 3) % 41 == 0 and rng.random() < 0.18:
					px[x, y] = sea_wave
				elif h < 1.42:
					px[x, y] = sea_mid
				else:
					px[x, y] = sea_deep
				continue

			biome_grid[y][x] = best_b
			tiers = [0.50, 0.72, 0.90, 0.98, 1.09]
			idx = sum(h > t for t in tiers)
			px[x, y] = pal_rgb[best_b][idx]

	draw = ImageDraw.Draw(img)

	# Crisp shoreline highlights (1px foam / dark sea rim)
	for y in range(1, H - 1):
		for x in range(1, W - 1):
			if biome_grid[y][x] != "sea" and biome_grid[y + 1][x] == "sea":
				px[x, y + 1] = hex_rgb("#071722")
			if biome_grid[y][x] != "sea" and elev_grid[y][x] < 0.98 and biome_grid[y - 1][x] == "sea":
				px[x, y] = hex_rgb("#e9f7fa") if biome_grid[y][x] == "ice" else hex_rgb("#d9ca92")

	# Water ripples in open sea
	for _ in range(95):
		wx = rng.randrange(8, W - 14)
		wy = rng.randrange(8, H - 8)
		if biome_grid[wy][wx] == "sea" and biome_grid[wy][wx + 5] == "sea":
			wlen = rng.randrange(3, 8)
			draw.line((wx, wy, wx + wlen, wy), fill="#1d4d66")

	# Pine & canopy trees on moss / canopy biomes
	for _ in range(210):
		tx = rng.randrange(14, W - 14)
		ty = rng.randrange(20, H - 12)
		b = biome_grid[ty][tx]
		if b not in ("moss", "canopy") or elev_grid[ty][tx] > 0.82:
			continue
		dark = "#183933" if b == "moss" else "#12322b"
		mid = "#31694b" if b == "moss" else "#275c43"
		hi = "#84ba69" if b == "moss" else "#64a66a"
		draw.polygon([(tx - 3, ty), (tx + 3, ty), (tx, ty - 7)], fill=dark)
		draw.polygon([(tx - 2, ty - 1), (tx + 2, ty - 1), (tx, ty - 6)], fill=mid)
		draw.point((tx, ty - 6), fill=hi)
		draw.point((tx - 1, ty - 4), fill=hi)

	# Mountain ranges (stone in center, snowy peaks in the northern ice peninsula)
	peaks = [
		# Northern glacial cordillera
		(132, 46, 15, True), (156, 40, 19, True), (184, 42, 22, True),
		(214, 34, 24, True), (242, 36, 22, True), (272, 42, 19, True), (304, 46, 16, True),
		# Central stone ridges
		(174, 98, 13, False), (208, 86, 16, False), (232, 92, 13, False),
		# Waterfall cliffs
		(356, 84, 16, False), (382, 74, 14, False),
	]
	for mx, my, mh, snowy in peaks:
		w_half = int(mh * 0.78)
		if snowy:
			shadow, lit, cap = "#26465c", "#5d8ba3", "#eefaff"
		else:
			shadow, lit, cap = "#2d2a30", "#6c6157", "#a99a82"
		draw.polygon([(mx - w_half, my), (mx, my - mh), (mx + w_half, my)], fill=shadow)
		draw.polygon([(mx - w_half + 1, my), (mx, my - mh), (mx + 2, my)], fill=lit)
		cap_h = max(4, mh // 2)
		cap_w = max(3, int(w_half * 0.45))
		draw.polygon([(mx - cap_w, my - mh + cap_h), (mx, my - mh), (mx + cap_w, my - mh + cap_h), (mx, my - mh + cap_h - 2)], fill=cap)

	# Miniature landmark: Ruínas do Musgo (west)
	draw.rectangle((66, 86, 78, 92), fill="#334c48", outline="#101f22")
	draw.rectangle((68, 82, 71, 86), fill="#749483")
	draw.rectangle((73, 84, 76, 86), fill="#749483")

	# Miniature landmark: Sacred Falls (east) — bright turquoise waterfall stripe
	draw.rectangle((354, 76, 358, 94), fill="#7fe5f0")
	draw.rectangle((355, 76, 356, 94), fill="#dcfbff")
	draw.ellipse((350, 92, 363, 97), fill="#56c7d9")

	# Heroic northern landmark: FORTALEZA DE GELO citadel at (224, 38)
	cx, cy = 224, 37
	# Citadel walls & keep
	draw.rectangle((cx - 14, cy - 8, cx + 14, cy + 2), fill="#1b3a4f", outline="#071520")
	draw.rectangle((cx - 12, cy - 7, cx + 12, cy), fill="#4e7d96")
	# Left & right towers
	for tx in (cx - 14, cx + 10):
		draw.rectangle((tx, cy - 14, tx + 4, cy + 2), fill="#7cb1c9", outline="#071520")
		draw.polygon([(tx - 1, cy - 14), (tx + 2, cy - 19), (tx + 5, cy - 14)], fill="#dff6ff")
	# Central spire
	draw.rectangle((cx - 4, cy - 17, cx + 4, cy + 2), fill="#a8d8eb", outline="#071520")
	draw.polygon([(cx - 6, cy - 17), (cx, cy - 25), (cx + 6, cy - 17)], fill="#ffffff")
	# Glowing golden gate arch
	draw.rectangle((cx - 2, cy - 4, cx + 2, cy + 1), fill="#ffd783")
	draw.point((cx, cy - 11), fill="#84f0ff")

	# Subtle nautical compass rose in bottom-left ocean
	rx, ry = 26, 122
	draw.line((rx - 9, ry, rx + 9, ry), fill="#33687f")
	draw.line((rx, ry - 9, rx, ry + 9), fill="#33687f")
	draw.polygon([(rx, ry - 8), (rx + 2, ry), (rx, ry + 8), (rx - 2, ry)], fill="#8ca89f")
	draw.polygon([(rx, ry - 8), (rx + 2, ry), (rx, ry)], fill="#ffd783")
	draw.ellipse((rx - 10, ry - 10, rx + 10, ry + 10), outline="#265469")

	# Upscale 2x with NEAREST so it matches ART_SCALE = 0.5 (960x540 density on 480x270 grid)
	return img.resize((W * 2, H * 2), Image.Resampling.NEAREST)


if __name__ == "__main__":
	OUT.parent.mkdir(parents=True, exist_ok=True)
	image = paint()
	image.save(OUT, optimize=True)
	print(OUT.relative_to(ROOT), image.size)
