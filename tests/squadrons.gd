extends Node
## Run with --headless --fixed-fps 60 res://tests/squadrons.tscn.
## Add -- --part=spread, approach, hunt, throttle or map to run one part.
## Covers how both sides spread over a wide map, fly in formation, break it and form up again.

const SETUP := preload("res://scripts/world/endless_setup.gd")
const GROUND := preload("res://scripts/world/battleground.gd")
const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const ENDLESS := "res://scenes/flight/endless_dogfight.tscn"
const SECOND := 60

var world: Node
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
	# Scenes change below, and this node has to outlive them.
	var tree := get_tree()
	tree.current_scene = null
	get_parent().remove_child(self)
	tree.root.add_child(self)
	Settings.config_path = "user://squadrons_test_%d.cfg" % OS.get_process_id()
	seed(1909)
	Settings.selected_aircraft = "f35a" # The saved choice would change the fights.
	for part: Array in [["spread", _spread], ["approach", _approach], ["hunt", _hunt], ["throttle", _throttle], ["map", _map]]:
		if _wants(part[0]):
			await part[1].call()
	if FileAccess.file_exists(Settings.config_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.config_path))
	print("SQUADRONS RESULT fail=", failures)
	get_tree().quit(1 if failures else 0)


## Each flight is [count, aircraft, skill]. The player hangs in the air and cannot be hurt.
func _deploy(allies: Array, enemies: Array, map := "ocean") -> void:
	var flights := func(rows: Array) -> Array: return rows.map(func(row): return {"count": row[0], "aircraft": row[1], "skill": row[2]})
	Settings.battlegrounds.endless = GROUND.normalize({"map": map, "clouds": "clear"})
	Settings.endless_setup = SETUP.normalize({"grow": false, "allies": flights.call(allies), "enemies": flights.call(enemies)})
	get_tree().change_scene_to_file(ENDLESS)
	await get_tree().scene_changed
	world = get_tree().current_scene
	player = world.jet
	player.set_physics_process(false)
	player.invulnerable = INF


func _flat(at: Vector3) -> Vector2:
	return Vector2(at.x, at.z)


# --- Where squadrons start ---

func _spread() -> void:
	for count: int in [1, 4, 12, 24, 60]:
		await _deploy([[count, "f35a", "PILOT"]], [[maxi(count, 8), "mig21bis", "PILOT"]])
		while not world._arrivals.is_empty():
			await _step(1)
		var here := _flat(player.global_position)
		var guards: Array = world._allied_squads.filter(func(squad): return squad.guards)
		var others: Array = world._allied_squads.filter(func(squad): return not squad.guards)
		_check("Of %d allies %d squadrons start beside the player" % [count, guards.size()], guards.size() == (2 if count >= 16 else 1)
			and guards.all(func(squad): return squad.members.all(func(jet): return _flat(jet.global_position).distance_to(here) < 2200.0)))
		_check("Every ally belongs to one, and all seats are filled", world._allied_squads.reduce(func(sum, squad): return sum + squad.members.size(), 0) == count
			and world.allies.all(func(jet): return is_instance_valid(jet)))
		if others.is_empty():
			_check("With no others to fight, all enemies come for the player", world._hostile_squads.all(func(squad): return squad.quarry == null))
			continue
		var distances: Array = others.map(func(squad): return _flat(squad.members[0].global_position).distance_to(here) * 0.001)
		_check("The other %d start %.1f to %.1f km away" % [others.size(), distances.min(), distances.max()], distances.min() > 9.9 and distances.max() < 50.1)
		_check("All on the map", others.all(func(squad): return squad.members.all(func(jet): return world.stage.edge_distance(_flat(jet.global_position)) > 450.0)))
		var hunting: int = world._hostile_squads.filter(func(squad): return squad.quarry != null).size()
		_check("%d of %d enemy squadrons go after them, the first after the player" % [hunting, world._hostile_squads.size()],
			hunting == world._hostile_squads.size() / 2 and world._hostile_squads[0].quarry == null)
		var nearest := INF
		for squad in others:
			for rival in world._hostile_squads:
				nearest = minf(nearest, squad.center.distance_to(rival.center))
		_check("No two sides start on top of each other: %.1f km" % (nearest * 0.001), nearest > world.SQUADRON.BREAK_RANGE)


# --- The way in ---

