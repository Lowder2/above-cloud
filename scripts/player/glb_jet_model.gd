extends Node3D
## Wrapper for imported .glb/.gltf aircraft models (F-35A, F-14A, etc.).
## Provides:
##   set_afterburner(level)
##   set_control_surfaces(pitch_in, roll_in, yaw_in, brake_in, slow_ratio, delta)
##   set_airspeed(speed, delta) for swing wings
##   spin_engines(power, delta) for propellers and open fans
##   aim_turret(part, yaw, pitch)
##   open_bay(), close_bay(), move_bay(delta) for a weapon bay
##   update_trails(body_level, tip_level, exhaust_level, delta)
##   clear_trails()
##   set_team(team)
##   add_bullet_hole(at, course)
##   clear_bullet_holes()

const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const AFTERBURNER_SHADER := preload("res://shaders/afterburner.gdshader")
const VAPOR_TRAIL_SHADER := preload("res://shaders/vapor_trail.gdshader")
const WING_VAPOR_SHADER := preload("res://shaders/wing_vapor.gdshader")
const PROPELLER_BLUR := preload("res://shaders/propeller_blur.gdshader")
const HULL_SHADER := preload("res://shaders/jet_hull.gdshader")
const SPARK_SHADER := preload("res://shaders/jet_spark.gdshader")
const FAR_MESH := preload("res://scripts/world/far_jet_mesh.gd")
const BULLET_HOLES := preload("res://scripts/fx/bullet_holes.gd")
const HOLE_SEARCH := 8.0 # Metres before and behind the place a round struck.
const HOLE_TRIES := 6
const TRAIL_HISTORY := 0.55
const OCCLUSION_IN_SUN := 0.4 # How much baked occlusion also dims direct light. Real shadows do the rest.
# AI jets leave longer, denser wingtip trails. Sampling them less often keeps them cheap.
const AI_TRAIL_HISTORY := 1.4
const AI_TRAIL_INTERVAL := 0.05
const AI_TRAIL_OPACITY := 0.62
const AI_TRAIL_THINNEST := 0.0009 # Half width per meter of range, about a pixel.
const VAPOR_FLOW := 34.0 # Meters per second. True airspeed would only strobe.
# Moving parts, found by node name. Each turns around its own local axes from the pose it was modelled in.
const PARTS := ["wing_l", "wing_r", "flaperon_l", "flaperon_r", "aileron_l", "aileron_r", "flap_l", "flap_r",
	"spoiler_l", "spoiler_r", "elevoninner_l", "elevoninner_r", "elevonouter_l", "elevonouter_r", "canard_l", "canard_r",
	"stabilator_l", "stabilator_r", "rudder_l", "rudder_r", "rudder", "airbrake",
	"flapinner_l", "flapinner_r", "flapouter_l", "flapouter_r", "upper_l", "upper_r", "lower_l", "lower_r",
	"bay_main_l", "bay_main_r", "fan_l", "fan_r", "prop_l_inner", "prop_l_outer", "prop_r_inner", "prop_r_outer"]
const SPLIT_AILERON := 44.0 # Degrees that each half of the ailerons of an A-10 opens as an airbrake.
## Radians per second. Any faster, and the blades would seem to stand still or turn backward.
const PROPELLER_SPEED := 41.0
const FAN_SPEED := 30.0
const PART_ALIASES := {"elevator_l": "stabilator_l", "elevator_r": "stabilator_r"}
# Swing wings move at about twice the real rate, to keep up with how fast these jets accelerate.
const SWEEP_RATE := 0.26 # Radians per second.
const SWEEP_ACCEL := 0.9
# How far the wings may be swept back, in degrees, before other surfaces must stay clear of them.
const FLAP_LOCK := Vector2(4.0, 20.0) # Flaps fade out, or they would cut into the body.
const SPOILER_LOCK := Vector2(34.0, 42.0) # The F-14 rolls with its tail alone past 62 degrees of sweep.
const TAIL_LIMIT := Vector2(38.0, 48.0) # From here the tail lies under the wing...
const TAIL_TRAVEL := Vector2(26.0, 9.0) # ...and may only move this far.

# A weapon bay (J-20) snaps open as a missile leaves and closes a while after the last one.
const BAY_ANGLE := 88.0 # Degrees.
const BAY_OPENING := 0.15 # Seconds.
const BAY_CLOSING := 0.6
const BAY_HOLD := 0.9

# Landing gear, where the model has it. Gear_Down holds the legs, wheels, wells and open doors,
# Gear_Up the closed doors. Only one of them shows, and in flight that is always Gear_Up.
const GEAR_DOWN := "gear_down"
const GEAR_UP := "gear_up"

var aircraft_spec: Dictionary = {}
var _gear_down: Node3D
var _gear_up: Node3D
var _plain_gear := false # Made here, since the model has none.

var _model_root: Node3D
var _loaded_ok := false

