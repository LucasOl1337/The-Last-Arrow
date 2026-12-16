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
const LOW := Vector2(17, 19)
## A dodge lasts DASH ticks, a third of a second like the classic arena
## archers. It bursts out at DASH_BURST times the hero's dash speed and fades
## by the same factor every tick down to DASH_FADE times on its last tick, so
## most of the distance comes at the start and the end eases into a fall. A
## dodge upward rises higher than a jump (see DASH_LIFT). A fresh dodge press
## once DASH_CHORD ticks have passed cancels it, keeping its speed but ending
## the catch and the protection; the next dodge is then ready after DASH_REST.
const DASH := 40
const DASH_BURST := 1.3
const DASH_FADE := 0.2
const DASH_REST := 0.42
## The upward part of a dodge is this much stronger, so a dodge straight up
## climbs clearly higher than a jump, as far as a dodge forward carries.
const DASH_LIFT := 1.4
## Movement, tuned toward the classic arena archers: firm, short and precise.
## On ordinary floor the run reaches full speed in RUN_TICKS ticks, letting go
## stops it in STOP_TICKS and a reversal drops the old direction at once.
## Speed above the run (a dash jump) bleeds at OVERSPEED_DRAG. In the air
## steering pulls at AIR_ACCEL and letting go eases off at AIR_DRAG.
const RUN_TICKS := 6
const STOP_TICKS := 2
const OVERSPEED_DRAG := 4750.0
const AIR_ACCEL := 3200.0
const AIR_DRAG := 2000.0
## Holding jump near the top of the arc halves gravity while the vertical speed
## is under JUMP_HANG; letting go while rising caps the climb at JUMP_CUT.
const JUMP_HANG := 250.0
const JUMP_CUT := 420.0
const MAX_FALL := 860.0
## Holding down falls faster: stronger gravity and a higher limit.
const FAST_FALL := 1100.0
const FAST_GRAVITY := 1.6
## Pressing into a wall brakes the fall to WALL_SLIDE at WALL_BRAKE.
const WALL_SLIDE := 155.0
const WALL_BRAKE := 12000.0
const WALL_KICK := 510.0
## Ticks a jump is still accepted after leaving a ledge, and kept before landing.
const COYOTE := 8
const BUFFER := 8
## Time from the start of one dodge to the next: the dodge, then DASH_REST.
const DASH_CD := DASH * DT + DASH_REST
const ULT_CD := 10.0
const ECHO_DELAY := 60
const ECHO_TRAVEL := 26
const LUNGE := 15
## Arrows, measured like the classic arena archers on its 320×240 screen of
## 10-pixel tiles (one of its pixels is 5 arena units here). A shot leaves at
## 20 tiles per second and gravity pulls it from the first tick, so the eye can
## follow the whole flight: a level shot drops about half a tile over a gap of
## ten tiles and the arc shows on a long shot. The archer's movement still
## carries into the shot (fully for Mizu), but never more than INHERIT_CAP, so
## a shot never turns more than about 14 degrees off its aim or gets absurdly
## fast while running or jumping.
const SPEED := 1000.0
const INHERIT_CAP := 250.0
const GRAVITY := 160.0
## A normal arrow does not fly forever. Up to DROOP_START seconds (about 15
## tiles) it keeps the light gravity above; then the air slows its sideways
## speed by ARROW_DRAG per second and gravity grows to DROOP_GRAVITY by
## DROOP_FULL, so a long shot bends into a dive and lands, or sticks in a
## wall, instead of circling the screen through the side passages. A level
## shot drops about 2 tiles over 20 tiles and has fallen about 9 tiles before
## it crosses one screen width. Bolts keep their own light gravity.
const DROOP_START := 0.75
const DROOP_FULL := 1.25
const DROOP_GRAVITY := 1500.0
const ARROW_DRAG := 1.0
const ARROW_MAX_FALL := 1500.0
## Kept at zero: gravity pulls from the first tick, without a kink in the arc.
const STRAIGHT := 0.0
## A stuck arrow keeps the exact point where its tip met the surface. The
## whole arrow stays drawn, head included: its tip only reaches this far past
## that point, so it touches the surface without hiding in it.
const ARROW_EMBED := 2.0
## Height of the bow above the soles, standing and crouched. Shots leave and
## the aim marker sits at this height instead of the middle of the body.
const BOW := 48.0
const BOW_LOW := 30.0
## Each extra dodge button held with the first one stretches the dodge by
## this many ticks, up to four buttons. Presses that land within
## DASH_CHORD ticks of the first one still count.
const DASH_EXTRA := 10
const DASH_CHORD := 8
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
## instead of the quick grip of stone: gathering speed and braking or turning. Cracked
## ice gives way CRACK_FUSE ticks after an archer first stands on it.
const ICE_PUSH := 1700.0
const ICE_GRIP := 760.0
const CRACK_FUSE := 36
const ROSTER := ["mizu", "storm"]

