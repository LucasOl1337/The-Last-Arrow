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
## The dodge follows the classic arena archers' (TowerFall) rules; frames below
## are at 60 fps, two simulation ticks each. It lasts DASH ticks (20 frames)
## with no gravity, bursting out at DASH_BURST times the hero's dash speed on
## its first tick and braking to almost nothing by its last one along
## v = top x (1 - age / DASH)^2 (see dash_speed), so the normal movement takes
## over from the speed that is left, with no jolt. Holding the dodge button at
## the end stalls it in place for up to DASH_STALL more ticks (5 frames), still
## catching. A fresh dodge press from DASH_CANCEL ticks on (the 2nd frame)
## cancels it, keeping the speed of that moment (never rising faster than a
## jump) and ending the catch at once. The next dodge waits DASH_REST (25
## frames) from the end or the cancel; there is no limit in the air.
const DASH := 40
const DASH_BURST := 1.71
const DASH_STALL := 10
const DASH_CANCEL := 2
const DASH_REST := 50.0 / HZ
## Each extra dodge button held with the first one stretches the dodge by
## DASH_EXTRA ticks and scales its burst by DASH_CHORD_BOOST, up to four
## buttons (~2.5x reach with all four). Extra triggers arriving within
## DASH_CHORD ticks join the chord instead of cancelling the dodge.
const DASH_EXTRA := 10
const DASH_CHORD := 14
const DASH_CHORD_BOOST := 0.14
## A dodge downward in the air keeps this share of the burst, so a full one
## from the top of a jump lands a little later than just falling (TowerFall:
## 0.80 s against 0.70 s from a full jump). Cancelling it early is faster.
const DASH_DROP := 0.78
## A jump pressed during a dodge is kept this long (12 frames), and so is the
## ledge grace after a dodge leaves a surface: the stored jump.
const DASH_STORE := 24
## An arrow that strikes outside a dodge still counts as caught if a dodge
## starts within TWITCH ticks (3 frames).
const TWITCH := 6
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
## Ticks a jump is still accepted after leaving a ledge or wall, and kept before landing.
const COYOTE := 8
const WALL_COYOTE := 6
const BUFFER := 8
## Time from the start of one full dodge to the next: the dodge, then DASH_REST.
const DASH_CD := DASH * DT + DASH_REST
const ULT_CD := 10.0
const BERSERK_DURATION := 3 * HZ
const BERSERK_RECOVERY := 1 * HZ
const BERSERK_MELEE_CD := 0.34
const BERSERK_SPEED := 1.12
## Sol · Asas do Eclipse: 6 s de voo livre com asas solares (#17), batida de asas no ar,
## modo planar (segurar Pulo caindo), mergulho (Baixo) e dash aéreo curto ou longo (1–4 botões).
const SOL_WINGS_DURATION := 6 * HZ
const SOL_FLAP_VEL := 860.0
const SOL_FLAP_CD := 16
const SOL_FLAP_ANIM := 26
const SOL_GLIDE_FALL := 195.0
const SOL_GLIDE_GRAV := 0.22
const SOL_GLIDE_BRAKE := 4200.0
const SOL_GLIDE_RUN := 1.07
## Mizu's shadow stays parked for up to ECHO_DELAY ticks (5.0 s) awaiting
## reactivation before expiring and starting the cooldown.
const ECHO_DELAY := 600
const ECHO_TRAVEL := 30
const ECHO_RANGE := 360.0
const ECHO_RADIUS := 68.0
const LUNGE := 14
## Itachi · Opus 5.5 (Modo Dev only) · Tsukuyomi Carmesim. At the impact tick the
## crimson gaze catches every rival inside a cone along the aim (HEROES.itachi_opus.range,
## cos half-angle TSUKUYOMI_CONE, clear line of sight, not dodging, no spawn shield).
## A caught rival hangs frozen in the genjutsu for GENJUTSU ticks, then the crows
## take them (cause "itachi_opus"). The caster falling breaks the illusion at once.
const GENJUTSU := 96
const TSUKUYOMI_CONE := 0.8
## Arrows, measured like the classic arena archers on its 320×240 screen of
## 10-pixel tiles (one of its pixels is 5 arena units here). The archer's movement still
## carries into the shot (fully for Mizu), but never more than INHERIT_CAP, so
## a shot never turns more than about 12 degrees off its aim or gets absurdly
## fast while running or jumping.
const SPEED := 1180.0
const INHERIT_CAP := 250.0
## A normal arrow leaves fast under light initial gravity and ramps smoothly
## via smoothstep to GRAVITY across flight, forming a continuous parabolic arc
## without a sudden knee while still landing before circling the arena.
## STRAIGHT remains the aim-assist window. Bolts keep light constant gravity.
const STRAIGHT := 0.42
const ARROW_GRAVITY_MIN := 120.0
const GRAVITY := 2200.0
const ARROW_RAMP_START := 0.06
const ARROW_RAMP_END := 0.70
const ARROW_MAX_FALL := 1650.0
## A stuck arrow keeps the exact point where its tip met the surface. The
## whole arrow stays drawn, head included: its tip only reaches this far past
## that point, so it touches the surface without hiding in it.
const ARROW_EMBED := 2.0
## Height of the bow above the soles, standing and crouched. Shots leave and
## the aim marker sits at this height instead of the middle of the body.
const BOW := 55.0
const BOW_LOW := 33.0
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
const ROSTER := ["mizu", "storm", "sol"]

