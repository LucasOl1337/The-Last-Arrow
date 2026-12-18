extends SceneTree

## Verifies isolated Modo Dev, Cavaleiro Negro combat rules (Bruiser profile,
## Varredura Colossal melee reach, Fúria do Berserker 3 s armor + crossbow lock
## + 1 s post-fury crossbow lock with melee unlocked), and real-time map/knight
## switching without altering the official Versus/Co-op roster.
const Arena := preload("res://sim/arena.gd")
const Maps := preload("res://sim/maps.gd")
const R := preload("res://sim/rules.gd")
const DevMode := preload("res://dev/dev_mode.gd")
const Main := preload("res://main.gd")

var checks := 0
var failures := 0


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FALHA: ", msg)


func _initialize() -> void:
	_test_roster_isolation()
	_test_dev_assets_present()
	_test_itachi_astra()
	_test_itachi_neon()
	_test_itachi_opus_identity()
	_test_itachi_opus_tsukuyomi()
	_test_mizu_claude()
	_test_animation_anti_teleport()
	_test_eclipse_rotation()
	_test_eclipse_switch()
	_test_first_contact()
	_test_knight_berserk_and_armor()
	await _test_modo_dev_flow()
	print("Modo Dev: %d verificações, %d falhas." % [checks, failures])
	quit(0 if failures == 0 else 1)


func _test_roster_isolation() -> void:
	_check(R.ROSTER == ["mizu", "storm"], "Elenco oficial preservado sem knight, itachi nem sol")
	_check(DevMode.DEV_ROSTER == ["mizu", "mizu_claude", "storm", "itachi_astra", "itachi_neon", "itachi_opus", "guts_gpt_opus", "guts_gpt_gem", "guts_grokimg_opus", "guts_grokimg_gem", "guts_grokvid_opus", "guts_grokvid_gem", "guts_nb3_gem", "guts_3d_gem", "guts_spritegen", "guts_vid2spr", "guts_dotomata", "guts_3d2d", "sol"] and "knight" not in DevMode.DEV_ROSTER, "Elenco Dev com os 8 novos competidores do benchmark Guts + base")
	_check("itachi_opus" not in R.ROSTER and "itachi_opus" not in DevMode.KNIGHT_PIPELINES and DevMode.base_hero("itachi_opus") == "itachi_opus", "Itachi · Opus 5.5 isolado no Modo Dev")
	for removed: String in ["kaisa", "guts_rig2d", "guts", "vyra", "ferro", "breu", "regente"]:
		_check(removed not in DevMode.DEV_ROSTER and removed not in DevMode.KNIGHT_PIPELINES, "Removido do jogo: " + removed)
	for id in DevMode.KNIGHT_PIPELINES:
		_check(id in DevMode.DEV_ROSTER and DevMode.base_hero(id) == "knight", id)
	var m: Dictionary = R.HEROES.mizu
	var s: Dictionary = R.HEROES.storm
	var k: Dictionary = R.HEROES.knight
	_check(k.run > s.run and k.run < m.run, "Cavaleiro Negro é Bruiser (run entre Storm e Mizu)")
	_check(k.dash > s.dash and k.dash < m.dash, "Dash do Cavaleiro Negro entre Storm e Mizu")
	_check(k.reach > s.reach and k.reach > m.reach, "Varredura Colossal tem maior alcance de melee")


