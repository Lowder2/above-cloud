extends Node3D
## Lets one sky hold a thousand AI jets.
##
## The jets nearest the player stay complete: model, audio, trails and a physics
## body at 60 Hz. The rest run the same pilot and flight model through far_step()
## at a lower rate and are drawn in one batch per aircraft type. The GPU moves
## them between steps. Battles of up to DETAILED jets never use the distant path.

const MODEL := preload("res://scripts/player/glb_jet_model.gd")
const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const FAR_MESH := preload("res://scripts/world/far_jet_mesh.gd")
const MISSILE := preload("res://scripts/weapons/missile.gd")
const TARGET := preload("res://scripts/weapons/target.gd")
const EXPLOSION := preload("res://scripts/fx/explosion.gd")
const SMOKE := preload("res://scripts/fx/smoke_column.gd")

const DETAILED := 24
const DETAIL_SLACK := 8 # Stops jets at the boundary from switching back and forth.
const SWAPS_PER_TICK := 1
const SORT_TICKS := 12
const STEP_TICKS := 3 # Distant jets think at 20 Hz until MAX_STEPS stretches that.
const MAX_STEPS := 160
const MISSILE_STEP_TICKS := 3
const MAX_FULL_MISSILES := 10
const VAPOR_RANGE := 1200.0 # In large battles. Trails fade out over the last quarter.
const SMOKE_RANGE := 3500.0 # Distant jets farther from the view show no damage smoke.
const MAX_SMOKE := 32 # Once this many jets smoke, distant ones no longer start.
const BURNER := 0.4 # Matches battle_motion.gdshaderinc.
const PLAYER_HUNTERS := 2
const ORDERED_RANK := 100 # Above every skill level.
const WRECK_TIME := 2.6
## Bombers fall until they hit something.
const LONGEST_FALL := 60.0
const STEER_CHANCE := 0.3 # That the crew of a falling bomber can still steer for a target.
const STEER_REACH := 0.8 # How far that is from where it would fall anyway, as a share of the way there.
const CRASH_RADIUS := 75.0 # Around the hull of a unit.
const CRASH_DAMAGE := Vector2(12.0, 3.0) # On the spot and at the edge.
const JET_CRASH_RADIUS := 45.0
const JET_CRASH_DAMAGE := 6.0
const MAX_BLASTS := 256
const BLAST_REACH := 240.0 # Distant blasts are a rumble under the nearby fight.
const MISSILE_SLOTS := 1024
const STRIDE := 20 # 12 transform, 4 color and 4 custom floats per instance.

var player: CharacterBody3D
## A cutscene camera to keep jets complete around, or null for the player.
var viewer: Node3D
## Nobody fires during a cutscene.
var cease_fire := false
## How many of the jets nearest the view are complete.
var most_detailed := DETAILED
## Whether distant jets carry the marker of their team, as on the HUD.
var shows_markers := true
var terrain: Node3D
var summit: float
var now := 0.0
var jets: Array[CharacterBody3D] = []
var near: Array[CharacterBody3D] = []
var far: Array[CharacterBody3D] = []
## Radar strokes for distant jets, two world XZ points each.
var hostile_blips := PackedVector2Array()
var allied_blips := PackedVector2Array()
var blip_time := 0.4 # Seconds of flight that each stroke covers. The HUD sets it to suit the scale.
## Enemies currently after the player.
var hunters: Array[CharacterBody3D] = []

var _cursor := 0
var _tick := 0
var _swaps: Array[CharacterBody3D] = []
var _flocks := {} # Aircraft ID to Batch.
var _models := {} # Spare full models by aircraft ID.
var _kept: Array[Resource] = [] # Files of prepared aircraft, which would otherwise be loaded again.
var _missiles: Array[FarMissile] = []
var _missile_batch: Batch
var _blasts: Batch
var _next_blast := 0
var _wrecks: Array[Dictionary] = [] # Batch slots to reuse once each wreck has exploded.
var steer_chance := STEER_CHANCE
var _crash_rng := RandomNumberGenerator.new()


