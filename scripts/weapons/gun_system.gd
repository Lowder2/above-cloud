extends Node3D
## Hitscan cannon with tracers, heat build-up and overheat lock.

signal heat_changed(heat: float, overheated: bool)
signal ammo_changed(count: int)

const TRACER_MATERIAL_COLOR := Color(2.4, 1.65, 0.65, 0.95)
const MAX_AMMO := 2400
const FIRE_INTERVAL := 0.055
const MAX_RANGE := 3200.0
const RETICLE_RANGE := 2000.0
const TARGET_HIT_RADIUS := 10.5
const NEAR_MISS_RADIUS := 45.0

@export var jet: Node3D

var heat := 0.0
var overheated := false
var ammo := MAX_AMMO

var _timer := 0.0
var _muzzle_index := 0
var _flash_time := 0.0
var _burst: AudioStreamPlayer3D
var _burst_tail: AudioStreamPlayer3D
var _burst_left := 0.0
var _flash: OmniLight3D
var _muzzle_flash_mesh: SphereMesh
var _tracer_mesh: BoxMesh
var _tracer_material: StandardMaterial3D
var _flash_material: StandardMaterial3D
var _muzzle_points: Array[Marker3D] = []
var _muzzle_flashes: Array[MeshInstance3D] = []


func _ready() -> void:
	if jet == null:
		jet = get_parent() as Node3D
	if jet.detailed:
		build_effects()


## Distant jets skip these nodes until they come close to the player.
func build_effects() -> void:
	if _burst != null:
		return
	# A continuous burst while the trigger is held, then the echo of its last round.
	_burst = _build_player("gun")
	_burst_tail = _build_player("gun_tail")

	_flash = OmniLight3D.new()
	_flash.light_color = Color(1.0, 0.8, 0.42)
	_flash.light_energy = 0.0
	_flash.omni_range = 14.0
	_flash.position = Vector3(0, -0.05, -5.2)
	add_child(_flash)

	_tracer_mesh = BoxMesh.new()
	_tracer_mesh.size = Vector3(0.32, 0.32, 18.0)
	_tracer_material = StandardMaterial3D.new()
	_tracer_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tracer_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_tracer_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_tracer_material.albedo_color = TRACER_MATERIAL_COLOR
	_tracer_material.emission_enabled = true
	_tracer_material.emission = Color(1.0, 0.68, 0.25)
	_tracer_material.emission_energy_multiplier = 3.2
	_tracer_material.cull_mode = BaseMaterial3D.CULL_DISABLED

	_muzzle_flash_mesh = SphereMesh.new()
	_muzzle_flash_mesh.radius = 0.42
	_muzzle_flash_mesh.height = 1.4
	_flash_material = StandardMaterial3D.new()
	_flash_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_flash_material.albedo_color = Color(2.2, 1.55, 0.6, 0.9)
	_flash_material.emission_enabled = true
	_flash_material.emission = Color(1.0, 0.72, 0.28)
	_flash_material.emission_energy_multiplier = 3.5

	for child in get_children():
		if child is Marker3D:
			_muzzle_points.append(child)
			var mf := MeshInstance3D.new()
			mf.mesh = _muzzle_flash_mesh
			mf.material_override = _flash_material
			mf.rotation_degrees.x = 90.0
			mf.visible = false
			mf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			child.add_child(mf)
			_muzzle_flashes.append(mf)


func _build_player(sound: String) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.stream = AudioBank.stream(sound)
	player.unit_size = 34.0
	player.max_distance = 1600.0
	player.volume_db = -2.0 if jet.pilot else -7.0
	player.max_db = 3.0 if jet.pilot else -1.0
	add_child(player)
	return player


func _physics_process(delta: float) -> void:
	if _burst_left > 0.0:
		_burst_left -= delta
		if _burst_left <= 0.0:
			_burst.stop()
			_burst_tail.play()
	_flash_time = maxf(_flash_time - delta, 0.0)
	var flash_on := _flash_time > 0.0
	_flash.visible = flash_on
	_flash.light_energy = 18.0 if flash_on else 0.0
	for mf in _muzzle_flashes:
		mf.visible = flash_on
	_timer = maxf(_timer - delta, 0.0)

	if jet.dead:
		return
	if jet.fire_gun and _timer <= 0.0:
		_fire()


func cease_fire() -> void:
	_burst_left = 0.0
	_burst.stop()
	_flash_time = 0.0
	_flash.visible = false
	for mf in _muzzle_flashes:
		mf.visible = false


## Resolve a distant jet's burst against its target without raycasts or tracers.
func far_fire(delta: float) -> void:
	_timer -= delta
	if not jet.fire_gun or ammo <= 0:
		_timer = maxf(_timer, 0.0)
		return
	var target: Variant = jet.targeting.tracked
	while _timer <= 0.0 and ammo > 0:
		_timer += FIRE_INTERVAL
		ammo -= 1
		if not is_instance_valid(target) or target.dead:
			return
		var offset: Vector3 = target.current_position() - jet.global_position
		var forward: Vector3 = -jet.global_basis.z
		if offset.dot(forward) > 0.0 and offset.cross(forward).length() < TARGET_HIT_RADIUS:
			target.take_damage(1)