## Mizu can redirect an entire shot through movement. Storm resists drift.
## Reach in the slower attacks compensates for their longer recovery.
const HEROES := {
	"mizu": {
		"run": 465.0, "jump": 1150.0, "gravity": 3800.0, "dash": 1090.0, "inherit": 1.0,
		"shot": 18, "melee": 19, "melee_cd": 0.30, "reach": 74.0,
		"ult": 30, "impact": 6, "radius": 72.0, "range": 288.0,
	},
	"storm": {
		"run": 342.0, "jump": 1190.0, "gravity": 4300.0, "dash": 865.0, "inherit": 0.45,
		"shot": 24, "melee": 50, "melee_cd": 0.68, "reach": 98.0,
		"ult": 54, "impact": 29, "radius": 155.0, "range": 0.0,
	},
	## Isolated Modo Dev hero (Cavaleiro Negro): Bruiser between Mizu and Storm,
	## widest colossal-sword melee reach (115 u), Berserker Fury 3 s + 1 s recovery.
	"knight": {
		"run": 405.0, "jump": 1165.0, "gravity": 4050.0, "dash": 980.0, "inherit": 0.65,
		"shot": 21, "melee": 32, "melee_cd": 0.55, "reach": 115.0,
		"ult": 18, "impact": 6, "radius": 96.0, "range": 0.0,
	},
	## Isolated Modo Dev hero (Itachi · GPT 6.3 Astra): Revoada Rubra em 3 ondas.
	"itachi_astra": {
		"run": 440.0, "jump": 1160.0, "gravity": 3930.0, "dash": 1130.0, "inherit": 0.74,
		"shot": 22, "melee": 25, "melee_cd": 0.38, "reach": 79.0,
		"ult": 64, "impact": 17, "radius": 79.0, "range": 336.0,
	},
	## Isolated Modo Dev hero (Itachi · Neon): lethal shinobi prodigy with rapid
	## kunai cadence, Crow Shunshin dash, crimson tanto slash, and Tsukuyomi · Corvos.
	"itachi_neon": {
		"run": 450.0, "jump": 1175.0, "gravity": 3900.0, "dash": 1060.0, "inherit": 0.85,
		"shot": 15, "melee": 20, "melee_cd": 0.32, "reach": 84.0,
		"ult": 48, "impact": 18, "radius": 145.0, "range": 210.0,
	},
	## Isolated Modo Dev hero (Itachi · Opus 5.5): fastest kunai release (shot 16),
	## short tanto, agile like Mizu but with a heavier fall. Ult: Tsukuyomi Carmesim.
	"itachi_opus": {
		"run": 450.0, "jump": 1160.0, "gravity": 3900.0, "dash": 1040.0, "inherit": 0.8,
		"shot": 16, "melee": 20, "melee_cd": 0.32, "reach": 78.0,
		"ult": 48, "impact": 18, "radius": 330.0, "range": 330.0,
	},
	## Sol · Eclipse Dourado: arqueiro solar ágil com ULT Asas do Eclipse (#17),
	## voo livre, planar e dash aéreo curto/longo.
	"sol": {
		"run": 455.0, "jump": 1155.0, "gravity": 3850.0, "dash": 1090.0, "inherit": 0.90,
		"shot": 18, "melee": 22, "melee_cd": 0.34, "reach": 80.0,
		"ult": 12, "impact": 4, "radius": 135.0, "range": 0.0,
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


## How many dodge buttons are held in this input frame (1..4).
static func dodge_buttons(input: Dictionary) -> int:
	if input.get("dash_4", false):
		return 4
	if input.get("dash_3", false):
		return 3
	if input.get("dash_2", false):
		return 2
	return 1


## Burst multiplier granted by holding `buttons` dodge triggers together.
static func dash_boost(buttons: int) -> float:
	return 1.0 + float(maxi(0, buttons - 1)) * DASH_CHORD_BOOST


## Speed of a dodge `age` ticks in, for one that bursts out at `top` over `ticks`.
static func dash_speed(top: float, age: int, ticks := DASH) -> float:
	var left := 1.0 - clampf(float(age) / float(maxi(1, ticks)), 0.0, 1.0)
	return top * left * left


## Distance a dodge of this hero dash speed covers on open ground.
static func dash_travel(speed: float, ticks := DASH, buttons := 1) -> float:
	var duration := DASH + maxi(0, buttons - 1) * DASH_EXTRA
	var top := speed * DASH_BURST * dash_boost(buttons)
	var total := 0.0
	for age in mini(ticks, duration):
		total += dash_speed(top, age, duration) * DT
	return total


## Where the bow is held: shots start here and the aim marker is drawn around it.
static func bow_point(f: Dictionary) -> Vector2:
	var half: Vector2 = f.get("half", HALF)
	var height := BOW_LOW if half.y < HALF.y else BOW
	return f.pos + Vector2(0, half.y - height)


## Gravity on an arrow of this kind and age.
static func arrow_gravity(kind: String, age: float) -> float:
	if kind == "bolt":
		return BOLT_GRAVITY
	return lerpf(ARROW_GRAVITY_MIN, GRAVITY, smoothstep(ARROW_RAMP_START, ARROW_RAMP_END, age))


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