func _test_dev_assets_present() -> void:
	var uhd := Vector2i(3840, 2160)
	_check(Main.PixelScreen.world_resolution(uhd, true) == uhd, "Arena Dev usa os pixels da TV 4K")
	_check(Main.PixelScreen.world_resolution(uhd, false) == Main.PixelScreen.OUTPUT, "Grade oficial preservada")
	_check(Main.PixelScreen.world_resolution(Vector2i(3840, 1080), true) == Main.PixelScreen.OUTPUT, "Sem 4K forçado em janela baixa")
	var opts := DevMode.default_options()
	_check(opts.map_mode == "eclipse_1" and opts.knight_pipeline == "guts_gpt_opus", "Muralhas e Guts · GPT [Opus] por padrão")
	_check(DevMode.MAP_MODES == ["eclipse_1", "eclipse_3", "eclipse_4", "eclipse_5", "zenite_1", "zenite_2", "nanobanana", "atual", "ice"], "Seletor curado com Cidade do Eclipse (6 fases) e mapas de gelo")
	_check(Maps.ECLIPSE == ["eclipse_1", "eclipse_3", "eclipse_4", "eclipse_5", "zenite_1", "zenite_2"], "Cidade do Eclipse unificada com 6 fases")
	_check(DevMode.KNIGHT_PIPELINES == ["guts_gpt_opus", "guts_gpt_gem", "guts_grokimg_opus", "guts_grokimg_gem", "guts_grokvid_opus", "guts_grokvid_gem", "guts_nb3_gem", "guts_3d_gem", "guts_spritegen", "guts_vid2spr", "guts_dotomata", "guts_3d2d"], "12 pipelines HD 2x do Cavaleiro (8 do benchmark + 4 anteriores)")
	for hd_pipe: String in DevMode.KNIGHT_HD2X:
		_check(DevMode.knight_density({"knight_pipeline": hd_pipe}) == 2.0, "Densidade HD 2.0x igual Mizu: " + hd_pipe)
	for mm: String in DevMode.MAP_MODES:
		var layers := DevMode.map_layers({"map_mode": mm})
		if mm == "nanobanana":
			_check(layers.size() == 2 and layers[0].get_width() > 1920 and layers[1].get_width() == 1920, "Camadas de Nano Banana")
		else:
			_check(layers.is_empty(), "Landscape desenha diretamente: " + mm)
	for pipe: String in DevMode.KNIGHT_PIPELINES:
		opts = DevMode.select(opts, "knight_pipeline", pipe)
		var tex := DevMode.knight_texture(opts)
		var clips := DevMode.knight_clips(opts)
		_check(tex != null and tex.get_width() > 256, "Folha carregada: " + pipe)
		_check(DevMode.portrait(opts).get_size() == Vector2(640, 640), "Retrato de " + pipe)
		for req in ["idle", "walk", "jump", "fall", "crouch", "land", "wall", "air_dash", "ult_air_dash", "air_melee", "ult_air_melee", "dash", "melee", "death", "ult_idle", "ult_walk", "ult_melee", "ult_fall", "ult_jump", "ult_land", "ult_dash", "ult_crouch", "ult_wall", "aim", "shoot", "aim_up", "aim_high", "aim_low", "aim_down", "shoot_up", "shoot_high", "shoot_low", "shoot_down"]:
			tex = DevMode.knight_texture(opts, req)
			_check(clips.has(req) and clips[req].size() >= 4, "Clipe %s em %s" % [req, pipe])
			for frame in clips[req]:
				_check(frame.size() == 6 and frame[0] >= 0 and frame[1] >= 0 and frame[2] > 0 and frame[3] > 0 and frame[0] + frame[2] <= tex.get_width() and frame[1] + frame[3] <= tex.get_height(), "Recorte %s/%s" % [pipe, req])
		var review := Main.Menu.Comparison.new()
		review.open(pipe, "mizu")
		for key in review.ACTIONS:
			review.clip = key
			var frames := review.frames(pipe)
			if frames.is_empty():
				continue
			var density := DevMode.knight_density(opts, key)
			var bounds := Main.Menu.Comparison._bounds(frames, density)
			for frame: Array in frames:
				var rect := Rect2(-frame[4] / density, -frame[5] / density, frame[2] / density, frame[3] / density)
				_check(bounds.encloses(rect), "Fora do cartão: %s/%s" % [pipe, key])
		var steps := 12 if pipe in DevMode.KNIGHT_HD2X else 8
		_check(clips.walk.size() >= steps and clips.ult_walk.size() >= steps, "Passada (%d+): %s" % [steps, pipe])
		if pipe in DevMode.KNIGHT_HD2X:
			_check(clips.idle.size() >= 6 and clips.ult_idle.size() >= 6, "Idle 6+: " + pipe)
			_check(clips.melee.size() >= 6 and clips.air_melee.size() >= 6 and clips.ult_melee.size() >= 6, "Melee 6+: " + pipe)
			_check(clips.shoot.size() >= 6 and clips.jump.size() >= 6 and clips.fall.size() >= 6 and clips.crouch.size() >= 6 and clips.dash.size() >= 6 and clips.death.size() >= 6, "Mínimo 6+ quadros: " + pipe)
		var f := {"hero":"knight", "berserk":1.0}
		for action: String in ["jump", "fall", "land", "crouch", "wall", "dash"]:
			_check(Main.Cast._pose(f, action, 0.0, false, clips) == clips["ult_" + action][0], "Fúria: " + action)
		for prefix in ["", "ult_"]:
			f.berserk = 0.0 if prefix == "" else 1.0
			for action in ["dash", "melee"]:
				for in_air in [true, false]:
					f.grounded = not in_air
					var key: String = prefix + ("air_" if in_air else "") + action
					var seq: Array = clips[key]
					for j in seq.size():
						var pose := Main.Cast._pose(f, action, (j + .5) / seq.size(), false, clips)
						_check(pose == seq[j], "%s: adaptação %s/%d" % [pipe, key, j])
	# Sol (Eclipse Dourado · Castanho-Âmbar Quente) isolado em game/dev/sol/ com 16 clipes (básicos + crouch_walk + dash direcional).
	var sol_tex := DevMode.sol_texture()
	var sol_clips := DevMode.sol_clips()
	var sol_port := DevMode.sol_portrait()
	_check(sol_tex != null and sol_tex.get_width() >= 256 and sol_tex.get_height() >= 256, "Atlas do Sol carregado")
	_check(sol_port != null and sol_port.get_size() == Vector2(384, 225), "Retrato do Sol 384×225")
	_check(Main.Cast.ACCENTS.get("sol") == Color("f2c94c") and Main.Cast.DASH_TINTS.get("sol") == Color("f2c94c"), "Acento e rastro dourados do Sol")
	var sol_expected := {
		"idle": 4, "walk": 6, "jump": 3, "fall": 2, "crouch": 2, "crouch_walk": 4, "wall": 2,
		"aim": 4, "shoot": 4, "dash": 4, "dash_up": 4, "dash_diag_up": 4, "dash_diag_down": 4,
		"dash_down": 4, "melee": 4, "death": 4,
	}
	for clip_name: String in sol_expected:
		_check(sol_clips.has(clip_name) and sol_clips[clip_name].size() == sol_expected[clip_name], "Clipe Sol %s (%d quadros)" % [clip_name, sol_expected[clip_name]])
		for fr: Array in sol_clips[clip_name]:
			_check(fr.size() == 6 and fr[0] >= 0 and fr[1] >= 0 and fr[2] > 0 and fr[3] > 0 and fr[0] + fr[2] <= sol_tex.get_width() and fr[1] + fr[3] <= sol_tex.get_height() / 2, "Recorte Sol/%s dentro da metade superior" % clip_name)
	var fs := {"hero": "sol", "aim": Vector2.RIGHT, "vel": Vector2(455.0, 0.0), "facing": 1, "grounded": true}
	var fs_still := {"hero": "sol", "aim": Vector2.RIGHT, "vel": Vector2.ZERO, "facing": 1, "grounded": true}
	_check(Main.Cast._pose(fs, "idle", 0.0, false, sol_clips) == sol_clips.idle[0], "Sol idle[0]")
	_check(Main.Cast._pose(fs, "idle", 0.4, false, sol_clips) == sol_clips.idle[2], "Sol idle anima")
	_check(Main.Cast._pose(fs, "run", 0.0, false, sol_clips) == sol_clips.walk[0], "Sol run usa walk[0]")
	_check(Main.Cast._pose(fs, "run", 0.15, false, sol_clips) in sol_clips.walk, "Sol run anima walk")
	_check(Main.Cast._pose(fs, "jump", 0.0, false, sol_clips) == sol_clips.jump[0], "Sol jump[0]")
	_check(Main.Cast._pose(fs, "fall", 0.0, false, sol_clips) == sol_clips.fall[0], "Sol fall[0]")
	_check(Main.Cast._pose(fs_still, "crouch", 0.0, false, sol_clips) == sol_clips.crouch[0], "Sol crouch parado usa crouch[0]")
	_check(Main.Cast._pose(fs, "crouch", 0.15, false, sol_clips) in sol_clips.crouch_walk, "Sol andando agachado usa crouch_walk")
	_check(Main.Cast._pose(fs, "wall", 0.0, false, sol_clips) == sol_clips.wall[0], "Sol wall[0]")
	_check(Main.Cast._pose(fs, "aim", 0.0, false, sol_clips) == sol_clips.aim[0], "Sol aim[0]")
	_check(Main.Cast._pose(fs, "aim", 0.5, false, sol_clips) == sol_clips.aim[3], "Sol aim termina no quadro 3")
	_check(Main.Cast._pose(fs, "shoot", 0.5, false, sol_clips) == sol_clips.shoot[2], "Sol shoot anima")
	_check(Main.Cast._pose(fs, "dash", 0.5, false, sol_clips) == sol_clips.dash[2], "Sol dash lateral anima")
	var fs_up := {"hero": "sol", "aim": Vector2.UP, "vel": Vector2(0.0, -455.0), "facing": 1, "grounded": false}
	var fs_down := {"hero": "sol", "aim": Vector2.DOWN, "vel": Vector2(0.0, 455.0), "facing": 1, "grounded": false}
	var fs_dup := {"hero": "sol", "aim": Vector2(1.0, -1.0).normalized(), "vel": Vector2(320.0, -320.0), "facing": 1, "grounded": false}
	var fs_ddown := {"hero": "sol", "aim": Vector2(1.0, 1.0).normalized(), "vel": Vector2(320.0, 320.0), "facing": 1, "grounded": false}
	_check(Main.Cast._pose(fs_up, "dash", 0.5, false, sol_clips) in sol_clips.dash_up, "Sol dash para cima usa dash_up")
	_check(Main.Cast._pose(fs_down, "dash", 0.5, false, sol_clips) in sol_clips.dash_down, "Sol dash para baixo usa dash_down")
	_check(Main.Cast._pose(fs_dup, "dash", 0.5, false, sol_clips) in sol_clips.dash_diag_up, "Sol dash diagonal cima usa dash_diag_up")
	_check(Main.Cast._pose(fs_ddown, "dash", 0.5, false, sol_clips) in sol_clips.dash_diag_down, "Sol dash diagonal baixo usa dash_diag_down")
	_check(Main.Cast.dash_angle(fs_up, false) == 0.0 and Main.Cast.dash_angle(fs_down, false) == 0.0, "Sol com dash direcional não gira o sprite")
	_check(Main.Cast._pose(fs, "melee", 0.5, false, sol_clips) == sol_clips.melee[2], "Sol melee anima")
	_check(Main.Cast._pose(fs, "death", 0.9, false, sol_clips) == sol_clips.death[3], "Sol death termina no chão")
	_check(Main.Cast._pose(fs, "ult", 0.5, false, sol_clips) in sol_clips.aim, "Sol ult faz fallback limpo para aim")
	# Itachi · Neon isolado em game/dev/itachi_neon/ com 23 clipes HD 2.0x + retrato + SFX próprios.
	var it_tex := DevMode.itachi_neon_texture()
	var it_clips := DevMode.itachi_neon_clips()
	var it_port := DevMode.itachi_neon_portrait()
	_check(it_tex != null and it_tex.get_width() >= 256 and it_tex.get_height() >= 256, "Atlas do Itachi · Neon carregado")
	_check(it_port != null and it_port.get_size() == Vector2(384, 225), "Retrato do Itachi · Neon 384×225")
	_check(DevMode.label("itachi_neon") == "Itachi · Neon" and DevMode.base_hero("itachi_neon") == "itachi_neon", "Identidade independente do Itachi · Neon")
	_check("itachi_neon" not in DevMode.KNIGHT_PIPELINES, "Itachi · Neon não herda KNIGHT_PIPELINES")
	_check(Main.Cast.ACCENTS.get("itachi_neon") == Color("e63946") and Main.Cast.DASH_TINTS.get("itachi_neon") == Color("c9182b"), "Paleta carmesim própria do Itachi · Neon")
	_check(Main.Menu.HERO["itachi_neon"][0] == "Itachi · Neon" and Main.Menu.HERO["itachi_neon"][1] == "Tsukuyomi · Corvos", "Card com Ultimate própria Tsukuyomi · Corvos")
	var it_expected := {
		"idle": 8, "walk": 8, "jump": 4, "fall": 4, "land": 4, "crouch": 4, "wall": 4,
		"dash": 4, "air_dash": 4, "melee": 4, "air_melee": 4, "death": 4,
		"aim": 4, "shoot": 4, "aim_high": 4, "shoot_high": 4, "aim_up": 4, "shoot_up": 4,
		"aim_low": 4, "shoot_low": 4, "aim_down": 4, "shoot_down": 4, "ult": 8,
	}
	for clip_name: String in it_expected:
		_check(it_clips.has(clip_name) and it_clips[clip_name].size() == it_expected[clip_name], "Clipe Itachi Neon %s (%d quadros)" % [clip_name, it_expected[clip_name]])
		for fr: Array in it_clips[clip_name]:
			_check(fr.size() == 6 and fr[0] >= 0 and fr[1] >= 0 and fr[2] > 0 and fr[3] > 0 and fr[0] + fr[2] <= it_tex.get_width() and fr[1] + fr[3] <= it_tex.get_height() / 2, "Recorte Itachi Neon/%s dentro da metade superior" % clip_name)
	var fi := {"hero": "itachi_neon", "aim": Vector2.RIGHT, "vel": Vector2(450.0, 0.0), "facing": 1, "grounded": true}
	_check(Main.Cast._pose(fi, "idle", 0.0, false, it_clips) == it_clips.idle[0], "Itachi Neon idle[0]")
	_check(Main.Cast._pose(fi, "run", 0.15, false, it_clips) in it_clips.walk, "Itachi Neon run anima walk (8 quadros)")
	for elev_pair: Array in [
		[Vector2(1, 0), "aim", "shoot"],
		[Vector2(1, -1).normalized(), "aim_high", "shoot_high"],
		[Vector2(0, -1), "aim_up", "shoot_up"],
		[Vector2(1, 1).normalized(), "aim_low", "shoot_low"],
		[Vector2(0, 1), "aim_down", "shoot_down"],
	]:
		fi.aim = elev_pair[0]
		_check(Main.Cast._pose(fi, "aim", 0.0, false, it_clips) == it_clips[elev_pair[1]][0], "Itachi Neon " + elev_pair[1] + "[0]")
		_check(Main.Cast._pose(fi, "aim", 0.25, false, it_clips) in [it_clips[elev_pair[1]][2], it_clips[elev_pair[1]][3]], "Itachi Neon " + elev_pair[1] + " anima sem congelar")
		_check(Main.Cast._pose(fi, "shoot", 0.5, false, it_clips) == it_clips[elev_pair[2]][2], "Itachi Neon " + elev_pair[2] + " anima")
	fi.aim = Vector2.RIGHT
	fi.grounded = true
	_check(Main.Cast._pose(fi, "melee", 0.0, false, it_clips) == it_clips.melee[0], "Itachi Neon melee impacto no quadro 0")
	fi.grounded = false
	_check(Main.Cast._pose(fi, "melee", 0.0, false, it_clips) == it_clips.air_melee[0], "Itachi Neon air_melee impacto no quadro 0")
	_check(Main.Cast._pose(fi, "dash", 0.5, false, it_clips) == it_clips.air_dash[2], "Itachi Neon air_dash no ar")
	_check(Main.Cast._pose(fi, "ult", 0.5, false, it_clips) in it_clips.ult, "Itachi Neon ult anima Tsukuyomi · Corvos")


