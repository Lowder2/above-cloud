extends Node
## Run with --headless --fixed-fps 60 res://tests/stages.tscn.
## Add -- --part=archipelago, strait or tower to run one part.
## Covers stage definitions, both height sources, solid objects and the edge of the map.
## tests/stages/strait.tscn is the second stage used here. Open it and press F6 to fly there.

const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const FLIGHT := preload("res://scenes/flight/free_flight.tscn")
const STRAIT := preload("res://tests/stages/strait.tscn")
const TOWER_TOP := 310.0

## X, Z and height in the archipelago before stages existed.
const HEIGHTS := [
	[0, 1500, 224.5837], [0, 0, 101.3942], [-4300, -2350, 152.7791], [3950, -3550, 192.5195],
	[1550, -6100, 34.6023], [-1200, 5300, 90.6388], [700, 2300, 164.9602], [-1800, 1100, 49.7255],
	[-5200, -1500, 48.3280], [4800, -2600, 90.5042], [3000, -4400, 106.5682], [6500, 6500, -47.2476],
	[-900, 2700, 76.6951], [1200, 800, 160.0235], [-3600, -3300, 50.6606], [-7200, 0, -51.0760],
]

var world: Node3D
var player: CharacterBody3D
var failures := 0


func _ready() -> void:
	_run.call_deferred()


func _check(label: String, success: bool) -> void:
	if not success:
		failures += 1
	print("PASS " if success else "FAIL ", label)


func _wants(part: String) -> bool:
	var args := OS.get_cmdline_user_args()
	return args.is_empty() or args.has("--part=" + part)


func _step(frames: int) -> void:
	for frame in frames:
		await get_tree().physics_frame


func _run() -> void:
	seed(2424)
	Settings.selected_aircraft = "f35a" # The saved choice would change the fights.
	Settings.battlegrounds.free_flight = {} # The island stage of the campaign.
	if _wants("archipelago"):
		await _load_stage(FLIGHT)
		_archipelago()
		_fog()
		await _map_edge()
		await _ceiling()
		_scenery()
	if _wants("strait"):
		await _load_stage(STRAIT)
		_strait()
		_fog()
		_obstacles()
		await _flight()
		await _distant_impacts()
	if _wants("tower"):
		await _load_stage(STRAIT)
		player.set_physics_process(false)
		# With nothing to fight, allies head for the return point. Put it low behind the tower.
		world.stage = world.stage.duplicate()
		world.stage.return_point = Vector3(0, 230, -2500)
		for distant in [false, true]:
			_check("A late Novice hits the tower on this course", not await _tower_run(PILOT.Difficulty.NOVICE, PILOT.Act.NONE, distant, true))
			_check("%s Novice with nobody to fight clears the tower" % ("Distant" if distant else "Complete"), await _tower_run(PILOT.Difficulty.NOVICE, PILOT.Act.NONE, distant))
		for level in [PILOT.Difficulty.PILOT, PILOT.Difficulty.ACE]:
			for act in [PILOT.Act.NONE, PILOT.Act.LOW]:
				for distant in [false, true]:
					var passed := await _tower_run(level, act, distant)
					_check("%s %s clears the tower %s" % ["Distant" if distant else "Complete", PILOT.Difficulty.keys()[level],
						"during a low pass" if act == PILOT.Act.LOW else "in level flight"], passed)
	print("STAGES RESULT fail=", failures)
	get_tree().quit(1 if failures else 0)


func _load_stage(scene: PackedScene) -> void:
	if world:
		world.queue_free()
		await _step(2)
	world = scene.instantiate()
	var start := Time.get_ticks_usec()
	add_child(world)
	print("INFO %s loads in %d ms" % [world.stage.title, (Time.get_ticks_usec() - start) / 1000.0])
	player = world.jet
	await _step(2)


## The largest difference on land between sample_height() and the collision mesh, which
## has the same triangles as the visible one. Rays start above every solid object.
func _worst_gap() -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var space := world.get_world_3d().direct_space_state
	var half: float = world.stage.terrain_size * 0.5
	var worst := 0.0
	var tested := 0
	for i in 6000:
		var x := rng.randf_range(-half, half)
		var z := rng.randf_range(-half, half)
		var height: float = world.terrain.sample_height(x, z)
		if height < 0.0 or world.terrain.clearance_height(x, z) > height:
			continue
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, 2000, z), Vector3(x, -200, z), 1))
		worst = maxf(worst, absf(hit.position.y - height) if hit else INF)
		tested += 1
	return worst if tested > 300 else INF


