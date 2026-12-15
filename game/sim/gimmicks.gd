extends RefCounted

## Complete scenario gimmick simulation engine (23 gimmicks) and deterministic
## Cataclysm procedural arena generator (11 block styles) for The Last Arrow.
## Runs at 120 Hz on the 1600x900 toroidal grid (tile = 50 units).
## All exported data in `state.gimmicks` uses plain values only (replay/LAN safe).

const Maps := preload("res://sim/maps.gd")
const R := preload("res://sim/rules.gd")

# --- Exact REA constants scaled to TLA 120 Hz, tile = 50 units ---
const JUMP_PAD_VY := -1290.0
const JUMP_PAD_VX := 1120.0
const JUMP_PAD_ANIM := 28

const CRACK_SHIFT_DIST := 15.0
const CRACK_SHIFT_SPEED := 60.0
const CRACK_SHAKE_TICKS := 160   # 1.33s (80f @ 60Hz)
const CRACK_RESPAWN_TICKS := 240 # 2.00s (120f @ 60Hz)

const ICICLE_SHAKE_TICKS := 20
const ICICLE_GRAVITY := 1800.0
const ICICLE_MAX_FALL := 1500.0
const ICICLE_RESPAWN_TICKS := 480

const SWITCH_FLASH_TICKS := 60   # 0.50s warning (30f @ 60Hz)
const SWITCH_FLASH_INTERVAL := 10
const SWITCH_AUTO_TICKS := 480   # 4.00s auto-cycle when timed

const SHIFT_MOVE_INTERVAL := 720 # 6.00s cycle (360f @ 60Hz)
const SHIFT_SHAKE_TICKS := 48
const SHIFT_POST_TICKS := 48
const SHIFT_SPEED := 520.0

const MOVING_REST_TICKS := 240   # 2.00s (120f @ 60Hz)
const MOVING_SHAKE_TICKS := 40   # 0.33s (20f @ 60Hz)
const MOVING_SPEED := 120.0

const LOOP_SPEED := 150.0
const LOOP_MAX_SINK := 10.0
const LOOP_SINK_SPEED := 60.0
const LOOP_RISE_SPEED := 60.0

const GHOST_SOLID_TICKS := 240
const GHOST_BLINK_TICKS := 60
const GHOST_GONE_TICKS := 180

const PROX_DISAPPEAR := 210.0
const PROX_REAPPEAR := 260.0

const SENSOR_SPEED := 640.0
const SENSOR_HOLD_TICKS := 144
const SENSOR_RETURN_SPEED := 180.0
const SENSOR_LINES_ALPHA := 0.70

const COALS_SPEED_MULT := 2.0
const COALS_ACCEL := 7200.0
const COALS_BURN_TIME := 0.50

const MUD_SPEED_MULT := 0.40
const MUD_DASH_MULT := 0.40
const MUD_ACCEL := 2600.0

const SPIKE_SPIN_ADD := 0.00278  # 0.00556 rad/frame @ 60Hz -> /2 @ 120Hz (~0.334 rad/s)
const SPIKE_LINK_STEP := 40.0
const SPIKE_RADIUS := 22.0

const LANTERN_GRAVITY := 720.0
const LANTERN_MAX_FALL := 1200.0
const LANTERN_FIRE_TICKS := 480  # 4.0s fire pool
const LANTERN_FIRE_WIDTH := 150.0

const ORB_RADIUS := 22.0
const ORB_BLAST_RADIUS := 155.0

const LAVA_MOVE_SPEED := 105.0
const LAVA_START_OFFSET := 50.0
const LAVA_TIDE_HEIGHT := 150.0

const TORNADO_LIFT := 2150.0
const TORNADO_MAX_UP := -640.0
const TORNADO_ARROW_LIFT := 1180.0

const CATACLYSM_SHAKE_TICKS := 120
const CATACLYSM_GRAVITY := 1200.0

const LOW_GRAVITY_MULT := 0.55

const BLOCK_STYLES := [
	"HWrap",
	"BottomVWrap",
	"TopVWrap",
	"LeftPocket",
	"RightPocket",
	"Floating",
	"CenterPillar",
	"TwinTowers",
	"Bridge",
	"Staircase",
	"CornerVault",
]

const ALL_GIMMICK_TYPES := [
	"JumpPad", "CrackedPlatform", "Icicle", "SwitchBlock", "ShiftBlock",
	"MovingPlatform", "LoopPlatform", "RotatePlatform", "GhostPlatform",
	"MoonGlassBlock", "ProximityBlock", "SensorBlock", "HotCoals", "Mud",
	"Spikeball", "Lantern", "ExplodingOrb", "Lava", "Tornado",
	"CataclysmBlock", "Wind", "LowGravity", "Darkness",
]

var grid: Maps
var events: Array
var data: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _crack_respawn: Dictionary = {} # Vector2i -> ticks left


func _init(map_data: Maps, log: Array) -> void:
	grid = map_data
	events = log
	clear()


func clear() -> void:
	_crack_respawn.clear()
	data = {
		"level": "",
		"jump_pads": [],
		"cracked_platforms": [],
		"icicles": [],
		"switch_active": "red",
		"switch_flash": 0,
		"switch_timer": 0,
		"switch_auto": false,
		"switch_blocks": [],
		"switch_triggers": [],
		"shift_blocks": [],
		"moving_platforms": [],
		"loop_platforms": [],
		"rotate_centers": [],
		"rotate_platforms": [],
		"ghost_platforms": [],
		"moon_glass": [],
		"proximity_blocks": [],
		"sensor_blocks": [],
		"hot_coals": [],
		"mud_zones": [],
		"spikeballs": [],
		"lanterns": [],
		"fire_pools": [],
		"exploding_orbs": [],
		"lava": {"active": false, "mode": "idle", "y": Maps.HEIGHT + LAVA_START_OFFSET,
				"min_y": Maps.HEIGHT - LAVA_TIDE_HEIGHT, "max_y": Maps.HEIGHT + LAVA_START_OFFSET,
				"dir": -1, "pause": 0, "speed": LAVA_MOVE_SPEED},
		"tornados": [],
		"cataclysm_blocks": [],
		"wind": {"active": false, "dir": Vector2.ZERO, "force": 0.0, "cycle": 480, "gust": 240, "timer": 0, "blowing": false},
		"gravity_mult": 1.0,
		"darkness": 0.0,
		"dark_timer": 0,
		"procedural_style": "",
		"procedural_symmetry": "",
	}


func register_crack_respawn(cell: Vector2i) -> void:
	_crack_respawn[cell] = CRACK_RESPAWN_TICKS


