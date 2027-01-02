extends Node
## Run with --headless --fixed-fps 60 res://tests/battlegrounds.tscn.
## Add -- --part=choices, menu, archipelago, ocean, farmland or highlands to run one part.
## Covers the maps, presets and clouds a player can choose, and a dogfight over each map.

const GROUND := preload("res://scripts/world/battleground.gd")
const EPHEMERIS := preload("res://scripts/world/ephemeris.gd")
const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const ENDLESS := "res://scenes/flight/endless_dogfight.tscn"
const FREE_FLIGHT := "res://scenes/flight/free_flight.tscn"
const MENU := "res://scenes/ui/main_menu.tscn"
const BATTLE_SECONDS := 90

var world: Node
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
	Settings.config_path = "user://battlegrounds_test_%d.cfg" % OS.get_process_id()
	seed(77)
	Settings.selected_aircraft = "f35a" # The saved choice would change the fights.
	if _wants("choices"):
		_choices()
		_presets()
	if _wants("menu"):
		await _menu()
	for map: String in GROUND.MAPS:
		if _wants(map):
			await _map(map)
			await _battle(map)
	if FileAccess.file_exists(Settings.config_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.config_path))
	print("BATTLEGROUNDS RESULT fail=", failures)
	get_tree().quit(1 if failures else 0)


func _open(scene: String) -> void:
	get_tree().change_scene_to_file(scene)
	await get_tree().scene_changed
	world = get_tree().current_scene
	await _step(2)


# --- Choices ---

func _choices() -> void:
	_check("Nothing saved gives the defaults", GROUND.normalize(null) == GROUND.DEFAULTS and GROUND.normalize({}) == GROUND.DEFAULTS)
	var odd := GROUND.normalize({"map": "moon", "month": 2, "day": 31, "hour": 99, "clouds": 4, "cycle": "no", "extra": true})
	_check("Broken choices are repaired", odd == {"map": "archipelago", "month": 2, "day": 28, "hour": 23.99, "clouds": "scattered", "cycle": true})
	var mine := {"map": "highlands", "month": 12, "day": 24, "hour": 7.5, "clouds": "deck", "cycle": false}
	_check("Good ones stay as they are", GROUND.normalize(mine) == mine)
	_check("Every preset is a valid choice and recognizes itself", range(GROUND.PRESETS.size()).all(func(i):
		var choice := GROUND.normalize(GROUND.PRESETS[i])
		return choice.hour == GROUND.PRESETS[i].hour and choice.clouds == GROUND.PRESETS[i].clouds and GROUND.preset_of(choice) == i))
	Settings.battlegrounds.free_flight = GROUND.DEFAULTS.duplicate() # Whatever the player has saved.
	Settings.battlegrounds.endless = mine
	Settings._save_settings()
	Settings.battlegrounds.endless = {}
	Settings._load_settings()
	_check("Each mode saves its own", Settings.battlegrounds.endless == mine and Settings.battlegrounds.free_flight == GROUND.DEFAULTS)


## The same preset has to look like its name on every map, whatever the latitude.
func _presets() -> void:
	var sun_limits := {"Fair Afternoon": [30, 60], "High Noon": [60, 90], "First Light": [-9, -2], "Sea of Clouds": [4, 12], "Golden Hour": [6, 16],
		"Burning Sky": [0.5, 5], "Storm Front": [20, 70], "Full Moon": [-90, -18], "Starlight": [-90, -18]}
	for map: String in GROUND.MAPS:
		var stage: Resource = load(GROUND.MAPS[map].stage)
		var wrong := []
		for preset: Dictionary in GROUND.PRESETS:
			var moment := EPHEMERIS.day_number(GROUND.YEAR, preset.month, preset.day, preset.hour - stage.longitude / 15.0)
			var sun := rad_to_deg(asin(EPHEMERIS.sun_direction(moment, stage.latitude, stage.longitude).y))
			var moon := rad_to_deg(asin(EPHEMERIS.moon_direction(moment, stage.latitude, stage.longitude).y))
			var lit := EPHEMERIS.moon_phase(moment)
			if sun < sun_limits[preset.name][0] or sun > sun_limits[preset.name][1]:
				wrong.append("%s has the sun at %.1f" % [preset.name, sun])
			if preset.name == "Full Moon" and (moon < 25.0 or lit < 0.98):
				wrong.append("the moon is at %.1f and %.2f lit" % [moon, lit])
			if preset.name == "Starlight" and moon > 0.0 and lit > 0.03:
				wrong.append("the moon shines over Starlight")
		_check("Presets live up to their names over %s %s" % [stage.title, wrong if wrong else ""], wrong.is_empty())


