extends RefCounted

const Maps = preload("res://sim/maps.gd")

## The simulation advances by integer ticks. Durations here are in ticks,
## velocities in pixels per second and accelerations in pixels per second².
const HZ := 120
const DT := 1.0 / HZ
const COUNTDOWN := 168
const ROUND_OVER := 216
const ROUND_DURATION := 90 * HZ
const HUNT_DURATION := 120 * HZ
const RESPAWN := 180
const PROTECTION := 0.9
const FIRST_CHEST := 660
const CHEST_INTERVAL := 10 * HZ
## A Versus round offers at most one chest per participant plus this many,
## counting bots: 4 with two archers, 5 with three and 6 with four. The same
## on every arena for now.
const CHEST_BONUS := 2
const MAX_AMMO := 6
## Fighter-to-chest distance that opens it. The chest share of each axis was
## scaled with the 13×11 pixel sprite (52→43.3 wide, 38→36.7 tall).
const CHEST_REACH := Vector2(17.0 + 22.0 * 43.3 / 52.0, 32.0 + 14.0 * 36.7 / 38.0)
const HALF := Vector2(17, 32)
const LOW := Vector2(17, 19)
const DASH := 18
const DASH_CD := 0.60
const ULT_CD := 10.0
const ECHO_DELAY := 60
const ECHO_TRAVEL := 26
const LUNGE := 15
const SPEED := 1260.0
const GRAVITY := 425.0
const BOLT_GRAVITY := 20.0
const BOMB_RADIUS := 92.0
## Arrows in flight bend lightly toward the nearest living rival ahead, the
## assist that makes up for aiming in eight lanes. Range in arena units, cone
## in radians on each side of the heading, turn in radians per second.
const SEEK_RANGE := 240.0
const SEEK_CONE := 0.55
const SEEK_TURN := 2.0
## Closing curtain. In the last CURTAIN_TIME seconds of a round a lethal wall
## grows from both sides of the arena and meets in the middle as the clock
## runs out. Reach grows as progress^CURTAIN_CURVE: a curve above 1 starts
## slow and tightens at the end, a curve of 1 closes at a constant speed.
const CURTAIN_TIME := 30.0
const CURTAIN_CURVE := 2.0
const CURTAIN_MODES := ["versus", "last"]
## Chests never spawn where the curtain will be in this many seconds, and
## vanish once the curtain covers the whole 13-pixel sprite (43.3 units).
## A spawn skipped this way does not use up the round's chest budget.
const CURTAIN_CHEST_LEAD := 2.0
const CHEST_HALF := 43.3 * 0.5
## Ice fortress. On slippery ice the feet grip with these accelerations
## instead of the usual 4750: gathering speed and braking or turning. Cracked
## ice gives way CRACK_FUSE ticks after an archer first stands on it.
const ICE_PUSH := 1700.0
const ICE_GRIP := 760.0
const CRACK_FUSE := 36
const ROSTER := ["mizu", "storm", "kaze", "akane", "tsuki"]

## Mizu can redirect an entire shot through movement. Storm resists drift.
## Reach in the slower attacks compensates for their longer recovery.
const HEROES := {
	"mizu": {
		"run": 465.0, "jump": 850.0, "gravity": 1460.0, "dash": 1090.0, "inherit": 1.0,
		"shot": 18, "melee": 19, "melee_cd": 0.30, "reach": 74.0,
		"ult": 48, "impact": 12, "radius": 64.0, "range": 132.0,
	},
	"storm": {
		"run": 342.0, "jump": 860.0, "gravity": 1760.0, "dash": 865.0, "inherit": 0.45,
		"shot": 24, "melee": 50, "melee_cd": 0.68, "reach": 98.0,
		"ult": 54, "impact": 29, "radius": 155.0, "range": 0.0,
	},
	"kaze": {
		"run": 430.0, "jump": 865.0, "gravity": 1430.0, "dash": 1020.0, "inherit": 0.8,
		"shot": 19, "melee": 28, "melee_cd": 0.42, "reach": 78.0,
		"ult": 38, "impact": 24, "radius": 230.0, "range": 230.0,
	},
	"akane": {
		"run": 392.0, "jump": 840.0, "gravity": 1600.0, "dash": 965.0, "inherit": 0.65,
		"shot": 22, "melee": 34, "melee_cd": 0.50, "reach": 84.0,
		"ult": 68, "impact": 53, "radius": 102.0, "range": 240.0,
	},
	"tsuki": {
		"run": 417.0, "jump": 875.0, "gravity": 1570.0, "dash": 1000.0, "inherit": 0.7,
		"shot": 21, "melee": 27, "melee_cd": 0.43, "reach": 76.0,
		"ult": 59, "impact": 34, "radius": 33.0, "range": 366.0,
	},
}


static func arrow_velocity(f: Dictionary) -> Vector2:
	# A snapped input must stay in its chosen lane, including during a
	# jump or sideways dodge. Preserve a forward boost without cross drift.
	if f.get("directional", false):
		var forward := maxf(0.0, f.vel.dot(f.aim))
		return f.aim * (SPEED + forward * HEROES[f.hero].inherit)
	return f.aim * SPEED + f.vel * HEROES[f.hero].inherit


static func direction(input: Dictionary, key: String) -> Vector2:
	var value: Variant = input.get(key)
	if value is Vector2 and value.is_finite():
		return value.limit_length()
	return Vector2.ZERO


## Distance in arena units the curtain covers from each side, 0 when absent.
## Derived only from public state, so a guest draws it without extra fields.
static func curtain(mode: String, phase: String, remaining: float) -> float:
	if phase != "playing" or mode not in CURTAIN_MODES or remaining >= CURTAIN_TIME:
		return 0.0
	var progress := 1.0 - maxf(remaining, 0.0) / CURTAIN_TIME
	return Maps.WIDTH * 0.5 * pow(progress, CURTAIN_CURVE)


## Both sides meet across the seam, so the curtain is one band around x = 0.
## Returns how far a box of this half width is from touching it (negative inside).
static func curtain_gap(x: float, half: float, reach: float) -> float:
	var wrapped := fposmod(x, Maps.WIDTH)
	return minf(wrapped, Maps.WIDTH - wrapped) - half - reach


static func in_curtain(x: float, half: float, reach: float) -> bool:
	return reach > 0.0 and curtain_gap(x, half, reach) < 0.0
