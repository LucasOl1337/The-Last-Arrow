#!/usr/bin/env python3
"""Deterministic HD 2x (+20%) pixel-art generator for Mizu's core animations.

Generates crisp, high-detail pixel-art frames (~108-112 px standing height on the
1920x1080 HD world canvas, zero anti-aliasing, 1 px dark outline + rim mask) for:
  - idle / idle_left (4 frames: subtle breathing, ponytail & katana micro-motion)
  - walk / walk_left (8 frames: athletic stride with alternating sandals, pleated
    hakama folds, swinging arm + glowing cyan katana, consistent amber glasses)
  - aim* / shoot* in all 8 directions (5 elevations x 2 sides: _up, _high, "",
    _low, _down; progressive bow draw, distinct directional body/head posture,
    flexing recurve bow, taut bowstring, feathered arrow, release recoil)

Preserves Mizu's authentic visual identity: dark blue kimono (full sleeve facing
east, asymmetric off-shoulder white sarashi wrap facing west), dark charcoal
pleated hakama, waraji sandals, high black ponytail, amber glasses in every
frame, wooden quiver with white-fletched arrows, single clean wooden scabbard,
glowing cyan katana, and curved wooden recurve bow.
"""
from __future__ import annotations

import math
from typing import Callable

import numpy as np
from PIL import Image, ImageDraw

# Unified 25-color Mizu HD palette (index 0 = transparent, 1 = ink outline).
PALETTE_HEX = [
	None,      # 0: transparent
	"0d0a12",  # 1: ink outline / deep crease
	"151322",  # 2: hair / hakama deep shadow
	"23253b",  # 3: hair / hakama mid
	"383d5e",  # 4: hair / hakama highlight
	"182e52",  # 5: kimono deep shadow
	"274c80",  # 6: kimono shadow
	"3b6fb0",  # 7: kimono mid
	"6299d6",  # 8: kimono highlight
	"9c5a44",  # 9: skin shadow
	"cf8b66",  # 10: skin mid
	"f0bb91",  # 11: skin highlight
	"b85c14",  # 12: amber glasses shadow / rim
	"f29a2e",  # 13: amber glasses lens
	"ffe07a",  # 14: amber glasses glint
	"99a9ba",  # 15: cloth / sarashi / metal shadow
	"d2dfe8",  # 16: cloth / sarashi / string mid
	"f2f7fa",  # 17: cloth / fletching / highlight
	"4d2518",  # 18: wood shadow (bow/quiver/scabbard/sandal)
	"7d4429",  # 19: wood mid
	"b87144",  # 20: wood highlight
	"186ce0",  # 21: katana glow outer
	"45beff",  # 22: katana glow mid
	"c4f7ff",  # 23: katana core highlight
	"1c2230",  # 24: obi / wristwrap dark slate
]

INK = 1
HAIR_D, HAIR_M, HAIR_H = 2, 3, 4
HAK_D, HAK_M, HAK_H = 2, 3, 4
KIM_DD, KIM_D, KIM_M, KIM_H = 5, 6, 7, 8
SKIN_D, SKIN_M, SKIN_H = 9, 10, 11
GLS_D, GLS_M, GLS_H = 12, 13, 14
CLT_D, CLT_M, CLT_H = 15, 16, 17
WD_D, WD_M, WD_H = 18, 19, 20
GLW_D, GLW_M, GLW_H = 21, 22, 23
OBI = 24


def _hex_rgb(code: str) -> tuple[int, int, int]:
	return (int(code[0:2], 16), int(code[2:4], 16), int(code[4:6], 16))


PALETTE_RGB = np.array(
	[(0, 0, 0)] + [_hex_rgb(c) for c in PALETTE_HEX[1:]],
	dtype=np.uint8,
)

# Elevations matching game/render/cast.gd ELEVATION = ["_up", "_high", "", "_low", "_down"]
ELEVATIONS = [
	("_up", -math.pi * 0.5),
	("_high", -math.pi * 0.25),
	("", 0.0),
	("_low", math.pi * 0.25),
	("_down", math.pi * 0.5),
]


def _rot(x: float, y: float, ang: float) -> tuple[float, float]:
	c, s = math.cos(ang), math.sin(ang)
	return (x * c - y * s, x * s + y * c)


def _add(a: tuple[float, float], b: tuple[float, float]) -> tuple[float, float]:
	return (a[0] + b[0], a[1] + b[1])


def _lerp(a: tuple[float, float], b: tuple[float, float], t: float) -> tuple[float, float]:
	return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)


def _solve_ik(a: tuple[float, float], b: tuple[float, float], l1: float, l2: float,
		bend: int = 1) -> tuple[float, float]:
	"""2-bone IK joint position between `a` and `b`."""
	dx, dy = b[0] - a[0], b[1] - a[1]
	d = math.hypot(dx, dy)
	if d < 1e-4:
		return (a[0], a[1] + l1 * bend)
	d_clamped = min(max(d, abs(l1 - l2) + 0.5), l1 + l2 - 0.2)
	cos_a = (l1 * l1 + d_clamped * d_clamped - l2 * l2) / (2.0 * l1 * d_clamped)
	cos_a = max(-1.0, min(1.0, cos_a))
	ang = math.atan2(dy, dx) + bend * math.acos(cos_a)
	return (a[0] + math.cos(ang) * l1, a[1] + math.sin(ang) * l1)