static func _frame_centroid(image: Image, frame: Array, density: float) -> Vector2:
	var x0: int = frame[0]
	var y0: int = frame[1]
	var w: int = frame[2]
	var h: int = frame[3]
	var sx := 0.0
	var sy := 0.0
	var count := 0
	for dy in range(0, h, 2):
		for dx in range(0, w, 2):
			if image.get_pixel(x0 + dx, y0 + dy).a > 0.06:
				sx += float(dx)
				sy += float(dy)
				count += 1
	if count == 0:
		return Vector2.ZERO
	return Vector2((sx / count - float(frame[4])) / density, (sy / count - float(frame[5])) / density)


## Regra obrigatória de fluidez: animações de locomoção e repouso NÃO podem
## teleportar o corpo lateralmente ou verticalmente entre quadros consecutivos.
func _test_animation_anti_teleport() -> void:
	for hero: String in R.ROSTER:
		var img: Image = Main.Cast.TEXTURES[hero].get_image()
		var clips: Dictionary = Main.Cast.Art.CLIPS[hero]
		var dens := float(Main.Cast.Art.DENSITY)
		for cname: String in ["idle", "idle_left", "walk", "walk_left", "running", "running_left", "crouch_walk", "crouch_walk_left"]:
			if not clips.has(cname):
				continue
			var seq: Array = clips[cname]
			var pts: Array[Vector2] = []
			for fr: Array in seq:
				pts.append(_frame_centroid(img, fr, dens))
			var max_jump := 0.0
			for i in pts.size():
				max_jump = maxf(max_jump, pts[i].distance_to(pts[(i + 1) % pts.size()]))
			_check(max_jump <= 4.5, "Anti-teleporte oficial %s/%s (salto %.1fu <= 4.5u)" % [hero, cname, max_jump])
	for pipe: String in DevMode.KNIGHT_PIPELINES:
		var opts := {"knight_pipeline": pipe}
		var img := DevMode.knight_texture(opts).get_image()
		var clips := DevMode.knight_clips(opts)
		var dens := DevMode.knight_density(opts)
		for cname: String in ["idle", "walk", "ult_idle", "ult_walk"]:
			var seq: Array = clips[cname]
			var pts: Array[Vector2] = []
			for fr: Array in seq:
				pts.append(_frame_centroid(img, fr, dens))
			var max_jump := 0.0
			for i in pts.size():
				max_jump = maxf(max_jump, pts[i].distance_to(pts[(i + 1) % pts.size()]))
			_check(max_jump <= 7.5, "Anti-teleporte Dev %s/%s (salto %.1fu <= 7.5u)" % [pipe, cname, max_jump])
	# Also verify Sol walk/idle stay smooth without touching Isa's WIP art.
	var sol_img := DevMode.sol_texture().get_image()
	var sol_clips := DevMode.sol_clips()
	for cname: String in ["idle", "walk"]:
		var seq: Array = sol_clips[cname]
		var pts: Array[Vector2] = []
		for fr: Array in seq:
			pts.append(_frame_centroid(sol_img, fr, 2.0))
		var max_jump := 0.0
		for i in pts.size():
			max_jump = maxf(max_jump, pts[i].distance_to(pts[(i + 1) % pts.size()]))
		_check(max_jump <= 7.5, "Anti-teleporte Dev sol/%s (salto %.1fu <= 7.5u)" % [cname, max_jump])
	# Verify Itachi · Neon idle and 8-frame walk stay anchored cleanly without teleporting.
	var it_img := DevMode.itachi_neon_texture().get_image()
	var it_clips := DevMode.itachi_neon_clips()
	for cname: String in ["idle", "walk"]:
		var seq: Array = it_clips[cname]
		var pts: Array[Vector2] = []
		for fr: Array in seq:
			pts.append(_frame_centroid(it_img, fr, 2.0))
		var max_jump := 0.0
		for i in pts.size():
			max_jump = maxf(max_jump, pts[i].distance_to(pts[(i + 1) % pts.size()]))
		_check(max_jump <= 7.5, "Anti-teleporte Dev itachi_neon/%s (salto %.1fu <= 7.5u)" % [cname, max_jump])
	# Mizu · Claude meets the official limit (4.5u), not the looser Dev one.
	var mf_img := DevMode.mizu_claude_texture().get_image()
	var mf_clips := DevMode.mizu_claude_clips()
	for cname: String in ["idle", "walk", "crouch_walk"]:
		var seq: Array = mf_clips[cname]
		var pts: Array[Vector2] = []
		for fr: Array in seq:
			pts.append(_frame_centroid(mf_img, fr, 2.0))
		var max_jump := 0.0
		for i in pts.size():
			max_jump = maxf(max_jump, pts[i].distance_to(pts[(i + 1) % pts.size()]))
		_check(max_jump <= 4.5, "Anti-teleporte Dev mizu_claude/%s (salto %.1fu <= 4.5u)" % [cname, max_jump])
	_test_animation_scale_consistency()


static func _frame_opaque_area(image: Image, frame: Array, density: float) -> float:
	var x0: int = frame[0]
	var y0: int = frame[1]
	var w: int = frame[2]
	var h: int = frame[3]
	var count := 0
	for dy in range(0, h, 2):
		for dx in range(0, w, 2):
			if image.get_pixel(x0 + dx, y0 + dy).a > 0.3:
				count += 1
	return float(count * 4) / (density * density)


## Regra anti-encolhimento/anti-crescimento entre ações: o personagem não pode
## mudar drasticamente de escala corporal entre idle, walk, shoot, jump, dash e melee.
func _test_animation_scale_consistency() -> void:
	for pipe: String in DevMode.KNIGHT_PIPELINES:
		var opts := {"knight_pipeline": pipe}
		var img := DevMode.knight_texture(opts).get_image()
		var clips := DevMode.knight_clips(opts)
		var dens := DevMode.knight_density(opts)
		var idle_h := 0.0
		var idle_area := 0.0
		for fr: Array in clips.idle:
			idle_h += float(fr[3]) / dens
			idle_area += _frame_opaque_area(img, fr, dens)
		idle_h /= maxf(1.0, float(clips.idle.size()))
		idle_area /= maxf(1.0, float(clips.idle.size()))
		for cname: String in ["walk", "shoot", "aim"]:
			if not clips.has(cname):
				continue
			var avg_h := 0.0
			for fr: Array in clips[cname]:
				avg_h += float(fr[3]) / dens
			avg_h /= maxf(1.0, float(clips[cname].size()))
			var ratio := avg_h / maxf(1.0, idle_h)
			_check(ratio >= 0.78 and ratio <= 1.28, "Escala constante %s/%s (%.2fx do idle)" % [pipe, cname, ratio])
		for cname: String in ["melee", "jump", "dash"]:
			if not clips.has(cname):
				continue
			var avg_area := 0.0
			for fr: Array in clips[cname]:
				avg_area += _frame_opaque_area(img, fr, dens)
			avg_area /= maxf(1.0, float(clips[cname].size()))
			var area_ratio := avg_area / maxf(1.0, idle_area)
			_check(area_ratio >= 0.50 and area_ratio <= 2.10, "Massa corporal consistente %s/%s (%.2fx do idle)" % [pipe, cname, area_ratio])


func _test_itachi_astra() -> void:
	var clips := DevMode.ITACHI_ASTRA.CLIPS
	var image := DevMode.itachi_astra_texture().get_image()
	_check(DevMode.label("itachi_astra") == "Itachi · GPT 6.3 Astra" and DevMode.base_hero("itachi_astra") == "itachi_astra", "Identidade independente")
	_check(DevMode.itachi_astra_portrait().get_size() == Vector2(384, 225), "Retrato do corvo")
	_check(DevMode.ITACHI_ASTRA.DENSITY == 2.0 and clips.walk.size() == 8, "Passada em oito poses a 2×")
	for key: String in clips:
		var seq: Array = clips[key]
		for j in seq.size():
			var frame: Array = seq[j]
			var crop := image.get_region(Rect2i(frame[0], frame[1], frame[2], frame[3]))
			var bounds := crop.get_used_rect()
			_check(bounds == Rect2i(3, 3, frame[2]-6, frame[3]-6), "Margens transparentes: " + key)
			if key not in ["jump", "fall", "wall", "ult_jump", "ult_fall", "ult_wall"] and not "air_" in key:
				_check(frame[5] == bounds.end.y, "Pivô da sola: " + key)
			if key in ["walk", "idle"]:
				var before := _frame_centroid(image, seq[j-1], 2.0)
				_check(before.distance_to(_frame_centroid(image, frame, 2.0)) < 7.5, "Sem saltos: " + key)
	var f := {"hero":"itachi_astra", "grounded":true}
	for i in 5:
		f.aim = Vector2.from_angle((i-2) * PI / 4)
		for action in ["aim", "shoot"]:
			var seq: Array = clips[action + Main.Cast.ELEVATION[i]]
			_check(Main.Cast._pose(f, action, 0, false) == seq[0], "Ângulo de " + action)
			_check(Main.Cast._pose(f, action, .45, false) != seq[0], "Animação de " + action)
	for action in ["shoot", "dash", "melee", "ult"]:
		var bank: Array = Main.Mixer.SFX_BANKS["itachi_astra_" + action]
		_check(bank.size() == 2 and bank[0] != bank[1] and bank[0].get_length() > .4 and bank[1].get_length() > .4, "SFX: " + action)
	var sim := Arena.new()
	sim.setup({"humans":1, "bots":0, "map":"eclipse_1", "characters":["itachi_astra"]})
	for tick in R.COUNTDOWN + 2:
		sim.step([])
	var fighter: Dictionary = sim.state.fighters[0]
	fighter.pos = Vector2(630, 768)
	sim.step([{"shoot":true, "aim":Vector2.RIGHT}])
	_check(sim.state.arrows.size() == 1 and sim.state.arrows[0].get("kunai", false), "Kunai própria")
	for tick in 25:
		sim.step([])
	var waves := []
	for tick in R.HEROES.itachi_astra.ult:
		sim.step([{"ult":tick == 0, "aim":Vector2.RIGHT}])
		for e in sim.events:
			if e.type == "explosion" and e.kind == "itachi_astra":
				waves.append(e.pos.x)
	_check(waves == [742.0, 854.0, 966.0] and fighter.ult_cd > 0, "Revoada Rubra em três ondas: " + str(waves))
	# The second wave reaches a rival outside the first radius, with kill credit.
	sim.setup({"humans":2, "bots":0, "map":"eclipse_1", "characters":["itachi_astra", "storm"]})
	for tick in R.COUNTDOWN + 2:
		sim.step([])
	for actor: Dictionary in sim.state.fighters:
		actor.pos = Vector2(630 + 224 * actor.id, 768)
		actor.invuln = 0
	for tick in 34:
		sim.step([{"ult":tick == 0, "aim":Vector2.RIGHT}, {}])
	_check(sim.state.fighters[1].alive, "Primeira onda respeita alcance")
	sim.step([])
	_check(not sim.state.fighters[1].alive and sim.state.fighters[0].kills == 1, "Segunda onda elimina o rival")