var _parts: Dictionary[String, Node3D] = {}
var _rests: Dictionary[String, Transform3D] = {}
var _sweep := 0.0 # Radians back from the pose in the model.
var _sweep_speed := 0.0

var _surf_pitch := 0.0
var _surf_roll := 0.0
var _surf_yaw := 0.0
var _surf_brake := 0.0
var _surf_flap := 0.0
var _bay := 0.0 # From 0 when closed to 1.
var _bay_left := 0.0 # Seconds until it closes.

# Afterburner FX
var _flame_meshes: Array[MeshInstance3D] = []
var _burner_lights: Array[OmniLight3D] = []
var _core_materials: Array[StandardMaterial3D] = []
var _core_base_energies: Array[float] = []

# Only AI jets have a team. The player's own aircraft keeps its imported materials.
var _team := -1.0
var _painted: Array[MeshInstance3D] = []
var _spark: MeshInstance3D
static var _hulls := {} # Imported material to its jet_hull counterpart.
static var _spark_mesh: ArrayMesh

var _holes: Dictionary[MeshInstance3D, BULLET_HOLES] = {} # On each part that has any.
static var _hole_rng := RandomNumberGenerator.new() # Keeps the show out of the gameplay rolls.

# Vapor & exhaust trails
class TrailSample:
	var pose: Transform3D
	var tip: Vector3 # Swing wings move the wingtip.
	var strength: Vector2 # Wingtips, exhaust.
	var age := 0.0

var _trail_samples: Array[TrailSample] = []
var _trail_history := TRAIL_HISTORY
var _trail_interval := 0.0
var _trail_thinnest := 0.0
var _trail_mesh := ImmediateMesh.new()
var _trail_styles: Array[Dictionary] = []
var _tip_spread: Vector3
var _tip_anchor: Vector3
var _wing_vapor: MeshInstance3D
var _wing_vapor_level := 0.0
var _wing_vapor_flow := float(get_instance_id() % 1000) * 0.1


func configure(spec: Dictionary) -> void:
	aircraft_spec = spec


func _ready() -> void:
	_load_model()
	var exhaust_positions := _resolve_exhaust_positions()
	_build_afterburners(exhaust_positions)
	_build_trails(exhaust_positions)
	set_afterburner(0.0)


## 0 for an ally and 1 for an enemy makes the jet easier to see. See jet_presence.gdshaderinc.
## A negative team restores the plain aircraft.
func set_team(team: float) -> void:
	var shown := team >= 0.0
	if shown != (_team >= 0.0):
		for part in _painted:
			for surface in part.mesh.get_surface_count():
				var imported := part.mesh.surface_get_material(surface)
				if _is_paint(imported):
					part.set_surface_override_material(surface, _hull_for(imported) if shown else null)
	_team = team
	if not shown:
		if _spark:
			_spark.hide()
		return
	for part in _painted:
		part.set_instance_shader_parameter("team", team)
	if _spark == null:
		_build_spark()
	_spark.show()
	_spark.set_instance_shader_parameter("team", team)
	_trail_history = AI_TRAIL_HISTORY
	_trail_interval = AI_TRAIL_INTERVAL
	_trail_thinnest = AI_TRAIL_THINNEST
	_trail_styles[0].lifetime = AI_TRAIL_HISTORY
	_trail_styles[0].color.a = AI_TRAIL_OPACITY


func _is_paint(material: Material) -> bool:
	return material is StandardMaterial3D and material.albedo_texture != null \
		and material.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and not material.emission_enabled


func _hull_for(source: StandardMaterial3D) -> ShaderMaterial:
	if not _hulls.has(source):
		var hull := ShaderMaterial.new()
		hull.shader = HULL_SHADER
		hull.set_shader_parameter("albedo", source.albedo_color)
		hull.set_shader_parameter("paint", source.albedo_texture)
		hull.set_shader_parameter("orm", source.roughness_texture)
		hull.set_shader_parameter("seams", source.normal_texture)
		hull.set_shader_parameter("occlusion", source.ao_texture)
		hull.set_shader_parameter("occlusion_in_sun", OCCLUSION_IN_SUN)
		hull.set_shader_parameter("metallic", source.metallic)
		hull.set_shader_parameter("roughness", source.roughness)
		hull.set_shader_parameter("seam_depth", source.normal_scale)
		_hulls[source] = hull
	return _hulls[source]


func _build_spark() -> void:
	if _spark_mesh == null:
		_spark_mesh = ArrayMesh.new()
		_spark_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, FAR_MESH.spark_arrays())
	var material := ShaderMaterial.new()
	material.shader = SPARK_SHADER
	material.render_priority = 102
	material.set_shader_parameter("exhaust", CATALOG.exhaust_center(aircraft_spec))
	_spark = MeshInstance3D.new()
	_spark.mesh = _spark_mesh
	_spark.material_override = material
	_spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The sprites outgrow the jet at long range.
	_spark.custom_aabb = AABB(Vector3.ONE * -180.0, Vector3.ONE * 360.0)
	add_child(_spark)