# --- Menu ---

func _menu() -> void:
	Settings.battlegrounds = {"endless": GROUND.normalize({}), "free_flight": GROUND.normalize({}), "warfare": GROUND.normalize({})}
	_backdrops()
	await _open(MENU)
	var menu := get_tree().current_scene
	var own := [menu.sky.daylight.moment, menu.sky.cloud_cover, menu.sky.stage.latitude]
	menu.entries.free_flight.pressed.emit()
	await _step(2)
	var page = menu.pages.free_flight
	_check("Free Flight opens with the maps and presets", page.visible and page.maps.size() == 4 and page.presets.size() == GROUND.PRESETS.size()
		and page.next_button.has_focus() and page.maps.archipelago.button_pressed and page.presets[0].button_pressed)
	page.maps.highlands.pressed.emit()
	page.presets[4].pressed.emit()
	_check("A preset fills in the date, time and clouds", page.month.selected == 8 and page.day.selected == 22 and is_equal_approx(page.hour.value, 17.0)
		and page.clouds.text == "Scattered" and page.maps.highlands.button_pressed)
	_check("The sky behind the page follows", is_equal_approx(menu.sky.daylight.hour(), 17.0))
	page.hour.value = 18.3
	_check("Changing the time leaves the preset", page.presets.all(func(button): return not button.button_pressed) and page._time.text == "18:18")
	page.month.item_selected.emit(1)
	_check("Months have their own number of days", page.day.item_count == 28)
	page.closed.emit()
	await _step(2)
	_check("Back restores the sky and saves nothing", is_equal_approx(menu.sky.daylight.moment, own[0]) and [menu.sky.cloud_cover, menu.sky.stage.latitude] == own.slice(1)
		and Settings.battlegrounds.free_flight == GROUND.DEFAULTS and menu.entries.free_flight.has_focus())

	menu.entries.endless.pressed.emit()
	await _step(2)
	menu.pages.endless._deploy.pressed.emit()
	await _step(2)
	var ground = menu.pages.endless_ground
	_check("Endless asks for the battleground after the teams", ground.visible and not menu.pages.endless.visible)
	var cancel := InputEventAction.new()
	cancel.action = "ui_cancel"
	cancel.pressed = true
	menu._unhandled_input(cancel)
	await _step(2)
	_check("Back leads to the teams again", menu.pages.endless.visible and not ground.visible)
	menu.pages.endless._deploy.pressed.emit()
	await _step(2)
	ground.maps.farmland.pressed.emit()
	ground.presets[3].pressed.emit()
	ground.next_button.pressed.emit()
	await get_tree().scene_changed
	await _step(2)
	get_tree().current_scene.back_actions.get_child(0).pressed.emit()
	await get_tree().scene_changed
	await _step(2)
	menu = get_tree().current_scene
	ground = menu.pages.endless_ground
	_check("Back from the hangar leads to the battleground", ground.visible and ground.maps.farmland.button_pressed)
	ground.next_button.pressed.emit()
	await get_tree().scene_changed
	await _step(2)
	get_tree().current_scene.go_button.pressed.emit()
	await get_tree().scene_changed
	world = get_tree().current_scene
	await _step(2)
	_check("The dogfight takes place there and then", world.mode_name == "Endless Dogfight" and world.stage.title == "Farmland"
		and absf(world.daylight.hour() - 6.6) < 0.1 and world.cloud_cover == "deck" and world.jet.position.y > 2600.0)
	var since: float = world.daylight.moment
	await _step(300)
	var day_length: float = 5.0 / (world.daylight.moment - since) / 60.0
	_check("A whole day passes in 30 minutes: %.2f" % day_length, absf(day_length - 30.0) < 0.2)
	world.get_node("PauseMenu")._restart()
	await get_tree().scene_changed
	world = get_tree().current_scene
	_check("A restart keeps the place", world.stage.title == "Farmland" and world.cloud_cover == "deck")
	await _cycle()


