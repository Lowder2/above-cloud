extends Area3D
## Fire-and-forget missile with limited homing, smoke trail and
## proximity fuse.

signal resolved(hit: bool)

const EXPLOSION := preload("res://scripts/fx/explosion.gd")
const TRAIL := preload("res://scripts/fx/missile_trail.gd")
const FLARE := preload("res://scripts/weapons/flare.gd")
const FLYBY := preload("res://scripts/fx/flyby.gd")
const TARGET := preload("res://scripts/weapons/target.gd")
const NOZZLE_Z := 1.8
const BOOST_TIME := 0.85
const DAMAGE := 3
const BLAST_RADIUS := 19.0
## Jets count from the nearest part of the hull instead. More than the fuse needs, or a
## missile could explode beside its target without hurting it.
const JET_BLAST_RADIUS := 8.0
const MAX_SPEED := 920.0
const ACCEL := 620.0
## No AI jet or ground launcher fires from closer than this, at anyone. It leaves time to
## dodge. Launchers stay farther away to be forgiving. The player and Devils have no such limit.
const AI_MIN_RANGE := 900.0
const LAUNCHER_MIN_RANGE := 1500.0
const PROXIMITY_RADIUS := 15.0
## Against aircraft the seeker chases the exhaust and the fuse needs a close pass, so a
## missile dragged wide by a hard turn slides behind the tail without exploding.
const JET_PROXIMITY_RADIUS := 6.0
## Against surface units it flies on until it strikes the hull or the ground beside it.
const SURFACE_PROXIMITY_RADIUS := 3.0
## Homing against aircraft. The player's missiles steer harder and mostly ignore flares.
const PLAYER_TURN_RATE := 0.72
const AI_TURN_RATE := PLAYER_TURN_RATE * 0.8
const SURFACE_TURN_RATE := 4.2 # Also against balloons.
const PLAYER_FLARE_CHANCE := 0.10
const AI_FLARE_CHANCE := 0.90
## Scales the fuse, body and blast radius. Allied missiles keep the normal size.
const PLAYER_HIT_SCALE := 1.3
const ENEMY_HIT_SCALE := 0.8

var target: Node3D:
	set(value):
		# Let each jet know what is chasing it without searching every missile.
		if is_instance_valid(target) and target.is_aircraft:
			target.inbound.erase(self)
		target = value
		if is_instance_valid(target) and target.is_aircraft:
			target.inbound[self] = true
var target_group: StringName = &"targets"
var air_turn_rate := AI_TURN_RATE
var flare_chance := AI_FLARE_CHANCE
var hit_scale := 1.0 # Set before entering the tree.
var from_ai_jet := false # See damage_to() in target.gd.
## What the special weapons change, see SPECIAL in the aircraft catalog.
var damage: float = DAMAGE
var max_speed := MAX_SPEED
var accel := ACCEL
var tenacious := false
var guide: Node3D # It only steers while this one still points at the target. See special_weapon.gd.
var direction := Vector3.FORWARD
var speed := 340.0
var life := 9.0
var _armed := false
var _flight_time := 0.0
var _trail: TRAIL
var _plume: MeshInstance3D
var _motor: AudioStreamPlayer3D
var _flyby: FLYBY


func _ready() -> void:
	collision_layer = 4
	_build_body()
	body_entered.connect(_on_body_entered)
	await get_tree().create_timer(0.14).timeout
	_armed = true


func _exit_tree() -> void:
	target = null


