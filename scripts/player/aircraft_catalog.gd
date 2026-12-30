extends RefCounted
## Registry of selectable GLB aircraft models for Free Flight and the main menu preview.
## Auto-discovers .glb / .gltf models placed in res://assets/models/.

const MODELS_DIR := "res://assets/models"
const DEFAULT_ID := "f35a"

const KNOWN_MODELS := {
	"F35A.glb": {
		"id": "f35a",
		"name": "F-35A LIGHTNING II",
		"short_name": "F-35A",
		"role": "STEALTH MULTIROLE",
		"propulsion": "SINGLE-ENGINE  •  F135",
		"description": "Low-observable airframe with PBR graphite finish, animated flaperons, stabilators, canted rudders, and F135 afterburner.",
		"cockpit_offset": Vector3(0.0, 1.15, -6.50),
		"chase_height": 3.8,
		"chase_distance": 16.5,
		"collision_size": Vector3(10.8, 2.4, 15.8),
		"collision_offset": Vector3(0.0, 0.2, -0.3),
		"muzzle_offsets": [Vector3(-0.85, 0.08, -5.4), Vector3(0.85, 0.08, -5.4)],
		"hardpoint_offsets": [
			Vector3(2.4, -0.45, 1.0),
			Vector3(-2.4, -0.45, 1.0),
			Vector3(3.6, -0.25, 2.2),
			Vector3(-3.6, -0.25, 2.2),
		],
		"exhaust_offsets": [Vector3(0.0, -0.017, 5.97)],
		"exhaust_radius": 0.48,
		"exhaust_length": 5.6,
		"body_vapor_anchor": Vector3(1.50, 0.34, -0.55),
		"tip_vapor_anchor": Vector3(5.32, 0.10, 3.30),
		"exhaust_vapor_anchor": Vector3(0.0, -0.017, 6.00),
		"menu_scale": 2.2,
	},
	"MiG21bis.glb": {
		"id": "mig21bis",
		"name": "MiG-21BIS",
		"short_name": "MiG-21",
		"role": "SUPERSONIC INTERCEPTOR",
		"propulsion": "SINGLE-ENGINE  •  R-25-300",
		"description": "Classic delta-wing Fishbed with 2K airframe livery, animated ailerons, flaps, stabilators, rudder, and R-25 afterburner.",
		"cockpit_offset": Vector3(0.0, 1.12, -4.45),
		"chase_height": 3.5,
		"chase_distance": 15.5,
		"collision_size": Vector3(7.4, 2.5, 15.8),
		"collision_offset": Vector3(0.0, 0.2, -0.5),
		"muzzle_offsets": [Vector3(-0.62, -0.25, -4.2), Vector3(0.62, -0.25, -4.2)],
		"hardpoint_offsets": [
			Vector3(1.65, -0.32, 0.9),
			Vector3(-1.65, -0.32, 0.9),
			Vector3(2.65, -0.28, 1.9),
			Vector3(-2.65, -0.28, 1.9),
		],
		"exhaust_offsets": [Vector3(0.0, -0.02, 6.27)],
		"exhaust_radius": 0.40,
		"exhaust_length": 5.4,
		"body_vapor_anchor": Vector3(1.15, 0.16, 0.40),
		"tip_vapor_anchor": Vector3(3.55, -0.15, 3.20),
		"exhaust_vapor_anchor": Vector3(0.0, -0.02, 6.29),
		"menu_scale": 2.2,
	},
	"MiG21bis_Field.glb": {
		"id": "mig21bis_field",
		"name": "MiG-21BIS FIELD",
		"short_name": "MiG-21 FIELD",
		"role": "SUPERSONIC INTERCEPTOR",
		"propulsion": "SINGLE-ENGINE  •  R-25-300",
		"description": "Field-camouflaged MiG-21bis Fishbed variant with 2K weathered livery, animated ailerons, flaps, stabilators, rudder, and R-25 afterburner.",
		"cockpit_offset": Vector3(0.0, 1.12, -4.45),
		"chase_height": 3.5,
		"chase_distance": 15.5,
		"collision_size": Vector3(7.4, 2.5, 15.8),
		"collision_offset": Vector3(0.0, 0.2, -0.5),
		"muzzle_offsets": [Vector3(-0.62, -0.25, -4.2), Vector3(0.62, -0.25, -4.2)],
		"hardpoint_offsets": [
			Vector3(1.65, -0.32, 0.9),
			Vector3(-1.65, -0.32, 0.9),
			Vector3(2.65, -0.28, 1.9),
			Vector3(-2.65, -0.28, 1.9),
		],
		"exhaust_offsets": [Vector3(0.0, -0.02, 6.27)],
		"exhaust_radius": 0.40,
		"exhaust_length": 5.4,
		"body_vapor_anchor": Vector3(1.15, 0.16, 0.40),
		"tip_vapor_anchor": Vector3(3.55, -0.15, 3.20),
		"exhaust_vapor_anchor": Vector3(0.0, -0.02, 6.29),
		"menu_scale": 2.2,
	},
}