## The battle behind the menu moves to another map and another sky with every visit.
func _backdrops() -> void:
	var visits := range(40).map(func(_i): return Global.MENU_BATTLE.pick_place())
	var turns := range(0, 40, 4).map(func(first): return visits.slice(first, first + 4).map(func(visit): return visit.map))
	_check("The menu goes through all four maps before one returns", turns.all(func(maps): return GROUND.MAPS.keys().all(func(id): return maps.has(id))))
	_check("  and never stays on one", range(1, 40).all(func(i): return visits[i].map != visits[i - 1].map))
	_check("  in every kind of weather", GROUND.CLOUDS.keys().all(func(id): return visits.any(func(visit): return visit.clouds == id)))
	var suns := []
	var dark := 0
	for visit: Dictionary in visits:
		var stage: Resource = load(GROUND.MAPS[visit.map].stage)
		var moment := EPHEMERIS.day_number(GROUND.YEAR, visit.month, visit.day, visit.hour - stage.longitude / 15.0)
		suns.append(rad_to_deg(asin(EPHEMERIS.sun_direction(moment, stage.latitude, stage.longitude).y)))
		if suns[-1] < -4.0 and (EPHEMERIS.moon_phase(moment) < 0.49 or EPHEMERIS.moon_direction(moment, stage.latitude, stage.longitude).y < 0.3):
			dark += 1
	_check("  by day, with a low sun and by moonlight", suns.any(func(sun): return sun > 14.0) and suns.any(func(sun): return sun > -4.0 and sun < 12.0)
		and suns.any(func(sun): return sun < -14.0) and dark == 0)


## The player can stop the clock of each endless mode.
func _cycle() -> void:
	await _open(MENU)
	var menu := get_tree().current_scene
	_check("Free Flight has no day and night cycle to choose", menu.pages.free_flight.cycle == null)
	for mode: String in ["endless", "warfare"]:
		var page = menu.pages[mode + "_ground"]
		page.sortie = {"title": "", "detail": ""}
		page.open()
		_check("The cycle of %s is on at first" % mode, page.cycle.button_pressed)
		page.cycle.button_pressed = false
		page.presets[3].pressed.emit()
		_check("  and a preset leaves it off", not page.draft.cycle and page.presets[3].button_pressed)
		Settings.battlegrounds[mode] = page.draft.duplicate()
		await _step(2)
		page.hide()
	Settings._save_settings()
	Settings.battlegrounds = {"endless": {}, "free_flight": {}, "warfare": {}}
	Settings._load_settings()
	_check("The choice is saved", not Settings.battlegrounds.endless.cycle and not Settings.battlegrounds.warfare.cycle)
	for path: String in [ENDLESS, "res://scenes/flight/endless_warfare.tscn"]:
		await _open(path)
		world = get_tree().current_scene
		await _step(60)
		_check("Without it the clock of %s stands still" % world.mode_name, is_equal_approx(world.daylight.hour(), 6.6))


# --- Maps ---

func _map(map: String) -> void:
	Settings.battlegrounds.free_flight = GROUND.normalize({"map": map})
	await _open(FREE_FLIGHT)
	var terrain: Node3D = world.terrain
	var stage: Resource = world.stage
	_check("%s opens with its own stage" % map, stage.resource_path == GROUND.MAPS[map].stage)
	_check("It has nine gates and twelve balloons in the air", world.rings.size() == 9 and get_tree().get_nodes_in_group("targets").size() == 12
		and (world.rings + get_tree().get_nodes_in_group("targets")).all(func(item): return item.position.y > terrain.clearance_height(item.position.x, item.position.z) + 100.0))
	var land := 0
	var deepest := INF
	for i in 400:
		var at: Vector2 = Vector2.from_angle(i * 2.4) * stage.half_width * sqrt(i / 400.0)
		var height: float = terrain.sample_height(at.x, at.y)
		land += int(height > 0.0)
		deepest = minf(deepest, height)
	match map:
		"ocean": _check("There is no land", land == 0 and deepest < -8.0)
		"farmland": _check("The plain is land but for its river, and low: %d of 400, %d m" % [land, terrain.summit], land > 380 and land < 400 and terrain.summit < 440.0)
		"highlands": _check("The peaks stand around a lake: %d of 400, %d m" % [land, terrain.summit], land > 330 and land < 395 and terrain.summit > 1600.0 and terrain.summit < 2200.0)
	if stage.mirrored:
		_surroundings()
	if map == "archipelago":
		_covers()
	world.set_clouds("scattered")
	# Hands off the controls.
	var lowest := INF
	for second in 12:
		await _step(60)
		lowest = minf(lowest, world.jet.position.y - maxf(terrain.clearance_height(world.jet.position.x, world.jet.position.z), 0.0))
	_check("The way in is clear: %d m above the ground at least" % lowest, not world.jet.dead and lowest > 250.0)