## Load authored gimmicks for a level, or populate procedural gimmicks for abyss.
func load_level(level_id: String, seed_value: int = 1, round_num: int = 1) -> void:
	clear()
	data.level = level_id
	_rng.seed = seed_value ^ (round_num * 0x45d9f3b)
	match level_id:
		# --- 1. MOSS (Ruinas do Musgo): Molas, Lanternas, Espinhos ---
		"moss":
			# Keep y=768 test corridors and row 5 covered-opponent test clean!
			add_jump_pad(Vector2(425, 600), Vector2.UP, 50.0)
			add_jump_pad(Vector2(1175, 600), Vector2.UP, 50.0)
			add_lantern(Vector2(800, 200), 65.0)
		"moss_grove":
			add_jump_pad(Vector2(300, 800), Vector2.UP, 60.0)
			add_jump_pad(Vector2(1300, 800), Vector2.UP, 60.0)
			add_jump_pad(Vector2(800, 550), Vector2.UP, 60.0)
			add_lantern(Vector2(500, 200), 75.0)
			add_lantern(Vector2(1100, 200), 75.0)
			add_cracked_platform(Rect2(650, 400, 100, 30))
			add_cracked_platform(Rect2(850, 400, 100, 30))
		"moss_shrine":
			add_jump_pad(Vector2(200, 800), Vector2.UP, 60.0)
			add_jump_pad(Vector2(1400, 800), Vector2.UP, 60.0)
			add_spikeball(Vector2(800, 200), 140.0, 0.0, 1.0)
			add_lantern(Vector2(450, 300), 70.0)
			add_lantern(Vector2(1150, 300), 70.0)
		"moss_vault":
			add_jump_pad(Vector2(450, 750), Vector2.UP, 60.0)
			add_jump_pad(Vector2(1150, 750), Vector2.UP, 60.0)
			add_jump_pad(Vector2(800, 800), Vector2.UP, 60.0)
			add_spikeball(Vector2(550, 250), 115.0, 0.5, 1.0)
			add_spikeball(Vector2(1050, 250), 115.0, PI - 0.5, -1.0)
			add_lantern(Vector2(800, 180), 65.0)

		# --- 2. TOTEM (Templo do Totem): SwitchBlock, CrackedPlatform, ExplodingOrb, Spikeball ---
		"totem":
			enable_switch_cycle(true, 480)
			add_switch_block(Rect2(700, 350, 200, 50), "red")
			add_switch_block(Rect2(250, 500, 150, 40), "blue")
			add_switch_block(Rect2(1200, 500, 150, 40), "blue")
			add_switch_trigger(Vector2(800, 280))
			add_cracked_platform(Rect2(750, 700, 100, 30))
			add_exploding_orb(Vector2(800, 475), "bomb")
		"totem_altar":
			enable_switch_cycle(true, 420)
			add_switch_block(Rect2(680, 320, 240, 36), "red")
			add_switch_block(Rect2(680, 680, 240, 36), "blue")
			add_switch_trigger(Vector2(800, 240))
			add_spikeball(Vector2(800, 480), 130.0, 0.0, 1.0)
			add_cracked_platform(Rect2(350, 650, 100, 30))
			add_cracked_platform(Rect2(1150, 650, 100, 30))
		"totem_pillars":
			enable_switch_cycle(false, 0)
			add_switch_block(Rect2(350, 400, 150, 40), "red")
			add_switch_block(Rect2(1100, 400, 150, 40), "red")
			add_switch_block(Rect2(700, 500, 200, 40), "blue")
			add_switch_trigger(Vector2(550, 300))
			add_switch_trigger(Vector2(1050, 300))
			add_exploding_orb(Vector2(800, 300), "bomb")
			add_cracked_platform(Rect2(750, 700, 100, 30))
		"totem_sanctum":
			enable_switch_cycle(true, 480)
			add_switch_block(Rect2(680, 260, 240, 40), "red")
			add_switch_block(Rect2(480, 560, 160, 40), "blue")
			add_switch_block(Rect2(960, 560, 160, 40), "blue")
			add_switch_trigger(Vector2(800, 500))
			add_exploding_orb(Vector2(450, 350), "bomb")
			add_exploding_orb(Vector2(1150, 350), "bomb")
			add_lantern(Vector2(800, 180), 65.0)

		# --- 3. CANOPY (Copas Altas): Wind, MovingPlatform, Tornado, JumpPad ---
		"canopy":
			set_wind(Vector2.RIGHT, 240.0, 540, 200)
			add_moving_platform(Vector2(500, 500), Vector2(1100, 500), Vector2(120, 24), true)
			add_jump_pad(Vector2(800, 750), Vector2.UP, 60.0)
		"canopy_breeze":
			set_wind(Vector2.LEFT, 240.0, 480, 200)
			add_tornado(Vector2(800, 820), 110.0, 580.0)
			add_moving_platform(Vector2(300, 450), Vector2(600, 300), Vector2(110, 24), true)
			add_moving_platform(Vector2(1300, 450), Vector2(1000, 300), Vector2(110, 24), true)
		"canopy_nest":
			set_wind(Vector2.RIGHT, 220.0, 600, 200)
			add_moving_platform(Vector2(520, 620), Vector2(520, 340), Vector2(120, 24), true)
			add_moving_platform(Vector2(1080, 340), Vector2(1080, 620), Vector2(120, 24), true)
			add_jump_pad(Vector2(800, 700), Vector2.UP, 60.0)
			add_lantern(Vector2(800, 160), 60.0)
		"canopy_gale":
			set_wind(Vector2.RIGHT, 250.0, 420, 190)
			add_tornado(Vector2(450, 820), 95.0, 520.0)
			add_tornado(Vector2(1150, 820), 95.0, 520.0)
			add_moving_platform(Vector2(650, 420), Vector2(950, 420), Vector2(120, 24), true)
			add_jump_pad(Vector2(450, 750), Vector2.UP, 55.0)
			add_jump_pad(Vector2(1150, 750), Vector2.UP, 55.0)

		# --- 4. FALLS (Cachoeira Sagrada): Mud, ExplodingOrb, LoopPlatform, ShiftBlock ---
		"falls":
			add_mud(Rect2(700, 690, 200, 16))
			add_loop_platform(Vector2(300, 520), Vector2.RIGHT, Vector2(120, 22))
			add_loop_platform(Vector2(1100, 280), Vector2.LEFT, Vector2(120, 22))
			add_exploding_orb(Vector2(800, 340), "bomb")
		"falls_basin":
			add_mud(Rect2(500, 790, 600, 16))
			add_shift_block(Rect2(500, 220, 80, 70), Vector2(500, 370))
			add_shift_block(Rect2(1020, 220, 80, 70), Vector2(1020, 370))
			add_loop_platform(Vector2(250, 600), Vector2.RIGHT, Vector2(120, 22))
			add_exploding_orb(Vector2(800, 500), "bomb")
		"falls_sluice":
			add_shift_block(Rect2(550, 220, 80, 80), Vector2(550, 440))
			add_shift_block(Rect2(970, 220, 80, 80), Vector2(970, 440))
			add_mud(Rect2(250, 740, 250, 16))
			add_mud(Rect2(1100, 740, 250, 16))
			add_loop_platform(Vector2(450, 420), Vector2.UP, Vector2(110, 22))
			add_loop_platform(Vector2(1150, 420), Vector2.DOWN, Vector2(110, 22))
			add_jump_pad(Vector2(800, 800), Vector2.UP, 60.0)
		"falls_cascade":
			add_loop_platform(Vector2(200, 350), Vector2.RIGHT, Vector2(110, 22))
			add_loop_platform(Vector2(1000, 350), Vector2.RIGHT, Vector2(110, 22))
			add_loop_platform(Vector2(600, 600), Vector2.LEFT, Vector2(110, 22))
			add_loop_platform(Vector2(1400, 600), Vector2.LEFT, Vector2(110, 22))
			add_mud(Rect2(650, 790, 300, 16))
			add_exploding_orb(Vector2(800, 220), "bomb")

		# --- 5. ROOTS (Raizes Antigas): GhostPlatform, Spikeball, Mud, SensorBlock ---
		"roots":
			add_ghost_platform(Rect2(650, 350, 300, 20), 0)
			add_ghost_platform(Rect2(350, 650, 200, 20), 180)
			add_ghost_platform(Rect2(1050, 650, 200, 20), 180)
			add_spikeball(Vector2(800, 200), 130.0, 0.0, 1.0)
			add_mud(Rect2(700, 690, 200, 16))
		"roots_hollow":
			add_sensor_block(Rect2(350, 450, 100, 100), Vector2(600, 450), Vector2.RIGHT, 350.0)
			add_sensor_block(Rect2(1150, 450, 100, 100), Vector2(900, 450), Vector2.LEFT, 350.0)
			add_ghost_platform(Rect2(700, 300, 200, 20), 0)
			add_mud(Rect2(450, 790, 700, 16))
		"roots_briar":
			add_spikeball(Vector2(500, 200), 125.0, 0.4, 1.0)
			add_spikeball(Vector2(1100, 200), 125.0, PI - 0.4, -1.0)
			add_ghost_platform(Rect2(650, 500, 300, 20), 60)
			add_ghost_platform(Rect2(250, 400, 180, 20), 200)
			add_ghost_platform(Rect2(1170, 400, 180, 20), 200)
			add_mud(Rect2(600, 790, 400, 16))
		"roots_depths":
			add_sensor_block(Rect2(750, 200, 100, 100), Vector2(750, 450), Vector2.DOWN, 350.0)
			add_ghost_platform(Rect2(400, 500, 180, 20), 0)
			add_ghost_platform(Rect2(1020, 500, 180, 20), 120)
			add_mud(Rect2(250, 790, 300, 16))
			add_mud(Rect2(1050, 790, 300, 16))
			add_exploding_orb(Vector2(800, 620), "bomb")

		# --- 6. ICE (Fortaleza de Gelo — 7 layouts preservados + Icicles + JumpPads!) ---
		"ice_hall":
			# Keep cols 11..20 row 8 (skater test) and right wall col 30 (wall test) clean!
			add_icicle(Vector2(475, 100))
			add_icicle(Vector2(1125, 100))
			add_icicle(Vector2(675, 150))
			add_icicle(Vector2(925, 150))
			add_jump_pad(Vector2(300, 800), Vector2.UP, 55.0)
			add_jump_pad(Vector2(1300, 800), Vector2.UP, 55.0)
		"ice_cave":
			# Keep col 14..17 row 16 crack test undisturbed at start.
			add_icicle(Vector2(475, 100))
			add_icicle(Vector2(1125, 100))
			add_icicle(Vector2(325, 150))
			add_icicle(Vector2(1275, 150))
			add_jump_pad(Vector2(500, 750), Vector2.UP, 55.0)
			add_jump_pad(Vector2(1100, 750), Vector2.UP, 55.0)
		"ice_chapel":
			add_icicle(Vector2(575, 350))
			add_icicle(Vector2(1025, 350))
			add_jump_pad(Vector2(800, 650), Vector2.UP, 60.0)
			add_jump_pad(Vector2(300, 800), Vector2.UP, 55.0)
			add_jump_pad(Vector2(1300, 800), Vector2.UP, 55.0)
		"ice_wall":
			add_icicle(Vector2(325, 250))
			add_icicle(Vector2(1275, 250))
			add_jump_pad(Vector2(800, 800), Vector2.UP, 60.0)
		"ice_mine":
			add_icicle(Vector2(475, 50))
			add_icicle(Vector2(1125, 50))
			add_icicle(Vector2(725, 150))
			add_icicle(Vector2(875, 150))
			add_jump_pad(Vector2(250, 850), Vector2.UP, 55.0)
			add_jump_pad(Vector2(1350, 850), Vector2.UP, 55.0)
		"ice_night":
			add_icicle(Vector2(575, 50))
			add_icicle(Vector2(1025, 50))
			add_icicle(Vector2(725, 500))
			add_icicle(Vector2(875, 500))
			add_jump_pad(Vector2(800, 800), Vector2.UP, 60.0)
		"ice_storm":
			# Keep x=800, y=468 skater test undisturbed!
			add_icicle(Vector2(675, 250))
			add_icicle(Vector2(925, 250))
			add_jump_pad(Vector2(475, 800), Vector2.UP, 55.0)
			add_jump_pad(Vector2(1125, 800), Vector2.UP, 55.0)

		# --- 7. FORGE (Forja das Engrenagens): ShiftBlock, HotCoals, Lava, MovingPlatform, SwitchBlock ---
		"forge_anvil":
			add_hot_coals(Rect2(500, 790, 220, 16))
			add_hot_coals(Rect2(880, 790, 220, 16))
			add_shift_block(Rect2(500, 220, 80, 70), Vector2(500, 370))
			add_shift_block(Rect2(1020, 220, 80, 70), Vector2(1020, 370))
			add_moving_platform(Vector2(550, 520), Vector2(1050, 520), Vector2(120, 24), true)
			configure_lava("tide", Maps.HEIGHT - 120.0, Maps.HEIGHT + 45.0, LAVA_MOVE_SPEED * 0.75)
		"forge_foundry":
			enable_switch_cycle(true, 480)
			add_switch_block(Rect2(680, 440, 240, 36), "red")
			add_switch_block(Rect2(680, 280, 240, 36), "blue")
			add_switch_trigger(Vector2(800, 200))
			add_hot_coals(Rect2(250, 740, 250, 16))
			add_hot_coals(Rect2(1100, 740, 250, 16))
			configure_lava("tide", Maps.HEIGHT - 110.0, Maps.HEIGHT + 50.0, LAVA_MOVE_SPEED * 0.7)
		"forge_smelter":
			add_shift_block(Rect2(540, 200, 80, 80), Vector2(540, 440))
			add_shift_block(Rect2(980, 200, 80, 80), Vector2(980, 440))
			add_hot_coals(Rect2(550, 640, 170, 16))
			add_hot_coals(Rect2(880, 640, 170, 16))
			add_moving_platform(Vector2(300, 600), Vector2(300, 300), Vector2(110, 24), true)
			add_moving_platform(Vector2(1300, 300), Vector2(1300, 600), Vector2(110, 24), true)
			configure_lava("always", Maps.HEIGHT - 75.0, Maps.HEIGHT - 75.0, LAVA_MOVE_SPEED)
		"forge_crucible":
			enable_switch_cycle(true, 420)
			add_switch_block(Rect2(350, 500, 150, 45), "red")
			add_switch_block(Rect2(1100, 500, 150, 45), "red")
			add_switch_block(Rect2(700, 340, 200, 45), "blue")
			add_switch_trigger(Vector2(800, 620))
			add_hot_coals(Rect2(500, 790, 220, 16))
			add_hot_coals(Rect2(880, 790, 220, 16))
			add_exploding_orb(Vector2(800, 475), "lava")
			configure_lava("idle", Maps.HEIGHT - 140.0, Maps.HEIGHT + 50.0, LAVA_MOVE_SPEED)

		# --- 8. COURT (Corte das Sombras): Darkness, Lantern, Spikeball, SensorBlock, ProximityBlock ---
		"court_nave":
			set_darkness(0.84)
			add_lantern(Vector2(450, 180), 80.0)
			add_lantern(Vector2(800, 180), 90.0)
			add_lantern(Vector2(1150, 180), 80.0)
			add_spikeball(Vector2(800, 450), 130.0, 0.0, 1.0)
			add_proximity_block(Rect2(600, 600, 100, 50))
			add_proximity_block(Rect2(900, 600, 100, 50))
		"court_bellfry":
			set_darkness(0.86)
			add_lantern(Vector2(350, 250), 70.0)
			add_lantern(Vector2(1250, 250), 70.0)
			add_lantern(Vector2(800, 450), 75.0)
			add_sensor_block(Rect2(360, 480, 80, 80), Vector2(540, 480), Vector2.RIGHT, 300.0)
			add_sensor_block(Rect2(1160, 480, 80, 80), Vector2(980, 480), Vector2.LEFT, 300.0)
			add_spikeball(Vector2(800, 200), 120.0, 0.8, -1.0)
		"court_cloister":
			set_darkness(0.82)
			enable_switch_cycle(true, 480)
			add_switch_block(Rect2(550, 400, 150, 45), "red")
			add_switch_block(Rect2(900, 400, 150, 45), "blue")
			add_switch_trigger(Vector2(800, 300))
			add_lantern(Vector2(500, 200), 75.0)
			add_lantern(Vector2(1100, 200), 75.0)
			add_proximity_block(Rect2(750, 550, 100, 50))
		"court_throne":
			set_darkness(0.85)
			add_lantern(Vector2(300, 200), 70.0)
			add_lantern(Vector2(800, 200), 85.0)
			add_lantern(Vector2(1300, 200), 70.0)
			add_sensor_block(Rect2(540, 250, 80, 80), Vector2(540, 480), Vector2.DOWN, 320.0)
			add_sensor_block(Rect2(980, 250, 80, 80), Vector2(980, 480), Vector2.DOWN, 320.0)
			add_spikeball(Vector2(500, 500), 110.0, 0.0, 1.0)
			add_spikeball(Vector2(1100, 500), 110.0, PI, -1.0)
			add_proximity_block(Rect2(600, 700, 100, 50))
			add_proximity_block(Rect2(900, 700, 100, 50))

		# --- 9. MOON (Observatorio Lunar): LowGravity, MoonGlassBlock, GhostPlatform, RotatePlatform ---
		"moon_orrery":
			set_low_gravity(LOW_GRAVITY_MULT)
			add_rotate_platforms(Vector2(800, 450), 170.0, 4, 0.72, Vector2(100, 20))
			add_moon_glass(Rect2(400, 300, 100, 100))
			add_moon_glass(Rect2(1100, 300, 100, 100))
			add_ghost_platform(Rect2(650, 700, 300, 20), 0)
		"moon_prism":
			set_low_gravity(LOW_GRAVITY_MULT)
			add_moon_glass(Rect2(750, 350, 100, 150))
			add_moon_glass(Rect2(350, 500, 100, 100))
			add_moon_glass(Rect2(1150, 500, 100, 100))
			add_proximity_block(Rect2(550, 300, 100, 50))
			add_proximity_block(Rect2(950, 300, 100, 50))
			add_ghost_platform(Rect2(650, 650, 300, 20), 120)
		"moon_zenith":
			set_low_gravity(LOW_GRAVITY_MULT)
			add_rotate_platforms(Vector2(500, 450), 125.0, 3, 0.85, Vector2(95, 20))
			add_rotate_platforms(Vector2(1100, 450), 125.0, 3, -0.85, Vector2(95, 20))
			add_moon_glass(Rect2(750, 200, 100, 100))
			add_ghost_platform(Rect2(700, 600, 200, 20), 90)
		"moon_eclipse":
			set_low_gravity(LOW_GRAVITY_MULT)
			add_rotate_platforms(Vector2(800, 460), 185.0, 4, -0.68, Vector2(105, 20))
			add_moon_glass(Rect2(300, 350, 100, 100))
			add_moon_glass(Rect2(1200, 350, 100, 100))
			add_proximity_block(Rect2(750, 200, 100, 50))
			add_ghost_platform(Rect2(450, 680, 180, 20), 0)
			add_ghost_platform(Rect2(970, 680, 180, 20), 180)

		# --- 10. VESSEL (Navio dos Ventos): Wind, Tornado, LoopPlatform, JumpPad, ExplodingOrb ---
		"vessel_deck":
			set_wind(Vector2.RIGHT, 280.0, 480, 210)
			add_tornado(Vector2(800, 820), 115.0, 600.0)
			add_loop_platform(Vector2(250, 360), Vector2.RIGHT, Vector2(120, 22))
			add_loop_platform(Vector2(1050, 360), Vector2.RIGHT, Vector2(120, 22))
			add_jump_pad(Vector2(450, 750), Vector2.UP, 60.0)
			add_jump_pad(Vector2(1150, 750), Vector2.UP, 60.0)
			add_exploding_orb(Vector2(800, 240), "bomb")
		"vessel_mast":
			set_wind(Vector2.LEFT, 290.0, 420, 210)
			add_loop_platform(Vector2(450, 250), Vector2.DOWN, Vector2(115, 22))
			add_loop_platform(Vector2(1150, 650), Vector2.UP, Vector2(115, 22))
			add_tornado(Vector2(800, 780), 100.0, 550.0)
			add_jump_pad(Vector2(450, 800), Vector2.UP, 60.0)
			add_jump_pad(Vector2(1150, 800), Vector2.UP, 60.0)
			add_exploding_orb(Vector2(500, 480), "bomb")
			add_exploding_orb(Vector2(1100, 480), "bomb")
		"vessel_hold":
			set_wind(Vector2.RIGHT, 260.0, 540, 200)
			add_rotate_platforms(Vector2(800, 460), 155.0, 3, 0.75, Vector2(105, 20))
			add_loop_platform(Vector2(200, 260), Vector2.RIGHT, Vector2(115, 22))
			add_jump_pad(Vector2(800, 800), Vector2.UP, 60.0)
			add_exploding_orb(Vector2(400, 550), "bomb")
			add_exploding_orb(Vector2(1200, 550), "bomb")
		"vessel_gale":
			set_wind(Vector2.LEFT, 240.0, 420, 190)
			add_tornado(Vector2(500, 820), 100.0, 560.0)
			add_tornado(Vector2(1100, 820), 100.0, 560.0)
			add_loop_platform(Vector2(300, 480), Vector2.RIGHT, Vector2(120, 22))
			add_loop_platform(Vector2(1100, 480), Vector2.RIGHT, Vector2(120, 22))
			add_jump_pad(Vector2(500, 550), Vector2.UP, 60.0)
			add_jump_pad(Vector2(1100, 550), Vector2.UP, 60.0)
			add_exploding_orb(Vector2(800, 340), "bomb")


