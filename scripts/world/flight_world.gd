extends Node3D
## Builds a stage, the aircraft and the shared flight systems. Mode scenes own their objectives.

signal enemy_lost(enemy: CharacterBody3D, shot_down: bool)
## Any AI jet of either side, right before it leaves the world.
signal aircraft_lost(aircraft: CharacterBody3D, shot_down: bool)
## A ground or naval unit of either side. Its wreck stays for a while.
signal surface_lost(unit: SURFACE_UNIT)

const JET := preload("res://scenes/player/jet.tscn")
const HUD := preload("res://scenes/ui/hud.tscn")
const PAUSE := preload("res://scenes/ui/pause_menu.tscn")
const STAGE := preload("res://scripts/world/stage.gd")
const TERRAIN := preload("res://scripts/world/terrain.gd")
const OCEAN := preload("res://scripts/world/ocean.gd")
const POSITION_READOUT := preload("res://scripts/ui/position_readout.gd")
const SURFACE_UNIT := preload("res://scripts/surface/surface_unit.gd")
const AIR_BATTLE := preload("res://scripts/world/air_battle.gd")
const CLOUD_VOLUME := preload("res://scripts/world/cloud_volume.gd")
const DAYLIGHT := preload("res://scripts/world/daylight.gd")
const COLOR_GRADING := preload("res://scripts/world/color_grading.gd")
const LOOK := preload("res://scripts/world/look.gd")
const BATTLEGROUND := preload("res://scripts/world/battleground.gd")
const HOME_STAGE := preload("res://stages/archipelago.tres")

## Share of the stage's fog at a Low to Ultra view distance.
const FOG_QUALITY := [0.34 / 0.19, 0.25 / 0.19, 1.0, 0.15 / 0.19]
# Finger-four, leader first. Metres to the side of and behind the leader.
const WING_FORMATION: Array[Vector2] = [Vector2.ZERO, Vector2(-110, 90), Vector2(110, 90), Vector2(220, 180)]

## Where the shadow maps hand over, in metres. The first is for jets near the camera: it has to be
## short, or a fin is too small in it to cast a shadow on the wing.
const SHADOW_STEPS := Vector3(70.0, 280.0, 1000.0)
## How far from the camera shadows show, for each choice from Off to Ultra.
const SHADOW_REACH: Array[float] = [1200.0, 1200.0, 1800.0, 2600.0, 3200.0]
const SPAWN_MARGIN := 900.0 # Jets start at least this far inside the map.

@export var mode_name: String
@export var stage: STAGE = HOME_STAGE
## Overrides the hour of the stage, so missions can share one. Below 0 the stage decides.
@export_range(-1.0, 24.0, 0.05) var hour := -1.0
## The weather, from CLOUDS in battleground.gd.
@export_enum("clear", "few", "scattered", "broken", "deck", "storm") var cloud_cover := "scattered"
## Overrides the color grading and exposure of the stage.
@export var look: LOOK

var jet: Node3D
var hud: CanvasLayer
var pause_menu: CanvasLayer
var battle: AIR_BATTLE
var daylight: DAYLIGHT
var grading: COLOR_GRADING
var sun: DirectionalLight3D
var sky_material: ShaderMaterial
var environment: Environment
var terrain: Node3D
var ocean: Node3D
var clouds: MeshInstance3D
var probe: ReflectionProbe
## Minutes of play in which a whole day passes. 0 stops the clock at the hour of the start.
var day_minutes := 0.0
var _date := Vector3i.ZERO # Overrides the date of the stage together with the hour.
var _ambience: AudioStreamPlayer


func _ready() -> void:
	add_to_group("graphics")
	Global.reset_run()
	_build_environment()
	_build_world()
	_build_jet()
	_build_ui()
	_start_mode()
	_build_audio()
	on_graphics_changed()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _start_mode() -> void:
	pass


## Fly where and when the player chose, unless the scene names a stage of its own. Call this
## before the world is built. Without a choice everything is left to the stage.
##
## To try any: godot --path . res://scenes/flight/free_flight.tscn -- --map=highlands --clouds=storm --hour=18.5
func _use_battleground(choice: Dictionary) -> void:
	choice = choice.duplicate()
	for argument in OS.get_cmdline_user_args():
		for key: String in ["map", "clouds"]:
			if argument.begins_with("--%s=" % key):
				choice = BATTLEGROUND.normalize(choice) if choice.is_empty() else choice
				choice[key] = argument.get_slice("=", 1)
	if choice.is_empty():
		return
	choice = BATTLEGROUND.normalize(choice)
	if stage == HOME_STAGE:
		stage = load(BATTLEGROUND.MAPS[choice.map].stage)
	cloud_cover = choice.clouds
	hour = choice.hour
	_date = Vector3i(BATTLEGROUND.YEAR, choice.month, choice.day)


