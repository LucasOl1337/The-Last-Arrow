extends Node

const Arena := preload("res://sim/arena.gd")
const Rules := preload("res://sim/rules.gd")
const Menu := preload("res://ui/menu.gd")
const Preferences := preload("res://ui/preferences.gd")
const Landscape := preload("res://render/landscape.gd")
const Framing := preload("res://render/framing.gd")
const SwarmArt := preload("res://render/swarm_art.gd")
const Cast := preload("res://render/cast.gd")
const Effects := preload("res://render/effects.gd")
const Curtain := preload("res://render/curtain.gd")
const Replay := preload("res://render/replay.gd")
const PixelScreen := preload("res://render/pixel_screen.gd")
const Hud := preload("res://ui/hud.gd")
const Players := preload("res://controls/players.gd")
const Mixer := preload("res://audio/mixer.gd")
const Duel := preload("res://net/duel.gd")
const DevMode := preload("res://dev/dev_mode.gd")
const ImpactController := preload("res://dev/impact/impact_controller.gd")
const ImpactFx := preload("res://dev/impact/impact_fx.gd")
const ImpactAudio := preload("res://dev/impact/impact_audio.gd")
const NEUTRAL := {"cancel":true}
const END_HOLD := 1.05
const DEV_PAD_DEBOUNCE_MS := 220
enum { LOCAL = -1, HOST, GUEST }

var level := Landscape.new()
var swarm_art := SwarmArt.new()
var cast := Cast.new()
var effects := Effects.new()
var impact_fx := ImpactFx.new()
var curtain := Curtain.new()
var hud := Hud.new()
var menu := Menu.new()
var audio := Mixer.new()
var impact_audio := ImpactAudio.new()
var impact := ImpactController.new()
var field := Node2D.new()
var framing := Framing.new()
var arena := Arena.new()
var players := Players.new()
var replay := Replay.new()
var duel := Duel.new()
var mode := "home"
var role := LOCAL
var state: Dictionary = {}
var active_config: Dictionary = {}
## What _update_mouse last asked of the system cursor (tests read these).
var cursor_shown := false
var cursor_aim := false

var _quitting := false
var _focused := true
var _end_time := 0.0
var _elapsed := 0.0
var _hitstop := 0
var _last_count := 0
var _remote_origin: Dictionary = {}
var _remote_elapsed := 0.0
var _remote_interval := 1.0 / 30.0
var _smoke := false
var _demo := false
var _was_full := false
var _applied_layout := ""
var _applied_pad := ""
var _known_pads: Array = []
var dev_active := false
var _world: SubViewport
var _dev_pad_held := {}
var _dev_pad_last_ms := {}


func _wants_uhd() -> bool:
	if dev_active:
		return true
	var map_id: String = active_config.get("map", "")
	return map_id == "eclipse" or map_id in DevMode.Maps.ECLIPSE


func _fit_world() -> void:
	# Keep the same 1600×900 coordinate space, including when switching monitors.
	var output: Vector2i = get_viewport().size
	var target := PixelScreen.world_resolution(output, _wants_uhd())
	if _world.size != target:
		_world.size = target


