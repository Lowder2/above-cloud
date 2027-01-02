extends Node3D
## A military airport: hangars, a tower and one to four runways. It belongs to a sector and to
## whoever holds that. Jets start from its hangars and return to them, see ground_run.gd.
##
## With several runways, the last one is kept free for the player. A single one is shared, so the
## player may have to wait for the jet that is using it. Nobody else gets it meanwhile.

const PLAN := preload("res://scripts/warfare/airfield_plan.gd")
const RUN := preload("res://scripts/warfare/ground_run.gd")
const MODELS := preload("res://scripts/warfare/placeholder_models.gd")

const NAMES := {"headquarters": "AIR BASE", "base": "AIRFIELD", "harbor": "FLOATING AIRFIELD"}
const ENTRY_RANGE := 2300.0 # Around the last point of the holding pattern, seen from above.
const ENTRY_ANGLE := 0.9 # Radians off the direction of the runway.
const LONG_WAIT := 15.0 # Jets on the ground that have waited this long go before those in the air.
const NARROW := 0.72 # Cosine of the angle within which another jet is ahead.
const LOOK_AHEAD := 130.0
const DECK_DEPTH := 16.0
const LAMP_RANGE := 7000.0
## Visitors, which only land or take off to keep the place busy while the player is near.
const GUEST_RANGE := 11000.0
const GUEST_GAP := Vector2(9.0, 22.0) # Seconds.
const GUEST_SKILL := 2 # An ordinary Pilot, see enemy_pilot.gd.
const GUEST_MOVERS := 3 # No visitors while this many jets move here.
const GUEST_SPARE := 2 # Jets short of the limit of a detailed battle.
const GUEST_FAR := 9000.0 # Visitors that are this far from the player disappear.

var front: Node3D
var world: Node3D
var sector: RefCounted
var runways := 1
var naval := false
var movers: Array[RUN] = []
## Jets that landed and have reached a hangar.
var housed := 0
## The player has asked for a runway and not got one yet.
var player_waits := false

var _holders: Array = [] # Of each runway: a run, the player's jet, or null.
var _rooms: Array = [] # Of each hangar: a run or null.
var _guests: Array[CharacterBody3D] = [] # Visitors that have taken off.
var _guest_in := 4.0


func setup(owner_front: Node3D, own_sector: RefCounted, field: RefCounted) -> void:
	front = owner_front
	world = owner_front.world
	sector = own_sector
	runways = field.runways
	naval = field.naval
	position = Vector3(field.at.x, field.height, field.at.y)
	rotation.y = field.yaw
	_holders.resize(runways)
	_rooms.resize(PLAN.HANGARS)


func _ready() -> void:
	_build()


var is_enemy: bool:
	get: return sector.is_enemy

var title: String:
	get: return "%s %s" % [sector.title, NAMES.get(sector.kind, "AIRFIELD")]


## Nobody can start, land or be serviced while the enemy is in the sector.
func is_open() -> bool:
	return front.running and not sector.contested


# --- Runways ---

## The one that is only for the player, or -1.
func reserved() -> int:
	return runways - 1 if runways > 1 else -1


## Take a free runway for an AI jet. Returns -1 if there is none.
func claim(run: RUN) -> int:
	if player_waits and runways == 1:
		return -1
	if run.phase == RUN.Phase.APPROACH and movers.any(func(other): return other.phase == RUN.Phase.WAIT and other.waited > LONG_WAIT):
		return -1
	for i in runways:
		if i != reserved() and _holders[i] == null:
			_holders[i] = run
			return i
	return -1


## The same for the player, who has to ask again until it works.
func claim_for_player() -> int:
	var mine := maxi(reserved(), 0)
	if _holders[mine] != null and _holders[mine] != world.jet:
		player_waits = true
		return -1
	player_waits = false
	_holders[mine] = world.jet
	return mine


func release(holder: Object) -> void:
	if holder == world.jet:
		player_waits = false
	for i in runways:
		if is_same(_holders[i], holder):
			_holders[i] = null


func leave_hangar(run: RUN) -> void:
	for i in _rooms.size():
		if is_same(_rooms[i], run):
			_rooms[i] = null


func holder(runway: int) -> Object:
	return _holders[runway]


