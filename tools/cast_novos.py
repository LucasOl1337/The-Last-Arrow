#!/usr/bin/env python3
"""Deterministic pixel-art generator for Kazan and Nyx sprites and portraits.

Generates:
  - game/art/cast_px/kazan.png and game/art/cast_px/nyx.png (color half + 1px rim mask)
  - Clip tables integrated into game/art/cast_px/atlas.gd via tools/cast_px.py
  - Portraits at 52x52 (card) and 32x32 (row) in game/art/ui/px/ and game/art/portraits/
  - Optional 6x contact sheets with palette strip (--sheet DIR)

All sprites respect the exact 960x540 arena canvas conventions:
  - Standing height ~44 px (46-47 px with 1px outline + 1px rim)
  - <= 17 unique colors including 1px dark outline ink
  - Opaque or fully transparent texels only (no partial alpha)
  - 164 poses per hero (82 right + 82 left, matching Mizu's clip structure)
"""
from __future__ import annotations

import argparse
import math
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT_CAST = ROOT / "game/art/cast_px"
OUT_UI = ROOT / "game/art/ui/px"
OUT_PORTRAITS = ROOT / "game/art/portraits"
SHEET_WIDTH = 512

NEW_HEROES = ["kazan", "nyx"]


def hex_rgb(code: str) -> tuple[int, int, int]:
	return (int(code[0:2], 16), int(code[2:4], 16), int(code[4:6], 16))


# Hand-picked 16-color palettes (<= 17 including ink).
# Index 0 is transparent; index 1 is 1px dark outline ink.
PALETTES: dict[str, list[tuple[int, int, int]]] = {
	"kazan": [
		(0, 0, 0),          # 0: transparent
		hex_rgb("11090c"),  # 1: ink (deep obsidian outline)
		hex_rgb("201a24"),  # 2: obs_dark (volcanic obsidian cloak shadow)
		hex_rgb("352e3e"),  # 3: obs_mid (cloak / armor plate mid)
		hex_rgb("584e66"),  # 4: obs_hi (obsidian rim highlight / bow limb)
		hex_rgb("751a1b"),  # 5: crim_dark (deep ember fold)
		hex_rgb("c22c22"),  # 6: crim_mid (phoenix crimson cape trim)
		hex_rgb("f26024"),  # 7: ember (bright ember orange)
		hex_rgb("ffa830"),  # 8: gold (phoenix helm-mask & pauldrons)
		hex_rgb("ffe26a"),  # 9: solar (incandescent yellow highlight / flame core)
		hex_rgb("fff8d6"),  # 10: hot (white-hot spark / eyes / bow core)
		hex_rgb("683b1e"),  # 11: bronze_dark (forged leather / grip)
		hex_rgb("a46230"),  # 12: bronze_mid (forged bronze trim / quiver)
		hex_rgb("a8664e"),  # 13: skin_dark (warm shadow skin)
		hex_rgb("e8aa80"),  # 14: skin_light (warm skin tone)
		hex_rgb("7a6d78"),  # 15: ash_dark (smoke / ember ash)
		hex_rgb("bcb0b8"),  # 16: ash_light (bright smoke wisp)
	],
	"nyx": [
		(0, 0, 0),          # 0: transparent
		hex_rgb("0c0716"),  # 1: ink (deep astral indigo outline)
		hex_rgb("1c1236"),  # 2: void_dark (midnight hood & cloak shadow)
		hex_rgb("372366"),  # 3: violet_mid (deep night cloak body)
		hex_rgb("5b3d99"),  # 4: violet_hi (cloak highlight / tunic)
		hex_rgb("916cd4"),  # 5: lavender (astral trim / bow mid)
		hex_rgb("cca2ff"),  # 6: star_pink (luminous amethyst glow)
		hex_rgb("1b6878"),  # 7: teal_dark (astral sash shadow)
		hex_rgb("52dede"),  # 8: teal_bright (shimmering turquoise sash)
		hex_rgb("7b85aa"),  # 9: silver_dark (lunar silver shadow)
		hex_rgb("bcc6e0"),  # 10: silver_mid (crescent halo & filigree)
		hex_rgb("f0eef8"),  # 11: ivory (crescent crown / crystal edge)
		hex_rgb("ffffff"),  # 12: pure_star (star glints / eyes / rift core)
		hex_rgb("8c7794"),  # 13: skin_dark (moonlit shadow skin)
		hex_rgb("e2d2e8"),  # 14: skin_light (porcelain moonlit skin)
		hex_rgb("242858"),  # 15: indigo_deep (starry inner cloak lining)
		hex_rgb("f4dc8c"),  # 16: star_gold (tiny celestial rune stars)
	],
}

K = {
	"ink": 1, "obs_d": 2, "obs_m": 3, "obs_h": 4,
	"crim_d": 5, "crim_m": 6, "ember": 7, "gold": 8,
	"solar": 9, "hot": 10, "brz_d": 11, "brz_m": 12,
	"skin_d": 13, "skin_l": 14, "ash_d": 15, "ash_l": 16,
}
N = {
	"ink": 1, "void": 2, "vio_m": 3, "vio_h": 4,
	"lav": 5, "pink": 6, "teal_d": 7, "teal_b": 8,
	"sil_d": 9, "sil_m": 10, "ivory": 11, "star": 12,
	"skin_d": 13, "skin_l": 14, "ind": 15, "rune": 16,
}


class Canvas:
	def __init__(self, w: int, h: int, ax: int, ay: int):
		self.w = w
		self.h = h
		self.ax = ax
		self.ay = ay
		self.grid = np.zeros((h, w), dtype=np.uint8)

	def px(self, x: int, y: int, c: int) -> None:
		if c and 0 <= x < self.w and 0 <= y < self.h:
			self.grid[y, x] = c

	def rect(self, x: int, y: int, w: int, h: int, c: int) -> None:
		if not c:
			return
		x0, y0 = max(0, x), max(0, y)
		x1, y1 = min(self.w, x + w), min(self.h, y + h)
		if x0 < x1 and y0 < y1:
			self.grid[y0:y1, x0:x1] = c

	def line(self, x0: float, y0: float, x1: float, y1: float, c: int, thick: float = 1.0) -> None:
		steps = max(1, int(math.hypot(x1 - x0, y1 - y0) * 2.5))
		for i in range(steps + 1):
			t = i / steps
			cx = x0 + (x1 - x0) * t
			cy = y0 + (y1 - y0) * t
			if thick <= 1.05:
				self.px(round(cx), round(cy), c)
			else:
				self.disc(cx, cy, thick * 0.5, c)

	def disc(self, cx: float, cy: float, r: float, c: int) -> None:
		r2 = r * r
		for y in range(int(math.floor(cy - r)), int(math.ceil(cy + r)) + 1):
			for x in range(int(math.floor(cx - r)), int(math.ceil(cx + r)) + 1):
				if (x - cx) ** 2 + (y - cy) ** 2 <= r2:
					self.px(x, y, c)

	def capsule(self, x0: float, y0: float, x1: float, y1: float, r0: float, r1: float,
			c_dark: int, c_mid: int, c_hi: int = 0, facing: int = 1) -> None:
		dx, dy = x1 - x0, y1 - y0
		L = math.hypot(dx, dy)
		r_max = max(r0, r1) + 1.5
		xmin = max(0, int(math.floor(min(x0, x1) - r_max)))
		xmax = min(self.w - 1, int(math.ceil(max(x0, x1) + r_max)))
		ymin = max(0, int(math.floor(min(y0, y1) - r_max)))
		ymax = min(self.h - 1, int(math.ceil(max(y0, y1) + r_max)))
		lx, ly = -0.58, -0.81
		for y in range(ymin, ymax + 1):
			for x in range(xmin, xmax + 1):
				t = 0.0 if L < 1e-4 else max(0.0, min(1.0, ((x - x0) * dx + (y - y0) * dy) / (L * L)))
				px, py = x0 + dx * t, y0 + dy * t
				r = r0 + (r1 - r0) * t
				vx, vy = x - px, y - py
				d2 = vx * vx + vy * vy
				if d2 <= r * r + 0.12:
					d = math.sqrt(d2)
					nd = d / max(r, 0.5)
					nx, ny = (vx / max(d, 1e-4), vy / max(d, 1e-4))
					lit = (nx * lx + ny * ly) * min(1.0, nd + 0.25)
					if c_hi and lit > 0.34:
						col = c_hi
					elif lit < -0.22:
						col = c_dark
					else:
						col = c_mid
					self.grid[y, x] = col

	def poly(self, pts: list[tuple[float, float]], c_dark: int, c_mid: int, c_hi: int = 0,
			edge_col: int = 0, edge_y_frac: float = 0.80, stars: int = 0) -> None:
		if len(pts) < 3:
			return
		xs = [p[0] for p in pts]
		ys = [p[1] for p in pts]
		ymin = max(0, int(math.floor(min(ys))))
		ymax = min(self.h - 1, int(math.ceil(max(ys))))
		xmin = max(0, int(math.floor(min(xs))))
		xmax = min(self.w - 1, int(math.ceil(max(xs))))
		yc = sum(ys) / len(ys)
		xc = sum(xs) / len(xs)
		yr = max(1.0, max(ys) - min(ys))
		xr = max(1.0, max(xs) - min(xs))
		n = len(pts)
		for y in range(ymin, ymax + 1):
			fy = y + 0.15
			nodes = []
			j = n - 1
			for i in range(n):
				yi, yj = pts[i][1], pts[j][1]
				if (yi < fy <= yj) or (yj < fy <= yi):
					nodes.append(pts[i][0] + (fy - yi) / (yj - yi) * (pts[j][0] - pts[i][0]))
				j = i
			nodes.sort()
			for k in range(0, len(nodes) - 1, 2):
				x_start = max(xmin, int(math.ceil(nodes[k] - 0.35)))
				x_end = min(xmax, int(math.floor(nodes[k + 1] + 0.35)))
				for x in range(x_start, x_end + 1):
					u = (x - xc) / xr
					v = (y - min(ys)) / yr
					if edge_col and v >= edge_y_frac:
						col = edge_col
					else:
						lit = -0.55 * u - 0.50 * (v - 0.45)
						if c_hi and lit > 0.28:
							col = c_hi
						elif lit < -0.18:
							col = c_dark
						else:
							col = c_mid
					self.grid[y, x] = col
					if stars and ((x * 7 + y * 13) % 29 == 0) and 0.25 < v < 0.82:
						self.grid[y, x] = stars

	def stamp(self, rows: list[str], mapping: dict[str, int], ox: int, oy: int, flip: bool = False) -> None:
		for j, row in enumerate(rows):
			w = len(row)
			for i, ch in enumerate(row):
				c = mapping.get(ch, 0)
				if c:
					x = ox + (w - 1 - i if flip else i)
					self.px(x, oy + j, c)

	def stamp_arc(self, cx: float, cy: float, r_in: float, r_out: float,
			a0: float, a1: float, colors: list[int], jagged: bool = False, seed: int = 0) -> None:
		r_max = r_out + 2.0
		xmin = max(0, int(math.floor(cx - r_max)))
		xmax = min(self.w - 1, int(math.ceil(cx + r_max)))
		ymin = max(0, int(math.floor(cy - r_max)))
		ymax = min(self.h - 1, int(math.ceil(cy + r_max)))
		span = a1 - a0
		if abs(span) < 1e-4:
			return
		full = abs(span) >= 2 * math.pi - 0.05
		for y in range(ymin, ymax + 1):
			for x in range(xmin, xmax + 1):
				dx, dy = x - cx, y - cy
				dist = math.hypot(dx, dy)
				if dist < r_in - 1 or dist > r_out + 1:
					continue
				ang = math.atan2(dy, dx)
				if full:
					taper = 1.0
				else:
					diff = (ang - a0 + math.pi) % (2 * math.pi) - math.pi
					if span > 0:
						if diff < -0.05 or diff > span + 0.05:
							continue
						t = max(0.0, min(1.0, diff / span))
					else:
						if diff > 0.05 or diff < span - 0.05:
							continue
						t = max(0.0, min(1.0, diff / span))
					taper = math.sin(t * math.pi) ** 0.65
				eff_in = r_out - (r_out - r_in) * taper
				if jagged:
					jitter = ((math.sin(ang * 11.0 + seed) * 0.5 + 0.5) - 0.5) * 2.4
					eff_in -= jitter * 0.6
				if eff_in <= dist <= r_out:
					frac = (dist - eff_in) / max(0.5, r_out - eff_in)
					idx = min(len(colors) - 1, int(frac * len(colors) * 0.999))
					self.grid[y, x] = colors[idx]