func _build_body() -> void:
	var collision := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 1.5 * hit_scale
	collision.shape = sphere
	add_child(collision)

	var tube := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.10
	cylinder.bottom_radius = 0.13
	cylinder.height = 3.6
	cylinder.radial_segments = 10
	tube.mesh = cylinder
	tube.rotation_degrees.x = -90.0
	var body_material := StandardMaterial3D.new()
	body_material.albedo_color = Color(0.78, 0.79, 0.80)
	body_material.metallic = 0.45
	body_material.roughness = 0.42
	tube.material_override = body_material
	add_child(tube)

	var nose := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.015
	cone.bottom_radius = 0.1
	cone.height = 0.7
	var nose_material := StandardMaterial3D.new()
	nose_material.albedo_color = Color(0.2, 0.23, 0.26)
	nose_material.metallic = 0.8
	nose_material.roughness = 0.3
	nose.mesh = cone
	nose.position = Vector3(0, 0, -2.05)
	nose.rotation_degrees.x = -90.0
	nose.material_override = nose_material
	add_child(nose)

	var fins := MeshInstance3D.new()
	var fin_mesh := BoxMesh.new()
	fin_mesh.size = Vector3(1.0, 0.05, 0.65)
	fins.mesh = fin_mesh
	fins.position = Vector3(0, 0, 1.35)
	fins.material_override = body_material
	add_child(fins)
	var fin2 := fins.duplicate() as MeshInstance3D
	fin2.rotation_degrees.z = 90.0
	add_child(fin2)

	_build_exhaust()
	_motor = AudioStreamPlayer3D.new()
	_motor.bus = &"SFX"
	_motor.stream = AudioBank.stream("missile_motor")
	_motor.unit_size = 65.0
	_motor.max_distance = 1800.0
	_motor.volume_db = -3.0
	add_child(_motor)
	_motor.play()
	_flyby = FLYBY.new("missile_flyby", 0.2, 110.0, 150.0)
	add_child(_flyby)

	_trail = TRAIL.new()
	_trail.source = self
	_trail.nozzle_z = NOZZLE_Z
	_trail.top_speed = max_speed
	get_tree().current_scene.add_child(_trail)


func _build_exhaust() -> void:
	# The aircraft plume shader expects a unit-length volume with +Z aft.
	var bounds := BoxMesh.new()
	bounds.size = Vector3(2.0, 2.0, 1.0)
	_plume = MeshInstance3D.new()
	_plume.mesh = bounds
	_plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var flame := ShaderMaterial.new()
	flame.shader = preload("res://shaders/afterburner.gdshader")
	flame.set_shader_parameter("ab_level", 1.0)
	flame.set_shader_parameter("plume_tint", Vector3(1.85, 0.62, 0.14))
	flame.render_priority = 102
	_plume.material_override = flame
	add_child(_plume)
	_set_plume_length(5.4)

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.55, 0.22)
	light.light_energy = 3.0
	light.omni_range = 7.0
	light.position.z = NOZZLE_Z + 0.65
	add_child(light)


func _set_plume_length(length_m: float) -> void:
	_plume.scale = Vector3(0.32, 0.32, length_m)
	_plume.position.z = NOZZLE_Z + length_m * 0.5


func _update_motor(delta: float) -> void:
	var sustain := smoothstep(BOOST_TIME - 0.15, BOOST_TIME + 0.18, _flight_time)
	_set_plume_length(lerpf(5.4, 3.3, sustain))
	_motor.volume_db = lerpf(-3.0, -6.0, sustain)
	_flyby.update(direction * speed, delta)
	_motor.pitch_scale = _flyby.doppler * (0.96 + 0.08 * speed / MAX_SPEED)