func _test_itachi_neon() -> void:
	var sim := Arena.new()
	sim.setup({"humans": 2, "bots": 0, "characters": ["itachi_neon", "mizu"], "map": "eclipse_1", "mode": "versus", "seed": 11})
	for _i in R.COUNTDOWN + 2:
		sim.step([{}, {}])
	var it: Dictionary = sim.state.fighters[0]
	var rival: Dictionary = sim.state.fighters[1]
	_check(it.hero == "itachi_neon" and it.alive, "Itachi · Neon inicia vivo na arena")
	# Place face to face on solid floor (eclipse_1 platform y=300) within Tsukuyomi · Corvos range.
	it.pos = Vector2(560, 300 - it.half.y)
	it.vel = Vector2.ZERO
	it.grounded = true
	it.invuln = 0.0
	it.ammo = ["normal"]
	rival.pos = Vector2(760, 300 - rival.half.y)
	rival.vel = Vector2.ZERO
	rival.grounded = true
	rival.invuln = 0.0
	# Enemy arrow incoming toward Itachi; Tsukuyomi should sever it and eliminate rival.
	sim.state.arrows.append({
		"id": 777, "owner": 1, "kind": "normal", "pos": Vector2(720, 300 - it.half.y),
		"vel": Vector2(-120, 0), "angle": PI, "age": 0.1, "stuck": false,
		"spent": false, "hits": 0, "last_open": Vector2(720, 300 - it.half.y),
	})
	var saw_ult_ev := false
	var saw_exp_ev := false
	sim.step([{"ult": true, "aim": Vector2.RIGHT}, {}])
	for ev in sim.events:
		if ev.type == "ult" and ev.kind == "itachi_neon":
			saw_ult_ev = true
	for _i in R.HEROES.itachi_neon.impact + 2:
		sim.step([{}, {}])
		for ev in sim.events:
			if ev.type == "explosion" and ev.kind == "itachi_neon":
				saw_exp_ev = true
	_check(saw_ult_ev and saw_exp_ev, "Tsukuyomi · Corvos emite eventos ult e explosion próprios (kind=itachi_neon)")
	_check(not rival.alive, "Tsukuyomi · Corvos elimina rival dentro da tempestade de corvos")
	_check(it.ammo.size() == 2, "Tsukuyomi · Corvos restaura +1 kunai quando abaixo de 3")
	var severed := false
	for a: Dictionary in sim.state.arrows:
		if a.id == 777 and a.stuck:
			severed = true
	_check(severed, "Tsukuyomi · Corvos destrói/derruba projétil inimigo no raio")
	# Verify dedicated kunai projectile sheet & dedicated Itachi · Neon SFX banks.
	var fx := Main.Effects.new()
	fx._state = sim.state
	var kunai_pixels := fx._arrow_pixels("normal:itachi_neon", 0, 64)
	var arrow_pixels := fx._arrow_pixels("normal:mizu", 0, 64)
	_check(not kunai_pixels.is_empty() and kunai_pixels != arrow_pixels, "Projétil do Itachi · Neon renderiza kunai próprio (distinto de flecha)")
	fx.free()
	for cue: String in ["itachi_neon_shoot", "itachi_neon_dash", "itachi_neon_melee", "itachi_neon_ult"]:
		_check(Main.Mixer.DEV_HERO_BANKS.has(cue) and Main.Mixer.DEV_HERO_BANKS[cue].size() == 2, "Banco SFX estéreo próprio do Itachi · Neon: " + cue)


func _test_eclipse_rotation() -> void:
	_check(Maps.ECLIPSE.size() == 6 and Maps.ARENAS.eclipse.size() == 6, "Cidade do Eclipse tem exatamente 6 fases oficiais")
	var sim := Arena.new()
	sim.setup({"humans": 4, "bots": 0, "map": "eclipse_1", "target": 7})
	for id: String in Maps.ECLIPSE:
		var grid := Maps.new(id)
		var rows: Array = Maps.LAYOUTS[id]
		_check(rows.size() == 18 and rows.all(func(row: String) -> bool: return row.length() == 32), id + ": 32×18")
		_check(id in Maps.LEVELS and id in Maps.ARENAS.eclipse, id + ": promovido para a arena oficial Cidade do Eclipse")
		_check(grid.fragile.size() <= 31 and grid.starts.size() == 4, id + ": máscara e quatro inícios")
		if id.begins_with("zenite_"):
			var bg_tex: Texture2D = load("res://dev/maps/zenite/%s_bg.webp" % id)
			var blk_tex: Texture2D = load("res://dev/maps/zenite/%s_blocks.png" % id)
			_check(bg_tex != null and blk_tex != null, id + ": arte do Salão/Pátio carregada no pacote Eclipse")
		_check(sim.state.level == id and sim.state.map == id and sim.state.platforms == grid.blocks, id + ": rodada em ordem")
		var occupied := []
		for f: Dictionary in sim.state.fighters:
			var foot: Vector2 = f.pos + Vector2.DOWN * f.half.y
			_check(foot not in occupied and grid.kind(foot) == Maps.STONE and not grid.blocked(f.pos, f.half), id + ": início seguro")
			occupied.append(foot)
		for _tick in R.COUNTDOWN:
			sim.step([])
		for i in range(1, 4):
			sim.state.fighters[i].alive = false
		sim.step([])
		_check(sim.state.phase == "roundover" and sim.state.level == id, id + ": aguarda o placar")
		for _tick in R.ROUND_OVER:
			sim.step([])
	_check(sim.state.level == "eclipse_1" and sim.state.fighters[0].score == Maps.ECLIPSE.size(), "Recomeça o ciclo de 6 fases sem zerar o placar")
	for removed_map: String in ["porto_das_lanternas", "biblioteca_invertida", "deserto_de_sal", "torre_do_relogio", "minas_de_vidro", "cemiterio_de_navios", "zenite_3", "zenite_4", "zenite_5", "zenite_6", "zenite_7"]:
		_check(removed_map not in Maps.LAYOUTS and removed_map not in DevMode.MAP_MODES, "Mapa removido: " + removed_map)


func _test_eclipse_switch() -> void:
	var sim := Arena.new()
	sim.setup({"humans": 1, "bots": 3, "characters": ["knight", "mizu", "storm", "knight"], "map": "eclipse_3"})
	for _tick in R.COUNTDOWN + 1:
		sim.step([])
	var grid := sim._map
	var player: Dictionary = sim.state.fighters[0]
	var crack := grid.cracks[0]
	player.pos = (Vector2(crack) + Vector2(.5, 0)) * Maps.TILE - Vector2.DOWN * R.HALF.y
	for _tick in R.CRACK_FUSE:
		sim.step([])
	_check(sim.state.broken != 0 and sim.state.platforms == Maps.platforms("eclipse_3", sim.state.broken), "Ponte de Rosácea cede ao pisar")
	player.score = 2
	player.kills = 3
	sim.state.arrows.append({})
	sim.state.echoes.append({})
	sim.state.chests.append({})
	var tick: int = sim.state.tick
	_check(sim.switch_dev_level("eclipse_5"), "Troca de geometria durante o duelo")
	_check(sim.state.tick == tick and sim.state.round == 1 and player.score == 2 and player.kills == 3, "Troca conserva rodada e placar")
	_check(sim.state.arrows.is_empty() and sim.state.chests.is_empty() and sim.state.echoes.is_empty() and sim.events.is_empty(), "Sem resíduos da fase anterior")
	_check(sim.state.broken == 0 and sim._fuses.is_empty() and grid.level == "eclipse_5", "Geometria reconstruída no mesmo objeto")
	for f: Dictionary in sim.state.fighters:
		_check(f.alive and f.grounded and f.vel == Vector2.ZERO and not grid.blocked(f.pos, f.half) and grid.blocked(f.pos + Vector2.DOWN, f.half), "Reposição em piso firme")
		if not f.human:
			_check(sim._brains[f.id].grid == grid and sim._brains[f.id].elapsed == 0, "Bot reinicia na nova grade")
	sim.step([])
	_check(sim.state.fighters[3].hero == "knight" and sim._brains[3].elapsed == 1, "Bot Cavaleiro joga após a troca")
	sim.setup({"humans": 1, "bots": 0, "map": "eclipse_4"})
	sim._round()
	_check(sim.state.training and sim.state.level == "eclipse_4", "Treino não avança automaticamente")
	sim.setup({"humans": 2, "bots": 0, "map": "ice"})
	_check(not sim.switch_dev_level("eclipse_1") and sim.state.map == "ice", "Troca indisponível no Versus oficial")


