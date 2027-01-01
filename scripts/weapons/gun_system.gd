extends Node3D
## Cannon with tracers, limited only by its ammunition, which never runs out for AI jets.
## The player's rounds take time to arrive and the HUD predicts where they land. Whether an AI
## round hits is settled as it is fired, but it does its damage when its tracer arrives.

signal ammo_changed(count: int)

const GLOW_SHADER := preload("res://shaders/glow.gdshader")
const TRACER := preload("res://scripts/fx/tracer.gd")
const TARGET := preload("res://scripts/weapons/target.gd")
const MAX_AMMO := 2400
const FIRE_INTERVAL := 0.055
const MAX_RANGE := 3200.0
const RETICLE_RANGE := 2000.0
const ROUND_SPEED := TRACER.ROUND_SPEED
const LEAD_RANGE := 1500.0
const NEAR_MISS_RADIUS := 45.0
const DAMAGE := 1.0
const ENEMY_DAMAGE := 0.6
const ALLY_DAMAGE := 0.8
## Rounds fired past the player for show miss by this much, in metres.
const PAST_MARGIN := Vector2(13.0, 24.0)

@export var jet: Node3D

var ammo := MAX_AMMO

var _timer := 0.0
var _muzzle_index := 0
var _flash_time := 0.0
var _burst: AudioStreamPlayer3D
var _burst_tail: AudioStreamPlayer3D
var _burst_left := 0.0
var _flash: OmniLight3D
var _muzzle_flash_mesh: SphereMesh
var _flash_material: ShaderMaterial
var _muzzle_points: Array[Marker3D] = []
var _muzzle_flashes: Array[MeshInstance3D] = []
var _rounds: Array[Round] = []
var _past_side := Vector2.RIGHT # Where the current burst passes the player.
var _past_rng := RandomNumberGenerator.new() # Keeps the show out of the gameplay rolls.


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
	player.bus = &"SFX"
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
	if _timer > 0.0:
		return
	if jet.fire_gun:
		_fire()
	elif jet.fire_past and is_instance_valid(jet.targeting.tracked):
		_fire_past(jet.targeting.tracked)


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
		_spend_round()
		if not is_instance_valid(target) or target.dead:
			return
		var forward: Vector3 = -jet.global_basis.z
		var from: Vector3 = jet.global_position
		var offset: Vector3 = target.current_position() - from
		if offset.dot(forward) <= 0.0:
			continue
		var at: Variant = TARGET.strike_point(target, from, from + forward * MAX_RANGE)
		if at != null:
			TARGET.land_round(target, _damage(target), _spot_on(target, at), forward)


## A point in the target's own space.
func _spot_on(target: Node3D, at: Vector3) -> Vector3:
	return at * Transform3D(target.global_basis, target.current_position())


## An AI jet draws a fresh stock after its last round, as every jet does with missiles.
func _spend_round() -> void:
	ammo -= 1
	if ammo == 0 and jet.pilot:
		ammo = MAX_AMMO


func _damage(target: Node3D) -> float:
	if not jet.pilot:
		return DAMAGE
	return TARGET.damage_to(target, ENEMY_DAMAGE if jet.is_enemy else ALLY_DAMAGE, true)


func get_aim_ray() -> Dictionary:
	var nose_dir: Vector3 = -jet.global_basis.z.normalized()
	return {"origin": jet.global_position + nose_dir * 4.5, "direction": nose_dir}


## Where a round fired now will pass, drawn against the target's present position.
## The round hits when this point lies on the target.
func predict_impact(target: Node3D) -> Vector3:
	var aim := get_aim_ray()
	var from: Vector3 = aim.origin
	var target_pos: Vector3 = target.current_position()
	var lead := Vector3.ZERO
	var distance := from.distance_to(target_pos)
	for i in 4:
		var time := distance / ROUND_SPEED
		lead = TRACER.lead(target, time) - target_pos
		distance = from.distance_to(target_pos + lead)
	return from + aim.direction * distance - lead


func _step_rounds(delta: float) -> void:
	var step := ROUND_SPEED * delta
	var bounds := AABB(_rounds[0].from + _rounds[0].direction * _rounds[0].travelled, Vector3.ZERO)
	for shot in _rounds:
		bounds = bounds.expand(shot.from + shot.direction * shot.travelled)
		bounds = bounds.expand(shot.from + shot.direction * minf(shot.travelled + step, shot.reach))
	bounds = bounds.grow(TARGET.JET_REACH)
	var targets: Array[Node3D] = []
	for node in get_tree().get_nodes_in_group(jet.target_group):
		var area := bounds if node.is_aircraft else bounds.grow(node.hit_radius + node.half_length)
		if node.alive and area.has_point(node.current_position()):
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
			if not is_instance_valid(node) or not node.alive:
				continue
			if (TARGET.hull_point(node, start, end) - shot.from).dot(shot.direction) <= 0.0:
				continue
			# Jets have yet to move this step, and cover several metres in it.
			var drift: Vector3 = node.velocity * delta if node.is_aircraft else Vector3.ZERO
			var at: Variant = TARGET.strike_point(node, start, end - drift)
			if at != null and (struck == null or start.distance_squared_to(at) < start.distance_squared_to(strike)):
				struck = node
				strike = at
		if struck:
			_rounds.remove_at(i)
			if is_instance_valid(shot.tracer):
				shot.tracer.queue_free()
			TARGET.land_round(struck, _damage(struck), _spot_on(struck, strike), shot.direction)
			AudioBank.play_ui("hit", 0.08, -9.0)
		elif shot.travelled >= shot.reach:
			_rounds.remove_at(i)
			if not shot.ground.is_empty():
				_strike_ground(shot.ground)