func _physics_process(delta: float) -> void:
	if not is_inside_tree():
		return
	life -= delta
	_flight_time += delta
	if life <= 0.0:
		_detonate()
		return

	# Ace Combat missile profile: strong rail kick, rapid rocket boost up to ~Mach 2.7.
	var boost := accel * (1.25 if _flight_time < BOOST_TIME else 0.7)
	speed = minf(speed + boost * delta, max_speed)

	var previous := global_position
	var chased: Node3D # Still fuses this tick if the seeker drops it while passing.
	if is_instance_valid(target) and target.get("alive") != false:
		chased = target
		var desired: Vector3 = (target.aim_point() - global_position).normalized()
		# Slightly wider steering right after launch, full high-G homing once clear.
		var turn_gain := 0.45 if _flight_time < 0.16 else 1.0
		# A hard break can defeat a shot against either jet. Steer freely against
		# anything slower and drop a jet that passes the missile.
		var air_target: bool = target.is_aircraft or target is FLARE
		var turn_rate := air_turn_rate if air_target else SURFACE_TURN_RATE
		var max_turn := turn_rate * turn_gain * delta
		var angle := direction.angle_to(desired)
		if guide and not (is_instance_valid(guide) and guide.points_at(target)):
			pass # It flies straight on until the nose is back on the target.
		elif air_target and angle > PI * 0.5 and not tenacious:
			target = null
		elif angle > 0.0001:
			direction = direction.slerp(desired, clampf(max_turn / angle, 0.0, 1.0)).normalized()
	else:
		target = null

	global_position += direction * speed * delta
	var up_hint := Vector3.UP if absf(direction.dot(Vector3.UP)) < 0.97 else Vector3.BACK
	look_at(global_position + direction, up_hint)
	_update_motor(delta)

	# Continuous segment proximity check so fast missiles never tunnel past targets.
	if chased:
		var closest := closest_pass(chased, previous, global_position, delta)
		if closest.distance_to(chased.aim_point()) < fuse_radius(chased) * hit_scale:
			global_position = closest
			_detonate()
			return

	if _armed:
		var space := get_world_3d().direct_space_state
		var query := PhysicsRayQueryParameters3D.create(previous, global_position, collision_mask, [get_rid()])
		var hit := space.intersect_ray(query)
		# The sea has no collision body. Rounds would otherwise burst on the seabed.
		var surface_y: float = hit.position.y if not hit.is_empty() else global_position.y
		if surface_y <= 0.0:
			if previous.y > 0.0:
				global_position = previous.lerp(global_position, previous.y / (previous.y - global_position.y))
			else: # It went under before it was armed.
				global_position.y = 0.0
			_detonate(EXPLOSION.Surface.WATER)
		elif not hit.is_empty():
			global_position = hit.position
			_detonate(_surface_of(hit.collider), hit.collider)


static func fuse_radius(prey: Node3D) -> float:
	if prey.is_aircraft:
		return JET_PROXIMITY_RADIUS * prey.hitbox
	return SURFACE_PROXIMITY_RADIUS if prey.is_in_group("surface") else PROXIMITY_RADIUS


## Where a missile came nearest during a step, relative to where its prey is now.
## A jet can cover more than the fuse radius in one step, so its own motion counts.
static func closest_pass(prey: Node3D, from: Vector3, to: Vector3, delta: float) -> Vector3:
	var drift: Vector3 = prey.velocity * delta if prey.is_aircraft else Vector3.ZERO
	return Geometry3D.get_closest_point_to_segment(prey.aim_point(), from + drift, to)


## Surface units are solid too, but a hit on one is no hit on the ground.
static func _surface_of(body: CollisionObject3D) -> EXPLOSION.Surface:
	return EXPLOSION.Surface.GROUND if body.collision_layer == 1 else EXPLOSION.Surface.AIR


func _on_body_entered(body: Node3D) -> void:
	if _armed:
		_detonate(_surface_of(body), body)


## A direct hit always damages what it struck. Physics bodies trail fast jets by a tick,
## so contact can happen outside a small blast radius.
func _detonate(surface := EXPLOSION.Surface.AIR, struck: Node3D = null) -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	set_physics_process(false)
	_motor.stop()
	# Confirm actual damage, including splash, before choosing the effect.
	var hit := false
	var shot_down := false
	for node in get_tree().get_nodes_in_group(target_group):
		if is_instance_valid(node) and (node == struck or _in_blast(node)):
			if node.take_damage(TARGET.damage_to(node, damage, from_ai_jet), true):
				hit = true
				if node.needs_lock and node.dead:
					shot_down = true
	var boom := EXPLOSION.new()
	boom.missile_hit = hit
	boom.surface = surface
	# Keep the lethal impact visible without hiding the departing wreck.
	boom.blast_scale = EXPLOSION.MISSILE_KILL if shot_down else (EXPLOSION.MISSILE_HIT if hit else EXPLOSION.MISSILE_MISS)
	var scene := get_tree().current_scene
	boom.position = scene.to_local(global_position) if scene is Node3D else global_position
	scene.add_child(boom)
	resolved.emit(hit)
	target = null
	queue_free()


func _in_blast(node: Node3D) -> bool:
	if node.is_aircraft:
		return TARGET.distance_to_jet(node, global_position) < JET_BLAST_RADIUS * hit_scale
	# The hull of a wide building starts well outside its middle line.
	return TARGET.hull_point(node, global_position, global_position).distance_to(global_position) < maxf(BLAST_RADIUS * hit_scale, node.hit_radius)