func _build_environment() -> void:
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_material = ShaderMaterial.new()
	sky_material.shader = preload("res://shaders/sky.gdshader")
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = 1.02
	environment.glow_enabled = true
	environment.glow_intensity = 0.62
	environment.glow_bloom = 0.08
	environment.glow_hdr_threshold = 1.05
	environment.fog_enabled = true
	environment.fog_light_energy = 0.9
	environment.fog_density = stage.fog_density
	environment.fog_aerial_perspective = 0.75
	environment.fog_sky_affect = 0.35
	environment.adjustment_enabled = true
	environment.adjustment_contrast = 1.04
	environment.adjustment_saturation = 1.08

	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	add_child(world_environment)

	daylight = DAYLIGHT.new(stage, environment, sky_material)
	add_child(daylight)
	grading = COLOR_GRADING.new(world_environment)
	add_child(grading)
	daylight.grading = grading
	_start_look()
	sun = daylight.sun
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_fade_start = 0.9
	sun.shadow_blur = 1.2
	sun.shadow_bias = 0.05
	sun.shadow_normal_bias = 1.1
	sun.shadow_opacity = 1.0

	probe = ReflectionProbe.new()
	probe.size = stage.probe_size
	probe.position = stage.probe_position
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.intensity = 0.65
	probe.max_distance = 9000.0
	probe.box_projection = true
	probe.origin_offset = Vector3.ZERO
	probe.cull_mask &= ~CLOUD_VOLUME.RENDER_LAYER
	add_child(probe)
	daylight.probes.append(probe)


## To try any: godot --path . res://scenes/flight/free_flight.tscn -- --look=high_noon
## The names are those of the files in looks/, and "none" shows the picture as it is rendered.
func _start_look() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--look="):
			var file := "res://looks/%s.tres" % argument.trim_prefix("--look=")
			if ResourceLoader.exists(file):
				look = load(file)
			else:
				look = LOOK.new()
				look.brighten = 0.0
				look.darken = 0.0
	set_look()


## Change the color grading and exposure, at once or over some seconds. Without a look the one
## that the scene started with returns.
func set_look(new_look: LOOK = null, seconds := 0.0) -> void:
	var own := look if look else stage.look
	grading.set_look(new_look if new_look else own, seconds)


func _build_world() -> void:
	terrain = TERRAIN.new()
	terrain.stage = stage
	add_child(terrain)

	ocean = OCEAN.new()
	terrain.share_heights(ocean.material) # For shallow water and surf along the coast.
	add_child(ocean)

	clouds = CLOUD_VOLUME.new()
	add_child(clouds)
	daylight.ocean = ocean
	daylight.clouds = clouds
	_set_weather()
	_start_clock()


func _set_weather() -> void:
	var weather: Dictionary = BATTLEGROUND.CLOUDS[cloud_cover]
	clouds.set_cover(weather.cover, weather.high)
	daylight.gloom = weather.gloom
	ocean.set_water(minf(stage.sea_state * weather.sea, 1.5), stage.water_color, stage.bed_color)
	_set_fog()


func _set_fog() -> void:
	daylight.haze = stage.fog_density * FOG_QUALITY[Settings.graphics.distance] * BATTLEGROUND.CLOUDS[cloud_cover].haze


## Change the weather in flight, to an entry of CLOUDS in battleground.gd.
func set_clouds(cover: String) -> void:
	cloud_cover = cover
	_set_weather()
	daylight.refresh()


func _start_clock() -> void:
	var start := hour
	# To try any hour: godot --path . res://scenes/flight/free_flight.tscn -- --hour=18.5
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--hour="):
			start = argument.trim_prefix("--hour=").to_float()
	if start >= 0.0 and _date != Vector3i.ZERO:
		daylight.set_date(_date.x, _date.y, _date.z, start)
	elif start >= 0.0:
		daylight.set_time(start)
	else:
		daylight.refresh()
	daylight.clock_speed = 1440.0 / day_minutes if day_minutes > 0.0 else 0.0