func _approach() -> void:
	# Mixed aircraft, so the fastest has to wait for the slowest.
	await _deploy([], [[2, "f15c", "PILOT"], [2, "mig21bis", "NOVICE"]])
	var squad = world._hostile_squads[0]
	var start: float = squad.center.distance_to(player.global_position)
	var time := 0.0
	var samples := 0
	var tidy := 0
	var worst := 0.0
	var fastest := 0.0
	var fought := false
	while squad.formed and time < 60.0:
		await _step(6)
		time += 0.1
		if squad.formed:
			fought = fought or squad.members.any(func(jet): return jet.targeting.tracked != null or jet.pilot.act != PILOT.Act.NONE)
		if time < 12.0 or not squad.formed:
			continue # The engines spool up at first.
		var leader: CharacterBody3D = squad.members[0]
		fastest = maxf(fastest, leader.speed)
		for i in range(1, squad.members.size()):
			var slot: Vector2 = world.WING_FORMATION[i]
			var error: float = squad.members[i].global_position.distance_to(leader.global_position + Basis.looking_at(leader.velocity * Vector3(1, 0, 1)) * Vector3(slot.x, 0, slot.y))
			worst = maxf(worst, error)
			samples += 1
			tidy += int(error < 50.0)
	var gap := INF
	for jet in squad.members:
		gap = minf(gap, jet.global_position.distance_to(player.global_position))
	_check("They came in formation from %.1f km in %.0f s: %d%% in place, %.0f m off at most" % [start * 0.001, time, 100 * tidy / maxi(samples, 1), worst], samples > 100 and tidy > samples * 0.95 and worst < 100.0)
	_check("On the way they neither look for targets nor show off", not fought)
	_check("With the afterburner, as fast as the MiG-21 can follow: %d m/s" % fastest, fastest > 440.0 and fastest < 475.0)
	_check("They broke formation %.1f km from the player" % (gap * 0.001), not squad.formed and gap > 1600.0 and gap < 2300.0)
	_check("All of them fight on their own then", squad.members.all(func(jet): return jet.pilot.order == PILOT.Order.FREE))
	await _step(SECOND * 2)
	player.invulnerable = 0.0
	player.max_health = 1000000
	await _step(SECOND)
	_check("Somebody is after the player", not world.battle.hunters.is_empty())
	# Take the player out of reach.
	player.global_position += Vector3(0, 0, -25000.0)
	var wait := 0.0
	while not squad.formed and wait < 20.0:
		await _step(6)
		wait += 0.1
	_check("Alone again, they form up after %.1f s" % wait, squad.formed and wait >= 2.9)
	var joined := 0.0
	while joined < 60.0 and squad.formed and squad.reach > 250.0:
		await _step(6)
		joined += 0.1
	_check("Everyone is back in place after %.0f s, still on the way" % joined, squad.formed and squad.reach < 250.0)
	var leader: CharacterBody3D = squad.members[0]
	leader.take_damage(99)
	await _step(LOOK * 2)
	_check("Another one leads when the leader is lost", squad.members.size() == 3 and squad.members[0].pilot.order == PILOT.Order.PATROL
		and squad.members.slice(1).all(func(jet): return jet.pilot.order == PILOT.Order.FORMATION and jet.pilot.subject == squad.members[0]))
	world.battle.launch(Transform3D(Basis.IDENTITY, squad.members[1].global_position + Vector3(0, 2000, 2000)), 500.0, squad.members[1])
	await _step(LOOK * 2)
	_check("A missile breaks the formation too", not squad.formed)
	world.battle.clear_missiles()


const LOOK := 15


# --- Battles elsewhere ---

func _hunt() -> void:
	await _deploy([[12, "f35a", "ACE"]], [[16, "mig21bis", "PILOT"]])
	var lost := {"far": 0, "near": 0}
	world.aircraft_lost.connect(func(jet: CharacterBody3D, _shot: bool) -> void:
		lost["far" if jet.global_position.distance_to(player.global_position) > 10000.0 else "near"] += 1)
	var broke := 0.0
	var apart := {}
	for second in 120:
		await _step(SECOND)
		for squad in world._hostile_squads + world._allied_squads:
			if squad.is_lost():
				continue
			if not squad.formed and squad.center.distance_to(player.global_position) > 10000.0:
				apart[squad] = true
				broke = maxf(broke, squad.center.distance_to(player.global_position))
		if world.enemies_remaining == 0:
			break
	_check("%d squadrons fought each other far from the player, up to %.0f km" % [apart.size(), broke * 0.001], apart.size() >= 2)
	_check("%d jets were lost out there and %d near the player" % [lost.far, lost.near], lost.far > 0)
	var guards: Array = world._allied_squads.filter(func(squad): return squad.guards and not squad.is_lost())
	_check("The guards stayed with the player", guards.all(func(squad): return squad.center.distance_to(player.global_position) < 15000.0))


# --- Throttle ---