# ---------------------------------------------------------------------------
# Hand-pixeled iconic headpieces (refined for razor-sharp readability at 44px!)
# ---------------------------------------------------------------------------

# Kazan: Heroic Samurai-Phoenix Helm-Mask with upright sweeping gold crest fins,
# obsidian crown, glowing amber-white eyes, and warm warrior jaw! (13x13)
KAZAN_HEAD = [
	"..s..S.......",
	".ss.SSG......",
	"..sGSGGG.....",
	"..gKKGGGGS...",
	".gKKKkGGGS...",
	".gKKddGWWg...",
	"..dKKkSSWg...",
	"..gdKkGLDg...",
	"...dKgLLDg...",
	"...sLLDDg....",
	"....gDDg.....",
]
KAZAN_HEAD_MAP = {
	"S": K["solar"], "G": K["gold"], "g": K["brz_m"], "d": K["brz_d"],
	"s": K["ember"], "W": K["hot"], "K": K["obs_d"], "k": K["obs_m"],
	"L": K["skin_l"], "D": K["skin_d"],
}

KAZAN_HEAD_UP = [
	"...s..S......",
	"..ss.SSG.....",
	"...sGGGGG....",
	"..gKKGGWWg...",
	"..dKKkSSWg...",
	"..gdKkGLDg...",
	"...dKgLLg....",
	"....sDDg.....",
]

KAZAN_HEAD_DOWN = [
	"..s.S........",
	".ssSSGG......",
	"..gKKGGGS....",
	".gKKKkGGg....",
	".dKKddGWWg...",
	"..dKKkSSWg...",
	"...gdGLLg....",
	"....dDDg.....",
]

# Nyx: Floating Ivory/Silver Crescent Moon Halo Crown hovering above a sleek
# draped midnight-violet hood with readable porcelain face & glowing turquoise eyes! (13x14)
NYX_HEAD = [
	"...I...I.....",
	"...IW.WI.....",
	"....IWS......",
	"....vvVv.....",
	"...vVVVVv....",
	"..vVVVhVVv...",
	"..vVVvdLLv...",
	"..vVVdLTWv...",
	"..vVVddLLv...",
	"...vVddDv....",
	"...vTTTv.....",
]
NYX_HEAD_MAP = {
	"I": N["ivory"], "W": N["star"], "S": N["sil_m"], "s": N["sil_d"],
	"v": N["void"], "V": N["vio_m"], "h": N["vio_h"], "L": N["skin_l"],
	"D": N["skin_d"], "d": N["void"], "T": N["teal_b"],
}

NYX_HEAD_UP = [
	"....I...I....",
	"....IW.WI....",
	".....IWS.....",
	"...vvVVVv....",
	"..vVVVhLLv...",
	"..vVVdLTWv...",
	"..vVVddLLv...",
	"...vVddDv....",
	"....vTTv.....",
]

NYX_HEAD_DOWN = [
	"..I...I......",
	"..IW.WI......",
	"...IWS.......",
	"..vvVVVv.....",
	".vVVVVVVv....",
	".vVVVhLLv....",
	"..vVVdTWv....",
	"...vVdLLv....",
	"....vTTv.....",
]


def draw_bow(cv: Canvas, hero: str, cx: float, cy: float, angle: float,
		draw_pull: float, has_arrow: bool, glow_tip: bool = False, facing: int = 1) -> None:
	dx, dy = math.cos(angle), math.sin(angle)
	nx, ny = -dy, dx

	bx = cx + dx * 2.0
	by = cy + dy * 2.0
	half_span = 11.2 if hero == "kazan" else 11.6
	bend = 3.8 + draw_pull * 2.4

	nock_x = bx - dx * (2.5 + draw_pull * 5.2)
	nock_y = by - dy * (2.5 + draw_pull * 5.2)

	tip_u = (bx + nx * half_span - dx * bend, by + ny * half_span - dy * bend)
	tip_d = (bx - nx * half_span - dx * bend, by - ny * half_span - dy * bend)

	str_col = K["solar"] if hero == "kazan" else N["ivory"]
	cv.line(tip_u[0], tip_u[1], nock_x, nock_y, str_col, 1.0)
	cv.line(tip_d[0], tip_d[1], nock_x, nock_y, str_col, 1.0)

	steps = 16
	for side in (-1, 1):
		prev = (bx + dx * 1.5, by + dy * 1.5)
		for s in range(1, steps + 1):
			t = s / steps
			curve = (t * t) * bend - (max(0.0, t - 0.72) ** 2) * 5.0
			along = side * t * half_span
			px = bx + nx * along + dx * (1.5 - curve)
			py = by + ny * along + dy * (1.5 - curve)
			if hero == "kazan":
				if t > 0.78:
					col = K["gold"] if s % 2 == 0 else K["solar"]
				elif t < 0.25:
					col = K["ember"] if t < 0.14 else K["obs_h"]
				else:
					col = K["obs_h"] if side < 0 else K["obs_m"]
			else:
				if t > 0.80:
					col = N["ivory"]
				elif t > 0.45:
					col = N["pink"] if side < 0 else N["lav"]
				else:
					col = N["teal_b"] if t < 0.20 else N["pink"]
			cv.line(prev[0], prev[1], px, py, col, 1.6 if t < 0.7 else 1.2)
			prev = (px, py)

	if hero == "kazan":
		cv.px(round(bx + dx * 1.5), round(by + dy * 1.5), K["hot"])
		cv.px(round(bx + dx * 0.5), round(by + dy * 0.5), K["ember"])
	else:
		cv.px(round(bx + dx * 1.5), round(by + dy * 1.5), N["star"])
		cv.px(round(bx + dx * 0.5), round(by + dy * 0.5), N["teal_b"])

	if has_arrow:
		shaft_len = 14.0
		ax0, ay0 = nock_x, nock_y
		ax1, ay1 = nock_x + dx * shaft_len, nock_y + dy * shaft_len
		shaft_c = K["brz_m"] if hero == "kazan" else N["sil_m"]
		cv.line(ax0, ay0, ax1, ay1, shaft_c, 1.0)
		fl_c = K["ember"] if hero == "kazan" else N["teal_b"]
		cv.px(round(ax0 + nx), round(ay0 + ny), fl_c)
		cv.px(round(ax0 - nx), round(ay0 - ny), fl_c)
		tip_c = K["hot"] if glow_tip else (K["solar"] if hero == "kazan" else N["ivory"])
		head_c = K["ember"] if hero == "kazan" else N["pink"]
		cv.px(round(ax1), round(ay1), tip_c)
		cv.px(round(ax1 - dx + nx * 0.8), round(ay1 - dy + ny * 0.8), head_c)
		cv.px(round(ax1 - dx - nx * 0.8), round(ay1 - dy - ny * 0.8), head_c)
		if glow_tip:
			cv.px(round(ax1 + dx), round(ay1 + dy), tip_c)
			cv.px(round(ax1 + nx), round(ay1 + ny), head_c)
			cv.px(round(ax1 - nx), round(ay1 - ny), head_c)


