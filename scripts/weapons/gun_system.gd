extends Node3D
## Cannon with tracers, heat build-up and overheat lock. The player's rounds take time
## to arrive and the HUD predicts where they land. AI rounds hit at once.

signal heat_changed(heat: float, overheated: bool)
signal ammo_changed(count: int)

const GLOW_SHADER := preload("res://shaders/glow.gdshader")
const TRACER_SHADER := preload("res://shaders/tracer.gdshader")
const TRACER_BOUNDS := AABB(Vector3.ONE * -16.0, Vector3.ONE * 32.0)
const MAX_AMMO := 2400
const FIRE_INTERVAL := 0.055
const MAX_RANGE := 3200.0
const RETICLE_RANGE := 2000.0
const ROUND_SPEED := 1800.0
const TARGET_HIT_RADIUS := 10.5
const NEAR_MISS_RADIUS := 45.0
const DAMAGE := 1.0
const ENEMY_DAMAGE := 0.75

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
var _tracer_mesh: QuadMesh
var _tracer_material: ShaderMaterial
var _flash_material: ShaderMaterial
var _muzzle_points: Array[Marker3D] = []
var _muzzle_flashes: Array[MeshInstance3D] = []
var _rounds: Array[Round] = []


## A player round in flight.
class Round:
	var from: Vector3
	var direction: Vector3
	var travelled := 0.0
	var reach: float
	var ground: Dictionary # Terrain hit at the end of its path, if any.
	var tracer: MeshInstance3D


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

	_tracer_mesh = QuadMesh.new()
	_tracer_mesh.size = Vector2.ONE * 2.0
	_tracer_material = ShaderMaterial.new()
	_tracer_material.shader = TRACER_SHADER

	_muzzle_flash_mesh = SphereMesh.new()
	_muzzle_flash_mesh.radius = 0.42
	_muzzle_flash_mesh.height = 1.4
	_flash_material = ShaderMaterial.new()
	_flash_material.shader = GLOW_SHADER
	_flash_material.set_shader_parameter("tint", Color(2.2, 1.55, 0.6, 0.9))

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
	if not _rounds.is_empty():
		_step_rounds(delta)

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
			target.take_damage(_damage())


func _damage() -> float:
	return ENEMY_DAMAGE if jet.is_enemy else DAMAGE


func get_aim_ray() -> Dictionary:
	var nose_dir: Vector3 = -jet.global_basis.z.normalized()
	return {"origin": jet.global_position + nose_dir * 4.5, "direction": nose_dir}


## Where a round fired now will pass, drawn against the target's present position.
## The round hits when this point lies on the target.
func predict_impact(target: Node3D) -> Vector3:
	var aim := get_aim_ray()
	var from: Vector3 = aim.origin
	var mobile := target is CharacterBody3D
	var target_pos: Vector3 = target.current_position() if mobile else target.global_position
	var lead := Vector3.ZERO
	var distance := from.distance_to(target_pos)
	if mobile:
		for i in 4:
			lead = target.path_ahead(distance / ROUND_SPEED)
			distance = from.distance_to(target_pos + lead)
	return from + aim.direction * distance - lead


func _step_rounds(delta: float) -> void:
	var step := ROUND_SPEED * delta
	var bounds := AABB(_rounds[0].from + _rounds[0].direction * _rounds[0].travelled, Vector3.ZERO)
	for shot in _rounds:
		bounds = bounds.expand(shot.from + shot.direction * shot.travelled)
		bounds = bounds.expand(shot.from + shot.direction * minf(shot.travelled + step, shot.reach))
	bounds = bounds.grow(TARGET_HIT_RADIUS)
	var targets: Array[Node3D] = []
	for node in get_tree().get_nodes_in_group(jet.target_group):
		if node.alive and bounds.has_point(position_of(node)):
			targets.append(node)

	for i in range(_rounds.size() - 1, -1, -1):
		var shot := _rounds[i]
		var start := shot.from + shot.direction * shot.travelled
		shot.travelled = minf(shot.travelled + step, shot.reach)
		var end := shot.from + shot.direction * shot.travelled
		var struck: Node3D = null
		var strike := end
		for node in targets:
			# An earlier round may have destroyed it. Ignore targets behind the gun.
			if not is_instance_valid(node) or not node.alive or (position_of(node) - shot.from).dot(shot.direction) <= 0.0:
				continue
			var closest := Geometry3D.get_closest_point_to_segment(position_of(node), start, end)
			if closest.distance_to(position_of(node)) <= TARGET_HIT_RADIUS \
					and (struck == null or closest.distance_squared_to(start) < strike.distance_squared_to(start)):
				struck = node
				strike = closest
		if struck:
			_rounds.remove_at(i)
			if is_instance_valid(shot.tracer):
				shot.tracer.queue_free()
			struck.take_damage(_damage())
			AudioBank.play_ui("hit", 0.08, -9.0)
			_spawn_spark(strike, Vector3.UP)
		elif shot.travelled >= shot.reach:
			_rounds.remove_at(i)
			if not shot.ground.is_empty():
				_strike_ground(shot.ground)


func position_of(node: Node3D) -> Vector3:
	return node.current_position() if node is CharacterBody3D else node.global_position


func _strike_ground(hit: Dictionary) -> void:
	_spawn_spark(hit.position, hit.normal)
	AudioBank.play_at("bullet_ground", hit.position, 80.0)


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
	# Aircraft can move before a player round arrives, so only terrain is checked now.
	var mask: int = jet.weapon_mask if jet.pilot else 1
	var query := PhysicsRayQueryParameters3D.create(from, end_pos, mask, [jet.get_rid()])
	var hit := space.intersect_ray(query)
	var hit_target: Node3D = null
	if not hit.is_empty():
		end_pos = hit.position
		if hit.collider.has_method("take_damage"):
			hit_target = hit.collider

	# Generous arcade gun hitbox check along the firing segment against targets.
	if jet.pilot and hit_target == null:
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
			hit_target.take_damage(_damage())
		_spawn_spark(end_pos, Vector3.UP)
	elif jet.pilot and not hit.is_empty():
		_strike_ground(hit)
	if jet.pilot:
		_crack_past_camera(from, end_pos)

	var muzzle := _next_muzzle()
	var start := muzzle.global_position
	var travel := (end_pos - start).normalized()
	var distance := start.distance_to(end_pos)
	if jet.pilot:
		_spawn_tracer(start, travel, distance, clampf(distance / 1150.0, 0.08, 1.8))
	else:
		var shot := Round.new()
		shot.from = from
		shot.direction = dir
		shot.reach = from.distance_to(end_pos)
		shot.ground = hit
		shot.tracer = _spawn_tracer(start, travel, distance, distance / ROUND_SPEED)
		_rounds.append(shot)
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


func _spawn_tracer(start: Vector3, dir: Vector3, distance: float, flight_time: float) -> MeshInstance3D:
	var tracer := MeshInstance3D.new()
	tracer.mesh = _tracer_mesh
	tracer.material_override = _tracer_material
	tracer.custom_aabb = TRACER_BOUNDS
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_tree().current_scene.add_child(tracer)
	tracer.global_position = start
	if absf(dir.dot(Vector3.UP)) < 0.98:
		tracer.look_at(start + dir, Vector3.UP)
	else:
		tracer.look_at(start + dir, Vector3.BACK)
	var tween := tracer.create_tween()
	tween.tween_property(tracer, "global_position", start + dir * distance, flight_time)
	tween.tween_callback(tracer.queue_free)
	return tracer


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