class Canvas:
	"""Indexed-color pixel canvas with crisp integer raster primitives (zero AA)."""

	def __init__(self, w: int = 240, h: int = 240, ox: int = 120, oy: int = 190):
		self.w = w
		self.h = h
		self.ox = ox
		self.oy = oy
		self.img = Image.new("L", (w, h), 0)
		self.draw = ImageDraw.Draw(self.img)

	def pt(self, p: tuple[float, float]) -> tuple[int, int]:
		return (int(round(self.ox + p[0])), int(round(self.oy + p[1])))

	def poly(self, pts: list[tuple[float, float]], fill: int, outline: int | None = None) -> None:
		ip = [self.pt(p) for p in pts]
		if outline is not None:
			self.draw.polygon(ip, fill=fill, outline=outline)
		else:
			self.draw.polygon(ip, fill=fill)

	def ellipse(self, c: tuple[float, float], rx: float, ry: float, fill: int,
			outline: int | None = None) -> None:
		cx, cy = self.ox + c[0], self.oy + c[1]
		box = [int(round(cx - rx)), int(round(cy - ry)), int(round(cx + rx)), int(round(cy + ry))]
		if outline is not None:
			self.draw.ellipse(box, fill=fill, outline=outline)
		else:
			self.draw.ellipse(box, fill=fill)

	def line(self, a: tuple[float, float], b: tuple[float, float], color: int, width: int = 1) -> None:
		self.draw.line([self.pt(a), self.pt(b)], fill=color, width=width)

	def capsule(self, a: tuple[float, float], b: tuple[float, float], r1: float, r2: float,
			fill: int, outline: int | None = None) -> None:
		dx, dy = b[0] - a[0], b[1] - a[1]
		d = math.hypot(dx, dy)
		if d < 0.5:
			self.ellipse(a, max(r1, r2), max(r1, r2), fill, outline)
			return
		nx, ny = -dy / d, dx / d
		pts = [
			(a[0] + nx * r1, a[1] + ny * r1),
			(b[0] + nx * r2, b[1] + ny * r2),
			(b[0] - nx * r2, b[1] - ny * r2),
			(a[0] - nx * r1, a[1] - ny * r1),
		]
		if outline is not None:
			o_pts = [
				(a[0] + nx * (r1 + 1.1), a[1] + ny * (r1 + 1.1)),
				(b[0] + nx * (r2 + 1.1), b[1] + ny * (r2 + 1.1)),
				(b[0] - nx * (r2 + 1.1), b[1] - ny * (r2 + 1.1)),
				(a[0] - nx * (r1 + 1.1), a[1] - ny * (r1 + 1.1)),
			]
			self.ellipse(a, r1 + 1.0, r1 + 1.0, outline)
			self.ellipse(b, r2 + 1.0, r2 + 1.0, outline)
			self.poly(o_pts, outline)
		self.ellipse(a, r1, r1, fill)
		self.ellipse(b, r2, r2, fill)
		self.poly(pts, fill)

	def thick_curve(self, pts: list[tuple[float, float]], radius: float, color: int) -> None:
		for i in range(len(pts) - 1):
			self.capsule(pts[i], pts[i + 1], radius, radius, color)

	def rect(self, x0: float, y0: float, x1: float, y1: float, fill: int,
			outline: int | None = None) -> None:
		p0, p1 = self.pt((x0, y0)), self.pt((x1, y1))
		box = [min(p0[0], p1[0]), min(p0[1], p1[1]), max(p0[0], p1[0]), max(p0[1], p1[1])]
		if outline is not None:
			self.draw.rectangle(box, fill=fill, outline=outline)
		else:
			self.draw.rectangle(box, fill=fill)

	def pixel(self, x: float, y: float, color: int) -> None:
		ix, iy = self.pt((x, y))
		if 0 <= ix < self.w and 0 <= iy < self.h:
			self.img.putpixel((ix, iy), color)

	def array(self) -> np.ndarray:
		return np.asarray(self.img, dtype=np.uint8)


def _neighbors4(mask: np.ndarray) -> np.ndarray:
	p = np.pad(mask, 1).astype(np.uint8)
	return p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]


def _finalize(grid: np.ndarray, ox: int, oy: int, flip_x: bool = False) -> tuple[np.ndarray, np.ndarray, list[int]]:
	"""Apply 1 px outer ink outline, 1 px rim mask, clamp soles to anchor_y = h - 1, and trim."""
	if flip_x:
		grid = np.ascontiguousarray(grid[:, ::-1])
		ox = grid.shape[1] - 1 - ox

	body = grid > 0
	# Remove isolated 1-pixel specks
	p8 = np.pad(body, 1).astype(np.uint8)
	h, w = body.shape
	n8 = sum(p8[dy:dy + h, dx:dx + w] for dy in range(3) for dx in range(3)) - p8[1:-1, 1:-1]
	body &= n8 > 0
	grid = np.where(body, grid, 0)

	# Keep soles aligned cleanly to ground line (oy) without stray outline pixels dipping below.
	ys, xs = np.nonzero(body)
	if len(ys) == 0:
		raise ValueError("Empty Mizu frame")

	# Add 1 px crisp outer ink outline around the whole silhouette
	line = (_neighbors4(body) > 0) & (~body)
	filled = body | line
	# Add 1 px rim mask around outline
	rim = filled | (_neighbors4(filled) > 0)

	rgba = np.zeros((h, w, 4), dtype=np.uint8)
	rgba[body, :3] = PALETTE_RGB[grid[body]]
	rgba[body, 3] = 255
	rgba[line, :3] = PALETTE_RGB[INK]
	rgba[line, 3] = 255

	# Trim tightly to rim bounding box
	rys, rxs = np.nonzero(rim)
	y0, y1 = int(rys.min()), int(rys.max()) + 1
	x0, x1 = int(rxs.min()), int(rxs.max()) + 1
	rgba_crop = rgba[y0:y1, x0:x1]
	rim_crop = rim[y0:y1, x0:x1]

	# Place anchor_y at h - 1 (exact bottom of rim/outline so soles rest cleanly on floor)
	# matching game/tests/cast.gd invariant: frame[5] == frame[3] - 1
	ay = rgba_crop.shape[0] - 1
	ax = int(ox - x0)
	return rgba_crop, rim_crop, [ax, ay]


# ---------------------------------------------------------------------------
# Articulated anatomical drawing parts (canonical facing RIGHT, floor at y=0)
# ---------------------------------------------------------------------------

def _draw_quiver(c: Canvas, torso_top: tuple[float, float], tilt: float = 0.0,
		bob: float = 0.0) -> None:
	"""Sleek wooden quiver with 4 crisp white-fletched arrows strapped on upper back."""
	base = (torso_top[0] - 4.0, torso_top[1] + 9.0 + bob)
	top = _add(base, _rot(-11.5, -19.0, tilt))
	# Arrow shafts & white fletchings emerging from mouth of quiver
	for i, off in enumerate([-3.0, -1.0, 1.0, 3.0]):
		d = _rot(-0.50, -0.86, tilt)
		perp = (-d[1], d[0])
		p0 = (top[0] + perp[0] * off, top[1] + perp[1] * off)
		length = 8.5 + (i % 2) * 2.0
		p1 = (p0[0] + d[0] * length, p0[1] + d[1] * length)
		c.capsule(p0, p1, 1.1, 1.0, WD_D, INK)
		# Crisp white fletching feathers
		f0 = _lerp(p0, p1, 0.35)
		f1 = _lerp(p0, p1, 0.95)
		c.poly([
			(f0[0] + perp[0] * 1.7, f0[1] + perp[1] * 1.7),
			(f1[0] + perp[0] * 2.0, f1[1] + perp[1] * 2.0),
			(f1[0] - perp[0] * 1.8, f1[1] - perp[1] * 1.8),
			(f0[0] - perp[0] * 1.5, f0[1] - perp[1] * 1.5),
		], CLT_H if i % 2 == 0 else CLT_M, INK)
		c.line(f0, f1, WD_M, 1)
	# Quiver body (sleek wood with highlight + dark rim)
	c.capsule(base, top, 3.4, 4.1, WD_D, INK)
	c.capsule(_lerp(base, top, 0.08), _lerp(base, top, 0.92), 2.3, 3.0, WD_M)
	# Highlight ridge along top edge
	d = (top[0] - base[0], top[1] - base[1])
	L = max(math.hypot(*d), 1.0)
	nx, ny = -d[1] / L, d[0] / L
	c.line((base[0] - nx * 1.5, base[1] - ny * 1.5), (top[0] - nx * 1.8, top[1] - ny * 1.8), WD_H, 1)
	# Collar band at quiver mouth
	c.line((top[0] - nx * 4.0, top[1] - ny * 4.0), (top[0] + nx * 4.0, top[1] + ny * 4.0), OBI, 2)


def _draw_scabbard(c: Canvas, waist: tuple[float, float], angle: float = 0.42) -> None:
	"""Single clean wooden katana scabbard angled backward from waist."""
	p0 = (waist[0] - 2.0, waist[1] + 2.0)
	p1 = _add(p0, _rot(-24.0, 9.5, angle - 0.35))
	c.capsule(p0, p1, 2.3, 1.7, WD_D, INK)
	c.line(_lerp(p0, p1, 0.08), _lerp(p0, p1, 0.90), WD_M, 2)
	c.line((p0[0], p0[1] - 1.0), (p1[0], p1[1] - 1.0), WD_H, 1)
	# End cap metal accent
	c.ellipse(p1, 1.8, 1.8, OBI, INK)