## A MultiMesh with reusable slots. Writes go to one buffer, uploaded once per tick.
class Batch:
	var node := MultiMeshInstance3D.new()
	var materials: Array[ShaderMaterial] = []
	var _data := PackedFloat32Array()
	var _free: Array[int] = []
	var _dirty := false

	func _init(mesh: Mesh, slots: int) -> void:
		for surface in mesh.get_surface_count():
			materials.append(mesh.surface_get_material(surface))
		node.multimesh = MultiMesh.new()
		node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		node.multimesh.use_colors = true
		node.multimesh.use_custom_data = true
		node.multimesh.mesh = mesh
		# Instances move in the shader, so the engine cannot cull by their bounds.
		node.custom_aabb = AABB(Vector3.ONE * -100000.0, Vector3.ONE * 200000.0)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_grow(slots)

	func _grow(slots: int) -> void:
		var used := node.multimesh.instance_count
		node.multimesh.instance_count = slots
		_data.resize(slots * STRIDE)
		for i in range(slots - 1, used - 1, -1):
			_free.append(i)
		_dirty = true

	func take() -> int:
		if _free.is_empty():
			_grow(node.multimesh.instance_count * 2)
		return _free.pop_back()

	func release(slot: int) -> void:
		write(slot, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO), Color(), Color())
		_free.append(slot)

	func write(slot: int, pose: Transform3D, color: Color, custom: Color) -> void:
		var i := slot * STRIDE
		var b := pose.basis
		_data[i] = b.x.x
		_data[i + 1] = b.y.x
		_data[i + 2] = b.z.x
		_data[i + 3] = pose.origin.x
		_data[i + 4] = b.x.y
		_data[i + 5] = b.y.y
		_data[i + 6] = b.z.y
		_data[i + 7] = pose.origin.y
		_data[i + 8] = b.x.z
		_data[i + 9] = b.y.z
		_data[i + 10] = b.z.z
		_data[i + 11] = pose.origin.z
		_data[i + 12] = color.r
		_data[i + 13] = color.g
		_data[i + 14] = color.b
		_data[i + 15] = color.a
		_data[i + 16] = custom.r
		_data[i + 17] = custom.g
		_data[i + 18] = custom.b
		_data[i + 19] = custom.a
		_dirty = true

	func upload(time: float) -> void:
		for material in materials:
			material.set_shader_parameter("battle_time", time)
		if _dirty:
			node.multimesh.buffer = _data
			_dirty = false


## Same guidance, fuse and damage as missile.gd, without nodes.
class FarMissile:
	const flare_chance := MISSILE.AI_FLARE_CHANCE # The player only fires complete missiles.
	var target: Node3D:
		set(value):
			if is_instance_valid(target) and target.is_aircraft:
				target.inbound.erase(self)
			target = value
			if is_instance_valid(target) and target.is_aircraft:
				target.inbound[self] = true
	var position: Vector3
	var direction: Vector3
	var speed: float
	var life := 9.0
	var flight_time := 0.0
	var hit_scale := 1.0
	var from_ai_jet := false
	var slot: int


func _ready() -> void:
	process_physics_priority = 2 # After detailed jets and missiles have moved.
	summit = terrain.summit
	_missile_batch = Batch.new(_streak_mesh(), MISSILE_SLOTS)
	add_child(_missile_batch.node)
	_blasts = Batch.new(_blast_mesh(), MAX_BLASTS)
	add_child(_blasts.node)


func is_large() -> bool:
	return not far.is_empty()


## Call before the jet enters the tree, so a distant jet never builds its model.
func enlist(jet: CharacterBody3D) -> void:
	jet.battle = self
	jet.detailed = jets.size() < most_detailed or jet.keep_detailed
	jets.append(jet)
	jet.tree_exiting.connect(retire.bind(jet))
	if jet.detailed:
		near.append(jet)
	else:
		jet.ready.connect(_send_far.bind(jet), CONNECT_ONE_SHOT)