## Regression: a preparation cel used to freeze during hitstop after the kill.
func _test_first_contact() -> void:
	var sim := Arena.new()
	sim.setup({"humans": 3, "bots": 0, "characters": ["knight", "mizu", "storm"], "map": "eclipse_1"})
	for tick in R.COUNTDOWN + 1:
		sim.step([])
	for f: Dictionary in sim.state.fighters:
		f.pos = Vector2(565 + 108 * f.id, 300 - f.half.y) if f.id < 2 else Vector2(1325, 650 - f.half.y)
		f.invuln = 0.0
	sim.step([{"melee": true, "aim": Vector2.RIGHT}, {}, {}])
	var k: Dictionary = sim.state.fighters[0]
	_check(not sim.state.fighters[1].alive and k.action == "melee", "Contato já no início do golpe")
	for fury in [false, true]:
		var sample := k.duplicate()
		sample.berserk = 1.0 if fury else 0.0
		var pose := Main.Cast._pose(sample, k.action, Main.Cast._elapsed(k, k.action, k.anim), false, DevMode.GUTS_SPRITEGEN)
		_check(pose.size() == 6 and pose[2] > pose[4], "Primeiro quadro de melee do Guts SpriteGen válido")


func _test_knight_berserk_and_armor() -> void:
	var sim := Arena.new()
	sim.setup({"humans": 2, "bots": 0, "characters": ["knight", "mizu"], "map": "ice_hall", "mode": "versus", "seed": 7})
	# Advance past countdown
	for _i in R.COUNTDOWN + 2:
		sim.step([{}, {}])
	var k: Dictionary = sim.state.fighters[0]
	var rival: Dictionary = sim.state.fighters[1]
	_check(k.hero == "knight" and k.alive, "Cavaleiro Negro inicia vivo na Fortaleza de Gelo")
	# Place face to face on open ground
	k.pos = Vector2(560, 420)
	k.vel = Vector2.ZERO
	k.grounded = true
	k.invuln = 0.0
	rival.pos = Vector2(760, 420)
	rival.vel = Vector2.ZERO
	rival.grounded = true
	rival.invuln = 0.0

	# Trigger Fúria do Berserker
	sim.step([{"ult": true, "aim": Vector2.RIGHT}, {}])
	_check(k.berserk > 2.9, "Fúria do Berserker ativa por ~3 s")
	_check(k.berserk_armor == 1, "Armadura inicia com 1 carga")

	# Attempt to shoot crossbow during fury -> MUST NOT fire
	var ammo_before: int = k.ammo.size()
	for _i in 22:
		sim.step([{"shoot": true, "shoot_held": true, "aim": Vector2.RIGHT}, {}])
	sim.step([{"shoot_held": false, "aim": Vector2.RIGHT}, {}])
	_check(k.ammo.size() == ammo_before, "Besta bloqueada durante os 3 s de Fúria")

	# Rival shoots arrow directly into Knight -> armor absorbs 1 arrow!
	sim.state.arrows.append({
		"id": 999, "owner": 1, "kind": "normal", "pos": k.pos + Vector2(14, 0),
		"vel": Vector2(-1180, 0), "angle": PI, "age": 0.25, "stuck": false,
		"spent": false, "hits": 0, "last_open": k.pos + Vector2(14, 0), "drop": false,
	})
	sim.step([{}, {}])
	_check(k.alive and k.berserk_armor == 0, "Armadura absorveu 1 flecha e quebrou")

	# Second arrow while armor is gone (after tiny iframe) -> MUST kill
	k.invuln = 0.0
	# Fast-forward past 3 s fury into the 1 s recovery window!
	var remaining_fury := int(round(k.berserk * R.HZ))
	for _i in remaining_fury + 5:
		sim.step([{}, {}])
	_check(k.berserk <= 0.001 and k.berserk_lock > 0.7, "Após 3 s entra na recuperação de 1 s sem besta")

	# Crossbow still blocked during 1 s recovery
	var ammo_rec: int = k.ammo.size()
	sim.step([{"shoot": true, "shoot_held": true, "aim": Vector2.RIGHT}, {}])
	sim.step([{"shoot_held": false, "aim": Vector2.RIGHT}, {}])
	_check(k.ammo.size() == ammo_rec, "Besta continua travada durante o 1 s de recuperação")

	# Melee (Varredura Colossal) IS allowed during the 1 s recovery!
	var saw_melee := false
	sim.step([{"melee": true, "aim": Vector2.RIGHT}, {}])
	for ev in sim.events:
		if ev.type == "melee" and ev.actor == 0 and ev.kind == "knight":
			saw_melee = true
	_check(saw_melee, "Varredura Colossal (melee) liberada durante a recuperação de 1 s")

	# After 1 s recovery expires, crossbow fires normally again
	for _i in R.BERSERK_RECOVERY + 10:
		sim.step([{}, {}])
	_check(k.berserk_lock <= 0.001, "Recuperação de 1 s encerra corretamente")
	sim.step([{"shoot": true, "shoot_held": true, "aim": Vector2.RIGHT}, {}])
	sim.step([{"shoot_held": false, "aim": Vector2.RIGHT}, {}])
	_check(k.ammo.size() == ammo_rec - 1, "Besta volta a disparar normalmente após 1 s")