def draw_hero(hero: str, pose: dict, facing: int = 1, w: int = 68, h: int = 76,
		ax: int = 34, ay: int = 64) -> Canvas:
	cv = Canvas(w, h, ax, ay)
	f = facing

	def P(rx: float, ry: float) -> tuple[float, float]:
		return (ax + rx * f, ay + ry)

	hip = pose.get("hip", (0.0, -16.0))
	lean = pose.get("lean", 0.0)
	torso_h = pose.get("torso_h", 12.5)
	sh_x = hip[0] + lean
	sh_y = hip[1] - torso_h
	head_x = sh_x + pose.get("head_dx", 0.8)
	head_y = sh_y + pose.get("head_dy", -7.5)

	lf = pose.get("lf", (-4.5, -1.0))
	rf = pose.get("rf", (4.5, -1.0))
	lk = pose.get("lk", ((hip[0] + lf[0]) * 0.5 + 1.5, (hip[1] + lf[1]) * 0.5))
	rk = pose.get("rk", ((hip[0] + rf[0]) * 0.5 + 2.0, (hip[1] + rf[1]) * 0.5))

	aim_ang = pose.get("aim_ang", None)
	bh = pose.get("bh", (sh_x - 3.0, sh_y + 7.5))
	fh = pose.get("fh", (sh_x + 6.5, sh_y + 6.0))

	cape_flow = pose.get("cape_flow", (-9.0, 2.0))
	plume_flow = pose.get("plume_flow", (-10.0, -2.0))
	wave = pose.get("wave", 0.0)
	crouch = pose.get("crouch", False)
	hide_bow = pose.get("hide_bow", False)

	# --- Layer 0: Back VFX ---
	vfx = pose.get("vfx", None)
	if vfx == "dash":
		_draw_dash_wake(cv, hero, ax, ay, f, pose.get("vfx_t", 1), sh_x, sh_y, hip)
	elif vfx == "ult_back":
		_draw_ult_back(cv, hero, ax, ay, f, pose.get("vfx_t", 0), sh_x, sh_y, hip)

	# --- Layer 1: Back cloak / cape & quiver ---
	if hero == "kazan":
		# Tattered volcanic obsidian cape with glowing ember hem!
		c0 = P(sh_x - 4.0, sh_y + 0.5)
		c1 = P(sh_x + 2.5, sh_y + 1.5)
		tail_len = 22.0 if not crouch else 14.0
		fx, fy = cape_flow
		b1 = P(hip[0] + fx * 1.15 - 3.0, min(-2.0, sh_y + tail_len + fy + math.sin(wave) * 1.6))
		b2 = P(hip[0] + fx * 0.72, min(-2.5, sh_y + tail_len - 2.0 + fy * 0.7 - math.sin(wave) * 1.2))
		b3 = P(hip[0] + fx * 0.35 + 2.5, min(-2.0, sh_y + tail_len - 1.0 + fy * 0.4 + math.cos(wave) * 1.0))
		b4 = P(hip[0] + 4.0, min(-3.0, hip[1] + 9.0))
		cv.poly([c0, c1, b4, b3, b2, b1], K["obs_d"], K["obs_m"], K["obs_h"],
				edge_col=K["crim_m"], edge_y_frac=0.72)
		cv.line(b1[0], b1[1], b2[0], b2[1], K["ember"], 1.3)
		cv.line(b2[0], b2[1], b3[0], b3[1], K["gold"], 1.1)
		cv.px(round(b1[0]), round(b1[1]), K["solar"])
		# Animated flaming phoenix scarf billowing from Kazan's collar/shoulders!
		s0 = P(sh_x - 2.0, sh_y + 0.5)
		pf_x, pf_y = plume_flow
		s1 = P(sh_x + pf_x * 0.55 - 2.5, sh_y - 1.0 + pf_y * 0.45 + math.sin(wave) * 1.6)
		s2 = P(sh_x + pf_x * 1.15 - 3.0, sh_y + 1.2 + pf_y * 0.9 + math.cos(wave * 1.3) * 2.2)
		s3 = P(sh_x + pf_x * 1.55 - 3.5, sh_y + 3.0 + pf_y * 1.1 + math.sin(wave * 1.8) * 2.5)
		cv.capsule(s0[0], s0[1], s1[0], s1[1], 2.5, 2.0, K["crim_m"], K["ember"], K["solar"], f)
		cv.capsule(s1[0], s1[1], s2[0], s2[1], 1.9, 1.3, K["crim_d"], K["crim_m"], K["ember"], f)
		cv.line(s2[0], s2[1], s3[0], s3[1], K["ember"], 1.1)
		cv.px(round(s3[0]), round(s3[1]), K["solar"])
		# Quiver slung behind shoulder
		q0 = P(sh_x - 4.8, sh_y - 4.0)
		q1 = P(sh_x - 1.2, sh_y + 5.0)
		cv.capsule(q0[0], q0[1], q1[0], q1[1], 1.7, 1.5, K["brz_d"], K["brz_m"], K["gold"], f)
		cv.px(round(q0[0] - f), round(q0[1] - 1), K["ember"])
		cv.px(round(q0[0]), round(q0[1] - 1), K["solar"])
	else:
		# Nyx: flowing starry night cloak with forked celestial tails & golden star runes!
		c0 = P(sh_x - 3.5, sh_y + 0.5)
		c1 = P(sh_x + 2.0, sh_y + 1.5)
		tail_len = 24.0 if not crouch else 15.0
		fx, fy = cape_flow
		b1 = P(hip[0] + fx * 1.25 - 2.5, min(-2.0, sh_y + tail_len + fy + math.sin(wave) * 1.8))
		b2 = P(hip[0] + fx * 0.70, min(-4.5, sh_y + tail_len - 4.5 + fy * 0.6))
		b3 = P(hip[0] + fx * 0.35 + 2.5, min(-2.0, sh_y + tail_len - 0.5 + fy * 0.4 - math.sin(wave) * 1.2))
		b4 = P(hip[0] + 4.0, min(-3.5, hip[1] + 9.0))
		cv.poly([c0, c1, b4, b3, b2, b1], N["void"], N["ind"], N["vio_m"],
				edge_col=N["lav"], edge_y_frac=0.84, stars=N["rune"])
		cv.line(b1[0], b1[1], b2[0], b2[1], N["pink"], 1.1)
		cv.px(round(b1[0]), round(b1[1]), N["ivory"])
		# Shimmering turquoise-lavender ribbon streaming from waist!
		r0 = P(hip[0] - 2.0, hip[1] - 1.5)
		r1 = P(hip[0] + fx * 0.85 - 3.5, hip[1] + 2.5 + math.sin(wave + 1.1) * 2.2)
		r2 = P(hip[0] + fx * 1.40 - 4.5, hip[1] + 4.5 + math.cos(wave) * 2.8)
		cv.line(r0[0], r0[1], r1[0], r1[1], N["teal_b"], 1.7)
		cv.line(r1[0], r1[1], r2[0], r2[1], N["teal_d"], 1.2)
		cv.px(round(r2[0]), round(r2[1]), N["ivory"])

	# --- Layer 2: Back leg & back arm ---
	lh0, lk0, lf0 = P(*hip), P(*lk), P(*lf)
	if hero == "kazan":
		cv.capsule(lh0[0], lh0[1], lk0[0], lk0[1], 2.5, 2.1, K["obs_d"], K["obs_m"], 0, f)
		cv.capsule(lk0[0], lk0[1], lf0[0], lf0[1], 2.0, 1.7, K["brz_d"], K["obs_d"], K["brz_m"], f)
		cv.rect(round(lf0[0] - 1.5), round(lf0[1] - 1), 4, 2, K["brz_d"])
	else:
		cv.capsule(lh0[0], lh0[1], lk0[0], lk0[1], 2.0, 1.7, N["void"], N["vio_m"], 0, f)
		cv.capsule(lk0[0], lk0[1], lf0[0], lf0[1], 1.6, 1.3, N["void"], N["sil_d"], N["sil_m"], f)
		cv.rect(round(lf0[0] - 1.5), round(lf0[1] - 1), 3, 2, N["sil_d"])

	bs0 = P(sh_x - 2.0, sh_y + 1.5)
	bh0 = P(*bh)
	be0 = ((bs0[0] + bh0[0]) * 0.5 - f * 1.0, (bs0[1] + bh0[1]) * 0.5 + 1.2)
	if hero == "kazan":
		cv.capsule(bs0[0], bs0[1], be0[0], be0[1], 1.9, 1.6, K["crim_d"], K["obs_m"], 0, f)
		cv.capsule(be0[0], be0[1], bh0[0], bh0[1], 1.6, 1.4, K["brz_d"], K["brz_m"], K["gold"], f)
	else:
		cv.capsule(bs0[0], bs0[1], be0[0], be0[1], 1.6, 1.4, N["void"], N["vio_m"], 0, f)
		cv.capsule(be0[0], be0[1], bh0[0], bh0[1], 1.4, 1.2, N["sil_d"], N["sil_m"], N["ivory"], f)

	# --- Layer 3: Front leg ---
	rh0, rk0, rf0 = P(hip[0] + 1.2, hip[1]), P(*rk), P(*rf)
	if hero == "kazan":
		cv.capsule(rh0[0], rh0[1], rk0[0], rk0[1], 2.6, 2.2, K["obs_d"], K["obs_m"], K["obs_h"], f)
		cv.capsule(rk0[0], rk0[1], rf0[0], rf0[1], 2.1, 1.8, K["obs_d"], K["brz_m"], K["gold"], f)
		cv.rect(round(rf0[0] - 1.5), round(rf0[1] - 1), 4, 2, K["brz_m"])
		cv.px(round(rk0[0] + f), round(rk0[1]), K["gold"])
	else:
		cv.capsule(rh0[0], rh0[1], rk0[0], rk0[1], 2.1, 1.8, N["void"], N["vio_m"], N["vio_h"], f)
		cv.capsule(rk0[0], rk0[1], rf0[0], rf0[1], 1.6, 1.4, N["void"], N["sil_d"], N["sil_m"], f)
		cv.rect(round(rf0[0] - 1.5), round(rf0[1] - 1), 3, 2, N["sil_m"])

	# --- Layer 4: Torso, armor/tunic, waist sash & shoulders ---
	t_bot = P(hip[0], hip[1])
	t_top = P(sh_x, sh_y + 1.0)
	if hero == "kazan":
		cv.capsule(t_bot[0], t_bot[1], t_top[0], t_top[1], 3.8, 4.9, K["obs_d"], K["obs_m"], K["obs_h"], f)
		# Armored fauld / tasset hanging from waist
		fa0, fa1 = P(hip[0] - 3.5, hip[1] - 0.5), P(hip[0] + 4.2, hip[1] - 0.5)
		fa2, fa3 = P(hip[0] + 4.8, min(-3.0, hip[1] + 5.5)), P(hip[0] - 3.0, min(-3.0, hip[1] + 5.0))
		cv.poly([fa0, fa1, fa2, fa3], K["obs_d"], K["obs_m"], K["obs_h"], edge_col=K["gold"], edge_y_frac=0.80)
		# Crimson waist sash + golden buckle
		sash_l = P(hip[0] - 4.2, hip[1] - 1.2)
		sash_r = P(hip[0] + 4.4, hip[1] - 0.8)
		cv.line(sash_l[0], sash_l[1], sash_r[0], sash_r[1], K["crim_m"], 2.4)
		cv.line(sash_l[0], sash_l[1] + 1, sash_r[0], sash_r[1] + 1, K["ember"], 1.1)
		cv.px(round(P(hip[0] + 1.8, hip[1] - 1.2)[0]), round(P(hip[0] + 1.8, hip[1] - 1.2)[1]), K["solar"])
		# Glowing phoenix chest emblem
		ch = P(sh_x + 1.8, sh_y + 4.8)
		cv.px(round(ch[0]), round(ch[1]), K["solar"])
		cv.px(round(ch[0] - f), round(ch[1] - 1), K["gold"])
		cv.px(round(ch[0] + f), round(ch[1] - 1), K["gold"])
		cv.px(round(ch[0]), round(ch[1] + 1), K["ember"])
		# Broad sculpted golden phoenix shoulder pauldron!
		pa = P(sh_x - 0.8, sh_y + 1.5)
		cv.disc(pa[0], pa[1], 3.4, K["brz_m"])
		cv.disc(pa[0] - 0.5, pa[1] - 0.8, 2.5, K["gold"])
		cv.px(round(pa[0] - 1), round(pa[1] - 2), K["solar"])
		cv.px(round(pa[0] - 2 * f), round(pa[1] + 1), K["ember"])
	else:
		cv.capsule(t_bot[0], t_bot[1], t_top[0], t_top[1], 2.9, 3.8, N["void"], N["vio_m"], N["vio_h"], f)
		tab0 = P(hip[0] - 1.5, hip[1] - 1.0)
		tab1 = P(hip[0] + 3.0, hip[1] - 1.0)
		tab2 = P(hip[0] + 3.8, min(-2.5, hip[1] + 8.5))
		tab3 = P(hip[0] - 0.5, min(-3.0, hip[1] + 7.5))
		cv.poly([tab0, tab1, tab2, tab3], N["void"], N["vio_m"], N["vio_h"], edge_col=N["pink"], edge_y_frac=0.78)
		s0 = P(hip[0] - 3.5, hip[1] - 1.5)
		s1 = P(hip[0] + 3.5, hip[1] - 1.0)
		cv.line(s0[0], s0[1], s1[0], s1[1], N["teal_d"], 2.2)
		cv.line(s0[0], s0[1] - 0.5, s1[0], s1[1] - 0.5, N["teal_b"], 1.3)
		cl = P(hip[0] + 1.2, hip[1] - 1.5)
		cv.px(round(cl[0]), round(cl[1]), N["ivory"])
		sm0 = P(sh_x - 3.5, sh_y + 1.5)
		sm1 = P(sh_x + 3.2, sh_y + 2.0)
		cv.line(sm0[0], sm0[1], sm1[0], sm1[1], N["sil_m"], 2.2)
		cv.line(sm0[0], sm0[1] - 1.0, sm1[0], sm1[1] - 0.8, N["ivory"], 1.1)

	# --- Layer 5: Headpiece / Mask / Hood + Floating Crescent Crown ---
	head_tilt = pose.get("head_tilt", "mid")
	hp = P(head_x, head_y)
	if hero == "kazan":
		tpl = KAZAN_HEAD_UP if head_tilt == "up" else (KAZAN_HEAD_DOWN if head_tilt == "down" else KAZAN_HEAD)
		ox = round(hp[0] - len(tpl[0]) * 0.5)
		oy = round(hp[1] - len(tpl) * 0.5)
		cv.stamp(tpl, KAZAN_HEAD_MAP, ox, oy, flip=(f < 0))
	else:
		# Soft draped hood cowl flowing neatly into shoulders (no beak sticking back!)
		hc0 = P(head_x - 3.0, head_y - 1.5)
		hc1 = P(sh_x - 4.2, sh_y + 1.5)
		cv.capsule(hc0[0], hc0[1], hc1[0], hc1[1], 2.2, 2.5, N["void"], N["vio_m"], N["vio_h"], f)
		tpl = NYX_HEAD_UP if head_tilt == "up" else (NYX_HEAD_DOWN if head_tilt == "down" else NYX_HEAD)
		ox = round(hp[0] - len(tpl[0]) * 0.5)
		oy = round(hp[1] - len(tpl) * 0.5 - 1.5)
		cv.stamp(tpl, NYX_HEAD_MAP, ox, oy, flip=(f < 0))

	# --- Layer 6: Bow & Front Arm ---
	fs0 = P(sh_x + 1.0, sh_y + 2.0)
	fh0 = P(*fh)
	fe0 = ((fs0[0] + fh0[0]) * 0.5 - f * 0.6, (fs0[1] + fh0[1]) * 0.5 + 1.5)
	if not hide_bow:
		if aim_ang is not None:
			world_ang = aim_ang if f > 0 else math.pi - aim_ang
			draw_bow(cv, hero, fh0[0], fh0[1], world_ang,
					pose.get("draw_pull", 0.5), pose.get("has_arrow", True),
					pose.get("glow_tip", False), f)
		else:
			carry_ang = pose.get("carry_ang", 0.45)
			world_ang = carry_ang if f > 0 else math.pi - carry_ang
			draw_bow(cv, hero, fh0[0], fh0[1], world_ang, 0.0, False, False, f)

	if hero == "kazan":
		cv.capsule(fs0[0], fs0[1], fe0[0], fe0[1], 2.0, 1.7, K["obs_d"], K["obs_m"], K["obs_h"], f)
		cv.capsule(fe0[0], fe0[1], fh0[0], fh0[1], 1.7, 1.5, K["brz_d"], K["brz_m"], K["gold"], f)
		cv.px(round(fh0[0]), round(fh0[1]), K["skin_l"])
	else:
		cv.capsule(fs0[0], fs0[1], fe0[0], fe0[1], 1.6, 1.4, N["void"], N["vio_m"], N["vio_h"], f)
		cv.capsule(fe0[0], fe0[1], fh0[0], fh0[1], 1.5, 1.2, N["sil_d"], N["sil_m"], N["ivory"], f)
		cv.px(round(fh0[0]), round(fh0[1]), N["skin_l"])

	# --- Layer 7: Foreground VFX ---
	if vfx == "melee":
		_draw_melee_vfx(cv, hero, ax, ay, f, pose.get("vfx_t", 1), sh_x, sh_y)
	elif vfx == "shoot":
		_draw_shoot_vfx(cv, hero, fh0[0], fh0[1], aim_ang if aim_ang is not None else 0.0, f, pose.get("vfx_t", 0))
	elif vfx == "ult_back":
		_draw_ult_front(cv, hero, ax, ay, f, pose.get("vfx_t", 0), sh_x, sh_y, hip)

	return cv


