extends StaticBody3D
## A building, vehicle or ship. It meets the contract in target.gd, so weapons, sensors and
## orders treat it like a jet. Its own position is the middle of the hull, not the ground.
##
## Units stay complete at any distance, even in a large battle. They are cheap, and there
## are few of them.

signal destroyed
## The last point of a route was reached.
signal route_finished

const CATALOG := preload("res://scripts/surface/surface_catalog.gd")
const AIR_DEFENSE := preload("res://scripts/surface/air_defense.gd")
const DEPOT := preload("res://scripts/surface/depot_model.gd")
const PLACEHOLDERS := preload("res://scripts/warfare/placeholder_models.gd")
const EXPLOSION := preload("res://scripts/fx/explosion.gd")
const SMOKE := preload("res://scripts/fx/smoke_column.gd")
const TERRAIN := preload("res://scripts/world/terrain.gd")
const SETTLE_TIME := 0.1 # Seconds between looks at the slope below while driving.
const ACCELERATION := 3.0
const ARRIVAL := 1.3 # Share of the tightest turn that counts as reaching a point.
const RADAR_SPEED := 1.6
const SINK_TIME := 16.0
const SHORE_DEPTH := -2.0 # Ships need the ground to be this low.

const is_aircraft := false
const needs_lock := true
const detailed := true

## One of hundreds in Endless Warfare, see war_unit.gd. The HUD shows their groups instead.
var massed := false
var kind: String
var spec: Dictionary
var short_name: String
var alive := true
var dead: bool:
	get: return not alive
var invulnerable := 0.0
var velocity := Vector3.ZERO
## Setting it also repairs the unit, so a mission can toughen something worth defending.
var max_health: float:
	set(value):
		max_health = value
		health = value
var health: float
var hit_radius: float
var half_length: float
var is_enemy: bool
var target_group: StringName # What its weapons shoot at.
var weapon_mask: int
var battle: Node3D
var terrain: TERRAIN
var model: Node3D
var defense: AIR_DEFENSE
var _group: StringName
var _heading := 0.0 # Yaw in radians.
var _route: Array[Vector3] = []
var _loops := false
var _leg := 0
var _speed := 0.0
var _settle_in := 0.0
var _radar: Node3D
var _wake: Array[GPUParticles3D] = []


func setup(unit_kind: String, hostile: bool, world_terrain: TERRAIN, world_battle: Node3D) -> void:
	kind = unit_kind
	spec = CATALOG.get_spec(kind)
	short_name = spec.name
	max_health = spec.health
	hit_radius = spec.hit_radius
	half_length = spec.half_length
	terrain = world_terrain
	battle = world_battle
	_set_side(hostile)


func _set_side(hostile: bool) -> void:
	is_enemy = hostile
	# Layer 1 makes it solid. Jets crash into it and it blocks lines of sight.
	collision_layer = 1 | (8 if hostile else 2)
	collision_mask = 0
	target_group = &"friendlies" if hostile else &"targets"
	weapon_mask = 1 | (2 if hostile else 8)
	_group = &"targets" if hostile else &"friendlies"


## Put it on the ground or the sea. The height of the point is ignored.
func place(at: Vector3, compass := 0.0) -> void:
	var ground := terrain.sample_height(at.x, at.z)
	if spec.naval and ground > SHORE_DEPTH:
		push_error("%s at %s is not in open water." % [short_name, at])
	elif not spec.naval and ground < 0.0:
		push_error("%s at %s is in the sea." % [short_name, at])
	_heading = -deg_to_rad(compass)
	transform = _resting_pose(Vector2(at.x, at.z))