func _ready() -> void:
	get_tree().auto_accept_quit = false
	_world = PixelScreen.make(self, PixelScreen.OUTPUT, false)
	get_viewport().size_changed.connect(_fit_world)
	_world.add_child(field)
	# The curtain covers the whole arena, under the HUD's own canvas.
	for layer in [level, swarm_art, cast, effects, impact_fx, curtain]:
		field.add_child(layer)
	curtain.closing.connect(audio.play.bind("curtain"))
	var interface := PixelScreen.make(self, PixelScreen.UI, true)
	interface.add_child(hud)
	interface.add_child(menu)
	add_child(audio)
	add_child(impact_audio)
	field.hide()
	hud.hide()
	menu.server_port = Duel.PORT
	menu.command.connect(_command)
	duel.started.connect(_start)
	duel.received.connect(_receive)
	duel.ended.connect(_disconnected)
	Input.joy_connection_changed.connect(_pad_changed)
	var args := OS.get_cmdline_user_args()
	_smoke = "--smoke" in args
	_demo = "--demo" in args or _smoke
	if _smoke:
		set_process_input(false)
	if not _demo:
		menu.prefs = Preferences.read()
		if "--loopback" not in args:
			menu.address = Duel.preferred_peer()
	menu.configure("--combo" in args, "ps" if "--pad=ps" in args else "xbox")
	_known_pads = menu.devices()
	_apply_preferences(false)
	if _demo:
		var options := Menu.DEFAULT_MATCH.duplicate(true)
		options.merge({"humans":0, "bots":4, "seed":42, "target":3}, true)
		for arg in args:
			if arg.begins_with("--map=") and arg.substr(6) in Menu.MAPS:
				options.map = arg.substr(6)
			if arg.begins_with("--mode=") and arg.substr(7) in Menu.Protocol.MODES:
				options.mode = arg.substr(7)
			if arg.begins_with("--seed="):
				options.seed = int(arg.substr(7))
		_start(options)
	elif "--dev" in args:
		menu._dev_setup()
		for arg in args:
			if arg.begins_with("--dev-map=") and arg.substr(10) in DevMode.MAP_MODES:
				menu.dev_opts = DevMode.select(menu.dev_opts, "map_mode", arg.substr(10))
			elif arg.begins_with("--dev-pipe=") and arg.substr(11) in DevMode.KNIGHT_PIPELINES:
				menu.config.characters[0] = arg.substr(11)
			elif arg.begins_with("--dev-sfx=") and arg.substr(10) in DevMode.SFX_KITS:
				menu.dev_opts = DevMode.select(menu.dev_opts, "sfx_kit", arg.substr(10))
				audio.set_dev_sfx_kit(menu.dev_opts.sfx_kit)
			elif arg == "--dev-impact":
				menu.dev_opts.impact_proto = true
		if "--dev-play" in args:
			var options := menu.config.duplicate(true)
			options.seed = 42
			_start(options)


func _quit() -> void:
	if _quitting:
		return
	_quitting = true
	players.stop_rumble()
	process_mode = Node.PROCESS_MODE_DISABLED
	duel.close()
	audio.shutdown()
	impact_audio.shutdown()
	# Give the mixer time to release active streams before stopping the engine.
	await get_tree().create_timer(.35, true, false, true).timeout
	get_tree().quit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and is_node_ready():
		_quit()
	if what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_focused = true
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_focused = false
		_dev_pad_held.clear()
		if is_node_ready() and menu.visible:
			menu._stop_repeat()
			if menu.pad_check.visible:
				menu.pad_check.blur()
		if is_node_ready() and mode == "playing" and not menu.visible and not _demo:
			_pause()


func _exit_tree() -> void:
	DevMode.unload()
	duel.close()


func _pad_changed(_device: int, connected: bool) -> void:
	_known_pads = menu.devices()
	if mode == "playing" and not _demo:
		players.sync_devices(_known_pads)
		var pads: Array = players.current_distribution().pads
		if active_config.has("pads"):
			active_config["pads"] = pads.duplicate()
		if not pads.is_empty() and pads[0] >= 0:
			menu.primary_pad = pads[0]
		if not connected and players.lost_slot() >= 0:
			if not menu.visible:
				_pause()
			if menu.page == "pause":
				var seat := 2 if role == GUEST else players.lost_slot() + 1
				menu.status = "Controle de P%d desconectado." % seat
		elif connected and menu.page == "pause" and players.current_distribution().missing == 0:
			menu.status = ""
		menu.queue_redraw()
		_show_bindings()
	_update_mouse()


