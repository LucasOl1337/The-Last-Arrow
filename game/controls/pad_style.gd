extends RefCounted

## SDL normalizes the positions. Only the device artwork varies.
const FAMILIES := ["auto", "ps", "xbox"]
const NAMES := {"auto": "Automático", "ps": "PlayStation", "xbox": "Xbox"}
const LAYOUTS := ["classic", "triggers"]
const SCHEMES := {"classic": "Clássico", "triggers": "Gatilhos"}


static func identify(device_name: String, guid := "", info := {}, fallback := "xbox") -> String:
	var raw := str(info.get("raw_name", "")).strip_edges().to_lower()
	var name := (device_name + " " + raw).strip_edges().to_lower()
	# Linux SDL GUID stores the USB vendor in bytes 4–5, little endian.
	var vid := int(info.get("vendor_id", 0))
	if vid == 0 and guid.length() == 32:
		vid = (guid.substr(10, 2) + guid.substr(8, 2)).hex_to_int()
	if vid == 0x054c:
		return "ps"
	if vid == 0x045e or "xbox" in name or "x-box" in name:
		return "xbox"
	for key in ["dualsense", "dualshock", "dual shock", "playstation", "ps4 controller", "ps5 controller", "sony interactive"]:
		if key in name:
			return "ps"
	if raw == "wireless controller" or device_name.strip_edges().to_lower() == "wireless controller":
		return "ps"
	return fallback


static func for_device(id: int, override: String, fallback := "xbox") -> String:
	if override in ["ps", "xbox"]:
		return override
	if not Input.get_connected_joypads().has(id):
		return fallback
	return identify(Input.get_joy_name(id), Input.get_joy_guid(id), Input.get_joy_info(id), fallback)


static func label(key: String, family: String) -> String:
	var ps := family == "ps"
	match key:
		"a", "b", "x", "y": return key.to_upper()
		"lb": return "L1" if ps else "LB"
		"rb": return "R1" if ps else "RB"
		"lt": return "L2" if ps else "LT"
		"rt": return "R2" if ps else "RT"
		"menu": return "Options" if ps else "Menu"
		"select": return "Create / Share" if ps else "View"
		"left": return "L" if ps else "LS"
		"right": return "R" if ps else "RS"
	return ""