def _draw_ponytail(c: Canvas, head: tuple[float, float], sway: float = 0.0,
		lift: float = 0.0) -> None:
	"""High samurai ponytail with lively bounce and indigo highlight."""
	tie = (head[0] - 8.5, head[1] - 6.5)
	p1 = (tie[0] - 6.5 + sway * 0.4, tie[1] - 3.5 - lift * 0.5)
	p2 = (tie[0] - 11.5 + sway * 0.9, tie[1] + 3.5 - lift)
	p3 = (tie[0] - 9.5 + sway * 1.4, tie[1] + 13.5 - lift * 1.2)
	p4 = (tie[0] - 13.5 + sway * 1.8, tie[1] + 19.5 - lift * 1.1)
	# Outer ink + dark fill
	c.capsule(tie, p1, 4.2, 5.2, HAIR_D, INK)
	c.capsule(p1, p2, 5.2, 4.6, HAIR_D, INK)
	c.capsule(p2, p3, 4.4, 3.0, HAIR_D, INK)
	c.capsule(p3, p4, 2.8, 1.3, HAIR_D, INK)
	# Midtone body
	c.capsule(tie, p1, 2.8, 3.8, HAIR_M)
	c.capsule(p1, p2, 3.8, 3.1, HAIR_M)
	c.capsule(p2, p3, 2.9, 1.8, HAIR_M)
	# Top crown specular streak
	c.line((tie[0] - 1.5, tie[1] - 2.0), (p1[0], p1[1] - 2.2), HAIR_H, 2)
	c.line((p1[0], p1[1] - 2.2), (p2[0] - 1.5, p2[1] - 1.0), HAIR_H, 2)
	# Hair tie band
	c.ellipse(tie, 2.4, 2.8, WD_M, INK)


def _draw_sandal_foot(c: Canvas, ankle: tuple[float, float], toe_angle: float = 0.0,
		back: bool = False) -> None:
	"""Skin foot in traditional waraji sandal, clearly visible during walking strides."""
	# Sole rests cleanly at ankle.y + 5.5 when flat
	heel = _add(ankle, _rot(-4.0, 4.5, toe_angle))
	ball = _add(ankle, _rot(5.0, 4.5, toe_angle))
	toe = _add(ankle, _rot(9.0, 3.8, toe_angle))
	top_foot = _add(ankle, _rot(2.5, 0.8, toe_angle))
	# Skin foot
	c.poly([ankle, top_foot, toe, ball, heel], SKIN_D if back else SKIN_M, INK)
	if not back:
		c.line((ankle[0] + 1.0, ankle[1] + 1.0), (toe[0] - 1.0, toe[1] + 0.5), SKIN_H, 2)
	# Sandal strap
	c.line(_add(ankle, _rot(1.5, 1.2, toe_angle)), _add(ankle, _rot(4.5, 4.0, toe_angle)),
		WD_D if back else WD_M, 2)
	# Crisp wooden/straw sandal sole
	sole_a = _add(ankle, _rot(-4.5, 5.2, toe_angle))
	sole_b = _add(ankle, _rot(9.5, 4.8, toe_angle))
	c.capsule(sole_a, sole_b, 1.6, 1.4, WD_D if back else WD_M, INK)
	if not back:
		c.line(sole_a, sole_b, WD_H, 1)


def _draw_hakama_leg(c: Canvas, hip: tuple[float, float], ankle: tuple[float, float],
		toe_angle: float = 0.0, back: bool = False, flare: float = 1.0) -> None:
	"""Wide pleated samurai hakama trouser leg + articulated knee + visible sandal."""
	# Draw sandal first so hakama cuff naturally overhangs the ankle
	_draw_sandal_foot(c, ankle, toe_angle, back=back)
	# Knee bends forward (+x is forward in canonical facing-right space)
	knee = _solve_ik(hip, ankle, 24.5, 24.0, bend=-1)
	hem = _lerp(knee, ankle, 0.84)
	# Direction vectors for flared trouser width
	d1 = (knee[0] - hip[0], knee[1] - hip[1])
	L1 = max(math.hypot(*d1), 1.0)
	n1 = (-d1[1] / L1, d1[0] / L1)
	d2 = (hem[0] - knee[0], hem[1] - knee[1])
	L2 = max(math.hypot(*d2), 1.0)
	n2 = (-d2[1] / L2, d2[0] / L2)

	w_hip = 8.5 * flare
	w_knee = 9.8 * flare
	w_hem = 10.6 * flare

	poly_pts = [
		(hip[0] + n1[0] * w_hip, hip[1] + n1[1] * w_hip),
		(knee[0] + n2[0] * w_knee, knee[1] + n2[1] * w_knee),
		(hem[0] + n2[0] * w_hem, hem[1] + n2[1] * w_hem),
		(hem[0] - n2[0] * w_hem * 0.9, hem[1] - n2[1] * w_hem * 0.9),
		(knee[0] - n2[0] * w_knee * 0.85, knee[1] - n2[1] * w_knee * 0.85),
		(hip[0] - n1[0] * w_hip * 0.85, hip[1] - n1[1] * w_hip * 0.85),
	]
	base_col = HAK_D if back else HAK_M
	c.poly(poly_pts, base_col, INK)

	# Interior shading & crisp vertical hakama pleats
	if back:
		# Deep shadow crease down back leg
		c.line(_lerp(hip, knee, 0.2), _lerp(knee, hem, 0.85), INK, 2)
		# Subtle secondary highlight so leg silhouette still reads clearly
		c.line((hip[0] + n1[0] * 3.5, hip[1] + n1[1] * 3.5),
			(hem[0] + n2[0] * 4.2, hem[1] + n2[1] * 4.2), HAK_M, 2)
	else:
		# Two clear vertical pleat highlight stripes + shadow valley between them!
		c.line((hip[0] + n1[0] * 4.5, hip[1] + n1[1] * 4.5),
			(knee[0] + n2[0] * 5.0, knee[1] + n2[1] * 5.0), HAK_H, 2)
		c.line((knee[0] + n2[0] * 5.0, knee[1] + n2[1] * 5.0),
			(hem[0] + n2[0] * 5.5, hem[1] + n2[1] * 5.5), HAK_H, 2)
		# Central dark pleat crease
		c.line(_lerp(hip, knee, 0.15), hem, HAK_D, 2)
		# Secondary mid-back pleat highlight
		c.line((hip[0] - n1[0] * 2.5, hip[1] - n1[1] * 2.5),
			(hem[0] - n2[0] * 3.0, hem[1] - n2[1] * 3.0), HAK_H, 1)
		# Dark shadow edge along trailing back hem
		c.line((knee[0] - n2[0] * (w_knee * 0.7), knee[1] - n2[1] * (w_knee * 0.7)),
			(hem[0] - n2[0] * (w_hem * 0.75), hem[1] - n2[1] * (w_hem * 0.75)), HAK_D, 2)


