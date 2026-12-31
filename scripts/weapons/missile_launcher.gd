extends Node3D
## Wing hardpoints, missile stores and reload cycle.

signal ammo_changed(count: int)
signal fired(count: int)
signal missile_result(hit: bool)

const MISSILE := preload("res://scenes/weapons/missile.tscn")

@export var jet: Node3D
@export var max_ammo := 120
@export var reload_time := 5.0
@export var fire_cooldown := 0.55

var ammo := 120
var reloading := false
var _cooldown := 0.0
var _point_index := 0
var _reload_left := 0.0
var hardpoints: Array[Marker3D] = []

var _sfx: AudioStreamPlayer3D


func _ready() -> void:
	if jet == null:
		jet = get_parent() as Node3D
	for child in get_children():
		if child is Marker3D:
			hardpoints.append(child)
	ammo = max_ammo
	_sfx = AudioStreamPlayer3D.new()
	_sfx.stream = AudioBank.stream("missile_launch")
	_sfx.unit_size = 30.0
	_sfx.max_distance = 1200.0
	_sfx.volume_db = 1.0
	add_child(_sfx)


func _physics_process(delta: float) -> void:
	_cooldown = maxf(_cooldown - delta, 0.0)
	if reloading:
		_reload_left -= delta
		if _reload_left <= 0.0:
			refill()
		return
	if jet.dead or _cooldown > 0.0:
		return
	if jet.fire_missile and (not jet.pilot or jet.targeting.has_firing_lock()):
		_launch()


## All rails share the same firing delay. An empty magazine takes longer to refill.
func readiness() -> float:
	var remaining := _reload_left if reloading else _cooldown
	var duration := reload_time if reloading else fire_cooldown
	return clampf(1.0 - remaining / duration, 0.0, 1.0) if duration > 0.0 else 1.0


func rail_loaded(index: int) -> bool:
	return posmod(index - _point_index, hardpoints.size()) < ammo


func refill() -> void:
	ammo = max_ammo
	reloading = false
	_reload_left = 0.0
	ammo_changed.emit(ammo)


func _launch() -> void:
	if ammo <= 0:
		if not reloading:
			reloading = true
			_reload_left = reload_time
			AudioBank.play_ui("alarm", 0.05, -8.0)
		return

	if hardpoints.is_empty():
		return
	var point := hardpoints[_point_index % hardpoints.size()]
	_point_index += 1

	var spawn := point.global_transform
	spawn.origin += -get_parent().global_basis.z * 2.4
	# Always launch faster than the firing aircraft so the missile streaks cleanly ahead.
	var launch_speed := maxf(jet.speed + 95.0, 320.0)
	if jet.pilot and jet.battle.wants_light_missile(jet, jet.targeting.tracked):
		jet.battle.launch(spawn, launch_speed, jet.targeting.tracked)
		_spend_round()
		return

	var missile: Area3D = MISSILE.instantiate()
	if not jet.pilot:
		missile.resolved.connect(missile_result.emit)
	missile.target_group = jet.target_group
	missile.collision_mask = jet.weapon_mask
	missile.add_to_group("missiles")
	# Set the rail pose before _ready samples the nozzle and starts 3D audio.
	var scene := get_tree().current_scene
	missile.transform = scene.global_transform.affine_inverse() * spawn if scene is Node3D else spawn
	missile.direction = -spawn.basis.z
	var targeting := jet.get_node("Targeting")
	missile.target = targeting.tracked if is_instance_valid(targeting.tracked) else null
	# Either pilot needs a full lock for guidance against aircraft.
	if missile.target is CharacterBody3D and not targeting.has_firing_lock():
		missile.target = null
	missile.speed = launch_speed
	scene.add_child(missile)
	_sfx.play()
	jet.add_camera_shake(0.75)
	_spend_round()


func _spend_round() -> void:
	ammo -= 1
	_cooldown = fire_cooldown
	ammo_changed.emit(ammo)
	fired.emit(ammo)
	if ammo <= 0:
		reloading = true
		_reload_left = reload_time