static func get_all() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	var files := _list_model_files()
	files.sort()
	for file_name: String in files:
		list.append(_entry_for_file(file_name))
	return list


static func get_by_id(id: String) -> Dictionary:
	var all := get_all()
	if all.is_empty():
		return {}
	for entry: Dictionary in all:
		if entry.id == id:
			return entry
	for entry: Dictionary in all:
		if entry.id == DEFAULT_ID:
			return entry
	return all[0]


static func _list_model_files() -> Array[String]:
	var found: Dictionary = {}
	# ResourceLoader.list_directory works in both editor and exported builds (Godot 4.4+).
	for raw_name: String in ResourceLoader.list_directory(MODELS_DIR):
		var clean := _normalize_model_filename(raw_name)
		if not clean.is_empty():
			found[clean] = true
	# Also check DirAccess so freshly dropped files appear in editor before re-export.
	var dir := DirAccess.open(MODELS_DIR)
	if dir:
		dir.list_dir_begin()
		var entry := dir.get_next()
		while entry != "":
			if not dir.current_is_dir():
				var clean := _normalize_model_filename(entry)
				if not clean.is_empty():
					found[clean] = true
			entry = dir.get_next()
		dir.list_dir_end()
	var result: Array[String] = []
	for key: String in found.keys():
		result.append(key)
	return result


static func _normalize_model_filename(raw_name: String) -> String:
	var name := raw_name
	if name.ends_with(".import"):
		name = name.trim_suffix(".import")
	if name.ends_with(".remap"):
		name = name.trim_suffix(".remap")
	var lower := name.to_lower()
	if lower.ends_with(".glb") or lower.ends_with(".gltf"):
		return name
	return ""


static func _entry_for_file(file_name: String) -> Dictionary:
	var model_path := MODELS_DIR.path_join(file_name)
	var base: String = file_name.get_basename()
	var fallback_id := base.to_lower().replace(" ", "_").replace("-", "_")
	var entry: Dictionary = {
		"id": fallback_id,
		"name": base.replace("_", " ").to_upper(),
		"short_name": base.to_upper(),
		"role": "CUSTOM AIRFRAME",
		"propulsion": "GLB MODEL",
		"description": "External 3D model loaded from assets/models/%s." % file_name,
		"source_label": "GLB MODEL  •  %s" % file_name,
		"model_path": model_path,
		"cockpit_offset": Vector3(0.0, 1.05, -5.5),
		"chase_height": 3.8,
		"chase_distance": 16.5,
		"collision_size": Vector3(11.5, 2.2, 16.0),
		"collision_offset": Vector3.ZERO,
		"muzzle_offsets": [Vector3(-0.85, 0.05, -5.4), Vector3(0.85, 0.05, -5.4)],
		"hardpoint_offsets": [
			Vector3(2.5, -0.30, 1.0),
			Vector3(-2.5, -0.30, 1.0),
			Vector3(3.8, -0.15, 2.4),
			Vector3(-3.8, -0.15, 2.4),
		],
		"exhaust_offsets": [],
		"exhaust_radius": 0.44,
		"exhaust_length": 5.0,
		"body_vapor_anchor": Vector3.ZERO,
		"tip_vapor_anchor": Vector3.ZERO,
		"exhaust_vapor_anchor": Vector3.ZERO,
		"menu_scale": 2.2,
	}
	if KNOWN_MODELS.has(file_name):
		var meta: Dictionary = KNOWN_MODELS[file_name]
		for k: String in meta.keys():
			entry[k] = meta[k]
		entry["source_label"] = "GLB MODEL  •  %s" % file_name
		entry["model_path"] = model_path
	return entry