func _archipelago() -> void:
	var same := HEIGHTS.all(func(point): return absf(world.terrain.sample_height(point[0], point[1]) - point[2]) < 0.001)
	_check("The archipelago keeps its heights", same)
	_check("The archipelago keeps its bounds and spawn", world.stage.half_width == 6800.0 and world.stage.ceiling == 12000.0
		and world.stage.return_point == Vector3(0, 950, 0) and player.spawn_transform == Transform3D(Basis.IDENTITY, Vector3(0, 640, 5820)))
	_check("Without solid objects, clearance is the ground", HEIGHTS.all(func(point):
		var ground: float = world.terrain.sample_height(point[0], point[1])
		return world.terrain.clearance_height(point[0], point[1]) == ground and world.terrain.safe_height(point[0], point[1]) == ground))
	# Islands are a smooth function and the mesh cuts its corners.
	var gap := _worst_gap()
	_check("Island heights follow the mesh: %.2f m apart at most" % gap, gap < 3.0)


func _strait() -> void:
	var gap := _worst_gap()
	_check("Heightmap heights match the mesh: %.3f m apart at most" % gap, gap < 0.05)
	var terrain: Node3D = world.terrain
	_check("The strait has land on both sides and open water between and beyond", terrain.sample_height(-1700, 0) > 100.0
		and terrain.sample_height(1700, 0) > 100.0 and terrain.sample_height(0, 0) < 0.0 and terrain.sample_height(9000, 0) < 0.0)
	_check("The summit covers land and objects", terrain.summit >= TOWER_TOP and terrain.summit == world.battle.summit)
	_check("The player starts where the stage says", player.spawn_transform.origin == world.stage.spawn)


func _fog() -> void:
	var usual := Settings.graphics
	var densities: Array[float] = []
	for level in 4:
		Settings.graphics = Settings.GRAPHICS.preset(level)
		world.on_graphics_changed()
		densities.append(world.environment.fog_density)
	Settings.graphics = usual
	world.on_graphics_changed()
	_check("%s keeps its own fog at every view distance" % world.stage.title, is_equal_approx(densities[2], world.stage.fog_density)
		and densities[0] > densities[1] and densities[1] > densities[2] and densities[2] > densities[3])


## Degrees between the player's course and the way home.
func _off_course() -> float:
	var home := -Vector2(player.position.x, player.position.z)
	return absf(rad_to_deg(Vector2(-player.basis.z.x, -player.basis.z.z).angle_to(home)))


func _map_edge() -> void:
	var half: float = world.stage.half_width
	_check("The flight area is a square that can be flown to its corners", world.stage.edge_distance(Vector2(half - 100.0, 100.0 - half)) > 99.0
		and world.stage.edge_distance(Vector2(half + 100.0, 0.0)) < -99.0 and world.stage.edge_distance(Vector2(0.0, -half - 100.0)) < -99.0)
	# Straight out in four directions and over two corners, at an angle on either side, and already inbound.
	for bearing in [0.0, 90.0, 180.0, 270.0, 45.0, 225.0]:
		await _leave_map(bearing, 0.0)
	for angle in [-1.0, 1.0, -60.0, 60.0, -120.0, 120.0, 180.0]:
		await _leave_map(0.0, angle)
	player.respawn()


func _ceiling() -> void:
	for roll in [0.0, 90.0, 180.0]:
		player.respawn()
		player.invulnerable = INF
		var start: float = world.stage.ceiling + 200.0
		player.global_transform = Transform3D(Basis(Vector3.BACK, deg_to_rad(roll)), Vector3.UP * start)
		await _step(300)
		_check("Above the ceiling at %d deg of bank the nose drops: %.0f m" % [roll, player.position.y - start], player.position.y < start - 20.0)
	# Straight up with the afterburner lit, and the stick anywhere.
	var highest := 0.0
	Input.action_press("throttle_up")
	for stick in [0.0, 0.25, 0.5, 0.75, 1.0]:
		player.respawn()
		player.invulnerable = INF
		player.global_transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.UP * (world.stage.ceiling - 1500.0))
		player.speed = 500.0
		Input.action_press("pitch_up", stick)
		for i in 1200:
			await _step(1)
			highest = maxf(highest, player.position.y - world.stage.ceiling)
	Input.action_release("pitch_up")
	Input.action_release("throttle_up")
	_check("Nobody gets far above the ceiling: %d m" % highest, highest > 50.0 and highest < 1100.0)
	player.respawn()


