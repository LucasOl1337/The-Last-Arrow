extends RefCounted

## Baked by bake_sol_111_wings.py (#17 Luz Solar · 115% em escala 111 px) + dedicated 4-frame glide body.
const WING_ANCHOR := Vector2(106, 78)
const WING_SIZE := Vector2(196, 150)
const GLIDE_CLIPS := [
	[4, 4, 67, 109, 25, 109],
	[75, 4, 68, 109, 26, 109],
	[147, 4, 69, 109, 27, 109],
	[220, 4, 67, 109, 25, 109],
]
const GLIDE_BACK := [
	Vector2(21, 37),
	Vector2(22, 37),
	Vector2(23, 37),
	Vector2(21, 37),
]
## Calibrated back anchors [sx, sy] per atlas frame for Sol 111 px clips.
const BACK := {
	"idle": [Vector2(22, 38), Vector2(22, 38), Vector2(22, 38), Vector2(23, 38)],
	"walk": [Vector2(26, 37), Vector2(28, 37), Vector2(23, 38), Vector2(26, 37), Vector2(26, 37), Vector2(27, 37)],
	"jump": [Vector2(26, 36), Vector2(19, 37), Vector2(20, 34)],
	"fall": [Vector2(22, 37), Vector2(24, 35)],
	"crouch": [Vector2(22, 42), Vector2(25, 36)],
	"crouch_walk": [Vector2(25, 33), Vector2(22, 32), Vector2(23, 32), Vector2(24, 31)],
	"wall": [Vector2(22, 38), Vector2(22, 37)],
	"aim": [Vector2(38, 33), Vector2(27, 33), Vector2(32, 40), Vector2(38, 41)],
	"aim_high": [Vector2(29, 34), Vector2(25, 41), Vector2(30, 43), Vector2(33, 44)],
	"aim_up": [Vector2(27, 34), Vector2(22, 41), Vector2(21, 45), Vector2(20, 48)],
	"aim_low": [Vector2(36, 33), Vector2(31, 33), Vector2(30, 34), Vector2(31, 34)],
	"aim_down": [Vector2(31, 35), Vector2(31, 34), Vector2(32, 34), Vector2(32, 34)],
	"shoot": [Vector2(38, 42), Vector2(37, 42), Vector2(25, 37), Vector2(23, 38)],
	"shoot_high": [Vector2(23, 45), Vector2(23, 41), Vector2(24, 38), Vector2(22, 38)],
	"shoot_up": [Vector2(14, 49), Vector2(26, 38), Vector2(24, 37), Vector2(23, 38)],
	"shoot_low": [Vector2(32, 35), Vector2(34, 42), Vector2(26, 36), Vector2(27, 38)],
	"shoot_down": [Vector2(38, 40), Vector2(38, 45), Vector2(24, 38), Vector2(26, 38)],
	"dash": [Vector2(38, 30), Vector2(52, 44), Vector2(71, 28), Vector2(23, 38)],
	"dash_up": [Vector2(24, 31), Vector2(26, 41), Vector2(27, 34), Vector2(30, 39)],
	"dash_diag_up": [Vector2(32, 30), Vector2(50, 54), Vector2(20, 31), Vector2(34, 39)],
	"dash_diag_down": [Vector2(45, 38), Vector2(54, 41), Vector2(32, 36), Vector2(47, 29)],
	"dash_down": [Vector2(29, 36), Vector2(56, 52), Vector2(46, 40), Vector2(41, 32)],
	"melee": [Vector2(33, 41), Vector2(50, 37), Vector2(45, 33), Vector2(31, 37)],
	"death": [Vector2(23, 38), Vector2(35, 30), Vector2(21, 31), Vector2(52, 16)],
}