func _strike_ground(hit: Dictionary) -> void:
	_spawn_spark(hit.position, hit.normal)
	AudioBank.play_at("bullet_ground", hit.position, 80.0)


func _fire() -> void:
	if ammo <= 0:
		return
	_timer = FIRE_INTERVAL
	_spend_round()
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
	# Aircraft have a finer hull than their collision box, and can move before a player round arrives.
	var query := PhysicsRayQueryParameters3D.create(from, end_pos, 1)
	var hit := space.intersect_ray(query)
	var hit_target: Node3D = null
	if not hit.is_empty():
		end_pos = hit.position
		if hit.collider.is_in_group(jet.target_group):
			hit_target = hit.collider

	if jet.pilot and hit_target == null:
		var best_dist := from.distance_to(end_pos)
		for node in get_tree().get_nodes_in_group(jet.target_group):
			if not is_instance_valid(node) or node.get("alive") == false:
				continue
			# The segment's start cap can otherwise count targets behind the gun.
			if (TARGET.hull_point(node, from, end_pos) - from).dot(forward) <= 0.0:
				continue
			var at: Variant = TARGET.strike_point(node, from, end_pos)
			if at != null and from.distance_to(at) < best_dist:
				best_dist = from.distance_to(at)
				hit_target = node
				end_pos = at

	var muzzle := _next_muzzle()
	var start := muzzle.global_position
	if jet.pilot and hit_target:
		var tracer := TRACER.new()
		get_tree().current_scene.add_child(tracer)
		var spot := _spot_on(hit_target, end_pos)
		tracer.chase(start, hit_target, spot, _damage(hit_target), start.distance_to(end_pos) / ROUND_SPEED)
		_crack_past_camera(from, end_pos)
		_show_shot(muzzle)
		return
	if jet.pilot and not hit.is_empty():
		_strike_ground(hit)
	elif jet.pilot:
		end_pos = _lead_miss(from, dir)
	var travel := (end_pos - start).normalized()
	var distance := start.distance_to(end_pos)
	if jet.pilot:
		_crack_past_camera(from, end_pos)
		_spawn_tracer(start, travel, distance, distance / ROUND_SPEED)
	else:
		var shot := Round.new()
		shot.from = from
		shot.direction = dir
		shot.reach = from.distance_to(end_pos)
		shot.ground = hit
		shot.tracer = _spawn_tracer(start, travel, distance, distance / ROUND_SPEED)
		_rounds.append(shot)
	_show_shot(muzzle)


## AI jets aim at where their target is, not where it will be once a round arrives. A miss is
## drawn just as far off the target as it was, but at that later place, like the hits are.
func _lead_miss(from: Vector3, dir: Vector3) -> Vector3:
	var prey: Variant = jet.targeting.tracked
	if is_instance_valid(prey) and prey.alive:
		var distance: float = (prey.current_position() - from).dot(dir)
		if distance > 0.0 and distance < LEAD_RANGE:
			var drift: Vector3 = TRACER.lead(prey, distance / ROUND_SPEED) - prey.current_position()
			dir = (dir * distance + drift).normalized()
	return from + dir * MAX_RANGE


## A round that streaks close past the player and never hurts. It costs no ammunition.
func _fire_past(prey: Node3D) -> void:
	_timer = FIRE_INTERVAL
	var from: Vector3 = get_aim_ray().origin
	var spot: Vector3 = prey.current_position()
	spot += prey.path_ahead(from.distance_to(spot) / ROUND_SPEED)
	if _burst_left <= 0.0:
		_past_side = Vector2.from_angle(_past_rng.randf() * TAU) * _past_rng.randf_range(PAST_MARGIN.x, PAST_MARGIN.y)
	var side := _past_side + Vector2(_past_rng.randf_range(-3.0, 3.0), _past_rng.randf_range(-3.0, 3.0))
	var view := Basis.looking_at(spot - from, jet.global_basis.y if absf((spot - from).normalized().dot(jet.global_basis.y)) < 0.98 else jet.global_basis.x)
	var direction := from.direction_to(spot + view * Vector3(side.x, side.y, 0.0))
	var end := from + direction * MAX_RANGE
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, end, 1))
	if not hit.is_empty():
		end = hit.position
		_strike_ground(hit)
	_crack_past_camera(from, end)
	var muzzle := _next_muzzle()
	var start := muzzle.global_position
	_spawn_tracer(start, start.direction_to(end), start.distance_to(end), start.distance_to(end) / ROUND_SPEED)
	_show_shot(muzzle)


func _show_shot(muzzle: Node3D) -> void:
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
	var tracer := TRACER.new()
	get_tree().current_scene.add_child(tracer)
	tracer.fly(start, dir, distance, flight_time)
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
	ammo_changed.emit(ammo)