## The share of the sky that has cloud somewhere between the base and the tops.
## Even the deck and the storm keep gaps, for a look at the ground or a ray of sun.
func _covers() -> void:
	var limits := {"clear": [0.0, 0.0], "few": [0.03, 0.25], "scattered": [0.25, 0.55], "broken": [0.5, 0.85], "deck": [0.65, 0.95], "storm": [0.65, 0.95]}
	for cover: String in GROUND.CLOUDS:
		world.set_clouds(cover)
		var filled := 0
		for i in 400:
			var at := Vector2.from_angle(i * 2.4) * 9000.0 * sqrt(i / 400.0)
			filled += int(range(1200, 3000, 120).any(func(height: int) -> bool: return world.clouds.density_at(Vector3(at.x, height, at.y)) > 0.1))
		_check("%s covers %d%% of the sky" % [cover, filled / 4.0], filled / 400.0 >= limits[cover][0] and filled / 400.0 <= limits[cover][1])


## Points that fill the whole square from -1 to 1, corners included.
func _spread(i: int) -> Vector2:
	return Vector2(fmod(i * 0.754878, 1.0), fmod(i * 0.569840, 1.0)) * 2.0 - Vector2.ONE


## The land has to go on without a gap or an end, as solid as it looks.
func _surroundings() -> void:
	var terrain: Node3D = world.terrain
	var half: float = world.stage.terrain_size * 0.5
	_check("There are 20 km of land past the limit of %d km" % (world.stage.half_width * 0.001), half - world.stage.half_width > 20000.0)
	var mirrored := true
	for i in 200:
		var aside := (i / 199.0 - 0.5) * half * 2.0
		mirrored = mirrored and is_equal_approx(terrain.sample_height(half - 700.0, aside), terrain.sample_height(half + 700.0, aside)) \
			and is_equal_approx(terrain.sample_height(aside, 900.0 - half), terrain.sample_height(aside, -half - 900.0))
	_check("From there it goes on in mirror image", mirrored)
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	var gap := 0.0
	var near := -INF
	for i in 1500:
		var at: Vector2 = _spread(i) * world.stage.half_width
		var height: float = terrain.sample_height(at.x, at.y)
		var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(at.x, 4000, at.y), Vector3(at.x, -200, at.y), 1))
		gap = maxf(gap, absf(hit.position.y - height) if hit else INF)
		near = maxf(near, height - terrain.summit_near(at.x, at.y))
	_check("Its ground is as solid as it looks: %.3f m apart at most" % gap, gap < 0.05)
	_check("No ground is higher than the summit around it", near < 0.0)
	_patches()