## What is drawn has to agree with what is solid.
func _scenery() -> void:
	var terrain: Node3D = world.terrain
	var side: int = world.stage.resolution + 1
	var heights: Image = terrain._heights.get_image()
	var step: float = world.stage.terrain_size / world.stage.resolution
	var half: float = world.stage.terrain_size * 0.5
	var worst := 0.0
	for z in range(0, side, 7):
		for x in range(0, side, 7):
			worst = maxf(worst, absf(heights.get_pixel(x, z).r - terrain.surface_height(x * step - half, z * step - half)))
	_check("The ground is drawn from the heights it is solid at", heights.get_width() == side and worst < 0.001)
	var ground: Node3D = terrain.ground
	ground.follow(Vector3.ZERO)
	var missing := 0
	for z in range(0, side, 3):
		for x in range(0, side, 3):
			if heights.get_pixel(x, z).r > -5.0 and not range(ground._levels.size()).any(func(level):
				var size: int = ground.CELLS << level
				return ground._drawn.has(Vector3i(level, mini(x, side - 2) / size, mini(z, side - 2) / size))):
				missing += 1
	var area := 0.0
	for key: Vector3i in ground._drawn:
		area += pow(ground._size * (1 << key.x), 2.0)
	_check("All land and shallows are drawn, but not the deep seabed: %d%% of it" % (area / pow(half * 2.0, 2.0) * 100.0), missing == 0 and area < pow(half * 2.0, 2.0) * 0.8)
	_check("Trees stand around the view", terrain.scenery._layers.all(func(layer): return not layer.drawn.is_empty()))


func _leave_map(bearing: float, angle: float) -> void:
	player.respawn()
	var out := Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(bearing))
	player.global_transform = Transform3D(Basis.looking_at(out.rotated(Vector3.UP, deg_to_rad(angle))), out * (world.stage.half_width + 50.0) / maxf(absf(out.x), absf(out.z)) + Vector3.UP * 900.0)
	var start := _off_course()
	var reversals := 0
	var last := 0.0
	var yaw := player.rotation.y
	var seconds := 0.0
	while seconds < 40.0:
		await _step(1)
		seconds += 1.0 / 60.0
		var turn := wrapf(player.rotation.y - yaw, -PI, PI)
		yaw = player.rotation.y
		if absf(turn) > 0.0001:
			if turn * last < 0.0:
				reversals += 1
			last = turn
		if seconds > 1.0 and not player.out_of_bounds:
			break
	_check("Leaving at %d deg, %d off course, turns home in %.1f s without wavering" % [bearing, start, seconds],
		not player.out_of_bounds and _off_course() < 90.0 and reversals == 0 and not player.dead)


func _obstacles() -> void:
	var terrain: Node3D = world.terrain
	_check("Clearance includes the tower but the ground does not", is_equal_approx(terrain.clearance_height(0, 0), TOWER_TOP)
		and terrain.sample_height(0, 0) < 0.0)
	_check("Footprints end at the walls", terrain.clearance_height(19, 19) > 300.0 and terrain.clearance_height(21, 0) < 0.0)
	_check("Pilots keep some distance from the sides", terrain.safe_height(60, 0) > 300.0 and terrain.safe_height(80, 0) < 0.0)
	# The wall runs diagonally. Its bounding box would also cover the last two points.
	_check("Turned objects keep their real footprint", is_equal_approx(terrain.clearance_height(120, 1380), 80.0)
		and is_equal_approx(terrain.clearance_height(-120, 1620), 80.0)
		and terrain.clearance_height(120, 1620) < 0.0 and terrain.clearance_height(-120, 1380) < 0.0)
	_check("Thin objects ahead are never missed", range(0, 100).all(func(i): return is_equal_approx(terrain.obstacle_ahead(Vector3(0, 100, 900.0 + i), Vector3(0, 0, -1200)), TOWER_TOP))
		and terrain.obstacle_ahead(Vector3(200, 100, 900), Vector3(0, 0, -1200)) == -INF)