func _poll_pads() -> void:
	var live: Array = menu.devices()
	if live == _known_pads:
		return
	var previous := _known_pads
	_known_pads = live.duplicate()
	var changed := false
	for id in previous:
		if id not in live:
			changed = true
			if mode == "playing" and not _demo:
				players.sync_devices(live)
			menu._pad_changed(id, false)
			_pad_changed(id, false)
	for id in live:
		if id not in previous:
			changed = true
			if mode == "playing" and not _demo:
				players.sync_devices(live)
			menu._pad_changed(id, true)
			_pad_changed(id, true)
	if not changed:
		if mode == "playing" and not _demo:
			players.sync_devices(live)
		menu._refresh_pads()
		_show_bindings()
		_update_mouse()


func _apply_preferences(save := true) -> void:
	if save and not _demo:
		Preferences.store(menu.prefs)
	audio.apply(menu.prefs)
	impact_audio.apply(menu.prefs)
	hud.names = menu.prefs.names
	hud.muted = menu.prefs.muted
	effects.motion = menu.prefs.motion
	impact_fx.motion = menu.prefs.motion
	curtain.motion = menu.prefs.motion
	if not menu.prefs.motion:
		field.position = framing.view.origin
	if DisplayServer.get_name() != "headless":
		var fullscreen: bool = menu.combo or menu.prefs.fullscreen
		if _was_full != fullscreen:
			_was_full = fullscreen
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if _was_full else DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if menu.prefs.vsync else DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0 if menu.prefs.vsync else 240
	if _applied_layout != menu.prefs.layout or _applied_pad != menu.prefs.pad_layout:
		_applied_layout = menu.prefs.layout
		_applied_pad = menu.prefs.pad_layout
		if mode == "playing":
			players.set_layout(_applied_layout, _applied_pad)
	_show_bindings()
	_update_mouse()
	menu.queue_redraw()


func _show_bindings() -> void:
	hud.families.clear()
	var seats: Array = players.current_distribution().pads
	for id: int in seats:
		hud.families.append(menu.family(id) if id >= 0 else "")
	menu.seats = [-1] + seats if role == GUEST else seats
	if menu.page in ["test_pad", "guide"]:
		menu._refresh_pads()
	hud.triggers = menu.prefs.pad_layout == "triggers"
	hud.pad_family = menu.pad_family if menu.using_pad else ""


func _update_mouse() -> void:
	var aim := mode == "playing" and not menu.visible and players.uses_mouse()
	var show_cursor := (menu.visible and not menu.using_pad and not menu.combo) or aim
	cursor_shown = show_cursor
	cursor_aim = aim
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if show_cursor else Input.MOUSE_MODE_HIDDEN
	Input.set_default_cursor_shape(Input.CURSOR_CROSS if aim else Input.CURSOR_ARROW)


func _input(event: InputEvent) -> void:
	if not _focused or _quitting:
		return
	var key: bool = event is InputEventKey and event.pressed and not event.echo
	var pad: bool = event is InputEventJoypadButton and event.pressed and not event.is_echo()
	if event is InputEventJoypadButton and not event.pressed:
		_dev_pad_held.erase("%d:%d" % [event.device, event.button_index])
	if menu.combo and (event is InputEventKey or event is InputEventMouse):
		return
	if key and event.keycode == KEY_F11:
		menu.prefs.fullscreen = not menu.prefs.fullscreen
		_apply_preferences()
		return
	if key and event.keycode == KEY_F10:
		menu.prefs.muted = not menu.prefs.muted
		_apply_preferences()
		return
	if menu.visible:
		var was_pad := menu.using_pad
		menu.handle_event(event)
		if was_pad != menu.using_pad:
			_update_mouse()
		return
	if pad and mode == "playing" and active_config.humans > 0 and players.pad_slot(event.device) < 0 \
			and (menu.combo or event.device in menu.devices()):
		return
	if pad:
		menu.use_pad(event.device)
	elif key and not menu.combo:
		menu.using_pad = false
	var back: bool = (key and event.keycode == KEY_ESCAPE) or (pad and event.button_index == JOY_BUTTON_START)
	if mode == "replay":
		if pad or key:
			hud.pad_family = menu.pad_family if menu.using_pad else ""
			hud.queue_redraw()
		if back or (pad and event.button_index == JOY_BUTTON_B) or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT):
			_show_result()
		elif (key and event.keycode == KEY_SPACE) or (pad and event.button_index == JOY_BUTTON_A) or (event is InputEventMouseButton and event.pressed):
			hud.paused_replay = not hud.paused_replay
			hud.queue_redraw()
		return
	if mode != "playing":
		return
	if back:
		_pause()
		return
	if dev_active and _try_dev_shortcut(event, key, pad):
		return
	var had_mouse := players.uses_mouse()
	players.handle_event(event)
	if had_mouse != players.uses_mouse():
		_update_mouse()