# =============================================================================
# Builders (also directly callable from tests for deterministic unit testing!)
# =============================================================================

func add_jump_pad(pos: Vector2, dir: Vector2 = Vector2.UP, width: float = 56.0) -> Dictionary:
	var pad := {
		"pos": pos, "dir": dir.normalized(), "width": width, "height": 18.0,
		"anim": 0, "cooldown": 0,
	}
	data.jump_pads.append(pad)
	return pad


func add_cracked_platform(rect: Rect2) -> Dictionary:
	var plat := {
		"rect": rect, "home_y": rect.position.y, "shift": 0.0,
		"state": "intact", "timer": 0, "shake": 0.0,
	}
	data.cracked_platforms.append(plat)
	return plat


func add_icicle(pos: Vector2) -> Dictionary:
	var ic := {
		"pos": pos, "home": pos, "state": "hanging", "vy": 0.0,
		"timer": 0, "shake": 0.0, "half": Vector2(14.0, 24.0),
	}
	data.icicles.append(ic)
	return ic


func enable_switch_cycle(auto: bool, interval: int = SWITCH_AUTO_TICKS) -> void:
	data.switch_auto = auto
	data.switch_timer = interval if auto else 0


func add_switch_block(rect: Rect2, group: String) -> Dictionary:
	var blk := {"rect": rect, "group": group, "solid": group == data.switch_active}
	data.switch_blocks.append(blk)
	return blk


func add_switch_trigger(pos: Vector2) -> Dictionary:
	var trig := {"pos": pos, "radius": 20.0, "cooldown": 0}
	data.switch_triggers.append(trig)
	return trig


func add_shift_block(rect: Rect2, target: Vector2, interval: int = SHIFT_MOVE_INTERVAL) -> Dictionary:
	var blk := {
		"rect": rect, "home": rect.position, "target": target,
		"state": "waiting", "timer": interval / 2, "interval": interval,
		"going": true, "vel": Vector2.ZERO, "shake": 0.0,
	}
	data.shift_blocks.append(blk)
	return blk


func add_moving_platform(start: Vector2, end: Vector2, size: Vector2 = Vector2(120, 24), oneway: bool = true) -> Dictionary:
	var plat := {
		"pos": start, "size": size, "start": start, "end": end,
		"oneway": oneway, "state": "resting", "timer": MOVING_REST_TICKS / 3,
		"going": true, "delta": Vector2.ZERO, "shake": 0.0,
	}
	data.moving_platforms.append(plat)
	return plat


func add_loop_platform(pos: Vector2, dir: Vector2, size: Vector2 = Vector2(120, 22)) -> Dictionary:
	var plat := {
		"pos": pos, "size": size, "dir": dir.normalized(), "sink": 0.0,
		"delta": Vector2.ZERO, "ridden": false,
	}
	data.loop_platforms.append(plat)
	return plat


func add_rotate_platforms(center: Vector2, radius: float, count: int, angular_speed: float,
		size: Vector2 = Vector2(100, 20)) -> void:
	var cid: int = data.rotate_centers.size()
	data.rotate_centers.append({"id": cid, "center": center, "radius": radius, "speed": angular_speed, "angle": 0.0})
	for i in count:
		var ang := TAU * float(i) / float(maxi(1, count))
		var p := center + Vector2(cos(ang), sin(ang)) * radius
		data.rotate_platforms.append({
			"center_id": cid, "offset_angle": ang, "angle": ang,
			"pos": p, "size": size, "delta": Vector2.ZERO,
		})


func add_ghost_platform(rect: Rect2, phase_ticks: int = 0) -> Dictionary:
	var total := GHOST_SOLID_TICKS + GHOST_BLINK_TICKS + GHOST_GONE_TICKS
	var plat := {
		"rect": rect, "timer": posmod(phase_ticks, total),
		"solid": true, "alpha": 1.0, "blinking": false,
	}
	_update_ghost_state(plat)
	data.ghost_platforms.append(plat)
	return plat


func add_moon_glass(rect: Rect2) -> Dictionary:
	var blk := {"rect": rect, "intact": true, "flash": 0, "hp": 3}
	data.moon_glass.append(blk)
	return blk


func add_proximity_block(rect: Rect2) -> Dictionary:
	var blk := {"rect": rect, "solid": true, "alpha": 1.0}
	data.proximity_blocks.append(blk)
	return blk


func add_sensor_block(rect: Rect2, target: Vector2, beam_dir: Vector2, beam_range: float = 340.0) -> Dictionary:
	var blk := {
		"rect": rect, "home": rect.position, "target": target,
		"beam_dir": beam_dir.normalized(), "beam_range": beam_range,
		"state": "armed", "timer": 0, "vel": Vector2.ZERO,
		"lines_alpha": SENSOR_LINES_ALPHA,
	}
	data.sensor_blocks.append(blk)
	return blk


func add_hot_coals(rect: Rect2) -> Dictionary:
	var c := {"rect": rect}
	data.hot_coals.append(c)
	return c


func add_mud(rect: Rect2) -> Dictionary:
	var m := {"rect": rect}
	data.mud_zones.append(m)
	return m


func add_spikeball(anchor: Vector2, length: float, angle: float = 0.0, dir: float = 1.0) -> Dictionary:
	var p := anchor + Vector2(cos(angle), sin(angle)) * length
	var sb := {
		"anchor": anchor, "length": length, "angle": angle,
		"dir": dir, "speed": SPIKE_SPIN_ADD, "pos": p,
		"radius": SPIKE_RADIUS, "alive": true,
	}
	data.spikeballs.append(sb)
	return sb


func add_lantern(anchor: Vector2, chain_len: float = 70.0) -> Dictionary:
	var p := anchor + Vector2(0, chain_len)
	var lan := {
		"anchor": anchor, "pos": p, "state": "hanging", "vy": 0.0,
		"radius": 18.0, "light_radius": 240.0, "owner": -1,
	}
	data.lanterns.append(lan)
	return lan


func add_exploding_orb(pos: Vector2, orb_kind: String = "bomb") -> Dictionary:
	var orb := {"pos": pos, "kind": orb_kind, "radius": ORB_RADIUS, "alive": true, "pulse": 0.0}
	data.exploding_orbs.append(orb)
	return orb


func configure_lava(mode: String, min_y: float, max_y: float, speed: float = LAVA_MOVE_SPEED) -> void:
	var start_y := min_y if mode == "always" else max_y
	data.lava = {
		"active": mode != "idle",
		"mode": mode,
		"y": start_y,
		"min_y": min_y,
		"max_y": max_y,
		"dir": -1,
		"pause": 0,
		"speed": speed,
	}


