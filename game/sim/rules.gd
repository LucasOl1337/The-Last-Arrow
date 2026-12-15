extends RefCounted

const Maps = preload("res://sim/maps.gd")

## The simulation advances by integer ticks. Durations here are in ticks,
## velocities in pixels per second and accelerations in pixels per second².
const HZ := 120
const DT := 1.0 / HZ
const COUNTDOWN := 168
const ROUND_OVER := 216
## When one archer is left standing the round waits this many ticks before
## the point goes out, so arrows already in the air still land. Two archers
## who shoot each other at almost the same time both fall and nobody scores.
const LAST_STAND := 36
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
const LOW := Vector2(17, 15)
const DASH := 18
const DASH_CD := 0.60
const ULT_CD := 10.0
const ECHO_DELAY := 60
const ECHO_TRAVEL := 26
const LUNGE := 15
const KAZAN_SURGE := 16
const NYX_VORTEX := 24
## A little under eleven canvas pixels per frame at 60 fps. Preserve the
## original arc across gaps while giving the eye longer to follow it.
const SPEED := 1080.0
const GRAVITY := 312.0
const STRAIGHT := 28.0 * DT
## Height of the bow above the soles, standing and crouched. Shots leave and
## the aim marker sits at this height instead of the middle of the body.
const BOW := 48.0
const BOW_LOW := 30.0
## Each extra dodge button held with the first one stretches the dodge by
## this many ticks, up to four buttons. Presses that land within
## DASH_CHORD ticks of the first one still count.
const DASH_EXTRA := 8
const DASH_CHORD := 8
const BOLT_GRAVITY := 20.0
const BOMB_RADIUS := 175.0
const SUPER_BOMB_RADIUS := 275.0
const LASER_SPEED := 1500.0
const FEATHER_SPEED := 1800.0
## Arrows in flight bend lightly toward the nearest living rival ahead, the
## assist that makes up for aiming in eight lanes. Range in arena units, cone
## in radians on each side of the heading, turn in radians per second.
const SEEK_RANGE := 240.0
const SEEK_CONE := 0.55
## Keep the assist from pulling a slower sprite into a crouching player.
const SEEK_TURN := 1.7
## Closing curtain. In the last CURTAIN_TIME seconds of a round a lethal wall
## grows from both sides of the arena and meets in the middle as the clock
## runs out. Reach grows as progress^CURTAIN_CURVE: a curve above 1 starts
## slow and tightens at the end, a curve of 1 closes at a constant speed.
const CURTAIN_TIME := 30.0
const CURTAIN_CURVE := 2.0
const CURTAIN_MODES := ["versus", "last"]
const EXTRA_CURTAIN_MODES := ["team_deathmatch", "warlord"]
const MATCH_LENGTHS := ["instant", "quick", "standard", "epic"]
const MATCH_LENGTH_NAMES := {
	"instant": "Relâmpago", "quick": "Rápida", "standard": "Padrão", "epic": "Épica", "timed": "2 Min",
}
const MATCH_LENGTH_MULT := {"instant": 0.01, "quick": 0.5, "standard": 1.0, "epic": 2.0}
## TeamReviver (REA: 60f delay, 60f revive, 32px*5 shock circle) & Warlord ChalicePad (2.25s fill).
const REVIVE_DELAY := 120
const REVIVE_TIME := 120
const REVIVE_FROZEN := 30
const REVIVE_RADIUS := 56.0
const SHOCK_RADIUS := 160.0
const CHALICE_FILL_RATE := 1.0 / 2.25
const CHALICE_RADIUS := 68.0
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
const ROSTER := ["mizu", "storm"]
const SEATS := ROSTER + ROSTER


static func lineup(saved: Variant) -> Array:
	var picks := SEATS.duplicate()
	if saved is Array:
		for i in mini(saved.size(), picks.size()):
			if saved[i] in ROSTER:
				picks[i] = saved[i]
	return picks