## Mizu · Claude: a visual version of Mizu. Own HD 2x atlas, card and timing;
## the simulated hero, the rules and the official Mizu sheet stay untouched.
func _test_mizu_claude() -> void:
	var tex := DevMode.mizu_claude_texture()
	var clips := DevMode.mizu_claude_clips()
	var port := DevMode.mizu_claude_portrait()
	var Skin := DevMode.MizuClaude
	var Cast := Main.Cast
	_check("mizu_claude" not in R.ROSTER and not R.HEROES.has("mizu_claude"), "Mizu · Claude fora do elenco e das regras oficiais")
	_check(DevMode.base_hero("mizu_claude") == "mizu" and DevMode.for_pick("mizu_claude") == {"mizu_skin": "mizu_claude"}, "Mizu · Claude simula como Mizu")
	_check(DevMode.label("mizu_claude") == "Mizu · Claude" and Main.Menu.visual_label("mizu", DevMode.for_pick("mizu_claude")) == "Mizu · Claude", "Rótulo Mizu · Claude")
	_check(Main.Menu.visual_label("mizu", {}) == "Mizu" and DevMode.mizu_skin({}) == "" and DevMode.mizu_skin({"mizu_skin": "x"}) == "", "Mizu oficial mantém o rótulo")
	_check(Cast._clips_for("mizu", {}) == Cast.Art.CLIPS.mizu and Cast._texture_for("mizu", "idle", {}) == Cast.TEXTURES.mizu, "Mizu oficial mantém a folha")
	_check(is_same(Cast._clips_for("mizu", DevMode.for_pick("mizu_claude")), clips) and Cast._texture_for("mizu", "idle", DevMode.for_pick("mizu_claude")) == tex, "Folha própria por escolha")
	_check(tex != null and tex.get_width() == 1024, "Atlas do Mizu · Claude carregado")
	_check(port != null and port.get_size() == Vector2(384, 225), "Retrato do Mizu · Claude 384×225")
	_check(Rect2(Vector2.ZERO, port.get_size()).encloses(DevMode.MIZU_CLAUDE_FACE) and DevMode.MIZU_CLAUDE_FACE.size.x == DevMode.MIZU_CLAUDE_FACE.size.y, "Rosto dentro do retrato")
	var expected := {"idle": 16, "walk": 16, "jump": 8, "fall": 8, "land": 5, "crouch": 7, "crouch_walk": 8, "wall": 4,
			"melee": 6, "air_melee": 6, "ult": 11, "death": 8}
	for elev: String in Cast.ELEVATION:
		expected["aim" + elev] = 10
		expected["shoot" + elev] = 6
	for heading: String in Cast.DASH_HEADINGS:
		expected[heading] = 8
	_check(clips.size() == expected.size(), "27 ações no atlas")
	var img := tex.get_image()
	var half := img.get_height() >> 1
	var total := 0
	var grounded := ["idle", "crouch", "crouch_walk", "land", "melee", "ult", "death"]
	for elev: String in Cast.ELEVATION:
		grounded.append("aim" + elev)
		grounded.append("shoot" + elev)
	for clip_name: String in expected:
		_check(clips.has(clip_name) and clips[clip_name].size() == expected[clip_name], "Clipe Mizu Claude %s (%d quadros)" % [clip_name, expected[clip_name]])
		for fr: Array in clips.get(clip_name, []):
			total += 1
			var rect := Rect2i(fr[0], fr[1], fr[2], fr[3])
			_check(fr.size() == 6 and Rect2i(0, 0, img.get_width(), half).encloses(rect), "Recorte Mizu Claude/%s dentro da metade superior" % clip_name)
			_check(img.get_region(rect).get_used_rect().has_area(), "Mizu Claude/%s com imagem" % clip_name)
			rect.position.y += half
			_check(img.get_region(rect).get_used_rect().has_area(), "Mizu Claude/%s com contorno" % clip_name)
			_check(fr[5] == fr[3] - 1 and fr[4] > 0 and fr[4] < fr[2], "Pivô sob o corpo: Mizu Claude/%s" % clip_name)
			_check(fr[3] <= 128 * 2, "Mizu Claude/%s cabe na grade da arena" % clip_name)
			if clip_name in grounded:
				var row_hit := false
				for x in fr[2]:
					if img.get_pixel(fr[0] + x, fr[1] + fr[5]).a > 0.5:
						row_hit = true
						break
				_check(row_hit, "Pés no chão: Mizu Claude/%s" % clip_name)
	_check(total == 223, "223 quadros desenhados (%d)" % total)
	# Pixel art gate of the official sheets: opaque or empty texels and a short palette.
	var colors := {}
	var partial := 0
	for y in half:
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a > 0.0 and c.a < 1.0:
				partial += 1
			elif c.a > 0.0:
				colors[c.to_html(false)] = true
	_check(partial == 0, "Mizu Claude sem transparência parcial")
	_check(colors.size() <= 28, "Mizu Claude com paleta curta (%d cores)" % colors.size())
	var mizu_h: int = Cast.Art.CLIPS.mizu.idle[0][3]
	for fr: Array in clips.idle:
		_check(absi(fr[3] - mizu_h) <= 1, "Mizu Claude em pé com 111 px como a Mizu oficial (%d)" % fr[3])
	_check(clips.crouch[-1][3] < clips.idle[0][3] and clips.crouch[-1][3] >= int(clips.idle[0][3] * 0.72), "Agache mais baixo sem achatar")
	for elev: String in Cast.ELEVATION:
		for fr: Array in clips["aim" + elev] + clips["shoot" + elev]:
			_check(fr[3] >= 100, "Mira %s não encolhe o corpo (%d px)" % [elev, fr[3]])
	for heading: String in Cast.DASH_HEADINGS:
		for fr: Array in clips[heading]:
			_check(fr[3] >= clips.idle[0][3] * 0.6 and fr[3] <= clips.idle[0][3] * 1.5, "Esquiva %s na escala do corpo (%d px)" % [heading, fr[3]])
	# The renderer picks her frames only through the seat's choice.
	var f := {"hero": "mizu", "aim": Vector2.RIGHT, "vel": Vector2(465.0, 0.0), "facing": 1, "grounded": true}
	_check(Cast._pose(f, "idle", 0.0, false, clips) == clips.idle[0] and Cast._pose(f, "idle", 0.85, false, clips) == clips.idle[8], "Repouso a 10 quadros por segundo")
	_check(Cast._pose(f, "idle", 0.0, false) == Cast.Art.CLIPS.mizu.idle[0], "Sem escolha, a pose é da Mizu oficial")
	var strides := {}
	for i in 40:
		strides[Cast._pose(f, "run", i / 120.0, false, clips)] = true
	_check(strides.size() == 16, "Corrida passa pelos 16 quadros (%d)" % strides.size())
	_check(Cast._pose(f, "run", 0.0, false, clips) == Cast._pose(f, "run", 1.0 / 3.0, false, clips), "Passada completa em 1/3 s na velocidade da Mizu")
	_check(Cast._pose(f, "jump", 0.0, false, clips) == clips.jump[0] and Cast._pose(f, "jump", 5.0, false, clips) in clips.jump.slice(4), "Salto entra e sustenta o laço")
	_check(Cast._pose(f, "fall", 0.0, false, clips) == clips.fall[0] and Cast._pose(f, "fall", 5.0, false, clips) in clips.fall.slice(4), "Queda entra e sustenta o laço")
	_check(Cast._pose(f, "land", 0.0, false, clips) == clips.land[0] and Cast._pose(f, "land", 1.0, false, clips) == clips.land[-1], "Pouso amortece e levanta")
	var still := f.duplicate()
	still.vel = Vector2.ZERO
	_check(Cast._pose(still, "crouch", 0.0, false, clips) == clips.crouch[0] and Cast._pose(still, "crouch", 2.0, false, clips) in clips.crouch.slice(3), "Agache entra e respira")
	_check(Cast._pose(f, "crouch", 0.2, false, clips) in clips.crouch_walk, "Andar agachado próprio")
	_check(Cast._pose(f, "wall", 0.3, false, clips) in clips.wall, "Parede própria")
	for j in 5:
		var aimed := f.duplicate()
		aimed.aim = Vector2.from_angle((j - 2) * PI * .25)
		var elev: String = Cast.ELEVATION[j]
		_check(Cast._pose(aimed, "aim", 0.0, false, clips) == clips["aim" + elev][0], "Mira%s começa a puxada" % elev)
		_check(Cast._pose(aimed, "aim", 3.0, false, clips) in clips["aim" + elev].slice(6), "Mira%s sustenta a corda" % elev)
		_check(Cast._pose(aimed, "shoot", 0.0, false, clips) == clips["shoot" + elev][0] and Cast._pose(aimed, "shoot", 0.99, false, clips) == clips["shoot" + elev][-1], "Disparo%s completo" % elev)
	var headings := {Vector2(1, 0): "dash", Vector2(-1, 0): "dash", Vector2(0, -1): "dash_up", Vector2(0, 1): "dash_down",
			Vector2(1, -1): "dash_diag_up", Vector2(-1, 1): "dash_diag_down"}
	for v: Vector2 in headings:
		var dodge := {"hero": "mizu", "vel": v * 900.0, "facing": 1, "aim": Vector2.RIGHT, "grounded": false}
		for t: float in [0.0, 0.5, 0.99]:
			_check(Cast._pose(dodge, "dash", t, v.x < 0, clips) in clips[headings[v]], "Esquiva usa %s indo %s" % [headings[v], v])
		_check(Cast.dash_angle(dodge, v.x < 0, clips) == 0.0, "Esquiva direcional não gira o quadro")
	var blade := {}
	for i in 6:
		blade[Cast._pose(f, "melee", (i + .5) / 6.0, false, clips)] = true
	_check(blade.size() == 6 and Cast._pose(f, "melee", 0.5, false, clips) in clips.melee, "Corte iai com 6 quadros")
	var air := f.duplicate()
	air.grounded = false
	_check(Cast._pose(air, "melee", 0.5, false, clips) in clips.air_melee, "Corte aéreo próprio")
	_check(Cast._pose(f, "death", 0.99, false, clips) == clips.death[-1], "Queda termina no chão")
	# Corte do Eco keeps the rules' timing: stance, lunge on the impact tick, hold.
	var stats: Dictionary = R.HEROES.mizu
	var impact: float = float(stats.impact) / stats.ult
	var lunge_end: float = float(stats.impact + R.LUNGE) / stats.ult
	var wind: int = Skin.TIMING.ult.wind
	_check(Cast._pose(f, "ult", 0.0, false, clips) == clips.ult[0] and Cast._pose(f, "ult", impact - 0.001, false, clips) == clips.ult[wind - 1], "Corte do Eco arma antes do impacto")
	_check(Cast._pose(f, "ult", impact, false, clips) == clips.ult[wind], "Corte do Eco avança no tick de impacto")
	_check(Cast._pose(f, "ult", lunge_end - 0.001, false, clips) == clips.ult[wind + Skin.TIMING.ult.lunge - 1] and Cast._pose(f, "ult", 0.999, false, clips) == clips.ult[-1], "Corte do Eco fecha na guarda")
	_check(Skin.echo(false, 0.0) == clips.idle[0] and Skin.echo(true, 0.2) in clips.ult and Skin.echo(true, 0.8) in clips.ult, "Sombra armada com a silhueta própria")
	# In the arena: one seat with the Claude frames beside one with the official sheet.
	var cast: Node2D = Cast.new()
	cast.dev_opts = DevMode.default_options().merged({"picks": ["mizu_claude", "mizu"]}, true)
	var base := {"hero": "mizu", "alive": true, "half": R.HALF, "pos": Vector2(400, 400), "vel": Vector2.ZERO, "grounded": true,
			"facing": 1, "aim": Vector2.RIGHT, "invuln": 0.0, "action": "idle", "anim": 0.0}
	var mine: Dictionary = base.merged({"id": 0})
	var hers: Dictionary = base.merged({"id": 1})
	cast._state = {"fighters": [mine, hers], "platforms": [], "echoes": [], "phase": "playing"}
	var look_a: Dictionary = cast._look(mine)
	var look_b: Dictionary = cast._look(hers)
	_check(look_a.texture == tex and look_a.frame == clips.idle[0] and look_a.flip == false, "Assento 1 desenha Mizu · Claude")
	_check(look_b.texture == Cast.TEXTURES.mizu and look_b.frame == Cast.Art.CLIPS.mizu.idle[0], "Assento 2 mantém a Mizu oficial")
	mine.facing = -1
	mine.aim = Vector2.LEFT
	_check(cast._look(mine).flip, "Virada para a esquerda espelha o quadro")
	_check(cast._claude_skin(mine) and not cast._claude_skin(hers), "Só a escolha do assento ativa o visual")
	cast.free()


