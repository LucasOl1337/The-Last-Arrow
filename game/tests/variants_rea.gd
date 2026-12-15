extends SceneTree

## REA verification suite for all 89 MatchVariants (Modificadores),
## 7 categories, per-player handicap toggles, mutual exclusions, presets,
## and live simulation effects.

const Arena = preload("res://sim/arena.gd")
const Variants = preload("res://sim/variants.gd")
const R = preload("res://sim/rules.gd")

var checks := 0
var failures := 0


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(msg)


func _plain(v: Variant) -> bool:
	if v is Array:
		for el: Variant in v:
			if not _plain(el):
				return false
	if v is Dictionary:
		for k: Variant in v:
			if not k is String or not _plain(v[k]):
				return false
	return not (v is Object or v is StringName)


func _arena_with(vcfg: Dictionary, mode := "versus", map_id := "moss") -> Arena:
	var a := Arena.new()
	a.setup({"humans": 2, "bots": 0, "map": map_id, "mode": mode, "seed": 77, "variants": vcfg})
	for _i in R.COUNTDOWN:
		a.step([])
	for f: Dictionary in a.state.fighters:
		f.invuln = 0.0
		f.pos = Vector2(200 + f.id * 350, 768)
		f.vel = Vector2.ZERO
	return a


func _initialize() -> void:
	_catalog_and_categories()
	_toggles_exclusions_presets()
	_all_89_smoke_simulation()
	_gameplay_effects()
	print("Variantes REA: %d verificações, %d falhas." % [checks, failures])
	quit(1 if failures else 0)


func _catalog_and_categories() -> void:
	_check(Variants.CATALOG.size() == 89, "Catalog must have exactly 89 variants (got %d)" % Variants.CATALOG.size())
	_check(Variants.CATEGORIES.size() == 7, "Must have 7 variant categories")
	var seen := {}
	var cat_counts := {}
	for i in Variants.CATALOG.size():
		var item: Dictionary = Variants.CATALOG[i]
		_check(item.index == i + 1, "Variant index mismatch at %d" % i)
		_check(not seen.has(item.id), "Duplicate variant id: " + item.id)
		seen[item.id] = true
		_check(not str(item.name).is_empty() and not str(item.desc).is_empty(), "Missing PT-BR text: " + item.id)
		cat_counts[item.cat] = int(cat_counts.get(item.cat, 0)) + 1
	_check(cat_counts.get("rules", 0) == 7, "Rules category = 7")
	_check(cat_counts.get("treasure", 0) == 8, "Treasure category = 8")
	_check(cat_counts.get("arrows", 0) == 22, "Arrows category = 22")
	_check(cat_counts.get("archers", 0) == 21, "Archers category = 21")
	_check(cat_counts.get("curses", 0) == 3, "Curses category = 3")
	_check(cat_counts.get("arena", 0) == 7, "Arena category = 7")
	_check(cat_counts.get("items", 0) == 21, "Items category = 21")


func _toggles_exclusions_presets() -> void:
	var cfg := Variants.empty()
	_check(Variants.count_active(cfg) == 0, "Empty starts with 0 active")
	cfg = Variants.toggle_global(cfg, "NoArrows")
	_check(Variants.is_active(cfg, "NoArrows", 0) and Variants.is_active(cfg, "NoArrows", 1), "Global applies to all players")
	cfg = Variants.toggle_global(cfg, "MaxArrows")
	_check(not Variants.is_active(cfg, "NoArrows") and Variants.is_active(cfg, "MaxArrows"), "Mutual exclusion clears NoArrows")
	cfg = Variants.empty()
	cfg = Variants.toggle_player(cfg, "StartWithShields", 0)
	_check(Variants.is_active(cfg, "StartWithShields", 0) and not Variants.is_active(cfg, "StartWithShields", 1),
			"Per-player handicap applies only to P1")
	cfg = Variants.toggle_global(cfg, "StartWithShields")
	_check(Variants.is_global(cfg, "StartWithShields") and Variants.is_active(cfg, "StartWithShields", 1),
			"Global supersedes per-player")
	cfg = Variants.toggle_player(cfg, "StartWithShields", 1)
	_check(not Variants.is_global(cfg, "StartWithShields") and Variants.is_active(cfg, "StartWithShields", 0)
			and not Variants.is_active(cfg, "StartWithShields", 1), "Toggling player off splits global")
	for preset: Dictionary in Variants.PRESETS:
		var pcfg := Variants.apply_preset(preset.id, 1234)
		if preset.id in ["default", "clear"]:
			_check(Variants.count_active(pcfg) == 0, "Preset %s clears variants" % preset.id)
		else:
			_check(Variants.count_active(pcfg) >= 5, "Preset %s activates variants" % preset.id)
	var t1 := Variants.apply_preset("tournament_1v1")
	_check(Variants.is_global(t1, "NoAutobalance") and Variants.is_global(t1, "SymmetricalTreasure"), "Tournament 1v1 rules")
	var t2 := Variants.apply_preset("tournament_2v2")
	_check(Variants.is_global(t2, "TeamRevive") and Variants.is_global(t2, "SymmetricalTreasure"), "Tournament 2v2 rules")