func trigger_lava(rise_to_y: float = Maps.HEIGHT - LAVA_TIDE_HEIGHT) -> void:
	data.lava.active = true
	data.lava.mode = "tide"
	data.lava.min_y = minf(data.lava.min_y, rise_to_y)
	data.lava.dir = -1
	data.lava.pause = 0


func add_tornado(base_pos: Vector2, width: float = 100.0, height: float = 540.0) -> Dictionary:
	var t := {"pos": base_pos, "width": width, "height": height, "phase": 0.0}
	data.tornados.append(t)
	return t


func add_cataclysm_block(rect: Rect2, collapse_tick: int) -> Dictionary:
	var blk := {
		"rect": rect, "home_y": rect.position.y, "state": "solid",
		"collapse_tick": collapse_tick, "timer": 0, "vy": 0.0, "shake": 0.0,
	}
	data.cataclysm_blocks.append(blk)
	return blk


func set_wind(dir: Vector2, force: float, cycle: int = 480, gust: int = 240) -> void:
	data.wind = {
		"active": force > 0.0 and not dir.is_zero_approx(),
		"dir": dir.normalized(), "force": force,
		"cycle": maxi(60, cycle), "gust": clampi(gust, 30, maxi(60, cycle)),
		"timer": 0, "blowing": true,
	}


func set_low_gravity(mult: float = LOW_GRAVITY_MULT) -> void:
	data.gravity_mult = clampf(mult, 0.25, 1.5)


func set_darkness(alpha: float, duration_ticks: int = 0) -> void:
	data.darkness = clampf(alpha, 0.0, 0.95)
	data.dark_timer = duration_ticks


func trigger_switch() -> void:
	if data.switch_flash > 0:
		return
	data.switch_flash = SWITCH_FLASH_TICKS


# =============================================================================
# Procedural Arena Generator — Cataclysm / Abismo do Cataclismo (11 Block Styles)
# =============================================================================

func generate_cataclysm(seed_value: int, round_num: int = 1, symmetry: String = "") -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = (seed_value * 1103515245 + round_num * 12345 + 0x71a4) & 0x7fffffff
	if symmetry.is_empty():
		var syms := ["horizontal", "quad", "asymmetric"]
		symmetry = syms[rng.randi_range(0, syms.size() - 1)]
	var style_a: String = BLOCK_STYLES[rng.randi_range(0, BLOCK_STYLES.size() - 1)]
	var style_b: String = BLOCK_STYLES[rng.randi_range(0, BLOCK_STYLES.size() - 1)]
	if style_b == style_a:
		style_b = BLOCK_STYLES[(BLOCK_STYLES.find(style_a) + 3) % BLOCK_STYLES.size()]

	var cells := PackedByteArray()
	cells.resize(Maps.COLS * Maps.ROWS)
	for i in cells.size():
		cells[i] = 0

	# Base perimeter & style geometry
	_stamp_style(cells, style_a, rng)
	_stamp_style(cells, style_b, rng)
	if symmetry == "horizontal":
		_mirror_horizontal(cells)
	elif symmetry == "quad":
		_mirror_horizontal(cells)
		_mirror_quad_soft(cells)

	# Guarantee reliable spawn ledges and full column coverage (no endless fall!)
	var starts: Array = _ensure_navigable_and_spawns(cells, rng)

	# Load into Maps and populate deterministic Cataclysm gimmicks!
	grid.load_custom("abyss", cells, starts)
	clear()
	data.level = "abyss"
	data.procedural_style = "%s+%s" % [style_a, style_b]
	data.procedural_symmetry = symmetry

	# Place CataclysmBlocks on elevated secondary gaps (never over spawns)
	var cataclysm_spots := [
		Rect2(700, 300, 100, 50), Rect2(800, 300, 100, 50),
		Rect2(450, 550, 100, 50), Rect2(1050, 550, 100, 50),
		Rect2(750, 650, 100, 50),
	]
	var delay := 240
	for r: Rect2 in cataclysm_spots:
		if _rect_clear_of_cells_and_spawns(r, cells, starts):
			add_cataclysm_block(r, delay)
			delay += 180

	# Combine arena gimmicks deterministically based on seed
	configure_lava("tide", Maps.HEIGHT - 115.0, Maps.HEIGHT + 50.0, LAVA_MOVE_SPEED * 0.72)
	add_jump_pad(Vector2(800, 800), Vector2.UP, 60.0)
	var combo := rng.randi_range(0, 3)
	match combo:
		0:
			add_exploding_orb(Vector2(800, 450), "bomb")
			add_moving_platform(Vector2(500, 420), Vector2(1100, 420), Vector2(110, 22), true)
		1:
			enable_switch_cycle(true, 450)
			add_switch_block(Rect2(550, 400, 150, 50), "red")
			add_switch_block(Rect2(900, 400, 150, 50), "blue")
			add_switch_trigger(Vector2(800, 220))
			add_exploding_orb(Vector2(800, 500), "bomb")
		2:
			add_spikeball(Vector2(800, 200), 120.0, 0.0, 1.0)
			add_tornado(Vector2(800, 820), 100.0, 520.0)
			add_exploding_orb(Vector2(450, 350), "bomb")
			add_exploding_orb(Vector2(1150, 350), "bomb")
		3:
			set_low_gravity(0.72)
			add_ghost_platform(Rect2(650, 450, 300, 20), 0)
			add_exploding_orb(Vector2(800, 250), "lava")

	return {
		"cells": cells,
		"starts": starts,
		"style": data.procedural_style,
		"styles": [style_a, style_b],
		"symmetry": symmetry,
	}


static func _put(cells: PackedByteArray, x: int, y: int, kind: int) -> void:
	cells[posmod(y, Maps.ROWS) * Maps.COLS + posmod(x, Maps.COLS)] = kind


static func _fill_rect(cells: PackedByteArray, x0: int, y0: int, w: int, h: int, kind: int) -> void:
	for y in range(y0, y0 + h):
		for x in range(x0, x0 + w):
			_put(cells, x, y, kind)


static func _stamp_style(cells: PackedByteArray, style: String, rng: RandomNumberGenerator) -> void:
	match style:
		"HWrap":
			var y := rng.randi_range(6, 11)
			_fill_rect(cells, 0, y, 5, 1, Maps.STONE)
			_fill_rect(cells, 27, y, 5, 1, Maps.STONE)
			_fill_rect(cells, 12, y - 3, 8, 1, Maps.ONEWAY)
		"BottomVWrap":
			_fill_rect(cells, 0, 16, 11, 1, Maps.STONE)
			_fill_rect(cells, 21, 16, 11, 1, Maps.STONE)
			_fill_rect(cells, 13, 13, 6, 1, Maps.ONEWAY)
		"TopVWrap":
			_fill_rect(cells, 0, 2, 10, 1, Maps.STONE)
			_fill_rect(cells, 22, 2, 10, 1, Maps.STONE)
			_fill_rect(cells, 12, 5, 8, 1, Maps.STONE)
		"LeftPocket":
			_fill_rect(cells, 2, 7, 5, 1, Maps.STONE)
			_fill_rect(cells, 2, 11, 6, 1, Maps.STONE)
			_fill_rect(cells, 2, 8, 1, 3, Maps.STONE)
		"RightPocket":
			_fill_rect(cells, 25, 7, 5, 1, Maps.STONE)
			_fill_rect(cells, 24, 11, 6, 1, Maps.STONE)
			_fill_rect(cells, 29, 8, 1, 3, Maps.STONE)
		"Floating":
			_fill_rect(cells, 6, 5, 5, 1, Maps.STONE)
			_fill_rect(cells, 21, 5, 5, 1, Maps.STONE)
			_fill_rect(cells, 13, 9, 6, 1, Maps.STONE)
			_fill_rect(cells, 7, 13, 5, 1, Maps.STONE)
			_fill_rect(cells, 20, 13, 5, 1, Maps.STONE)
		"CenterPillar":
			_fill_rect(cells, 15, 3, 2, 4, Maps.STONE)
			_fill_rect(cells, 15, 10, 2, 4, Maps.STONE)
			_fill_rect(cells, 12, 7, 8, 1, Maps.ONEWAY)
		"TwinTowers":
			_fill_rect(cells, 9, 6, 2, 5, Maps.STONE)
			_fill_rect(cells, 21, 6, 2, 5, Maps.STONE)
			_fill_rect(cells, 11, 8, 10, 1, Maps.ONEWAY)
		"Bridge":
			_fill_rect(cells, 4, 10, 6, 1, Maps.STONE)
			_fill_rect(cells, 22, 10, 6, 1, Maps.STONE)
			_fill_rect(cells, 10, 10, 12, 1, Maps.ONEWAY)
		"Staircase":
			_fill_rect(cells, 3, 14, 5, 1, Maps.STONE)
			_fill_rect(cells, 7, 11, 4, 1, Maps.STONE)
			_fill_rect(cells, 11, 8, 4, 1, Maps.STONE)
			_fill_rect(cells, 17, 8, 4, 1, Maps.STONE)
			_fill_rect(cells, 21, 11, 4, 1, Maps.STONE)
			_fill_rect(cells, 24, 14, 5, 1, Maps.STONE)
		"CornerVault":
			_fill_rect(cells, 1, 4, 5, 1, Maps.STONE)
			_fill_rect(cells, 26, 4, 5, 1, Maps.STONE)
			_fill_rect(cells, 1, 15, 6, 1, Maps.STONE)
			_fill_rect(cells, 25, 15, 6, 1, Maps.STONE)
			_fill_rect(cells, 13, 11, 6, 1, Maps.STONE)


static func _mirror_horizontal(cells: PackedByteArray) -> void:
	for y in Maps.ROWS:
		for x in Maps.COLS / 2:
			var k := cells[y * Maps.COLS + x]
			cells[y * Maps.COLS + (Maps.COLS - 1 - x)] = k


static func _mirror_quad_soft(cells: PackedByteArray) -> void:
	for y in range(2, 8):
		var my := Maps.ROWS - 1 - y
		for x in Maps.COLS:
			if cells[y * Maps.COLS + x] != 0 and cells[my * Maps.COLS + x] == 0:
				cells[my * Maps.COLS + x] = cells[y * Maps.COLS + x]