def _draw_dash_wake(cv: Canvas, hero: str, ax: int, ay: int, f: int, stage: int,
		sh_x: float, sh_y: float, hip: tuple[float, float]) -> None:
	"""Organic curved flame comet wake for Kazan, flowing astral ribbons for Nyx."""
	def P(rx: float, ry: float) -> tuple[float, float]:
		return (ax + rx * f, ay + ry)

	if hero == "kazan":
		if stage == 0:
			for rx, ry, r, c in [(-11, -5, 4.8, K["crim_m"]), (-14, -3, 3.8, K["ember"]),
					(-9, -4, 3.0, K["solar"]), (-7, -3, 1.6, K["hot"])]:
				p = P(rx, ry)
				cv.disc(p[0], p[1], r, c)
		elif stage in (1, 2):
			# Curved swirling fire plume envelope wrapping around Kazan!
			reach = 31 if stage == 1 else 36
			pts_outer = [P(2, -31), P(-14, -29), P(-reach, -22), P(-reach + 6, -15),
					P(-reach - 2, -10), P(-16, -2), P(0, -3)]
			pts_mid = [P(1, -27), P(-12, -25), P(-reach + 5, -18), P(-reach + 9, -13),
					P(-reach + 3, -9), P(-12, -5), P(0, -6)]
			pts_core = [P(0, -22), P(-10, -20), P(-reach + 11, -15), P(-10, -9), P(0, -10)]
			cv.poly(pts_outer, K["crim_d"], K["crim_m"], K["ember"])
			cv.poly(pts_mid, K["ember"], K["gold"], K["solar"])
			cv.poly(pts_core, K["solar"], K["hot"], K["hot"])
			# Curving flame sparks
			for sx, sy, sc in [(-reach - 3, -24, K["solar"]), (-reach + 1, -14, K["hot"]),
					(-reach - 4, -7, K["ember"]), (-20, -32, K["gold"])]:
				p = P(sx, sy)
				cv.disc(p[0], p[1], 1.2, sc)
		else:
			for rx, ry, r, c in [(-14, -5, 4.2, K["ash_d"]), (-11, -7, 3.2, K["ash_l"]),
					(-8, -4, 2.4, K["ember"]), (-18, -11, 1.8, K["solar"])]:
				p = P(rx, ry)
				cv.disc(p[0], p[1], r, c)
	else:
		if stage == 0:
			for rx, ry, r, c in [(-10, -16, 4.4, N["vio_h"]), (-12, -16, 2.8, N["pink"]),
					(-9, -16, 1.6, N["star"])]:
				p = P(rx, ry)
				cv.disc(p[0], p[1], r, c)
		elif stage in (1, 2):
			# Sweeping S-curved astral comet ribbons + starry trail!
			reach = 31 if stage == 1 else 36
			pts_outer = [P(1, -30), P(-13, -27), P(-reach, -20), P(-reach + 7, -14),
					P(-reach - 1, -8), P(-15, -3), P(0, -4)]
			pts_teal = [P(0, -23), P(-11, -21), P(-reach + 6, -15), P(-14, -10), P(0, -11)]
			cv.poly(pts_outer, N["void"], N["vio_h"], N["pink"], stars=N["star"])
			cv.poly(pts_teal, N["teal_d"], N["teal_b"], N["ivory"])
			# Crisp 4-point pixel stars!
			for sx, sy, sc in [(-17, -28, N["ivory"]), (-27, -16, N["star"]),
					(-22, -6, N["teal_b"]), (-reach - 2, -21, N["pink"])]:
				p = P(sx, sy)
				x0, y0 = round(p[0]), round(p[1])
				cv.px(x0, y0, sc)
				cv.px(x0 - 1, y0, N["lav"])
				cv.px(x0 + 1, y0, N["lav"])
				cv.px(x0, y0 - 1, N["lav"])
				cv.px(x0, y0 + 1, N["lav"])
		else:
			for rx, ry, sc in [(-14, -19, N["ivory"]), (-19, -11, N["teal_b"]),
					(-11, -5, N["pink"]), (-16, -25, N["rune"])]:
				p = P(rx, ry)
				cv.disc(p[0], p[1], 1.5, sc)


def _draw_melee_vfx(cv: Canvas, hero: str, ax: int, ay: int, f: int, stage: int,
		sh_x: float, sh_y: float) -> None:
	cx = ax + (sh_x + 4.0) * f
	cy = ay + sh_y + 5.0
	if stage == 0:
		gx = ax + (sh_x - 6.0) * f
		gy = ay + sh_y - 10.0
		c1 = K["hot"] if hero == "kazan" else N["star"]
		c2 = K["ember"] if hero == "kazan" else N["teal_b"]
		cv.line(gx - 3, gy, gx + 3, gy, c2, 1.0)
		cv.line(gx, gy - 3, gx, gy + 3, c2, 1.0)
		cv.px(round(gx), round(gy), c1)
	elif stage in (1, 2):
		r_out = 26.0 if stage == 1 else 28.0
		r_in = 11.0 if stage == 1 else 16.0
		if f > 0:
			a0, a1 = (-1.35, 1.15) if stage == 1 else (-0.85, 1.35)
		else:
			a0, a1 = (math.pi + 1.35, math.pi - 1.15) if stage == 1 else (math.pi + 0.85, math.pi - 1.35)
		cols = [K["crim_d"], K["crim_m"], K["ember"], K["solar"], K["hot"]] if hero == "kazan" else \
			[N["vio_h"], N["lav"], N["pink"], N["teal_b"], N["ivory"], N["star"]]
		cv.stamp_arc(cx, cy, r_in, r_out, a0, a1, cols, jagged=(hero == "kazan"), seed=stage * 7)
		tx, ty = cx + math.cos(a1) * (r_out - 2), cy + math.sin(a1) * (r_out - 2)
		cv.disc(tx, ty, 2.0, K["hot"] if hero == "kazan" else N["star"])


def _draw_shoot_vfx(cv: Canvas, hero: str, gx: float, gy: float, aim_ang: float, f: int, stage: int) -> None:
	if stage > 2:
		return
	ang = aim_ang if f > 0 else math.pi - aim_ang
	dx, dy = math.cos(ang), math.sin(ang)
	nx, ny = -dy, dx
	px, py = gx + dx * (5.0 + stage * 2.0), gy + dy * (5.0 + stage * 2.0)
	c_core = K["hot"] if hero == "kazan" else N["star"]
	c_mid = K["solar"] if hero == "kazan" else N["teal_b"]
	c_out = K["ember"] if hero == "kazan" else N["pink"]
	if stage == 0:
		cv.disc(px, py, 2.6, c_out)
		cv.disc(px, py, 1.5, c_core)
		cv.line(px - nx * 4, py - ny * 4, px + nx * 4, py + ny * 4, c_mid, 1.0)
	elif stage == 1:
		cv.px(round(px + nx * 3), round(py + ny * 3), c_mid)
		cv.px(round(px - nx * 3), round(py - ny * 3), c_mid)
		cv.px(round(px + dx * 2), round(py + dy * 2), c_core)
	else:
		cv.px(round(px + nx * 4), round(py + ny * 4), c_out)
		cv.px(round(px - nx * 4), round(py - ny * 4), c_out)


