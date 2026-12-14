extends RefCounted

const Style := preload("res://controls/pad_style.gd")
const FILE := "user://preferencias.cfg"
const LAYOUTS := ["mouse", "classic", "platform"]
const DEFAULTS := {
	"layout": "classic", "music": 4, "sfx": 8, "fullscreen": false, "motion": true,
	"icons": "auto", "pad_layout": "classic", "rumble": true,
	"names": true, "muted": false, "vsync": true,
}

## Keys outside DEFAULTS, such as the old close_view camera, are ignored.
static func read() -> Dictionary:
	var data := DEFAULTS.duplicate()
	var file := ConfigFile.new()
	if file.load(FILE) != OK:
		return data
	for k in data:
		var v: Variant = file.get_value("jogo", k, data[k])
		if typeof(v) != typeof(data[k]):
			continue
		if k == "layout" and v not in LAYOUTS:
			continue
		if k == "icons" and v not in Style.FAMILIES or k == "pad_layout" and v not in Style.LAYOUTS:
			continue
		data[k] = clampi(v, 0, 10) if k in ["sfx", "music"] else v
	return data


static func store(data: Dictionary) -> void:
	var file := ConfigFile.new()
	for k in DEFAULTS:
		file.set_value("jogo", k, data.get(k, DEFAULTS[k]))
	if file.save(FILE) != OK:
		push_warning("Não foi possível gravar as preferências.")
