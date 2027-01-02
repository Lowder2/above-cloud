extends Node3D
## The special weapon of an aircraft, as described by "special" in the aircraft catalog. The
## player switches to it and then fires it with the missile button, in place of the standard ones.
## It only looks for targets while it is selected.
##
## AI jets never have one that is guided or aimed at aircraft. Only those that carry bombs do, and
## drop them on ground targets, see attack_pilot.gd.

signal fired(left: int)

const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const MISSILE := preload("res://scenes/weapons/missile.tscn")
const ROCKET := preload("res://scripts/weapons/rocket.gd")
const BOMB := preload("res://scripts/weapons/bomb.gd")
const TARGET := preload("res://scripts/weapons/target.gd")
const LOOK_TIME := 0.12 # Between two looks for targets.
const KEPT := 0.12 # How much better another target has to be to replace one being locked.
const HOLD_CONE := 1.25 # Times the cone that a guided missile may be led from.
const REFUSAL := 0.9 # Seconds the HUD explains why nothing happened.
const AI_BOMBS := 4 # That an AI pilot drops in a row.
const STRAY := 0.006 # Radians a rocket leaves the nose by.

var jet: CharacterBody3D
## The weapon of this aircraft, see SPECIAL in the catalog.
var rules: Dictionary = CATALOG.SPECIAL
var ammo := 0
var salvo := 1 # Rounds that leave in a row.
## What the seeker is on, best first. Each has a "target" and a "level" that reaches 1 once locked.
var marks: Array[Dictionary] = []
## Why the last press did nothing, for REFUSAL seconds.
var refusal := ""
## How far bombs stray to either side, in metres. Of an AI pilot.
var scatter := 0.0

var _reloads: Array[float] = [] # Seconds until each rail is loaded again.
var _look_in := 0.0
var _gap := 0.0
var _refusal_left := 0.0
var _queue: Array = [] # Rounds about to leave: the target of each missile, or null.
var _rail := 0
var _string_motion := Vector3.ZERO # Of the jet as an AI pilot began to drop.
var _guided: Array[Node3D] = [] # Missiles in the air that need the nose.
var _sound: AudioStreamPlayer3D
var _rng := RandomNumberGenerator.new()


func _init(owner_jet: CharacterBody3D) -> void:
	name = "Special"
	jet = owner_jet


func _ready() -> void:
	if jet.pilot:
		return
	_sound = AudioStreamPlayer3D.new()
	_sound.bus = &"SFX"
	_sound.unit_size = 34.0
	_sound.max_distance = 1400.0
	_sound.volume_db = 2.0
	_sound.stream = AudioBank.stream("missile_launch")
	add_child(_sound)


func mount(spec: Dictionary) -> void:
	mount_rules(CATALOG.special(spec))


## One of CATALOG.specials().
func mount_rules(new_rules: Dictionary) -> void:
	rules = new_rules
	salvo = AI_BOMBS if jet.pilot and rules.kind == "bomb" else rules.salvo
	_reloads.resize(rules.rails)
	refill()


func refill() -> void:
	ammo = rules.rounds
	_reloads.fill(0.0)
	_queue.clear()
	marks.clear()


func _physics_process(delta: float) -> void:
	_gap -= delta
	_refusal_left -= delta
	if _refusal_left <= 0.0:
		refusal = ""
	for i in _reloads.size():
		_reloads[i] = maxf(_reloads[i] - delta, 0.0)
	if not _guided.is_empty():
		_guided = _guided.filter(func(missile): return is_instance_valid(missile) and is_instance_valid(missile.target))
	if jet.dead:
		_queue.clear()
		marks.clear()
		return
	if rules.kind == "missile" and jet.special_selected:
		_seek(delta)
	else:
		marks.clear()
	if jet.fire_special:
		_press()
	while not _queue.is_empty() and _gap <= 0.0:
		_gap = maxf(_gap, -delta) + rules.interval
		_release(_queue.pop_front())


## Rails ready to fire.
func loaded_count() -> int:
	return _reloads.count(0.0)


func can_fire() -> bool:
	return ammo > 0 and _queue.is_empty() and loaded_count() > 0


## From 0 just after firing to 1 when the next rail is loaded.
func readiness() -> float:
	return 1.0 - _reloads.min() / rules.reload


func locks() -> Array:
	return marks.filter(func(mark): return mark.level >= 1.0).map(func(mark): return mark.target)


## Whether a missile in the air needs the nose to stay on its target.
func is_guiding() -> bool:
	return not _guided.is_empty()


## Whether the nose still leads a guided missile to its target.
func points_at(target: Node3D) -> bool:
	return not jet.dead and _in_cone(target, rules.cone * HOLD_CONE, rules.range * 1.2)


## Where bombs dropped now land, or null for other weapons.
func impact_point() -> Variant:
	return BOMB.impact(jet.battle.terrain, jet.current_position(), jet.velocity) if rules.kind == "bomb" else null


# --- Locking ---

func _in_cone(target: Node3D, cone: float, reach: float) -> bool:
	var offset: Vector3 = target.aim_point() - jet.global_position
	return offset.length() < reach and (-jet.global_basis.z).angle_to(offset) < deg_to_rad(cone)


func _seek(delta: float) -> void:
	_look_in -= delta
	marks = marks.filter(func(mark): return is_instance_valid(mark.target) and mark.target.alive)
	if _look_in <= 0.0:
		_look_in = LOOK_TIME
		_look()
	for mark in marks:
		mark.level = minf(mark.level + delta / rules.lock_time, 1.0)
	if not marks.is_empty():
		jet.targeting.beep(marks[0].level, delta)


