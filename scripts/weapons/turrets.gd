extends Node3D
## The machine guns that defend a bomber. Each turret turns toward the nearest hostile jet it can
## reach and fires short bursts. The gunners are poor shots on purpose: whether a round hits is
## decided as it is fired, by HIT_CHANCE alone, and all others visibly go past.
##
## The jet calls step(), so that distant bombers defend themselves too.

const TRACER := preload("res://scripts/fx/tracer.gd")
const TARGET := preload("res://scripts/weapons/target.gd")
const FLAME_SHADER := preload("res://shaders/muzzle_flame.gdshader")
const HIT_CHANCE := 0.05
const DAMAGE := 0.5 # Per round that hits.
const RANGE := 1300.0
const SCAN_TIME := 0.35
const INTERVAL := 0.08
const BURST := Vector2i(7, 14) # Rounds.
const PAUSE := Vector2(0.7, 1.8) # Seconds.
const TRAVERSE := 1.5 # Radians per second.
const ALIGNED := 0.09 # Radians off at which a gunner opens fire.
const MISS := Vector2(13.0, 32.0) # Metres by which the other rounds miss the middle of a jet.
const TRACER_LEAD := 11.0
const TRACER_RANGE := 5000.0 # From the camera.
const FLASH_TIME := 0.045
const BARREL_GAP := 0.14


class Turret:
	var rules: Dictionary
	var facing: Basis # Toward the nose or the tail.
	var prey: Variant # A jet that may be gone.
	var yaw := 0.0
	var pitch := 0.0
	var left := 0 # Rounds in this burst.
	var wait := 0.0
	var barrel := 1.0
	var flash: MeshInstance3D
	var flash_left := 0.0


var jet: CharacterBody3D
var turrets: Array[Turret] = []
var rounds_fired := 0
var rounds_hit := 0
var _scan_in := 0.0
var _sound: AudioStreamPlayer3D
var _sound_left := 0.0
var _show_rng := RandomNumberGenerator.new() # Keeps the show out of the gameplay rolls.


func _init(carrier: CharacterBody3D, rows: Array) -> void:
	jet = carrier
	name = "Turrets"
	for row: Dictionary in rows:
		var turret := Turret.new()
		turret.rules = row
		turret.facing = Basis(Vector3.UP, PI) if row.rear else Basis.IDENTITY
		turret.wait = randf() * PAUSE.y
		turrets.append(turret)


func _ready() -> void:
	_sound = AudioStreamPlayer3D.new()
	_sound.bus = &"SFX"
	_sound.stream = AudioBank.stream("gun")
	_sound.unit_size = 45.0
	_sound.max_distance = 2200.0
	_sound.pitch_scale = 0.8
	add_child(_sound)
	var flame := ShaderMaterial.new()
	flame.shader = FLAME_SHADER
	flame.set_shader_parameter("reach", 1.7)
	flame.set_shader_parameter("radius", 0.3)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 2.0
	for turret in turrets:
		turret.flash = MeshInstance3D.new()
		turret.flash.mesh = quad
		turret.flash.custom_aabb = AABB(Vector3.ONE * -2.5, Vector3.ONE * 5.0)
		turret.flash.material_override = flame
		turret.flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		turret.flash.hide()
		add_child(turret.flash)


func step(delta: float) -> void:
	_scan_in -= delta
	if _scan_in <= 0.0:
		_scan_in = SCAN_TIME
		_look_around()
	for turret in turrets:
		_step_turret(turret, delta)
	if _sound_left > 0.0:
		_sound_left -= delta
		if _sound_left <= 0.0:
			_sound.stop()


func cease_fire() -> void:
	_sound_left = 0.0
	_sound.stop()
	for turret in turrets:
		turret.prey = null
		turret.left = 0
		turret.flash.hide()


## Each turret takes the nearest jet within its own arc.
func _look_around() -> void:
	var near := []
	if not jet.battle.cease_fire and jet.pilot and not jet.pilot.hold_fire:
		for node in get_tree().get_nodes_in_group(jet.target_group):
			if _can_shoot(node):
				near.append([node.current_position().distance_squared_to(jet.current_position()), node])
	near.sort_custom(func(a, b): return a[0] < b[0])
	near = near.slice(0, 5).filter(func(contact): return jet.targeting.has_line_of_sight(contact[1]))
	for turret in turrets:
		turret.prey = null
		for contact in near:
			if _covers(turret, _angles(turret, contact[1].current_position())):
				turret.prey = contact[1]
				break


func _can_shoot(contact: Variant) -> bool:
	return is_instance_valid(contact) and contact.is_aircraft and not contact.dead and not contact.run and contact.invulnerable <= 0.0 \
		and contact.current_position().distance_to(jet.current_position()) < RANGE


func _pose() -> Transform3D:
	return Transform3D(jet.global_basis, jet.current_position())