func is_loaded() -> bool:
	return _loaded_ok


func _load_model() -> void:
	var model_path: String = aircraft_spec.get("model_path", "")
	if model_path.is_empty():
		push_warning("glb_jet_model: missing model_path in aircraft_spec")
		return
	var packed := ResourceLoader.load(model_path) as PackedScene
	if packed == null:
		push_warning("glb_jet_model: failed to load '%s'. Open the project in Godot to import the .glb file." % model_path)
		return
	_model_root = packed.instantiate() as Node3D
	if _model_root == null:
		push_warning("glb_jet_model: root of '%s' is not a Node3D." % model_path)
		return
	_model_root.name = "ModelRoot"
	add_child(_model_root)
	_loaded_ok = true
	_inspect_nodes(_model_root)
	lower_gear(false)
	for part: String in _parts:
		if part.begins_with("prop_") and _parts[part] is MeshInstance3D:
			_add_blur(_parts[part])


func _inspect_nodes(root: Node) -> void:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for child in node.get_children():
			stack.append(child)

		if node is Node3D:
			var part: String = node.name.to_lower()
			part = PART_ALIASES.get(part, part)
			if (PARTS.has(part) or part.ends_with("_yaw") or part.ends_with("_pitch")) and not _parts.has(part):
				_parts[part] = node
				_rests[part] = node.transform
			elif part == GEAR_DOWN:
				_gear_down = node
			elif part == GEAR_UP:
				_gear_up = node

		if node is MeshInstance3D:
			var mi := node as MeshInstance3D
			_polish_mesh_instance(mi)


## Marks the paint near the place a round struck, and returns where. Both are in the aircraft's
## space. Rounds from straight behind would only mark the nozzles, so they are spread along the
## airframe and over its upper and lower sides. Others stay on the side they came from.
func add_bullet_hole(at: Vector3, course: Vector3) -> Vector3:
	var boxes := CATALOG.hull_boxes(aircraft_spec)
	for i in HOLE_TRIES:
		var along := absf(course.z)
		var spot := at + course * _hole_rng.randf_range(0.0, 10.0) * along
		spot += Vector3(_hole_rng.randfn(0.0, 1.4) * along, 0.0, _hole_rng.randfn(0.0, 1.5))
		var nearest := Vector3.INF
		for box in boxes:
			var inside := spot.clamp(box.position, box.end)
			if inside.distance_squared_to(spot) < nearest.distance_squared_to(spot):
				nearest = inside
		var side := signf(course.y) if absf(course.y) > 0.2 else (-1.0 if _hole_rng.randf() < 0.7 else 1.0)
		var into := (course * Vector3(1.0, 1.0, 0.4) + Vector3(0.0, side * along, 0.0)).normalized()
		var hit := _find_paint(nearest - into * HOLE_SEARCH, nearest + into * HOLE_SEARCH)
		if hit.is_empty() or hit.normal.dot(into) > -0.35:
			continue # Too flat, where a hole would stick out over an edge.
		var part: MeshInstance3D = hit.part
		if not _holes.has(part):
			_holes[part] = BULLET_HOLES.new()
			part.add_child(_holes[part])
		_holes[part].add(_local_transform_to_self(part).affine_inverse(), hit.position, hit.normal, _hole_rng)
		return hit.position
	return at


## The first painted surface on a line, in the aircraft's space.
func _find_paint(from: Vector3, to: Vector3) -> Dictionary:
	var best := {}
	var nearest := INF
	for part in _painted:
		if _gear_down and _gear_down.is_ancestor_of(part):
			continue
		var pose := _local_transform_to_self(part)
		var into := pose.affine_inverse()
		if part.mesh.get_aabb().intersects_segment(into * from, into * to) == null:
			continue
		var hit := part.mesh.generate_triangle_mesh().intersect_segment(into * from, into * to)
		if hit.is_empty():
			continue
		var place: Vector3 = pose * (hit.position as Vector3)
		if from.distance_to(place) < nearest:
			nearest = from.distance_to(place)
			var normal := (pose.basis.inverse().transposed() * (hit.normal as Vector3)).normalized()
			if normal.dot(to - from) > 0.0:
				normal = -normal
			best = {"part": part, "position": place, "normal": normal}
	return best


func clear_bullet_holes() -> void:
	for holes: BULLET_HOLES in _holes.values():
		holes.clear()


func has_gear() -> bool:
	return _gear_down != null and not _plain_gear


func lower_gear(down: bool) -> void:
	if down and _gear_down == null and _loaded_ok:
		_build_plain_gear()
	if _gear_down:
		_gear_down.visible = down
	if _gear_up:
		_gear_up.visible = not down