## Mizu can redirect an entire shot through movement. Storm resists drift.
## Kazan surges through the air with phoenix fire; Nyx blinks through space.
## Reach in the slower attacks compensates for their longer recovery.
const HEROES := {
	"mizu": {
		"run": 465.0, "jump": 850.0, "gravity": 1460.0, "dash": 1090.0, "inherit": 1.0,
		"shot": 17, "melee": 19, "melee_cd": 0.28, "reach": 78.0,
		"ult": 42, "impact": 12, "radius": 64.0, "range": 132.0,
	},
	"storm": {
		"run": 370.0, "jump": 860.0, "gravity": 1760.0, "dash": 920.0, "inherit": 0.45,
		"shot": 21, "melee": 38, "melee_cd": 0.52, "reach": 98.0,
		"ult": 44, "impact": 19, "radius": 155.0, "range": 0.0,
	},
	"kazan": {
		"run": 415.0, "jump": 875.0, "gravity": 1560.0, "dash": 985.0, "inherit": 0.78,
		"shot": 20, "melee": 26, "melee_cd": 0.45, "reach": 84.0,
		"ult": 46, "impact": 13, "radius": 96.0, "range": 220.0,
	},
	"nyx": {
		"run": 430.0, "jump": 845.0, "gravity": 1410.0, "dash": 1020.0, "inherit": 0.85,
		"shot": 19, "melee": 21, "melee_cd": 0.34, "reach": 78.0,
		"ult": 50, "impact": 20, "radius": 72.0, "range": 240.0,
	},
}


static func arrow_velocity(f: Dictionary, kind := "normal") -> Vector2:
	var base := LASER_SPEED if kind == "laser" else (FEATHER_SPEED if kind == "feather" else SPEED)
	# A snapped input must stay in its chosen lane, including during a
	# jump or sideways dodge. Preserve a forward boost without cross drift.
	if f.get("directional", false):
		var forward := maxf(0.0, f.vel.dot(f.aim))
		return f.aim * (base + forward * HEROES[f.hero].inherit)
	return f.aim * base + f.vel * HEROES[f.hero].inherit


static func headhunter_goal(player_count: int, length := "standard") -> int:
	var base := 5 if player_count <= 2 else (8 if player_count == 3 else 10)
	return maxi(1, roundi(base * float(MATCH_LENGTH_MULT.get(length, 1.0))))


static func versus_goal(player_count: int, length := "standard") -> int:
	var base := 5 if player_count <= 2 else (4 if player_count == 3 else 3)
	return maxi(1, roundi(base * float(MATCH_LENGTH_MULT.get(length, 1.0))))


## How many dodge buttons the input holds together, 1 to 4.
static func dodge_buttons(input: Dictionary) -> int:
	for n in [4, 3, 2]:
		if input.get("dash_%d" % n, false):
			return n
	return 1


## Where the bow is held: shots start here and the aim marker is drawn around it.
static func bow_point(f: Dictionary) -> Vector2:
	var half: Vector2 = f.get("half", HALF)
	var height := BOW_LOW if half.y < HALF.y else BOW
	return f.pos + Vector2(0, half.y - height)


## Gravity on an arrow of this kind and age.
static func arrow_gravity(kind: String, age: float, anti_gravity := false) -> float:
	if anti_gravity or kind in ["laser", "feather"]:
		return 0.0
	if kind == "bolt":
		return BOLT_GRAVITY
	return GRAVITY if age > STRAIGHT else 0.0


static func direction(input: Dictionary, key: String) -> Vector2:
	var value: Variant = input.get(key)
	if value is Vector2 and value.is_finite():
		return value.limit_length()
	return Vector2.ZERO


## Distance in arena units the curtain covers from each side, 0 when absent.
## Derived only from public state, so a guest draws it without extra fields.
static func curtain(mode: String, phase: String, remaining: float, no_limit := false) -> float:
	if no_limit or phase != "playing" or (mode not in CURTAIN_MODES and mode not in EXTRA_CURTAIN_MODES) or remaining >= CURTAIN_TIME:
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