## Yaw and pitch that point a turret at a place.
func _angles(turret: Turret, at: Vector3) -> Vector2:
	var aim: Vector3 = (at * _pose() - turret.rules.at) * turret.facing
	return Vector2(atan2(-aim.x, -aim.z), atan2(aim.y, Vector2(aim.x, aim.z).length()))


func _covers(turret: Turret, angles: Vector2) -> bool:
	var elevation: Vector2 = turret.rules.elevation
	return absf(rad_to_deg(angles.x)) <= turret.rules.traverse and rad_to_deg(angles.y) >= elevation.x and rad_to_deg(angles.y) <= elevation.y


func _step_turret(turret: Turret, delta: float) -> void:
	turret.flash_left -= delta
	turret.flash.visible = turret.flash_left > 0.0 and jet.detailed
	turret.wait -= delta
	var goal := Vector2.ZERO
	var ready := false
	if _can_shoot(turret.prey):
		var prey: CharacterBody3D = turret.prey
		var time: float = jet.current_position().distance_to(prey.current_position()) / TRACER.ROUND_SPEED
		goal = _angles(turret, prey.current_position() + prey.path_ahead(time))
		ready = _covers(turret, goal)
	if not ready:
		turret.left = 0
		goal = Vector2.ZERO
	if turret.rules.traverse >= 180.0:
		turret.yaw = rotate_toward(turret.yaw, goal.x, TRAVERSE * delta)
	else: # Never the long way around, through its own tail.
		turret.yaw = move_toward(turret.yaw, goal.x, TRAVERSE * delta)
	turret.pitch = move_toward(turret.pitch, goal.y, TRAVERSE * delta)
	if jet.detailed:
		jet.model.aim_turret(turret.rules.part, turret.yaw, turret.pitch)
	if not ready or turret.wait > 0.0:
		return
	if absf(angle_difference(turret.yaw, goal.x)) * cos(goal.y) > ALIGNED or absf(turret.pitch - goal.y) > ALIGNED:
		return
	if turret.left == 0:
		turret.left = randi_range(BURST.x, BURST.y)
	_fire(turret)
	turret.left -= 1
	turret.wait = INTERVAL if turret.left > 0 else randf_range(PAUSE.x, PAUSE.y)


## Where the barrels end, in the space of the bomber.
func _muzzle(turret: Turret) -> Transform3D:
	var basis := turret.facing * Basis(Vector3.UP, turret.yaw) * Basis(Vector3.RIGHT, turret.pitch)
	return Transform3D(basis, turret.rules.at + basis * Vector3(BARREL_GAP * turret.barrel, 0.0, -turret.rules.muzzle))


func _fire(turret: Turret) -> void:
	turret.barrel = -turret.barrel
	rounds_fired += 1
	var prey: CharacterBody3D = turret.prey
	var muzzle := _muzzle(turret)
	var from := _pose() * muzzle.origin
	var distance := from.distance_to(prey.current_position())
	var hits := randf() < HIT_CHANCE
	var camera := get_viewport().get_camera_3d()
	var shown: bool = camera != null and camera.global_position.distance_to(from) < TRACER_RANGE
	# Half a tracer ahead, so that none glows through the hull behind the barrel.
	var lit := from + (_pose().basis * muzzle.basis) * Vector3.FORWARD * TRACER_LEAD
	if hits:
		rounds_hit += 1
		var box: AABB = prey.hull.pick_random()
		var spot := box.get_center()
		var damage := TARGET.damage_to(prey, DAMAGE, true)
		if shown:
			var tracer := TRACER.new()
			get_tree().current_scene.add_child(tracer)
			tracer.chase(lit, prey, spot, damage, distance / TRACER.ROUND_SPEED)
		else:
			TARGET.land_round(prey, damage, spot, from.direction_to(prey.current_position()))
	elif shown:
		var at: Vector3 = prey.current_position() + prey.path_ahead(distance / TRACER.ROUND_SPEED)
		var course := from.direction_to(at)
		var view := Basis.looking_at(course, Vector3.UP if absf(course.y) < 0.98 else Vector3.BACK)
		var side := Vector2.from_angle(_show_rng.randf() * TAU) * _show_rng.randf_range(MISS.x, MISS.y)
		var end := at + view * Vector3(side.x, side.y, 0.0)
		course = lit.direction_to(end)
		var tracer := TRACER.new()
		get_tree().current_scene.add_child(tracer)
		tracer.fly(lit, course, distance * 1.7, distance * 1.7 / TRACER.ROUND_SPEED)
		if prey == jet.battle.player:
			AudioBank.play_at("bullet_pass", end, 25.0)
	if not jet.detailed:
		return
	turret.flash.transform = muzzle
	turret.flash_left = FLASH_TIME
	_sound_left = INTERVAL * 1.8
	if not _sound.playing:
		_sound.play()
