extends "res://scripts/surface/surface_unit.gd"
## One of the many units in Endless Warfare: a vehicle, a squad, a ship or a building. Weapons,
## sensors and the HUD treat it like any surface unit. It differs in three ways:
##
## - It has no model. front.gd draws all units of a kind together, see placeholder_models.gd.
## - It does nothing by itself. front.gd calls step() a few times a second, and the GPU moves the
##   picture on in between.
## - It fights other surface units, digs in, and crosses water in a landing craft.

const ARRIVED := 5.0
const DUSTY := 6.0 # Metres per second from which a vehicle raises dust.
const HURRY := 7.0 # Metres per second squared.
const MARCH_TURN := 1.5 # Radians per second. Groups turn faster than single units on a route.
const AFLOAT := -0.4 # Ground lower than this is crossed in a landing craft.
const AFLOAT_PACE := 0.7
const DIG_TIME := {"infantry": 14.0}
const DIG_TIME_VEHICLE := 24.0
const DUG_COVER := 0.5 # Share of the damage that reaches a unit that is dug in. Missiles and bombs do all of theirs.
const EXPOSED := 1.5 # Of the damage to units in trucks and landing craft.
const SIGHT := 5.0 # Metres above the ground that guns and targets count as, for looking over hills.
const CANDIDATES := 14 # Hostile units that a gunner compares.
const WRECK_TIME := 50.0
const SINK_DELAY := 3.0
const FULL_BLAST_RANGE := 3500.0

const ALLIED_PAINT := Color(0.80, 1.0, 1.02)
const HOSTILE_PAINT := Color(1.22, 0.86, 0.66)
const BURNT := Color(0.06, 0.055, 0.05)

var front: Node3D
var group: RefCounted
var arms: Dictionary
var look := "" # What it is drawn as now.
var slot := -1
var goal := Vector2.ZERO
var pace := 0.0 # As fast as it may go now, in metres per second.
var facing := 0.0 # Yaw to take once it stands.
var digging := false
var dug := 0.0 # From 0 to 1.
var afloat := false
var stepped := 0.0 # When it was last stepped.
## Whether the last damage came from an aircraft, which is what earns points.
var struck_from_air := false
var prey: Node3D # May be gone.
var _reload := 0.0
var _dust_in := 0.0
var _works := -1 # Its slot among the earthworks.
var _works_look := ""
var _raised := 0.0


func _init() -> void:
	massed = true


## Put it on the map before it enters the tree.
func deploy(at: Vector2, yaw: float) -> void:
	_heading = yaw
	facing = yaw
	goal = at
	arms = CATALOG.ARMS.get(spec.arms, {})
	_reload = randf() * arms.get("pause", 0.0)
	afloat = not spec.naval and spec.speed > 0.0 and terrain.surface_height(at.x, at.y) < AFLOAT
	transform = _stand(at)


func _ready() -> void:
	set_physics_process(false)
	_join_side()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = spec.size
	collision.shape = box
	add_child(collision)
	model = Node3D.new() # Only a place to fire from.
	model.position.y = -spec.size.y * 0.5
	add_child(model)
	if spec.defense:
		defense = AIR_DEFENSE.new()
		defense.unit = self
		defense.rules = CATALOG.DEFENSES[spec.defense]
		add_child(defense)
	stepped = battle.now
	_dress()


func _join_side() -> void:
	add_to_group(_group)
	add_to_group("surface")
	if not is_enemy:
		add_to_group("allies")


## Buildings that survive the fight for a sector go over to the other side.
func change_side(hostile: bool) -> void:
	for name: StringName in [_group, &"allies"]:
		if is_in_group(name):
			remove_from_group(name)
	_set_side(hostile)
	_join_side()
	front.drop_contact(self)
	draw()


## It moves on between its steps, as the GPU draws it.
func current_position() -> Vector3:
	return global_position + velocity * clampf(battle.now - stepped, 0.0, 1.0) if alive else global_position


func aim_point() -> Vector3:
	return current_position()


# --- Damage ---

func take_damage(amount: float, missile_hit := false) -> bool:
	struck_from_air = true
	return super(amount * (spec.cover.y * maxf(_exposure(), 1.0) if missile_hit else spec.cover.x * _exposure()), missile_hit)


func take_bomb(amount: float) -> bool:
	struck_from_air = true
	return super.take_damage(amount, true)


## From the gun of another surface unit.
func take_shell(amount: float) -> bool:
	struck_from_air = false
	return super.take_damage(amount * spec.cover.z * _exposure(), true)


func _exposure() -> float:
	if afloat or look == "truck":
		return EXPOSED
	return lerpf(1.0, DUG_COVER, dug)


func value() -> float:
	return spec.worth * (0.4 + 0.6 * health / max_health)


# --- Steps ---

