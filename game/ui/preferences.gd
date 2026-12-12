extends RefCounted

const FILE := "user://preferencias.cfg"
const LAYOUTS := ["mouse", "classic", "platform"]
const DEFAULTS := {
	"layout": "mouse", "music": 4, "sfx": 8, "fullscreen": false, "motion": true,
	"names": true, "muted": false, "vsync": true, "close_view": false,
}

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
		data[k] = clampi(v, 0, 10) if k in ["sfx", "music"] else v
	return data


static func store(data: Dictionary) -> void:
	var file := ConfigFile.new()
	for k in DEFAULTS:
		file.set_value("jogo", k, data.get(k, DEFAULTS[k]))
	if file.save(FILE) != OK:
		push_warning("Não foi possível gravar as preferências.")