## Mizu can redirect an entire shot through movement. Storm resists drift.
## Reach in the slower attacks compensates for their longer recovery.
const HEROES := {
	"mizu": {
		"run": 465.0, "jump": 1330.0, "gravity": 3800.0, "dash": 1090.0, "inherit": 1.0,
		"shot": 18, "melee": 19, "melee_cd": 0.30, "reach": 74.0,
		"ult": 48, "impact": 12, "radius": 64.0, "range": 132.0,
	},
	"storm": {
		"run": 342.0, "jump": 1335.0, "gravity": 4300.0, "dash": 865.0, "inherit": 0.45,
		"shot": 24, "melee": 50, "melee_cd": 0.68, "reach": 98.0,
		"ult": 54, "impact": 29, "radius": 155.0, "range": 0.0,
	},
}


static func arrow_velocity(f: Dictionary) -> Vector2:
	# A snapped input must stay in its chosen lane, including during a
	# jump or sideways dodge. Preserve a forward boost without cross drift.
	if f.get("directional", false):
		var forward := maxf(0.0, f.vel.dot(f.aim))
		return f.aim * (SPEED + minf(forward * HEROES[f.hero].inherit, INHERIT_CAP))
	return f.aim * SPEED + carried(f)


## The part of the archer's movement a free-aimed shot carries.
static func carried(f: Dictionary) -> Vector2:
	return (f.vel * HEROES[f.hero].inherit).limit_length(INHERIT_CAP)


## Factor the dodge speed keeps every tick, for a dodge of this many ticks.
static func dash_decay(ticks: int) -> float:
	return pow(DASH_FADE / DASH_BURST, 1.0 / maxi(1, ticks - 1))


## Distance a dodge of this hero dash speed covers on open ground.
static func dash_travel(speed: float, ticks := DASH) -> float:
	var decay := dash_decay(ticks)
	var step := speed * DASH_BURST * DT
	var total := 0.0
	for i in ticks:
		total += step
		step *= decay
	return total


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
static func arrow_gravity(kind: String, age: float) -> float:
	if kind == "bolt":
		return BOLT_GRAVITY
	if age < STRAIGHT:
		return 0.0
	if age <= DROOP_START:
		return GRAVITY
	return lerpf(GRAVITY, DROOP_GRAVITY, minf(1.0, (age - DROOP_START) / (DROOP_FULL - DROOP_START)))


## How much a flying arrow loses of its sideways speed per second, as a rate:
## nothing on a short or medium shot, then the air slows it down.
static func arrow_drag(kind: String, age: float) -> float:
	return 0.0 if kind == "bolt" or age < DROOP_START else ARROW_DRAG


## How far an arrow has dropped `t` seconds after leaving the bow, by its
## gravity alone (bots aim this much higher).
static func arrow_drop(kind: String, t: float) -> float:
	var drop := 0.0
	var vy := 0.0
	var step := 1.0 / 60.0
	var age := 0.0
	while age < t:
		var h := minf(step, t - age)
		vy = minf(vy + arrow_gravity(kind, age) * h, ARROW_MAX_FALL)
		drop += vy * h
		age += h
	return drop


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