## Carry on for the time since the last step.
func step(now: float) -> void:
	var delta := now - stepped
	stepped = now
	if delta <= 0.0:
		return
	invulnerable = maxf(invulnerable - delta, 0.0)
	var moved := false
	if spec.speed > 0.0:
		moved = _drive(delta)
		_dig(delta)
	if not arms.is_empty():
		_fight(delta)
	var wanted := _wanted_look()
	if wanted != look:
		_dress()
	elif moved:
		draw()


## Returns whether it has to be drawn anew.
func _drive(delta: float) -> bool:
	# Where it touches the ground. On a slope the middle of the hull is not above that, and it would
	# slide a little further down with every step.
	var foot: Vector3 = position - basis.y * spec.size.y * 0.5
	var here := Vector2(foot.x, foot.z) + Vector2(velocity.x, velocity.z) * delta
	var offset := goal - here
	var distance := offset.length()
	var moving := distance > ARRIVED and pace > 0.0
	if not moving and _speed == 0.0 and velocity == Vector3.ZERO:
		# Turn on the spot toward the enemy, and otherwise leave everything as it is.
		if absf(wrapf(facing - _heading, -PI, PI)) > 0.05 and not spec.naval:
			_heading = rotate_toward(_heading, facing, MARCH_TURN * delta)
			global_transform = _stand(here)
			return true
		return false
	var limit := pace * (AFLOAT_PACE if afloat else 1.0)
	if moving:
		var rate: float = spec.turn * 1.6 if spec.naval else MARCH_TURN
		var turn := wrapf(atan2(-offset.x, -offset.y) - _heading, -PI, PI)
		_heading += clampf(turn, -rate * delta, rate * delta)
		_speed = move_toward(_speed, limit * clampf(1.25 - absf(turn), 0.2, 1.0), HURRY * delta)
		_speed = minf(_speed, maxf(distance, 2.0))
	else:
		_speed = 0.0
	afloat = not spec.naval and terrain.surface_height(here.x, here.y) < AFLOAT
	global_transform = _stand(here)
	var course := Vector2(-sin(_heading), -cos(_heading)) * _speed
	var climb := 0.0
	if not spec.naval and not afloat and _speed > 0.0:
		climb = terrain.surface_height(here.x + course.x, here.y + course.y) - terrain.surface_height(here.x, here.y)
	velocity = Vector3(course.x, climb, course.y)
	_dust_in -= delta
	if _dust_in <= 0.0 and _speed > DUSTY and not spec.naval and not afloat and look != "infantry":
		_dust_in = front.raise_dust(global_position - Vector3.UP * spec.size.y * 0.5)
	return true


## Standing on the ground, or floating.
func _stand(at: Vector2) -> Transform3D:
	if afloat:
		return Transform3D(Basis(Vector3.UP, _heading), Vector3(at.x, spec.size.y * 0.5, at.y))
	if kind == "infantry" and look != "truck":
		return Transform3D(Basis(Vector3.UP, _heading), Vector3(at.x, terrain.surface_height(at.x, at.y) + spec.size.y * 0.5, at.y))
	return _resting_pose(at)


func _dig(delta: float) -> void:
	var still: bool = velocity == Vector3.ZERO and not afloat and not spec.naval
	if digging and still:
		if dug < 1.0:
			dug = minf(dug + delta / DIG_TIME.get(kind, DIG_TIME_VEHICLE), 1.0)
			_raise_works()
	elif dug > 0.0 and not still:
		dug = 0.0
		if _works >= 0: # The holes stay behind.
			front.abandon_works(_works_look, _works)
			_works = -1
			_raised = 0.0


func _raise_works() -> void:
	if _works < 0:
		_works_look = "foxholes" if kind == "infantry" else "berm"
		_works = front.take_slot(_works_look)
		_raised = 0.0
	if dug - _raised > 0.08 or dug == 1.0:
		_raised = dug
		var pose := _ground_pose()
		pose.basis = pose.basis.scaled_local(Vector3(1.0, maxf(dug, 0.05), 1.0))
		front.write(_works_look, _works, pose, Color.WHITE, Vector3.ZERO)


# --- Fighting ---

func _fight(delta: float) -> void:
	_reload -= delta
	if _reload > 0.0 or battle.cease_fire or look == "truck" or (afloat and not spec.naval):
		return
	if not _can_hit(prey):
		prey = _find_prey()
	if prey == null:
		_reload = randf_range(0.6, 1.2)
		return
	_reload = arms.pause * randf_range(0.8, 1.25)
	var moving: bool = _speed > 1.0 and not spec.naval
	var hits: bool = randf() < arms.accuracy * (0.65 if moving else 1.0)
	front.fire(self, prey, arms, hits)
	if not spec.naval and spec.speed > 0.0 and not moving:
		var aim: Vector3 = prey.global_position - global_position
		facing = atan2(-aim.x, -aim.z)