## The targets nearest to the nose, and the selected one before all others.
func _look() -> void:
	var found := []
	for node in jet.get_tree().get_nodes_in_group(jet.target_group):
		if not node.alive or node.is_in_group("surface") or not _in_cone(node, rules.cone, rules.range):
			continue
		var cost: float = (-jet.global_basis.z).angle_to(node.global_position - jet.global_position)
		if node == jet.targeting.tracked:
			cost -= TAU
		if marks.any(func(mark): return mark.target == node):
			cost -= KEPT
		if not node.is_aircraft:
			cost += PI # Balloons only while there is nothing better.
		found.append([cost, node])
	found.sort_custom(func(a, b): return a[0] < b[0])
	var kept: Array[Dictionary] = []
	for entry: Array in found:
		if kept.size() >= rules.targets:
			break
		if not jet.targeting.has_line_of_sight(entry[1]):
			continue
		var level := 0.0
		for mark in marks:
			if mark.target == entry[1]:
				level = mark.level
		kept.append({"target": entry[1], "level": level})
	marks = kept


# --- Firing ---

func _press() -> void:
	if not _queue.is_empty():
		return
	if ammo <= 0:
		_refuse("EMPTY")
	elif loaded_count() == 0:
		_refuse("RELOADING")
	elif rules.kind != "missile":
		_string_motion = jet.velocity
		for i in mini(salvo, ammo):
			_queue.append(null)
		_reloads[_reloads.find(0.0)] = rules.reload
	else:
		var targets := locks()
		if targets.is_empty():
			_refuse("NO LOCK")
			return
		for target in targets.slice(0, mini(loaded_count(), ammo)):
			_queue.append(target)
			_reloads[_reloads.find(0.0)] = rules.reload


func _refuse(reason: String) -> void:
	if jet.pilot:
		return
	refusal = reason
	_refusal_left = REFUSAL
	AudioBank.play_ui("click", 0.0, -4.0)


func _release(target: Variant) -> void:
	ammo -= 1
	var points: Array[Marker3D] = jet.launcher.hardpoints
	_rail = (_rail + 1) % points.size()
	var mount_at: Transform3D = Transform3D(jet.global_basis, jet.current_position()) * points[_rail].transform
	match rules.kind:
		"missile":
			_launch_missile(mount_at, target)
		"rocket":
			_launch_rocket(mount_at)
		"bomb":
			_drop_bomb(mount_at)
	# AI jets never run out, as with every other weapon.
	if ammo == 0 and jet.pilot:
		ammo = rules.rounds
	fired.emit(ammo)


func _launch_missile(from: Transform3D, target: Variant) -> void:
	var missile: Area3D = MISSILE.instantiate()
	missile.resolved.connect(jet.launcher.missile_result.emit)
	missile.hit_scale = missile.PLAYER_HIT_SCALE
	missile.air_turn_rate = rules.turn
	missile.flare_chance = rules.flares
	missile.damage = rules.damage
	missile.max_speed = rules.top_speed
	missile.accel = rules.accel
	missile.life = rules.life
	missile.tenacious = rules.tenacious
	missile.target_group = jet.target_group
	missile.collision_mask = jet.weapon_mask
	missile.add_to_group("missiles")
	from.origin -= jet.global_basis.z * 2.4
	# Set the pose before _ready samples the nozzle and starts 3D audio.
	var scene := get_tree().current_scene
	missile.transform = scene.global_transform.affine_inverse() * from if scene is Node3D else from
	missile.direction = -jet.global_basis.z
	missile.speed = maxf(jet.speed + 95.0, 320.0)
	missile.target = target if is_instance_valid(target) else null
	if rules.guided:
		missile.guide = self
		_guided.append(missile)
	scene.add_child(missile)
	_sound.pitch_scale = 1.0
	_sound.play()
	jet.add_camera_shake(0.75)
	Settings.rumble(0.3, 0.35, 0.18)


func _launch_rocket(from: Transform3D) -> void:
	var rocket := ROCKET.new()
	var aim := Basis.from_euler(Vector3(_rng.randfn(0.0, STRAY), _rng.randfn(0.0, STRAY), 0.0))
	rocket.course = -(jet.global_basis * aim).z
	rocket.speed = rules.top_speed
	rocket.reach = rules.range
	rocket.damage = rules.damage
	rocket.target_group = jet.target_group
	rocket.battle = jet.battle
	rocket.smokes = _queue.size() % 3 == 0
	rocket.transform = Transform3D(Basis.looking_at(rocket.course, jet.global_basis.y), from.origin - jet.global_basis.z * 2.0)
	get_tree().current_scene.add_child(rocket)
	_sound.pitch_scale = _rng.randf_range(1.35, 1.6)
	_sound.play()
	jet.add_camera_shake(0.3)
	Settings.rumble(0.35, 0.15, 0.08)


func _drop_bomb(from: Transform3D) -> void:
	var bomb := BOMB.new()
	bomb.battle = jet.battle
	bomb.target_group = jet.target_group
	bomb.whistles = _queue.is_empty()
	bomb.position = from.origin
	# AI pilots already pull up as they drop, which would throw the last bombs far past the target.
	bomb.velocity = _string_motion if jet.pilot else jet.velocity
	if scatter > 0.0:
		var fall := maxf(BOMB.fall_time(from.origin.y - impact_point().y, jet.velocity.y), 1.0)
		bomb.velocity += jet.global_basis.x * _rng.randfn(0.0, scatter / fall) + jet.global_basis.z * _rng.randfn(0.0, scatter * 0.5 / fall)
	get_tree().current_scene.add_child(bomb)
	if not jet.pilot:
		AudioBank.play_ui("click", 0.06, 1.0)
		jet.add_camera_shake(0.25)