## A lone jet has to burn all the way to its target, whoever that is.
func _throttle() -> void:
	for hostile: bool in [true, false]:
		await _deploy([[1, "f35a", "PILOT"]], [[1, "f35a", "PILOT"]])
		var chaser: CharacterBody3D = world._hostile_squads[0].members[0] if hostile else world.allies[0]
		var target: CharacterBody3D = world.allies[0] if hostile else world._hostile_squads[0].members[0]
		var side := "An enemy" if hostile else "An ally"
		world.set_physics_process(false) # No squadrons, just the two.
		target.set_physics_process(false)
		target.invulnerable = 0.0
		target.max_health = 100000
		target.velocity = Vector3.ZERO
		target.global_position = Vector3(20000, 3000, 20000)
		for level: int in [PILOT.Difficulty.NOVICE, PILOT.Difficulty.PILOT, PILOT.Difficulty.ACE]:
			chaser.pilot = PILOT.new(level, "f35a", world.terrain)
			chaser.targeting.target_changed.connect(chaser.pilot.on_target_changed)
			chaser.pilot._act_in = INF
			chaser.global_transform = Transform3D(Basis.IDENTITY, target.global_position + Vector3(0, 0, 9000))
			chaser.speed = 260.0
			chaser.targeting.track(target)
			await _step(SECOND * 3)
			var burning := true
			var steps := 0
			while chaser.global_position.distance_to(target.global_position) > PILOT.CHASE_RANGE and steps < 2000:
				burning = burning and chaser.throttle > 0.98 and chaser.afterburner_level > 0.95
				steps += 1
				await _step(1)
			_check("%s %s is flat out from 9 to 2.5 km, at %d of 505 m/s" % [side, PILOT.Difficulty.find_key(level), chaser.speed], burning and steps > 60 and chaser.speed > 480.0 and chaser.targeting.tracked == target)


# --- Map ---

func _press(button: JoyButton) -> void:
	for down in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await _step(2)


func _map() -> void:
	await _deploy([[8, "f35a", "PILOT"]], [[16, "mig21bis", "PILOT"]], "archipelago")
	await _step(2)
	var map: Control = world.hud.area_map
	_check("The map starts closed", not map.visible)
	await _press(JOY_BUTTON_RIGHT_STICK)
	await get_tree().process_frame
	_check("A click of the right stick opens it in the middle and drops no flares", map.visible and player.flare_cooldown == 0.0
		and (map.get_rect().get_center() - world.hud.canvas.size * 0.5).length() < 1.0)
	var shown: Array = map.contacts()
	var inside := Rect2(Vector2.ZERO, Vector2.ONE * map.SIDE)
	_check("All %d jets are on it, however far" % shown.size(), shown.size() == 24 and shown.all(func(contact): return inside.has_point(contact[0])))
	var flights: Array = map.groups(shown).filter(func(group): return group[2] == world.hud.RED)
	_check("Each enemy squadron shows how many it has", flights.size() == 4 and flights.all(func(group): return group[1] == 4))
	var place: Transform2D = map.to_map()
	var limit: float = world.stage.half_width
	_check("North is up and the whole flight area fits", (place * Vector2(0, -limit)).y > 0.0 and (place * Vector2(0, -limit)).y < 40.0 and (place * Vector2(limit, 0)).x < map.SIDE)
	var stage: Resource = world.stage
	_check("Squares run from A1 in the northwest to I9 in the southeast", stage.sector(Vector3(-44000, 0, -44000)) == "A1" and stage.sector(Vector3(-30000, 0, -44000)) == "A2"
		and stage.sector(Vector3(-44000, 0, -30000)) == "B1" and stage.sector(Vector3.ZERO) == "E5" and stage.sector(Vector3(44000, 0, 44000)) == "I9" and stage.sector(Vector3(0, 0, 46000)) == "")
	_check("The map draws a jet inside the square it is in", shown.all(func(contact):
		var spot: Vector3 = contact[3].current_position()
		return stage.sector(spot) != "" and map.sector_rect(stage.sector_cell(spot)).has_point(place * Vector2(spot.x, spot.z))))
	_check("The ground shows once the map has been opened", map._land.material is ShaderMaterial)
	await _press(JOY_BUTTON_RIGHT_STICK)
	_check("Another click closes it", not map.visible)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_N
	key.pressed = true
	Input.parse_input_event(key)
	Input.flush_buffered_events()
	await _step(2)
	_check("So does N on the keyboard", map.visible)
	player.set_physics_process(true)
	await _press(JOY_BUTTON_LEFT_STICK)
	_check("A click of the left stick drops flares and leaves the map alone", player.flare_cooldown > 3.5 and map.visible)
	player.invulnerable = 0.0
	player.take_damage(999)
	await get_tree().process_frame
	await get_tree().process_frame
	_check("The map closes when the player is shot down", not map.visible)