## Itachi · Opus 5.5: own HD 2x atlas, 111 px body like Mizu, five aim elevations,
## own palette, Ultimate (Tsukuyomi Carmesim), kunai, crow dash and SFX banks.
func _test_itachi_opus_identity() -> void:
	var tex := DevMode.itachi_opus_texture()
	var clips := DevMode.itachi_opus_clips()
	var port := DevMode.itachi_opus_portrait()
	_check(tex != null and tex.get_width() == 1024, "Atlas do Itachi · Opus 5.5 carregado")
	_check(port != null and port.get_size() == Vector2(384, 225), "Retrato do Itachi · Opus 5.5 384×225")
	_check(DevMode.label("itachi_opus") == "Itachi · Opus 5.5", "Rótulo Itachi · Opus 5.5")
	_check(R.HEROES.has("itachi_opus") and Main.Menu.HERO.has("itachi_opus"), "Itachi · Opus 5.5 registrado em Rules.HEROES e Palette.HERO")
	_check(Main.Menu.HERO.itachi_opus[1] == "Tsukuyomi Carmesim" and Main.Menu.HERO.itachi_opus[1] != Main.Menu.HERO.knight[1], "Ultimate própria (Tsukuyomi Carmesim)")
	_check(Main.Cast.ACCENTS.get("itachi_opus") == Color("e0303c") and Main.Cast.DASH_TINTS.has("itachi_opus"), "Acento e rastro carmesim do Itachi · Opus 5.5")
	var expected := {"idle": 6, "walk": 8, "jump": 4, "fall": 3, "land": 2, "crouch": 3, "wall": 2, "dash": 5,
			"air_dash": 3, "melee": 6, "air_melee": 5, "ult_melee": 6, "ult": 6, "death": 5}
	for elev: String in Main.Cast.ELEVATION:
		expected["aim" + elev] = 4
		expected["shoot" + elev] = 4
	var img := tex.get_image()
	for clip_name: String in expected:
		_check(clips.has(clip_name) and clips[clip_name].size() == expected[clip_name], "Clipe Itachi Opus %s (%d quadros)" % [clip_name, expected[clip_name]])
		for fr: Array in clips.get(clip_name, []):
			_check(fr.size() == 6 and fr[0] >= 0 and fr[1] >= 0 and fr[0] + fr[2] <= tex.get_width() and fr[1] + fr[3] <= tex.get_height() / 2, "Recorte Itachi Opus/%s dentro da metade superior" % clip_name)
			if clip_name not in ["jump", "fall", "wall", "air_dash", "air_melee"]:
				var row_hit := false
				for x in fr[2]:
					if img.get_pixel(fr[0] + x, fr[1] + fr[5]).a > 0.5:
						row_hit = true
						break
				_check(row_hit and fr[5] == fr[3] - 1, "Pivô na sola: Itachi Opus/%s" % clip_name)
	var mizu_h: int = Main.Cast.Art.CLIPS.mizu.idle[0][3]
	for fr: Array in clips.idle:
		_check(absi(fr[3] - mizu_h) <= 1, "Itachi Opus idle com 111 px como Mizu (%d)" % fr[3])
	for elev: String in ["_up", "_high", "", "_low", "_down"]:
		for fr: Array in clips["aim" + elev] + clips["shoot" + elev]:
			_check(fr[3] >= 108, "Mira Opus %s não encolhe o corpo (%d px)" % [elev, fr[3]])
	var fi := {"hero": "itachi_opus", "aim": Vector2.RIGHT, "vel": Vector2(450.0, 0.0), "facing": 1, "grounded": true}
	_check(Main.Cast._pose(fi, "run", 0.0, false, clips) == clips.walk[0], "Itachi Opus run usa walk[0]")
	var strides := {}
	for i in 16:
		strides[Main.Cast._pose(fi, "run", i * 0.03, false, clips)] = true
	_check(strides.size() >= 6, "Corrida do Itachi Opus passa pelos 8 quadros")
	var aims := {}
	for i in 20:
		aims[Main.Cast._pose(fi, "aim", i * 0.05, false, clips)] = true
	_check(aims.size() >= 3, "Mira do Itachi Opus anima e segue respirando")
	for pair: Array in [[Vector2(1, -1).normalized(), "aim_high"], [Vector2.UP, "aim_up"], [Vector2(1, 1).normalized(), "aim_low"], [Vector2.DOWN, "aim_down"]]:
		fi.aim = pair[0]
		_check(Main.Cast._pose(fi, "aim", 0.0, false, clips) == clips[pair[1]][0], "Mira Opus em 5 ângulos: " + pair[1])
	fi.aim = Vector2.RIGHT
	_check(Main.Cast._pose(fi, "melee", 0.0, false, clips) == clips.melee[0], "Impacto no quadro 0 do melee Opus")
	fi.grounded = false
	_check(Main.Cast._pose(fi, "melee", 0.0, false, clips) == clips.air_melee[0], "Impacto no quadro 0 do air_melee Opus")
	fi.grounded = true
	_check(clips.ult_melee[0] == clips.melee[0], "Impacto no quadro 0 do ult_melee Opus")
	var stats: Dictionary = R.HEROES.itachi_opus
	_check(Main.Cast._pose(fi, "ult", float(stats.impact) / stats.ult + 0.001, false, clips) == clips.ult[Main.Cast.IMPACT_FRAME.itachi_opus], "Selo do Tsukuyomi no tick de impacto")
	_check(Main.Cast._pose(fi, "death", 0.99, false, clips) == clips.death[4], "Itachi Opus death termina no chão")
	for cname: String in ["idle", "walk"]:
		var pts: Array[Vector2] = []
		for fr: Array in clips[cname]:
			pts.append(_frame_centroid(img, fr, 2.0))
		var max_jump := 0.0
		for i in pts.size():
			max_jump = maxf(max_jump, pts[i].distance_to(pts[(i + 1) % pts.size()]))
		_check(max_jump <= 4.5, "Anti-teleporte Dev itachi_opus/%s (salto %.1fu <= 4.5u)" % [cname, max_jump])
	var fx := Main.Effects.new()
	fx._state = {"fighters": [{"hero": "itachi_opus"}, {"hero": "mizu"}]}
	_check(fx.arrow_key({"kind": "normal", "owner": 0}) == "kunai:itachi_opus" and fx.arrow_key({"kind": "normal", "owner": 1}) == "normal:mizu", "Itachi · Opus 5.5 dispara kunai carmesim própria")
	_check(Main.Effects._arrow_shape(0.0, false, false, true) != Main.Effects._arrow_shape(0.0, false), "Silhueta da kunai Opus difere da flecha")
	fx.free()
	for cue: String in ["itachi_opus_shoot", "itachi_opus_dash", "itachi_opus_melee", "itachi_opus_ult"]:
		_check(Main.Mixer.DEV_HERO_BANKS.has(cue) and Main.Mixer.DEV_HERO_BANKS[cue].size() == 2 and not Main.Mixer.SFX_BANKS.has(cue), "Banco próprio %s com 2 variações" % cue)


## Tsukuyomi Carmesim: the gaze freezes a rival in the cone, the crows strike after
## GENJUTSU ticks; a dodge escapes it and the caster falling breaks it.
func _test_itachi_opus_tsukuyomi() -> void:
	var sim := _itachi_opus_duel()
	var it: Dictionary = sim.state.fighters[0]
	var rival: Dictionary = sim.state.fighters[1]
	var stats: Dictionary = R.HEROES.itachi_opus
	sim.step([{"ult": true, "aim": Vector2.RIGHT}, {}])
	_check(it.action == "ult" and it.ult_cd > 9.0 and it.get("berserk", 0.0) == 0.0, "Tsukuyomi Carmesim inicia sem Fúria do Berserker")
	var gazed := false
	for _i in stats.impact + 1:
		sim.step([{}, {"move": Vector2.LEFT}])
		for e: Dictionary in sim.events:
			gazed = gazed or (e.type == "tsukuyomi" and 1 in e.targets)
	_check(gazed and rival.get("genjutsu", 0.0) > 0.0, "Olhar prende o rival no genjutsu")
	var held: Vector2 = rival.pos
	for _i in 20:
		sim.step([{}, {"move": Vector2.LEFT, "jump": true, "dash": true}])
	_check(rival.alive and rival.pos.distance_to(held) < 0.5, "Rival fica congelado e sem controle no genjutsu")
	var crowed := false
	for _i in R.GENJUTSU:
		sim.step([{}, {}])
		for e: Dictionary in sim.events:
			crowed = crowed or (e.type == "crows" and e.target == 1)
	_check(crowed and not rival.alive and it.kills == 1, "Corvos abatem o rival ao fim do genjutsu")
	# Outside the cone (behind Itachi) nobody is caught.
	sim = _itachi_opus_duel()
	sim.step([{"ult": true, "aim": Vector2.LEFT}, {}])
	for _i in stats.impact + 2:
		sim.step([{}, {}])
	_check(sim.state.fighters[1].get("genjutsu", 0.0) <= 0.0, "Fora do cone o olhar não prende")
	# A dodge at the moment of the gaze escapes it.
	sim = _itachi_opus_duel()
	sim.step([{"ult": true, "aim": Vector2.RIGHT}, {}])
	for i in stats.impact + 2:
		sim.step([{}, {"dash": i == stats.impact - 3, "move": Vector2.RIGHT}])
	_check(sim.state.fighters[1].get("genjutsu", 0.0) <= 0.0, "Esquiva no tempo certo escapa do Tsukuyomi")
	# The caster falling breaks the illusion.
	sim = _itachi_opus_duel()
	sim.step([{"ult": true, "aim": Vector2.RIGHT}, {}])
	for _i in stats.impact + 2:
		sim.step([{}, {}])
	var victim: Dictionary = sim.state.fighters[1]
	_check(victim.get("genjutsu", 0.0) > 0.0, "Genjutsu ativo antes da queda do Itachi · Opus 5.5")
	sim._combat._kill(sim.state.fighters[0], -1, "curtain")
	sim.step([{}, {}])
	_check(victim.alive and victim.get("genjutsu", 0.0) <= 0.0, "Queda do Itachi · Opus 5.5 quebra o genjutsu e liberta o rival")


func _itachi_opus_duel() -> Arena:
	var sim := Arena.new()
	sim.setup({"humans": 2, "bots": 0, "characters": ["itachi_opus", "mizu"], "map": "eclipse_1", "mode": "versus", "seed": 11})
	for _i in R.COUNTDOWN + 2:
		sim.step([{}, {}])
	var a: Dictionary = sim.state.fighters[0]
	var b: Dictionary = sim.state.fighters[1]
	for f: Dictionary in [a, b]:
		f.vel = Vector2.ZERO
		f.invuln = 0.0
	# Both stand on the open floor of Muralhas (top at y 800), 240 apart in clear sight.
	a.pos = Vector2(190, 800 - R.HALF.y)
	b.pos = Vector2(430, 800 - R.HALF.y)
	for f: Dictionary in [a, b]:
		f.grounded = true
	sim.step([{}, {}])
	return sim