def _draw_ult_back(cv: Canvas, hero: str, ax: int, ay: int, f: int, stage: int,
		sh_x: float, sh_y: float, hip: tuple[float, float]) -> None:
	def P(rx: float, ry: float) -> tuple[float, float]:
		return (ax + rx * f, ay + ry)

	cx, cy = P(sh_x, sh_y + 4.0)
	if hero == "kazan":
		if stage == 0:
			# Coiling solar fire vortex gathering around Kazan
			cv.stamp_arc(cx, cy + 4, 11, 17, -math.pi, math.pi,
					[K["crim_d"], K["crim_m"], K["ember"], K["solar"]], jagged=True, seed=1)
		elif stage in (1, 2, 3):
			# SWEEPING LAYERED PHOENIX WINGS (sculpted curved fire-wing silhouettes!)
			spread = 1.0 if stage == 1 else (1.16 if stage == 2 else 1.08)
			w_up = 26.0 * spread
			w_back = 30.0 * spread
			# Sweeping upper wing + lower wing feather sweep behind Kazan!
			wing_outer = [
				P(sh_x + 2, sh_y + 2),
				P(sh_x - 8 * spread, sh_y - 16 * spread),
				P(sh_x - w_back, sh_y - w_up * 0.85),
				P(sh_x - w_back * 0.72, sh_y - 6),
				P(sh_x - w_back * 0.92, sh_y + 2),
				P(sh_x - w_back * 0.58, sh_y + 10),
				P(sh_x - w_back * 0.72, sh_y + 16),
				P(sh_x - 6, sh_y + 14),
			]
			wing_mid = [
				P(sh_x + 1, sh_y + 2),
				P(sh_x - 7 * spread, sh_y - 12 * spread),
				P(sh_x - w_back * 0.82, sh_y - w_up * 0.65),
				P(sh_x - w_back * 0.55, sh_y - 4),
				P(sh_x - w_back * 0.70, sh_y + 3),
				P(sh_x - 5, sh_y + 11),
			]
			wing_core = [
				P(sh_x, sh_y + 2),
				P(sh_x - 6 * spread, sh_y - 7 * spread),
				P(sh_x - w_back * 0.52, sh_y - w_up * 0.35),
				P(sh_x - w_back * 0.40, sh_y + 3),
				P(sh_x - 4, sh_y + 7),
			]
			cv.poly(wing_outer, K["crim_d"], K["crim_m"], K["ember"])
			cv.poly(wing_mid, K["ember"], K["gold"], K["solar"])
			cv.poly(wing_core, K["solar"], K["hot"], K["hot"])
			# Secondary front sweeping wing tip framing the surge!
			fw_outer = [P(sh_x + 3, sh_y + 1), P(sh_x + 14 * spread, sh_y - 13 * spread),
					P(sh_x + 22 * spread, sh_y - 18 * spread), P(sh_x + 16 * spread, sh_y - 3),
					P(sh_x + 10, sh_y + 6)]
			fw_core = [P(sh_x + 3, sh_y + 1), P(sh_x + 12 * spread, sh_y - 9 * spread),
					P(sh_x + 15 * spread, sh_y - 11 * spread), P(sh_x + 10, sh_y - 1)]
			cv.poly(fw_outer, K["crim_m"], K["ember"], K["gold"])
			cv.poly(fw_core, K["solar"], K["hot"], K["hot"])
			# Blazing nova aura halo
			cv.stamp_arc(cx, cy, 13, 18, -math.pi, math.pi,
					[K["crim_m"], K["ember"], K["solar"]], jagged=True, seed=stage * 3)
		else:
			# Full 360-degree expanding solar-nova ember ring!
			cv.stamp_arc(cx, cy + 2, 17, 25, -math.pi, math.pi,
					[K["crim_d"], K["crim_m"], K["ember"], K["solar"], K["hot"]], jagged=True, seed=9)
	else:
		if stage == 0:
			pts = [P(sh_x, sh_y - 17), P(sh_x + 15, sh_y + 4), P(sh_x, sh_y + 23), P(sh_x - 15, sh_y + 4)]
			cv.poly(pts, N["void"], N["vio_h"], N["lav"], stars=N["star"])
			pts2 = [P(sh_x, sh_y - 12), P(sh_x + 10, sh_y + 4), P(sh_x, sh_y + 18), P(sh_x - 10, sh_y + 4)]
			cv.poly(pts2, N["vio_h"], N["pink"], N["ivory"])
		elif stage == 1:
			cv.stamp_arc(cx, cy, 12, 24, -2.5, 2.5,
					[N["void"], N["vio_h"], N["lav"], N["pink"], N["ivory"], N["star"]], seed=2)
			tear = [P(sh_x, sh_y - 25), P(sh_x + 7, sh_y + 4), P(sh_x, sh_y + 26), P(sh_x - 7, sh_y + 4)]
			cv.poly(tear, N["teal_d"], N["teal_b"], N["star"])
		elif stage in (2, 3):
			r_out = 26.0 if stage == 2 else 29.0
			r_in = 15.0 if stage == 2 else 21.0
			cv.stamp_arc(cx, cy, r_in, r_out, -2.4, 0.9,
					[N["vio_h"], N["lav"], N["pink"], N["ivory"], N["star"]], seed=stage)
			cv.stamp_arc(cx, cy, r_in - 2, r_out - 3, 0.7, 3.6,
					[N["void"], N["teal_d"], N["teal_b"], N["ivory"]], seed=stage + 4)
		else:
			for ang_i in range(6):
				ang = ang_i * math.pi / 3.0 + 0.3
				sx, sy = cx + math.cos(ang) * 20.0, cy + math.sin(ang) * 18.0
				cv.px(round(sx), round(sy), N["star"])
				cv.px(round(sx + 1), round(sy), N["pink"])
				cv.px(round(sx - 1), round(sy), N["pink"])
				cv.px(round(sx), round(sy + 1), N["teal_b"])
				cv.px(round(sx), round(sy - 1), N["teal_b"])


def _draw_ult_front(cv: Canvas, hero: str, ax: int, ay: int, f: int, stage: int,
		sh_x: float, sh_y: float, hip: tuple[float, float]) -> None:
	cx = ax + sh_x * f
	cy = ay + sh_y + 4.0
	if hero == "kazan" and stage in (1, 2):
		cv.stamp_arc(cx + 5 * f, cy, 9, 15, -1.15 if f > 0 else math.pi - 1.15,
				1.15 if f > 0 else math.pi + 1.15, [K["ember"], K["solar"], K["hot"]], jagged=True, seed=stage)
	elif hero == "nyx" and stage in (1, 2):
		cv.line(cx - 12, cy, cx + 12, cy, N["teal_b"], 1.0)
		cv.line(cx, cy - 12, cx, cy + 12, N["ivory"], 1.0)
		cv.disc(cx, cy, 2.5, N["star"])


def build_poses(hero: str) -> dict[str, list[dict]]:
	clips: dict[str, list[dict]] = {}

	clips["idle"] = [{
		"hip": (0.0, -16.5), "lean": 0.8, "torso_h": 12.5,
		"lf": (-4.5, -1.0), "rf": (5.0, -1.0),
		"bh": (-2.5, -20.5), "fh": (7.5, -21.0),
		"cape_flow": (-7.5, 1.5), "plume_flow": (-8.5, -0.5),
		"carry_ang": 0.42, "wave": 0.0,
	}]

	walk_seq = []
	for i in range(6):
		ph = i * (2 * math.pi / 6)
		s, c = math.sin(ph), math.cos(ph)
		bob = -abs(c) * 1.4
		lf_x, rf_x = -s * 7.0, s * 7.0
		lf_y = -1.0 - max(0.0, c) * 3.0
		rf_y = -1.0 - max(0.0, -c) * 3.0
		walk_seq.append({
			"hip": (0.5, -16.0 + bob), "lean": 2.4, "torso_h": 12.2,
			"lf": (lf_x, lf_y), "rf": (rf_x, rf_y),
			"lk": (lf_x * 0.5 + 2.2, -8.5 + bob - max(0.0, c) * 1.8),
			"rk": (rf_x * 0.5 + 2.4, -8.5 + bob - max(0.0, -c) * 1.8),
			"bh": (-1.5 - s * 3.5, -20.0 + bob),
			"fh": (7.5 + s * 2.2, -21.0 + bob),
			"cape_flow": (-10.5 - abs(s) * 2.0, 0.5 + s * 1.5),
			"plume_flow": (-11.0, 0.0 + c * 1.6),
			"carry_ang": 0.36 + s * 0.12, "wave": ph,
		})
	clips["walk"] = walk_seq

	jump_seq = []
	for i in range(6):
		t = i / 5.0
		lift = 3.5 * math.sin(t * math.pi * 0.85)
		jump_seq.append({
			"hip": (0.0, -17.5 - lift * 0.5), "lean": 1.6 - t * 0.8, "torso_h": 12.5,
			"lf": (-4.5, -2.5 - lift), "rf": (4.0, -5.5 - lift),
			"lk": (-1.5, -9.5 - lift), "rk": (6.5, -11.5 - lift),
			"bh": (-3.5, -24.0 - lift * 0.5), "fh": (7.5, -25.0 - lift * 0.5),
			"cape_flow": (-8.5, 5.5 + t * 2.5), "plume_flow": (-8.0, 3.5 + t * 2.0),
			"carry_ang": 0.25 - t * 0.2, "wave": t * 2.2,
		})
	clips["jump"] = jump_seq

	fall_seq = []
	for i in range(6):
		t = i / 5.0
		fall_seq.append({
			"hip": (0.0, -17.0), "lean": 0.5 + t * 1.0, "torso_h": 12.2,
			"lf": (-5.0, -3.5 + t * 2.0), "rf": (4.5, -2.0 + t * 1.0),
			"lk": (-1.5, -10.5), "rk": (5.5, -9.5),
			"bh": (-4.5, -26.5 - t * 1.5), "fh": (8.0, -24.5 - t * 1.0),
			"cape_flow": (-9.5, -6.5 - math.sin(t * math.pi) * 2.5),
			"plume_flow": (-9.0, -5.5 - t * 1.5),
			"carry_ang": 0.55, "wave": t * 2.8 + 1.0,
		})
	clips["fall"] = fall_seq

	clips["crouch"] = [{
		"hip": (0.0, -9.5), "lean": 3.5, "torso_h": 8.0,
		"head_dx": 1.5, "head_dy": -6.2,
		"lf": (-5.5, -1.0), "rf": (5.5, -1.0),
		"lk": (-2.0, -5.5), "rk": (7.0, -5.5),
		"bh": (-1.0, -12.0), "fh": (8.5, -13.0),
		"cape_flow": (-9.5, 1.0), "plume_flow": (-9.5, 0.5),
		"carry_ang": 0.20, "crouch": True, "head_tilt": "down",
	}]

	# Aim & shoot in all 5 elevations — cleanly lifted overhead for _up!
	elevations = [
		("", 0.0, "mid", 9.8, 0.0),
		("_high", -math.pi * 0.25, "up", 11.0, -2.0),
		("_up", -math.pi * 0.50, "up", 14.5, -3.5),
		("_low", math.pi * 0.25, "down", 9.8, 1.0),
		("_down", math.pi * 0.50, "down", 9.5, 2.0),
	]
	for suffix, ang, tilt, bow_r, dy_bias in elevations:
		dx, dy = math.cos(ang), math.sin(ang)
		aim_seq = []
		for i in range(4):
			pull = [0.15, 0.55, 0.90, 1.0][i]
			sh_y = -29.0
			fh = (1.8 + dx * bow_r, sh_y + 2.5 + dy_bias + dy * bow_r)
			bh = (fh[0] - dx * (3.0 + pull * 5.8), fh[1] - dy * (3.0 + pull * 5.8))
			aim_seq.append({
				"hip": (0.0, -16.5), "lean": 0.5 - pull * 1.0, "torso_h": 12.5,
				"lf": (-5.5, -1.0), "rf": (5.5, -1.0),
				"bh": bh, "fh": fh,
				"aim_ang": ang, "draw_pull": pull, "has_arrow": True,
				"glow_tip": i >= 2, "head_tilt": tilt,
				"cape_flow": (-8.5 - pull * 1.5, 1.0), "plume_flow": (-9.5, -0.5 + i * 0.4),
				"wave": i * 0.7,
			})
		clips[f"aim{suffix}"] = aim_seq

		shoot_seq = []
		for i in range(5):
			rec = [1.0, 0.7, 0.4, 0.2, 0.0][i]
			sh_y = -29.0
			fh = (1.8 + dx * (bow_r + 0.5 - rec * 1.5), sh_y + 2.5 + dy_bias + dy * (bow_r + 0.5 - rec * 1.5))
			bh = (1.8 - dx * (5.5 + rec * 3.0), sh_y + 2.5 + dy_bias - dy * (5.5 + rec * 3.0))
			shoot_seq.append({
				"hip": (-rec * 1.2, -16.5), "lean": -0.5 * rec, "torso_h": 12.5,
				"lf": (-5.5, -1.0), "rf": (5.5, -1.0),
				"bh": bh, "fh": fh,
				"aim_ang": ang, "draw_pull": 0.0, "has_arrow": False,
				"head_tilt": tilt, "vfx": "shoot", "vfx_t": i,
				"cape_flow": (-9.5 - rec * 2.5, 1.0), "plume_flow": (-10.5 - rec * 2.0, -0.5),
				"wave": i * 0.8 + 0.5,
			})
		clips[f"shoot{suffix}"] = shoot_seq

	dash_seq = []
	for i in range(4):
		lean = [5.0, 7.5, 7.0, 3.0][i]
		dash_seq.append({
			"hip": (1.5, -14.5), "lean": lean, "torso_h": 11.5,
			"lf": (-6.5, -2.0 if i in (1, 2) else -1.0),
			"rf": (6.5, -1.0 if i != 2 else -3.0),
			"bh": (-5.0, -19.5), "fh": (8.5, -18.5),
			"cape_flow": (-15.0, -1.0), "plume_flow": (-15.5, -1.5),
			"head_tilt": "down", "carry_ang": 0.8,
			"vfx": "dash", "vfx_t": i, "wave": i * 1.2,
		})
	clips["dash"] = dash_seq

	clips["melee"] = [
		{
			"hip": (-1.5, -16.0), "lean": -2.0, "torso_h": 12.5,
			"lf": (-5.5, -1.0), "rf": (4.5, -1.0),
			"bh": (-5.0, -34.0), "fh": (-2.0, -35.0),
			"cape_flow": (-7.0, 1.0), "plume_flow": (-9.0, -1.5),
			"hide_bow": True, "vfx": "melee", "vfx_t": 0, "wave": 0.0,
		},
		{
			"hip": (2.5, -15.5), "lean": 5.0, "torso_h": 12.0,
			"lf": (-6.0, -1.0), "rf": (7.5, -1.0),
			"bh": (-4.0, -22.0), "fh": (13.0, -24.0),
			"cape_flow": (-13.0, 0.5), "plume_flow": (-13.5, -1.0),
			"hide_bow": True, "vfx": "melee", "vfx_t": 1, "wave": 1.1,
		},
		{
			"hip": (2.0, -16.0), "lean": 3.8, "torso_h": 12.2,
			"lf": (-5.5, -1.0), "rf": (7.0, -1.0),
			"bh": (-3.0, -21.0), "fh": (11.5, -18.0),
			"cape_flow": (-11.5, 1.0), "plume_flow": (-12.0, -0.5),
			"hide_bow": True, "vfx": "melee", "vfx_t": 2, "wave": 2.0,
		},
		{
			"hip": (0.5, -16.5), "lean": 1.2, "torso_h": 12.5,
			"lf": (-4.5, -1.0), "rf": (5.0, -1.0),
			"bh": (-2.5, -20.5), "fh": (7.5, -21.0),
			"cape_flow": (-8.0, 1.5), "plume_flow": (-9.0, -0.5),
			"carry_ang": 0.4, "wave": 2.8,
		},
	]

	clips["ult"] = [
		{
			"hip": (-1.0, -13.5), "lean": 3.0, "torso_h": 11.0,
			"lf": (-5.5, -1.0), "rf": (5.5, -1.0),
			"bh": (-5.5, -20.0), "fh": (8.5, -24.0),
			"cape_flow": (-11.0, -2.0), "plume_flow": (-11.5, -3.0),
			"head_tilt": "up", "carry_ang": -0.35,
			"vfx": "ult_back", "vfx_t": 0, "wave": 0.0,
		},
		{
			"hip": (2.0, -17.5), "lean": 6.5 if hero == "kazan" else 2.5, "torso_h": 12.0,
			"lf": (-6.5, -4.0), "rf": (6.5, -5.0),
			"bh": (-6.5, -28.0), "fh": (12.0, -27.0),
			"cape_flow": (-15.0, -4.0), "plume_flow": (-15.0, -4.0),
			"head_tilt": "mid", "hide_bow": True,
			"vfx": "ult_back", "vfx_t": 1, "wave": 1.0,
		},
		{
			"hip": (2.5, -18.5), "lean": 7.0 if hero == "kazan" else 1.5, "torso_h": 12.0,
			"lf": (-7.0, -5.0), "rf": (6.0, -4.5),
			"bh": (-7.0, -29.0), "fh": (12.5, -25.0),
			"cape_flow": (-16.0, -3.0), "plume_flow": (-16.0, -3.5),
			"head_tilt": "mid", "hide_bow": True,
			"vfx": "ult_back", "vfx_t": 2, "wave": 2.0,
		},
		{
			"hip": (1.5, -17.0), "lean": 4.0 if hero == "kazan" else 0.5, "torso_h": 12.5,
			"lf": (-5.5, -2.5), "rf": (5.5, -2.5),
			"bh": (-5.5, -27.0), "fh": (10.5, -24.0),
			"cape_flow": (-13.0, -2.0), "plume_flow": (-13.0, -2.5),
			"head_tilt": "up", "hide_bow": True,
			"vfx": "ult_back", "vfx_t": 3, "wave": 3.0,
		},
		{
			"hip": (0.5, -16.5), "lean": 1.2, "torso_h": 12.5,
			"lf": (-5.0, -1.0), "rf": (5.5, -1.0),
			"bh": (-4.0, -24.0), "fh": (9.0, -23.0),
			"cape_flow": (-10.0, 0.5), "plume_flow": (-10.5, -1.0),
			"carry_ang": 0.25, "vfx": "ult_back", "vfx_t": 4, "wave": 4.0,
		},
	]

	clips["death"] = [
		{
			"hip": (-2.0, -16.0), "lean": -4.0, "torso_h": 12.0,
			"lf": (-4.5, -1.0), "rf": (4.5, -1.5),
			"bh": (-7.0, -25.0), "fh": (5.0, -28.0),
			"cape_flow": (-8.0, 2.0), "plume_flow": (-9.0, 1.0),
			"head_tilt": "up", "hide_bow": True,
		},
		{
			"hip": (-4.0, -15.0), "lean": -8.5, "torso_h": 10.5,
			"lf": (-2.0, -4.0), "rf": (6.5, -3.0),
			"bh": (-12.0, -21.0), "fh": (2.0, -24.0),
			"cape_flow": (-11.0, 4.0), "plume_flow": (-12.0, 3.0),
			"head_tilt": "up", "hide_bow": True,
		},
		{
			"hip": (-3.0, -8.5), "lean": -11.5, "torso_h": 5.5,
			"head_dx": -3.0, "head_dy": -4.0,
			"lf": (3.0, -1.5), "rf": (9.5, -1.0),
			"bh": (-13.0, -9.0), "fh": (-2.0, -12.0),
			"cape_flow": (-12.0, 4.0), "plume_flow": (-14.0, 2.0),
			"head_tilt": "up", "hide_bow": True,
		},
		{
			"hip": (0.0, -4.0), "lean": -13.5, "torso_h": 2.0,
			"head_dx": -4.0, "head_dy": -2.5,
			"lf": (8.0, -1.0), "rf": (13.0, -1.0),
			"lk": (4.0, -3.0), "rk": (7.0, -2.5),
			"bh": (-10.0, -2.5), "fh": (-5.0, -4.0),
			"cape_flow": (-9.0, 2.0), "plume_flow": (-11.0, 1.0),
			"head_tilt": "up", "hide_bow": True,
		},
	]

	return clips


