extends Node3D
## Two missile rails that reload independently from a shared stock.

signal ammo_changed(count: int)
signal fired(count: int)
signal missile_result(hit: bool)

const MISSILE := preload("res://scenes/weapons/missile.tscn")
const MISSILE_RULES := preload("res://scripts/weapons/missile.gd")

@export var jet: Node3D
@export var max_ammo := 120
@export var reload_time := 3.0
@export var fire_cooldown := 0.2

var ammo := 120
var _cooldown := 0.0
var _next_rail := 0
var _reloads: Array[float] = [] # Seconds until each rail is loaded again.
var hardpoints: Array[Marker3D] = []

var _sfx: AudioStreamPlayer3D


func _ready() -> void:
	if jet == null:
		jet = get_parent() as Node3D
	for child in get_children():
		if child is Marker3D:
			hardpoints.append(child)
	_reloads.resize(hardpoints.size())
	_reloads.fill(0.0)
	ammo = max_ammo
	_sfx = AudioStreamPlayer3D.new()
	_sfx.bus = &"SFX"
	_sfx.stream = AudioBank.stream("missile_launch")
	_sfx.unit_size = 30.0
	_sfx.max_distance = 1200.0
	_sfx.volume_db = 1.0
	add_child(_sfx)


func _physics_process(delta: float) -> void:
	_cooldown = maxf(_cooldown - delta, 0.0)
	for i in _reloads.size():
		# An empty rail needs a spare round. Spending the last one draws a fresh stock.
		if _reloads[i] <= 0.0 or (ammo > 0 and ammo <= loaded_count()):
			continue
		_reloads[i] = maxf(_reloads[i] - delta, 0.0)
		if _reloads[i] <= 0.0 and ammo == 0:
			refill_stock()
	if jet.dead or _cooldown > 0.0:
		return
	if jet.fire_missile and (not jet.pilot or jet.targeting.has_firing_lock()):
		_launch()


func rail_loaded(index: int) -> bool:
	return _reloads[index] <= 0.0


func loaded_count() -> int:
	return _reloads.count(0.0)


func can_fire() -> bool:
	return loaded_count() > 0


## Reload progress of one rail, from 0 just after launch to 1 when loaded.
func readiness(index: int) -> float:
	return 1.0 - _reloads[index] / reload_time


func refill() -> void:
	_reloads.fill(0.0)
	refill_stock()


func refill_stock() -> void:
	ammo = max_ammo
	ammo_changed.emit(ammo)


func _launch() -> void:
	if not can_fire():
		return
	# Alternate sides while both rails are loaded.
	while not rail_loaded(_next_rail):
		_next_rail = (_next_rail + 1) % hardpoints.size()
	var point := hardpoints[_next_rail]

	var spawn := point.global_transform
	spawn.origin += -get_parent().global_basis.z * 2.4
	# Always launch faster than the firing aircraft so the missile streaks cleanly ahead.
	var launch_speed := maxf(jet.speed + 95.0, 320.0)
	if jet.pilot and jet.battle.wants_light_missile(jet, jet.targeting.tracked):
		jet.battle.launch(spawn, launch_speed, jet.targeting.tracked, MISSILE_RULES.ENEMY_HIT_SCALE if jet.is_enemy else 1.0, true)
		_spend_round()
		return

	var missile: Area3D = MISSILE.instantiate()
	if not jet.pilot:
		missile.resolved.connect(missile_result.emit)
		missile.air_turn_rate = missile.PLAYER_TURN_RATE
		missile.flare_chance = missile.PLAYER_FLARE_CHANCE
		missile.hit_scale = missile.PLAYER_HIT_SCALE
	elif jet.is_enemy:
		missile.hit_scale = missile.ENEMY_HIT_SCALE
	missile.from_ai_jet = jet.pilot != null
	missile.target_group = jet.target_group
	missile.collision_mask = jet.weapon_mask
	missile.add_to_group("missiles")
	# Set the rail pose before _ready samples the nozzle and starts 3D audio.
	var scene := get_tree().current_scene
	missile.transform = scene.global_transform.affine_inverse() * spawn if scene is Node3D else spawn
	missile.direction = -spawn.basis.z
	var targeting := jet.get_node("Targeting")
	missile.target = targeting.tracked if is_instance_valid(targeting.tracked) else null
	# Either pilot needs a full lock for guidance. Only balloons do without.
	if missile.target and missile.target.needs_lock and not targeting.has_firing_lock():
		missile.target = null
	missile.speed = launch_speed
	scene.add_child(missile)
	_sfx.play()
	jet.add_camera_shake(0.75)
	_spend_round()


func _spend_round() -> void:
	ammo -= 1
	_cooldown = fire_cooldown
	_reloads[_next_rail] = reload_time
	_next_rail = (_next_rail + 1) % hardpoints.size()
	ammo_changed.emit(ammo)
	fired.emit(ammo)