def _draw_torso(c: Canvas, waist: tuple[float, float], shoulder: tuple[float, float],
		off_shoulder: bool = False) -> None:
	"""Blue kimono jacket, collar, white sarashi chest wrap, obi sash, and quiver strap."""
	dx, dy = shoulder[0] - waist[0], shoulder[1] - waist[1]
	L = max(math.hypot(dx, dy), 1.0)
	# Forward-pointing normal
	fx, fy = -dy / L, dx / L
	if fx < 0:
		fx, fy = -fx, -fy

	w_top_f, w_top_b = 11.8, 11.5
	w_bot_f, w_bot_b = 10.4, 10.6

	# Subtle hakama upper hip bridge so legs never leave a pinched gap under the obi
	c.poly([
		(waist[0] - fx * 11.2, waist[1] + 2.0),
		(waist[0] + fx * 11.2, waist[1] + 2.0),
		(waist[0] + fx * 12.0, waist[1] + 10.5),
		(waist[0] - fx * 12.0, waist[1] + 10.5),
	], HAK_M, INK)
	c.line((waist[0] + fx * 3.0, waist[1] + 3.0), (waist[0] + fx * 3.5, waist[1] + 9.5), HAK_H, 2)

	body_pts = [
		(shoulder[0] + fx * w_top_f, shoulder[1] + fy * w_top_f),
		(waist[0] + fx * w_bot_f, waist[1] + fy * w_bot_f),
		(waist[0] - fx * w_bot_b, waist[1] - fy * w_bot_b),
		(shoulder[0] - fx * w_top_b, shoulder[1] - fy * w_top_b),
	]
	if off_shoulder:
		# West-facing authentic off-shoulder Mizu: bare upper chest + white sarashi wrap!
		c.poly(body_pts, SKIN_M, INK)
		# Skin shadow on back side
		c.poly([
			shoulder,
			waist,
			(waist[0] - fx * (w_bot_b - 1.5), waist[1] - fy * (w_bot_b - 1.5)),
			(shoulder[0] - fx * (w_top_b - 1.5), shoulder[1] - fy * (w_top_b - 1.5)),
		], SKIN_D)
		# Skin highlight on front collarbone
		c.line((shoulder[0] + fx * 6.0, shoulder[1] + fy * 6.0),
			(shoulder[0] + fx * 6.0, shoulder[1] + 5.0), SKIN_H, 2)
		# White sarashi chest bandage wrap (middle chest)
		s_top = _lerp(shoulder, waist, 0.28)
		s_bot = _lerp(shoulder, waist, 0.66)
		c.poly([
			(s_top[0] + fx * 10.2, s_top[1] + fy * 10.2),
			(s_bot[0] + fx * 9.8, s_bot[1] + fy * 9.8),
			(s_bot[0] - fx * 9.5, s_bot[1] - fy * 9.5),
			(s_top[0] - fx * 9.8, s_top[1] - fy * 9.8),
		], CLT_M, INK)
		# Bright top edge + crisp bandage wrap lines
		c.line((s_top[0] + fx * 9.0, s_top[1] + 1.5), (s_top[0] - fx * 7.0, s_top[1] + 1.5), CLT_H, 2)
		for frac in (0.41, 0.54):
			m = _lerp(shoulder, waist, frac)
			c.line((m[0] + fx * 9.0, m[1]), (m[0] - fx * 8.5, m[1]), CLT_D, 1)
		# Draped blue kimono sash across lower waist & back shoulder
		drape_top = _lerp(shoulder, waist, 0.68)
		c.poly([
			(shoulder[0] + fx * 3.0, shoulder[1] + 1.0),
			(waist[0] + fx * 10.0, waist[1]),
			(waist[0] - fx * 10.5, waist[1]),
			(drape_top[0] - fx * 10.2, drape_top[1]),
			(shoulder[0] - fx * 1.5, shoulder[1] + 2.0),
		], KIM_M, INK)
		c.line((shoulder[0] + fx * 1.5, shoulder[1] + 2.0),
			(waist[0] + fx * 5.0, waist[1] - 2.0), KIM_H, 2)
	else:
		# East-facing full blue kimono jacket
		c.poly(body_pts, KIM_M, INK)
		# Deep blue shadow on back half
		c.poly([
			(shoulder[0] - fx * 1.0, shoulder[1]),
			(waist[0] - fx * 1.0, waist[1]),
			(waist[0] - fx * (w_bot_b - 1.0), waist[1] - fy * (w_bot_b - 1.0)),
			(shoulder[0] - fx * (w_top_b - 1.0), shoulder[1] - fy * (w_top_b - 1.0)),
		], KIM_D)
		# Crisp kimono shoulder & front highlight
		c.line((shoulder[0] + fx * 7.5, shoulder[1] + 1.5),
			(waist[0] + fx * 7.0, waist[1] - 3.0), KIM_H, 2)
		# V-neck opening showing skin & subtle white sarashi undershirt
		v_bot = _lerp(shoulder, waist, 0.42)
		c.poly([
			(shoulder[0] + fx * 6.5, shoulder[1] - 0.5),
			(shoulder[0] + fx * 10.8, shoulder[1] + 0.5),
			(v_bot[0] + fx * 9.6, v_bot[1]),
		], SKIN_M)
		c.poly([
			(shoulder[0] + fx * 7.8, shoulder[1] + 5.5),
			(shoulder[0] + fx * 10.6, shoulder[1] + 5.5),
			(v_bot[0] + fx * 9.5, v_bot[1] + 1.5),
			(v_bot[0] + fx * 7.2, v_bot[1] + 0.5),
		], CLT_H)
		c.line((shoulder[0] + fx * 7.8, shoulder[1] + 8.0),
			(shoulder[0] + fx * 10.3, shoulder[1] + 8.0), CLT_D, 1)
		# Kimono lapel fold line
		c.line((shoulder[0] + fx * 5.2, shoulder[1]), (waist[0] + fx * 5.2, waist[1] - 2.0), KIM_DD, 2)
		# Diagonal brown leather quiver strap across chest
		c.line((shoulder[0] - fx * 6.0, shoulder[1] + 1.0),
			(waist[0] + fx * 8.0, waist[1] - 4.0), WD_D, 3)
		c.line((shoulder[0] - fx * 6.0, shoulder[1] + 0.5),
			(waist[0] + fx * 8.0, waist[1] - 4.5), WD_M, 1)

	# Obi waist sash (clean dark band + blue trim + knot)
	c.poly([
		(waist[0] + fx * 11.2, waist[1] - 3.5),
		(waist[0] + fx * 11.6, waist[1] + 3.5),
		(waist[0] - fx * 11.4, waist[1] + 3.5),
		(waist[0] - fx * 11.0, waist[1] - 3.5),
	], OBI, INK)
	c.line((waist[0] - fx * 9.5, waist[1] - 1.0), (waist[0] + fx * 9.8, waist[1] - 1.0), KIM_M, 2)
	c.line((waist[0] - fx * 9.5, waist[1] + 1.5), (waist[0] + fx * 9.8, waist[1] + 1.5), HAK_D, 1)
	# Draped obi sash tie hanging slightly over front hip
	c.poly([
		(waist[0] + fx * 2.5, waist[1] + 1.5),
		(waist[0] + fx * 6.5, waist[1] + 1.5),
		(waist[0] + fx * 8.0, waist[1] + 9.5),
		(waist[0] + fx * 3.0, waist[1] + 9.0),
	], OBI, INK)