func _command(action: String) -> void:
	if action.begins_with("sfx_preview:"):
		audio.play(action.substr(12))
		return
	match action:
		"accept", "navigate": audio.play(action)
		"preferences": _apply_preferences()
		"dev_visuals": _apply_dev_visuals()
		"dev_sfx":
			audio.set_dev_sfx_kit(menu.dev_opts.get("sfx_kit", "atual") if menu.dev_mode else "atual")
			if dev_active:
				_apply_dev_visuals()
		"exit": _quit()
		"start":
			var config := menu.config.duplicate(true)
			config.seed = randi()
			_start(config)
		"host", "join": _connect_room(action)
		"cancel_network":
			_home()
			menu.open("lan")
		"continue":
			if players.current_distribution().missing > 0:
				menu.status = "Reconecte o controle para continuar."
				menu.queue_redraw()
				return
			menu.hide()
			players.reset()
			audio.set_quiet(false)
		"home": _home()
		"again":
			if role == LOCAL:
				var config := active_config.duplicate(true)
				if config.has("pads"):
					config["pads"] = players.current_distribution().pads
				if state.mode == "campaign":
					config.stage = 1 if state.cleared else state.round
				config.seed = randi()
				_start(config)
			else:
				menu.status = "Esperando a revanche do outro jogador."
				menu.queue_redraw()
				duel.vote_rematch()
		"replay":
			if replay.available():
				_show_bindings()
				mode = "replay"
				menu.hide()
				replay.start()
				_elapsed = 0.0
				hud.reset()
				cast.reset()
				curtain.reset()
				effects.reset(state.map)
				impact.reset()
				impact_fx.reset()
				audio.set_quiet(false)
				hud.show()
				_advance_replay(0.0)
	_update_mouse()


func _home() -> void:
	duel.close()
	players.reset()
	role = LOCAL
	mode = "home"
	if dev_active:
		DevMode.unload()
	dev_active = false
	active_config = {}
	_dev_pad_held.clear()
	_dev_pad_last_ms.clear()
	_fit_world()
	_demo = false
	level.set_dev_override([], false)
	cast.dev_opts = {}
	hud.dev_opts = {}
	hud.dev_banner = ""
	hud.dev_hints = ""
	_remote_origin = {}
	state = {}
	framing.reset()
	cast.reset()
	curtain.reset()
	impact.enabled = false
	impact.reset()
	impact_fx.enabled = false
	impact_fx.reset()
	hud.reset()
	replay.reset()
	audio.set_dev_sfx_kit("atual")
	audio.set_quiet(true)
	field.hide()
	hud.hide()
	menu.in_duel = false
	menu.open("title")
	_update_mouse()


func _start(options: Dictionary) -> void:
	active_config = options.duplicate(true)
	dev_active = menu.dev_mode and role == LOCAL
	if dev_active:
		active_config.map = DevMode.level_id(menu.dev_opts.map_mode)
		menu.dev_opts.picks = menu.config.characters.duplicate()
		active_config.characters = menu.dev_opts.picks.map(DevMode.base_hero)
	_fit_world()
	arena.setup(active_config)
	state = arena.state
	_remote_origin = {}
	_remote_elapsed = 0.0
	_remote_interval = 1.0 / 30.0
	_elapsed = 0.0
	_hitstop = 0
	_last_count = 0
	_end_time = 0.0
	replay.reset()
	cast.reset()
	curtain.reset()
	effects.reset(state.map)
	impact.reset()
	impact_fx.reset()
	level.arrange(state.map)
	hud.reset()
	_apply_dev_visuals()
	hud.local_id = role
	hud.show()
	menu.in_duel = role != LOCAL
	menu.hide()
	framing.reset()
	field.transform = Transform2D.IDENTITY
	field.show()
	var bound_pads: Array = [] if role != LOCAL else options.get("pads", [])
	players.setup(1 if role != LOCAL else options.humans, menu.prefs.layout, menu.primary_pad,
			menu.combo, menu.prefs.pad_layout, menu.devices(), bound_pads)
	players.set_mouse_active(not menu.using_pad)
	_show_bindings()
	mode = "playing"
	audio.set_quiet(false)
	_update_mouse()
	_draw_world(state, 0.0)