## Metres that are free ahead of a jet on the taxiway, until "space" behind the next one. Of two that
## are in each other's way, such as one that comes out of a hangar beside another, the one that
## started first goes on.
func room_ahead(run: RUN, space: float) -> float:
	var ahead: Vector3 = -run.jet.global_basis.z
	var least := INF
	for other in movers:
		if other == run or not other.is_taxiing() or not is_instance_valid(other.jet):
			continue
		var gap: Vector3 = other.jet.global_position - run.jet.global_position
		var toward := gap.normalized()
		if gap.length() > LOOK_AHEAD or toward.dot(ahead) <= NARROW:
			continue
		if toward.dot(other.jet.global_basis.z) <= NARROW or movers.find(other) < movers.find(run):
			least = minf(least, gap.length() - space * (1.35 if other.jet.reach != run.jet.reach else 1.0))
	return maxf(least, 0.0)


# --- Jets ---

func has_room() -> bool:
	return _rooms.has(null)


## A new jet in a free hangar, which taxies to a runway and takes off. Null if all are full.
func launch(level: int, aircraft_id: String) -> CharacterBody3D:
	var room := _rooms.find(null)
	if room < 0 or not is_open():
		return null
	var place := global_transform * Transform3D(Basis(Vector3.UP, -PI * 0.5), PLAN.hangar(runways, room) + Vector3.UP * 2.0)
	var jet: CharacterBody3D = world._spawn_ai(level, aircraft_id, place, is_enemy)
	var run := RUN.new(self, jet)
	_rooms[room] = run
	_add(run)
	run.depart(room)
	return jet


## The points to circle through while waiting to land, in the world.
func holding() -> Array:
	return PLAN.holding(runways, 0).map(func(point): return to_global(point))


## Let a jet land if it is in the right place and a runway and a hangar are free.
func accept(jet: CharacterBody3D) -> bool:
	if not is_open() or not has_room():
		return false
	var here := to_local(jet.global_position)
	var gate := PLAN.holding(runways, 0)[-1]
	if Vector2(here.x - gate.x, here.z - gate.z).length() > ENTRY_RANGE or (-jet.global_basis.z).angle_to(-global_basis.z) > ENTRY_ANGLE:
		return false
	return _let_in(jet)


func _let_in(jet: CharacterBody3D) -> bool:
	var run := RUN.new(self, jet)
	run.phase = RUN.Phase.APPROACH
	run.runway = claim(run)
	if run.runway < 0:
		if is_instance_valid(jet.model):
			jet.model.lower_gear(jet.gear_down)
		return false
	run.hangar = _rooms.find(null)
	_rooms[run.hangar] = run
	_add(run)
	run.arrive()
	return true


func _add(run: RUN) -> void:
	movers.append(run)
	run.finished.connect(_on_finished)


func _on_finished(run: RUN) -> void:
	_forget(run)
	if run.jet.run: # It stands in its hangar.
		housed += 1
		world.dismiss(run.jet)


func _forget(run: RUN) -> void:
	release(run)
	leave_hangar(run)
	movers.erase(run)


func _physics_process(delta: float) -> void:
	for run in movers.duplicate():
		if not is_instance_valid(run.jet) or run.jet.dead or run.jet.is_queued_for_deletion():
			_forget(run)
	_welcome(delta)


func _welcome(delta: float) -> void:
	_guests = _guests.filter(func(jet): return is_instance_valid(jet) and not jet.dead)
	for jet in _guests:
		if jet.global_position.distance_to(world.jet.global_position) > GUEST_FAR:
			world.dismiss(jet)
	_guest_in -= delta
	if _guest_in > 0.0:
		return
	_guest_in = randf_range(GUEST_GAP.x, GUEST_GAP.y)
	var far: float = global_position.distance_to(world.jet.global_position)
	if not is_open() or far > GUEST_RANGE or movers.size() >= GUEST_MOVERS or not has_room() or world.battle.jets.size() + GUEST_SPARE >= world.battle.DETAILED:
		return
	var id: String = world.visitor(is_enemy)
	if randf() < 0.5:
		var guest := launch(GUEST_SKILL, id)
		if guest:
			movers[-1].finished.connect(func(_run): _send_off(guest))
		return
	var start := to_global(Vector3(PLAN.runway_x(runways, 0), PLAN.FIX_HEIGHT, PLAN.FIX + 1200.0))
	if start.distance_to(world.jet.global_position) < 3500.0:
		return
	var guest: CharacterBody3D = world._spawn_ai(GUEST_SKILL, id, Transform3D(global_basis, start), is_enemy)
	guest.speed = minf(200.0, guest._speed_max)
	if not _let_in(guest):
		world.dismiss(guest)