def _draw_head(c: Canvas, neck: tuple[float, float], pitch: float = 0.0,
		ponytail_sway: float = 0.0, ponytail_lift: float = 0.0) -> None:
	"""Side-view head with layered black hair, high ponytail, and iconic amber glasses."""
	head = _add(neck, _rot(1.5, -10.5, pitch * 0.45))
	# Ponytail drawn behind head
	_draw_ponytail(c, head, sway=ponytail_sway, lift=ponytail_lift)

	# Neck
	c.capsule((neck[0], neck[1] + 2.0), (head[0] - 1.0, head[1] + 5.0), 3.6, 3.4, SKIN_D, INK)
	c.line((neck[0] + 1.5, neck[1] + 1.0), (head[0] + 1.0, head[1] + 5.0), SKIN_M, 2)

	# Face profile (sharp jawline + chin + nose bridge)
	face_pts = [
		(head[0] - 4.0, head[1] - 6.0),
		(head[0] + 6.5, head[1] - 5.0),
		(head[0] + 8.8, head[1] + 0.5),  # nose bridge
		(head[0] + 8.0, head[1] + 3.4),  # upper lip
		(head[0] + 6.5, head[1] + 6.8),  # chin
		(head[0] + 0.5, head[1] + 7.5),  # jaw
		(head[0] - 4.5, head[1] + 3.5),
	]
	face_pts = [_add(head, _rot(p[0] - head[0], p[1] - head[1], pitch * 0.4)) for p in face_pts]
	c.poly(face_pts, SKIN_M, INK)
	# Warm cheek/jaw highlight + subtle mouth/chin shadow
	hl_p = _add(head, _rot(4.6, 3.2, pitch * 0.4))
	c.ellipse(hl_p, 2.2, 1.9, SKIN_H)
	c.line(_add(head, _rot(5.2, 4.2, pitch * 0.4)),
		_add(head, _rot(7.4, 4.2, pitch * 0.4)), SKIN_D, 1)
	jaw_s = _add(head, _rot(2.5, 6.4, pitch * 0.4))
	c.line(jaw_s, _add(head, _rot(-2.0, 5.2, pitch * 0.4)), SKIN_D, 2)

	# Back & crown of hair
	crown = _add(head, _rot(-1.5, -3.5, pitch * 0.4))
	c.ellipse(crown, 9.2, 8.2, HAIR_D, INK)
	c.ellipse(_add(crown, (0.5, -1.0)), 7.2, 6.2, HAIR_M)
	# Crisp indigo crown specular arc
	c.line(_add(head, _rot(-5.0, -9.0, pitch * 0.4)),
		_add(head, _rot(3.5, -9.2, pitch * 0.4)), HAIR_H, 2)
	# Forehead bangs + framing sideburn lock
	bangs = [
		_add(head, _rot(-2.0, -10.5, pitch * 0.4)),
		_add(head, _rot(6.2, -9.0, pitch * 0.4)),
		_add(head, _rot(8.8, -4.0, pitch * 0.4)),
		_add(head, _rot(5.5, -3.2, pitch * 0.4)),
		_add(head, _rot(1.5, -5.0, pitch * 0.4)),
		_add(head, _rot(-0.5, 3.5, pitch * 0.4)),   # sideburn lock
		_add(head, _rot(-3.5, 5.0, pitch * 0.4)),
		_add(head, _rot(-6.5, 0.5, pitch * 0.4)),
	]
	c.poly(bangs, HAIR_D, INK)
	c.line(_add(head, _rot(0.0, -7.8, pitch * 0.4)),
		_add(head, _rot(6.2, -6.2, pitch * 0.4)), HAIR_H, 1)
	# Ear peeking beside sideburn
	ear = _add(head, _rot(-1.8, 0.8, pitch * 0.4))
	c.ellipse(ear, 1.8, 2.5, SKIN_M, INK)

	# ICONIC AMBER RECTANGULAR GLASSES (centered at eye level, consistent in 100% of frames!)
	g_c = _add(head, _rot(5.2, -0.3, pitch * 0.4))
	# Temple arm back to ear
	c.line(_add(head, _rot(-1.5, -0.4, pitch * 0.4)),
		_add(head, _rot(2.0, -0.5, pitch * 0.4)), INK, 2)
	# Rectangular frame (front lens + bridge)
	lens_pts = [
		_add(g_c, _rot(-3.3, -2.6, pitch * 0.4)),
		_add(g_c, _rot(3.6, -2.6, pitch * 0.4)),
		_add(g_c, _rot(3.4, 2.6, pitch * 0.4)),
		_add(g_c, _rot(-3.1, 2.6, pitch * 0.4)),
	]
	c.poly(lens_pts, GLS_M, INK)
	# Warm amber bottom shadow + bright top-left specular glint
	c.line(_add(g_c, _rot(-2.0, 1.5, pitch * 0.4)),
		_add(g_c, _rot(2.4, 1.5, pitch * 0.4)), GLS_D, 1)
	c.line(_add(g_c, _rot(-2.0, -1.2, pitch * 0.4)),
		_add(g_c, _rot(1.6, -1.2, pitch * 0.4)), GLS_H, 2)
	# Crisp dark bridge accent
	c.pixel(g_c[0] + 1.5, g_c[1] - 1.2, INK)


def _draw_arm(c: Canvas, shoulder: tuple[float, float], hand: tuple[float, float],
		bare: bool = False, bend: int = 1, back: bool = False,
		sleeve_drape: bool = True, elbow_override: tuple[float, float] | None = None) -> tuple[float, float]:
	"""Articulated arm (full blue kimono sleeve or bare arm with dark forearm wrap)."""
	elbow = elbow_override if elbow_override is not None else _solve_ik(shoulder, hand, 16.5, 16.0, bend=bend)
	if bare:
		# Bare athletic upper arm + dark samurai wrist/forearm guard
		skin_base = SKIN_D if back else SKIN_M
		c.capsule(shoulder, elbow, 4.0, 3.3, skin_base, INK)
		c.capsule(elbow, hand, 3.2, 2.6, skin_base, INK)
		if not back:
			c.line((shoulder[0], shoulder[1] - 1.5), (elbow[0], elbow[1] - 1.2), SKIN_H, 2)
		# Dark forearm wrap from mid-forearm to wrist
		mid_f = _lerp(elbow, hand, 0.32)
		c.capsule(mid_f, _lerp(elbow, hand, 0.88), 3.3, 2.8, OBI, INK)
		c.line(mid_f, _lerp(elbow, hand, 0.85), HAK_H, 1)
	else:
		# Wide samurai kimono sleeve with flowing cuff
		col_base = KIM_D if back else KIM_M
		col_hi = KIM_M if back else KIM_H
		col_sh = KIM_DD if back else KIM_D
		c.capsule(shoulder, elbow, 5.4, 5.8, col_base, INK)
		cuff = _lerp(elbow, hand, 0.78)
		c.capsule(elbow, cuff, 5.6, 5.2, col_base, INK)
		if sleeve_drape:
			# Hanging square kimono sleeve fold under elbow
			c.poly([
				(elbow[0] - 4.0, elbow[1]),
				(cuff[0] - 1.5, cuff[1] + 2.0),
				(cuff[0] - 3.5, cuff[1] + 7.5),
				(elbow[0] - 4.5, elbow[1] + 7.5),
			], col_sh, INK)
		# Top sleeve highlight ridge
		c.line((shoulder[0], shoulder[1] - 2.6), (elbow[0], elbow[1] - 2.8), col_hi, 2)
		c.line((elbow[0], elbow[1] - 2.6), (cuff[0], cuff[1] - 2.2), col_hi, 2)
		# Dark sleeve cuff rim & glove/wristwrap
		c.capsule(cuff, _lerp(elbow, hand, 0.92), 3.2, 2.8, OBI, INK)
	# Hand
	c.ellipse(hand, 3.2, 2.9, SKIN_D if back else SKIN_M, INK)
	if not back:
		c.pixel(hand[0] + 0.5, hand[1] - 1.0, SKIN_H)
	return elbow