func _flight() -> void:
	player.respawn()
	await _step(60 * 8)
	_check("The heightmap stage can be flown", not player.dead and player.position.distance_to(world.stage.spawn) > 1000.0)
	player.global_transform = Transform3D(Basis(Vector3.RIGHT, -0.9), Vector3(1700, 520, 0))
	player.invulnerable = 0.0
	var ground: float = world.terrain.sample_height(1700, -200)
	await _step(60 * 3)
	_check("Its ground is solid", player.dead and player.position.y > ground * 0.5)
	player.respawn()
	player.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 200, 300))
	player.invulnerable = 0.0
	await _step(60 * 2)
	_check("Its tower is solid", player.dead and absf(player.position.z) < 60.0)
	player.respawn()


func _spawn_far(pose: Transform3D, level := PILOT.Difficulty.PILOT) -> CharacterBody3D:
	var jet: CharacterBody3D = world._spawn_ally(level, "f35a", pose)
	jet.pilot._act_in = INF
	# Step it by hand, or the battle would bring this close jet back to full detail.
	world.battle.set_physics_process(false)
	world.battle._swap(jet)
	return jet


func _step_far(jet: CharacterBody3D) -> void:
	world.battle.now += 0.05
	jet.far_time = world.battle.now
	jet.far_step(0.05)


func _distant_impacts() -> void:
	var jet := _spawn_far(Transform3D(Basis.IDENTITY, Vector3(0, 200, 20)))
	_step_far(jet)
	_check("Distant jets hit solid objects", jet.dead)
	await _step(2)
	jet = _spawn_far(Transform3D(Basis.IDENTITY, Vector3(60, 200, 20)))
	_step_far(jet)
	_check("Distant jets can pass beside them", not jet.dead)
	jet.queue_free()
	await _step(2)
	var shooter := _spawn_far(Transform3D(Basis.IDENTITY, Vector3(0, 900, 2000)))
	world.battle.launch(Transform3D(Basis.IDENTITY, Vector3(0, 200, 40)), 800.0, null)
	var missile: RefCounted = world.battle._missiles.back()
	_check("Distant missiles hit solid objects", not world.battle._step_missile(missile, 0.05))
	world.battle._missiles.erase(missile)
	world.battle._missile_batch.release(missile.slot)
	shooter.queue_free()
	await _step(2)
	world.battle.set_physics_process(true)


## Send a pilot straight at the tower, well below its top. Returns whether they got past.
func _tower_run(level: int, act: int, distant: bool, chasing := false) -> bool:
	var pose := Transform3D(Basis.IDENTITY, Vector3(0, 230, 2000))
	var jet: CharacterBody3D
	if distant:
		jet = _spawn_far(pose, level)
	else:
		jet = world._spawn_ally(level, "f35a", pose)
	jet.speed = 300.0
	jet._update_velocity()
	jet.pilot._act_in = INF
	if act != PILOT.Act.NONE:
		jet.pilot._begin_act(jet, act)
		jet.pilot._act_left = 60.0
	var bait: CharacterBody3D
	if chasing:
		# Someone to follow, held right in front of the tower.
		bait = world._spawn_enemy(PILOT.Difficulty.PILOT, "f35a", Transform3D(Basis.IDENTITY, Vector3(0, 230, 80)))
		bait.set_physics_process(false)
		bait.velocity = Vector3.FORWARD * 250.0
		jet.targeting.track(bait)
		jet.pilot.hold_fire = true
		jet.pilot._commit_left = 60.0 # No breaking off.
	var over := INF # Height above the tower while passing it.
	var seconds := 0.0
	while is_instance_valid(jet) and not jet.dead and jet.position.z > -300.0 and seconds < 30.0:
		if distant:
			_step_far(jet)
			seconds += 0.05
		else:
			await _step(1)
			seconds += 1.0 / 60.0
		if is_instance_valid(jet) and Vector2(jet.position.x, jet.position.z).length() < 60.0:
			over = minf(over, jet.position.y - TOWER_TOP)
	var passed: bool = is_instance_valid(jet) and not jet.dead and jet.position.z <= -300.0
	print("INFO tower run: %.1f s, %s" % [seconds, "%d m above the top" % over if over < INF else "never overhead"])
	if is_instance_valid(jet):
		jet.queue_free()
	if bait:
		bait.queue_free()
	await _step(2)
	world.battle.set_physics_process(true)
	return passed