## It flies on to somewhere behind the lines.
func _send_off(jet: CharacterBody3D) -> void:
	_guests.append(jet)
	var home := Vector3(0.0, 0.0, -1.0 if is_enemy else 1.0)
	var goal: Vector2 = world.stage.within(Vector2(position.x, position.z) + Vector2(home.x, home.z) * 22000.0, 1500.0)
	jet.pilot.follow_route([Vector3(goal.x, position.y + 1800.0, goal.y)])


## Everybody who is still here leaves the world with it.
func close() -> void:
	for run in movers:
		if is_instance_valid(run.jet) and not run.jet.dead:
			run.jet.process_mode = PROCESS_MODE_DISABLED # It no longer has a way to follow.
			world.dismiss(run.jet)
	for jet in _guests:
		if is_instance_valid(jet) and not jet.dead:
			world.dismiss(jet)
	movers.clear()
	_guests.clear()
	_holders.fill(null)
	_rooms.fill(null)
	sector = null
	queue_free()


# --- Buildings ---

func _build() -> void:
	var first := PLAN.first_runway(runways)
	var builder := MODELS.Builder.new()
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	for i in PLAN.HANGARS:
		_build_hangar(builder, body, PLAN.hangar(runways, i))
	var tower := PLAN.TOWER + Vector3(first, 0.0, 0.0)
	builder.box(Vector3(22, 7, 34), tower + Vector3(-12, 3.5, 0), MODELS.WALL)
	builder.box(Vector3(23, 0.8, 35), tower + Vector3(-12, 7.3, 0), MODELS.ROOF)
	builder.box(Vector3(8, 24, 8), tower + Vector3(0, 12, 0), MODELS.CONCRETE)
	builder.tube(5.4, 4.4, tower + Vector3(0, 26.2, 0), Color(0.10, 0.16, 0.19), Vector3.ZERO, 7.2, 8)
	builder.tube(7.6, 0.9, tower + Vector3(0, 28.8, 0), MODELS.ROOF, Vector3.ZERO, 7.0, 8)
	builder.tube(0.14, 9.0, tower + Vector3(0, 33.5, 0), MODELS.STEEL)
	_wall(body, Vector3(22, 30, 34), tower + Vector3(-5, 15, 0))
	# Fuel tanks and some trucks beside the apron.
	for i in 3:
		builder.tube(7.5, 8.0, Vector3(first - 372.0, 4.0, 262.0 + i * 20.0), MODELS.STEEL, Vector3.ZERO, -1.0, 18)
	_wall(body, Vector3(16, 8, 56), Vector3(first - 372.0, 4.0, 282.0))
	var truck: Array = MODELS.mesh_of("truck").surface_get_arrays(0)
	for i in 5:
		builder.add(truck, Transform3D(Basis(Vector3.UP, PI * 0.5 + i * 0.03), Vector3(first - 330.0, 0.0, 250.0 + i * 9.0)), Color.WHITE)
	builder.add(truck, Transform3D(Basis(Vector3.UP, 0.7), Vector3(first - 286.0, 0.0, 352.0)), Color.WHITE)
	# The windsock.
	builder.tube(0.15, 9.0, Vector3(first - 90.0, 4.5, 560.0), MODELS.STEEL)
	builder.tube(0.9, 5.5, Vector3(first - 92.9, 8.6, 560.0), Color(0.85, 0.32, 0.08), Vector3(0.0, 0.0, PI * 0.5), 0.45)
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.roughness = 0.85
	var part := MeshInstance3D.new()
	part.mesh = builder.commit(paint)
	part.visibility_range_end = 14000.0
	add_child(part)
	_build_lamps()
	if naval:
		_build_deck(body)