def _draw_katana(c: Canvas, hand: tuple[float, float], angle: float = 0.34) -> None:
	"""Glowing cyan-blue katana with crisp dark hilt, tsuba guard, and luminous core."""
	hilt_end = _add(hand, _rot(-9.5, 0.0, angle))
	tsuba = _add(hand, _rot(3.5, 0.0, angle))
	tip = _add(hand, _rot(40.0, -1.8, angle))
	mid = _add(hand, _rot(22.0, -0.4, angle))
	# Hilt
	c.capsule(hilt_end, tsuba, 1.8, 1.9, OBI, INK)
	c.line(hilt_end, hand, WD_M, 1)
	# Blade outer dark outline & cyan aura
	c.capsule(tsuba, mid, 2.6, 2.4, GLW_D, INK)
	c.capsule(mid, tip, 2.4, 1.2, GLW_D, INK)
	# Mid cyan blade body
	c.capsule(tsuba, mid, 1.8, 1.7, GLW_M)
	c.capsule(mid, tip, 1.6, 0.9, GLW_M)
	# Razor-bright white-cyan cutting edge
	c.line(tsuba, mid, GLW_H, 2)
	c.line(mid, tip, GLW_H, 1)
	# Tsuba handguard
	p_a = _add(tsuba, _rot(0.0, -4.2, angle))
	p_b = _add(tsuba, _rot(0.0, 4.2, angle))
	c.capsule(p_a, p_b, 1.4, 1.4, OBI, INK)
	c.line(p_a, p_b, CLT_D, 1)
	# Re-stamp gripping fingers cleanly over hilt
	c.ellipse(hand, 3.0, 2.7, SKIN_M, INK)


def _draw_recurve_bow(c: Canvas, grip: tuple[float, float], aim_angle: float,
		draw: float, loaded: bool, string_kick: float = 0.0) -> tuple[float, float]:
	"""Detailed wooden recurve bow, flexing limbs, taut bowstring, and feathered arrow."""
	# Flex limbs back smoothly as draw increases (0..1)
	flex = 7.0 * draw
	span = 32.0 - 2.5 * draw
	# Local bow coordinates: +x along aim direction, +/-y perpendicular
	def bpt(lx: float, ly: float) -> tuple[float, float]:
		return _add(grip, _rot(lx, ly, aim_angle))

	top_tip = bpt(-11.0 - flex, -span)
	bot_tip = bpt(-11.0 - flex, span)
	nock = bpt(-8.0 - 23.0 * draw + string_kick, 0.0)

	# Bowstring (crisp 1-2 px light string with subtle dark backing on high contrast)
	c.line(top_tip, nock, CLT_D, 2)
	c.line(nock, bot_tip, CLT_D, 2)
	c.line(top_tip, nock, CLT_H, 1)
	c.line(nock, bot_tip, CLT_H, 1)

	# Upper and lower recurve limbs (quadratic bezier sampled cleanly)
	for sign in (-1.0, 1.0):
		ctrl1 = (3.5, sign * 11.0)
		ctrl2 = (1.0 - flex * 0.35, sign * 22.0)
		tip_l = (-11.0 - flex, sign * span)
		recurve_tip = (-8.5 - flex, sign * (span + 3.2))
		curve = []
		for s in range(9):
			t = s / 8.0
			# Cubic bezier from (0,0) -> ctrl1 -> ctrl2 -> tip_l
			u = 1.0 - t
			lx = (3 * u * u * t * ctrl1[0] + 3 * u * t * t * ctrl2[0] + t * t * t * tip_l[0])
			ly = (3 * u * u * t * ctrl1[1] + 3 * u * t * t * ctrl2[1] + t * t * t * tip_l[1])
			curve.append(bpt(lx, ly))
		curve.append(bpt(*recurve_tip))
		# Outer ink outline
		c.thick_curve(curve, 2.7, INK)
		# Dark wood base
		c.thick_curve(curve, 1.8, WD_D)
		# Mid wood inner curve
		c.thick_curve(curve[:-1], 1.3, WD_M)
		# Crisp front highlight rim
		hi_curve = [_add(p, _rot(0.8, 0.0, aim_angle)) for p in curve[1:-1]]
		for i in range(len(hi_curve) - 1):
			c.line(hi_curve[i], hi_curve[i + 1], WD_H, 1)
		# Horn nock tip accent
		c.ellipse(curve[-1], 1.5, 1.5, CLT_M, INK)

	# Leather-wrapped bow grip
	c.capsule(bpt(0.0, -4.0), bpt(0.0, 4.0), 2.4, 2.4, OBI, INK)
	c.line(bpt(0.6, -3.2), bpt(0.6, 3.2), WD_H, 1)

	if loaded:
		arrow_len = 46.0
		tip = _add(nock, _rot(arrow_len, 0.0, aim_angle))
		# Shaft (ink outline + bright wood shaft so it reads at any angle)
		c.capsule(nock, tip, 1.7, 1.4, WD_D, INK)
		c.line(nock, tip, WD_H, 2)
		# White fletching feathers at tail of arrow
		f_a = _add(nock, _rot(1.5, 0.0, aim_angle))
		f_b = _add(nock, _rot(9.5, 0.0, aim_angle))
		for sign in (-1.0, 1.0):
			c.poly([
				f_a,
				_add(nock, _rot(3.5, sign * 3.8, aim_angle)),
				_add(nock, _rot(9.0, sign * 3.4, aim_angle)),
				f_b,
			], CLT_H if sign < 0 else CLT_M, INK)
		# Sharp barbed metallic arrowhead protruding beyond bow grip
		head_tip = _add(tip, _rot(5.0, 0.0, aim_angle))
		head_l = _add(tip, _rot(-3.5, -3.8, aim_angle))
		head_r = _add(tip, _rot(-3.5, 3.8, aim_angle))
		head_m = _add(tip, _rot(-1.5, 0.0, aim_angle))
		c.poly([head_tip, head_l, head_m, head_r], CLT_H, INK)
		c.line(head_m, head_tip, GLW_H, 1)

	return nock


# ---------------------------------------------------------------------------
# Full pose composers (idle, walk, aim, shoot)
# ---------------------------------------------------------------------------