func retire(jet: CharacterBody3D) -> void:
	jets.erase(jet)
	near.erase(jet)
	hunters.erase(jet)
	_swaps.erase(jet)
	_leave_far(jet)


func _send_far(jet: CharacterBody3D) -> void:
	if jet.velocity.is_zero_approx():
		jet._update_velocity()
	jet.far_time = now
	jet.far_slot = _flock(jet.aircraft_spec).take()
	far.append(jet)
	_draw(jet)


func _leave_far(jet: CharacterBody3D) -> void:
	if jet.far_slot < 0:
		return
	_flock(jet.aircraft_spec).release(jet.far_slot)
	jet.far_slot = -1
	far.erase(jet)


## Build what the first jet of each type needs, both near and far. Call this behind the loading
## screen, since it takes up to half a second for each.
func prepare(ids: Array) -> void:
	for id: String in ids:
		_flock(CATALOG.get_by_id(id))
	stock(ids)


## Keep a complete model of each of these at hand.
func stock(ids: Array) -> void:
	for id: String in ids:
		var spec := CATALOG.get_by_id(id)
		_kept.append(load(spec.model_path))
		if not _models.get(id, []).is_empty():
			continue
		var spare := MODEL.new()
		spare.configure(spec)
		add_child(spare) # It is built when it enters the tree.
		remove_child(spare)
		return_model(id, spare)


func _flock(spec: Dictionary) -> Batch:
	if not _flocks.has(spec.id):
		var batch := Batch.new(FAR_MESH.build(spec), 128)
		_flocks[spec.id] = batch
		for material in batch.materials:
			material.set_shader_parameter("marker_range", terrain.stage.marker_range) # Only the marker has these.
			material.set_shader_parameter("shown", shows_markers)
		add_child(batch.node)
	return _flocks[spec.id]


func _physics_process(delta: float) -> void:
	now += delta
	_tick += 1
	if not far.is_empty():
		_step_far()
		if _tick % SORT_TICKS == 0:
			_sort_by_distance()
		for i in mini(SWAPS_PER_TICK, _swaps.size()):
			_swap(_swaps.pop_back())
		if _tick % 3 == 0:
			_update_blips()
	elif not hostile_blips.is_empty() or not allied_blips.is_empty():
		hostile_blips.clear()
		allied_blips.clear()
	_step_missiles()
	for i in range(_wrecks.size() - 1, -1, -1):
		if now >= _wrecks[i].until:
			_wrecks[i].batch.release(_wrecks[i].slot)
			AudioBank.play_at("explosion", _wrecks[i].end, BLAST_REACH)
			if _wrecks[i].heavy:
				draw_blast(_wrecks[i].end, EXPLOSION.PLANE * 1.6)
				crash_heavy(_wrecks[i].end)
			_wrecks.remove_at(i)
	for batch: Batch in _flocks.values():
		batch.upload(now)
	_missile_batch.upload(now)
	_blasts.upload(now)


func _step_far() -> void:
	for i in mini(ceili(far.size() / float(STEP_TICKS)), MAX_STEPS):
		if far.is_empty():
			return
		_cursor = (_cursor + 1) % far.size()
		var jet := far[_cursor]
		var delta: float = now - jet.far_time
		if delta <= 0.0:
			continue
		jet.far_time = now
		jet.far_step(delta)
		if jet.far_slot >= 0:
			_draw(jet)


func _draw(jet: CharacterBody3D) -> void:
	var rates: Vector3 = jet.turn_rates()
	var motion: Vector3 = jet.velocity
	_flocks[jet.aircraft_spec.id].write(jet.far_slot, jet.global_transform,
		Color(rates.x, rates.y, rates.z, (1.0 if jet.is_enemy else 0.0) + jet.afterburner_level * BURNER),
		Color(motion.x, motion.y, motion.z, jet.far_time))


func _eye() -> Vector3:
	return viewer.global_position if viewer else player.global_position


## Sort at once after the view jumps, instead of one jet at a time.
func refocus() -> void:
	if far.is_empty():
		return
	_sort_by_distance()
	while not _swaps.is_empty():
		_swap(_swaps.pop_back())