## Move the clock to an hour of the day. The sun, moon, stars and all light follow.
func set_time(to_hour: float) -> void:
	daylight.set_time(to_hour)


func _build_jet() -> void:
	jet = JET.instantiate()
	jet.stage = stage
	jet.cloud_volume = clouds
	jet.get_node("ReflectionProbe").cull_mask &= ~CLOUD_VOLUME.RENDER_LAYER
	add_child(jet)
	daylight.probes.append(jet.get_node("ReflectionProbe"))
	jet.spawn_transform = stage.spawn_pose()
	jet.spawn_transform.origin.y = maxf(stage.spawn.y, BATTLEGROUND.CLOUDS[cloud_cover].get("start", 0.0))
	jet.global_transform = jet.spawn_transform
	jet.crashed.connect(_on_jet_crashed)
	jet.respawned.connect(_on_jet_respawned)
	Global.jet = jet
	Global.registry = jet
	battle = AIR_BATTLE.new()
	battle.player = jet
	jet.battle = battle
	battle.terrain = terrain
	add_child(battle)
	if ocean:
		ocean.set("jet", jet)


func _spawn_enemy(skill: int, aircraft_id: String, pose: Transform3D) -> CharacterBody3D:
	return _spawn_ai(skill, aircraft_id, pose, true)


func _spawn_ally(skill: int, aircraft_id: String, pose: Transform3D) -> CharacterBody3D:
	return _spawn_ai(skill, aircraft_id, pose, false)


func _spawn_ai(skill: int, aircraft_id: String, pose: Transform3D, hostile: bool, keep_detailed := false) -> CharacterBody3D:
	var aircraft: CharacterBody3D = JET.instantiate()
	aircraft.stage = stage
	aircraft.keep_detailed = keep_detailed
	aircraft.name = "Bandit" if hostile else "Wingman"
	aircraft.configure_ai(skill, aircraft_id, terrain, hostile)
	aircraft.cloud_volume = clouds
	aircraft.transform = pose
	battle.enlist(aircraft)
	aircraft.crashed.connect(_on_ai_crashed.bind(aircraft), CONNECT_ONE_SHOT)
	add_child(aircraft)
	return aircraft


func _on_ai_crashed(_position: Vector3, _impact: float, aircraft: CharacterBody3D) -> void:
	aircraft.queue_free()
	_drop_contact(aircraft)
	var shot_down: bool = aircraft.health == 0
	aircraft_lost.emit(aircraft, shot_down)
	if not aircraft.is_enemy:
		return
	if shot_down:
		Global.score += 500
	enemy_lost.emit(aircraft, shot_down)


## A ground or naval unit from surface_catalog.gd, resting on the ground or the sea.
func _spawn_surface(kind: String, at: Vector3, compass: float, hostile: bool) -> SURFACE_UNIT:
	var unit := SURFACE_UNIT.new()
	unit.setup(kind, hostile, terrain, battle)
	unit.place(at, compass)
	unit.destroyed.connect(_on_surface_destroyed.bind(unit), CONNECT_ONE_SHOT)
	add_child(unit)
	return unit


func _on_surface_destroyed(unit: SURFACE_UNIT) -> void:
	_drop_contact(unit)
	if unit.is_enemy:
		Global.score += unit.spec.score
	surface_lost.emit(unit)


## Tell every jet that may have been after a unit that it is gone.
## A jet leaves without being shot down. It goes first, or others could pick it as their next target.
func dismiss(aircraft: CharacterBody3D) -> void:
	aircraft.queue_free()
	_drop_contact(aircraft)


func _drop_contact(unit: Node3D) -> void:
	for opponent in get_tree().get_nodes_in_group(unit.target_group):
		if opponent.is_aircraft:
			opponent.targeting.on_contact_destroyed(unit)


## Scatter squads around origin, with each jet in formation on its leader and facing aim.
## Any remainder flies as a smaller squad.
func _squad_poses(count: int, origin: Vector2, forward: Vector2, spread: float, distance: Vector2, aim: Vector3) -> Array[Transform3D]:
	var poses: Array[Transform3D] = []
	var leaders: Array[Vector2] = []
	while poses.size() < count:
		var leader := _open_airspace(leaders, origin, forward, spread, distance)
		leaders.append(leader)
		var height := jet.global_position.y + randf_range(-100.0, 400.0)
		poses.append_array(_wing_poses(leader, count - poses.size(), aim, height))
	return poses