func _pause() -> void:
	players.stop_rumble()
	players.reset()
	if role == GUEST:
		duel.send_input(NEUTRAL)
	if mode == "playing":
		menu.open("pause")
		audio.set_quiet(true)
		_update_mouse()


func _show_result() -> void:
	var was_replay := mode == "replay"
	mode = "result"
	menu.match_state = state
	menu.can_replay = replay.available()
	menu.open("result")
	if was_replay:
		cast.reset()
		curtain.reset()
		effects.reset(state.map)
		impact.reset()
		impact_fx.reset()
		hud.reset()
		_draw_world(state, 0.0)
	else:
		impact.reset()
		impact_fx.reset()
		field.transform = Transform2D.IDENTITY
	hud.hide()
	audio.set_quiet(true)
	_update_mouse()


func _connect_room(action: String) -> void:
	duel.close()
	role = HOST if action == "host" else GUEST
	var cfg := menu.config.duplicate(true)
	cfg.seed = randi()
	var bind_ip := "127.0.0.1" if "--loopback" in OS.get_cmdline_user_args() else "*"
	var err := duel.host(cfg, bind_ip) if role == HOST else duel.join(menu.address)
	if err != OK:
		_disconnected("Não foi possível abrir a sala. Confira o IP e a porta UDP.")
		return
	var hint := "Conectando a " + menu.address + "…"
	if role == HOST:
		var ips := Duel.room_ips(IP.get_local_addresses(), menu.address)
		hint = "Aguardando outro jogador no IP da rede local."
		if not ips.is_empty():
			hint = "Endereços da sala     " + "   /   ".join(ips.slice(0, 3))
		if bind_ip == "127.0.0.1":
			hint = "Teste local em 127.0.0.1"
	menu.open("waiting", hint)


func _disconnected(reason: String) -> void:
	_home()
	menu.open("lan", reason)


func _receive(next: Dictionary, events: Array) -> void:
	if role != GUEST or mode != "playing":
		return
	_remote_origin = _display_state()
	_remote_interval = clampf((next.tick - state.tick) * Rules.DT, Rules.DT, .075)
	_remote_elapsed = 0.0
	state = next
	_consume(events)


func _display_state() -> Dictionary:
	if role != GUEST or _remote_origin.is_empty() or state.phase != "playing":
		return state
	return Replay.blend(_remote_origin, state, _remote_elapsed / _remote_interval, true)


func _physics_process(_dt: float) -> void:
	if role != LOCAL:
		duel.poll()
	if mode != "playing" or (menu.visible and role == LOCAL):
		return
	if _hitstop > 0:
		_hitstop -= 1
		return
	var mouse := framing.to_world(get_viewport().get_mouse_position()) if players.uses_mouse() else Vector2.INF
	if role == GUEST:
		var input: Dictionary = NEUTRAL if menu.visible else players.sample([state.fighters[1]], mouse)[0]
		duel.send_input(input)
		return
	for i in (72 if _smoke else 1):
		var inputs: Array = [NEUTRAL] if menu.visible else players.sample(state.fighters, mouse)
		if role == HOST:
			inputs.append(duel.remote_input())
		arena.step(inputs)
		if role == HOST:
			duel.publish(state, arena.events)
			if mode != "playing":
				return
		_consume(arena.events)
		if mode != "playing":
			return
		if _smoke and state.tick >= 180000:
			push_error("Partida de verificação não terminou.")
			get_tree().quit(2)
			return