## Take every missile out of the air without a blast.
func clear_missiles() -> void:
	for missile in get_tree().get_nodes_in_group("missiles"):
		missile.target = null
		missile.queue_free()
	for missile in _missiles:
		missile.target = null
		_missile_batch.release(missile.slot)
	_missiles.clear()


## Keep the nearest jets complete, along with story aircraft and any the player is fighting.
func _sort_by_distance() -> void:
	var eye := _eye()
	var engaged := {}
	if is_instance_valid(player.targeting.tracked):
		engaged[player.targeting.tracked] = true
	for missile in get_tree().get_nodes_in_group("missiles"):
		if is_instance_valid(missile.target):
			engaged[missile.target] = true
	# Distance in the high bits and index in the low bits lets a native sort rank them.
	var ranks := PackedInt64Array()
	for i in jets.size():
		var jet := jets[i]
		var distance := 0 if jet.keep_detailed or engaged.has(jet) else int(jet.global_position.distance_squared_to(eye)) + 1
		ranks.append((distance << 16) | i)
	ranks.sort()
	var promotions: Array[CharacterBody3D] = []
	var demotions: Array[CharacterBody3D] = []
	for rank in ranks.size():
		var jet := jets[ranks[rank] & 0xffff]
		if (rank < most_detailed or jet.keep_detailed) and not jet.detailed:
			promotions.append(jet)
		elif rank >= most_detailed + DETAIL_SLACK and jet.detailed and not jet.keep_detailed:
			demotions.append(jet)
	# Nearest first. _swaps is consumed from the back.
	promotions.reverse()
	_swaps = promotions
	for jet in demotions:
		_swap(jet)


func _swap(jet: CharacterBody3D) -> void:
	if not is_instance_valid(jet) or jet.dead:
		return
	if jet.detailed:
		jet.set_detailed(false)
		near.erase(jet)
		_send_far(jet)
	else:
		jet.global_transform = Transform3D(jet._turned_basis(now - jet.far_time), jet.current_position())
		_leave_far(jet)
		jet.set_detailed(true)
		near.append(jet)


func _update_blips() -> void:
	hostile_blips.clear()
	allied_blips.clear()
	for jet in far:
		var motion := jet.velocity
		var at: Vector3 = jet.global_position + motion * (now - jet.far_time)
		var point := Vector2(at.x, at.z)
		var blips := hostile_blips if jet.is_enemy else allied_blips
		blips.append(point)
		blips.append(point + Vector2(motion.x, motion.z) * blip_time)


## Only a few enemies may chase the player at once. When every place is taken, a better
## pilot can still replace the weakest one, and one ordered to attack the player replaces
## any who chose to.
func can_hunt_player(jet: CharacterBody3D) -> bool:
	return hunters.size() < PLAYER_HUNTERS or hunters.has(jet) \
		or _hunter_rank(_weakest_hunter()) < _hunter_rank(jet)


## Targeting reports every change of an enemy's contact here.
func update_hunter(jet: CharacterBody3D, contact: Node3D) -> void:
	if contact != player:
		hunters.erase(jet)
	elif not hunters.has(jet):
		if hunters.size() >= PLAYER_HUNTERS:
			_weakest_hunter().targeting.track(null)
		hunters.append(jet)


func _hunter_rank(jet: CharacterBody3D) -> int:
	return ORDERED_RANK if jet.pilot.order == jet.pilot.Order.ATTACK and jet.pilot.subject == player else jet.pilot.skill


## The farthest of the least skilled hunters.
func _weakest_hunter() -> CharacterBody3D:
	var weakest := hunters[0]
	var eye := player.global_position
	for jet in hunters:
		var skill := _hunter_rank(jet) - _hunter_rank(weakest)
		if skill < 0 or (skill == 0 and jet.global_position.distance_squared_to(eye) > weakest.global_position.distance_squared_to(eye)):
			weakest = jet
	return weakest