def _render_idle_frame(i: int, total: int, left: bool) -> tuple[np.ndarray, np.ndarray, list[int]]:
	"""4-frame poised martial idle with gentle breathing, ponytail & katana sway."""
	phase = (i / total) * math.tau
	breath = math.sin(phase)          # -1..1
	sway = math.sin(phase - 0.8)      # lagged ponytail sway

	c = Canvas()
	# Grounded wide-ish samurai idle stance (soles sit cleanly on y = 0)
	back_ankle = (-11.0, -5.2)
	front_ankle = (10.5, -5.2)
	hip_y = -48.5 - breath * 1.1
	waist = (0.0, hip_y)
	shoulder = (1.5 + breath * 0.4, hip_y - 26.5 - breath * 0.6)
	neck = (shoulder[0] + 1.0, shoulder[1] - 3.5)

	# Back props
	_draw_quiver(c, shoulder, tilt=0.04 * breath, bob=breath * 0.4)
	_draw_scabbard(c, waist, angle=0.40 + 0.02 * breath)

	# Back arm hanging calmly at side
	back_hand = (shoulder[0] + 9.0 + breath * 0.8, waist[1] + 5.5 + breath * 0.5)
	_draw_arm(c, (shoulder[0] + 5.0, shoulder[1] + 3.0), back_hand,
		bare=False, bend=-1, back=True)

	# Legs (back leg behind, front leg forward)
	_draw_hakama_leg(c, (waist[0] - 4.0, waist[1] + 2.0), back_ankle, back=True)
	_draw_hakama_leg(c, (waist[0] + 3.5, waist[1] + 2.0), front_ankle, back=False)

	# Torso & head
	_draw_torso(c, waist, shoulder, off_shoulder=left)
	_draw_head(c, neck, pitch=0.02 * breath, ponytail_sway=sway * 1.8, ponytail_lift=breath * 0.8)

	# Front arm holding glowing cyan katana
	katana_hand = (waist[0] - 3.0 + breath * 0.6, waist[1] + 5.0 + breath * 0.8)
	_draw_arm(c, (shoulder[0] - 3.0, shoulder[1] + 3.5), katana_hand,
		bare=left, bend=1, back=False)
	_draw_katana(c, katana_hand, angle=0.36 + 0.03 * math.sin(phase - 0.5))

	return _finalize(c.array(), c.ox, c.oy, flip_x=left)


def _render_walk_frame(i: int, total: int, left: bool) -> tuple[np.ndarray, np.ndarray, list[int]]:
	"""8-frame athletic samurai walk/run with unmistakable alternating strides."""
	phase = (i / total) * math.tau
	# Double-frequency vertical bob: lowest at contact/down, highest at passing
	bob = -math.cos(phase * 2.0) * 2.4 - 1.0
	lean = 3.2 + math.sin(phase * 2.0) * 0.8

	# Leg kinematics: 180 deg out of phase!
	# Foot x sweeps smoothly from -17 to +17; foot lifts cleanly during swing phase (sin < 0 -> lifted)
	def foot_pose(p: float) -> tuple[tuple[float, float], float]:
		s = math.sin(p)
		cs = math.cos(p)
		fx = s * 17.5
		# Ground contact during backward push (cs > 0 -> on floor y = -5.2), lifted arc on forward swing
		lift = max(0.0, -cs) ** 0.85 * 10.5
		fy = -5.2 - lift
		# Toe angles naturally: heel strike (+), push-off (-), swing slight point
		toe_ang = 0.22 * max(0.0, s) * (1.0 if lift > 1.5 else 0.0) - 0.28 * max(0.0, -s) * (0.8 if lift > 0.5 else 0.3)
		return (fx, fy), toe_ang

	front_ankle, front_toe = foot_pose(phase)
	back_ankle, back_toe = foot_pose(phase + math.pi)

	hip_y = -48.0 + bob
	waist = (0.0, hip_y)
	shoulder = (lean, hip_y - 26.5)
	neck = (shoulder[0] + 1.5, shoulder[1] - 3.5)

	c = Canvas()
	# Quiver & scabbard bob with stride
	_draw_quiver(c, shoulder, tilt=0.10 + 0.05 * math.cos(phase * 2.0), bob=bob * 0.3)
	_draw_scabbard(c, waist, angle=0.44 + 0.08 * math.sin(phase))

	# Back arm swings opposite to back leg (= in phase with front leg)
	back_swing = math.sin(phase)
	back_hand = (shoulder[0] + 6.5 + back_swing * 12.0, waist[1] + 4.0 - abs(back_swing) * 3.5)
	_draw_arm(c, (shoulder[0] + 4.5, shoulder[1] + 3.0), back_hand,
		bare=False, bend=-1, back=True)

	# Legs with crisp separation (back leg darker, front leg with bright vertical pleats)
	_draw_hakama_leg(c, (waist[0] - 2.5, waist[1] + 2.0), back_ankle, toe_angle=back_toe, back=True, flare=0.96)
	_draw_hakama_leg(c, (waist[0] + 2.5, waist[1] + 2.0), front_ankle, toe_angle=front_toe, back=False, flare=1.0)

	# Torso & head
	_draw_torso(c, waist, shoulder, off_shoulder=left)
	pt_sway = -3.0 + math.sin(phase * 2.0 - 0.9) * 3.2
	pt_lift = 2.0 + math.cos(phase * 2.0 - 0.7) * 2.2
	_draw_head(c, neck, pitch=0.06, ponytail_sway=pt_sway, ponytail_lift=pt_lift)

	# Front arm swings opposite to front leg, carrying the glowing cyan katana
	front_swing = -math.sin(phase)
	katana_hand = (waist[0] - 1.5 + front_swing * 10.5, waist[1] + 4.5 - abs(front_swing) * 2.5)
	_draw_arm(c, (shoulder[0] - 3.5, shoulder[1] + 3.5), katana_hand,
		bare=left, bend=1, back=False)
	_draw_katana(c, katana_hand, angle=0.35 - front_swing * 0.14)

	return _finalize(c.array(), c.ox, c.oy, flip_x=left)


