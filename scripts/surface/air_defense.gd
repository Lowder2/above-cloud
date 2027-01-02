extends Node3D
## The gun or missile launcher of a surface unit. It fires at the nearest hostile jet in
## range and in sight, so hills and low flying protect the attacker.
##
## Hits are worked out without physics, which makes them count for distant jets too.

const TRACER := preload("res://scripts/fx/tracer.gd")
const MISSILE_SCENE := preload("res://scenes/weapons/missile.tscn")
const MISSILE := preload("res://scripts/weapons/missile.gd")
const TARGET := preload("res://scripts/weapons/target.gd")
const CATALOG := preload("res://scripts/surface/surface_catalog.gd")
const ROUND_SPEED := 1500.0
const DAMAGE := 0.6
const SCAN_TIME := 0.4
const TRACER_RANGE := 5000.0 # From the camera.
const LAUNCH_SPEED := 260.0
const LAUNCH_CLIMB := 0.45 # Sine of the lowest launch angle, to clear the ground ahead.
const TRAVERSE := 2.4 # Radians per second.

var unit: Node3D
var rules: Dictionary
var target: Node3D:
	set(value):
		target = value
		var counts := _is_limited() and _is_player(value)
		if counts != is_in_group(_watch):
			if counts:
				add_to_group(_watch)
			else:
				remove_from_group(_watch)

var _player_rules: Dictionary # Instead of "rules", against the player.
var _watch: StringName # The group of those that are after the player.
var _scan_in := randf() * SCAN_TIME # Units take turns.
var _sighted := 0.0
var _wait := 0.0
var _left := 0 # Rounds in this burst.
var _barrel := 0
var _rounds: Array[Shell] = []
var _yaw: Node3D
var _pitch: Node3D
var _muzzle: Node3D
var _sound: AudioStreamPlayer3D


## A round on its way to where the gunner expects the jet to be.
class Shell:
	var prey: Node3D
	var at: Vector3
	var course: Vector3
	var time_left: float


func _ready() -> void:
	_watch = &"guns_on_player" if rules.has("burst") else &"launchers_on_player"
	_player_rules = rules.merged(CATALOG.AGAINST_PLAYER[unit.spec.defense], true) if unit.massed else rules
	_yaw = unit.model.find_child("GunYaw")
	_pitch = unit.model.find_child("GunPitch")
	_muzzle = unit.model.find_child("Muzzle")
	if rules.has("burst"):
		_sound = AudioStreamPlayer3D.new()
		_sound.bus = &"SFX"
		_sound.stream = AudioBank.stream("gun")
		_sound.unit_size = 45.0
		_sound.max_distance = 2200.0
		_sound.pitch_scale = 0.72
		add_child(_sound)


func _physics_process(delta: float) -> void:
	_land_rounds(delta)
	_wait -= delta
	_scan_in -= delta
	if _scan_in <= 0.0:
		_scan_in = SCAN_TIME
		_look_for_target()
	if unit.dead or unit.battle.cease_fire or not _can_shoot(target):
		target = null
		_sighted = 0.0
		_left = 0
		if _sound:
			_sound.stop()
		return
	_sighted += delta
	_aim_gun(delta)
	var now := _rules_for(target)
	if _sighted < now.delay or _wait > 0.0:
		return
	if not now.has("burst"):
		_wait = now.pause
		_launch()
		return
	if _left == 0:
		_left = now.burst
		_sound.play()
	_left -= 1
	_wait = now.interval
	_fire()
	if _left == 0:
		_wait = now.pause
		_sound.stop()


func _is_player(jet: Variant) -> bool:
	return is_instance_valid(jet) and jet == unit.battle.player


func _rules_for(jet: Node3D) -> Dictionary:
	return _player_rules if _is_player(jet) else rules


## Whether only so many of its kind may be after the player.
func _is_limited() -> bool:
	return unit.massed and not (unit.group and unit.group.fixed and unit.group.sector and unit.group.sector.kind == "headquarters")


## Whether enough others are after the player already.
func _is_spared(jet: Node3D) -> bool:
	return _is_player(jet) and _is_limited() and get_tree().get_node_count_in_group(_watch) >= _player_rules.most


func _can_shoot(jet: Variant) -> bool:
	if not is_instance_valid(jet) or not jet.is_aircraft or jet.dead or jet.run or jet.invulnerable > 0.0:
		return false
	var distance: float = jet.current_position().distance_to(global_position)
	var nearest := 0.0 if rules.has("burst") else MISSILE.LAUNCHER_MIN_RANGE
	return distance < _rules_for(jet).range and distance > nearest