func vapor_level(jet: CharacterBody3D) -> float:
	if far.is_empty():
		return 1.0
	return 1.0 - smoothstep(VAPOR_RANGE * 0.75, VAPOR_RANGE, jet.global_position.distance_to(_eye()))


## Damaged complete jets always smoke. Distant ones do near the view, up to a limit.
func shows_smoke(jet: CharacterBody3D, smoking: bool) -> bool:
	if jet.detailed:
		return true
	if jet.global_position.distance_to(_eye()) > SMOKE_RANGE:
		return false
	return smoking or get_tree().get_node_count_in_group("damage_smoke") < MAX_SMOKE


## The player needs a "plain" one, which no AI jet has used. Those carry the colors of a team.
func take_model(id: String, plain := false) -> Node3D:
	var spares: Array = _models.get(id, [])
	if plain:
		var index := spares.find_custom(func(model): return model._team < 0.0)
		return spares.pop_at(index) if index >= 0 else null
	return spares.pop_back() if not spares.is_empty() else null


func return_model(id: String, model: Node3D) -> void:
	_models.get_or_add(id, []).append(model)


func _exit_tree() -> void:
	for spares: Array in _models.values():
		for model: Node3D in spares:
			model.free()
	_models.clear()


func shoot_down(jet: CharacterBody3D) -> void:
	if jet.health > 0:
		_blast(jet.global_position, EXPLOSION.CRASH, "ground_impact" if jet.global_position.y >= 2.2 else "water_impact")
		retire(jet)
		return
	# Leave the airframe tumbling on its last course until it explodes.
	var batch := _flock(jet.aircraft_spec)
	var slot := batch.take()
	var motion: Vector3 = jet.velocity
	var heavy: bool = jet.is_heavy()
	var pose := jet.global_transform
	if heavy:
		var prey := last_target(jet, motion)
		if prey:
			var time := time_to_fall(pose.origin.y - prey.global_position.y, motion.y)
			var wanted: Vector3 = (prey.global_position + prey.velocity * time - pose.origin) / carry(time)
			var turn := Vector2(motion.x, motion.z).angle_to(Vector2(wanted.x, wanted.z))
			pose.basis = Basis(Vector3.UP, -turn) * pose.basis
			motion = Vector3(wanted.x, motion.y, wanted.z)
	var fall := _fall_time(pose.origin, motion, LONGEST_FALL if heavy else WRECK_TIME)
	# The nose of a bomber drops slowly, since it has a long way to go.
	var tumble := Vector2(-0.12, [-1.0, 1.0].pick_random() * randf_range(0.75, 1.8)) if not heavy else Vector2(-minf(0.12, 1.1 / maxf(fall, 1.0)), 0.0)
	batch.write(slot, pose, Color(tumble.x, 0.0, tumble.y, 2.0 + fall), Color(motion.x, motion.y, motion.z, now))
	_blast(jet.global_position, EXPLOSION.MISSILE_KILL, "airframe_kill")
	var end := _falling(pose.origin, motion, fall)
	if heavy:
		end.y = maxf(terrain.surface_height(end.x, end.z), 0.0)
	else:
		draw_blast(end, EXPLOSION.PLANE, fall)
	_wrecks.append({"batch": batch, "slot": slot, "until": now + fall + 0.1, "end": end, "heavy": heavy})
	retire(jet)


# --- Falling bombers ---

## Metres that a wreck glides in this time for each metre per second of its speed.
static func carry(time: float) -> float:
	return (1.0 - exp(-0.16 * time)) / 0.16


## Seconds until a wreck is this much lower.
static func time_to_fall(height: float, climb: float) -> float:
	var time := 0.0
	while time < LONGEST_FALL and height + climb * carry(time) - 4.905 * time * time > 0.0:
		time += 0.1
	return time