func _consume(events: Array) -> void:
	# Arena advances the cycle at the round boundary. Reflect that deal in
	# the selector before applying visuals; it must not restart the round.
	if dev_active and state.map != active_config.map:
		menu.dev_opts = DevMode.select(menu.dev_opts, "map_mode", state.map)
		_apply_dev_visuals()
	replay.record(state, events)
	if state.mode == "campaign" and state.phase == "roundover" and not events.is_empty():
		menu.unlock(state.round + 1, state.hardcore)
	if not _smoke:
		_play_events(events, state)
		if not events.is_empty() and menu.prefs.rumble and not menu.visible and _focused:
			players.feedback(events, role)
		if state.phase == "countdown":
			var count := ceili(state.remaining * 3.0 / (Rules.COUNTDOWN * Rules.DT))
			if _last_count != count:
				audio.play("count", 1.0 + .09 * (3 - count))
				_last_count = count
		elif _last_count:
			_last_count = 0
			audio.play("start")
		if role == LOCAL and menu.prefs.motion:
			for event in events:
				if event.type == "kill":
					_hitstop = 7
				elif event.type == "mob_down":
					_hitstop = maxi(_hitstop, 7 if event.kind == "queen" else 2)
				elif event.type in ["clash", "catch"]:
					_hitstop = maxi(3, _hitstop)
	if state.phase == "matchover":
		menu.hide()
		mode = "ending"
		_end_time = END_HOLD
		if _smoke:
			print("TLA_SMOKE ", JSON.stringify({"map":state.map, "mode":state.mode, "winner":state.winner, "rounds":state.round, "ticks":state.tick, "replay":replay.available()}))
			get_tree().quit(0 if replay.available() else 2)


func _impact_enabled() -> bool:
	return dev_active and bool(menu.dev_opts.get("impact_proto", false))


func _play_events(events: Array, view: Dictionary) -> void:
	var base_events := events
	var perfect_catches: Array = []
	if _impact_enabled():
		var fb := impact.observe(events, view, menu.prefs.motion, mode != "replay")
		if not fb.fx.is_empty():
			impact_fx.record(fb.fx)
		if not fb.audio.is_empty():
			impact_audio.play_packet(fb.audio)
		perfect_catches = fb.perfect_catch_actors
		if fb.unarmed_victory:
			hud.impact_unarmed_win = true
			hud.impact_unarmed_cause = fb.unarmed_cause
		base_events = impact.filter_base_events(events, fb.suppress_base)
	# A telegraphed attack can start on an otherwise silent simulation tick.
	if not base_events.is_empty() or view.get("mode") == "campaign":
		audio.record(base_events, view)
	if events.is_empty():
		return
	effects.record(events)
	hud.record(events)
	for actor: int in perfect_catches:
		hud.set_perfect_catch(actor)


func _process(dt: float) -> void:
	if not _smoke:
		_poll_pads()
	if mode in ["home", "result"] or (menu.visible and role == LOCAL):
		return
	dt = minf(.1, dt)
	if mode == "replay":
		if not hud.paused_replay:
			_advance_replay(dt)
		return
	if mode == "ending":
		_end_time -= dt
		if _end_time <= 0.0:
			_show_result()
			return
	_remote_elapsed += dt
	_draw_world(_display_state(), dt)