static func _ensure_navigable_and_spawns(cells: PackedByteArray, rng: RandomNumberGenerator) -> Array:
	# Always place 4 solid, symmetrical, open spawn pads with 3 tiles of clear headroom.
	var spawn_pads := [
		Vector2i(4, 15),
		Vector2i(27, 15),
		Vector2i(10, 7),
		Vector2i(21, 7),
	]
	if rng.randf() < 0.5:
		spawn_pads[2] = Vector2i(8, 6)
		spawn_pads[3] = Vector2i(23, 6)

	var starts: Array = []
	for pad: Vector2i in spawn_pads:
		# Solid 4-tile stone ledge
		for dx in range(-2, 2):
			_put(cells, pad.x + dx, pad.y, Maps.STONE)
		# Clear headroom (3 rows above, 5 tiles wide) so spawn & exits are guaranteed open
		for dy in range(1, 4):
			for dx in range(-2, 3):
				_put(cells, pad.x + dx, pad.y - dy, 0)
		starts.append(Vector2(float(pad.x), float(pad.y)))

	# Ensure middle & flank stepping stones so vertical traversal between all 4 spawns is guaranteed
	_fill_rect(cells, 13, 11, 6, 1, Maps.ONEWAY)
	_fill_rect(cells, 7, 11, 3, 1, Maps.ONEWAY)
	_fill_rect(cells, 22, 11, 3, 1, Maps.ONEWAY)
	for dy in range(1, 3):
		for x in [7, 8, 9, 13, 14, 15, 16, 17, 18, 22, 23, 24]:
			_put(cells, x, 11 - dy, 0)
	_fill_rect(cells, 14, 16, 4, 1, Maps.STONE)
	for dy in range(1, 3):
		for dx in range(13, 19):
			_put(cells, dx, 16 - dy, 0)

	# Re-assert spawn pads & clear headroom after stepping stones
	for pad: Vector2i in spawn_pads:
		for dx in range(-2, 2):
			_put(cells, pad.x + dx, pad.y, Maps.STONE)
		for dy in range(1, 4):
			for dx in range(-2, 3):
				_put(cells, pad.x + dx, pad.y - dy, 0)

	# Ensure no column has an endless fall
	for x in Maps.COLS:
		var has_floor := false
		for y in Maps.ROWS:
			if cells[y * Maps.COLS + x] != 0:
				has_floor = true
				break
		if not has_floor:
			_put(cells, x, 16, Maps.ONEWAY)

	# Sprinkle up to 6 breakable blocks safely (never touching spawn pads)
	var breakable_candidates := [Vector2i(15, 6), Vector2i(16, 6), Vector2i(15, 14), Vector2i(16, 14)]
	for c: Vector2i in breakable_candidates:
		var near_spawn := false
		for s: Vector2 in starts:
			if Vector2(c).distance_to(s) < 3.5:
				near_spawn = true
		if not near_spawn and cells[c.y * Maps.COLS + c.x] == 0 and rng.randf() < 0.6:
			_put(cells, c.x, c.y, Maps.BREAKABLE)

	return starts


static func _rect_clear_of_cells_and_spawns(rect: Rect2, cells: PackedByteArray, starts: Array) -> bool:
	var x0 := floori(rect.position.x / Maps.TILE)
	var x1 := floori((rect.end.x - 1.0) / Maps.TILE)
	var y0 := floori(rect.position.y / Maps.TILE)
	var y1 := floori((rect.end.y - 1.0) / Maps.TILE)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			if cells[posmod(y, Maps.ROWS) * Maps.COLS + posmod(x, Maps.COLS)] != 0:
				return false
	for s: Vector2 in starts:
		var sp := s * Maps.TILE - Vector2(0, R.HALF.y)
		if rect.grow(45.0).has_point(sp):
			return false
	return true


## Validates a procedural layout: 4 clear spawns on STONE, every column catches falls,
## and all 4 spawns are mutually reachable by jumping/walking.
static func validate_navigability(map_grid: Maps) -> bool:
	if map_grid.starts.size() != 4:
		return false
	for foot: Vector2 in map_grid.starts:
		var p := foot * Maps.TILE - Vector2(0, R.HALF.y)
		if map_grid.blocked(p, R.HALF):
			return false
		if map_grid.kind(foot * Maps.TILE) != Maps.STONE:
			return false
		for side in [-1, 1]:
			if map_grid.blocked(p + Vector2(side * Maps.TILE, 0), R.HALF):
				return false
	for x in Maps.COLS:
		var catches := false
		for y in Maps.ROWS:
			if map_grid.cells[y * Maps.COLS + x] != 0:
				catches = true
				break
		if not catches:
			return false
	# BFS over standing cells: can jump up to 4 tiles high and 6 tiles across (with wrap)
	var surfaces: Array[Vector2i] = []
	for y in Maps.ROWS:
		for x in Maps.COLS:
			var tile := map_grid.cells[y * Maps.COLS + x]
			var above := map_grid.cells[posmod(y - 1, Maps.ROWS) * Maps.COLS + x]
			var above2 := map_grid.cells[posmod(y - 2, Maps.ROWS) * Maps.COLS + x]
			if tile != 0 and above == 0 and above2 == 0:
				surfaces.append(Vector2i(x, y))
	if surfaces.is_empty():
		return false
	var start_cell := Vector2i(posmod(floori(map_grid.starts[0].x), Maps.COLS),
			posmod(floori(map_grid.starts[0].y), Maps.ROWS))
	var visited := {start_cell: true}
	var queue: Array[Vector2i] = [start_cell]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		for nxt: Vector2i in surfaces:
			if visited.has(nxt):
				continue
			var dx := absi(nxt.x - cur.x)
			dx = mini(dx, Maps.COLS - dx)
			var dy := nxt.y - cur.y # negative = jumping up, positive = dropping down
			if dx <= 7 and dy >= -5 and dy <= 10:
				visited[nxt] = true
				queue.append(nxt)
	for foot: Vector2 in map_grid.starts:
		var cell := Vector2i(posmod(floori(foot.x), Maps.COLS), posmod(floori(foot.y), Maps.ROWS))
		if not visited.has(cell):
			return false
	return true


# =============================================================================
# Dynamic Collision Queries (called by Motion and Combat)
# =============================================================================

func _dynamic_solid_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for b: Dictionary in data.switch_blocks:
		if b.solid:
			rects.append(b.rect)
	for b: Dictionary in data.shift_blocks:
		rects.append(b.rect)
	for b: Dictionary in data.moon_glass:
		if b.intact:
			rects.append(b.rect)
	for b: Dictionary in data.proximity_blocks:
		if b.solid:
			rects.append(b.rect)
	for b: Dictionary in data.sensor_blocks:
		rects.append(b.rect)
	for b: Dictionary in data.cataclysm_blocks:
		if b.state == "solid" or b.state == "shaking":
			rects.append(b.rect)
	for p: Dictionary in data.moving_platforms:
		if not p.oneway:
			rects.append(Rect2(p.pos, p.size))
	return rects


func _dynamic_oneway_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for p: Dictionary in data.cracked_platforms:
		if p.state != "dead":
			var r: Rect2 = p.rect
			rects.append(Rect2(r.position.x, p.home_y + p.shift, r.size.x, r.size.y))
	for p: Dictionary in data.moving_platforms:
		if p.oneway:
			rects.append(Rect2(p.pos, p.size))
	for p: Dictionary in data.loop_platforms:
		rects.append(Rect2(p.pos.x, p.pos.y + p.sink, p.size.x, p.size.y))
	for p: Dictionary in data.rotate_platforms:
		rects.append(Rect2(p.pos - p.size * 0.5, p.size))
	for p: Dictionary in data.ghost_platforms:
		if p.solid:
			rects.append(p.rect)
	return rects


static func _rect_overlaps_body(rect: Rect2, p: Vector2, half: Vector2) -> bool:
	var body := Rect2(p - half, half * 2.0)
	var d := Maps.delta(rect.get_center(), body.get_center())
	var sum := rect.size * 0.5 + half
	return absf(d.x) < sum.x - 0.001 and absf(d.y) < sum.y - 0.001


func solid_at(point: Vector2) -> bool:
	var p := Maps.wrap_pos(point)
	for r: Rect2 in _dynamic_solid_rects():
		if r.has_point(p):
			return true
	return false


func blocked_dynamic(p: Vector2, half: Vector2) -> bool:
	for r: Rect2 in _dynamic_solid_rects():
		if _rect_overlaps_body(r, p, half):
			return true
	return false


## Resolves horizontal overlap against dynamic solid blocks. Returns clamped X or NAN if no hit.
func resolve_x_dynamic(p: Vector2, half: Vector2, vx: float) -> float:
	if vx == 0.0:
		return NAN
	var best_x := NAN
	for r: Rect2 in _dynamic_solid_rects():
		if not _rect_overlaps_body(r, p, half):
			continue
		if vx > 0.0:
			var cand := r.position.x - half.x
			if is_nan(best_x) or cand < best_x:
				best_x = cand
		else:
			var cand := r.end.x + half.x
			if is_nan(best_x) or cand > best_x:
				best_x = cand
	return best_x


## Resolves vertical ceiling hit against dynamic solid blocks. Returns clamped Y or NAN.
func resolve_up_dynamic(p: Vector2, half: Vector2) -> float:
	var best_y := NAN
	for r: Rect2 in _dynamic_solid_rects():
		if _rect_overlaps_body(r, p, half):
			var cand := r.end.y + half.y
			if is_nan(best_y) or cand > best_y:
				best_y = cand
	return best_y


## Resolves landing on top of dynamic solid blocks or one-way platforms. Returns clamped center Y or NAN.
func resolve_down_dynamic(p: Vector2, half: Vector2, prev_feet_y: float) -> float:
	var feet := p.y + half.y
	var best_y := NAN
	for r: Rect2 in _dynamic_solid_rects():
		var d_x := absf(Maps.delta(Vector2(r.get_center().x, 0), Vector2(p.x, 0)).x)
		if d_x >= r.size.x * 0.5 + half.x - 0.001:
			continue
		if prev_feet_y <= r.position.y + 4.0 and feet >= r.position.y - 0.01 and feet <= r.end.y:
			var cand := r.position.y - half.y
			if is_nan(best_y) or cand < best_y:
				best_y = cand
	for r: Rect2 in _dynamic_oneway_rects():
		var d_x := absf(Maps.delta(Vector2(r.get_center().x, 0), Vector2(p.x, 0)).x)
		if d_x >= r.size.x * 0.5 + half.x - 0.001:
			continue
		if prev_feet_y <= r.position.y + 8.0 and feet >= r.position.y - 0.01 and feet <= r.position.y + maxf(r.size.y, 18.0):
			var cand := r.position.y - half.y
			if is_nan(best_y) or cand < best_y:
				best_y = cand
	return best_y


func standing_on_dynamic(p: Vector2, half: Vector2) -> bool:
	var feet := p.y + half.y
	return not is_nan(resolve_down_dynamic(p + Vector2(0, 1.5), half, feet))


## Surface modifiers under the fighter's feet (HotCoals, Mud, LowGravity, Wind, Tornado).
func surface_modifiers(f: Dictionary) -> Dictionary:
	var mods := {
		"speed_mult": 1.0,
		"dash_mult": 1.0,
		"accel_override": -1.0,
		"gravity_mult": data.gravity_mult,
		"on_coals": false,
		"in_mud": false,
		"wind_force": Vector2.ZERO,
		"tornado_lift": 0.0,
	}
	var feet_rect := Rect2(f.pos.x - f.half.x, f.pos.y + f.half.y - 6.0, f.half.x * 2.0, 12.0)
	if f.grounded:
		for c: Dictionary in data.hot_coals:
			if c.rect.intersects(feet_rect):
				mods.on_coals = true
				mods.speed_mult = COALS_SPEED_MULT
				mods.accel_override = COALS_ACCEL
				f["wings_burn"] = COALS_BURN_TIME
				break
		for m: Dictionary in data.mud_zones:
			if m.rect.intersects(feet_rect):
				mods.in_mud = true
				mods.speed_mult *= MUD_SPEED_MULT
				mods.dash_mult *= MUD_DASH_MULT
				mods.accel_override = MUD_ACCEL
				break
	if data.wind.active and data.wind.blowing:
		mods.wind_force = data.wind.dir * data.wind.force * (0.45 if f.grounded else 1.0)
	for t: Dictionary in data.tornados:
		var trect := Rect2(t.pos.x - t.width * 0.5, t.pos.y - t.height, t.width, t.height)
		if trect.has_point(f.pos):
			mods.tornado_lift = TORNADO_LIFT
			break
	return mods


# =============================================================================
# Per-Tick Simulation Steps
# =============================================================================