func _ready() -> void:
	add_to_group(_group)
	add_to_group("surface")
	if not is_enemy:
		add_to_group("allies") # The HUD marks them as friendly.
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = spec.size
	collision.shape = box
	add_child(collision)
	model = _build_model()
	model.position.y = -spec.size.y * 0.5
	add_child(model)
	_radar = model.find_child("Radar")
	for marker in model.find_children("Wake*"):
		_wake.append(_build_wake(marker))
	if spec.defense:
		defense = AIR_DEFENSE.new()
		defense.unit = self
		defense.rules = CATALOG.DEFENSES[spec.defense]
		add_child(defense)


func _build_model() -> Node3D:
	if spec.has("model"):
		return load(spec.model).instantiate()
	return DEPOT.new() if kind == "depot" else PLACEHOLDERS.node_of(kind)


# --- Contract ---

func current_position() -> Vector3:
	return global_position


func aim_point() -> Vector3:
	return global_position


func take_damage(amount: float, missile_hit := false) -> bool:
	if not alive or invulnerable > 0.0 or amount <= 0.0:
		return false
	health = maxf(health - amount, 0.0)
	if health == 0.0:
		_die()
	elif not missile_hit:
		AudioBank.play_at("hull_hit", global_position, 60.0, 0.0, self)
	return true


## Bombs ignore whatever cover a unit has.
func take_bomb(amount: float) -> bool:
	return take_damage(amount, true)


# --- Moving ---

## Drive or sail through each point in turn. Heights are ignored.
func follow_route(points: Array, loops := false) -> void:
	if points.is_empty() or spec.speed == 0.0:
		push_error("%s cannot follow this route." % short_name)
		return
	_route.assign(points)
	_loops = loops
	_leg = 0


## Slow down and stay there.
func halt() -> void:
	_route.clear()


func _physics_process(delta: float) -> void:
	invulnerable = maxf(invulnerable - delta, 0.0)
	if _radar:
		_radar.rotate_object_local(Vector3.UP, RADAR_SPEED * delta)
	if _route.is_empty() and _speed == 0.0:
		return
	if not _route.is_empty():
		_steer(delta)
	_speed = move_toward(_speed, 0.0 if _route.is_empty() else spec.speed, ACCELERATION * delta)
	for wake in _wake:
		wake.emitting = _speed > spec.speed * 0.3
	_settle_in -= delta
	if _settle_in <= 0.0:
		_settle_in = SETTLE_TIME
		# Head for where the ground will be at the next look, so slopes are smooth.
		var ahead := Basis(Vector3.UP, _heading) * Vector3.FORWARD * _speed * SETTLE_TIME
		var next := _resting_pose(Vector2(global_position.x + ahead.x, global_position.z + ahead.z))
		velocity = (next.origin - global_position) / SETTLE_TIME
		global_basis = next.basis
	global_position += velocity * delta


func _steer(delta: float) -> void:
	var offset := _route[_leg] - global_position
	offset.y = 0.0
	if offset.length() < maxf(spec.speed / spec.turn * ARRIVAL, 8.0):
		_leg += 1
		if _leg >= _route.size():
			_leg = 0
			if not _loops:
				_route.clear()
				route_finished.emit()
		return
	var turn := wrapf(atan2(-offset.x, -offset.z) - _heading, -PI, PI)
	_heading += clampf(turn, -spec.turn * delta, spec.turn * delta)


## Standing upright on the ground or the sea at a point, tilted with the slope.
func _resting_pose(at: Vector2) -> Transform3D:
	var pose := Transform3D(Basis(Vector3.UP, _heading), Vector3(at.x, 0.0, at.y))
	if not spec.naval:
		var nose := _ground(pose * Vector3(0.0, 0.0, -spec.size.z * 0.5))
		var tail := _ground(pose * Vector3(0.0, 0.0, spec.size.z * 0.5))
		var left := _ground(pose * Vector3(-spec.size.x * 0.5, 0.0, 0.0))
		var right := _ground(pose * Vector3(spec.size.x * 0.5, 0.0, 0.0))
		if spec.speed == 0.0:
			# Buildings stay level. Their foundations reach down to the lower side.
			pose.origin.y = maxf(maxf(nose.y, tail.y), maxf(left.y, right.y))
		else:
			pose.origin.y = (nose.y + tail.y) * 0.5
			var back := (tail - nose).normalized()
			var up := back.cross(right - left).normalized()
			pose.basis = Basis(up.cross(back), up, back).orthonormalized()
	pose.origin += pose.basis.y * spec.size.y * 0.5
	return pose