func _apply_dev_visuals() -> void:
	if not dev_active:
		audio.set_dev_sfx_kit("atual")
		level.set_dev_override([], false)
		cast.dev_opts = {}
		hud.dev_opts = {}
		hud.dev_banner = ""
		hud.dev_hints = ""
		impact.enabled = false
		impact.reset()
		impact_fx.enabled = false
		impact_fx.reset()
		hud.impact_unarmed_win = false
		hud.impact_unarmed_cause = ""
		return
	var opts: Dictionary = menu.dev_opts
	audio.set_dev_sfx_kit(opts.get("sfx_kit", "atual"))
	var id := DevMode.level_id(opts.map_mode)
	var changed: bool = active_config.map != id
	if changed:
		if arena.switch_dev_level(id, true):
			# Manual jumps have no round boundary to separate replay frames.
			replay.reset()
			players.reset()
		active_config.map = state.map
		_hitstop = 0
		framing.reset()
		cast.reset()
		curtain.reset()
		effects.reset(state.level)
		impact.reset()
		impact_fx.reset()
		hud.reset()
	var want_impact: bool = bool(opts.get("impact_proto", false))
	var impact_changed: bool = impact.enabled != want_impact
	impact.enabled = want_impact
	impact_fx.enabled = want_impact
	if not want_impact:
		impact.reset()
		impact_fx.reset()
		hud.impact_unarmed_win = false
		hud.impact_unarmed_cause = ""
	if opts.map_mode == "nanobanana":
		level.set_dev_override(DevMode.map_layers(opts), true)
	else:
		level.set_dev_override([], false)
	var costume_changed: bool = cast.dev_opts.get("picks", []) != opts.picks
	if costume_changed:
		cast.reset()
	cast.dev_opts = opts.duplicate(true)
	hud.dev_opts = cast.dev_opts
	if opts.show_banner:
		hud.dev_banner = "MODO DEV  ·  " + DevMode.MAP_LABELS[opts.map_mode] + "  ·  " + DevMode.sfx_label(opts.get("sfx_kit", "atual")) + ("  ·  Impacto ON" if want_impact else "")
		hud.dev_hints = DevMode.hints(menu.using_pad) + ("" if menu.using_pad else " · [6] Impacto")
	else:
		hud.dev_banner = ""
		hud.dev_hints = ""
	if changed or costume_changed or impact_changed:
		# While paused there is no process tick to refresh the field behind the menu.
		_draw_world(state, 0.0)
	cast.queue_redraw()
	hud.queue_redraw()


## Guards gamepad Dev shortcuts against duplicate pressed events, switch bounce
## (e.g. DualSense R3 chatter), and multi-device echoes so one press advances
## strictly one step. Direct unit calls to `_handle_dev_shortcut` stay deterministic.
func _try_dev_shortcut(event: InputEvent, key: bool, pad: bool) -> bool:
	if pad and event is InputEventJoypadButton and event.button_index in [
			JOY_BUTTON_LEFT_STICK, JOY_BUTTON_RIGHT_STICK, JOY_BUTTON_BACK]:
		var btn_key := "%d:%d" % [event.device, event.button_index]
		if _dev_pad_held.has(btn_key):
			return true
		_dev_pad_held[btn_key] = true
		var now := Time.get_ticks_msec()
		var debounce_key := btn_key if event.button_index == JOY_BUTTON_LEFT_STICK else str(event.button_index)
		if now - int(_dev_pad_last_ms.get(debounce_key, -10000)) < DEV_PAD_DEBOUNCE_MS:
			return true
		_dev_pad_last_ms[debounce_key] = now
	return _handle_dev_shortcut(event, key, pad)