## Step 1 (before fighter movement): advance platforms, carry riders/arrows, update blocks/timers.
func step_pre_motion(state: Dictionary, combat: Variant) -> void:
	_step_crack_respawns(state)
	_step_wind()
	_step_darkness()
	_step_switch_blocks(state, combat)
	_step_shift_blocks(state, combat)
	_step_moving_platforms(state)
	_step_loop_platforms(state)
	_step_rotate_platforms(state)
	_step_ghost_platforms(state)
	_step_proximity_blocks(state)
	_step_sensor_blocks(state, combat)
	_step_cataclysm_blocks(state)


## Step 2 (after fighter movement & combat): jump pads, cracked platforms, icicles,
## spikeballs, lanterns, fire pools, lava, tornados, orbs, moon glass.
func step_post_motion(state: Dictionary, runtime: Array, combat: Variant) -> void:
	_step_jump_pads(state, runtime)
	_step_cracked_platforms(state)
	_step_icicles(state, combat)
	_step_spikeballs(state, combat)
	_step_lanterns_and_fire(state, combat)
	_step_exploding_orbs(state, combat)
	_step_lava(state, combat)
	_step_tornados(state)
	_step_moon_glass_timers()
	_step_fighter_burn(state)


## Called per arrow tick in Combat to apply Wind, Tornado, LowGravity, MoonGlass,
## Lantern cutting, ExplodingOrb detonation, Icicle trigger, SwitchTrigger, Lava melt.
## Returns true if the arrow was consumed/bounced/handled specially.
func interact_arrow(a: Dictionary, dt: float, state: Dictionary, combat: Variant) -> bool:
	if a.stuck:
		# Lava burns dropped/stuck arrows
		if data.lava.active and a.pos.y >= data.lava.y - 4.0:
			a.spent = true
			return true
		return false

	# Wind & Tornado & LowGravity adjustments on flying arrows
	if data.wind.active and data.wind.blowing:
		a.vel += data.wind.dir * (data.wind.force * 0.65) * dt
	for t: Dictionary in data.tornados:
		var trect := Rect2(t.pos.x - t.width * 0.5, t.pos.y - t.height, t.width, t.height)
		if trect.has_point(a.pos):
			a.vel.y -= TORNADO_ARROW_LIFT * dt
			a.vel.x += sin(t.phase * 4.0) * 120.0 * dt
			a.angle = a.vel.angle()
			break

	# Lava burns flying arrows
	if data.lava.active and a.pos.y >= data.lava.y:
		a.stuck = true
		a.spent = true
		return true

	# Switch triggers
	for trig: Dictionary in data.switch_triggers:
		if trig.cooldown == 0 and Maps.delta(a.pos, trig.pos).length_squared() <= (trig.radius + 8.0) * (trig.radius + 8.0):
			trig.cooldown = 36
			trigger_switch()

	# Icicles released by arrow hit
	for ic: Dictionary in data.icicles:
		if ic.state == "hanging":
			var d := Maps.delta(a.pos, ic.pos)
			if absf(d.x) <= ic.half.x + 8.0 and absf(d.y) <= ic.half.y + 8.0:
				ic.state = "shaking"
				ic.timer = 4

	# Lanterns severed by arrow hit
	for lan: Dictionary in data.lanterns:
		if lan.state == "hanging":
			var d := Maps.delta(a.pos, lan.pos)
			var chain_hit: bool = absf(d.x) <= 10.0 and a.pos.y >= lan.anchor.y and a.pos.y <= lan.pos.y
			if d.length_squared() <= (lan.radius + 8.0) * (lan.radius + 8.0) or chain_hit:
				lan.state = "falling"
				lan.vy = 60.0
				lan.owner = a.owner

	# Exploding Orbs detonated by arrow hit
	for orb: Dictionary in data.exploding_orbs:
		if orb.alive and Maps.delta(a.pos, orb.pos).length_squared() <= (orb.radius + 8.0) * (orb.radius + 8.0):
			_detonate_orb(orb, a.owner, combat)
			a.stuck = true
			a.spent = true
			return true

	# MoonGlassBlock bounces or shatters arrows!
	var next_p := Maps.wrap_pos(a.pos + a.vel * dt)
	for blk: Dictionary in data.moon_glass:
		if not blk.intact:
			continue
		if blk.rect.has_point(next_p):
			blk.flash = 16
			if a.kind == "bomb" or a.kind == "drill":
				_shatter_moon_glass(blk, a.owner, combat)
				if a.kind == "bomb":
					a.stuck = true
					a.spent = true
				return a.kind == "bomb"
			# Reflect arrow off nearest face
			var c: Vector2 = blk.rect.get_center()
			var rel := next_p - c
			var nx := rel.x / maxf(1.0, blk.rect.size.x * 0.5)
			var ny := rel.y / maxf(1.0, blk.rect.size.y * 0.5)
			if absf(nx) > absf(ny):
				a.vel.x = -a.vel.x
			else:
				a.vel.y = -a.vel.y
			a.angle = a.vel.angle()
			a.owner = a.owner
			blk.hp -= 1
			events.append({"type": "clash", "pos": a.pos, "actor": a.owner,
					"target": a.owner, "kind": "normal", "dir": a.vel.normalized()})
			if blk.hp <= 0:
				_shatter_moon_glass(blk, a.owner, combat)
			return true

	return false


## Called when an explosion occurs anywhere in the arena.
func on_explosion(center: Vector2, radius: float, actor: int, combat: Variant) -> void:
	for p: Dictionary in data.cracked_platforms:
		if p.state != "dead" and Maps.delta(center, p.rect.get_center()).length() <= radius + p.rect.size.x * 0.5:
			p.state = "dead"
			p.timer = CRACK_RESPAWN_TICKS
			events.append({"type": "crack", "actor": -1, "pos": p.rect.get_center()})
	for ic: Dictionary in data.icicles:
		if ic.state == "hanging" and Maps.delta(center, ic.pos).length() <= radius + 40.0:
			ic.state = "falling"
			ic.vy = 180.0
	for blk: Dictionary in data.moon_glass:
		if blk.intact and Maps.delta(center, blk.rect.get_center()).length() <= radius + blk.rect.size.x * 0.5:
			_shatter_moon_glass(blk, actor, combat)
	for lan: Dictionary in data.lanterns:
		if lan.state == "hanging" and Maps.delta(center, lan.pos).length() <= radius + 24.0:
			lan.state = "falling"
			lan.vy = 100.0
			lan.owner = actor
	for sb: Dictionary in data.spikeballs:
		if sb.alive and Maps.delta(center, sb.pos).length() <= radius + sb.radius:
			sb.dir = -sb.dir
			sb.speed = minf(sb.speed * 1.4, SPIKE_SPIN_ADD * 2.5)
	for orb: Dictionary in data.exploding_orbs:
		if orb.alive and Maps.delta(center, orb.pos).length() <= radius + orb.radius:
			_detonate_orb(orb, actor, combat)


# =============================================================================
# Internal Gimmick Step Implementations
# =============================================================================

func _step_crack_respawns(state: Dictionary) -> void:
	if _crack_respawn.is_empty():
		return
	var restored := false
	for cell: Vector2i in _crack_respawn.keys():
		_crack_respawn[cell] -= 1
		if _crack_respawn[cell] > 0:
			continue
		var cell_rect := Rect2(Vector2(cell) * Maps.TILE, Vector2.ONE * Maps.TILE)
		var occupied := false
		for f: Dictionary in state.fighters:
			if f.alive and _rect_overlaps_body(cell_rect, f.pos, f.half):
				occupied = true
				break
		if occupied:
			_crack_respawn[cell] = 10
			continue
		_crack_respawn.erase(cell)
		if grid.restore(cell):
			restored = true
	if restored:
		state.broken = grid.broken
		state.platforms = grid.blocks


func _step_wind() -> void:
	if not data.wind.active:
		return
	data.wind.timer = (data.wind.timer + 1) % data.wind.cycle
	data.wind.blowing = data.wind.timer < data.wind.gust


func _step_darkness() -> void:
	if data.dark_timer > 0:
		data.dark_timer -= 1
		if data.dark_timer == 0:
			data.darkness = 0.0


func _step_switch_blocks(state: Dictionary, combat: Variant) -> void:
	for trig: Dictionary in data.switch_triggers:
		trig.cooldown = maxi(0, trig.cooldown - 1)
		if trig.cooldown == 0:
			for f: Dictionary in state.fighters:
				if f.alive and Maps.delta(f.pos, trig.pos).length() <= trig.radius + f.half.x:
					trig.cooldown = 48
					trigger_switch()
					break
	if data.switch_blocks.is_empty():
		return
	if data.switch_auto and data.switch_flash == 0:
		data.switch_timer -= 1
		if data.switch_timer <= 0:
			trigger_switch()
	if data.switch_flash > 0:
		data.switch_flash -= 1
		if data.switch_flash == 0:
			data.switch_active = "blue" if data.switch_active == "red" else "red"
			events.append({"type": "switch_toggle", "actor": -1,
					"pos": Vector2(Maps.WIDTH * 0.5, Maps.HEIGHT * 0.5),
					"active": data.switch_active})
			if data.switch_auto:
				data.switch_timer = SWITCH_AUTO_TICKS
			for blk: Dictionary in data.switch_blocks:
				blk.solid = blk.group == data.switch_active
				if blk.solid:
					_check_squish_rect(blk.rect, state, combat)


func _step_shift_blocks(state: Dictionary, combat: Variant) -> void:
	for blk: Dictionary in data.shift_blocks:
		blk.vel = Vector2.ZERO
		blk.shake = 0.0
		match blk.state:
			"waiting":
				blk.timer -= 1
				if blk.timer <= 0:
					blk.state = "shaking"
					blk.timer = SHIFT_SHAKE_TICKS
			"shaking":
				blk.timer -= 1
				blk.shake = 3.0 if (blk.timer / 3) % 2 == 0 else -3.0
				if blk.timer <= 0:
					blk.state = "moving"
			"moving":
				var dest: Vector2 = blk.target if blk.going else blk.home
				var diff: Vector2 = dest - blk.rect.position
				var step_len := SHIFT_SPEED * R.DT
				var move_vec: Vector2 = diff if diff.length() <= step_len else diff.normalized() * step_len
				blk.vel = move_vec / R.DT
				blk.rect = Rect2(blk.rect.position + move_vec, blk.rect.size)
				_push_and_squish(blk.rect, move_vec, state, combat)
				if blk.rect.position.distance_to(dest) < 0.5:
					blk.rect = Rect2(dest, blk.rect.size)
					blk.state = "post_move"
					blk.timer = SHIFT_POST_TICKS
					blk.going = not blk.going
			"post_move":
				blk.timer -= 1
				if blk.timer <= 0:
					blk.state = "waiting"
					blk.timer = blk.interval - SHIFT_SHAKE_TICKS - SHIFT_POST_TICKS


func _step_moving_platforms(state: Dictionary) -> void:
	for plat: Dictionary in data.moving_platforms:
		plat.delta = Vector2.ZERO
		plat.shake = 0.0
		match plat.state:
			"resting":
				plat.timer -= 1
				if plat.timer <= 0:
					plat.state = "shaking"
					plat.timer = MOVING_SHAKE_TICKS
			"shaking":
				plat.timer -= 1
				plat.shake = 2.0 if (plat.timer / 3) % 2 == 0 else -2.0
				if plat.timer <= 0:
					plat.state = "moving"
			"moving":
				var dest: Vector2 = plat.end if plat.going else plat.start
				var diff: Vector2 = dest - plat.pos
				var step_len := MOVING_SPEED * R.DT
				var mv: Vector2 = diff if diff.length() <= step_len else diff.normalized() * step_len
				var old_rect := Rect2(plat.pos, plat.size)
				plat.pos += mv
				plat.delta = mv
				_carry_riders(old_rect, mv, state)
				if plat.pos.distance_to(dest) < 0.5:
					plat.pos = dest
					plat.state = "resting"
					plat.timer = MOVING_REST_TICKS
					plat.going = not plat.going