def neighbors4(mask: np.ndarray) -> np.ndarray:
	p = np.pad(mask, 1).astype(int)
	return p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]


def neighbors8(mask: np.ndarray) -> np.ndarray:
	p = np.pad(mask, 1).astype(int)
	h, w = mask.shape
	return sum(p[dy:dy + h, dx:dx + w] for dy in range(3) for dx in range(3)) - p[1:-1, 1:-1]


def grow4(mask: np.ndarray) -> np.ndarray:
	return mask | (neighbors4(mask) > 0)


def finalize_frame(cv: Canvas, pal: list[tuple[int, int, int]], grounded: bool) -> tuple[np.ndarray, np.ndarray, list[int]]:
	grid = cv.grid.copy()
	if grounded:
		grid[cv.ay:] = 0

	pad = np.pad(grid, 2, constant_values=0)
	body = pad > 0
	body &= neighbors8(body) > 0
	pad = np.where(body, pad, 0)

	line = grow4(body) & ~body
	rim = grow4(body | line)

	h, w = pad.shape
	rgba = np.zeros((h, w, 4), dtype=np.uint8)
	pal_arr = np.array(pal, dtype=np.uint8)
	rgba[body, :3] = pal_arr[pad[body]]
	rgba[body, 3] = 255
	rgba[line, :3] = pal_arr[1]
	rgba[line, 3] = 255

	ax = cv.ax + 2
	ay = cv.ay + 2
	if grounded and body.any():
		bottom_solid = int(np.nonzero(body.any(1))[0].max())
		ay = bottom_solid + 2

	ys, xs = np.nonzero(rim)
	y0, y1, x0, x1 = int(ys.min()), int(ys.max()) + 1, int(xs.min()), int(xs.max()) + 1
	trimmed_rgba = rgba[y0:y1, x0:x1]
	trimmed_rim = rim[y0:y1, x0:x1]
	anchor = [ax - x0, ay - y0]
	if grounded:
		anchor[1] = trimmed_rgba.shape[0] - 1
	return trimmed_rgba, trimmed_rim, anchor


def pack(sprites: list) -> tuple[list[tuple[int, int]], int]:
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


def contact(hero: str, table: dict, atlas: np.ndarray, half: int,
		pal: list[tuple[int, int, int]], folder: Path) -> None:
	folder.mkdir(parents=True, exist_ok=True)
	colors = pal[1:]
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


def bake_hero(hero: str, sheet_dir: Path | None = None) -> dict:
	pal = PALETTES[hero]
	base_clips = build_poses(hero)

	clip_order = [
		"idle", "walk", "aim", "dash", "melee", "ult", "death",
		"idle_left", "walk_left", "aim_left", "dash_left", "melee_left", "ult_left", "death_left",
		"crouch", "crouch_left",
		"jump", "fall", "shoot",
		"aim_high", "shoot_high", "aim_up", "shoot_up", "aim_low", "shoot_low", "aim_down", "shoot_down",
		"jump_left", "fall_left", "shoot_left",
		"aim_high_left", "shoot_high_left", "aim_up_left", "shoot_up_left",
		"aim_low_left", "shoot_low_left", "aim_down_left", "shoot_down_left",
	]

	sprites = []
	keys = []
	for name in clip_order:
		is_left = name.endswith("_left")
		base_name = name[:-5] if is_left else name
		facing = -1 if is_left else 1
		grounded = base_name not in ("jump", "fall", "ult", "death")
		cw, ch, ax, ay = (96, 86, 48, 66) if base_name in ("dash", "melee", "ult") else (70, 82, 35, 68)
		for pose in base_clips[base_name]:
			cv = draw_hero(hero, pose, facing=facing, w=cw, h=ch, ax=ax, ay=ay)
			sprites.append(finalize_frame(cv, pal, grounded=grounded))
			keys.append((name, len(sprites) - 1))

	spots, half = pack(sprites)
	atlas = np.zeros((half * 2, SHEET_WIDTH, 4), dtype=np.uint8)
	for (rgba, rim, _), (x, y) in zip(sprites, spots):
		h, w = rgba.shape[:2]
		atlas[y:y + h, x:x + w] = rgba
		atlas[half + y:half + y + h, x:x + w][rim] = 255

	OUT_CAST.mkdir(parents=True, exist_ok=True)
	Image.fromarray(atlas).save(OUT_CAST / f"{hero}.png", optimize=True)

	table: dict = {}
	for name, i in keys:
		rgba, _rim, anchor = sprites[i]
		x, y = spots[i]
		table.setdefault(name, []).append([x, y, rgba.shape[1], rgba.shape[0], *anchor])

	if sheet_dir:
		contact(hero, table, atlas, half, pal, sheet_dir)

	used = len(np.unique(atlas[:half][atlas[:half, ..., 3] > 0][:, :3], axis=0))
	print(f"{hero}: {len(keys)} poses, {len(sprites)} distintas, {used} cores, {SHEET_WIDTH}x{half * 2}")
	return table