func _open_airspace(leaders: Array[Vector2], origin: Vector2, forward: Vector2, spread: float, distance: Vector2) -> Vector2:
	# Try several random points and keep the one farthest from other squads.
	# This always finds a spot, so squadron size needs no cap.
	var best := stage.within(origin + forward * distance.y, SPAWN_MARGIN)
	var best_gap := -1.0
	for attempt in 24 if leaders.size() < 32 else 8:
		var bearing := forward.rotated(randf_range(-spread, spread))
		var point: Vector2 = stage.within(origin + bearing * randf_range(distance.x, distance.y), SPAWN_MARGIN)
		if point.distance_to(origin) < distance.x:
			continue
		var gap := INF
		for leader in leaders:
			gap = minf(gap, point.distance_to(leader))
		if gap > best_gap:
			best_gap = gap
			best = point
	return best


## Up to four jets in formation around a leader, all facing aim and well clear of the ground.
func _wing_poses(leader: Vector2, count: int, aim: Vector3, height: float) -> Array[Transform3D]:
	var poses: Array[Transform3D] = []
	var back := (leader - Vector2(aim.x, aim.z)).normalized()
	var points: Array[Vector2] = []
	var floor_y := 0.0
	for offset in WING_FORMATION.slice(0, count):
		var point: Vector2 = leader + back.orthogonal() * offset.x + back * offset.y
		points.append(point)
		floor_y = maxf(floor_y, terrain.clearance_height(point.x, point.y) + 360.0)
	# One height for the whole squad keeps the formation level over uneven ground.
	height = clampf(height, floor_y, stage.ceiling - 450.0)
	var facing := Basis.looking_at(aim - Vector3(leader.x, height, leader.y))
	for point in points:
		poses.append(Transform3D(facing, Vector3(point.x, height, point.y)))
	return poses


func _build_ui() -> void:
	hud = HUD.instantiate()
	hud.set("jet", jet)
	add_child(hud)
	pause_menu = PAUSE.instantiate()
	pause_menu.mode_name = mode_name
	add_child(pause_menu)
	if OS.is_debug_build():
		var readout := POSITION_READOUT.new()
		readout.world = self
		add_child(readout)


func _build_audio() -> void:
	# Load every combat sound now, since loading one mid-flight could stall the first shot or explosion.
	for sound in ["gun", "gun_tail", "avenger", "avenger_tail", "turbofan_flyby", "radials_flyby", "bomb_fall", "bullet_pass", "bullet_ground", "hull_hit", "armor_strike_1", "armor_strike_2", "armor_strike_3", "armor_strike_4", "airframe_crunch", "hit", "beep", "flares",
			"missile_launch", "missile_motor", "missile_flyby", "cockpit/tones/inbound_pips", "cockpit/tones/stall_horn", "alarm", "jet_flyby", "wreck_fall",
			"airframe_kill", "missile_impact", "explosion", "ground_impact", "water_impact"]:
		AudioBank.stream(sound)
	_ambience = AudioStreamPlayer.new()
	_ambience.bus = &"SFX"
	_ambience.stream = AudioBank.stream("wind")
	_ambience.volume_db = -33.0
	add_child(_ambience)
	_ambience.play()


func _exit_tree() -> void:
	if _ambience:
		_ambience.stop()
		_ambience.stream = null


func _on_jet_crashed(_position: Vector3, _impact: float) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_jet_respawned() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Global.jet = jet
	Global.registry = jet
	clouds.forget_history() # The view jumps back to the start.
	grading.settle()


func on_graphics_changed() -> void:
	var options := Settings.graphics
	if clouds:
		clouds.set_quality(options.clouds, options.rays > 0)
	if sun:
		sun.shadow_enabled = options.shadows > 0
		var reach: float = SHADOW_REACH[options.shadows]
		sun.directional_shadow_max_distance = reach
		sun.directional_shadow_split_1 = SHADOW_STEPS.x / reach
		sun.directional_shadow_split_2 = SHADOW_STEPS.y / reach
		sun.directional_shadow_split_3 = SHADOW_STEPS.z / reach
	if environment:
		environment.glow_enabled = options.glow > 0
		_set_fog()
		daylight.refresh_fog()
