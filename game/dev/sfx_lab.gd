extends RefCounted

## Interactive Modo Dev SFX Lab: compare Mizu + Core + UI sound design kits
## side-by-side and spam-test individual cues before promoting any kit.
const DevMode := preload("res://dev/dev_mode.gd")

const CUES := [
	{"id": "cue_mizu_melee", "cue": "mizu_melee", "label": "Katana (Melee)"},
	{"id": "cue_mizu_ult",   "cue": "mizu_ult",   "label": "Ultimate (Eco)"},
	{"id": "cue_echo",       "cue": "echo",       "label": "Sombra (Eco)"},
	{"id": "cue_mizu_dash",  "cue": "mizu_dash",  "label": "Dash (Água)"},
	{"id": "cue_mizu_shoot", "cue": "mizu_shoot", "label": "Flecha (Arco)"},
	{"id": "cue_parry",      "cue": "parry",      "label": "Parry (Lâmina)"},
	{"id": "cue_jump",       "cue": "jump",       "label": "Pulo"},
	{"id": "cue_pickup",     "cue": "pickup",     "label": "Pegar flecha"},
	{"id": "cue_chest_open", "cue": "chest_open", "label": "Abrir baú"},
	{"id": "cue_navigate",   "cue": "navigate",   "label": "Menu navegar"},
	{"id": "cue_accept",     "cue": "accept",     "label": "Menu confirmar"},
]

const LEFT_COL := [
	"cue_mizu_melee", "cue_mizu_ult", "cue_echo",
	"cue_mizu_dash", "cue_mizu_shoot", "cue_parry",
]
const RIGHT_COL := [
	"cue_jump", "cue_pickup", "cue_chest_open",
	"cue_navigate", "cue_accept", "back",
]

var return_page := "tests"
var last_cue := ""
var flash := 0.0
var plays := 0


func open(from_page: String) -> void:
	return_page = from_page
	last_cue = ""
	flash = 0.0
	plays = 0


func tick(dt: float) -> bool:
	if flash <= 0.0:
		return false
	flash = maxf(0.0, flash - dt * 3.2)
	return true


func cue_for_id(item_id: String) -> String:
	for entry in CUES:
		if entry.id == item_id:
			return entry.cue
	return ""


func mark_played(cue: String) -> void:
	last_cue = cue
	flash = 1.0
	plays += 1


func next_focus(current: String, action: String) -> String:
	if current == "sfx_kit":
		if action == "down":
			return LEFT_COL[0]
		if action == "up":
			return "back"
		return current
	var li := LEFT_COL.find(current)
	var ri := RIGHT_COL.find(current)
	if li >= 0:
		match action:
			"right": return RIGHT_COL[li]
			"left": return RIGHT_COL[li]
			"up": return "sfx_kit" if li == 0 else LEFT_COL[li - 1]
			"down": return "sfx_kit" if li == LEFT_COL.size() - 1 else LEFT_COL[li + 1]
	elif ri >= 0:
		match action:
			"left": return LEFT_COL[ri]
			"right": return LEFT_COL[ri]
			"up": return "sfx_kit" if ri == 0 else RIGHT_COL[ri - 1]
			"down": return "sfx_kit" if ri == RIGHT_COL.size() - 1 else RIGHT_COL[ri + 1]
	return "sfx_kit"


func draw(menu) -> void:
	var kit: String = menu.dev_opts.get("sfx_kit", "atual")
	var idx := DevMode.SFX_KITS.find(kit)
	if idx < 0:
		idx = 0
		kit = DevMode.SFX_KITS[0]
	menu._heading("Laboratório de SFX · Mizu", DevMode.SFX_DESCRIPTIONS.get(kit, ""))
	var kit_text := "%d/%d · %s" % [idx + 1, DevMode.SFX_KITS.size(), DevMode.sfx_label(kit)]
	menu._row("sfx_kit", "Kit de SFX", kit_text, Rect2(20, 56, 440, 20), 296)
	menu.write("COMBATE · MIZU", 129, 86, menu.GOLD, 1, menu.CENTER)
	menu.write("BASE · INTERFACE", 351, 86, menu.GOLD, 1, menu.CENTER)
	for row in 6:
		var y := 92 + row * 24
		var left_entry: Dictionary = CUES[row]
		_cue_button(menu, left_entry.id, left_entry.cue, left_entry.label, Rect2(20, y, 214, 20))
		if row < 5:
			var right_entry: Dictionary = CUES[6 + row]
			_cue_button(menu, right_entry.id, right_entry.cue, right_entry.label, Rect2(246, y, 214, 20))
		else:
			menu._button("back", "Voltar", Rect2(246, y, 214, 20), true)
	var hint := "[A] Tocar (pode repetir rápido) · [LB/RB] Trocar kit · [B] Voltar" if menu.using_pad else "[Enter/Clique] Tocar (pode repetir rápido) · [←/→ no topo ou 8] Trocar kit · [Esc] Voltar"
	menu.write(hint, 240, 250, menu.HINT, 1, menu.CENTER)
	if last_cue != "":
		var meter := "● Tocando: %s (%d×)" % [last_cue, plays] if flash > 0.05 else "Último: %s (%d×)" % [last_cue, plays]
		menu.write(meter, 240, 261, menu.GOLD if flash > 0.05 else menu.MUTED, 1, menu.CENTER)


func _cue_button(menu, id: String, cue: String, label: String, r: Rect2) -> void:
	menu._button(id, label, r)
	if last_cue == cue and flash > 0.05:
		var bar_w := maxi(4, roundi(22.0 * flash))
		menu.fill(roundi(r.end.x) - bar_w - 6, roundi(r.position.y) + 7, bar_w, 6, menu.GOLD)
