#!/usr/bin/env python3
"""Deterministic AAA pixel-art generator for all 5 bosses (plus appendages)
and all 10 new enemy families (plus key subtypes) of The Last Arrow v1.0.0.

Outputs crisp 960x540 native-grid (1 texel = 1 PixelScreen.UNIT) sprite sheets
into game/art/swarm_px/<name>.png + game/art/swarm_px/atlas.gd.
Each sheet has 4 horizontal animation frames x 3 vertical rows:
  Row 0: Normal full-color pixel art (hue-shifted multi-tone + 1px dark outline)
  Row 1: Warm cream hit-flash (matching game/art/fendas/*.png)
  Row 2: Checkerboard spectral/ghost dither (matching game/art/fendas/*.png)

Also generates a 4x contact sheet (--contact PATH) showcasing all 5 bosses,
the Frost Queen, and all 13 enemy families side by side for visual inspection.
"""
from __future__ import annotations

import argparse
import math
from pathlib import Path
from typing import Callable

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
OUT_DIR = ROOT / "game/art/swarm_px"
FENDAS_DIR = ROOT / "game/art/fendas"
DEFAULT_CONTACT = Path(
	"/home/lho/relatorios/the-last-arrow-rea-20261215/provas/showcase-v1/bestiario-4x.png"
)

BAYER2 = np.array([[0, 2], [3, 1]], dtype=np.int32)
BAYER4 = np.array(
	[
		[0, 8, 2, 10],
		[12, 4, 14, 6],
		[3, 11, 1, 9],
		[15, 7, 13, 5],
	],
	dtype=np.int32,
)


def rgb(hex_code: str) -> tuple[int, int, int, int]:
	h = hex_code.lstrip("#")
	if len(h) == 6:
		return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), 255)
	return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), int(h[6:8], 16))


INK_DARK = rgb("0b0812")
INK_TEAL = rgb("07151b")
INK_WARM = rgb("140a0d")
INK_WOOD = rgb("0d120a")
FLASH_FILL = rgb("fff6d4")
FLASH_MID = rgb("ffe09e")
FLASH_OUTLINE = rgb("94422c")
WHITE = rgb("ffffff")
CREAM = rgb("fff9e4")


def lerp_col(a: tuple[int, int, int, int], b: tuple[int, int, int, int], t: float) -> tuple[int, int, int, int]:
	t = max(0.0, min(1.0, t))
	return (
		int(round(a[0] + (b[0] - a[0]) * t)),
		int(round(a[1] + (b[1] - a[1]) * t)),
		int(round(a[2] + (b[2] - a[2]) * t)),
		255,
	)


class Canvas:
	"""Crisp opaque RGBA pixel-art canvas with anatomical sculpting helpers."""

	def __init__(self, w: int, h: int, ink: tuple[int, int, int, int] = INK_DARK):
		self.w = w
		self.h = h
		self.ink = ink
		self.buf = np.zeros((h, w, 4), dtype=np.uint8)

	def px(self, x: int, y: int, col: tuple[int, int, int, int]) -> None:
		ix, iy = int(round(x)), int(round(y))
		if 0 <= ix < self.w and 0 <= iy < self.h:
			self.buf[iy, ix] = col

	def has(self, x: int, y: int) -> bool:
		ix, iy = int(round(x)), int(round(y))
		return 0 <= ix < self.w and 0 <= iy < self.h and self.buf[iy, ix, 3] > 0

	def rect(self, x: int, y: int, w: int, h: int, col: tuple[int, int, int, int]) -> None:
		x0, y0 = max(0, int(round(x))), max(0, int(round(y)))
		x1, y1 = min(self.w, int(round(x + w))), min(self.h, int(round(y + h)))
		if x0 < x1 and y0 < y1:
			self.buf[y0:y1, x0:x1] = col

	def line(self, x0: float, y0: float, x1: float, y1: float, col: tuple[int, int, int, int], thick: int = 1) -> None:
		ax, ay = int(round(x0)), int(round(y0))
		bx, by = int(round(x1)), int(round(y1))
		steps = max(1, max(abs(bx - ax), abs(by - ay)))
		for i in range(steps + 1):
			t = i / steps
			px = int(round(ax + (bx - ax) * t))
			py = int(round(ay + (by - ay) * t))
			if thick <= 1:
				self.px(px, py, col)
			else:
				r0 = -(thick // 2)
				r1 = r0 + thick
				for dy in range(r0, r1):
					for dx in range(r0, r1):
						if dx * dx + dy * dy <= (thick * 0.55) ** 2 + 0.5:
							self.px(px + dx, py + dy, col)

	def curve(
		self,
		p0: tuple[float, float],
		p1: tuple[float, float],
		p2: tuple[float, float],
		col: tuple[int, int, int, int],
		thick: int = 1,
		steps: int = 32,
	) -> None:
		prev = p0
		for i in range(1, steps + 1):
			t = i / steps
			mt = 1.0 - t
			nx = mt * mt * p0[0] + 2 * mt * t * p1[0] + t * t * p2[0]
			ny = mt * mt * p0[1] + 2 * mt * t * p1[1] + t * t * p2[1]
			self.line(prev[0], prev[1], nx, ny, col, thick)
			prev = (nx, ny)

	def ellipse(
		self,
		cx: float,
		cy: float,
		rx: float,
		ry: float,
		col: tuple[int, int, int, int],
	) -> None:
		if rx <= 0.2 or ry <= 0.2:
			self.px(cx, cy, col)
			return
		x0, x1 = max(0, int(math.floor(cx - rx - 1))), min(self.w - 1, int(math.ceil(cx + rx + 1)))
		y0, y1 = max(0, int(math.floor(cy - ry - 1))), min(self.h - 1, int(math.ceil(cy + ry + 1)))
		for y in range(y0, y1 + 1):
			dy = (y - cy) / ry
			dy2 = dy * dy
			if dy2 > 1.0:
				continue
			for x in range(x0, x1 + 1):
				dx = (x - cx) / rx
				if dx * dx + dy2 <= 1.0:
					self.buf[y, x] = col

	def shaded_ellipse(
		self,
		cx: float,
		cy: float,
		rx: float,
		ry: float,
		ramp: list[tuple[int, int, int, int]],
		lx: float = -0.55,
		ly: float = -0.65,
		dither: bool = True,
	) -> None:
		"""Draw an elliptical volume shaded along a multi-tone palette ramp."""
		x0, x1 = max(0, int(math.floor(cx - rx - 1))), min(self.w - 1, int(math.ceil(cx + rx + 1)))
		y0, y1 = max(0, int(math.floor(cy - ry - 1))), min(self.h - 1, int(math.ceil(cy + ry + 1)))
		n = len(ramp)
		for y in range(y0, y1 + 1):
			ny = (y - cy) / max(0.5, ry)
			for x in range(x0, x1 + 1):
				nx = (x - cx) / max(0.5, rx)
				d2 = nx * nx + ny * ny
				if d2 > 1.0:
					continue
				nz = math.sqrt(max(0.0, 1.0 - d2))
				# Lambert + top-left directional bias
				lit = nx * lx + ny * ly + nz * 0.72
				val = (lit + 0.35) / 1.45
				val = max(0.0, min(0.999, val))
				pos = val * (n - 1)
				idx = int(pos)
				if dither and idx < n - 1:
					frac = pos - idx
					thresh = (BAYER2[y & 1, x & 1] + 0.5) / 4.0
					if frac > thresh:
						idx += 1
				self.buf[y, x] = ramp[idx]

	def poly(self, pts: list[tuple[float, float]], col: tuple[int, int, int, int]) -> None:
		if len(pts) < 3:
			return
		ys = [p[1] for p in pts]
		y0 = max(0, int(math.floor(min(ys))))
		y1 = min(self.h - 1, int(math.ceil(max(ys))))
		n = len(pts)
		for y in range(y0, y1 + 1):
			fy = y + 0.5
			xs = []
			for i in range(n):
				x1, py1 = pts[i]
				x2, py2 = pts[(i + 1) % n]
				if (py1 <= fy < py2) or (py2 <= fy < py1):
					t = (fy - py1) / (py2 - py1)
					xs.append(x1 + t * (x2 - x1))
			xs.sort()
			for i in range(0, len(xs) - 1, 2):
				xa = max(0, int(math.floor(xs[i])))
				xb = min(self.w - 1, int(math.ceil(xs[i + 1])))
				if xa <= xb:
					self.buf[y, xa : xb + 1] = col

	def shaded_poly(
		self,
		pts: list[tuple[float, float]],
		ramp: list[tuple[int, int, int, int]],
		lx: float = -0.45,
		ly: float = -0.85,
		dither: bool = True,
	) -> None:
		if len(pts) < 3:
			return
		xs_all = [p[0] for p in pts]
		ys_all = [p[1] for p in pts]
		minx, maxx = min(xs_all), max(xs_all)
		miny, maxy = min(ys_all), max(ys_all)
		cx, cy = (minx + maxx) * 0.5, (miny + maxy) * 0.5
		spanx = max(1.0, (maxx - minx) * 0.5)
		spany = max(1.0, (maxy - miny) * 0.5)
		y0 = max(0, int(math.floor(miny)))
		y1 = min(self.h - 1, int(math.ceil(maxy)))
		n = len(pts)
		rn = len(ramp)
		for y in range(y0, y1 + 1):
			fy = y + 0.5
			xs = []
			for i in range(n):
				x1, py1 = pts[i]
				x2, py2 = pts[(i + 1) % n]
				if (py1 <= fy < py2) or (py2 <= fy < py1):
					t = (fy - py1) / (py2 - py1)
					xs.append(x1 + t * (x2 - x1))
			xs.sort()
			for i in range(0, len(xs) - 1, 2):
				xa = max(0, int(math.floor(xs[i])))
				xb = min(self.w - 1, int(math.ceil(xs[i + 1])))
				for x in range(xa, xb + 1):
					nx = (x - cx) / spanx
					ny = (y - cy) / spany
					val = 0.52 + (nx * lx + ny * ly) * 0.48
					val = max(0.0, min(0.999, val))
					pos = val * (rn - 1)
					idx = int(pos)
					if dither and idx < rn - 1:
						if (pos - idx) > (BAYER2[y & 1, x & 1] + 0.5) / 4.0:
							idx += 1
					self.buf[y, x] = ramp[idx]

	def outline(self, col: tuple[int, int, int, int] | None = None) -> None:
		"""Crisp 1px 4-connected dark exterior outline."""
		c = col or self.ink
		alpha = self.buf[:, :, 3] > 0
		p = np.pad(alpha, 1)
		nb = p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:]
		rim = nb & (~alpha)
		self.buf[rim] = c

	def spark(self, x: int, y: int, arm: int, col: tuple[int, int, int, int], core: tuple[int, int, int, int] = WHITE) -> None:
		for d in range(-arm, arm + 1):
			self.px(x + d, y, col)
			self.px(x, y + d, col)
		self.px(x, y, core)


def bake_flash_row(frame: np.ndarray) -> np.ndarray:
	"""Warm cream hit-flash matching game/art/fendas/*.png Row 1."""
	out = np.zeros_like(frame)
	alpha = frame[:, :, 3] > 0
	p = np.pad(alpha, 1)
	edge = alpha & (~(p[:-2, 1:-1] & p[2:, 1:-1] & p[1:-1, :-2] & p[1:-1, 2:]))
	lum = (
		frame[:, :, 0].astype(np.float32) * 0.3
		+ frame[:, :, 1].astype(np.float32) * 0.59
		+ frame[:, :, 2].astype(np.float32) * 0.11
	)
	out[alpha] = FLASH_FILL
	out[alpha & (lum < 65.0)] = FLASH_MID
	out[edge] = FLASH_OUTLINE
	return out


def bake_ghost_row(frame: np.ndarray) -> np.ndarray:
	"""Spectral 50% checkerboard dither matching game/art/fendas/*.png Row 2."""
	out = frame.copy()
	h, w = out.shape[:2]
	yy, xx = np.mgrid[0:h, 0:w]
	keep = ((xx + yy) & 1) == 0
	alpha = out[:, :, 3] > 0
	# Tint slightly toward ethereal pale cyan-lilac
	rgb_f = out[:, :, :3].astype(np.float32)
	tint = np.array([210.0, 232.0, 255.0], dtype=np.float32)
	blended = np.clip(rgb_f * 0.58 + tint * 0.42, 0, 255).astype(np.uint8)
	out[:, :, :3] = blended
	out[alpha & (~keep)] = (0, 0, 0, 0)
	return out


def build_sheet(frames: list[Canvas]) -> np.ndarray:
	fw, fh = frames[0].w, frames[0].h
	n = len(frames)
	sheet = np.zeros((fh * 3, fw * n, 4), dtype=np.uint8)
	for i, cv in enumerate(frames):
		x0 = i * fw
		sheet[0:fh, x0 : x0 + fw] = cv.buf
		sheet[fh : fh * 2, x0 : x0 + fw] = bake_flash_row(cv.buf)
		sheet[fh * 2 : fh * 3, x0 : x0 + fw] = bake_ghost_row(cv.buf)
	return sheet


# =============================================================================
# 1. BOSSES & APPENDAGES
# =============================================================================