# ---------------------------------------------------------------------------
# Painterly 3/4 Anime-Style Pixel Portraits (matching Mizu & Storm Dragon!)
# Sculpted at 156x156 (3x) with rich painterly lighting & organic locks, then
# box-reduced to 52x52 (20 colors) and 32x32 (16 colors) just like pixel_ui.py!
# ---------------------------------------------------------------------------

def _paint_poly(buf: np.ndarray, pts: list[tuple[float, float]], col: tuple[float, float, float], alpha: float = 1.0) -> None:
	h, w = buf.shape[:2]
	ys = [p[1] for p in pts]
	ymin = max(0, int(math.floor(min(ys))))
	ymax = min(h - 1, int(math.ceil(max(ys))))
	n = len(pts)
	c = np.array(col, dtype=np.float32)
	for y in range(ymin, ymax + 1):
		fy = y + 0.5
		nodes = []
		j = n - 1
		for i in range(n):
			yi, yj = pts[i][1], pts[j][1]
			if (yi < fy <= yj) or (yj < fy <= yi):
				nodes.append(pts[i][0] + (fy - yi) / (yj - yi) * (pts[j][0] - pts[i][0]))
			j = i
		nodes.sort()
		for k in range(0, len(nodes) - 1, 2):
			x0 = max(0, int(math.ceil(nodes[k] - 0.5)))
			x1 = min(w - 1, int(math.floor(nodes[k + 1] + 0.5)))
			if x0 <= x1:
				if alpha >= 0.999:
					buf[y, x0:x1 + 1] = c
				else:
					buf[y, x0:x1 + 1] = buf[y, x0:x1 + 1] * (1.0 - alpha) + c * alpha


def _paint_ellipse(buf: np.ndarray, cx: float, cy: float, rx: float, ry: float,
		col: tuple[float, float, float], ang: float = 0.0, alpha: float = 1.0, soft: float = 0.0) -> None:
	h, w = buf.shape[:2]
	ca, sa = math.cos(ang), math.sin(ang)
	rm = max(rx, ry) + 2
	y0, y1 = max(0, int(cy - rm)), min(h, int(cy + rm) + 1)
	x0, x1 = max(0, int(cx - rm)), min(w, int(cx + rm) + 1)
	if x0 >= x1 or y0 >= y1:
		return
	yy, xx = np.mgrid[y0:y1, x0:x1]
	dx, dy = xx - cx, yy - cy
	u = (dx * ca + dy * sa) / max(rx, 0.1)
	v = (-dx * sa + dy * ca) / max(ry, 0.1)
	d2 = u * u + v * v
	mask = d2 <= 1.0
	if not mask.any():
		return
	c = np.array(col, dtype=np.float32)
	if soft > 0.0:
		a = np.clip((1.0 - np.sqrt(np.clip(d2, 0, 1))) / soft, 0.0, 1.0) * alpha
		a = np.where(mask, a, 0.0)[..., None]
		buf[y0:y1, x0:x1] = buf[y0:y1, x0:x1] * (1.0 - a) + c * a
	else:
		a = alpha
		sub = buf[y0:y1, x0:x1]
		sub[mask] = sub[mask] * (1.0 - a) + c * a


def _paint_stroke(buf: np.ndarray, x0: float, y0: float, x1: float, y1: float,
		r0: float, r1: float, col: tuple[float, float, float], alpha: float = 1.0) -> None:
	steps = max(2, int(math.hypot(x1 - x0, y1 - y0) * 1.4))
	for i in range(steps + 1):
		t = i / steps
		_paint_ellipse(buf, x0 + (x1 - x0) * t, y0 + (y1 - y0) * t,
				r0 + (r1 - r0) * t, r0 + (r1 - r0) * t, col, 0.0, alpha)


def render_portrait_kazan_hi() -> Image.Image:
	"""Painterly 3/4 close-up anime portrait of Kazan (Forjador das Brasas) at 156x156."""
	S = 156
	yy, xx = np.mgrid[0:S, 0:S].astype(np.float32)
	buf = np.zeros((S, S, 3), dtype=np.float32)

	# Rich volcanic crimson-obsidian atmospheric gradient (firelight from lower-left!)
	d_fire = np.hypot((xx - 26) * 0.85, (yy - 130) * 0.78) / 145.0
	t = np.clip(d_fire, 0.0, 1.0)[..., None]
	bg_hot = np.array([218, 72, 28], dtype=np.float32)
	bg_mid = np.array([105, 22, 24], dtype=np.float32)
	bg_dark = np.array([22, 13, 20], dtype=np.float32)
	buf[:] = np.where(t < 0.45,
			bg_hot * (1 - t / 0.45) + bg_mid * (t / 0.45),
			bg_mid * (1 - (t - 0.45) / 0.55) + bg_dark * ((t - 0.45) / 0.55))

	# Swirling fiery embers & flame ribbons in background (like Storm's lightning swirl!)
	for (x0, y0, x1, y1, r0, r1, col, a) in [
		(105, 140, 148, 40, 26, 8, (190, 42, 26), 0.7),
		(115, 120, 152, 18, 16, 4, (242, 112, 34), 0.8),
		(122, 95, 146, 36, 9, 2, (255, 208, 86), 0.85),
		(8, 135, 36, 18, 22, 6, (165, 34, 24), 0.65),
		(16, 95, 44, 10, 11, 3, (245, 130, 40), 0.75),
	]:
		_paint_stroke(buf, x0, y0, x1, y1, r0, r1, col, a)

	# Obsidian high-collar mantle & blazing phoenix scarf at lower edge
	_paint_poly(buf, [(0, 156), (0, 118), (44, 112), (118, 120), (156, 132), (156, 156)], (28, 22, 32))
	_paint_poly(buf, [(8, 156), (20, 126), (76, 122), (124, 134), (138, 156)], (52, 44, 62))
	_paint_poly(buf, [(0, 146), (26, 118), (94, 128), (110, 152), (16, 156)], (188, 40, 30))
	_paint_stroke(buf, 14, 134, 98, 142, 8, 4, (242, 96, 36), 0.9)
	_paint_stroke(buf, 22, 130, 82, 135, 4, 2, (255, 198, 76), 0.85)

	# Back dark volcanic hair mass (windswept right!)
	_paint_poly(buf, [(12, 92), (18, 30), (66, 8), (116, 20), (136, 66), (122, 118), (22, 116)], (24, 18, 28))
	_paint_poly(buf, [(86, 22), (130, 16), (144, 52), (118, 74)], (44, 34, 50))
	_paint_poly(buf, [(102, 54), (146, 56), (132, 96), (104, 94)], (34, 26, 40))

	# Neck & strong 3/4 anime face (angled right, just like Mizu's composition!)
	_paint_poly(buf, [(46, 112), (86, 112), (82, 136), (48, 132)], (146, 84, 62))
	_paint_poly(buf, [(48, 112), (72, 112), (70, 130), (50, 128)], (218, 144, 98))

	# Sculpted 3/4 face plane: bright warm firelight from left, rich warm shadow on right!
	face_pts = [(36, 56), (98, 52), (110, 78), (104, 104), (82, 128), (58, 127), (38, 102)]
	_paint_poly(buf, face_pts, (236, 162, 110))
	# Warm glowing left cheek highlight
	_paint_poly(buf, [(40, 74), (66, 74), (68, 116), (52, 118), (40, 98)], (250, 190, 132), 0.85)
	# Deep warm shadow plane on right cheek & under chin
	_paint_poly(buf, [(88, 66), (110, 76), (104, 105), (82, 128), (74, 114), (86, 92)], (168, 94, 68), 0.85)
	_paint_poly(buf, [(58, 121), (84, 122), (80, 129), (60, 128)], (134, 72, 52), 0.9)

	# Nose ridge + cast shadow + determined anime mouth!
	_paint_poly(buf, [(84, 76), (91, 95), (82, 97), (80, 82)], (178, 104, 74), 0.85)
	_paint_stroke(buf, 82, 76, 86, 93, 2.2, 1.5, (255, 224, 164), 0.8)
	_paint_stroke(buf, 64, 109, 88, 107, 1.8, 1.3, (124, 58, 44), 0.95)
	_paint_stroke(buf, 70, 113, 82, 112, 1.4, 1.0, (176, 102, 72), 0.65)

	# SCULPTED GOLDEN PHOENIX HALF-MASK / BROW CROWN (iconic Kazan motif!)
	# Cast shadow of mask on upper cheeks
	_paint_poly(buf, [(36, 62), (110, 58), (110, 76), (86, 82), (62, 76), (36, 76)], (84, 34, 28), 0.72)
	# Sweeping gilded beak-helm crown & wing brow fins
	_paint_poly(buf, [(22, 52), (44, 22), (82, 16), (114, 34), (116, 62), (92, 64), (78, 52), (50, 64)], (146, 82, 36))
	_paint_poly(buf, [(26, 48), (48, 24), (82, 20), (110, 36), (112, 58), (90, 58), (78, 48), (52, 58)], (248, 158, 44))
	# Bright solar gold bevel on lit left-top crest
	_paint_poly(buf, [(34, 46), (52, 26), (80, 22), (96, 32), (76, 42), (48, 50)], (255, 224, 104), 0.9)
	# Sweeping beak nose-guard down center bridge
	_paint_poly(buf, [(74, 34), (89, 34), (92, 66), (83, 84), (73, 66)], (250, 166, 46))
	_paint_poly(buf, [(76, 36), (84, 36), (85, 64), (82, 78), (76, 62)], (255, 232, 122))
	_paint_stroke(buf, 79, 36, 81, 68, 1.8, 1.0, (255, 248, 214), 0.9)
	# Phoenix flame wing horns flaring off the helm!
	_paint_poly(buf, [(32, 46), (8, 16), (48, 28), (42, 46)], (242, 92, 34))
	_paint_poly(buf, [(32, 42), (16, 22), (44, 32)], (255, 214, 88))
	_paint_poly(buf, [(104, 36), (138, 12), (116, 48)], (242, 92, 34))
	_paint_poly(buf, [(106, 36), (128, 20), (114, 44)], (255, 214, 88))

	# FIERCE SLANTED BLAZING ANIME EYES!
	# Left eye (closer, larger)
	_paint_poly(buf, [(46, 67), (73, 72), (70, 82), (49, 80)], (28, 14, 18))
	_paint_poly(buf, [(50, 71), (70, 74), (67, 80), (52, 78)], (246, 114, 34))
	_paint_ellipse(buf, 62, 75.5, 5.2, 4.0, (255, 228, 96))
	_paint_ellipse(buf, 63, 75.0, 2.5, 2.2, (255, 250, 224))
	_paint_stroke(buf, 44, 65, 74, 71, 2.8, 2.2, (20, 10, 14))
	# Right eye (3/4 foreshortened)
	_paint_poly(buf, [(92, 71), (110, 66), (108, 78), (93, 80)], (28, 14, 18))
	_paint_poly(buf, [(94, 73), (107, 69), (106, 76), (95, 78)], (246, 114, 34))
	_paint_ellipse(buf, 101, 74.0, 4.0, 3.6, (255, 228, 96))
	_paint_ellipse(buf, 101.5, 73.5, 2.0, 1.8, (255, 250, 224))
	_paint_stroke(buf, 91, 70, 111, 64, 2.6, 2.0, (20, 10, 14))

	# Windswept dark hair strands falling past cheek & temple + ember rim highlights!
	for (pts, col) in [
		([(16, 48), (44, 52), (40, 104), (24, 118), (10, 88)], (24, 18, 28)),
		([(22, 54), (38, 58), (34, 98), (24, 102)], (52, 42, 58)),
		([(106, 54), (124, 52), (126, 96), (108, 108), (110, 78)], (24, 18, 28)),
		([(24, 58), (30, 62), (27, 94), (22, 92)], (242, 104, 38)),  # firelight rim on hair!
	]:
		_paint_poly(buf, pts, col)

	# Glowing floating embers in foreground!
	for ex, ey, er, ec in [
		(18, 30, 3.0, (255, 232, 112)), (134, 42, 3.2, (255, 248, 214)),
		(140, 82, 2.6, (248, 134, 40)), (16, 110, 2.8, (255, 220, 96)),
		(126, 118, 3.0, (255, 168, 48)), (42, 14, 2.4, (255, 248, 214)),
	]:
		_paint_ellipse(buf, ex, ey, er * 2.2, er * 2.2, (242, 92, 32), 0, 0.45, soft=0.9)
		_paint_ellipse(buf, ex, ey, er, er, ec)

	return Image.fromarray(np.clip(buf, 0, 255).astype(np.uint8), mode="RGB")