def _render_aim_shoot_frame(aim_angle: float, i: int, count: int, loaded: bool,
		left: bool) -> tuple[np.ndarray, np.ndarray, list[int]]:
	"""Directional bow aim (4 frames) or shoot recoil (5 frames) at any of the 5 elevations."""
	u = i / max(1, count - 1)
	if loaded:
		# Progressive draw: 0.25 (nock) -> 0.65 (pull) -> 1.0 (full draw) -> 1.0 (focused hold)
		draw = [0.22, 0.64, 1.0, 1.0][min(i, 3)]
		micro = 0.8 if i == 3 else 0.0
		string_kick = 0.0
		recoil_ang = 0.14 * (1.0 - draw)
	else:
		# Shoot recoil: snap release -> bow kick -> settle
		draw = 0.0
		micro = 0.0
		string_kick = [8.0, -3.5, 2.0, -0.5, 0.0][min(i, 4)]
		recoil_ang = [-0.14, -0.18, -0.09, -0.02, 0.04][min(i, 4)]

	d = aim_angle + recoil_ang
	# Body leans meaningfully into the aim elevation so direction is readable from silhouette alone!
	upness = -math.sin(aim_angle)   # +1 straight up, -1 straight down
	downness = max(0.0, -upness)
	crouch_drop = 2.5 + 5.5 * downness

	c = Canvas()
	# Wide braced archer stance (soles firmly on y = 0)
	back_ankle = (-15.5 - 2.0 * downness, -5.2)
	front_ankle = (15.5 + 3.0 * downness, -5.2)

	hip_y = -47.5 + crouch_drop
	waist = (2.0 * downness - 1.5 * max(0.0, upness), hip_y)
	# Lean torso back slightly when shooting up, forward when shooting down
	torso_lean = -5.0 * max(0.0, upness) + 9.5 * downness
	shoulder = (waist[0] + torso_lean, hip_y - 25.5 + 2.5 * downness)
	neck = (shoulder[0] + 1.5 + 2.0 * downness - 1.5 * max(0.0, upness), shoulder[1] - 3.2)

	# Bow center anchored cleanly ahead of shoulder/chest so face & glasses stay unobstructed!
	bow_origin = (
		shoulder[0] + 6.0 + 4.0 * abs(math.sin(aim_angle)),
		shoulder[1] + 4.0 - 11.0 * max(0.0, upness) + 7.0 * downness,
	)
	reach = 34.0 if abs(math.sin(aim_angle)) < 0.8 else 32.0
	grip = _add(bow_origin, _rot(reach, 0.0, d))

	# Quiver & scabbard
	_draw_quiver(c, shoulder, tilt=-0.12 * upness + 0.18 * downness, bob=micro * 0.4)
	_draw_scabbard(c, waist, angle=0.46)

	# Far/bow arm extends proudly along the aim line toward the bow grip (behind torso)
	bow_shoulder = (shoulder[0] + 5.0, shoulder[1] + 3.0)
	bow_elbow = _solve_ik(bow_shoulder, grip, 19.0, 18.0, bend=1 if aim_angle <= 0.3 else -1)
	_draw_arm(c, bow_shoulder, grip, bare=False, back=True, sleeve_drape=False,
		elbow_override=bow_elbow)

	# Grounded archer legs
	_draw_hakama_leg(c, (waist[0] - 4.5, waist[1] + 2.0), back_ankle, back=True)
	_draw_hakama_leg(c, (waist[0] + 4.5, waist[1] + 2.0), front_ankle, back=False)

	# Torso & head pitched smoothly along the aim elevation
	_draw_torso(c, waist, shoulder, off_shoulder=left)
	head_pitch = max(-0.65, min(0.75, aim_angle * 0.62))
	_draw_head(c, neck, pitch=head_pitch, ponytail_sway=-2.5 - 2.0 * draw + micro,
		ponytail_lift=2.5 * draw)

	# Draw recurve bow & arrow, returning exact nock point for the string-pulling hand
	nock = _draw_recurve_bow(c, grip, d, draw, loaded=loaded, string_kick=string_kick)

	# Front hand grips bow grip (re-drawn over bow grip for crisp overlap)
	c.ellipse(grip, 3.0, 2.7, SKIN_M, INK)

	# Near/drawing arm pulls the bowstring cleanly BACK along -aim_angle (classic archer form!)
	draw_shoulder = (shoulder[0] - 4.5, shoulder[1] + 3.5)
	if loaded:
		draw_hand = (nock[0] - micro * 0.5, nock[1])
		# On frame 0 (nocking), hand is moving from quiver/chest onto nock
		if i == 0:
			draw_hand = _lerp((shoulder[0] - 9.0, shoulder[1] - 2.0), nock, 0.72)
		# Natural archery draw elbow: pulled straight back opposite the aim direction!
		pull_back = _add(draw_shoulder, _rot(-13.5, 2.5 if aim_angle <= 0.2 else -3.5, d * 0.7))
		ik_elbow = _solve_ik(draw_shoulder, draw_hand, 16.5, 16.0, bend=1 if aim_angle < 0 else -1)
		draw_elbow = _lerp(ik_elbow, pull_back, 0.45 + 0.50 * draw)
	else:
		# Release follow-through: hand snaps cleanly backward along opposite aim line, then relaxes
		snap = _add(draw_shoulder, _rot(-13.0, 3.0, aim_angle * 0.65))
		rest = (waist[0] - 5.0, waist[1] + 5.0)
		draw_hand = _lerp(snap, rest, min(1.0, u * 1.15))
		draw_elbow = _solve_ik(draw_shoulder, draw_hand, 16.5, 16.0, bend=1)

	_draw_arm(c, draw_shoulder, draw_hand, bare=left, back=False, sleeve_drape=False,
		elbow_override=draw_elbow)

	return _finalize(c.array(), c.ox, c.oy, flip_x=left)


def generate_mizu_clips() -> dict[str, list[tuple[np.ndarray, np.ndarray, list[int]]]]:
	"""Return all procedural HD 2x clips for Mizu: idle (4), walk (8), aim* (4), shoot* (5)."""
	clips: dict[str, list[tuple[np.ndarray, np.ndarray, list[int]]]] = {}
	for left in (False, True):
		side = "_left" if left else ""
		clips["idle" + side] = [_render_idle_frame(i, 4, left) for i in range(4)]
		clips["walk" + side] = [_render_walk_frame(i, 8, left) for i in range(8)]
		for suffix, ang in ELEVATIONS:
			clips["aim" + suffix + side] = [
				_render_aim_shoot_frame(ang, i, 4, True, left) for i in range(4)
			]
			clips["shoot" + suffix + side] = [
				_render_aim_shoot_frame(ang, i, 5, False, left) for i in range(5)
			]
	return clips


if __name__ == "__main__":
	# Quick standalone preview sheet for visual inspection
	from pathlib import Path

	clips = generate_mizu_clips()
	preview_keys = [
		"idle", "idle_left", "walk", "walk_left",
		"aim_up", "aim_high", "aim", "aim_low", "aim_down",
		"aim_high_left", "aim_left", "aim_low_left", "shoot",
	]
	rows = []
	for key in preview_keys:
		seq = clips[key]
		up = max(a[1] for _, _, a in seq)
		down = max(rgba.shape[0] - a[1] for rgba, _, a in seq)
		rw = sum(rgba.shape[1] + 8 for rgba, _, _ in seq) + 8
		row = np.zeros((up + down + 12, rw, 4), dtype=np.uint8)
		row[...] = (20, 32, 38, 255)
		row[6 + up:, :, :3] = (46, 68, 76)
		x = 8
		for rgba, _rim, anchor in seq:
			fh, fw = rgba.shape[:2]
			y = 6 + up - anchor[1]
			cell = row[y:y + fh, x:x + fw]
			m = rgba[..., 3] > 0
			cell[m] = rgba[m]
			x += fw + 8
		rows.append(row)
	sheet = np.zeros((sum(r.shape[0] for r in rows), max(r.shape[1] for r in rows), 4), dtype=np.uint8)
	sheet[...] = (14, 22, 26, 255)
	y = 0
	for r in rows:
		sheet[y:y + r.shape[0], :r.shape[1]] = r
		y += r.shape[0]
	out = Path("/home/lho/.gemini/antigravity-cli/brain/3c3272a8-fdc9-4d78-8a3b-2fb94ccc8dcc/scratch/mizu_hd_preview.png")
	out.parent.mkdir(parents=True, exist_ok=True)
	Image.fromarray(sheet).save(out)
	print("Saved preview:", out, sheet.shape[:2], "clips:", len(clips),
		"poses:", sum(len(v) for v in clips.values()))