def draw_king_reaper(f: int) -> Canvas:
	"""King Reaper: hooded spectral sovereign in crimson-obsidian tattered cloak,
	jagged ancient gold crown with ruby, blazing skull eyes, exposed spectral ribs,
	and gleaming curved astral scythe."""
	cv = Canvas(76, 74, INK_WARM)
	cx, cy = 36, 38
	bob = [0, -1, 0, 1][f]
	wave = [0, 2, 0, -2][f]
	scythe_bob = [0, -1, -2, -1][f]

	# Palettes
	cloak_ramp = [rgb("1b0d24"), rgb("321438"), rgb("66153c"), rgb("a81c4c"), rgb("df3068")]
	trim_gold = [rgb("6e3b14"), rgb("b87020"), rgb("f0b438"), rgb("ffe678"), rgb("fff8d6")]
	bone_ramp = [rgb("5a526e"), rgb("8e86a8"), rgb("cfc8e0"), rgb("f4f0ff")]
	blade_ramp = [rgb("7d1246"), rgb("d9226b"), rgb("ff6ca6"), rgb("ffc8e4"), WHITE]
	eye_col = rgb("ffe268") if f % 2 == 0 else rgb("ffffff")

	# --- Back aura / drifting soul wisps ---
	for side in (-1, 1):
		wx = cx + side * 24 + (wave if side > 0 else -wave) // 2
		wy = cy + 6 + bob + (1 if f % 2 == 0 else -1)
		cv.ellipse(wx, wy, 2.2, 3.0, rgb("a81c4c"))
		cv.px(wx, wy - 1, rgb("ff8ab8"))

	# --- Diagonal Astral Scythe behind & across body ---
	# Shaft from bottom-left to top-right
	sx0, sy0 = 13, 62 + bob + scythe_bob
	sx1, sy1 = 59, 14 + bob + scythe_bob
	cv.line(sx0, sy0, sx1, sy1, rgb("30182b"), 3)
	cv.line(sx0, sy0, sx1, sy1, rgb("7a4938"), 1)
	cv.line(sx0 + 1, sy0, sx1 + 1, sy1, rgb("c98b44"), 1)
	# Pommel spike at bottom-left
	cv.poly([(sx0 - 4, sy0 + 4), (sx0, sy0 - 2), (sx0 + 3, sy0 + 1)], trim_gold[2])
	cv.px(sx0 - 2, sy0 + 2, trim_gold[4])

	# Sweeping Crescent Astral Scythe Blade arcing from top-right to right-mid
	blade_outer = [
		(sx1 - 3, sy1 - 2),
		(sx1 + 9, sy1 + 3),
		(sx1 + 14, sy1 + 16),
		(sx1 + 11, sy1 + 31),
		(sx1 + 3, sy1 + 38),
		(sx1 + 6, sy1 + 25),
		(sx1 + 5, sy1 + 14),
		(sx1 - 2, sy1 + 6),
	]
	cv.shaded_poly(blade_outer, blade_ramp, lx=0.65, ly=-0.55)
	# Razor bright outer arc along crescent edge
	cv.curve((sx1 + 1, sy1 - 1), (sx1 + 15, sy1 + 12), (sx1 + 4, sy1 + 37), blade_ramp[3], 1)
	cv.curve((sx1 + 3, sy1 + 2), (sx1 + 13, sy1 + 13), (sx1 + 6, sy1 + 30), WHITE, 1)
	# Gold collar & ruby socket joining shaft to blade
	cv.ellipse(sx1 - 1, sy1 + 1, 4.2, 3.8, trim_gold[1])
	cv.ellipse(sx1 - 1, sy1, 2.8, 2.4, trim_gold[3])
	cv.px(sx1 - 1, sy1, rgb("ff3870"))

	# --- Flowing tattered royal cloak ---
	cloak_pts = [
		(cx - 11, cy - 12 + bob),
		(cx + 11, cy - 12 + bob),
		(cx + 22 + wave, cy + 8 + bob),
		(cx + 26 + wave, cy + 23 + bob),
		(cx + 18 + wave, cy + 29 + bob),
		(cx + 14 + wave // 2, cy + 21 + bob),
		(cx + 9, cy + 31 + bob),
		(cx + 3, cy + 23 + bob),
		(cx - 2, cy + 32 + bob),
		(cx - 8, cy + 22 + bob),
		(cx - 15 - wave // 2, cy + 30 + bob),
		(cx - 24 - wave, cy + 22 + bob),
		(cx - 20 - wave, cy + 7 + bob),
	]
	cv.shaded_poly(cloak_pts, cloak_ramp, lx=-0.5, ly=-0.7)
	# Deep interior cloak darkness (central torso void)
	inner_pts = [
		(cx - 8, cy - 8 + bob),
		(cx + 8, cy - 8 + bob),
		(cx + 12, cy + 22 + bob),
		(cx, cy + 26 + bob),
		(cx - 12, cy + 22 + bob),
	]
	cv.poly(inner_pts, rgb("13071c"))
	# Crimson-gold cloak lapel trim
	cv.line(cx - 10, cy - 9 + bob, cx - 13, cy + 19 + bob, trim_gold[2], 1)
	cv.line(cx + 10, cy - 9 + bob, cx + 13, cy + 19 + bob, trim_gold[1], 1)
	cv.line(cx - 11, cy - 9 + bob, cx - 15 - wave // 2, cy + 20 + bob, cloak_ramp[4], 1)
	# Ornate spiked shoulder pauldrons
	for side in (-1, 1):
		px_s = cx + side * 14
		py_s = cy - 7 + bob
		p_pts = [
			(px_s - side * 4, py_s - 4),
			(px_s + side * 7, py_s - 6),
			(px_s + side * 9, py_s + 2),
			(px_s - side * 2, py_s + 5),
		]
		cv.shaded_poly(p_pts, cloak_ramp[1:], lx=-0.5, ly=-0.8)
		cv.line(px_s - side * 3, py_s - 4, px_s + side * 7, py_s - 6, trim_gold[3], 1)
		cv.px(px_s + side * 3, py_s - 1, trim_gold[3])

	# --- Spectral Ribcage & Glowing Soul Heart inside open cloak ---
	cv.line(cx, cy - 2 + bob, cx, cy + 15 + bob, bone_ramp[1], 2)
	for r_i, ry_off in enumerate((0, 4, 8, 12)):
		rw = 8 - r_i
		cv.line(cx - rw, cy + ry_off + bob, cx - 2, cy + ry_off + 1 + bob, bone_ramp[2], 1)
		cv.line(cx + 2, cy + ry_off + 1 + bob, cx + rw, cy + ry_off + bob, bone_ramp[2], 1)
		cv.px(cx - rw, cy + ry_off + bob, bone_ramp[3])
		cv.px(cx + rw, cy + ry_off + bob, bone_ramp[1])
	# Pulsing astral soul heart
	hr = 3.2 + (0.6 if f in (1, 2) else 0.0)
	cv.ellipse(cx, cy + 5 + bob, hr, hr + 0.6, rgb("ff3678"))
	cv.ellipse(cx, cy + 5 + bob, 1.8, 2.2, rgb("ffd6ea"))
	cv.px(cx, cy + 4 + bob, WHITE)

	# --- Pointed Obsidian-Crimson Sovereign Hood ---
	hood_pts = [
		(cx, cy - 26 + bob),
		(cx + 12, cy - 18 + bob),
		(cx + 14, cy - 7 + bob),
		(cx + 8, cy - 2 + bob),
		(cx - 8, cy - 2 + bob),
		(cx - 14, cy - 7 + bob),
		(cx - 12, cy - 18 + bob),
	]
	cv.shaded_poly(hood_pts, cloak_ramp, lx=-0.55, ly=-0.7)
	# Hood dark shadow cavity
	cv.ellipse(cx, cy - 11 + bob, 8.2, 8.2, rgb("0c0514"))
	# Skeletal skull inside hood
	cv.shaded_ellipse(cx, cy - 12 + bob, 6.2, 5.4, bone_ramp, lx=-0.35, ly=-0.6)
	# Cheekbones & jaw teeth
	cv.rect(cx - 4, cy - 7 + bob, 8, 3, bone_ramp[1])
	for tx in (-3, -1, 1, 3):
		cv.px(cx + tx, cy - 7 + bob, bone_ramp[3])
		cv.px(cx + tx, cy - 5 + bob, rgb("12071a"))
	# Deep eye sockets + menacing angled brow + blazing incandescent eyes
	cv.ellipse(cx - 3, cy - 12 + bob, 2.4, 2.1, rgb("0e0412"))
	cv.ellipse(cx + 3, cy - 12 + bob, 2.4, 2.1, rgb("0e0412"))
	cv.line(cx - 5, cy - 14 + bob, cx - 1, cy - 13 + bob, rgb("0c0410"), 1)
	cv.line(cx + 5, cy - 14 + bob, cx + 1, cy - 13 + bob, rgb("0c0410"), 1)
	cv.px(cx - 3, cy - 12 + bob, rgb("ff3670"))
	cv.px(cx + 3, cy - 12 + bob, rgb("ff3670"))
	cv.px(cx - 2, cy - 12 + bob, eye_col)
	cv.px(cx + 2, cy - 12 + bob, eye_col)
	# Crisp vertical cloak shadow folds on flanks
	cv.line(cx - 16, cy + 2 + bob, cx - 20 - wave // 2, cy + 20 + bob, cloak_ramp[0], 1)
	cv.line(cx + 16, cy + 2 + bob, cx + 20 + wave // 2, cy + 20 + bob, cloak_ramp[0], 1)
	# Tiny nasal cavity
	cv.px(cx, cy - 9 + bob, rgb("100514"))
	# Hood rim highlight
	cv.curve((cx - 12, cy - 8 + bob), (cx, cy - 23 + bob), (cx + 12, cy - 8 + bob), cloak_ramp[4], 1)

	# --- Jagged Ancient Gold Crown atop Hood ---
	crown_y = cy - 22 + bob
	crown_pts = [
		(cx - 10, crown_y + 2),
		(cx - 12, crown_y - 6),
		(cx - 6, crown_y - 2),
		(cx - 4, crown_y - 9),
		(cx, crown_y - 4),
		(cx, crown_y - 11),
		(cx + 4, crown_y - 4),
		(cx + 6, crown_y - 9),
		(cx + 7, crown_y - 2),
		(cx + 12, crown_y - 6),
		(cx + 10, crown_y + 2),
	]
	cv.shaded_poly(crown_pts, trim_gold, lx=-0.45, ly=-0.75)
	cv.line(cx - 9, crown_y + 2, cx + 9, crown_y + 2, trim_gold[0], 1)
	# Center ruby gem in crown
	cv.rect(cx - 1, crown_y - 2, 3, 3, rgb("ff2464"))
	cv.px(cx, crown_y - 2, rgb("ffd8e8"))
	# Crown tips sparkle
	cv.px(cx, crown_y - 11, WHITE)
	if f in (0, 2):
		cv.px(cx - 12, crown_y - 6, trim_gold[4])
	else:
		cv.px(cx + 12, crown_y - 6, trim_gold[4])

	# --- Spectral clawed hands gripping the scythe ---
	for hx, hy in ((cx - 10, cy + 8 + bob), (cx + 10, cy + 2 + bob)):
		cv.ellipse(hx, hy, 3.2, 2.8, bone_ramp[2])
		cv.px(hx - 1, hy - 1, bone_ramp[3])
		cv.px(hx + 2, hy + 1, bone_ramp[0])

	cv.outline(INK_WARM)
	return cv


def draw_stone_colossus(f: int) -> Canvas:
	"""Stone Colossus: ancient monolithic carved temple idol eye with cracked stone
	eyelids, mossy crevices, gilded bronze rivets, forehead runes & blazing lava-gold iris."""
	cv = Canvas(80, 66, INK_WARM)
	cx, cy = 40, 34
	bob = [0, -1, 0, 1][f]

	stone = [rgb("362d2a"), rgb("54473e"), rgb("7d6c5a"), rgb("aa967b"), rgb("d6c3a1"), rgb("efe3c6")]
	bronze = [rgb("5c3518"), rgb("9e6126"), rgb("db9c38"), rgb("ffe078")]
	moss = [rgb("224a2b"), rgb("3f7d3e"), rgb("72b858")]
	lava = [rgb("5c1210"), rgb("b82818"), rgb("f2681c"), rgb("ffc438"), rgb("fff8cc")]

	# --- Sculpted Octagonal / Crowned Monolith Silhouette ---
	head_pts = [
		(cx - 20, cy - 26 + bob),
		(cx - 10, cy - 29 + bob),
		(cx + 10, cy - 29 + bob),
		(cx + 20, cy - 26 + bob),
		(cx + 34, cy - 13 + bob),
		(cx + 36, cy + 2 + bob),
		(cx + 30, cy + 18 + bob),
		(cx + 18, cy + 26 + bob),
		(cx - 18, cy + 26 + bob),
		(cx - 30, cy + 18 + bob),
		(cx - 36, cy + 2 + bob),
		(cx - 34, cy - 13 + bob),
	]
	cv.shaded_poly(head_pts, stone, lx=-0.5, ly=-0.75)

	# Chiseled outer temple frame & beveled crest
	crest_pts = [
		(cx - 24, cy - 22 + bob),
		(cx - 12, cy - 27 + bob),
		(cx + 12, cy - 27 + bob),
		(cx + 24, cy - 22 + bob),
		(cx + 20, cy - 14 + bob),
		(cx - 20, cy - 14 + bob),
	]
	cv.shaded_poly(crest_pts, stone[1:], lx=-0.4, ly=-0.9)
	# Heavy chin pedestal bevel
	chin_pts = [
		(cx - 24, cy + 15 + bob),
		(cx + 24, cy + 15 + bob),
		(cx + 17, cy + 24 + bob),
		(cx - 17, cy + 24 + bob),
	]
	cv.shaded_poly(chin_pts, stone[:4], lx=-0.3, ly=-0.8)

	# Side carved ear-buttresses with bronze rings
	for side in (-1, 1):
		bx = cx + side * 31
		cv.rect(bx - 3, cy - 10 + bob, 6, 20, stone[1 if side > 0 else 2])
		cv.rect(bx - 2, cy - 9 + bob, 4, 3, bronze[2])
		cv.rect(bx - 2, cy + 6 + bob, 4, 3, bronze[2])
		cv.px(bx, cy - 8 + bob, bronze[3])
		cv.px(bx, cy + 7 + bob, bronze[3])

	# Gilded bronze corner brackets & rivets
	for sx in (-1, 1):
		for sy in (-1, 1):
			rx = cx + sx * 24
			ry = cy + sy * 16 + bob
			cv.rect(rx - 2, ry - 2, 5, 5, bronze[0])
			cv.rect(rx - 1, ry - 1, 3, 3, bronze[2])
			cv.px(rx - 1, ry - 1, bronze[3])

	# Glowing carved forehead temple runes
	rune_col = lava[3] if f in (0, 2) else lava[4]
	cv.line(cx - 9, cy - 21 + bob, cx + 9, cy - 21 + bob, stone[0], 1)
	cv.line(cx - 8, cy - 20 + bob, cx + 8, cy - 20 + bob, lava[2], 1)
	for rx in (-6, 0, 6):
		cv.line(cx + rx, cy - 24 + bob, cx + rx, cy - 18 + bob, rune_col, 1)
	cv.px(cx, cy - 22 + bob, WHITE)

	# Weathered stone cracks & ancient moss patches
	cv.line(cx - 28, cy - 8 + bob, cx - 21, cy - 3 + bob, stone[0], 1)
	cv.line(cx - 21, cy - 3 + bob, cx - 25, cy + 2 + bob, stone[0], 1)
	cv.line(cx + 26, cy - 12 + bob, cx + 19, cy - 6 + bob, stone[0], 1)
	cv.line(cx + 12, cy + 16 + bob, cx + 16, cy + 23 + bob, stone[0], 1)
	# Moss hanging on upper-left & lower-right stone
	for mx, my, mw in ((cx - 24, cy - 22 + bob, 5), (cx - 18, cy - 25 + bob, 4), (cx + 18, cy + 17 + bob, 5)):
		cv.rect(mx, my, mw, 2, moss[1])
		cv.px(mx + 1, my, moss[2])
		cv.px(mx + 2, my + 2, moss[0])

	# --- Deep Chiseled Eye Socket ---
	cv.ellipse(cx, cy + 1 + bob, 23.0, 14.0, stone[0])
	cv.ellipse(cx, cy + 1 + bob, 20.5, 11.8, rgb("1a0a0e"))

	# --- Blazing Lava-Gold Sclera & Iris ---
	# Glowing amber-cream sclera
	cv.shaded_ellipse(cx, cy + 1 + bob, 18.5, 9.8, [rgb("8a2c14"), rgb("e87828"), rgb("ffd466"), rgb("fff4cc")], lx=-0.35, ly=-0.5)
	# Outer blazing iris ring
	iris_r = 9.5 + (0.6 if f in (1, 2) else 0.0)
	cv.shaded_ellipse(cx, cy + 1 + bob, iris_r, iris_r * 0.92, lava, lx=-0.3, ly=-0.45)
	# Fiery pupil core
	cv.ellipse(cx, cy + 1 + bob, 3.6, 6.2, rgb("24060a"))
	cv.ellipse(cx, cy + 1 + bob, 2.0, 4.2, lava[1])
	cv.px(cx, cy + 1 + bob, lava[3] if f % 2 == 0 else WHITE)
	# Crisp specular glint
	cv.rect(cx - 5, cy - 3 + bob, 3, 2, WHITE)
	cv.px(cx - 6, cy - 1 + bob, CREAM)

	# --- Heavy Cracked Stone Eyelids (Upper & Lower Brow Plates) ---
	upper_lid = [
		(cx - 22, cy - 4 + bob),
		(cx - 14, cy - 11 + bob),
		(cx, cy - 12 + bob),
		(cx + 14, cy - 11 + bob),
		(cx + 22, cy - 4 + bob),
		(cx + 15, cy - 6 + bob),
		(cx, cy - 7 + bob),
		(cx - 15, cy - 6 + bob),
	]
	cv.shaded_poly(upper_lid, stone[1:], lx=-0.4, ly=-0.8)
	cv.line(cx - 20, cy - 5 + bob, cx, cy - 7 + bob, stone[0], 1)
	cv.line(cx, cy - 7 + bob, cx + 20, cy - 5 + bob, stone[0], 1)

	lower_lid = [
		(cx - 20, cy + 8 + bob),
		(cx - 12, cy + 11 + bob),
		(cx + 12, cy + 11 + bob),
		(cx + 20, cy + 8 + bob),
		(cx + 15, cy + 14 + bob),
		(cx - 15, cy + 14 + bob),
	]
	cv.shaded_poly(lower_lid, stone[:4], lx=-0.3, ly=-0.6)

	cv.outline(INK_WARM)
	return cv


def draw_colossus_fist(f: int, hot: bool = False) -> Canvas:
	"""Monumental articulated stone gauntlet fist with 4 curled knuckles, inner thumb,
	gilded bronze wrist cuff with rivets, stone cracks & glowing central rune."""
	cv = Canvas(58, 54, INK_WARM)
	cx, cy = 29, 28
	pulse = [0, 1, 2, 1][f]

	if not hot:
		stone = [rgb("302826"), rgb("52453c"), rgb("7c6b58"), rgb("ab967c"), rgb("d9c5a3"), rgb("f2e6ca")]
		bronze = [rgb("5a3418"), rgb("9e6126"), rgb("db9c38"), rgb("ffe078")]
		rune = [rgb("b84418"), rgb("ff8828"), rgb("ffd852"), WHITE]
		crack_col = stone[0]
	else:
		stone = [rgb("381014"), rgb("6e1c1a"), rgb("b53420"), rgb("eb6228"), rgb("ffa642"), rgb("ffe68c")]
		bronze = [rgb("7a1e18"), rgb("cc4422"), rgb("ff8c38"), rgb("fff0a6")]
		rune = [rgb("d91e2c"), rgb("ff5c28"), rgb("ffe066"), WHITE]
		crack_col = rgb("ff7428") if f % 2 == 0 else rgb("ffd85c")

	# --- Sculpted Wrist Cuff at Top (Armored Bronze & Stone) ---
	wrist_pts = [
		(cx - 16, 6),
		(cx + 16, 6),
		(cx + 19, 15),
		(cx - 19, 15),
	]
	cv.shaded_poly(wrist_pts, bronze, lx=-0.5, ly=-0.7)
	# Rivets along wrist band
	for rx in (-12, -4, 4, 12):
		cv.rect(cx + rx - 1, 9, 3, 3, bronze[0])
		cv.px(cx + rx, 10, bronze[3])
	cv.line(cx - 18, 15, cx + 18, 15, stone[0], 1)

	# --- Massive Back-of-Hand Stone Gauntlet Body ---
	hand_pts = [
		(cx - 21, 15),
		(cx + 21, 15),
		(cx + 24, 24),
		(cx + 22, 36),
		(cx - 22, 36),
		(cx - 24, 24),
	]
	cv.shaded_poly(hand_pts, stone, lx=-0.55, ly=-0.7)

	# --- 4 Articulated Curled Stone Fingers / Knuckles along Bottom ---
	finger_xs = [cx - 16, cx - 6, cx + 5, cx + 15]
	for idx, fx in enumerate(finger_xs):
		fh = 13 if idx in (1, 2) else 11
		f_pts = [
			(fx - 5, 33),
			(fx + 5, 33),
			(fx + 4, 34 + fh),
			(fx - 4, 34 + fh),
		]
		cv.shaded_poly(f_pts, stone[:5], lx=-0.45, ly=-0.75)
		# Crisp knuckle ridge highlight & dark separation groove
		cv.line(fx - 4, 34, fx + 4, 34, stone[5], 1)
		cv.line(fx - 3, 35, fx + 3, 35, stone[4], 1)
		cv.line(fx - 5, 33, fx - 5, 33 + fh, stone[0], 1)
		# Bronze knuckle stud
		cv.rect(fx - 1, 37, 3, 3, bronze[1])
		cv.px(fx, 38, bronze[3])
		# Magma/shadow fissure on finger
		if hot:
			cv.line(fx, 34, fx, 33 + fh - 1, crack_col, 1)

	# --- Armored Inner Thumb (left side, curled gripping) ---
	thumb_pts = [
		(cx - 25, 22),
		(cx - 19, 20),
		(cx - 16, 33),
		(cx - 21, 38),
		(cx - 27, 33),
	]
	cv.shaded_poly(thumb_pts, stone[1:], lx=-0.6, ly=-0.6)
	cv.line(cx - 19, 22, cx - 17, 33, stone[0], 1)
	cv.px(cx - 23, 26, stone[5])

	# --- Cracks radiating across back of stone gauntlet ---
	cv.line(cx - 17, 18, cx - 9, 24, crack_col, 1)
	cv.line(cx + 16, 19, cx + 9, 25, crack_col, 1)
	cv.line(cx - 13, 32, cx - 7, 27, crack_col, 1)
	cv.line(cx + 13, 32, cx + 7, 27, crack_col, 1)
	if not hot:
		# Moss flecks on calm stone
		cv.rect(cx - 19, 16, 4, 2, rgb("427d3f"))
		cv.px(cx - 18, 16, rgb("78bd5c"))

	# --- Glowing Carved Rune Sigil on Back of Hand ---
	# Carved recessed diamond socket
	diamond_o = [(cx, 17), (cx + 9, 25), (cx, 33), (cx - 9, 25)]
	cv.poly(diamond_o, stone[0])
	diamond_m = [(cx, 19), (cx + 7, 25), (cx, 31), (cx - 7, 25)]
	cv.poly(diamond_m, rune[0])
	diamond_i = [(cx, 21), (cx + 5, 25), (cx, 29), (cx - 5, 25)]
	cv.poly(diamond_i, rune[1] if pulse == 0 else rune[2])
	cv.ellipse(cx, 25, 2.2 + pulse * 0.4, 2.2 + pulse * 0.4, rune[2])
	cv.px(cx, 25, WHITE)
	if hot and pulse >= 1:
		cv.spark(cx, 25, 3 + (pulse // 2), rune[2], WHITE)

	cv.outline(INK_WARM)
	return cv


def draw_root_hydra_bulb(f: int, mode: str = "open") -> Canvas:
	"""Root Hydra draconic floral bulb: gnarled bark roots, thorny emerald vines,
	bioluminescent leaves & glowing spores around a ferocious draconic eye (open/opening/closed)."""
	cv = Canvas(70, 64, INK_WOOD)
	cx, cy = 35, 32
	sway = [0, 1, 0, -1][f]

	bark = [rgb("1b1a16"), rgb("362e24"), rgb("594734"), rgb("826748"), rgb("ad8c62")]
	vine = [rgb("123022"), rgb("225c36"), rgb("3d9444"), rgb("78d658"), rgb("c4ff88")]
	bio = [rgb("1e8c78"), rgb("4ef2c4"), rgb("c8fff0")]
	flesh = [rgb("521222"), rgb("9c223c"), rgb("e0445e"), rgb("ff94a6")]
	iris = [rgb("7d1222"), rgb("d9263e"), rgb("ff6e38"), rgb("ffe05c"), WHITE]

	# --- Radiating Gnarled Roots & Thorny Tendrils ---
	root_angles = [0.2, 0.95, 1.75, 2.5, 3.3, 4.1, 4.95, 5.75]
	for i, ang in enumerate(root_angles):
		a = ang + sway * 0.04 * (1 if i % 2 == 0 else -1)
		r_len = 28 if i % 2 == 0 else 24
		mx = cx + math.cos(a + 0.18) * (r_len * 0.58)
		my = cy + math.sin(a + 0.18) * (r_len * 0.52)
		ex = cx + math.cos(a) * r_len
		ey = cy + math.sin(a) * (r_len * 0.88)
		cv.curve((cx, cy), (mx, my), (ex, ey), bark[1], 4)
		cv.curve((cx, cy), (mx - 1, my - 1), (ex, ey), bark[3], 1)
		# Sharp thorn offshoot
		tx = mx + math.cos(a + 0.7) * 5
		ty = my + math.sin(a + 0.7) * 5
		cv.line(mx, my, tx, ty, bark[4], 1)

	# --- Bioluminescent Petals / Fronds Framing the Bulb ---
	leaf_angles = [0.55, 1.35, 2.15, 2.95, 3.75, 4.55, 5.35, 6.1]
	for i, ang in enumerate(leaf_angles):
		a = ang - sway * 0.03
		lx0, ly0 = cx + math.cos(a) * 14, cy + math.sin(a) * 12
		lx1, ly1 = cx + math.cos(a - 0.25) * 23, cy + math.sin(a - 0.25) * 20
		lx2, ly2 = cx + math.cos(a) * 28, cy + math.sin(a) * 24
		lx3, ly3 = cx + math.cos(a + 0.25) * 23, cy + math.sin(a + 0.25) * 20
		cv.shaded_poly([(lx0, ly0), (lx1, ly1), (lx2, ly2), (lx3, ly3)], vine, lx=-0.5, ly=-0.7)
		# Glowing bioluminescent vein down center of leaf
		cv.line(lx0, ly0, lx2, ly2, bio[1] if (i + f) % 2 == 0 else vine[4], 1)
		cv.px(lx2, ly2, bio[2])

	# --- Armored Gnarled Root-Pod Shell ---
	cv.shaded_ellipse(cx, cy, 20.5, 17.5, bark, lx=-0.5, ly=-0.65)
	# Overlapping vine collar rings around eye rim
	cv.shaded_ellipse(cx, cy, 18.0, 15.0, vine[:4], lx=-0.45, ly=-0.65)

	if mode == "open":
		# Fleshy crimson inner petals/eyelid rim
		cv.shaded_ellipse(cx, cy, 15.2, 12.2, flesh, lx=-0.4, ly=-0.5)
		# Luminous pale-gold sclera
		cv.shaded_ellipse(cx, cy, 13.0, 9.6, [rgb("8a9e48"), rgb("d6e68a"), rgb("f8ffd4"), WHITE], lx=-0.35, ly=-0.55)
		# Ferocious crimson-amber draconic iris
		cv.shaded_ellipse(cx, cy, 7.8, 7.6, iris[:4], lx=-0.3, ly=-0.45)
		# Razor-sharp vertical draconic slit pupil
		slit_w = 2.0 if f in (0, 2) else 2.5
		cv.ellipse(cx, cy, slit_w, 6.4, rgb("1a050c"))
		cv.px(cx, cy - 1, iris[3])
		cv.px(cx, cy + 1, iris[2])
		# Wet glossy specular highlight
		cv.rect(cx - 5, cy - 4, 3, 2, WHITE)
		cv.px(cx - 6, cy - 2, bio[2])
		cv.px(cx + 4, cy + 3, rgb("ffd888"))
		# Upper thorny brow overhang
		cv.curve((cx - 16, cy - 3), (cx, cy - 15), (cx + 16, cy - 3), bark[2], 2)
		cv.curve((cx - 14, cy - 4), (cx, cy - 14), (cx + 14, cy - 4), vine[3], 1)
	elif mode == "opening":
		# Tight bark eyelids peeling apart with glowing golden slit
		cv.shaded_ellipse(cx, cy, 15.0, 11.5, bark[:4], lx=-0.4, ly=-0.6)
		cv.ellipse(cx, cy, 12.5, 4.2, flesh[1])
		cv.ellipse(cx, cy, 11.0, 2.4, iris[3])
		cv.line(cx - 9, cy, cx + 9, cy, WHITE if f % 2 == 0 else iris[3], 1)
		cv.px(cx, cy, iris[1])
	else:
		# Tightly coiled armored bark cocoon with diagonal interlocking root-claws & emerald bio-sap
		cv.shaded_ellipse(cx, cy, 15.5, 12.8, bark[:4], lx=-0.45, ly=-0.65)
		cv.curve((cx - 13, cy - 6), (cx - 1, cy + 1), (cx + 13, cy + 6), bark[0], 2)
		cv.curve((cx - 13, cy + 6), (cx + 1, cy - 1), (cx + 13, cy - 6), bark[0], 2)
		cv.curve((cx - 11, cy - 7), (cx - 1, cy - 1), (cx + 11, cy + 5), vine[3], 1)
		cv.curve((cx - 11, cy + 5), (cx + 1, cy - 2), (cx + 11, cy - 7), bio[1], 1)
		cv.ellipse(cx, cy, 2.4, 2.4, bio[1])
		cv.px(cx, cy, bio[2])

	# --- Floating Bioluminescent Spores ---
	for i, (ox, oy) in enumerate(((-24, -18), (24, -14), (-22, 18), (22, 17))):
		sy = oy + [0, -2, -1, 1][(f + i) % 4]
		cv.px(cx + ox, cy + sy, bio[1])
		if (f + i) % 2 == 0:
			cv.px(cx + ox, cy + sy - 1, bio[2])

	cv.outline(INK_WOOD)
	return cv


def draw_amaranth_captain(f: int) -> Canvas:
	"""Spectral Captain (Amaranth): ghostly corsair in tattered cerulean-turquoise armor,
	ornate gold-trimmed bicorne captain's hat with skull emblem & plume, glowing eyes,
	ethereal coattails & spectral cutlass."""
	cv = Canvas(70, 72, INK_TEAL)
	cx, cy = 34, 38
	bob = [0, -1, 0, 1][f]
	wave = [0, 2, 0, -2][f]

	coat = [rgb("0e2633"), rgb("184c5e"), rgb("26828e"), rgb("4ad1cc"), rgb("a6fff2")]
	armor = [rgb("182838"), rgb("2c4c64"), rgb("527d96"), rgb("96c4d8"), rgb("e4f8ff")]
	gold = [rgb("6e4414"), rgb("b87b22"), rgb("f2bd42"), rgb("ffe98a"), WHITE]
	hat_c = [rgb("121629"), rgb("242b4a"), rgb("3e4b73"), rgb("667ca6")]
	ghost_glow = rgb("78fff0") if f % 2 == 0 else rgb("c8fff8")

	# --- Curved Spectral Cutlass Held Out on Right ---
	# Pommel & handguard
	hx, hy = cx + 16, cy + 4 + bob
	cv.curve((hx + 2, hy - 2), (hx + 14, hy - 14), (hx + 10, hy - 28), coat[3], 3)
	cv.curve((hx + 2, hy - 2), (hx + 13, hy - 14), (hx + 9, hy - 27), coat[4], 1)
	cv.px(hx + 10, hy - 28, WHITE)
	# Ornate gold basket guard
	cv.ellipse(hx, hy, 4.0, 3.2, gold[2])
	cv.px(hx, hy - 1, gold[4])
	cv.line(hx - 2, hy + 2, hx - 5, hy + 5, gold[1], 2)

	# --- Tattered Ethereal Captain's Coat & Wisps ---
	coat_pts = [
		(cx - 12, cy - 8 + bob),
		(cx + 12, cy - 8 + bob),
		(cx + 20 + wave, cy + 10 + bob),
		(cx + 22 + wave, cy + 25 + bob),
		(cx + 13 + wave // 2, cy + 30 + bob),
		(cx + 8, cy + 20 + bob),
		(cx + 3, cy + 31 + bob),
		(cx - 3, cy + 21 + bob),
		(cx - 9, cy + 30 + bob),
		(cx - 14 - wave // 2, cy + 20 + bob),
		(cx - 21 - wave, cy + 26 + bob),
		(cx - 19 - wave, cy + 9 + bob),
	]
	cv.shaded_poly(coat_pts, coat, lx=-0.5, ly=-0.65)
	# Armored corsair breastplate + cross-belt sash
	cv.shaded_poly(
		[(cx - 9, cy - 7 + bob), (cx + 9, cy - 7 + bob), (cx + 8, cy + 12 + bob), (cx - 8, cy + 12 + bob)],
		armor,
		lx=-0.5,
		ly=-0.7,
	)
	# Diagonal gold baldric belt + buckle
	cv.line(cx - 8, cy - 6 + bob, cx + 8, cy + 10 + bob, gold[1], 2)
	cv.line(cx - 8, cy - 6 + bob, cx + 8, cy + 10 + bob, gold[3], 1)
	cv.rect(cx - 2, cy + 1 + bob, 5, 4, gold[2])
	cv.px(cx, cy + 2 + bob, ghost_glow)
	# Gilded corsair epaulettes with fringe
	for side in (-1, 1):
		ex = cx + side * 13
		ey = cy - 6 + bob
		cv.ellipse(ex, ey, 5.5, 3.2, gold[2])
		cv.ellipse(ex, ey - 1, 3.8, 1.8, gold[3])
		for fx in (-3, -1, 1, 3):
			cv.line(ex + fx, ey + 2, ex + fx, ey + 5, gold[1], 1)

	# --- Spectral Head & Glowing Face under Hat Brim ---
	# High dark corsair collar framing the head so face & torso separate crisply
	cv.shaded_poly(
		[(cx - 13, cy - 9 + bob), (cx - 8, cy - 15 + bob), (cx + 8, cy - 15 + bob), (cx + 13, cy - 9 + bob), (cx + 10, cy - 5 + bob), (cx - 10, cy - 5 + bob)],
		hat_c[:3],
		lx=-0.4,
		ly=-0.7,
	)
	cv.ellipse(cx, cy - 12 + bob, 8.2, 6.8, rgb("061018"))
	# Spectral skull jaw & misty beard wisps
	cv.shaded_poly(
		[(cx - 6, cy - 11 + bob), (cx + 6, cy - 11 + bob), (cx + 5, cy - 6 + bob), (cx, cy - 3 + bob), (cx - 5, cy - 6 + bob)],
		[rgb("143848"), coat[2], coat[3]],
		lx=-0.35,
		ly=-0.5,
	)
	# Dark eye hollows + blazing cyan-white spectral eyes
	cv.rect(cx - 6, cy - 15 + bob, 4, 3, rgb("050c14"))
	cv.rect(cx + 2, cy - 15 + bob, 4, 3, rgb("050c14"))
	cv.rect(cx - 5, cy - 14 + bob, 3, 2, ghost_glow)
	cv.rect(cx + 2, cy - 14 + bob, 3, 2, ghost_glow)
	cv.px(cx - 4, cy - 14 + bob, WHITE)
	cv.px(cx + 3, cy - 14 + bob, WHITE)
	# Crisp dark ink separation below collar
	cv.line(cx - 9, cy - 6 + bob, cx + 9, cy - 6 + bob, INK_TEAL, 1)

	# --- Iconic Bicorne / Tricorne Pirate Captain Hat ---
	hat_y = cy - 18 + bob
	hat_pts = [
		(cx - 23, hat_y + 2),
		(cx - 14, hat_y - 9),
		(cx, hat_y - 12),
		(cx + 14, hat_y - 9),
		(cx + 23, hat_y + 2),
		(cx + 13, hat_y + 4),
		(cx - 13, hat_y + 4),
	]
	cv.shaded_poly(hat_pts, hat_c, lx=-0.45, ly=-0.8)
	# Gold hat trim along brim
	cv.curve((cx - 22, hat_y + 1), (cx, hat_y - 12), (cx + 22, hat_y + 1), gold[2], 1)
	cv.curve((cx - 19, hat_y + 2), (cx, hat_y - 10), (cx + 19, hat_y + 2), gold[3], 1)
	# Skull emblem on front of hat
	cv.ellipse(cx, hat_y - 3, 3.6, 3.2, rgb("e8f8ff"))
	cv.px(cx - 1, hat_y - 3, rgb("101824"))
	cv.px(cx + 1, hat_y - 3, rgb("101824"))
	cv.px(cx, hat_y - 1, rgb("101824"))
	# Flowing turquoise spectral plume from hat side
	cv.curve((cx - 13, hat_y - 8), (cx - 23, hat_y - 16 + wave // 2), (cx - 27, hat_y - 7 + wave), coat[3], 3)
	cv.curve((cx - 14, hat_y - 8), (cx - 22, hat_y - 15 + wave // 2), (cx - 25, hat_y - 8 + wave), coat[4], 1)

	# Front spectral gauntlet gripping coat/pistol energy
	cv.ellipse(cx - 13, cy + 6 + bob, 3.4, 3.0, armor[3])
	cv.px(cx - 14, cy + 5 + bob, WHITE)

	cv.outline(INK_TEAL)
	return cv


def draw_cataclysm_core(f: int) -> Canvas:
	"""Cataclysm Core: floating obsidian-crimson crystal monolith heart with sharp
	volcanic spires, blazing magenta-crimson eye core & orbiting golden runic rings."""
	cv = Canvas(80, 80, INK_DARK)
	cx, cy = 40, 40
	pulse = [0, 1, 2, 1][f]
	rot = f * (math.pi * 0.25)

	obs = [rgb("160e20"), rgb("2c1c3b"), rgb("4c3261"), rgb("7c5994"), rgb("b596cc")]
	core = [rgb("590a2c"), rgb("b81658"), rgb("ff3d86"), rgb("ffa6cb"), WHITE]
	rune_gold = [rgb("8c4814"), rgb("e08e26"), rgb("ffdc66"), WHITE]
	arcane = [rgb("22649e"), rgb("48d4ff"), rgb("d6f8ff")]

	# --- Back Half of Orbiting Golden Runic Rings (continuous beveled arcs) ---
	for ring_i, (rx, ry, tilt) in enumerate(((35.0, 12.5, 0.36), (35.0, 12.5, -0.36))):
		for step in range(96):
			a = step * math.tau / 96.0 + rot * (1 if ring_i == 0 else -1)
			px0 = math.cos(a) * rx
			py0 = math.sin(a) * ry
			if py0 >= 0:
				continue  # back half only here
			xr = cx + px0 * math.cos(tilt) - py0 * math.sin(tilt)
			yr = cy + px0 * math.sin(tilt) + py0 * math.cos(tilt)
			cv.px(xr, yr - 1, rune_gold[0])
			cv.px(xr, yr, rune_gold[1] if (step % 8) != 0 else rune_gold[2])
			cv.px(xr, yr + 1, rune_gold[0])

	# --- 4 Sharp Floating Volcanic Obsidian Crystal Spires ---
	spire_dirs = [(0, -1), (0, 1), (-1, 0), (1, 0)]
	for dx, dy in spire_dirs:
		off = 17 + (1 if pulse >= 1 else 0)
		bx, by = cx + dx * off, cy + dy * off
		tx, ty = cx + dx * (off + 16), cy + dy * (off + 16)
		px_v, py_v = -dy * 6.5, dx * 6.5
		pts = [(tx, ty), (bx + px_v, by + py_v), (cx + dx * 9, cy + dy * 9), (bx - px_v, by - py_v)]
		cv.shaded_poly(pts, obs, lx=-0.5, ly=-0.7)
		# Glowing crimson magma vein along spire center
		cv.line(cx + dx * 12, cy + dy * 12, cx + dx * (off + 9), cy + dy * (off + 9), core[2], 1)
		cv.px(cx + dx * (off + 10), cy + dy * (off + 10), core[3])

	# Diagonal faceted obsidian armor plates
	for sx in (-1, 1):
		for sy in (-1, 1):
			pts = [
				(cx + sx * 10, cy + sy * 10),
				(cx + sx * 22, cy + sy * 14),
				(cx + sx * 20, cy + sy * 22),
				(cx + sx * 12, cy + sy * 20),
			]
			cv.shaded_poly(pts, obs[1:], lx=-0.5, ly=-0.7)
			cv.px(cx + sx * 17, cy + sy * 17, arcane[1])

	# --- Central Octagonal Obsidian Core Housing ---
	housing = [
		(cx, cy - 20),
		(cx + 15, cy - 13),
		(cx + 20, cy),
		(cx + 15, cy + 13),
		(cx, cy + 20),
		(cx - 15, cy + 13),
		(cx - 20, cy),
		(cx - 15, cy - 13),
	]
	cv.shaded_poly(housing, obs, lx=-0.5, ly=-0.75)

	# --- Blazing Faceted Magenta-Crimson Cataclysm Heart ---
	gem_o = [(cx, cy - 15), (cx + 13, cy), (cx, cy + 15), (cx - 13, cy)]
	cv.shaded_poly(gem_o, core[:4], lx=-0.45, ly=-0.65)
	# Bright inner facets
	cv.poly([(cx, cy - 13), (cx + 7, cy - 2), (cx, cy + 2), (cx - 7, cy - 2)], core[3])
	cv.ellipse(cx, cy, 6.2 + pulse * 0.5, 6.2 + pulse * 0.5, core[2])
	# Slit cosmic eye inside core
	cv.ellipse(cx, cy, 2.2, 6.0, rgb("240414"))
	cv.ellipse(cx, cy, 1.2, 3.6, core[4] if pulse >= 1 else core[3])
	cv.px(cx - 4, cy - 5, WHITE)
	cv.px(cx - 3, cy - 6, WHITE)

	# --- Front Half of Orbiting Golden Runic Rings (solid dark-edged golden bands) ---
	for ring_i, (rx, ry, tilt) in enumerate(((35.0, 12.5, 0.36), (35.0, 12.5, -0.36))):
		# Dark outline pass first so ring floats cleanly over the core
		for step in range(96):
			a = step * math.tau / 96.0 + rot * (1 if ring_i == 0 else -1)
			px0 = math.cos(a) * rx
			py0 = math.sin(a) * ry
			if py0 < 0:
				continue
			xr = cx + px0 * math.cos(tilt) - py0 * math.sin(tilt)
			yr = cy + px0 * math.sin(tilt) + py0 * math.cos(tilt)
			cv.px(xr, yr - 1, INK_DARK)
			cv.px(xr, yr + 2, INK_DARK)
		for step in range(96):
			a = step * math.tau / 96.0 + rot * (1 if ring_i == 0 else -1)
			px0 = math.cos(a) * rx
			py0 = math.sin(a) * ry
			if py0 < 0:
				continue
			xr = cx + px0 * math.cos(tilt) - py0 * math.sin(tilt)
			yr = cy + px0 * math.sin(tilt) + py0 * math.cos(tilt)
			col = WHITE if (step % 12) == 0 else rune_gold[2]
			cv.px(xr, yr, col)
			cv.px(xr, yr + 1, rune_gold[1])

	cv.outline(INK_DARK)
	return cv


def draw_cataclysm_orb(f: int) -> Canvas:
	"""Faceted sapphire-cyan arcane shield orb for Cataclysm Core."""
	cv = Canvas(24, 24, INK_TEAL)
	cx, cy = 12, 12
	ramp = [rgb("103c66"), rgb("2284c9"), rgb("5ce8ff"), rgb("ccf8ff"), WHITE]
	pts = [
		(cx, cy - 9),
		(cx + 7, cy - 4),
		(cx + 8, cy + 2),
		(cx + 4, cy + 8),
		(cx - 4, cy + 8),
		(cx - 8, cy + 2),
		(cx - 7, cy - 4),
	]
	cv.shaded_poly(pts, ramp[:4], lx=-0.55, ly=-0.65)
	# Crisp inner diamond facet
	cv.poly([(cx, cy - 6), (cx + 4, cy), (cx, cy + 6), (cx - 4, cy)], ramp[3 if f % 2 == 0 else 2])
	cv.px(cx, cy, WHITE)
	cv.px(cx - 3, cy - 4, WHITE)
	cv.px(cx - 2, cy - 5, WHITE)
	cv.outline(INK_TEAL)
	return cv


# =============================================================================
# 2. THE 10 NEW ENEMY FAMILIES (+ KEY SUBTYPES)
# =============================================================================

def draw_slime(f: int, variant: str = "green") -> Canvas:
	"""Translucent jelly slime with glossy specular highlight, internal bubbles,
	glowing acid/magma/ice-crystal core & bouncy squish animation."""
	cv = Canvas(34, 28, INK_TEAL if variant != "red" else INK_WARM)
	cx = 17
	sqx = [1.0, 1.12, 0.96, 0.90][f]
	sqy = [1.0, 0.86, 1.06, 1.12][f]
	base_y = 23

	if variant == "green":
		gel = [rgb("144a2a"), rgb("22873e"), rgb("48d45e"), rgb("9cff88"), rgb("e4ffcf")]
		core_c = [rgb("94ff2e"), rgb("e8ff8c"), WHITE]
		eye_c = rgb("102418")
	elif variant == "red":
		gel = [rgb("4d101c"), rgb("9e1c28"), rgb("eb442c"), rgb("ff8c48"), rgb("ffe094")]
		core_c = [rgb("ff661c"), rgb("ffe266"), WHITE]
		eye_c = rgb("26080c")
	else:  # blue frost
		gel = [rgb("12325c"), rgb("1e6cb8"), rgb("44b8f5"), rgb("9ef0ff"), rgb("ebfcff")]
		core_c = [rgb("6ee8ff"), rgb("d6ffff"), WHITE]
		eye_c = rgb("0d1c36")

	rx = 11.5 * sqx
	ry = 9.0 * sqy
	cy = base_y - ry + 2.0

	# Main jelly dome (flat bottom puddle)
	for y in range(int(cy - ry - 2), base_y + 2):
		for x in range(int(cx - rx - 2), int(cx + rx + 2)):
			if y > base_y:
				continue
			nx = (x - cx) / max(1.0, rx)
			ny = (y - cy) / max(1.0, ry)
			# Slightly wider skirt at bottom
			skirt = 1.0 + max(0.0, ny) * 0.16
			if (nx / skirt) ** 2 + ny * ny <= 1.0:
				nz = math.sqrt(max(0.0, 1.0 - min(1.0, (nx / skirt) ** 2 + ny * ny)))
				lit = nx * -0.5 + ny * -0.65 + nz * 0.65
				v = max(0.0, min(0.999, (lit + 0.35) / 1.4))
				idx = min(3, int(v * 3.6))
				if y >= base_y - 1:
					idx = 0
				cv.px(x, y, gel[idx])

	# Glowing translucent inner core (acid / lava / ice crystal)
	cv.ellipse(cx, cy + 1, 4.2, 3.4, core_c[0])
	cv.ellipse(cx, cy + 1, 2.2, 1.8, core_c[1])
	# Internal rising bubbles
	b1y = cy + 2 - f
	b2y = cy - 1 - ((f + 2) % 4) * 0.7
	cv.px(cx - 5, b1y, gel[4])
	cv.px(cx + 5, b2y, gel[3])

	# Variant flair: frost crystal spikes on blue, lava ember sparks on red, acid drips on green
	if variant == "blue":
		for sx, sy, h in ((-6, cy - ry + 2, 5), (1, cy - ry, 6), (7, cy - ry + 3, 4)):
			cv.poly([(cx + sx - 2, sy + 2), (cx + sx, sy - h), (cx + sx + 2, sy + 2)], gel[3])
			cv.line(cx + sx, sy - h, cx + sx, sy + 1, WHITE, 1)
	elif variant == "red":
		cv.px(cx - 4, cy - ry - 1 - (f % 2), core_c[1])
		cv.px(cx + 4, cy - ry - (1 if f in (1, 2) else 0), core_c[0])
		cv.line(cx - 5, base_y - 2, cx - 2, base_y - 5, core_c[1], 1)
	else:
		cv.px(cx - 8, base_y - 1, gel[3])
		cv.px(cx + 8, base_y - 1, gel[2])

	# Glossy specular highlight arc on upper-left jelly
	cv.curve((cx - rx * 0.65, cy - ry * 0.1), (cx - rx * 0.45, cy - ry * 0.72), (cx - rx * 0.05, cy - ry * 0.76), gel[4], 1)
	cv.px(cx - rx * 0.52, cy - ry * 0.52, WHITE)
	cv.px(cx - rx * 0.42, cy - ry * 0.62, WHITE)

	# Expressive fierce-cute eyes
	ey = int(round(cy + 1))
	cv.rect(cx - 5, ey - 1, 3, 3, eye_c)
	cv.rect(cx + 3, ey - 1, 3, 3, eye_c)
	cv.px(cx - 5, ey - 1, WHITE)
	cv.px(cx + 3, ey - 1, WHITE)

	cv.outline()
	return cv


def draw_bat(f: int, variant: str = "eye") -> Canvas:
	"""Bat family: scalloped beating membranous wings + distinct body per subtype:
	  eye: hypnotic golden-crimson cyclops eye + fangs
	  bomb / super_bomb: cast-iron bomb shell with burning sizzling fuse & sparks
	  crow: sleek dark-feathered nocturnal raven with hooked gold beak & fanned tail."""
	w = 46 if variant == "super_bomb" else 44
	h = 34 if "bomb" in variant else 30
	cv = Canvas(w, h, INK_DARK)
	cx, cy = w // 2, h // 2 + (1 if "bomb" in variant else 0)
	# 4-frame full wingbeat: up, mid-high, down, mid-low
	wing_tip_y = [-10, -2, 9, 1][f]
	wing_mid_y = [-6, -2, 5, 0][f]
	bob = [1, 0, -1, 0][f]

	if variant == "crow":
		feath = [rgb("121524"), rgb("222a42"), rgb("3a4a6e"), rgb("667ea6"), rgb("a4bfe0")]
		beak = [rgb("9e6018"), rgb("f0ad32"), rgb("ffea88")]
		# Layered feathered wings
		for side in (-1, 1):
			wpts = [
				(cx + side * 4, cy - 2 + bob),
				(cx + side * 12, cy - 4 + wing_mid_y + bob),
				(cx + side * 20, cy - 2 + wing_tip_y + bob),
				(cx + side * 17, cy + 4 + wing_tip_y // 2 + bob),
				(cx + side * 12, cy + 5 + wing_mid_y // 2 + bob),
				(cx + side * 5, cy + 4 + bob),
			]
			cv.shaded_poly(wpts, feath[:4], lx=-0.4, ly=-0.75)
			# Primary feather tips
			cv.line(cx + side * 14, cy + wing_tip_y // 2 + bob, cx + side * 19, cy + 2 + wing_tip_y + bob, feath[4], 1)
			cv.line(cx + side * 6, cy - 2 + bob, cx + side * 19, cy - 2 + wing_tip_y + bob, feath[3], 1)
		# Fanned tail
		cv.shaded_poly([(cx - 5, cy + 5 + bob), (cx + 5, cy + 5 + bob), (cx + 7, cy + 12 + bob), (cx - 7, cy + 12 + bob)], feath[:3])
		# Sleek avian torso & head
		cv.shaded_ellipse(cx, cy + 1 + bob, 6.2, 6.8, feath[:4], lx=-0.45, ly=-0.65)
		cv.shaded_ellipse(cx + 2, cy - 4 + bob, 4.6, 4.2, feath[1:5], lx=-0.45, ly=-0.7)
		# Sharp hooked gold beak facing right
		cv.poly([(cx + 5, cy - 5 + bob), (cx + 12, cy - 3 + bob), (cx + 9, cy - 1 + bob), (cx + 5, cy - 1 + bob)], beak[1])
		cv.line(cx + 6, cy - 5 + bob, cx + 11, cy - 3 + bob, beak[2], 1)
		# Piercing amber-red eye
		cv.rect(cx + 2, cy - 5 + bob, 2, 2, rgb("ff3c48"))
		cv.px(cx + 3, cy - 5 + bob, rgb("ffe680"))
		cv.outline(INK_DARK)
		return cv

	# --- Membranous Scalloped Bat Wings (eye / bomb / super_bomb) ---
	if variant == "eye":
		wing_m = [rgb("2a144d"), rgb("54248c"), rgb("8842cc"), rgb("be80ff")]
		body_r = [rgb("22103b"), rgb("481e78"), rgb("7d3cb8"), rgb("b575f0")]
	elif variant == "bomb":
		wing_m = [rgb("40141c"), rgb("8a242c"), rgb("d94836"), rgb("ff8c52")]
		body_r = [rgb("1e222e"), rgb("384254"), rgb("5d6e87"), rgb("94a8c4")]
	else:  # super_bomb
		wing_m = [rgb("4a0c24"), rgb("9c183c"), rgb("eb3058"), rgb("ff849e")]
		body_r = [rgb("241824"), rgb("4c2c38"), rgb("8a4448"), rgb("d99a38")]

	for side in (-1, 1):
		wx_out = 21 if variant == "super_bomb" else 19
		wpts = [
			(cx + side * 5, cy - 2 + bob),
			(cx + side * 12, cy - 5 + wing_mid_y + bob),
			(cx + side * wx_out, cy - 1 + wing_tip_y + bob),
			(cx + side * (wx_out - 4), cy + 5 + wing_tip_y // 2 + bob),
			(cx + side * 11, cy + 4 + wing_mid_y // 2 + bob),
			(cx + side * 6, cy + 5 + bob),
		]
		cv.shaded_poly(wpts, wing_m, lx=-0.45, ly=-0.7)
		# Wing bone strut & scalloped tips
		cv.line(cx + side * 5, cy - 2 + bob, cx + side * 12, cy - 5 + wing_mid_y + bob, wing_m[3], 1)
		cv.line(cx + side * 12, cy - 5 + wing_mid_y + bob, cx + side * wx_out, cy - 1 + wing_tip_y + bob, wing_m[3], 1)
		cv.line(cx + side * 12, cy - 5 + wing_mid_y + bob, cx + side * 14, cy + 4 + wing_tip_y // 2 + bob, wing_m[0], 1)

	if variant == "eye":
		# Pointed bat ears
		for side in (-1, 1):
			cv.poly([(cx + side * 3, cy - 6 + bob), (cx + side * 7, cy - 12 + bob), (cx + side * 7, cy - 4 + bob)], body_r[2])
			cv.px(cx + side * 6, cy - 9 + bob, rgb("ff78b4"))
		# Furry round bat body
		cv.shaded_ellipse(cx, cy + 1 + bob, 7.2, 7.0, body_r, lx=-0.45, ly=-0.65)
		# Big hypnotic glowing cyclops eye!
		cv.ellipse(cx, cy + bob, 5.2, 4.6, rgb("140822"))
		cv.shaded_ellipse(cx, cy + bob, 4.2, 3.6, [rgb("d99824"), rgb("ffe066"), WHITE], lx=-0.35, ly=-0.5)
		cv.ellipse(cx, cy + bob, 1.5, 2.8, rgb("d91a44"))
		cv.px(cx, cy + bob, rgb("24040e"))
		cv.px(cx - 2, cy - 2 + bob, WHITE)
		# Little fangs
		cv.px(cx - 2, cy + 6 + bob, WHITE)
		cv.px(cx + 2, cy + 6 + bob, WHITE)
	else:
		# Cast-iron bomb body
		br = 8.4 if variant == "super_bomb" else 7.4
		cv.shaded_ellipse(cx, cy + 2 + bob, br, br - 0.4, body_r, lx=-0.5, ly=-0.65)
		# Metal collar cap on top
		cv.rect(cx - 3, cy - br + bob, 6, 3, body_r[2])
		cv.px(cx - 2, cy - br + bob, body_r[3])
		# Burning sizzling fuse & animated sparks!
		cv.curve((cx, cy - br + bob), (cx + 2, cy - br - 4 + bob), (cx + 5, cy - br - 5 + bob), rgb("b58a58"), 1)
		spark_x, spark_y = cx + 5 + (1 if f % 2 == 0 else 0), cy - br - 5 + bob - (f % 2)
		cv.spark(spark_x, spark_y, 2 if f % 2 == 0 else 3, rgb("ff6624"), WHITE)
		if variant == "super_bomb":
			# Gold warhead bands + skull emblem + horns
			cv.line(cx - 7, cy + 2 + bob, cx + 7, cy + 2 + bob, rgb("f0b438"), 1)
			cv.poly([(cx - 6, cy - 4 + bob), (cx - 10, cy - 9 + bob), (cx - 3, cy - 6 + bob)], rgb("ffe078"))
			cv.poly([(cx + 6, cy - 4 + bob), (cx + 10, cy - 9 + bob), (cx + 3, cy - 6 + bob)], rgb("ffe078"))
			cv.ellipse(cx, cy + 2 + bob, 3.8, 3.2, rgb("fff2d4"))
			cv.px(cx - 1, cy + 2 + bob, rgb("ff2448"))
			cv.px(cx + 1, cy + 2 + bob, rgb("ff2448"))
		else:
			# Angry glowing bomb eyes
			cv.rect(cx - 4, cy + 1 + bob, 2, 2, rgb("ff9428"))
			cv.rect(cx + 2, cy + 1 + bob, 2, 2, rgb("ff9428"))
			cv.px(cx - 3, cy + 1 + bob, WHITE)
			cv.px(cx + 3, cy + 1 + bob, WHITE)
			cv.px(cx - 4, cy - 2 + bob, rgb("d6e8ff"))

	cv.outline(INK_DARK)
	return cv


def draw_archer(f: int, variant: str = "archer") -> Canvas:
	"""Hooded skeletal sentinel archer matching hero scale (~40px tall) with skull face,
	cloak, ribcage, quiver, drawn recurved bow & glowing arrow tip.
	Variants: archer, jester, boss_archer."""
	w = 42 if variant == "boss_archer" else 38
	h = 46 if variant == "boss_archer" else 44
	cv = Canvas(w, h, INK_DARK)
	cx = w // 2 - 2
	base_y = h - 4
	bob = [0, -1, 0, 1][f]
	step = [0, 1, 0, -1][f]

	bone = [rgb("5a6073"), rgb("9aa4ba"), rgb("dce6f5"), WHITE]
	if variant == "jester":
		cloak = [rgb("401038"), rgb("8c1c6e"), rgb("d9389c"), rgb("ff88d4")]
		accent = [rgb("9e6414"), rgb("f2bd38"), rgb("fff088")]
		eye_c = rgb("ffe052")
	elif variant == "boss_archer":
		cloak = [rgb("38101c"), rgb("7c162e"), rgb("c92646"), rgb("ff647c")]
		accent = [rgb("8a5012"), rgb("e09c28"), rgb("ffe670"), WHITE]
		eye_c = rgb("ff4468")
	else:
		cloak = [rgb("182238"), rgb("2c4066"), rgb("48699e"), rgb("84aedc")]
		accent = [rgb("226878"), rgb("54d9ff"), rgb("d6faff")]
		eye_c = rgb("ff5874") if f % 2 == 0 else rgb("ffa4b8")

	# --- Quiver behind back ---
	cv.line(cx - 8, base_y - 26 + bob, cx - 3, base_y - 16 + bob, rgb("6e4424"), 3)
	cv.px(cx - 9, base_y - 28 + bob, WHITE)
	cv.px(cx - 7, base_y - 27 + bob, accent[1])

	# --- Skeletal Legs & Boots ---
	lx1, lx2 = cx - 4 - step, cx + 3 + step
	cv.line(cx - 3, base_y - 12 + bob, lx1, base_y - 2, bone[1], 2)
	cv.line(cx + 2, base_y - 12 + bob, lx2, base_y - 2, bone[1], 2)
	cv.rect(lx1 - 2, base_y - 3, 5, 3, cloak[0])
	cv.rect(lx2 - 1, base_y - 3, 5, 3, cloak[0])
	cv.px(lx1, base_y - 3, cloak[2])
	cv.px(lx2 + 1, base_y - 3, cloak[2])

	# --- Tattered Flowing Cloak & Tunic ---
	cape_pts = [
		(cx - 6, base_y - 27 + bob),
		(cx + 5, base_y - 27 + bob),
		(cx + 8, base_y - 11 + bob),
		(cx - 11 - step, base_y - 8 + bob),
		(cx - 10, base_y - 19 + bob),
	]
	cv.shaded_poly(cape_pts, cloak, lx=-0.5, ly=-0.7)
	# Ribcage / Armored Chest
	cv.rect(cx - 4, base_y - 24 + bob, 8, 11, cloak[0])
	for ry in (base_y - 23 + bob, base_y - 20 + bob, base_y - 17 + bob):
		cv.line(cx - 3, ry, cx + 3, ry, bone[2] if variant == "archer" else accent[1], 1)
	# Belt
	cv.rect(cx - 5, base_y - 14 + bob, 10, 2, accent[0])
	cv.px(cx, base_y - 14 + bob, accent[2])

	# --- Head: Hooded Skull / Jester Cap / Royal Crown ---
	hy = base_y - 31 + bob
	if variant == "jester":
		# Twin horned harlequin cap with gold bells
		cv.shaded_poly([(cx - 5, hy - 3), (cx - 13, hy - 10 + step), (cx - 9, hy - 1), (cx - 3, hy)], cloak, lx=-0.4, ly=-0.7)
		cv.shaded_poly([(cx + 2, hy - 4), (cx + 12, hy - 9 - step), (cx + 8, hy - 1), (cx + 3, hy)], accent, lx=-0.4, ly=-0.7)
		cv.ellipse(cx - 13, hy - 9 + step, 2.0, 2.0, accent[2])
		cv.ellipse(cx + 12, hy - 8 - step, 2.0, 2.0, accent[2])
		# Grinning jester skull mask
		cv.shaded_ellipse(cx, hy, 5.5, 5.2, bone, lx=-0.35, ly=-0.6)
		cv.px(cx - 2, hy - 1, rgb("14081a"))
		cv.px(cx + 2, hy - 1, rgb("14081a"))
		cv.px(cx + 2, hy - 1, eye_c)
		cv.line(cx - 2, hy + 2, cx + 3, hy + 2, rgb("8c1c6e"), 1)
	else:
		# Pointed hood
		hood_pts = [
			(cx - 7, hy + 2),
			(cx - 8, hy - 4),
			(cx - 2, hy - 9),
			(cx + 5, hy - 6),
			(cx + 6, hy + 2),
		]
		cv.shaded_poly(hood_pts, cloak, lx=-0.5, ly=-0.7)
		# Dark hood shadow + crisp skull face looking right
		cv.ellipse(cx + 1, hy, 5.0, 4.8, rgb("0a0814"))
		cv.shaded_ellipse(cx + 2, hy, 3.8, 3.6, bone, lx=-0.3, ly=-0.6)
		cv.rect(cx + 1, hy - 2, 2, 2, rgb("0a0814"))
		cv.rect(cx + 4, hy - 2, 2, 2, rgb("0a0814"))
		cv.px(cx + 4, hy - 1, eye_c)
		cv.px(cx + 1, hy - 1, eye_c)
		cv.line(cx, hy + 3, cx + 5, hy + 3, INK_DARK, 1)
		if variant == "boss_archer":
			# Royal gold crown atop hood
			cy_c = hy - 7
			cv.shaded_poly(
				[(cx - 6, cy_c + 2), (cx - 7, cy_c - 4), (cx - 2, cy_c - 1), (cx, cy_c - 6), (cx + 3, cy_c - 1), (cx + 7, cy_c - 4), (cx + 6, cy_c + 2)],
				accent,
				lx=-0.4,
				ly=-0.8,
			)
			cv.px(cx, cy_c - 6, WHITE)
			# Gold pauldron
			cv.ellipse(cx - 4, base_y - 24 + bob, 3.6, 2.6, accent[2])

	# --- Drawn Recurved Bow & Glowing Nocked Arrow Pointing Forward ---
	bx = cx + 10
	by = base_y - 21 + bob
	# Skeletal arms holding bow & pulling string
	cv.line(cx + 3, base_y - 22 + bob, bx, by, bone[2], 2)
	cv.line(cx - 1, base_y - 21 + bob, cx + 5, by + 1, bone[1], 1)
	# Bow limbs (curved)
	bow_col = accent[1] if variant == "boss_archer" else rgb("a86834")
	bow_hi = accent[2] if variant == "boss_archer" else rgb("e0a458")
	cv.curve((bx - 2, by - 10), (bx + 5, by), (bx - 2, by + 10), bow_col, 2)
	cv.curve((bx - 1, by - 9), (bx + 4, by), (bx - 1, by + 9), bow_hi, 1)
	# Bowstring pulled back
	cv.line(bx - 2, by - 9, cx + 5, by, rgb("ccd6e6"), 1)
	cv.line(cx + 5, by, bx - 2, by + 9, rgb("ccd6e6"), 1)
	# Arrow shaft + glowing arrowhead
	cv.line(cx + 5, by, bx + 7, by, rgb("f0e6d2"), 1)
	cv.poly([(bx + 5, by - 2), (bx + 10, by), (bx + 5, by + 2)], accent[1])
	cv.px(bx + 8, by, WHITE)

	cv.outline(INK_DARK)
	return cv


def draw_archer_wings(f: int) -> Canvas:
	"""Flapping feathered/skeletal pixel wings overlay for Winged Archers."""
	cv = Canvas(54, 34, INK_DARK)
	cx, cy = 27, 17
	tip_y = [-11, -3, 8, 0][f]
	mid_y = [-6, -1, 4, 0][f]
	wing = [rgb("4c5c78"), rgb("8ca4c4"), rgb("d2e6f8"), WHITE]
	for side in (-1, 1):
		pts = [
			(cx + side * 6, cy - 2),
			(cx + side * 14, cy - 6 + mid_y),
			(cx + side * 24, cy - 2 + tip_y),
			(cx + side * 20, cy + 5 + tip_y // 2),
			(cx + side * 14, cy + 7 + mid_y // 2),
			(cx + side * 7, cy + 4),
		]
		cv.shaded_poly(pts, wing, lx=-0.4, ly=-0.8)
		# Distinct feather notches / bone ribs
		cv.line(cx + side * 7, cy - 1, cx + side * 22, cy - 1 + tip_y, wing[3], 1)
		cv.line(cx + side * 11, cy + 1, cx + side * 19, cy + 4 + tip_y // 2, wing[0], 1)
	cv.outline(INK_DARK)
	return cv


def draw_mimic(f: int, awake: bool = False) -> Canvas:
	"""Dungeon Treasure Chest Mimic:
	  awake=False: rich wooden-and-gold treasure chest with subtle eerie glint in keyhole
	  awake=True: hinged lid flung wide revealing razor fangs, curling crimson tongue,
	              blazing monster eyes inside dark maw, and clawed legs!"""
	if not awake:
		cv = Canvas(34, 30, INK_WARM)
		wood = [rgb("422214"), rgb("783c1c"), rgb("ad5c28"), rgb("d98642")]
		gold = [rgb("6e4414"), rgb("bf8222"), rgb("f5c848"), rgb("fff4a6")]
		# Rounded chest lid
		cv.shaded_poly([(4, 14), (7, 7), (27, 7), (30, 14)], wood, lx=-0.35, ly=-0.8)
		# Chest lower box
		cv.shaded_poly([(5, 15), (29, 15), (28, 25), (6, 25)], wood[:3], lx=-0.4, ly=-0.6)
		# Wood plank grooves
		cv.line(6, 11, 28, 11, wood[0], 1)
		cv.line(6, 20, 28, 20, wood[0], 1)
		# Golden iron straps & corner trim
		for sx in (7, 25):
			cv.rect(sx, 7, 3, 18, gold[1])
			cv.line(sx, 7, sx, 24, gold[2], 1)
			cv.px(sx + 1, 9, gold[3])
		cv.rect(4, 13, 26, 3, gold[1])
		cv.line(5, 13, 28, 13, gold[3], 1)
		# Ornate center lockplate with subtle eerie monster eye glint on frame 2
		cv.rect(14, 12, 6, 7, gold[0])
		cv.rect(15, 13, 4, 5, gold[2])
		cv.px(16, 15, rgb("1a0a10"))
		cv.px(17, 15, rgb("1a0a10"))
		if f == 2:
			cv.px(16, 15, rgb("ffe052"))
			cv.px(17, 15, rgb("ff4468"))
		cv.outline(INK_WARM)
		return cv

	# --- AWAKENED MIMIC MONSTER! ---
	cv = Canvas(42, 40, INK_WARM)
	cx = 21
	chomp = [0, 2, 1, -1][f]
	wood = [rgb("422214"), rgb("783c1c"), rgb("ad5c28"), rgb("d98642")]
	gold = [rgb("6e4414"), rgb("bf8222"), rgb("f5c848"), rgb("fff4a6")]
	tongue = [rgb("7d1230"), rgb("c92452"), rgb("ff5884"), rgb("ffb0c8")]

	# Clawed wooden legs hopping
	leg_off = [0, -1, 1, 0][f]
	for side in (-1, 1):
		lx = cx + side * 9
		cv.line(lx, 30, lx + side * 4, 36 + leg_off * side, wood[1], 2)
		cv.px(lx + side * 5, 36 + leg_off * side, rgb("fff0d4"))

	# Lower chest jaw
	cv.shaded_poly([(7, 25), (35, 25), (33, 34), (9, 34)], wood[:3], lx=-0.4, ly=-0.6)
	for sx in (10, 30):
		cv.rect(sx, 25, 3, 9, gold[1])
		cv.px(sx + 1, 27, gold[3])

	# Hinged upper lid flung high open backward!
	ly = 4 - chomp
	cv.shaded_poly([(6, 13 - chomp), (9, ly), (33, ly), (36, 13 - chomp)], wood, lx=-0.35, ly=-0.8)
	for sx in (10, 30):
		cv.rect(sx, ly, 3, 9, gold[2])
	cv.line(7, 12 - chomp, 35, 12 - chomp, gold[3], 1)

	# Deep dark cavernous monster maw between lid & base
	cv.ellipse(cx, 19, 13.8, 7.2 + chomp * 0.5, rgb("14040c"))
	cv.ellipse(cx, 20, 11.2, 5.0 + chomp * 0.4, rgb("38091a"))

	# Glowing yellow predator eyes peering cleanly from upper dark shadow of maw!
	cv.ellipse(cx - 5, 16 - chomp // 2, 2.4, 2.1, rgb("ffe248"))
	cv.ellipse(cx + 5, 16 - chomp // 2, 2.4, 2.1, rgb("ffe248"))
	cv.px(cx - 5, 16 - chomp // 2, rgb("140408"))
	cv.px(cx + 5, 16 - chomp // 2, rgb("140408"))
	cv.px(cx - 6, 15 - chomp // 2, WHITE)
	cv.px(cx + 4, 15 - chomp // 2, WHITE)

	# Rows of razor-sharp white fangs cleanly separated from eyes (upper lid edge & lower jaw!)
	for tx in range(9, 34, 5):
		cv.poly([(tx - 1, 12 - chomp), (tx + 2, 12 - chomp), (tx, 15 - chomp)], WHITE)
		cv.poly([(tx, 25), (tx + 3, 25), (tx + 1, 21)], CREAM)

	# Curling prehensile crimson tongue lashing out from lower maw!
	t_wag = [0, 2, 0, -2][f]
	cv.curve((cx - 1, 22), (cx + 8, 26 + t_wag), (cx + 15, 21 + t_wag), tongue[1], 3)
	cv.curve((cx, 22), (cx + 8, 25 + t_wag), (cx + 14, 21 + t_wag), tongue[2], 1)
	cv.px(cx + 14, 21 + t_wag, tongue[3])

	cv.outline(INK_WARM)
	return cv


def draw_birdman(f: int, dark: bool = False) -> Canvas:
	"""Winged falconer warrior (Birdman / Dark Harpy) with crested hawk helm,
	hooked beak, armored torso, taloned claws & wide layered feathered wings."""
	cv = Canvas(50, 44, INK_DARK)
	cx, cy = 25, 22
	bob = [0, -1, 0, 1][f]
	tip_y = [-12, -3, 10, 1][f]
	mid_y = [-7, -2, 5, 0][f]

	if not dark:
		feath = [rgb("5c2c12"), rgb("9e4e1c"), rgb("e0822a"), rgb("ffb848"), rgb("ffea96")]
		armor = [rgb("38261e"), rgb("6e4830"), rgb("b57b42"), rgb("f2c668")]
		beak = [rgb("b57018"), rgb("ffd448"), WHITE]
		eye_c = rgb("66f8ff")
	else:
		feath = [rgb("18102b"), rgb("361e5c"), rgb("64389c"), rgb("9e68d9"), rgb("dab8ff")]
		armor = [rgb("141022"), rgb("2c2244"), rgb("544278"), rgb("9280b5")]
		beak = [rgb("784499"), rgb("d98cff"), WHITE]
		eye_c = rgb("ff3878")

	# --- Wide Layered Feathered Wings ---
	for side in (-1, 1):
		wpts = [
			(cx + side * 5, cy - 3 + bob),
			(cx + side * 14, cy - 8 + mid_y + bob),
			(cx + side * 23, cy - 3 + tip_y + bob),
			(cx + side * 20, cy + 5 + tip_y // 2 + bob),
			(cx + side * 13, cy + 7 + mid_y // 2 + bob),
			(cx + side * 6, cy + 5 + bob),
		]
		cv.shaded_poly(wpts, feath[:4], lx=-0.45, ly=-0.75)
		# Leading wing edge highlight + distinct feather tips
		cv.line(cx + side * 6, cy - 3 + bob, cx + side * 22, cy - 3 + tip_y + bob, feath[4], 1)
		for k in range(3):
			fx = cx + side * (12 + k * 4)
			fy = cy + 3 + (tip_y * (k + 1)) // 5 + bob
			cv.line(fx, fy - 2, fx + side * 2, fy + 4, feath[0], 1)
			cv.px(fx + side * 1, fy + 3, feath[3])

	# --- Taloned Avian Claws ---
	for side in (-1, 1):
		tx = cx + side * 4
		cv.line(tx, cy + 9 + bob, tx + side * 2, cy + 16 + bob, beak[0], 2)
		cv.px(tx + side * 4, cy + 17 + bob, beak[1])
		cv.px(tx + side * 1, cy + 17 + bob, beak[1])

	# --- Armored Warrior Torso ---
	cv.shaded_poly(
		[(cx - 7, cy - 5 + bob), (cx + 7, cy - 5 + bob), (cx + 5, cy + 10 + bob), (cx - 5, cy + 10 + bob)],
		armor,
		lx=-0.45,
		ly=-0.7,
	)
	# Chest crest gem
	cv.rect(cx - 2, cy - 1 + bob, 4, 4, armor[0])
	cv.px(cx, cy + bob, eye_c)
	cv.px(cx - 1, cy + bob, WHITE)

	# --- Sculpted Falcon Helm & Swept Crest Plume ---
	hy = cy - 10 + bob
	# Swept-back crest feathers
	cv.shaded_poly(
		[(cx - 2, hy - 3), (cx - 12, hy - 8), (cx - 9, hy - 2), (cx - 12, hy + 1), (cx - 3, hy + 1)],
		feath[1:],
		lx=-0.4,
		ly=-0.8,
	)
	cv.shaded_ellipse(cx, hy, 5.6, 5.2, armor[1:], lx=-0.45, ly=-0.7)
	# Hooked falcon beak facing right
	cv.poly([(cx + 4, hy - 2), (cx + 12, hy), (cx + 10, hy + 4), (cx + 4, hy + 2)], beak[1])
	cv.line(cx + 5, hy - 2, cx + 11, hy, beak[2], 1)
	# Glowing visor eye
	cv.rect(cx + 1, hy - 2, 3, 2, rgb("100816"))
	cv.px(cx + 2, hy - 2, eye_c)
	cv.px(cx + 3, hy - 2, WHITE)

	cv.outline(INK_DARK)
	return cv


def draw_crystal(f: int, variant: str = "red") -> Canvas:
	"""Floating faceted magic crystal obelisk with sharp light/shadow bevels,
	inner arcane eye-rune & 2 orbiting crystal shards."""
	cv = Canvas(32, 40, INK_DARK)
	cx, cy = 16, 20
	bob = [0, -1, 0, 1][f]

	palettes = {
		"red": [rgb("520c24"), rgb("a61844"), rgb("f23c6c"), rgb("ff94b2"), WHITE],
		"blue": [rgb("0e2d66"), rgb("1e6ec7"), rgb("4cc4ff"), rgb("b5f0ff"), WHITE],
		"bolt": [rgb("5c360c"), rgb("bd7a18"), rgb("ffd438"), rgb("fff49e"), WHITE],
		"prism": [rgb("32145c"), rgb("7832bd"), rgb("cc6eff"), rgb("9cf8ff"), WHITE],
	}
	p = palettes[variant]

	# --- 2 Orbiting Tiny Crystal Shards ---
	ang = f * (math.pi * 0.5) + 0.4
	for side in (-1, 1):
		ox = cx + math.cos(ang + (0 if side > 0 else math.pi)) * 12.0
		oy = cy + math.sin(ang + (0 if side > 0 else math.pi)) * 4.5 + bob
		cv.poly([(ox, oy - 4), (ox + 2.5, oy), (ox, oy + 4), (ox - 2.5, oy)], p[2])
		cv.px(ox, oy - 2, p[4])

	# --- Main Faceted Crystal Obelisk (4 Distinct Geometric Facets) ---
	top = (cx, cy - 15 + bob)
	bot = (cx, cy + 15 + bob)
	ul = (cx - 8, cy - 5 + bob)
	ur = (cx + 8, cy - 5 + bob)
	ll = (cx - 7, cy + 5 + bob)
	lr = (cx + 7, cy + 5 + bob)
	mid_t = (cx - 1, cy - 7 + bob)
	mid_b = (cx - 1, cy + 7 + bob)

	# Upper-left lit facet
	cv.poly([top, mid_t, ul], p[3])
	# Upper-right mid facet
	cv.poly([top, ur, mid_t], p[2])
	# Center-left bright face
	cv.poly([ul, mid_t, mid_b, ll], p[2])
	# Center-right shadowed face
	cv.poly([mid_t, ur, lr, mid_b], p[1])
	# Lower-left mid-dark facet
	cv.poly([ll, mid_b, bot], p[1])
	# Lower-right deep shadow facet
	cv.poly([mid_b, lr, bot], p[0])

	# Crisp specular ridge lines
	cv.line(top[0], top[1], mid_t[0], mid_t[1], p[4], 1)
	cv.line(ul[0], ul[1], mid_t[0], mid_t[1], p[4], 1)
	cv.line(mid_t[0], mid_t[1], mid_b[0], mid_b[1], p[3], 1)

	# Glowing Inner Arcane Eye / Core Rune
	cv.ellipse(cx, cy + bob, 3.2, 4.4, p[0])
	cv.ellipse(cx, cy + bob, 2.0, 3.0, p[3 if f % 2 == 0 else 4])
	cv.px(cx, cy + bob, WHITE)

	# Prismatic sparkle glint
	if f in (0, 2):
		cv.spark(cx - 4, cy - 8 + bob, 2, p[3], WHITE)
	else:
		cv.spark(cx + 4, cy + 6 + bob, 2, p[3], WHITE)

	cv.outline(INK_DARK)
	return cv


def draw_skull(f: int) -> Canvas:
	"""Flaming Skull: detailed anatomical ivory cranium with shadowed sockets,
	blazing ember eyes, articulated teeth & roaring blue-orange-gold flame aura."""
	cv = Canvas(38, 40, INK_WARM)
	cx, cy = 19, 23
	bob = [0, -1, 0, 1][f]

	bone = [rgb("594c5c"), rgb("9c8c94"), rgb("decfe0"), rgb("fff6e8")]
	fire_o = [rgb("9e1828"), rgb("e84a1c"), rgb("ff9c28"), rgb("ffe866"), WHITE]
	fire_b = [rgb("1a48a8"), rgb("38b8ff"), rgb("d6faff")]

	# --- Roaring Animated Flame Aura Behind & Above Skull ---
	licks = [
		(cx - 10, cy - 4, cx - 13 + (f % 2), cy - 15 - (f % 3), 5),
		(cx - 5, cy - 8, cx - 7 + ((f + 1) % 3), cy - 19 + (f % 2), 6),
		(cx, cy - 9, cx + [0, 2, 0, -2][f], cy - 21 - (f % 2), 7),
		(cx + 6, cy - 8, cx + 8 - (f % 3), cy - 18 + ((f + 1) % 2), 6),
		(cx + 10, cy - 4, cx + 13 - (f % 2), cy - 14 - ((f + 2) % 3), 5),
	]
	for bx, by, tx, ty, bw in licks:
		cv.shaded_poly([(bx - bw, by + 6), (tx, ty), (bx + bw, by + 6)], fire_o[:4], lx=0.0, ly=0.8)
	# Hot inner flame core + arcane blue base tongues
	cv.shaded_ellipse(cx, cy - 4 + bob, 11.5, 11.5, fire_o[1:4], lx=0.0, ly=0.6)
	cv.ellipse(cx - 7, cy - 10 + bob + (f % 2), 2.5, 4.0, fire_b[1])
	cv.ellipse(cx + 7, cy - 9 + bob - (f % 2), 2.5, 4.0, fire_b[1])
	cv.px(cx, cy - 18 + bob, fire_o[4])

	# --- Detailed Anatomical Ivory Cranium ---
	cv.shaded_ellipse(cx, cy - 1 + bob, 8.8, 7.6, bone, lx=-0.45, ly=-0.65)
	# Cheekbones flaring slightly
	cv.shaded_ellipse(cx - 6, cy + 3 + bob, 3.4, 2.8, bone[:3], lx=-0.5, ly=-0.5)
	cv.shaded_ellipse(cx + 6, cy + 3 + bob, 3.4, 2.8, bone[:3], lx=-0.5, ly=-0.5)
	# Articulated upper jaw & teeth
	cv.rect(cx - 5, cy + 5 + bob, 10, 5, bone[1])
	for tx in (-4, -2, 0, 2, 4):
		cv.rect(cx + tx, cy + 6 + bob, 1, 4, bone[3])
		cv.px(cx + tx + 1, cy + 7 + bob, rgb("1a0a12"))
	# Deep shadowed eye sockets with blazing flame pupils
	cv.ellipse(cx - 4, cy + bob, 3.0, 2.8, rgb("14070f"))
	cv.ellipse(cx + 4, cy + bob, 3.0, 2.8, rgb("14070f"))
	cv.px(cx - 4, cy + bob, fire_o[2])
	cv.px(cx + 4, cy + bob, fire_o[2])
	cv.px(cx - 4, cy - 1 + bob, fire_o[3] if f % 2 == 0 else WHITE)
	cv.px(cx + 4, cy - 1 + bob, fire_o[3] if f % 2 == 0 else WHITE)
	# Nasal cavity (inverted heart/triangle)
	cv.poly([(cx, cy + 2 + bob), (cx - 2, cy + 5 + bob), (cx + 2, cy + 5 + bob)], rgb("14070f"))
	# Forehead crack detail
	cv.line(cx + 2, cy - 7 + bob, cx + 4, cy - 4 + bob, bone[0], 1)

	cv.outline(INK_WARM)
	return cv


def draw_worm(f: int) -> Canvas:
	"""Armored Rift Worm head: curved serrated pincer mandibles, glossy emerald-ochre
	chitinous plates, dorsal spikes & glowing amber eye cluster."""
	cv = Canvas(36, 30, INK_WOOD)
	cx, cy = 16, 15
	bite = [0, 2, 1, -1][f]

	chitin = [rgb("1c3818"), rgb("3a6e24"), rgb("6eb332"), rgb("b5eb58"), rgb("e8ff9e")]
	belly = [rgb("5c421c"), rgb("a67c34"), rgb("e3b856")]
	fang = [rgb("7d6e58"), rgb("e0d4b8"), WHITE]
	eye = rgb("ff4438")

	# --- Open Serrated Pincer Mandibles Extending Forward (Right, gaping jaws!) ---
	cv.curve((cx + 6, cy - 6), (cx + 14, cy - 11 + bite), (cx + 18, cy - 6 + bite), fang[1], 3)
	cv.curve((cx + 7, cy - 6), (cx + 14, cy - 10 + bite), (cx + 17, cy - 6 + bite), fang[2], 1)
	cv.px(cx + 15, cy - 6 + bite, fang[0])  # inner serration tooth
	cv.curve((cx + 6, cy + 6), (cx + 14, cy + 11 - bite), (cx + 18, cy + 6 - bite), fang[1], 3)
	cv.curve((cx + 7, cy + 6), (cx + 14, cy + 10 - bite), (cx + 17, cy + 6 - bite), fang[2], 1)
	cv.px(cx + 15, cy + 6 - bite, fang[0])
	# Inner maw crimson glow
	cv.ellipse(cx + 8, cy, 4.2, 4.4, rgb("5c1224"))
	cv.px(cx + 10, cy, rgb("ff5874"))

	# --- Armored Chitin Head Dome ---
	cv.shaded_ellipse(cx - 1, cy, 10.5, 9.2, chitin, lx=-0.45, ly=-0.7)
	# Overlapping plated brow collar
	cv.shaded_poly([(cx - 10, cy - 7), (cx - 3, cy - 10), (cx - 1, cy + 10), (cx - 10, cy + 7)], chitin[:4], lx=-0.4, ly=-0.7)
	# Dorsal spikes
	for sx, sy in ((cx - 8, cy - 8), (cx - 2, cy - 10), (cx + 3, cy - 9)):
		cv.poly([(sx - 2, sy + 2), (sx, sy - 4), (sx + 2, sy + 2)], belly[1])
		cv.px(sx, sy - 3, belly[2])
	# Underside ochre chitin plates
	cv.line(cx - 8, cy + 7, cx + 5, cy + 7, belly[1], 2)

	# --- Cluster of 3 Glowing Predator Eyes ---
	for ex, ey, er in ((cx + 3, cy - 3, 2.2), (cx + 6, cy - 1, 1.5), (cx + 2, cy + 3, 1.6)):
		cv.ellipse(ex, ey, er, er, eye)
		cv.px(ex - 1, ey - 1, rgb("ffe680"))

	cv.outline(INK_WOOD)
	return cv


def draw_worm_seg(f: int) -> Canvas:
	"""Armored chitinous body segment for Rift Worm."""
	cv = Canvas(24, 24, INK_WOOD)
	cx, cy = 12, 12
	chitin = [rgb("1c3818"), rgb("3a6e24"), rgb("6eb332"), rgb("b5eb58"), rgb("e8ff9e")]
	belly = [rgb("7d5a24"), rgb("d9a846")]
	cv.shaded_ellipse(cx, cy, 8.2, 8.2, chitin, lx=-0.5, ly=-0.65)
	# Chitinous armor rib band
	cv.curve((cx - 3, cy - 7), (cx + 1, cy), (cx - 3, cy + 7), chitin[0], 1)
	cv.curve((cx - 2, cy - 7), (cx + 2, cy), (cx - 2, cy + 7), chitin[4], 1)
	# Dorsal ridge spike
	cv.poly([(cx - 2, cy - 7), (cx, cy - 11), (cx + 2, cy - 7)], belly[1])
	cv.px(cx, cy - 10, WHITE)
	cv.outline(INK_WOOD)
	return cv


def draw_artificer(f: int) -> Canvas:
	"""TechnoMage Artificer: hooded cobalt-and-brass mage with glowing cyan visor goggles,
	bronze-and-crystal arcane staff & rotating luminous brass cogwheel."""
	cv = Canvas(42, 46, INK_TEAL)
	cx = 19
	base_y = 42
	bob = [0, -1, 0, 1][f]

	robe = [rgb("121e38"), rgb("1e3c6b"), rgb("2c649e"), rgb("56a2d6"), rgb("a6e0ff")]
	brass = [rgb("5c3614"), rgb("a66b24"), rgb("e6ab3c"), rgb("ffe680")]
	cyan = [rgb("1c84a8"), rgb("47e0ff"), rgb("d6faff"), WHITE]

	# --- Rotating Luminous Brass Cogwheel Halo Framing Upper-Left Shoulder ---
	gx, gy = cx - 10, base_y - 31 + bob
	rot = f * (math.pi * 0.25)
	for i in range(8):
		a = rot + i * math.tau / 8.0
		cv.line(gx + math.cos(a) * 4, gy + math.sin(a) * 4, gx + math.cos(a) * 8.0, gy + math.sin(a) * 8.0, brass[2], 2)
		cv.px(gx + math.cos(a) * 8.0, gy + math.sin(a) * 8.0, brass[3])
	cv.ellipse(gx, gy, 5.2, 5.2, brass[1])
	cv.ellipse(gx, gy, 3.0, 3.0, cyan[1])
	cv.px(gx, gy, WHITE)

	# --- Floating Cobalt Robes with Brass Trim ---
	robe_pts = [
		(cx - 7, base_y - 27 + bob),
		(cx + 7, base_y - 27 + bob),
		(cx + 11, base_y - 6 + bob),
		(cx + 6, base_y - 2 + bob),
		(cx, base_y - 5 + bob),
		(cx - 6, base_y - 2 + bob),
		(cx - 11, base_y - 6 + bob),
	]
	cv.shaded_poly(robe_pts, robe, lx=-0.5, ly=-0.7)
	# Brass stole & center energy conduit
	cv.rect(cx - 3, base_y - 25 + bob, 6, 18, brass[0])
	cv.line(cx - 2, base_y - 24 + bob, cx - 2, base_y - 8 + bob, brass[2], 1)
	cv.line(cx + 2, base_y - 24 + bob, cx + 2, base_y - 8 + bob, brass[2], 1)
	for ry in (base_y - 21 + bob, base_y - 16 + bob, base_y - 11 + bob):
		cv.rect(cx - 1, ry, 2, 2, cyan[1 if f % 2 == 0 else 2])
	# Brass shoulder mantle
	cv.shaded_poly([(cx - 10, base_y - 25 + bob), (cx + 10, base_y - 25 + bob), (cx + 8, base_y - 21 + bob), (cx - 8, base_y - 21 + bob)], brass, lx=-0.4, ly=-0.8)

	# --- Hooded Head with Glowing Cyan Arcane Goggles ---
	hy = base_y - 32 + bob
	hood = [(cx - 7, hy + 4), (cx - 8, hy - 3), (cx, hy - 10), (cx + 8, hy - 3), (cx + 7, hy + 4)]
	cv.shaded_poly(hood, robe, lx=-0.5, ly=-0.75)
	cv.ellipse(cx + 1, hy, 5.2, 4.8, rgb("0a101e"))
	# Twin brass-rimmed glowing cyan goggles!
	cv.ellipse(cx - 1, hy, 2.4, 2.2, brass[2])
	cv.ellipse(cx + 4, hy, 2.4, 2.2, brass[2])
	cv.px(cx - 1, hy, cyan[1])
	cv.px(cx + 4, hy, cyan[1])
	cv.px(cx - 1, hy - 1, WHITE)
	cv.px(cx + 4, hy - 1, WHITE)

	# --- Arcane Brass-and-Crystal Staff Held Forward ---
	sx = cx + 13
	cv.line(sx, base_y - 3, sx, base_y - 28 + bob, brass[1], 2)
	cv.line(sx - 1, base_y - 3, sx - 1, base_y - 28 + bob, brass[2], 1)
	# Staff crescent claw cradling glowing cyan orb
	cv.curve((sx - 4, base_y - 29 + bob), (sx, base_y - 25 + bob), (sx + 4, base_y - 29 + bob), brass[3], 1)
	cv.ellipse(sx, base_y - 31 + bob, 3.6, 3.6, cyan[0])
	cv.ellipse(sx, base_y - 31 + bob, 2.4, 2.4, cyan[1])
	cv.px(sx - 1, base_y - 32 + bob, WHITE)
	if f in (1, 2):
		cv.spark(sx, base_y - 31 + bob, 4, cyan[2], WHITE)

	cv.outline(INK_TEAL)
	return cv


def draw_exploder(f: int) -> Canvas:
	"""Unstable Magma Golem Exploder: bulky volcanic obsidian golem with glowing molten
	magma cracks across chest, shoulders & fists, furnace core & smoking shoulder vents."""
	cv = Canvas(46, 46, INK_WARM)
	cx, cy = 23, 25
	throb = [0, 1, 2, 1][f]

	obs = [rgb("1a141c"), rgb("332630"), rgb("54414c"), rgb("7c6670")]
	magma = [rgb("8c141c"), rgb("e0361c"), rgb("ff8824"), rgb("ffe666"), WHITE]
	smoke = [rgb("4a424c"), rgb("7c707a")]

	# --- Smoking Shoulder Vents ---
	for side in (-1, 1):
		vx = cx + side * 12
		vy = cy - 14 - (f % 3)
		cv.ellipse(vx + side * (f % 2), vy, 3.0, 2.4, smoke[0])
		cv.px(vx, vy - 1, smoke[1])

	# --- Heavy Golem Legs ---
	for side in (-1, 1):
		lx = cx + side * 7
		cv.shaded_poly([(lx - 4, cy + 9), (lx + 4, cy + 9), (lx + 5, cy + 17), (lx - 5, cy + 17)], obs, lx=-0.4, ly=-0.7)

	# --- Massive Volcanic Torso & Heavy Fists ---
	torso = [
		(cx - 14 - throb // 2, cy - 10),
		(cx - 7, cy - 15),
		(cx + 7, cy - 15),
		(cx + 14 + throb // 2, cy - 10),
		(cx + 16 + throb // 2, cy + 4),
		(cx + 10, cy + 11),
		(cx - 10, cy + 11),
		(cx - 16 - throb // 2, cy + 4),
	]
	cv.shaded_poly(torso, obs, lx=-0.5, ly=-0.75)

	# Heavy rocky arms/fists on sides
	for side in (-1, 1):
		ax = cx + side * (16 + throb // 2)
		cv.shaded_ellipse(ax, cy + 4, 5.2, 6.2, obs, lx=-0.4, ly=-0.7)
		cv.line(ax - side * 2, cy + 2, ax + side * 2, cy + 6, magma[2 if throb >= 1 else 1], 1)

	# --- Blazing Exposed Furnace Core Inside Cracked Chest ---
	core_r = 6.2 + throb * 0.7
	cv.ellipse(cx, cy, core_r + 1.5, core_r + 1.0, magma[0])
	cv.shaded_ellipse(cx, cy, core_r, core_r - 0.5, magma[1:], lx=-0.25, ly=-0.35)
	if throb >= 1:
		cv.ellipse(cx, cy, 3.0, 2.8, magma[4])

	# Glowing magma fissures radiating across volcanic armor
	crack_c = magma[3] if throb >= 1 else magma[2]
	cv.line(cx - 5, cy - 4, cx - 12, cy - 9, crack_c, 1)
	cv.line(cx + 5, cy - 4, cx + 12, cy - 9, crack_c, 1)
	cv.line(cx - 5, cy + 4, cx - 10, cy + 9, crack_c, 1)
	cv.line(cx + 5, cy + 4, cx + 10, cy + 9, crack_c, 1)
	# Heavy iron-obsidian rib bars over furnace
	cv.line(cx - 7, cy - 2, cx + 7, cy - 2, obs[1], 1)
	cv.line(cx - 6, cy + 3, cx + 6, cy + 3, obs[1], 1)

	# --- Sunken Volcanic Head with Blazing Eyes & Furnace Jaw ---
	cv.shaded_poly([(cx - 7, cy - 11), (cx - 6, cy - 19), (cx + 6, cy - 19), (cx + 7, cy - 11)], obs, lx=-0.45, ly=-0.8)
	cv.line(cx - 5, cy - 18, cx + 5, cy - 18, obs[3], 1)
	cv.rect(cx - 5, cy - 16, 4, 2, magma[3])
	cv.rect(cx + 1, cy - 16, 4, 2, magma[3])
	cv.px(cx - 3, cy - 16, WHITE)
	cv.px(cx + 2, cy - 16, WHITE)
	# Glowing furnace teeth-grate
	for gx in (-3, -1, 1, 3):
		cv.px(cx + gx, cy - 12, magma[2 if throb == 0 else 3])

	cv.outline(INK_WARM)
	return cv


def draw_player_ghost(f: int) -> Canvas:
	"""Spectral Archer Ghost: translucent-look cyan-violet hooded archer silhouette
	with drifting tattered cloak tails, glowing phantom bow & rising soul wisps."""
	cv = Canvas(38, 46, INK_TEAL)
	cx = 17
	bob = [0, -2, -1, 1][f]
	wave = [0, 2, 0, -2][f]

	ghost = [rgb("16264d"), rgb("26588c"), rgb("48b8e8"), rgb("8cf5ff"), rgb("e4ffff")]
	vio = [rgb("38246e"), rgb("7c52c9"), rgb("cfa6ff")]

	# --- Drifting Tattered Spectral Cloak Tails ---
	cloak = [
		(cx - 6, 15 + bob),
		(cx + 6, 15 + bob),
		(cx + 10, 31 + bob),
		(cx + 7 + wave, 40 + bob),
		(cx + 3, 33 + bob),
		(cx - 1 + wave // 2, 42 + bob),
		(cx - 5, 34 + bob),
		(cx - 10 - wave, 39 + bob),
		(cx - 10, 27 + bob),
	]
	cv.shaded_poly(cloak, ghost[:4], lx=-0.45, ly=-0.7)
	# Violet-astral inner sash
	cv.shaded_poly([(cx - 4, 17 + bob), (cx + 4, 17 + bob), (cx + 3, 30 + bob), (cx - 3, 30 + bob)], vio, lx=-0.4, ly=-0.6)

	# --- Pointed Astral Hood & Hollow Glowing Eyes ---
	hood = [
		(cx - 7, 17 + bob),
		(cx - 8, 9 + bob),
		(cx - 2, 4 + bob),
		(cx + 6, 8 + bob),
		(cx + 7, 17 + bob),
	]
	cv.shaded_poly(hood, ghost[1:], lx=-0.5, ly=-0.75)
	cv.ellipse(cx + 1, 12 + bob, 4.6, 4.6, rgb("0c1836"))
	# Piercing white-cyan hollow eyes
	cv.rect(cx - 1, 11 + bob, 2, 2, ghost[3])
	cv.rect(cx + 3, 11 + bob, 2, 2, ghost[3])
	cv.px(cx, 11 + bob, WHITE)
	cv.px(cx + 4, 11 + bob, WHITE)
	# Hood rim glow
	cv.curve((cx - 7, 15 + bob), (cx - 1, 5 + bob), (cx + 6, 10 + bob), ghost[4], 1)

	# --- Glowing Phantom Bow Held Forward ---
	bx, by = cx + 10, 22 + bob
	cv.curve((bx - 3, by - 11), (bx + 6, by), (bx - 3, by + 11), ghost[3], 2)
	cv.curve((bx - 2, by - 10), (bx + 5, by), (bx - 2, by + 10), WHITE, 1)
	cv.line(bx - 3, by - 10, cx + 4, by, vio[2], 1)
	cv.line(cx + 4, by, bx - 3, by + 10, vio[2], 1)
	cv.line(cx + 4, by, bx + 7, by, ghost[4], 1)
	cv.poly([(bx + 6, by - 2), (bx + 10, by), (bx + 6, by + 2)], ghost[3])
	cv.px(bx + 8, by, WHITE)

	# Rising soul wisps
	cv.px(cx - 10, 22 + bob - f, ghost[3])
	cv.px(cx + 12, 12 + bob - ((f + 2) % 4), vio[2])

	cv.outline(INK_TEAL)
	return cv


# =============================================================================
# REGISTRY & ATLAS GENERATION
# =============================================================================

SPECS: list[tuple[str, Callable[[int], Canvas]]] = [
	# 5 Bosses & appendages
	("king_reaper", draw_king_reaper),
	("stone_colossus", draw_stone_colossus),
	("colossus_fist", lambda f: draw_colossus_fist(f, False)),
	("colossus_fist_hot", lambda f: draw_colossus_fist(f, True)),
	("root_hydra", lambda f: draw_root_hydra_bulb(f, "open")),
	("hydra_eye_opening", lambda f: draw_root_hydra_bulb(f, "opening")),
	("hydra_eye_closed", lambda f: draw_root_hydra_bulb(f, "closed")),
	("amaranth_captain", draw_amaranth_captain),
	("cataclysm_core", draw_cataclysm_core),
	("cataclysm_orb", draw_cataclysm_orb),
	# 10 New Enemy Families + Subtype Variants
	("slime", lambda f: draw_slime(f, "green")),
	("red_slime", lambda f: draw_slime(f, "red")),
	("blue_slime", lambda f: draw_slime(f, "blue")),
	("bat", lambda f: draw_bat(f, "eye")),
	("bomb_bat", lambda f: draw_bat(f, "bomb")),
	("super_bomb_bat", lambda f: draw_bat(f, "super_bomb")),
	("crow", lambda f: draw_bat(f, "crow")),
	("archer", lambda f: draw_archer(f, "archer")),
	("jester", lambda f: draw_archer(f, "jester")),
	("boss_archer", lambda f: draw_archer(f, "boss_archer")),
	("archer_wings", draw_archer_wings),
	("mimic", lambda f: draw_mimic(f, False)),
	("mimic_awake", lambda f: draw_mimic(f, True)),
	("birdman", lambda f: draw_birdman(f, False)),
	("dark_birdman", lambda f: draw_birdman(f, True)),
	("crystal", lambda f: draw_crystal(f, "red")),
	("blue_crystal", lambda f: draw_crystal(f, "blue")),
	("bolt_crystal", lambda f: draw_crystal(f, "bolt")),
	("prism_crystal", lambda f: draw_crystal(f, "prism")),
	("skull", draw_skull),
	("worm", draw_worm),
	("worm_seg", draw_worm_seg),
	("artificer", draw_artificer),
	("exploder", draw_exploder),
	("player_ghost", draw_player_ghost),
]


def load_fendas_frame0(name: str, cols: int = 14, rows: int = 6) -> Image.Image:
	im = Image.open(FENDAS_DIR / f"{name}.png").convert("RGBA")
	fw, fh = im.width // cols, im.height // rows
	return im.crop((0, 0, fw, fh))


def generate_contact_sheet(baked_frames: dict[str, Image.Image], out_path: Path) -> None:
	"""Generate a crisp 4x bestiary contact sheet with ALL 5 Bosses + Frost Queen
	and ALL 13 Enemy Families (+ key subtypes) side by side."""
	scale = 4
	pad = 16
	bg = (14, 17, 26, 255)
	panel_bg = (24, 30, 44, 255)
	panel_border = (62, 78, 108, 255)
	boss_border = (214, 162, 64, 255)

	boss_entries: list[tuple[str, Image.Image]] = [
		("REI CEIFADOR", baked_frames["king_reaper"]),
		("COLOSSO (OLHO)", baked_frames["stone_colossus"]),
		("COLOSSO (PUNHO)", baked_frames["colossus_fist"]),
		("PUNHO CHAMAS", baked_frames["colossus_fist_hot"]),
		("HIDRA (ABERTO)", baked_frames["root_hydra"]),
		("HIDRA (FECHADO)", baked_frames["hydra_eye_closed"]),
		("CAPITAO ESPECTRAL", baked_frames["amaranth_captain"]),
		("NUCLEO CATACLISMO", baked_frames["cataclysm_core"]),
		("ORBE ESCUDO", baked_frames["cataclysm_orb"]),
		("RAINHA DE GEADA", load_fendas_frame0("queen", 14, 9)),
	]

	# Compose Worm preview with 2 trailing chitinous segments
	worm_comp = Image.new("RGBA", (54, 30), (0, 0, 0, 0))
	worm_comp.alpha_composite(baked_frames["worm_seg"], (0, 5))
	worm_comp.alpha_composite(baked_frames["worm_seg"], (10, 3))
	worm_comp.alpha_composite(baked_frames["worm"], (18, 0))

	enemy_entries: list[tuple[str, Image.Image]] = [
		("WISP (FENDAS)", load_fendas_frame0("wisp", 14, 6)),
		("RAM (FENDAS)", load_fendas_frame0("ram", 14, 6)),
		("SEER (FENDAS)", load_fendas_frame0("seer", 14, 6)),
		("SLIME VERDE", baked_frames["slime"]),
		("SLIME MAGMA", baked_frames["red_slime"]),
		("SLIME GLACIAL", baked_frames["blue_slime"]),
		("BAT OLHO", baked_frames["bat"]),
		("BOMB BAT", baked_frames["bomb_bat"]),
		("SUPER BOMB BAT", baked_frames["super_bomb_bat"]),
		("CROW", baked_frames["crow"]),
		("ARCHER", baked_frames["archer"]),
		("JESTER", baked_frames["jester"]),
		("BOSS ARCHER", baked_frames["boss_archer"]),
		("MIMIC (BAU)", baked_frames["mimic"]),
		("MIMIC (DESPERTO)", baked_frames["mimic_awake"]),
		("BIRDMAN", baked_frames["birdman"]),
		("DARK BIRDMAN", baked_frames["dark_birdman"]),
		("CRYSTAL RUBRO", baked_frames["crystal"]),
		("CRYSTAL SAFIRA", baked_frames["blue_crystal"]),
		("CRYSTAL RAIO", baked_frames["bolt_crystal"]),
		("CRYSTAL PRISMA", baked_frames["prism_crystal"]),
		("FLAMING SKULL", baked_frames["skull"]),
		("WORM + SEGS", worm_comp),
		("ARTIFICER", baked_frames["artificer"]),
		("EXPLODER", baked_frames["exploder"]),
		("PLAYER GHOST", baked_frames["player_ghost"]),
	]

	# Layout: 5 cols for bosses (2 rows), 7 cols for enemies (4 rows)
	b_cols, b_cw, b_ch = 5, 340, 356
	e_cols, e_cw, e_ch = 7, 240, 232
	b_rows = math.ceil(len(boss_entries) / b_cols)
	e_rows = math.ceil(len(enemy_entries) / e_cols)

	total_w = max(b_cols * b_cw, e_cols * e_cw) + pad * 2
	header_h = 56
	sec_h = 44
	total_h = header_h + sec_h + b_rows * b_ch + sec_h + e_rows * e_ch + pad * 2

	canvas = Image.new("RGBA", (total_w, total_h), bg)
	draw = ImageDraw.Draw(canvas)

	draw.text(
		(pad, 16),
		"THE LAST ARROW v1.0.0 - BESTIARIO & 5 CHEFES (4x PIXEL ART SHOWCASE - 960x540 NATIVE GRID)",
		fill=(255, 224, 128, 255),
	)

	y_cur = header_h
	draw.text((pad, y_cur + 10), "CHEFES & APENDICES (5 NOVOS CHEFES + RAINHA DE GEADA)", fill=(255, 168, 120, 255))
	y_cur += sec_h

	for idx, (label, img) in enumerate(boss_entries):
		r, c = divmod(idx, b_cols)
		x0 = pad + c * b_cw + 6
		y0 = y_cur + r * b_ch + 6
		x1, y1 = x0 + b_cw - 12, y0 + b_ch - 12
		draw.rectangle([x0, y0, x1, y1], fill=panel_bg, outline=boss_border, width=2)
		scaled = img.resize((img.width * scale, img.height * scale), Image.Resampling.NEAREST)
		px = x0 + (b_cw - 12 - scaled.width) // 2
		py = y0 + (b_ch - 44 - scaled.height) // 2
		canvas.alpha_composite(scaled, (px, py))
		draw.text((x0 + 10, y1 - 24), f"{label} ({img.width}x{img.height})", fill=(245, 238, 215, 255))

	y_cur += b_rows * b_ch + 8
	draw.text((pad, y_cur + 10), "13 FAMILIAS DE INIMIGOS & SUBTIPOS-CHAVE (4x)", fill=(128, 232, 255, 255))
	y_cur += sec_h

	for idx, (label, img) in enumerate(enemy_entries):
		r, c = divmod(idx, e_cols)
		x0 = pad + c * e_cw + 6
		y0 = y_cur + r * e_ch + 6
		x1, y1 = x0 + e_cw - 12, y0 + e_ch - 12
		draw.rectangle([x0, y0, x1, y1], fill=panel_bg, outline=panel_border, width=2)
		scaled = img.resize((img.width * scale, img.height * scale), Image.Resampling.NEAREST)
		px = x0 + (e_cw - 12 - scaled.width) // 2
		py = y0 + (e_ch - 40 - scaled.height) // 2
		canvas.alpha_composite(scaled, (px, py))
		draw.text((x0 + 8, y1 - 22), f"{label} ({img.width}x{img.height})", fill=(224, 236, 250, 255))

	out_path.parent.mkdir(parents=True, exist_ok=True)
	canvas.save(out_path)
	print(f"Wrote contact sheet: {out_path} ({canvas.width}x{canvas.height})")


def main() -> None:
	ap = argparse.ArgumentParser()
	ap.add_argument("--contact", type=Path, default=DEFAULT_CONTACT)
	args = ap.parse_args()

	OUT_DIR.mkdir(parents=True, exist_ok=True)
	atlas_lines = [
		"extends RefCounted",
		"",
		"## Deterministic 960x540 native-grid pixel-art atlas for all bosses & enemies.",
		"## Generated by tools/swarm_px.py. Each sheet has 4 frames x 3 rows (normal/flash/ghost).",
		"const SHEETS := {",
	]
	baked_frames: dict[str, Image.Image] = {}

	for name, fn in SPECS:
		frames = [fn(f) for f in range(4)]
		sheet_arr = build_sheet(frames)
		img = Image.fromarray(sheet_arr, mode="RGBA")
		out_png = OUT_DIR / f"{name}.png"
		img.save(out_png)
		baked_frames[name] = Image.fromarray(frames[0].buf, mode="RGBA")
		fw, fh = frames[0].w, frames[0].h
		atlas_lines.append(
			f'\t"{name}": {{"tex": preload("res://art/swarm_px/{name}.png"), '
			f'"w": {fw}, "h": {fh}, "frames": 4, "pivot": Vector2i({fw // 2}, {fh // 2})}},'
		)

	atlas_lines.append("}")
	atlas_lines.append("")
	(OUT_DIR / "atlas.gd").write_text("\n".join(atlas_lines))
	print(f"Generated {len(SPECS)} pixel-art sheets in {OUT_DIR}")

	if args.contact:
		generate_contact_sheet(baked_frames, args.contact)


if __name__ == "__main__":
	main()