func _wall(body: StaticBody3D, size: Vector3, at: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var wall := CollisionShape3D.new()
	wall.shape = shape
	wall.position = at
	body.add_child(wall)


## Open toward the apron.
func _build_hangar(builder: RefCounted, body: StaticBody3D, at: Vector3) -> void:
	var size := PLAN.HANGAR_SIZE
	var half := size * 0.5
	var side := MODELS.STEEL.lerp(MODELS.PAINT, 0.35)
	for z: float in [-half.z + 0.6, half.z - 0.6]:
		builder.box(Vector3(size.x, 11.0, 1.2), at + Vector3(0.0, 5.5, z), side)
		_wall(body, Vector3(size.x, 11.0, 1.2), at + Vector3(0.0, 5.5, z))
	builder.box(Vector3(1.2, 11.0, size.z), at + Vector3(-half.x + 0.6, 5.5, 0.0), side)
	builder.box(Vector3(size.x - 1.0, 0.1, size.z - 1.0), at + Vector3(0.0, 0.12, 0.0), MODELS.CONCRETE.darkened(0.35))
	# An arched roof of flat strips, closed at the back.
	var strips := 8
	for i in strips:
		var a := PI * i / strips
		var b := PI * (i + 1) / strips
		var from := Vector2(-cos(a) * half.z, 11.0 + sin(a) * (size.y - 11.0))
		var to := Vector2(-cos(b) * half.z, 11.0 + sin(b) * (size.y - 11.0))
		var middle := (from + to) * 0.5
		builder.box(Vector3(size.x + 1.5, 0.6, from.distance_to(to) + 0.4), at + Vector3(0.0, middle.y, middle.x), MODELS.ROOF.lightened(0.12), Vector3(-(to - from).angle(), 0.0, 0.0))
		for part in 4: # Close enough to the slope of the strip to leave no gaps.
			var spot := from.lerp(to, (part + 0.5) / 4.0) + Vector2(0.0, 0.25)
			builder.box(Vector3(1.0, spot.y - 10.8, absf(to.x - from.x) * 0.25), at + Vector3(-half.x + 0.6, (spot.y + 10.8) * 0.5, spot.x), side)
	_wall(body, Vector3(size.x, 5.0, size.z), at + Vector3(0.0, 14.0, 0.0))
	_wall(body, Vector3(1.2, 11.0, size.z), at + Vector3(-half.x + 0.6, 5.5, 0.0))


## Along the runways, green at the near end and red at the far one, and blue beside the taxiway.
func _build_lamps() -> void:
	var lamps: Array[Array] = []
	for i in runways:
		var x := PLAN.runway_x(runways, i)
		for side: float in [-1.0, 1.0]:
			for z in range(-950, 1000, 50):
				lamps.append([Vector3(x + side * (PLAN.RUNWAY_HALF + 1.5), 0.0, z), Color(1.0, 0.86, 0.6)])
			for step in 6:
				var across := x + side * (3.0 + step * 5.2)
				lamps.append([Vector3(across, 0.0, PLAN.RUNWAY_END + 1.0), Color(0.15, 1.0, 0.35)])
				lamps.append([Vector3(across, 0.0, -PLAN.RUNWAY_END - 1.0), Color(1.0, 0.12, 0.08)])
		for step in range(1, 7): # Leading in from before the runway.
			if not naval:
				for across: float in [-4.0, 0.0, 4.0]:
					lamps.append([Vector3(x + across, 0.0, PLAN.TAXIWAY_END + step * 9.0), Color(1.0, 0.95, 0.85)])
	var taxiway := PLAN.first_runway(runways) - PLAN.TAXIWAY_BESIDE
	for z in range(-1000, 1040, 80):
		lamps.append([Vector3(taxiway + 15.5, 0.0, z), Color(0.15, 0.35, 1.0)])
	var bulb := BoxMesh.new()
	bulb.size = Vector3(0.5, 0.5, 0.5)
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.vertex_color_use_as_albedo = true
	glow.albedo_color = Color(2.2, 2.2, 2.2)
	bulb.material = glow
	var copies := MultiMesh.new()
	copies.transform_format = MultiMesh.TRANSFORM_3D
	copies.use_colors = true
	copies.mesh = bulb
	copies.instance_count = lamps.size()
	for i in lamps.size():
		copies.set_instance_transform(i, Transform3D(Basis.IDENTITY, lamps[i][0] + Vector3.UP * 0.3))
		copies.set_instance_color(i, lamps[i][1])
	var node := MultiMeshInstance3D.new()
	node.multimesh = copies
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visibility_range_end = LAMP_RANGE
	add_child(node)


func _build_deck(body: StaticBody3D) -> void:
	var half := PLAN.half_size(runways)
	var size := Vector3(half.x * 2.0, DECK_DEPTH, half.y * 2.0)
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/airfield_deck.gdshader")
	var shapes: Array[Vector4] = [Vector4(half.x, half.y, runways, PLAN.first_runway(runways))]
	shapes.resize(8)
	material.set_shader_parameter("airfield_shape", shapes)
	mesh.material = material
	var deck := MeshInstance3D.new()
	deck.mesh = mesh
	# The shader works from the vertices, so the box stays in the middle and only its top counts.
	deck.position.y = -DECK_DEPTH * 0.5
	add_child(deck)
	_wall(body, size, Vector3.DOWN * DECK_DEPTH * 0.5)