func _step_loop_platforms(state: Dictionary) -> void:
	for plat: Dictionary in data.loop_platforms:
		var old_rect := Rect2(plat.pos.x, plat.pos.y + plat.sink, plat.size.x, plat.size.y)
		var rider_found := _has_rider(old_rect, state)
		plat.ridden = rider_found
		var old_sink: float = plat.sink
		if rider_found:
			plat.sink = minf(LOOP_MAX_SINK, plat.sink + LOOP_SINK_SPEED * R.DT)
		else:
			plat.sink = maxf(0.0, plat.sink - LOOP_RISE_SPEED * R.DT)
		var mv: Vector2 = plat.dir * LOOP_SPEED * R.DT
		plat.pos = Maps.wrap_pos(plat.pos + mv)
		var total_delta := mv + Vector2(0, plat.sink - old_sink)
		plat.delta = total_delta
		_carry_riders(old_rect, total_delta, state)


func _step_rotate_platforms(state: Dictionary) -> void:
	for center: Dictionary in data.rotate_centers:
		center.angle = fmod(center.angle + center.speed * R.DT, TAU)
	for plat: Dictionary in data.rotate_platforms:
		var center: Dictionary = data.rotate_centers[plat.center_id]
		var old_rect := Rect2(plat.pos - plat.size * 0.5, plat.size)
		var ang: float = center.angle + plat.offset_angle
		plat.angle = ang
		var next_pos: Vector2 = Maps.wrap_pos(center.center + Vector2(cos(ang), sin(ang)) * center.radius)
		var mv: Vector2 = Maps.delta(plat.pos, next_pos)
		plat.pos = next_pos
		plat.delta = mv
		_carry_riders(old_rect, mv, state)


func _step_ghost_platforms(state: Dictionary) -> void:
	var total := GHOST_SOLID_TICKS + GHOST_BLINK_TICKS + GHOST_GONE_TICKS
	for plat: Dictionary in data.ghost_platforms:
		var was_solid: bool = plat.solid
		plat.timer = (plat.timer + 1) % total
		_update_ghost_state(plat)
		if was_solid and not plat.solid:
			_drop_arrows_on_rect(plat.rect, state)


static func _update_ghost_state(plat: Dictionary) -> void:
	var t: int = plat.timer
	if t < GHOST_SOLID_TICKS:
		plat.solid = true
		plat.blinking = false
		plat.alpha = 1.0
	elif t < GHOST_SOLID_TICKS + GHOST_BLINK_TICKS:
		plat.solid = true
		plat.blinking = true
		plat.alpha = 0.85 if ((t / 6) % 2 == 0) else 0.35
	else:
		plat.solid = false
		plat.blinking = false
		plat.alpha = 0.14


func _step_proximity_blocks(state: Dictionary) -> void:
	for blk: Dictionary in data.proximity_blocks:
		var c: Vector2 = blk.rect.get_center()
		var nearest := INF
		for f: Dictionary in state.fighters:
			if f.alive:
				nearest = minf(nearest, Maps.delta(c, f.pos).length())
		if blk.solid and nearest < PROX_DISAPPEAR:
			blk.solid = false
			blk.alpha = 0.18
			_drop_arrows_on_rect(blk.rect, state)
		elif not blk.solid and nearest > PROX_REAPPEAR:
			blk.solid = true
			blk.alpha = 1.0


func _step_sensor_blocks(state: Dictionary, combat: Variant) -> void:
	for blk: Dictionary in data.sensor_blocks:
		blk.vel = Vector2.ZERO
		match blk.state:
			"armed":
				if _sensor_triggered(blk, state):
					blk.state = "closing"
			"closing":
				var diff: Vector2 = blk.target - blk.rect.position
				var step_len := SENSOR_SPEED * R.DT
				var mv := diff if diff.length() <= step_len else diff.normalized() * step_len
				blk.vel = mv / R.DT
				blk.rect = Rect2(blk.rect.position + mv, blk.rect.size)
				_push_and_squish(blk.rect, mv, state, combat)
				if blk.rect.position.distance_to(blk.target) < 0.5:
					blk.rect = Rect2(blk.target, blk.rect.size)
					blk.state = "holding"
					blk.timer = SENSOR_HOLD_TICKS
			"holding":
				blk.timer -= 1
				if blk.timer <= 0:
					blk.state = "returning"
			"returning":
				var diff: Vector2 = blk.home - blk.rect.position
				var step_len := SENSOR_RETURN_SPEED * R.DT
				var mv := diff if diff.length() <= step_len else diff.normalized() * step_len
				blk.rect = Rect2(blk.rect.position + mv, blk.rect.size)
				if blk.rect.position.distance_to(blk.home) < 0.5:
					blk.rect = Rect2(blk.home, blk.rect.size)
					blk.state = "armed"


func _sensor_triggered(blk: Dictionary, state: Dictionary) -> bool:
	var start: Vector2 = blk.rect.get_center()
	var dir: Vector2 = blk.beam_dir
	var length: float = blk.beam_range
	for f: Dictionary in state.fighters:
		if not f.alive:
			continue
		var rel := Maps.delta(start, f.pos)
		var along := rel.dot(dir)
		if along > 0.0 and along <= length:
			var perp := (rel - dir * along).length()
			if perp <= f.half.x + 10.0:
				return true
	for a: Dictionary in state.arrows:
		if a.stuck:
			continue
		var rel := Maps.delta(start, a.pos)
		var along := rel.dot(dir)
		if along > 0.0 and along <= length:
			var perp := (rel - dir * along).length()
			if perp <= 14.0:
				return true
	return false


func _step_cataclysm_blocks(state: Dictionary) -> void:
	for blk: Dictionary in data.cataclysm_blocks:
		match blk.state:
			"solid":
				blk.collapse_tick -= 1
				if blk.collapse_tick <= 0:
					blk.state = "shaking"
					blk.timer = CATACLYSM_SHAKE_TICKS
			"shaking":
				blk.timer -= 1
				blk.shake = 3.0 if (blk.timer / 3) % 2 == 0 else -3.0
				if blk.timer <= 0:
					blk.state = "falling"
					blk.vy = 40.0
					blk.shake = 0.0
					_drop_arrows_on_rect(blk.rect, state)
					events.append({"type": "crack", "actor": -1, "pos": blk.rect.get_center()})
			"falling":
				blk.vy = minf(blk.vy + CATACLYSM_GRAVITY * R.DT, 1200.0)
				blk.rect = Rect2(blk.rect.position + Vector2(0, blk.vy * R.DT), blk.rect.size)
				if blk.rect.position.y > Maps.HEIGHT + 60.0:
					blk.state = "gone"


func _step_jump_pads(state: Dictionary, runtime: Array) -> void:
	for pad: Dictionary in data.jump_pads:
		pad.anim = maxi(0, pad.anim - 1)
		pad.cooldown = maxi(0, pad.cooldown - 1)
		var prect := Rect2(pad.pos.x - pad.width * 0.5, pad.pos.y - pad.height, pad.width, pad.height)
		for f: Dictionary in state.fighters:
			if not f.alive:
				continue
			if not _rect_overlaps_body(prect, f.pos, f.half):
				continue
			var dir: Vector2 = pad.dir
			if dir.y < -0.5:
				f.vel.y = JUMP_PAD_VY
				f.grounded = false
			elif dir.y > 0.5:
				f.vel.y = -JUMP_PAD_VY * 0.8
			else:
				f.vel.x = dir.x * JUMP_PAD_VX
				f.vel.y = minf(f.vel.y, -420.0)
				f.grounded = false
			var m: Dictionary = runtime[f.id]
			m.air_dash = true
			m.jump_cut = false
			m.coyote = 0
			pad.anim = JUMP_PAD_ANIM
			if pad.cooldown == 0:
				pad.cooldown = 14
				events.append({"type": "boost", "actor": f.id, "pos": pad.pos, "dir": dir, "kind": "jump_pad"})
		# Launch dropped/stuck arrows and chests too!
		for a: Dictionary in state.arrows:
			if a.stuck and prect.grow(10.0).has_point(a.pos) and a.vel.y >= -50.0:
				a.vel = pad.dir * 620.0
				pad.anim = JUMP_PAD_ANIM
		for c: Dictionary in state.chests:
			if prect.grow(10.0).has_point(c.pos) and c.get("vy", 0.0) >= -50.0:
				c["vy"] = -620.0
				pad.anim = JUMP_PAD_ANIM


func _step_cracked_platforms(state: Dictionary) -> void:
	for plat: Dictionary in data.cracked_platforms:
		var active_rect := Rect2(plat.rect.position.x, plat.home_y + plat.shift, plat.rect.size.x, plat.rect.size.y)
		match plat.state:
			"intact":
				if _has_rider(active_rect, state):
					plat.state = "shaking"
					plat.timer = CRACK_SHAKE_TICKS
			"shaking":
				plat.shift = minf(CRACK_SHIFT_DIST, plat.shift + CRACK_SHIFT_SPEED * R.DT)
				plat.timer -= 1
				plat.shake = 2.5 if (plat.timer / 3) % 2 == 0 else -2.5
				if plat.timer <= 0:
					plat.state = "dead"
					plat.timer = CRACK_RESPAWN_TICKS
					plat.shake = 0.0
					_drop_arrows_on_rect(active_rect, state)
					events.append({"type": "crack", "actor": -1, "pos": active_rect.get_center()})
			"dead":
				plat.timer -= 1
				if plat.timer <= 0:
					var occupied := false
					for f: Dictionary in state.fighters:
						if f.alive and _rect_overlaps_body(plat.rect, f.pos, f.half):
							occupied = true
							break
					if occupied:
						plat.timer = 10
					else:
						plat.state = "intact"
						plat.shift = 0.0


func _step_icicles(state: Dictionary, combat: Variant) -> void:
	for ic: Dictionary in data.icicles:
		match ic.state:
			"hanging":
				for f: Dictionary in state.fighters:
					if not f.alive:
						continue
					var d := Maps.delta(ic.pos, f.pos)
					if absf(d.x) <= 44.0 and d.y > 0.0 and d.y <= 440.0 and grid.clear_line(ic.pos, f.pos):
						ic.state = "shaking"
						ic.timer = ICICLE_SHAKE_TICKS
						break
			"shaking":
				ic.timer -= 1
				ic.shake = 2.5 if (ic.timer / 2) % 2 == 0 else -2.5
				if ic.timer <= 0:
					ic.state = "falling"
					ic.vy = 140.0
					ic.shake = 0.0
					events.append({"type": "icicle_fall", "actor": -1, "pos": ic.pos})
			"falling":
				ic.vy = minf(ic.vy + ICICLE_GRAVITY * R.DT, ICICLE_MAX_FALL)
				var next_y: float = ic.pos.y + ic.vy * R.DT
				ic.pos.y = fposmod(next_y, Maps.HEIGHT)
				# Kill any fighter struck by falling icicle
				for f: Dictionary in state.fighters:
					if not f.alive:
						continue
					var d := Maps.delta(ic.pos, f.pos)
					if absf(d.x) <= ic.half.x + f.half.x - 2.0 and absf(d.y) <= ic.half.y + f.half.y - 4.0:
						if combat != null:
							combat.kill_hazard(f, "icicle", -1)
						ic.state = "broken"
						ic.timer = ICICLE_RESPAWN_TICKS
						events.append({"type": "crack", "actor": -1, "pos": ic.pos})
						break
				if ic.state == "falling" and grid.solid(ic.pos + Vector2(0, ic.half.y)):
					ic.state = "broken"
					ic.timer = ICICLE_RESPAWN_TICKS
					events.append({"type": "crack", "actor": -1, "pos": ic.pos})
			"broken":
				ic.timer -= 1
				if ic.timer <= 0:
					ic.pos = ic.home
					ic.vy = 0.0
					ic.state = "hanging"