func _look_for_target() -> void:
	if unit.dead or (_can_shoot(target) and _sees(target)):
		return
	target = null
	_sighted = 0.0
	var near := []
	for jet in get_tree().get_nodes_in_group(unit.target_group):
		if _can_shoot(jet) and not _is_spared(jet):
			near.append([jet.current_position().distance_squared_to(global_position), jet])
	near.sort_custom(func(a, b): return a[0] < b[0])
	for contact in near.slice(0, 4):
		if _sees(contact[1]):
			target = contact[1]
			return


func _sees(jet: Node3D) -> bool:
	var query := PhysicsRayQueryParameters3D.create(_muzzle_position(), jet.current_position(), 1, [unit.get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _muzzle_position() -> Vector3:
	if _muzzle:
		return _muzzle.global_position
	return unit.model.to_global(unit.spec.muzzles[_barrel % unit.spec.muzzles.size()])


func _aim_gun(delta: float) -> void:
	if _yaw == null or _pitch == null:
		return
	var aim: Vector3 = unit.model.global_basis.inverse() * (target.current_position() - _yaw.global_position)
	_yaw.rotation.y = rotate_toward(_yaw.rotation.y, atan2(-aim.x, -aim.z), TRAVERSE * delta)
	_pitch.rotation.x = rotate_toward(_pitch.rotation.x, clampf(atan2(aim.y, Vector2(aim.x, aim.z).length()), -0.1, 1.4), TRAVERSE * delta)


func _fire() -> void:
	var from := _muzzle_position()
	_barrel += 1
	var spot: Vector3 = target.current_position()
	var shell := Shell.new()
	shell.prey = target
	shell.time_left = from.distance_to(spot) / ROUND_SPEED
	shell.at = spot + target.velocity * shell.time_left
	var error: float = from.distance_to(shell.at) * _rules_for(target).spread
	shell.at += Vector3(randfn(0.0, error), randfn(0.0, error), randfn(0.0, error))
	shell.course = from.direction_to(shell.at)
	_rounds.append(shell)
	var camera := get_viewport().get_camera_3d()
	if camera and camera.global_position.distance_to(from) < TRACER_RANGE:
		var tracer := TRACER.new()
		get_tree().current_scene.add_child(tracer)
		# Rounds that miss fly on past the jet.
		var distance := from.distance_to(shell.at) * 1.5
		tracer.fly(from, from.direction_to(shell.at), distance, distance / ROUND_SPEED)


func _land_rounds(delta: float) -> void:
	for i in range(_rounds.size() - 1, -1, -1):
		var shell := _rounds[i]
		shell.time_left -= delta
		if shell.time_left > 0.0:
			continue
		_rounds.remove_at(i)
		var prey: Variant = shell.prey
		if not is_instance_valid(prey):
			continue
		var reach: Vector3 = shell.course * prey.reach
		var struck: Variant = TARGET.strike_point(prey, shell.at - reach, shell.at + reach)
		if struck != null:
			TARGET.land_round(prey, DAMAGE, struck * Transform3D(prey.global_basis, prey.current_position()), shell.course)


func _launch() -> void:
	var from := _muzzle_position()
	_barrel += 1
	var course := from.direction_to(target.current_position())
	if course.y < LAUNCH_CLIMB:
		course = (Vector3(course.x, 0.0, course.z).normalized() * sqrt(1.0 - LAUNCH_CLIMB * LAUNCH_CLIMB) + Vector3.UP * LAUNCH_CLIMB)
	var pose := Transform3D(Basis.looking_at(course, Vector3.UP if course.y < 0.97 else Vector3.BACK), from)
	var accuracy: float = MISSILE.ENEMY_HIT_SCALE if unit.is_enemy else 1.0
	if unit.battle.wants_light_missile(unit, target):
		unit.battle.launch(pose, LAUNCH_SPEED, target, accuracy)
		return
	var missile: MISSILE = MISSILE_SCENE.instantiate()
	missile.hit_scale = accuracy
	missile.air_turn_rate *= _rules_for(target).get("turn", 1.0)
	missile.target_group = unit.target_group
	missile.collision_mask = unit.weapon_mask
	missile.add_to_group("missiles")
	var scene := get_tree().current_scene
	missile.transform = scene.global_transform.affine_inverse() * pose if scene is Node3D else pose
	missile.direction = course
	missile.speed = LAUNCH_SPEED
	missile.target = target
	scene.add_child(missile)
	AudioBank.play_at("missile_launch", from, 500.0, 2.0)