## Simple legs and wheels for a model without any, such as the B-29.
func _build_plain_gear() -> void:
	_plain_gear = true
	_gear_down = Node3D.new()
	_gear_down.name = "PlainGear"
	add_child(_gear_down)
	var nozzles: Array = aircraft_spec.get("exhaust_offsets", [])
	var side: float = nozzles.reduce(func(least, at): return minf(least, absf(at.x)), 4.3) if nozzles else 2.0
	var length: float = aircraft_spec.collision_size.z
	var belly: float = aircraft_spec.collision_offset.y - aircraft_spec.collision_size.y * 0.5
	var ground := belly - 2.1
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.42, 0.44, 0.46)
	metal.roughness = 0.5
	var rubber := StandardMaterial3D.new()
	rubber.albedo_color = Color(0.03, 0.03, 0.03)
	for spot: Vector3 in [Vector3(0.0, 0.52, -length * 0.3), Vector3(side, 0.72, 0.8), Vector3(-side, 0.72, 0.8)]:
		var leg := CylinderMesh.new()
		leg.top_radius = 0.16
		leg.bottom_radius = 0.16
		leg.height = 0.6 - ground - spot.y
		leg.material = metal
		_add_gear_part(leg, Vector3(spot.x, ground + spot.y + leg.height * 0.5, spot.z), 0.0)
		for twin: float in [-0.42, 0.42]:
			var wheel := CylinderMesh.new()
			wheel.top_radius = spot.y
			wheel.bottom_radius = spot.y
			wheel.height = 0.4
			wheel.radial_segments = 20
			wheel.material = rubber
			_add_gear_part(wheel, Vector3(spot.x + twin, ground + spot.y, spot.z), PI * 0.5)


func _add_gear_part(mesh: Mesh, at: Vector3, turn: float) -> void:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.position = at
	part.rotation.z = turn
	_gear_down.add_child(part)


## Where a moving part turns, in the aircraft's space. Zero without such a part.
func hinge(part: String) -> Vector3:
	return _local_transform_to_self(_parts[part]).origin if _parts.has(part) else Vector3.ZERO


## The height of the ground under the wheels, in the aircraft's space.
func wheel_height() -> float:
	var lowest := INF
	for part: Node in [_gear_down] + _gear_down.find_children("*", "MeshInstance3D", true, false):
		if part is MeshInstance3D and part.mesh:
			lowest = minf(lowest, (_local_transform_to_self(part) * part.mesh.get_aabb()).position.y)
	return lowest


## Where the tyres touch the ground, in the aircraft's space seen from above. Twin wheels on one
## leg count as one.
func wheel_contacts() -> Array[Rect2]:
	var contacts: Array[Rect2] = []
	var ground := wheel_height()
	for part: Node in [_gear_down] + _gear_down.find_children("*", "MeshInstance3D", true, false):
		if not (part is MeshInstance3D and part.mesh):
			continue
		var pose := _local_transform_to_self(part)
		for surface in part.mesh.get_surface_count():
			for vertex: Vector3 in part.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
				var point := pose * vertex
				if point.y > ground + 0.03:
					continue
				var at := Vector2(point.x, point.z)
				var known := contacts.find_custom(func(contact): return contact.get_center().distance_to(at) < 0.6)
				if known < 0:
					contacts.append(Rect2(at, Vector2.ZERO))
				else:
					contacts[known] = contacts[known].expand(at)
	return contacts


## The underside of the airframe straight above a point, or 0 where there is none.
func belly_height(x: float, z: float) -> float:
	var hull := _model_root.find_child("Airframe", true, false) as MeshInstance3D
	if hull == null:
		return 0.0
	var pose := _local_transform_to_self(hull)
	var hit := hull.mesh.generate_triangle_mesh().intersect_ray(pose.affine_inverse() * Vector3(x, -10.0, z), pose.basis.inverse() * Vector3.UP)
	return 0.0 if hit.is_empty() else (pose * (hit.position as Vector3)).y