## Patches of the ground have to cover everything in view exactly once, and neighbors may differ
## by one size only. Anything else would show as holes.
func _patches() -> void:
	var ground: Node3D = world.terrain.ground
	var holes := 0
	var steps := 0
	for eye: Vector3 in [Vector3.ZERO, Vector3(44000, 900, -3000), Vector3(-31000, 2000, 31000)]:
		ground.follow(eye)
		var level_at := func(at: Vector2) -> int:
			var found := -1
			for level in ground._levels.size():
				var size: float = ground._size * (1 << level)
				var place: Vector2 = ((at + Vector2.ONE * ground._half) / size).floor()
				if ground._drawn.has(Vector3i(level, int(place.x), int(place.y))):
					found = level if found < 0 else 99
			return found
		for i in 900:
			var at := Vector2(eye.x, eye.z) + Vector2.from_angle(i * 2.4) * 60000.0 * (i / 900.0)
			var level: int = level_at.call(at)
			if level == 99 or (level < 0 and world.terrain.bounds_within(at, at).y > 0.0):
				holes += 1
			elif level >= 0:
				var next: int = level_at.call(at + Vector2.from_angle(i) * ground._size)
				steps += int(next >= 0 and absi(next - level) > 1)
	_check("The patches cover the land once, in even steps: %d holes, %d steps, %d patches" % [holes, steps, ground._drawn.size()], holes == 0 and steps == 0 and ground._drawn.size() < 450)


## Enemies start 10 to 50 km away wherever the player is, always on the map and above its ground.
func _arrivals() -> void:
	var here: Transform3D = world.jet.global_transform
	var nearest := INF
	var farthest := 0.0
	var first := 0.0
	var outside := 0
	var low := INF
	for i in 60:
		var spot: Vector2 = _spread(i) * (world.stage.half_width - 500.0)
		world.jet.global_transform = Transform3D(Basis(Vector3.UP, i * 1.7), Vector3(spot.x, 2500, spot.y))
		var poses: Array[Transform3D] = []
		for start: Vector2 in world._distant_spots(15, spot):
			poses.append_array(world._distant_wing(start, 4, world.jet.global_position))
		first = maxf(first, poses[0].origin.distance_to(world.jet.global_position))
		for pose in poses:
			var at := Vector2(pose.origin.x, pose.origin.z)
			nearest = minf(nearest, at.distance_to(spot))
			farthest = maxf(farthest, at.distance_to(spot))
			outside += int(world.stage.edge_distance(at) < 0.0)
			low = minf(low, pose.origin.y - world.terrain.clearance_height(at.x, at.y))
	world.jet.global_transform = here
	_check("Enemies start %.1f to %.1f km away, the first within %.1f km" % [nearest * 0.001, farthest * 0.001, first * 0.001],
		nearest > 9500.0 and farthest > 40000.0 and farthest < 50500.0 and first < 15000.0)
	_check("All on the map and %d m above the ground at least" % low, outside == 0 and low > 200.0)
	world.hud._zoom_radar()
	_check("The radar reaches them: %d km" % world.hud.radar_km, world.hud.radar_km > 6.0)
	_check("The player's radar holds targets that far away", world.jet.targeting.persist_range >= 50000.0)


## Skilled pilots may not fly into the ground, however steep it is.
func _battle(map: String) -> void:
	Settings.battlegrounds.endless = GROUND.normalize({"map": map})
	Settings.endless_setup = {"grow": false, "allies": [{"count": 8, "aircraft": "f35a", "skill": "PILOT"}, {"count": 2, "aircraft": "f15c", "skill": "ACE"}],
		"enemies": [{"count": 8, "aircraft": "mig21bis", "skill": "PILOT"}, {"count": 2, "aircraft": "mig29a", "skill": "ACE"}, {"count": 4, "aircraft": "mig21bis", "skill": "NOVICE"}]}
	await _open(ENDLESS)
	_arrivals()
	world.jet.invulnerable = INF
	world.jet.set_physics_process(false) # A bystander over the middle of the map.
	world.jet.global_position = Vector3(0, 2200, 0)
	var lost := {"shot": 0, "skilled": 0, "novice": 0}
	world.aircraft_lost.connect(func(aircraft: CharacterBody3D, shot_down: bool) -> void:
		if shot_down:
			lost.shot += 1
		elif aircraft.pilot.skill == PILOT.Skill.NOVICE:
			lost.novice += 1
		else:
			lost.skilled += 1
			print("INFO crashed at ", aircraft.global_position.round(), " mode ", aircraft.pilot.mode, " act ", aircraft.pilot.act))
	await _step(BATTLE_SECONDS * 60)
	_check("Over %s, %d were shot down, %d skilled pilots and %d Novices crashed" % [map, lost.shot, lost.skilled, lost.novice], lost.shot > 0 and lost.skilled == 0)