def render_portrait_nyx_hi() -> Image.Image:
	"""Painterly 3/4 close-up anime portrait of Nyx (Sentinela Lunar) at 156x156."""
	S = 156
	yy, xx = np.mgrid[0:S, 0:S].astype(np.float32)
	buf = np.zeros((S, S, 3), dtype=np.float32)

	# Deep astral twilight gradient with luminous moon-aura from upper-right!
	d_moon = np.hypot((xx - 122) * 0.85, (yy - 34) * 0.85) / 140.0
	t = np.clip(d_moon, 0.0, 1.0)[..., None]
	c_hi = np.array([152, 114, 224], dtype=np.float32)
	c_mid = np.array([56, 36, 106], dtype=np.float32)
	c_lo = np.array([16, 11, 34], dtype=np.float32)
	buf[:] = np.where(t < 0.42,
			c_hi * (1 - t / 0.42) + c_mid * (t / 0.42),
			c_mid * (1 - (t - 0.42) / 0.58) + c_lo * ((t - 0.42) / 0.58))

	# Ethereal crescent nebula arc & turquoise astral wisp in background!
	_paint_ellipse(buf, 126, 38, 36, 36, (204, 166, 255), 0, 0.35, soft=0.7)
	_paint_stroke(buf, 12, 128, 52, 22, 18, 6, (52, 198, 212), 0.32)
	_paint_stroke(buf, 108, 138, 148, 56, 16, 5, (148, 106, 218), 0.42)

	# Draped mystical hood framing her 3/4 face (angled slightly left, like Storm!)
	_paint_poly(buf, [(12, 156), (14, 72), (34, 26), (78, 8), (122, 24), (142, 74), (146, 156)], (24, 15, 48))
	# Lit lavender-violet hood folds sweeping down both sides
	_paint_poly(buf, [(16, 146), (20, 74), (40, 30), (76, 14), (72, 34), (38, 76), (34, 146)], (78, 52, 136))
	_paint_poly(buf, [(96, 20), (124, 34), (138, 78), (140, 146), (118, 146), (116, 78), (94, 36)], (52, 34, 98))
	_paint_stroke(buf, 36, 36, 76, 16, 5, 3, (176, 138, 236), 0.85)
	_paint_stroke(buf, 78, 16, 118, 38, 4, 2.5, (218, 192, 255), 0.75)

	# Starry midnight inner hood cavity
	_paint_ellipse(buf, 74, 82, 46, 54, (18, 16, 44))
	for rx, ry in [(38, 62), (108, 58), (40, 108), (112, 104), (54, 44), (96, 44)]:
		_paint_ellipse(buf, rx, ry, 2.0, 2.0, (244, 220, 140))

	# High turquoise-lavender astral collar & silver crescent clasp
	_paint_poly(buf, [(24, 156), (34, 126), (118, 126), (132, 156)], (26, 20, 52))
	_paint_poly(buf, [(36, 156), (48, 130), (106, 130), (118, 156)], (28, 106, 122))
	_paint_stroke(buf, 46, 136, 108, 136, 5, 4, (82, 222, 222), 0.9)
	_paint_stroke(buf, 54, 144, 100, 144, 3, 3, (204, 162, 255), 0.8)

	# Neck & slender porcelain 3/4 face (gazing slightly left like Storm!)
	_paint_poly(buf, [(60, 116), (92, 116), (90, 138), (62, 136)], (136, 116, 148))
	face_pts = [(44, 62), (102, 60), (108, 86), (96, 116), (72, 128), (52, 114), (42, 86)]
	_paint_poly(buf, face_pts, (226, 210, 236))
	# Cool moonlight highlight on right cheek & bridge of nose
	_paint_poly(buf, [(74, 68), (102, 70), (104, 96), (86, 116), (74, 112)], (244, 238, 252), 0.78)
	# Soft violet hood shadow over brow & left cheek
	_paint_poly(buf, [(42, 60), (104, 60), (104, 74), (42, 74)], (134, 112, 156), 0.65)
	_paint_poly(buf, [(42, 72), (58, 76), (62, 116), (72, 128), (52, 114), (42, 88)], (152, 130, 168), 0.75)

	# Delicate nose & serene poised lips
	_paint_poly(buf, [(64, 78), (60, 96), (68, 97), (68, 82)], (156, 134, 170), 0.7)
	_paint_stroke(buf, 67, 78, 65, 94, 1.8, 1.2, (255, 255, 255), 0.75)
	_paint_stroke(buf, 60, 109, 78, 110, 1.8, 1.3, (112, 78, 148), 0.9)
	_paint_stroke(buf, 64, 111, 74, 111, 1.2, 1.0, (214, 174, 246), 0.75)

	# LUMINOUS ANIME LUNAR EYES (electric turquoise-cyan iris + pure starlight glint!)
	# Left eye (3/4 foreshortened)
	_paint_poly(buf, [(46, 76), (64, 80), (62, 89), (47, 86)], (20, 12, 36))
	_paint_poly(buf, [(49, 79), (62, 82), (60, 88), (50, 86)], (66, 212, 224))
	_paint_ellipse(buf, 55, 83.5, 3.6, 3.6, (186, 248, 255))
	_paint_ellipse(buf, 54, 82.5, 1.8, 1.8, (255, 255, 255))
	_paint_stroke(buf, 44, 74, 65, 79, 2.6, 2.0, (16, 9, 28))
	# Right eye (closer, larger, piercing gaze!)
	_paint_poly(buf, [(76, 80), (100, 75), (98, 87), (78, 89)], (20, 12, 36))
	_paint_poly(buf, [(79, 82), (96, 78), (95, 86), (80, 87)], (66, 212, 224))
	_paint_ellipse(buf, 87, 83.0, 4.8, 4.2, (186, 248, 255))
	_paint_ellipse(buf, 85.5, 81.8, 2.3, 2.1, (255, 255, 255))
	_paint_stroke(buf, 75, 79, 102, 73, 2.8, 2.2, (16, 9, 28))

	# Sweeping asymmetric silver-ivory anime hair bangs framing cheeks inside the hood!
	for (pts, col) in [
		([(34, 54), (58, 48), (48, 122), (32, 136), (26, 90)], (122, 132, 170)),
		([(39, 58), (52, 56), (43, 114), (34, 118)], (196, 206, 232)),
		([(96, 52), (118, 56), (124, 128), (104, 134), (102, 86)], (130, 140, 178)),
		([(102, 58), (114, 64), (115, 118), (105, 116)], (240, 238, 250)),
		# Slanted wispy bangs sweeping diagonally across brow (organic anime silhouette!)
		([(44, 50), (74, 44), (106, 54), (100, 74), (86, 62), (72, 74), (62, 60), (48, 72)], (178, 188, 220)),
		([(52, 50), (76, 46), (98, 56), (86, 60), (73, 70), (64, 58)], (242, 240, 252)),
		([(70, 56), (76, 56), (69, 80), (66, 76)], (216, 224, 244)),  # delicate strand between eyes
	]:
		_paint_poly(buf, pts, col)

	# ICONIC FLOATING CRESCENT MOON HALO CROWN gleaming above her brow!
	_paint_ellipse(buf, 76, 30, 22, 19, (204, 166, 255), 0, 0.35, soft=0.8)
	_paint_ellipse(buf, 76, 30, 17, 15, (186, 196, 226))
	_paint_ellipse(buf, 76, 30, 15, 13, (244, 242, 254))
	# Carve inner crescent sky
	_paint_ellipse(buf, 76, 24, 12, 11, (48, 30, 92))
	_paint_ellipse(buf, 76, 22, 9.5, 8.5, (24, 15, 48))
	# Radiant 4-point star inside crescent horns
	_paint_stroke(buf, 68, 26, 84, 26, 1.6, 1.6, (82, 222, 222))
	_paint_stroke(buf, 76, 18, 76, 34, 1.6, 1.6, (255, 255, 255))
	_paint_ellipse(buf, 76, 26, 3.0, 3.0, (255, 255, 255))
	# Sparkling stars in corners!
	for sx, sy, sr, sc in [
		(18, 22, 2.5, (255, 255, 255)), (134, 24, 3.0, (255, 255, 255)),
		(140, 62, 2.2, (82, 222, 222)), (14, 96, 2.0, (204, 162, 255)),
		(136, 114, 2.2, (244, 220, 140)),
	]:
		_paint_stroke(buf, sx - sr * 2.2, sy, sx + sr * 2.2, sy, 1.0, 1.0, (162, 128, 232), 0.7)
		_paint_stroke(buf, sx, sy - sr * 2.2, sx, sy + sr * 2.2, 1.0, 1.0, (162, 128, 232), 0.7)
		_paint_ellipse(buf, sx, sy, sr, sr, sc)

	return Image.fromarray(np.clip(buf, 0, 255).astype(np.uint8), mode="RGB")


def bake_portraits(sheet_dir: Path | None = None) -> None:
	OUT_UI.mkdir(parents=True, exist_ok=True)
	OUT_PORTRAITS.mkdir(parents=True, exist_ok=True)
	for hero, fn in [("kazan", render_portrait_kazan_hi), ("nyx", render_portrait_nyx_hi)]:
		hi = fn()
		card = hi.resize((52, 52), Image.Resampling.BOX).quantize(
				colors=20, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).convert("RGB")
		row = hi.resize((32, 32), Image.Resampling.BOX).quantize(
				colors=16, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).convert("RGB")
		for folder in (OUT_UI, OUT_PORTRAITS):
			card.save(folder / f"{hero}_card.png", optimize=True)
			row.save(folder / f"{hero}_row.png", optimize=True)
		print(f"portrait {hero}: 52x52 card, 32x32 row")

	if sheet_dir:
		sheet_dir.mkdir(parents=True, exist_ok=True)
		all_heroes = ["mizu", "storm", "kazan", "nyx"]
		comp = Image.new("RGB", (52 * 4 + 20, 52 + 32 + 16), (20, 30, 34))
		for idx, h in enumerate(all_heroes):
			c_img = Image.open(OUT_UI / f"{h}_card.png").convert("RGB")
			r_img = Image.open(OUT_UI / f"{h}_row.png").convert("RGB")
			comp.paste(c_img, (4 + idx * 56, 4))
			comp.paste(r_img, (14 + idx * 56, 62))
		comp.resize((comp.width * 6, comp.height * 6), Image.NEAREST).save(sheet_dir / "portraits-6x.png")


def main() -> None:
	parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
	parser.add_argument("--sheet", type=Path, help="folder for 6x contact sheets")
	parser.add_argument("--hero", choices=NEW_HEROES, action="append")
	parser.add_argument("--portraits-only", action="store_true")
	args = parser.parse_args()
	if not args.portraits_only:
		for hero in args.hero or NEW_HEROES:
			bake_hero(hero, args.sheet)
	bake_portraits(args.sheet)


if __name__ == "__main__":
	main()