func _test_modo_dev_flow() -> void:
	var app := Main.new()
	root.add_child(app)
	app.set_process_input(false)
	await process_frame
	app.menu.set_process(false)
	await process_frame
	# Open Modo Dev from title
	app.menu._activate("dev")
	await process_frame
	_check(app.menu.dev_mode and app.menu.page == "archers", "Modo Dev abre seleção isolada")
	var seen := []
	for i in DevMode.DEV_ROSTER.size():
		seen.append(app.menu.config.characters[0])
		app.menu._adjust("p0", 1)
	for id in DevMode.DEV_ROSTER:
		_check(id in seen, "Cartão individual: " + id)
	_check(app.menu.config.characters[0] == "guts_gpt_opus", "Volta ao Guts · GPT [Opus]")
	app.menu._confirm_archer(0)
	app.menu._activate("go")
	await process_frame
	_check(app.menu.page == "rules" and app.menu.dev_mode, "Avança para as regras do Dev")
	var b0: String = app.menu.config.characters[1]
	app.menu._activate("tests")
	app.menu._activate("compare")
	var cmp := app.menu.comparison
	_check(cmp.a == "guts_gpt_opus" and cmp.b == b0, "A/B abre nos participantes")
	app.menu._key("down")
	_check(app.menu.focus == "cmp_b", "Navega entre os lados")
	app.menu._adjust("cmp_b", 1)
	app.menu._adjust("step", -1)
	_check(cmp.speed == 3 and cmp.index(cmp.count()) == cmp.count() - 1, "Passo negativo congela no último quadro")
	app.menu._back()
	app.menu._back()
	_check(app.menu.page == "rules" and app.menu.config.characters[1] == b0, "Comparação não muda a escalação")
	app.menu._activate("go")
	_check(app.menu.page == "world", "Regras levam ao mapa-múndi")
	for i in DevMode.MAP_MODES.size():
		_check(app.menu.config.map == DevMode.level_id(DevMode.MAP_MODES[i]), "Mapa %d" % i)
		app.menu._key("right")
	app.menu._activate("go")
	await process_frame
	_check(app.mode == "playing" and app.dev_active and app.state.training, "Inicia treino livre no Modo Dev")
	_check(app.state.level == "eclipse_1" and app.level.arena_id == "eclipse_1", "Muralhas em jogo e no cenário")
	# Regression: R3 duplicate pressed events and rapid switch chatter via _input must advance strictly ONE map!
	var r3_down := InputEventJoypadButton.new()
	r3_down.device = 0
	r3_down.button_index = JOY_BUTTON_RIGHT_STICK
	r3_down.pressed = true
	var r3_up := InputEventJoypadButton.new()
	r3_up.device = 0
	r3_up.button_index = JOY_BUTTON_RIGHT_STICK
	r3_up.pressed = false
	app._input(r3_down)
	app._input(r3_down) # duplicate pressed without release
	app._input(r3_up)
	app._input(r3_down) # mechanical bounce within debounce window
	app._input(r3_up)
	_check(app.state.level == "eclipse_3" and app.menu.dev_opts.picks[0] == "guts_gpt_opus", "R3 com repique avança exatamente 1 mapa")
	# Teclas 5 e Z selecionam Salão do Eclipse e Pátio das Colunas no pacote Cidade do Eclipse
	var zkey := InputEventKey.new()
	zkey.pressed = true
	app.menu.dev_opts.show_banner = true
	zkey.keycode = KEY_5
	app._input(zkey)
	_check(app.state.level == "zenite_1" and app.level.arena_id == "zenite_1" and app.level.blocks == app.state.platforms, "Tecla 5 abre Salão do Eclipse")
	_check(app.level.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST and DevMode.MAP_LABELS["zenite_1"] in app.hud.dev_banner, "zenite_1: filtro NEAREST e banner")
	zkey.keycode = KEY_Z
	app._input(zkey)
	_check(app.state.level == "zenite_2" and app.level.arena_id == "zenite_2" and app.level.blocks == app.state.platforms, "Tecla Z abre Pátio das Colunas")
	zkey.keycode = KEY_2
	app._input(zkey)
	app.menu.dev_opts.show_banner = false
	_check(app.state.level == "eclipse_3", "Tecla 2 retorna para Rosácea")
	app._pause()
	app.menu._activate("tests")
	app.menu._adjust("test_pick", 1)
	app.menu._adjust("test_map", 1)
	app.menu._back()
	_check(app.state.level == "eclipse_3" and app.menu.config.characters[0] == "guts_gpt_opus", "Cancelar descarta testes")
	app.menu._activate("tests")
	app.menu._adjust("test_pick", 1)
	app.menu._adjust("test_map", 1)
	app.menu._activate("apply_test")
	_check(app.menu.visible and app.state.level == "eclipse_4" and app.cast.dev_opts.picks[0] == "guts_gpt_gem", "Troca rápida na pausa")
	app.menu._activate("tests")
	app.menu._adjust("test_pick", DevMode.DEV_ROSTER.find("itachi_opus") - DevMode.DEV_ROSTER.find("guts_gpt_gem"))
	app.menu._activate("apply_test")
	_check(not app.menu.visible and app.state.fighters[0].hero == "itachi_opus", "Troca de classe reinicia com Itachi · Opus 5.5")
	_check(app.cast._look(app.state.fighters[0]).texture == DevMode.itachi_opus_texture(), "Itachi · Opus 5.5 usa a própria folha na arena")
	_check(app.hud._hero_label(app.state.fighters[0]) == "Itachi · Opus 5.5", "HUD mostra Itachi · Opus 5.5")
	app._pause()
	app.menu._activate("tests")
	app.menu._adjust("test_pick", DevMode.DEV_ROSTER.find("storm") - DevMode.DEV_ROSTER.find("itachi_opus"))
	app.menu._activate("apply_test")
	_check(not app.menu.visible and app.state.fighters[0].hero == "storm", "Troca de classe reinicia com Storm Dragon")
	app._home()
	app.menu._activate("dev")
	app.menu.config.humans = 1
	app.menu.config.bots = 3
	app.menu.config.characters = ["guts_spritegen", "guts_vid2spr", "guts_dotomata", "sol"]
	app.menu._confirm_archer(0)
	app.menu._activate("go")
	app.menu._activate("go")
	app.menu._key("left")
	app.menu._activate("go")
	_check(app.active_config.characters == ["knight", "knight", "knight", "sol"], "Simulação usa as classes")
	for i in 4:
		var f: Dictionary = app.state.fighters[i]
		_check(app.hud._hero_label(f) == ["Guts · SpriteGen", "Guts · Video2Sprite", "Guts · Dotomata", "Sol"][i], "HUD por assento")
		if i < 3:
			_check(app.cast._look(f).texture == DevMode.knight_texture(DevMode.for_pick(app.menu.config.characters[i])), "Folha própria por jogador")
	for tick in 350:
		app.arena.step([{}])
	app._consume(app.arena.events)
	_check(app.state.map == "ice" and app.menu.dev_opts.map_mode == "ice", "Salão sorteado mantém Fortaleza")
	app._handle_dev_shortcut(r3_down, false, true)
	_check(app.state.map == "eclipse_1", "Da Fortaleza para Eclipse")
	# Live in-match SFX kit cycling via Back/View (gamepad) and KEY_8 (keyboard), plus SFX Lab screen
	_check(app.menu.dev_opts.sfx_kit == "atual" and app.audio.dev_sfx_kit() == "atual", "Modo Dev inicia no kit SFX atual")
	var back_btn := InputEventJoypadButton.new()
	back_btn.device = 0
	back_btn.button_index = JOY_BUTTON_BACK
	back_btn.pressed = true
	app._handle_dev_shortcut(back_btn, false, true)
	_check(app.menu.dev_opts.sfx_kit == "lol_yasuo" and app.audio.dev_sfx_kit() == "lol_yasuo", "View/Share troca para Kit 1 LoL Lâmina & Vento ao vivo")
	_check("Lâmina & Vento" in app.hud.message, "Toast HUD mostra o kit SFX ativo")
	var k8 := InputEventKey.new()
	k8.keycode = KEY_8
	k8.pressed = true
	app._handle_dev_shortcut(k8, true, false)
	_check(app.menu.dev_opts.sfx_kit == "lol_agua" and app.audio.dev_sfx_kit() == "lol_agua", "Tecla 8 avança para Kit 2 LoL Maré & Aço")
	app._pause()
	app.menu._activate("sfx_lab")
	_check(app.menu.page == "sfx_lab", "Pausa Dev abre Laboratório de SFX diretamente")
	app.menu._adjust("sfx_kit", 1)
	_check(app.menu.dev_opts.sfx_kit == "lol_sombra" and app.audio.dev_sfx_kit() == "lol_sombra", "Laboratório de SFX troca para LoL Sombra & Precisão")
	app.menu._activate("cue_mizu_ult")
	_check(app.menu.sfx_lab.last_cue == "mizu_ult" and app.menu.sfx_lab.plays == 1, "Botão de cue dispara preview no Laboratório de SFX")
	app.menu._back()
	_check(app.menu.page == "pause", "Voltar do Laboratório de SFX retorna para Pausa")
	app._home()
	app.menu._activate("dev")
	app.menu._confirm_archer(0)
	app.menu._activate("go")
	app.menu._adjust("bots", 1)
	app.menu.dev_opts.show_banner = true
	app.menu._activate("go")
	app.menu._activate("go")
	_check(not app.state.training and app.state.level == "eclipse_1", "Novo duelo volta às Muralhas")
	app.arena._round()
	app._consume(app.arena.events)
	_check(app.state.round == 2 and app.menu.dev_opts.map_mode == "eclipse_3" and app.active_config.map == "eclipse_3", "Avanço automático atualiza as opções")
	_check(app.level.arena_id == "eclipse_3" and "Rosácea" in app.hud.dev_banner, "Nova rodada atualiza cenário e HUD")
	# Return home -> official Versus must NOT have knight or dev_mode!
	app._home()
	await process_frame
	_check(not app.dev_active and not app.menu.dev_mode, "Voltar ao título desativa Modo Dev")
	_check(app.audio.dev_sfx_kit() == "atual", "Voltar ao título restaura o kit oficial de áudio")
	_check(app.menu.config.characters == Main.Menu.DEFAULT_MATCH.characters and app.hud.dev_opts.is_empty(), "Elenco oficial intacto")
	_check("knight" not in app.menu.config.characters and "sol" not in app.menu.config.characters and "itachi_astra" not in app.menu.config.characters and "itachi_neon" not in app.menu.config.characters and "itachi_opus" not in app.menu.config.characters and "vyra" not in app.menu.config.characters, "Elenco oficial do Versus permanece intacto")
	app.audio.shutdown()
	await create_timer(.35).timeout
	app.queue_free()
	await process_frame