func _polish_mesh_instance(mi: MeshInstance3D) -> void:
	var lname := mi.name.to_lower()
	var is_canopy := lname.contains("canopy") or lname.contains("glass")
	if is_canopy:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	else:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

	if mi.mesh == null:
		return
	for surf_idx in mi.mesh.get_surface_count():
		var mat := mi.get_active_material(surf_idx)
		if _is_paint(mat):
			mat.ao_light_affect = OCCLUSION_IN_SUN
			if not _painted.has(mi):
				_painted.append(mi)
		if mat is StandardMaterial3D:
			var mname := mat.resource_name.to_lower()
			if mname.contains("core") or (lname.contains("nozzle") and mat.emission_enabled):
				var unique := mat.duplicate() as StandardMaterial3D
				mi.set_surface_override_material(surf_idx, unique)
				_core_materials.append(unique)
				_core_base_energies.append(maxf(unique.emission_energy_multiplier, 0.8))
			elif mname.contains("smoke") or mname.contains("glass") or is_canopy:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _compute_model_aabb() -> AABB:
	var has_box := false
	var combined := AABB()
	if _model_root == null:
		return AABB(Vector3(-5.35, -0.9, -8.15), Vector3(10.7, 3.6, 15.7))
	var stack: Array[Node] = [_model_root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for child in node.get_children():
			stack.append(child)
		if node is MeshInstance3D and node.mesh != null:
			var local_xform := _local_transform_to_self(node)
			var aabb: AABB = local_xform * node.mesh.get_aabb()
			if not has_box:
				combined = aabb
				has_box = true
			else:
				combined = combined.merge(aabb)
	if not has_box:
		return AABB(Vector3(-5.35, -0.9, -8.15), Vector3(10.7, 3.6, 15.7))
	return combined


func _resolve_exhaust_positions() -> Array[Vector3]:
	var positions: Array[Vector3] = []
	# Prefer explicit marker node(s) inside the imported GLB (e.g. Exhaust_FX).
	if _model_root != null:
		var stack: Array[Node] = [_model_root]
		while not stack.is_empty():
			var node: Node = stack.pop_back()
			for child in node.get_children():
				stack.append(child)
			if node is Node3D and node.name.to_lower().begins_with("exhaust_fx"):
				positions.append(_local_transform_to_self(node).origin)
	if not positions.is_empty():
		return positions

	# Fall back to catalog spec if provided.
	var spec_exhausts: Array = aircraft_spec.get("exhaust_offsets", [])
	for p in spec_exhausts:
		if p is Vector3:
			positions.append(p)
	if not positions.is_empty():
		return positions

	# Last resort: rear center of AABB.
	var box := _compute_model_aabb()
	positions.append(Vector3(0.0, box.get_center().y * 0.2, box.end.z))
	return positions


func _local_transform_to_self(node: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != self:
		if cur is Node3D:
			xf = cur.transform * xf
		cur = cur.get_parent()
	return xf


func _build_afterburners(exhaust_positions: Array[Vector3]) -> void:
	if not aircraft_spec.get("afterburner", true):
		return
	var base_radius: float = float(aircraft_spec.get("exhaust_radius", 0.46))
	var base_length: float = float(aircraft_spec.get("exhaust_length", 5.4))
	var plume_bounds := BoxMesh.new()
	plume_bounds.size = Vector3(2.0, 2.0, 1.0)

	for i in exhaust_positions.size():
		var origin := exhaust_positions[i]

		var material := ShaderMaterial.new()
		material.shader = AFTERBURNER_SHADER
		material.set_shader_parameter("phase_offset", float(i) * 2.1)

		# The shader draws the exhaust inside this volume, with local +Z aft.
		var plume := MeshInstance3D.new()
		plume.mesh = plume_bounds
		plume.position = origin + Vector3(0.0, 0.0, base_length * 0.5)
		plume.scale = Vector3(base_radius * 1.25, base_radius * 1.25, base_length)
		plume.material_override = material
		plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(plume)
		_flame_meshes.append(plume)

		# Dynamic engine exhaust light.
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.54, 0.22)
		light.omni_range = 10.5
		light.light_energy = 0.0
		light.position = Vector3(origin.x, origin.y, origin.z + 1.1)
		light.shadow_enabled = false
		add_child(light)
		_burner_lights.append(light)


func set_afterburner(level: float) -> void:
	var lv := clampf(level, 0.0, 1.0)
	var active := lv > 0.015
	for flame in _flame_meshes:
		flame.visible = active
		var material := flame.material_override as ShaderMaterial
		material.set_shader_parameter("ab_level", lv)
	for light in _burner_lights:
		light.visible = active
		light.light_energy = lv * 4.2
	for i in _core_materials.size():
		var mat := _core_materials[i]
		var base_e := _core_base_energies[i]
		mat.emission_energy_multiplier = lerpf(base_e * 0.65, base_e * 4.2, lv)
		mat.emission = Color(1.0, lerpf(0.22, 0.56, lv), lerpf(0.04, 0.24, lv))
	if _spark:
		_spark.set_instance_shader_parameter("burner", lv)


## Cold, dark engines for an aircraft that is only on display.
func shut_down() -> void:
	set_afterburner(0.0)
	for material in _core_materials:
		material.emission_enabled = false
		material.albedo_color = Color(0.07, 0.065, 0.06)


func set_control_surfaces(pitch_in: float, roll_in: float, yaw_in: float, brake_in: float, slow_ratio: float, delta: float) -> void:
	var rate := 1.0 - exp(-12.0 * delta)
	_surf_pitch = lerpf(_surf_pitch, clampf(pitch_in, -1.0, 1.0), rate)
	_surf_roll = lerpf(_surf_roll, clampf(roll_in, -1.0, 1.0), rate)
	_surf_yaw = lerpf(_surf_yaw, clampf(yaw_in, -1.0, 1.0), rate)
	_surf_brake = lerpf(_surf_brake, clampf(brake_in, 0.0, 1.0), 1.0 - exp(-6.0 * delta))
	var target_flap := clampf(slow_ratio * 0.85 + _surf_brake * 0.55 + maxf(_surf_pitch, 0.0) * 0.25, 0.0, 1.0)
	_surf_flap = lerpf(_surf_flap, target_flap, 1.0 - exp(-5.0 * delta))

	# Positive angles around local X lower the trailing edge. Positive roll input rolls left.
	var swept := rad_to_deg(_sweep)
	var flap := _surf_flap * (1.0 - smoothstep(FLAP_LOCK.x, FLAP_LOCK.y, swept))

	# Combined flaperons (e.g. F-35A): roll plus flap droop.
	_turn("flaperon_r", _surf_roll * 22.0 + flap * 22.0)
	_turn("flaperon_l", -_surf_roll * 22.0 + flap * 22.0)
	# Separate ailerons and trailing-edge flaps (e.g. MiG-21bis).
	_turn("aileron_r", _surf_roll * 22.0)
	_turn("aileron_l", -_surf_roll * 22.0)
	_turn("flap_r", flap * 28.0)
	_turn("flap_l", flap * 28.0)

	# Spoilers (F-14A) rise on the wing that should drop.
	var spoil := 42.0 * (1.0 - smoothstep(SPOILER_LOCK.x, SPOILER_LOCK.y, swept))
	_turn("spoiler_r", minf(_surf_roll, 0.0) * spoil)
	_turn("spoiler_l", -maxf(_surf_roll, 0.0) * spoil)

	# Elevons (Typhoon) share pitch and roll. The foreplanes raise their leading edge to pitch up.
	for side: String in ["r", "l"]:
		var roll := _surf_roll if side == "r" else -_surf_roll
		_turn("elevoninner_" + side, -_surf_pitch * 14.0 + roll * 10.0)
		_turn("elevonouter_" + side, -_surf_pitch * 10.0 + roll * 16.0)
		_turn("canard_" + side, _surf_pitch * 18.0)
		# All-moving stabilators: pitch up raises the trailing edge, and roll turns them apart.
		var limit := clampf(remap(swept, TAIL_LIMIT.x, TAIL_LIMIT.y, TAIL_TRAVEL.x, TAIL_TRAVEL.y), TAIL_TRAVEL.y, 30.0)
		var tail_roll := 0.0 if aircraft_spec.get("hinged_elevators", false) else roll * 8.0
		_turn("stabilator_" + side, clampf(-_surf_pitch * 22.0 + tail_roll, -limit, limit))
		# Ailerons in two halves (A-10) roll together and open apart as an airbrake.
		var open := _surf_brake * SPLIT_AILERON
		_turn("upper_" + side, roll * 20.0 * (1.0 - _surf_brake * 0.5) - open)
		_turn("lower_" + side, roll * 20.0 * (1.0 - _surf_brake * 0.5) + open)
		_turn("flapinner_" + side, flap * 20.0)
		_turn("flapouter_" + side, flap * 20.0)

	# Rudder(s): local X is the exact swept (and canted) hinge axis pointing up-and-aft.
	# Yaw left (_surf_yaw > 0) swings trailing edges LEFT (-angle). Without an airbrake, twin rudders toe inward instead.
	var toe := 0.0 if _parts.has("airbrake") or _parts.has("upper_l") else _surf_brake * 12.0
	_turn("rudder_l", -_surf_yaw * 24.0 + toe)
	_turn("rudder_r", -_surf_yaw * 24.0 - toe)
	_turn("rudder", -_surf_yaw * 24.0)
	_turn("airbrake", _surf_brake * float(aircraft_spec.get("airbrake_angle", 0.0)), aircraft_spec.get("airbrake_hinge", Vector3.ZERO))


func _turn(part: String, degrees: float, hinge := Vector3.ZERO) -> void:
	if _parts.has(part):
		var turn := Basis(Vector3.RIGHT, deg_to_rad(degrees))
		_parts[part].transform = _rests[part] * Transform3D(turn, hinge - turn * hinge)


## For a missile that leaves now. Nothing happens on a model without a bay.
func open_bay() -> void:
	_bay_left = BAY_OPENING + BAY_HOLD


## At once.
func close_bay() -> void:
	_bay_left = 0.0
	_bay = 0.0
	_turn_bay()


func move_bay(delta: float) -> void:
	if _bay_left <= 0.0 and _bay <= 0.0:
		return
	_bay_left -= delta
	_bay = move_toward(_bay, 1.0 if _bay_left > 0.0 else 0.0, delta / (BAY_OPENING if _bay_left > 0.0 else BAY_CLOSING))
	_turn_bay()


func _turn_bay() -> void:
	var angle := BAY_ANGLE * smoothstep(0.0, 1.0, _bay)
	_turn("bay_main_r", angle)
	_turn("bay_main_l", -angle)


## Turn whatever spins in the open. Power goes from 0 to 1.
func spin_engines(power: float, delta: float) -> void:
	for part: String in _parts:
		var speed := PROPELLER_SPEED if part.begins_with("prop_") else FAN_SPEED if part.begins_with("fan_") else 0.0
		if speed > 0.0:
			_parts[part].rotate_object_local(Vector3.BACK, -speed * lerpf(0.7, 1.0, power) * delta)


## The disc a turning propeller looks like. Single blades alone would seem to jump or stand still.
func _add_blur(propeller: MeshInstance3D) -> void:
	var span := propeller.mesh.get_aabb()
	var disc := MeshInstance3D.new()
	disc.name = "Blur"
	disc.mesh = QuadMesh.new()
	disc.mesh.size = Vector2.ONE * maxf(span.size.x, span.size.y)
	disc.position.z = span.get_center().z
	var blur := ShaderMaterial.new()
	blur.shader = PROPELLER_BLUR
	disc.material_override = blur
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	propeller.add_child(disc)


## Point the barrels of a turret, in radians from straight ahead of it. Positive yaw is to its
## left and positive pitch is up.
func aim_turret(part: String, yaw: float, pitch: float) -> void:
	part = part.to_lower()
	if _parts.has(part + "_yaw"):
		_parts[part + "_yaw"].basis = _rests[part + "_yaw"].basis * Basis(Vector3.UP, yaw)
	if _parts.has(part + "_pitch"):
		_parts[part + "_pitch"].basis = Basis(Vector3.RIGHT, pitch)


## Sweep the wings to suit the airspeed. Without a delta they take the position at once.
func set_airspeed(speed: float, delta := INF) -> void:
	if not aircraft_spec.has("wing_sweep") or not _parts.has("wing_r"):
		return
	var goal := CATALOG.wing_sweep(aircraft_spec, speed)
	if is_inf(delta):
		_sweep = goal
		_sweep_speed = 0.0
	else:
		# Ease in and out of the motion like a hydraulic drive.
		var wanted := clampf((goal - _sweep) * 3.0, -SWEEP_RATE, SWEEP_RATE)
		_sweep_speed = move_toward(_sweep_speed, wanted, SWEEP_ACCEL * delta)
		_sweep += _sweep_speed * delta
	_parts.wing_r.basis = _rests.wing_r.basis * Basis(Vector3.UP, -_sweep)
	_parts.wing_l.basis = _rests.wing_l.basis * Basis(Vector3.UP, _sweep)
	_tip_anchor = _tip_at(_sweep)
	(_wing_vapor.material_override as ShaderMaterial).set_shader_parameter("tip", _tip_anchor)


## How far swing wings are back, in radians.
func sweep() -> float:
	return _sweep


## The right wingtip in the aircraft's space, at this sweep.
func _tip_at(sweep: float) -> Vector3:
	if not _parts.has("wing_r"):
		return _tip_spread
	var hinge := _local_transform_to_self(_parts.wing_r).origin
	return hinge + (_tip_spread - hinge).rotated(Vector3.UP, -sweep)


func _build_trails(exhaust_positions: Array[Vector3]) -> void:
	var box := _compute_model_aabb()
	var body_anchor: Vector3 = aircraft_spec.get("body_vapor_anchor", Vector3.ZERO)
	if body_anchor == Vector3.ZERO:
		body_anchor = Vector3(box.size.x * 0.14, 0.32, box.position.z + box.size.z * 0.45)
	var tip_anchor: Vector3 = aircraft_spec.get("tip_vapor_anchor", Vector3.ZERO)
	if tip_anchor == Vector3.ZERO:
		tip_anchor = Vector3(absf(box.end.x) * 0.99, 0.08, box.position.z + box.size.z * 0.68)
	_tip_spread = tip_anchor
	_tip_anchor = tip_anchor
	var exhaust_anchor: Vector3 = aircraft_spec.get("exhaust_vapor_anchor", Vector3.ZERO)
	if exhaust_anchor == Vector3.ZERO:
		if not exhaust_positions.is_empty():
			exhaust_anchor = exhaust_positions[0]
		else:
			exhaust_anchor = Vector3(0.0, 0.0, box.end.z)

	_trail_styles = [
		{ "mirrored": true, "lifetime": TRAIL_HISTORY, "width": Vector2(0.10, 0.95), "color": Color(0.84, 0.88, 0.93, 0.42) },
		{ "anchor": exhaust_anchor, "mirrored": absf(exhaust_anchor.x) > 0.08, "lifetime": 0.14, "width": Vector2(0.28, 0.72), "color": Color(0.83, 0.87, 0.94, 0.16) },
	]

	var trails := MeshInstance3D.new()
	trails.mesh = _trail_mesh
	trails.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var vapor_mat := ShaderMaterial.new()
	vapor_mat.shader = VAPOR_TRAIL_SHADER
	trails.material_override = vapor_mat
	add_child(trails)
	_build_wing_vapor(body_anchor, tip_anchor)


func _build_wing_vapor(root: Vector3, tip: Vector3) -> void:
	# Leave room for the tips of swing wings in both end positions.
	var rear := maxf(tip.z, _tip_at(CATALOG.wing_sweep(aircraft_spec, INF)).z)
	var from := Vector3(-tip.x - 0.4, minf(root.y, tip.y) - 0.5, root.z - 2.6)
	var to := Vector3(tip.x + 0.4, root.y + 2.6, rear + 7.0)
	var box := BoxMesh.new()
	box.size = to - from
	# Bake the offset into the mesh so the shader works in the jet's own space.
	var arrays := box.get_mesh_arrays()
	var corners: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in corners.size():
		corners[i] += (from + to) * 0.5
	arrays[Mesh.ARRAY_VERTEX] = corners
	var volume := ArrayMesh.new()
	volume.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var material := ShaderMaterial.new()
	material.shader = WING_VAPOR_SHADER
	material.set_shader_parameter("root", root)
	material.set_shader_parameter("tip", tip)
	material.set_shader_parameter("box_from", from)
	material.set_shader_parameter("box_to", to)
	_wing_vapor = MeshInstance3D.new()
	_wing_vapor.mesh = volume
	_wing_vapor.material_override = material
	_wing_vapor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_wing_vapor.visible = false
	add_child(_wing_vapor)


func _update_wing_vapor(level: float, delta: float) -> void:
	# Condensation snaps in with the pull and lingers for a moment after it.
	_wing_vapor_level = lerpf(_wing_vapor_level, level, 1.0 - exp(-(14.0 if level > _wing_vapor_level else 5.0) * delta))
	_wing_vapor.visible = _wing_vapor_level > 0.02
	if _wing_vapor.visible:
		_wing_vapor_flow = fmod(_wing_vapor_flow + VAPOR_FLOW * delta, 10000.0)
		var material := _wing_vapor.material_override as ShaderMaterial
		material.set_shader_parameter("level", _wing_vapor_level)
		material.set_shader_parameter("flow", _wing_vapor_flow)


func update_trails(body_level: float, tip_level: float, exhaust_level: float, delta: float) -> void:
	_update_wing_vapor(body_level, delta)
	for sample in _trail_samples:
		sample.age += delta
	while not _trail_samples.is_empty() and _trail_samples.back().age >= _trail_history:
		_trail_samples.pop_back()

	# The newest sample follows the jet until it is an interval away from the last one.
	if _trail_samples.size() < 2 or _trail_samples[1].age >= _trail_interval + delta * 0.5:
		_trail_samples.push_front(TrailSample.new())
	var newest := _trail_samples[0]
	newest.age = 0.0
	newest.pose = global_transform
	newest.tip = _tip_anchor
	newest.strength = Vector2(tip_level, exhaust_level)

	_trail_mesh.clear_surfaces()
	var camera := get_viewport().get_camera_3d()
	if _trail_samples.size() < 2 or camera == null:
		return

	var to_local_space := global_transform.affine_inverse()
	var eye := to_local_space * camera.global_position
	for channel in _trail_styles.size():
		var style: Dictionary = _trail_styles[channel]
		var lifetime: float = style.lifetime
		if _trail_samples[1].age < lifetime and _has_visible_trail(channel, lifetime):
			if style.mirrored:
				_draw_trail(channel, -1.0, eye, to_local_space)
				_draw_trail(channel, 1.0, eye, to_local_space)
			else:
				_draw_trail(channel, 1.0, eye, to_local_space)


func _has_visible_trail(channel: int, lifetime: float) -> bool:
	for sample in _trail_samples:
		if sample.age >= lifetime:
			break
		if sample.strength[channel] > 0.0:
			return true
	return false


func _draw_trail(channel: int, side: float, eye: Vector3, to_local_space: Transform3D) -> void:
	var style: Dictionary = _trail_styles[channel]
	var lifetime: float = style.lifetime
	var width_range: Vector2 = style.width
	var tint: Color = style.color

	_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var previous_across := Vector3.ZERO
	for sample in _trail_samples:
		if sample.age >= lifetime:
			break
		var progress := sample.age / lifetime
		var pose := to_local_space * sample.pose
		var anchor: Vector3 = sample.tip if channel == 0 else style.anchor
		anchor.x *= side
		var center := pose * anchor
		var across := pose.basis.z.cross(eye - center)
		if across.length_squared() < 0.0001:
			across = pose.basis.x
		across = across.normalized()
		if across.dot(previous_across) < 0.0:
			across = -across
		previous_across = across
		var width := maxf(lerpf(width_range.x, width_range.y, progress), eye.distance_to(center) * _trail_thinnest)
		var offset := across * width
		var opacity := sample.strength[channel] * (1.0 - smoothstep(0.0, 1.0, progress)) * tint.a
		_trail_mesh.surface_set_color(Color(tint, opacity))
		_trail_mesh.surface_set_uv(Vector2(0.0, 0.0))
		_trail_mesh.surface_add_vertex(center - offset)
		_trail_mesh.surface_set_uv(Vector2(1.0, 0.0))
		_trail_mesh.surface_add_vertex(center + offset)
	_trail_mesh.surface_end()


func clear_trails() -> void:
	_wing_vapor_level = 0.0
	_wing_vapor.visible = false
	if _trail_samples.is_empty():
		return
	_trail_samples.clear()
	_trail_mesh.clear_surfaces()