## What the crew of a bomber steers for while it falls, or null if it just falls: the hostile unit
## closest to where it would come down anyway.
func last_target(jet: CharacterBody3D, motion: Vector3) -> Node3D:
	if _crash_rng.randf() >= steer_chance:
		return null
	var from := jet.global_position
	var ground := maxf(terrain.surface_height(from.x, from.z), 0.0)
	var way := Vector3(motion.x, 0.0, motion.z) * carry(time_to_fall(from.y - ground, motion.y))
	var reach := maxf(way.length() * STEER_REACH, CRASH_RADIUS)
	var best: Node3D
	for unit in get_tree().get_nodes_in_group(jet.target_group):
		if unit.is_aircraft or not unit.alive or not unit.is_in_group("surface"):
			continue
		var gap := Vector2(from.x + way.x - unit.global_position.x, from.z + way.z - unit.global_position.z).length()
		if gap < reach:
			reach = gap
			best = unit
	return best


## A bomber has come down here. That hurts everybody nearby, whichever side they are on.
func crash_heavy(at: Vector3) -> void:
	for unit in get_tree().get_nodes_in_group("surface"):
		if not unit.alive:
			continue
		var gap: float = TARGET.hull_point(unit, at, at).distance_to(at) - unit.hit_radius
		if gap < CRASH_RADIUS:
			unit.take_bomb(lerpf(CRASH_DAMAGE.x, CRASH_DAMAGE.y, maxf(gap, 0.0) / CRASH_RADIUS))
	for jet: CharacterBody3D in jets + [player]:
		if not jet.dead and TARGET.distance_to_jet(jet, at) < JET_CRASH_RADIUS:
			jet.take_damage(JET_CRASH_DAMAGE, true)
	SMOKE.raise_tower(get_parent(), at, 11.0, _eye())


## Matches battle_motion.gdshaderinc.
func _falling(from: Vector3, motion: Vector3, time: float) -> Vector3:
	return from + motion * ((1.0 - exp(-0.16 * time)) / 0.16) + Vector3.DOWN * 4.905 * time * time


func _fall_time(from: Vector3, motion: Vector3, longest: float) -> float:
	var time := 0.0
	while time < longest:
		var point := _falling(from, motion, time + 0.2)
		if point.y < 0.0 or (point.y < summit and point.y < terrain.clearance_height(point.x, point.z)):
			break
		time += 0.2
	return minf(time, longest)


## A fireball drawn entirely by the GPU. The oldest is replaced when all are in use.
func draw_blast(at: Vector3, size: float, delay := 0.0) -> void:
	_next_blast = (_next_blast + 1) % MAX_BLASTS
	_blasts.write(_next_blast, Transform3D(Basis.IDENTITY, at), Color(), Color(now + delay, size, 0.0, randf()))


func _blast(at: Vector3, size: float, sound: String) -> void:
	draw_blast(at, size)
	AudioBank.play_at(sound, at, BLAST_REACH)


func add_flash(at: Vector3, size: float) -> void:
	_next_blast = (_next_blast + 1) % MAX_BLASTS
	_blasts.write(_next_blast, Transform3D(Basis.IDENTITY, at), Color(), Color(now, size, 1.0, randf()))


## Shots at the player always use a complete missile. So do nearby jets, up to a limit.
func wants_light_missile(shooter: Node3D, target: Node3D) -> bool:
	if far.is_empty() or target == player or not is_instance_valid(target):
		return false
	return not shooter.detailed or get_tree().get_node_count_in_group("missiles") >= MAX_FULL_MISSILES


func launch(from: Transform3D, speed: float, target: Node3D, hit_scale := 1.0, from_ai_jet := false) -> void:
	var missile := FarMissile.new()
	missile.position = from.origin
	missile.direction = -from.basis.z
	missile.speed = speed
	missile.target = target
	missile.hit_scale = hit_scale
	missile.from_ai_jet = from_ai_jet
	missile.slot = _missile_batch.take()
	_missiles.append(missile)
	_draw_missile(missile)


## Every missile in the air, complete or not. All have a direction and a target.
func missiles() -> Array:
	return get_tree().get_nodes_in_group("missiles") + _missiles


func _draw_missile(missile: FarMissile) -> void:
	var motion := missile.direction * missile.speed
	_missile_batch.write(missile.slot, Transform3D(Basis.IDENTITY, missile.position),
		Color(missile.flight_time, minf(missile.life, 1.0), 0.0, 1.0), Color(motion.x, motion.y, motion.z, now))