func _all_89_smoke_simulation() -> void:
	for item: Dictionary in Variants.CATALOG:
		var vcfg := Variants.toggle_global(Variants.empty(), item.id)
		var a := Arena.new()
		a.setup({"humans": 0, "bots": 2, "map": "moss", "mode": "versus", "seed": 100 + item.index, "variants": vcfg})
		for _t in 180:
			a.step([])
		_check(a.state.variants_count == 1 and item.id in a.state.variants_active,
				"Variant active in state: " + item.id)
		_check(_plain(a.state), "Plain state with variant: " + item.id)


func _gameplay_effects() -> void:
	# Ammo & Quiver variants
	var a := _arena_with({"NoArrows": true})
	_check(a.state.fighters[0].ammo.is_empty(), "NoArrows starts with 0 ammo")
	a = _arena_with({"SingleArrow": true})
	_check(a.state.fighters[0].ammo.size() == 1, "SingleArrow starts with 1 ammo")
	a = _arena_with({"MaxArrows": true})
	_check(a.state.fighters[0].ammo.size() == 6, "MaxArrows starts with 6 ammo")
	a = _arena_with({"SmallQuivers": true, "MaxArrows": true})
	_check(a.state.fighters[0].ammo.size() == 3, "SmallQuivers caps quiver to 3")
	a = _arena_with({"NoQuivers": true, "MaxArrows": true})
	_check(a.state.fighters[0].ammo.size() == 1, "NoQuivers caps quiver to 1")

	# RegeneratingArrows
	a = _arena_with({"NoArrows": true, "RegeneratingArrows": true})
	for _i in 185:
		a.step([{}, {}])
	_check(a.state.fighters[0].ammo.size() == 1, "RegeneratingArrows generates 1 arrow after 1.5s")

	# StartWithShields + RegeneratingShields
	a = _arena_with({"StartWithShields": true, "RegeneratingShields": true})
	_check(a.state.fighters[0].shield, "StartWithShields grants shield")
	a.state.fighters[0].shield = false
	for _i in 485:
		a.step([{}, {}])
	_check(a.state.fighters[0].shield, "RegeneratingShields restores shield after 4.0s")

	# SpeedBoots vs Normal vs Encumbrance
	var base := _arena_with({})
	var boots := _arena_with({"StartWithSpeedBoots": true})
	var enc := _arena_with({"Encumbrance": true, "MaxArrows": true})
	for _i in 25:
		base.step([{"move": Vector2.RIGHT}, {}])
		boots.step([{"move": Vector2.RIGHT}, {}])
		enc.step([{"move": Vector2.RIGHT}, {}])
	_check(boots.state.fighters[0].vel.x > base.state.fighters[0].vel.x * 1.25, "SpeedBoots increases run speed by +40%")
	_check(enc.state.fighters[0].vel.x < base.state.fighters[0].vel.x * 0.8, "Encumbrance slows full-quiver archer")

	# DoubleJumping & Wings
	a = _arena_with({"DoubleJumping": true})
	a.step([{"jump": true, "jump_held": true}, {}])
	for _i in 15:
		a.step([{"jump_held": false}, {}])
	a.step([{"jump": true, "jump_held": true}, {}])
	_check(a.state.fighters[0].vel.y < -700.0, "DoubleJumping grants second mid-air jump")

	a = _arena_with({"StartWithWings": true})
	a.state.fighters[0].pos = Vector2(200, 400)
	a.state.fighters[0].grounded = false
	a.state.fighters[0].vel = Vector2(0, 300)
	a.step([{"jump": true, "jump_held": true}, {}])
	_check(a.state.fighters[0].vel.y < 0.0, "StartWithWings allows mid-air flap")

	# NoDodging, SuperDodging, ClumsyArchers
	a = _arena_with({"NoDodging": true})
	a.step([{"dash": true, "move": Vector2.RIGHT}, {}])
	_check(a.state.fighters[0].action != "dash", "NoDodging disables dash")

	a = _arena_with({"SuperDodging": true})
	a.step([{"dash": true, "move": Vector2.RIGHT}, {}])
	_check(a.state.fighters[0].vel.x > R.HEROES.mizu.dash * 1.5, "SuperDodging boosts dash speed 1.8x")

	a = _arena_with({"ClumsyArchers": true})
	a.step([{"dash": true, "move": Vector2.RIGHT}, {}])
	_check(a.state.fighters[0].ammo.size() == 2 and a.state.arrows.size() == 1, "ClumsyArchers drops 1 arrow on dash")

	# Curses: CursedBows & CursedDodges
	a = _arena_with({"NoArrows": true, "CursedBows": true})
	a.step([{"shoot": true}, {}])
	_check(not a.state.fighters[0].alive, "CursedBows kills archer firing empty quiver")

	a = _arena_with({"CursedDodges": true})
	a.step([{"dash": true, "move": Vector2.RIGHT}, {}])
	for _i in R.DASH + 5:
		a.step([{}, {}])
	_check(not a.state.fighters[0].alive, "CursedDodges kills archer after fruitless dodge")

	# ExplodingCorpses & ReturnAsGhosts (3 players so round stays active after 1 death)
	a = Arena.new()
	a.setup({"humans": 3, "bots": 0, "map": "moss", "mode": "versus", "seed": 78, "variants": {"ExplodingCorpses": true}})
	for _i in R.COUNTDOWN:
		a.step([])
	a._combat._kill(a.state.fighters[0], 1, "arrow")
	var exploded := false
	for _i in 95:
		a.step([{}, {}, {}])
		for e: Dictionary in a.events:
			if e.type == "explosion" and e.kind == "corpse_bomb":
				exploded = true
	_check(exploded, "ExplodingCorpses detonates fallen body")

	a = Arena.new()
	a.setup({"humans": 3, "bots": 0, "map": "moss", "mode": "versus", "seed": 79, "variants": {"ReturnAsGhosts": true}})
	for _i in R.COUNTDOWN:
		a.step([])
	a._combat._kill(a.state.fighters[0], 1, "arrow")
	for _i in 90:
		a.step([{"move": Vector2.RIGHT}, {}, {}])
	_check(a.state.ghosts.size() >= 1 and a.state.ghosts[0].owner == 0, "ReturnAsGhosts spawns PlayerGhost")

	# Special arrows: AntiGravityArrows, StartWithToyArrows, StartWithLaserArrows
	a = _arena_with({"AntiGravityArrows": true})
	a.state.fighters[0].pos = Vector2(150, 768)
	a.state.fighters[0].vel = Vector2.ZERO
	a.state.fighters[1].pos = Vector2(150, 220)
	a.step([{"shoot": true, "shoot_held": false, "aim": Vector2.RIGHT}, {}])
	for _i in 35:
		a.step([{}, {}])
	_check(not a.state.arrows.is_empty() and not a.state.arrows[0].stuck and absf(a.state.arrows[0].vel.y) < 0.01,
			"AntiGravityArrows fly with zero gravity")

	a = _arena_with({"StartWithToyArrows": true})
	a.state.fighters[1].pos = Vector2(280, 768)
	a.step([{"shoot": true, "shoot_held": false, "aim": Vector2.RIGHT}, {}])
	for _i in 15:
		a.step([{}, {}])
	_check(a.state.fighters[1].alive, "StartWithToyArrows is non-lethal")

	# Arena variants: SuddenDeath, NoTimeLimit, AlwaysLava, AlwaysDark, SlowTime, GunnStyle, FreeAiming
	a = _arena_with({"SuddenDeath": true})
	a.step([{}, {}])
	_check(R.curtain(a.state.mode, a.state.phase, a.state.remaining) > 0.0, "SuddenDeath activates curtain immediately")

	a = _arena_with({"NoTimeLimit": true})
	var rem0: float = a.state.remaining
	for _i in 30:
		a.step([{}, {}])
	_check(is_equal_approx(a.state.remaining, rem0), "NoTimeLimit freezes round timer")

	a = _arena_with({"AlwaysLava": true, "AlwaysDark": true, "SlowTime": true, "GunnStyle": true, "FreeAiming": true})
	_check(a.state.darkness and is_equal_approx(a.state.time_rate, 0.5) and a.state.lava_y > 0.0,
			"AlwaysDark, SlowTime, AlwaysLava flags active")
	_check(a.state.fighters[0].hp == 2, "GunnStyle grants 2 HP")
	a.step([{"directional": true}, {}])
	_check(not a.state.fighters[0].directional, "FreeAiming overrides directional 8-way snap")

	# Item ban filters
	var bans := Variants.empty()
	for ban_id: String in Variants.BAN_ITEM_MAP.values():
		bans = Variants.toggle_global(bans, ban_id)
	var filtered := Variants.allowed_loot(bans, Variants.ALL_LOOT)
	_check(filtered.is_empty(), "All 19 ban filters remove all items from chest pool")