func get_aim_ray() -> Dictionary:
	var nose_dir: Vector3 = -jet.global_basis.z.normalized()
	return {"origin": jet.global_position + nose_dir * 4.5, "direction": nose_dir}


func _fire() -> void:
	if ammo <= 0:
		return
	_timer = FIRE_INTERVAL
	ammo -= 1
	ammo_changed.emit(ammo)

	var space := get_world_3d().direct_space_state
	var aim := get_aim_ray()
	var from: Vector3 = aim.origin
	var forward: Vector3 = aim.direction
	var aim_basis := Basis.looking_at(forward, jet.global_basis.y if absf(forward.dot(jet.global_basis.y)) < 0.98 else jet.global_basis.x)
	var spread := Vector3(randf_range(-0.0028, 0.0028), randf_range(-0.0028, 0.0028), 0.0)
	var dir := (forward + aim_basis * spread).normalized()
	var end_pos := from + dir * MAX_RANGE

	# Raycast terrain/world first so rounds don't pass through solid cover.
	var query := PhysicsRayQueryParameters3D.create(from, end_pos, jet.weapon_mask, [jet.get_rid()])
	var hit := space.intersect_ray(query)
	var hit_target: Node3D = null
	if not hit.is_empty():
		end_pos = hit.position
		if hit.collider.has_method("take_damage"):
			hit_target = hit.collider

	# Generous arcade gun hitbox check along the firing segment against targets.
	if hit_target == null:
		var best_dist := from.distance_to(end_pos)
		for node in get_tree().get_nodes_in_group(jet.target_group):
			if not is_instance_valid(node) or node.get("alive") == false:
				continue
			var target_pos: Vector3 = node.current_position() if node is CharacterBody3D else node.global_position
			# The segment's start cap can otherwise count targets behind the gun.
			if (target_pos - from).dot(forward) <= 0.0:
				continue
			var closest := Geometry3D.get_closest_point_to_segment(target_pos, from, end_pos)
			if closest.distance_to(target_pos) <= TARGET_HIT_RADIUS:
				var d := from.distance_to(closest)
				if d < best_dist:
					best_dist = d
					hit_target = node
					end_pos = closest

	if hit_target != null and is_instance_valid(hit_target):
		if hit_target.has_method("take_damage"):
			hit_target.take_damage(1)
		if not jet.pilot:
			AudioBank.play_ui("hit", 0.08, -9.0)
		_spawn_spark(end_pos, Vector3.UP)
	elif not hit.is_empty():
		_spawn_spark(hit.position, hit.normal)
		AudioBank.play_at("bullet_ground", hit.position, 80.0)
	if jet.pilot:
		_crack_past_camera(from, end_pos)

	var muzzle := _next_muzzle()
	var start := muzzle.global_position
	var travel := (end_pos - start).normalized()
	_spawn_tracer(start, travel, start.distance_to(end_pos))
	_flash.position = muzzle.position
	_flash_time = 0.055
	_burst_left = FIRE_INTERVAL * 1.8
	if not _burst.playing:
		_burst.pitch_scale = randf_range(0.97, 1.03)
		_burst.play()
	jet.add_camera_shake(0.14)


func _crack_past_camera(from: Vector3, to: Vector3) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var ear := camera.global_position
	var closest := Geometry3D.get_closest_point_to_segment(ear, from, to)
	# Rounds leaving a gun beside the camera have not passed it.
	if closest.distance_to(ear) < NEAR_MISS_RADIUS and closest.distance_to(from) > NEAR_MISS_RADIUS:
		AudioBank.play_at("bullet_pass", closest, 25.0)


func _spawn_tracer(start: Vector3, dir: Vector3, distance: float) -> void:
	var tracer := MeshInstance3D.new()
	tracer.mesh = _tracer_mesh
	tracer.material_override = _tracer_material
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_tree().current_scene.add_child(tracer)
	tracer.global_position = start
	if absf(dir.dot(Vector3.UP)) < 0.98:
		tracer.look_at(start + dir, Vector3.UP)
	else:
		tracer.look_at(start + dir, Vector3.BACK)
	var flight_time := clampf(distance / 1150.0, 0.08, 1.8)
	var tween := tracer.create_tween()
	tween.tween_property(tracer, "global_position", start + dir * distance, flight_time)
	tween.tween_callback(tracer.queue_free)


func _spawn_spark(pos: Vector3, _normal: Vector3) -> void:
	var spark: Node3D = preload("res://scripts/fx/spark.gd").new()
	get_tree().current_scene.add_child(spark)
	spark.global_position = pos


func _next_muzzle() -> Node3D:
	if _muzzle_points.is_empty():
		return jet
	var marker := _muzzle_points[_muzzle_index % _muzzle_points.size()]
	_muzzle_index += 1
	return marker


func refill() -> void:
	ammo = MAX_AMMO
	heat = 0.0
	overheated = false
	ammo_changed.emit(ammo)
	heat_changed.emit(heat, overheated)