func _step_missiles() -> void:
	var delta := MISSILE_STEP_TICKS * get_physics_process_delta_time()
	var i := _tick % MISSILE_STEP_TICKS
	while i < _missiles.size():
		var missile := _missiles[i]
		if _step_missile(missile, delta):
			_draw_missile(missile)
			i += MISSILE_STEP_TICKS
		else:
			missile.target = null
			_missile_batch.release(missile.slot)
			var last: FarMissile = _missiles.pop_back()
			if last != missile:
				_missiles[i] = last
				# Its next turn is close enough. Motion follows the drawn path either way.
				i += MISSILE_STEP_TICKS


func _step_missile(missile: FarMissile, delta: float) -> bool:
	missile.life -= delta
	missile.flight_time += delta
	if missile.life <= 0.0:
		return false
	var previous := missile.position
	missile.position += missile.direction * missile.speed * delta
	# Before the ground, which is just behind the target.
	if is_instance_valid(missile.target) and missile.target.is_in_group("surface") and _strikes_surface_unit(missile, previous):
		return false
	if missile.position.y < 0.0 or (missile.position.y < summit \
			and missile.position.y < terrain.clearance_height(missile.position.x, missile.position.z)):
		_blast(missile.position, EXPLOSION.MISSILE_MISS, "ground_impact" if missile.position.y >= 0.0 else "water_impact")
		return false
	missile.speed = minf(missile.speed + MISSILE.ACCEL * (1.25 if missile.flight_time < MISSILE.BOOST_TIME else 0.7) * delta, MISSILE.MAX_SPEED)
	if not is_instance_valid(missile.target) or not missile.target.alive:
		missile.target = null
		missile.life = minf(missile.life, 1.5)
		return true
	var target := missile.target
	var point: Vector3 = target.aim_point()
	var closest := MISSILE.closest_pass(target, previous, missile.position, delta)
	var on_surface := target.is_in_group("surface")
	if not on_surface and closest.distance_to(point) < MISSILE.fuse_radius(target) * missile.hit_scale:
		var hit: bool = target.is_aircraft and target.take_damage(TARGET.damage_to(target, MISSILE.DAMAGE, missile.from_ai_jet), true)
		_blast(closest, EXPLOSION.MISSILE_HIT if hit else EXPLOSION.MISSILE_MISS, "missile_impact" if hit else "explosion")
		return false
	var turn_rate := MISSILE.SURFACE_TURN_RATE if on_surface else MISSILE.AI_TURN_RATE
	var desired := (point - missile.position).normalized()
	var angle := missile.direction.angle_to(desired)
	if angle > PI * 0.5:
		missile.target = null
	elif angle > 0.0001:
		missile.direction = missile.direction.slerp(desired, minf(turn_rate * delta / angle, 1.0)).normalized()
	return true


func _strikes_surface_unit(missile: FarMissile, from: Vector3) -> bool:
	var target := missile.target
	var hull := TARGET.hull_point(target, from, missile.position)
	var closest := Geometry3D.get_closest_point_to_segment(hull, from, missile.position)
	if target.dead or closest.distance_to(hull) > target.hit_radius:
		return false
	target.take_damage(MISSILE.DAMAGE, true)
	_blast(closest, EXPLOSION.MISSILE_HIT, "missile_impact")
	return true


func _material(shader: Shader, priority: int) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	material.render_priority = priority
	return material


func _streak_mesh() -> Mesh:
	var strip := PlaneMesh.new()
	strip.size = Vector2(2.0, 1.0)
	strip.subdivide_depth = 6
	strip.center_offset = Vector3(0.0, 0.0, 0.5)
	strip.material = _material(preload("res://shaders/far_missile.gdshader"), 101)
	return strip


func _blast_mesh() -> Mesh:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 2.0
	quad.material = _material(preload("res://shaders/far_blast.gdshader"), 102)
	return quad