func _ground(at: Vector3) -> Vector3:
	return Vector3(at.x, terrain.surface_height(at.x, at.z), at.z)


# --- End ---

func _die() -> void:
	alive = false
	velocity = Vector3.ZERO
	set_physics_process(false)
	set_deferred("collision_layer", 0)
	for group in [_group, &"allies"]:
		if is_in_group(group):
			remove_from_group(group)
	for wake in _wake:
		wake.emitting = false
	var boom := EXPLOSION.new()
	boom.blast_scale = spec.blast
	boom.wreck_blast = true
	boom.surface = EXPLOSION.Surface.WATER if spec.naval else EXPLOSION.Surface.GROUND
	boom.position = global_position
	get_tree().current_scene.add_child(boom)
	_leave_wreck()
	destroyed.emit()


func _leave_wreck() -> void:
	var burnt := StandardMaterial3D.new()
	burnt.albedo_color = Color(0.035, 0.032, 0.03)
	burnt.roughness = 0.95
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		part.material_override = burnt
	var smoke: GPUParticles3D
	if SMOKE.wants_tower(spec.blast):
		smoke = SMOKE.raise_tower(get_parent(), position, clampf(spec.size.x, 6.0, 15.0), battle._eye())
	if smoke == null:
		smoke = SMOKE.new()
		smoke.width = clampf(spec.size.x, 5.0, 14.0)
		add_child(smoke)
	if spec.naval:
		var tween := create_tween().set_parallel()
		tween.tween_property(self, "rotation:z", 0.5, SINK_TIME)
		tween.tween_property(self, "rotation:x", 0.22, SINK_TIME)
		tween.tween_property(self, "position:y", -spec.size.z * 0.45, SINK_TIME).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		tween.chain().tween_callback(model.hide)
		if not smoke.tower: # The sea burns on.
			tween.tween_callback(func(): smoke.emitting = false)
	elif spec.speed == 0.0:
		create_tween().tween_property(model, "scale:y", 0.45, 1.2).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)


func _build_wake(marker: Node3D) -> GPUParticles3D:
	var wake := GPUParticles3D.new()
	wake.amount = 70
	wake.lifetime = 7.0
	wake.emitting = false
	wake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wake.visibility_aabb = AABB(Vector3(-40, -10, -80), Vector3(80, 20, 160))
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3(signf(marker.position.x), 0.0, 0.0)
	process.spread = 8.0
	process.flatness = 1.0
	process.initial_velocity_min = 0.7
	process.initial_velocity_max = 1.1
	process.gravity = Vector3.ZERO
	process.scale_min = 1.8
	process.scale_max = 3.0
	var growth := CurveTexture.new()
	growth.curve = Curve.new()
	growth.curve.add_point(Vector2(0.0, 0.4))
	growth.curve.add_point(Vector2(1.0, 1.0))
	process.scale_curve = growth
	var ramp := GradientTexture1D.new()
	ramp.gradient = Gradient.new()
	ramp.gradient.set_color(0, Color(0.75, 0.82, 0.86, 0.65))
	ramp.gradient.set_color(1, Color(0.7, 0.78, 0.82, 0.0))
	process.color_ramp = ramp
	wake.process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 2.0
	quad.orientation = PlaneMesh.FACE_Y
	var foam := ShaderMaterial.new()
	foam.shader = preload("res://shaders/foam.gdshader")
	foam.render_priority = 100
	quad.material = foam
	wake.draw_pass_1 = quad
	wake.position.y = 0.45 # Above the small waves.
	marker.add_child(wake)
	return wake