func _handle_dev_shortcut(event: InputEvent, key: bool, pad: bool) -> bool:
	var changed := false
	if key:
		match event.keycode:
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
				var index: int = event.keycode - KEY_1
				if index < DevMode.Maps.ECLIPSE.size():
					menu.dev_opts = DevMode.select(menu.dev_opts, "map_mode", DevMode.Maps.ECLIPSE[index])
					changed = true
			KEY_N, KEY_O, KEY_Z:
				var choice := "nanobanana" if event.keycode == KEY_N else "atual"
				if event.keycode == KEY_Z:
					choice = DevMode.Maps.ECLIPSE[5] if DevMode.Maps.ECLIPSE.size() > 5 else DevMode.Maps.ECLIPSE[-1]
				menu.dev_opts = DevMode.select(menu.dev_opts, "map_mode", choice)
				changed = true
			KEY_TAB:
				return _next_dev_pick(0)

			KEY_6:
				var next_impact := not bool(menu.dev_opts.get("impact_proto", false))
				menu.dev_opts.impact_proto = next_impact
				audio.play("navigate")
				if dev_active:
					_apply_dev_visuals()
					hud.notify_player("Protótipo Impacto: " + ("Ligado" if next_impact else "Desligado"))
				return true
			KEY_7:
				menu.dev_opts.show_banner = not menu.dev_opts.get("show_banner", true)
				changed = true
			KEY_8, KEY_9:
				return _cycle_dev_sfx(1 if event.keycode == KEY_8 else -1)
	elif pad:
		if event.button_index == JOY_BUTTON_LEFT_STICK:
			return _next_dev_pick(maxi(0, players.pad_slot(event.device)))
		elif event.button_index == JOY_BUTTON_RIGHT_STICK:
			menu.dev_opts = DevMode.cycle(menu.dev_opts, "map_mode", 1)
			changed = true
		elif event.button_index == JOY_BUTTON_BACK:
			return _cycle_dev_sfx(1)
	if changed:

		audio.play("navigate")
		if dev_active:
			_apply_dev_visuals()
			if not menu.dev_opts.show_banner:
				hud.notify_player(DevMode.MAP_LABELS[menu.dev_opts.map_mode])
	return changed


func _next_dev_pick(slot: int) -> bool:
	if slot >= active_config.humans:
		return false
	var roster := DevMode.DEV_ROSTER
	var pick: String = roster[(roster.find(menu.dev_opts.picks[slot]) + 1) % roster.size()]
	var hero := DevMode.base_hero(pick)
	menu.config.characters[slot] = pick
	menu.dev_opts.picks[slot] = pick
	active_config.characters[slot] = hero
	arena.switch_dev_hero(slot, hero)
	replay.reset()
	_apply_dev_visuals()
	hud.notify_player(DevMode.label(pick))
	audio.play("navigate")
	return true


func _cycle_dev_sfx(step: int) -> bool:
	menu.dev_opts = DevMode.cycle(menu.dev_opts, "sfx_kit", step)
	var kit: String = menu.dev_opts.get("sfx_kit", "atual")
	audio.set_dev_sfx_kit(kit)
	_apply_dev_visuals()
	hud.notify_player("SFX · " + DevMode.sfx_label(kit))
	audio.play("accept")
	return true

func _advance_replay(dt: float) -> void:
	var frame := replay.advance(dt)
	hud.replay = frame.progress
	_play_events(frame.events, frame.state)
	_draw_world(frame.state, dt * Replay.RATE)
	if frame.finished:
		_show_result()


func _draw_world(view: Dictionary, dt: float) -> void:
	var visual_dt := dt
	var render_view := view
	var impact_transform := Transform2D.IDENTITY
	if _impact_enabled() and mode != "replay":
		var frame := impact.advance(dt, mode == "playing" and _hitstop > 0, view, menu.prefs.motion)
		visual_dt = frame.visual_dt
		impact_transform = frame.transform
		render_view = impact.present_state(view, visual_dt)
	_elapsed += visual_dt
	# Arenas with several layouts deal a new one each round.
	level.arrange(render_view.get("level", render_view.map), render_view.get("broken", 0))
	level.set_flow_time(_elapsed if menu.prefs.motion else 0.0)
	swarm_art.motion = menu.prefs.motion
	swarm_art.present(render_view, _elapsed)
	cast.present(render_view, _elapsed)
	curtain.present(render_view, _elapsed)
	# The pixel grid has no zoom by default; Impacto adds subtle anchored zoom only after fatal elimination.
	var base_transform := framing.follow(render_view, 1 if role == GUEST else 0, false, menu.prefs.motion, visual_dt)
	field.transform = impact_transform if impact_transform != Transform2D.IDENTITY else base_transform
	field.position += effects.present(render_view, _elapsed, visual_dt)
	impact_fx.present(visual_dt)
	hud.view = framing.view
	hud.present(view, dt)