func _step_spikeballs(state: Dictionary, combat: Variant) -> void:
	for sb: Dictionary in data.spikeballs:
		if not sb.alive:
			continue
		sb.angle = fmod(sb.angle + sb.speed * sb.dir, TAU)
		sb.pos = Maps.wrap_pos(sb.anchor + Vector2(cos(sb.angle), sin(sb.angle)) * sb.length)
		for f: Dictionary in state.fighters:
			if not f.alive:
				continue
			var d := Maps.delta(sb.pos, f.pos)
			if absf(d.x) <= sb.radius + f.half.x - 4.0 and absf(d.y) <= sb.radius + f.half.y - 4.0:
				if combat != null:
					combat.kill_hazard(f, "spikeball", -1)


func _step_lanterns_and_fire(state: Dictionary, combat: Variant) -> void:
	for lan: Dictionary in data.lanterns:
		if lan.state != "falling":
			continue
		lan.vy = minf(lan.vy + LANTERN_GRAVITY * R.DT, LANTERN_MAX_FALL)
		var next := Maps.wrap_pos(lan.pos + Vector2(0, lan.vy * R.DT))
		var hit_floor := grid.solid(next + Vector2(0, lan.radius)) or solid_at(next + Vector2(0, lan.radius))
		if not hit_floor:
			# Check one-way landing
			var kind := grid.kind(next + Vector2(0, lan.radius))
			if kind == Maps.ONEWAY and grid.kind(lan.pos + Vector2(0, lan.radius)) != Maps.ONEWAY:
				hit_floor = true
		lan.pos = next
		if hit_floor:
			lan.state = "out"
			var pool := {
				"pos": Vector2(lan.pos.x, floorf((lan.pos.y + lan.radius) / Maps.TILE) * Maps.TILE),
				"width": LANTERN_FIRE_WIDTH,
				"height": 28.0,
				"timer": LANTERN_FIRE_TICKS,
				"owner": lan.owner,
				"light_radius": 210.0,
			}
			data.fire_pools.append(pool)
			var actor: int = lan.owner if lan.owner >= 0 else 0
			events.append({"type": "explosion", "pos": lan.pos, "actor": actor, "kind": "bomb", "radius": 84.0})
			if combat != null:
				combat.trigger_explosion(lan.pos, lan.owner, "bomb", 84.0)

	for i in range(data.fire_pools.size() - 1, -1, -1):
		var pool: Dictionary = data.fire_pools[i]
		pool.timer -= 1
		if pool.timer <= 0:
			data.fire_pools.remove_at(i)
			continue
		var prect := Rect2(pool.pos.x - pool.width * 0.5, pool.pos.y - pool.height, pool.width, pool.height)
		# Burn any Bramble vine nodes caught in the lantern fire pool
		if state.has("brambles"):
			var brambles: Array = state.brambles
			for bi in range(brambles.size() - 1, -1, -1):
				var br: Dictionary = brambles[bi]
				if prect.grow(br.get("radius", 18.0)).has_point(br.pos):
					brambles.remove_at(bi)
		for f: Dictionary in state.fighters:
			if f.alive and _rect_overlaps_body(prect, f.pos, f.half):
				f["wings_burn"] = COALS_BURN_TIME
				if combat != null:
					combat.kill_hazard(f, "fire", pool.owner)


func _step_exploding_orbs(state: Dictionary, _combat: Variant) -> void:
	for orb: Dictionary in data.exploding_orbs:
		if orb.alive:
			orb.pulse = fmod(orb.pulse + R.DT * 4.5, TAU)


func _detonate_orb(orb: Dictionary, actor: int, combat: Variant) -> void:
	if not orb.alive:
		return
	orb.alive = false
	match orb.kind:
		"lava":
			trigger_lava(Maps.HEIGHT - LAVA_TIDE_HEIGHT)
			if combat != null:
				combat.trigger_explosion(orb.pos, actor, "bomb", ORB_BLAST_RADIUS * 0.75)
		"dark":
			set_darkness(0.88, 12 * R.HZ)
			if combat != null:
				combat.trigger_explosion(orb.pos, actor, "bomb", ORB_BLAST_RADIUS * 0.6)
		_:
			if combat != null:
				combat.trigger_explosion(orb.pos, actor, "bomb", ORB_BLAST_RADIUS)


func _shatter_moon_glass(blk: Dictionary, actor: int, combat: Variant) -> void:
	if not blk.intact:
		return
	blk.intact = false
	events.append({"type": "crack", "actor": -1, "pos": blk.rect.get_center()})
	if combat != null:
		combat.trigger_explosion(blk.rect.get_center(), actor, "bomb", 110.0)


func _step_lava(state: Dictionary, combat: Variant) -> void:
	var lava: Dictionary = data.lava
	var orbs: Dictionary = state.get("orbs", {})
	var orb_lava_active: bool = orbs.get("lava_phase", "idle") != "idle"
	var eff_lava_y: float = Maps.HEIGHT + 100.0
	if orb_lava_active:
		eff_lava_y = minf(eff_lava_y, float(orbs.get("lava_y", Maps.HEIGHT)))
	if lava.active:
		if lava.mode == "tide":
			if lava.pause > 0:
				lava.pause -= 1
			else:
				lava.y += float(lava.dir) * lava.speed * R.DT
				if lava.dir < 0 and lava.y <= lava.min_y:
					lava.y = lava.min_y
					lava.dir = 1
					lava.pause = 180
				elif lava.dir > 0 and lava.y >= lava.max_y:
					lava.y = lava.max_y
					lava.dir = -1
					lava.pause = 240
		elif lava.mode == "rising":
			lava.y = maxf(lava.min_y, lava.y - lava.speed * R.DT)
		eff_lava_y = minf(eff_lava_y, float(lava.y))

	if not lava.active and not orb_lava_active:
		return

	# Burn Bramble vines submerged by either arena Lava or B2 Lava Orb!
	if state.has("brambles"):
		var brambles: Array = state.brambles
		for bi in range(brambles.size() - 1, -1, -1):
			var br: Dictionary = brambles[bi]
			if br.pos.y + float(br.get("radius", 18.0)) >= eff_lava_y:
				brambles.remove_at(bi)

	if not lava.active:
		return

	# Melt ICE and CRACK tiles touched by lava!
	var melted := false
	var start_row := clampi(floori(lava.y / Maps.TILE), 0, Maps.ROWS - 1)
	for y in range(start_row, Maps.ROWS):
		for x in Maps.COLS:
			var tile := grid.cells[y * Maps.COLS + x]
			if tile == Maps.ICE or tile == Maps.CRACK:
				grid.cells[y * Maps.COLS + x] = 0
				melted = true
				events.append({"type": "crack", "actor": -1, "pos": (Vector2(x, y) + Vector2(0.5, 0.5)) * Maps.TILE})
	if melted:
		grid._index()
		state.platforms = grid.blocks

	# Kill fighters touching lava
	for f: Dictionary in state.fighters:
		if f.alive and f.pos.y + f.half.y >= lava.y + 4.0:
			f["wings_burn"] = COALS_BURN_TIME
			if combat != null:
				combat.kill_hazard(f, "lava", -1, true)


func _step_tornados(_state: Dictionary) -> void:
	for t: Dictionary in data.tornados:
		t.phase = fmod(t.phase + R.DT * 5.0, TAU)


func _step_moon_glass_timers() -> void:
	for blk: Dictionary in data.moon_glass:
		blk.flash = maxi(0, blk.flash - 1)


func _step_fighter_burn(state: Dictionary) -> void:
	for f: Dictionary in state.fighters:
		if f.has("wings_burn") and f.wings_burn > 0.0:
			f.wings_burn = maxf(0.0, f.wings_burn - R.DT)


# =============================================================================
# Riding, Pushing and Squish Helpers
# =============================================================================

func _has_rider(rect: Rect2, state: Dictionary) -> bool:
	for f: Dictionary in state.fighters:
		if not f.alive or not f.grounded:
			continue
		var feet_y: float = f.pos.y + f.half.y
		if absf(feet_y - rect.position.y) <= 6.0:
			var dx := absf(Maps.delta(Vector2(rect.get_center().x, 0), Vector2(f.pos.x, 0)).x)
			if dx < rect.size.x * 0.5 + f.half.x - 1.0:
				return true
	return false


func _carry_riders(old_rect: Rect2, mv: Vector2, state: Dictionary) -> void:
	if mv.is_zero_approx():
		return
	for f: Dictionary in state.fighters:
		if not f.alive or not f.grounded:
			continue
		var feet_y: float = f.pos.y + f.half.y
		if absf(feet_y - old_rect.position.y) <= 7.0:
			var dx := absf(Maps.delta(Vector2(old_rect.get_center().x, 0), Vector2(f.pos.x, 0)).x)
			if dx < old_rect.size.x * 0.5 + f.half.x - 1.0:
				var target_p := Maps.wrap_pos(f.pos + mv)
				if not grid.blocked(target_p, f.half) and not blocked_dynamic(target_p, f.half):
					f.pos = target_p
	for a: Dictionary in state.arrows:
		if a.stuck and a.vel == Vector2.ZERO and old_rect.grow(10.0).has_point(a.pos):
			a.pos = Maps.wrap_pos(a.pos + mv)
	for c: Dictionary in state.chests:
		if old_rect.grow(16.0).has_point(c.pos):
			c.pos = Maps.wrap_pos(c.pos + mv)


func _drop_arrows_on_rect(rect: Rect2, state: Dictionary) -> void:
	var area := rect.grow(10.0)
	for a: Dictionary in state.arrows:
		if a.stuck and a.vel == Vector2.ZERO and area.has_point(a.pos):
			a.vel = Vector2(0.0, 20.0)


func _push_and_squish(rect: Rect2, mv: Vector2, state: Dictionary, combat: Variant) -> void:
	for f: Dictionary in state.fighters:
		if not f.alive:
			continue
		if not _rect_overlaps_body(rect, f.pos, f.half):
			continue
		var pushed := Maps.wrap_pos(f.pos + mv)
		if mv.x > 0.0:
			pushed.x = rect.end.x + f.half.x
		elif mv.x < 0.0:
			pushed.x = rect.position.x - f.half.x
		elif mv.y > 0.0:
			pushed.y = rect.end.y + f.half.y
		elif mv.y < 0.0:
			pushed.y = rect.position.y - f.half.y
		pushed = Maps.wrap_pos(pushed)
		if grid.blocked(pushed, f.half):
			if combat != null:
				combat.kill_hazard(f, "squish", -1, true)
		else:
			f.pos = pushed


func _check_squish_rect(rect: Rect2, state: Dictionary, combat: Variant) -> void:
	for f: Dictionary in state.fighters:
		if f.alive and _rect_overlaps_body(rect, f.pos, f.half):
			if combat != null:
				combat.kill_hazard(f, "squish", -1, true)
			# If still alive (e.g. spawn protection / invulnerability), pop cleanly above the block
			if f.alive:
				var above := Maps.wrap_pos(Vector2(f.pos.x, rect.position.y - f.half.y))
				if not grid.blocked(above, f.half):
					f.pos = above
					f.vel.y = minf(f.vel.y, 0.0)