func _can_hit(unit: Variant) -> bool:
	if not is_instance_valid(unit) or not unit.alive or unit.is_enemy == is_enemy:
		return false
	var distance: float = global_position.distance_to(unit.global_position)
	return distance < arms.range and distance >= arms.get("nearest", 0.0)


## The nearest of a few hostile units in reach, above all those this gun is good against.
func _find_prey() -> Node3D:
	if group == null:
		return null
	var best: Node3D
	var least := INF
	var looked := 0
	for foe: RefCounted in group.contacts:
		if foe.units.is_empty():
			continue
		var first := randi() % int(foe.units.size())
		for i in mini(foe.units.size(), 6):
			var unit: Node3D = foe.units[(first + i) % foe.units.size()]
			if not _can_hit(unit):
				continue
			var cost: float = global_position.distance_to(unit.global_position) / maxf(arms.versus[unit.spec.hardness], 0.05) * randf_range(0.8, 1.2)
			if cost < least and (arms.get("indirect", false) or _looks_over(unit)):
				least = cost
				best = unit
			looked += 1
		if looked >= CANDIDATES:
			break
	return best


## No hill stands between the two. A few places on the way are enough.
func _looks_over(unit: Node3D) -> bool:
	var from := global_position + Vector3.UP * SIGHT
	var to := unit.global_position + Vector3.UP * SIGHT
	for share: float in [0.2, 0.4, 0.6, 0.8]:
		var at := from.lerp(to, share)
		if terrain.surface_height(at.x, at.z) > at.y:
			return false
	return true


func muzzle() -> Vector3:
	return global_position + Vector3.UP * spec.size.y * 0.35


# --- Looks ---

func _wanted_look() -> String:
	if afloat and not spec.naval:
		return "landing_craft"
	if kind == "infantry" and group and group.rides():
		return "truck"
	return kind


## Move to the batch that draws what it looks like now.
func _dress() -> void:
	if slot >= 0:
		front.release_slot(look, slot)
	look = _wanted_look()
	slot = front.take_slot(look)
	draw()


func _ground_pose() -> Transform3D:
	return Transform3D(global_basis, global_position - global_basis.y * spec.size.y * 0.5)


func draw() -> void:
	if slot < 0:
		return
	if alive:
		front.write(look, slot, _ground_pose(), HOSTILE_PAINT if is_enemy else ALLIED_PAINT, velocity)


## Give its places in the batches back.
func undress() -> void:
	if slot >= 0:
		front.release_slot(look, slot)
		slot = -1
	if _works >= 0:
		front.abandon_works(_works_look, _works)
		_works = -1


# --- End ---

func _die() -> void:
	alive = false
	velocity = Vector3.ZERO
	set_deferred("collision_layer", 0)
	for name: StringName in [_group, &"allies"]:
		if is_in_group(name):
			remove_from_group(name)
	var camera := get_viewport().get_camera_3d()
	if camera and camera.global_position.distance_to(global_position) < FULL_BLAST_RANGE and EXPLOSION._active < 6:
		var boom := EXPLOSION.new()
		boom.blast_scale = spec.blast
		boom.wreck_blast = true
		boom.surface = EXPLOSION.Surface.WATER if spec.naval or afloat else EXPLOSION.Surface.GROUND
		boom.position = global_position
		get_tree().current_scene.add_child(boom)
	else:
		battle.draw_blast(global_position + Vector3.UP * 3.0, spec.blast * 1.2)
		AudioBank.play_at("explosion", global_position, 200.0)
	var pose := _ground_pose()
	var burns := kind != "infantry" and not afloat
	var tower: Node3D
	if burns and SMOKE.wants_tower(spec.blast):
		tower = SMOKE.raise_tower(front, global_position, clampf(spec.size.x, 6.0, 15.0), battle._eye())
	if burns and tower == null and front.may_smoke(global_position):
		var smoke := SMOKE.new()
		smoke.width = clampf(spec.size.x, 5.0, 14.0)
		add_child(smoke)
	if spec.speed == 0.0:
		pose.basis = pose.basis.scaled_local(Vector3(1.0, 0.45, 1.0))
	front.write(look, slot, pose, BURNT, Vector3.ZERO)
	destroyed.emit()
	if spec.speed > 0.0:
		_clear_away()


## Ruins stay until they are rebuilt. Everything else disappears after a while.
func _clear_away() -> void:
	if spec.naval or afloat:
		await get_tree().create_timer(SINK_DELAY, false).timeout
		var pose := _ground_pose()
		for i in 60:
			await get_tree().physics_frame
			pose.origin.y -= spec.size.y * 0.03
			if slot >= 0:
				front.write(look, slot, pose, BURNT, Vector3.ZERO)
	else:
		await get_tree().create_timer(WRECK_TIME if kind != "infantry" else 1.0, false).timeout
	undress()
	queue_free()
