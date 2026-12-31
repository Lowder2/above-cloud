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

## Share of the stage's fog at Low to Ultra quality.
const FOG_QUALITY := [0.34 / 0.19, 0.25 / 0.19, 1.0, 0.15 / 0.19]
# Finger-four, leader first. Metres to the side of and behind the leader.
const WING_FORMATION: Array[Vector2] = [Vector2.ZERO, Vector2(-110, 90), Vector2(110, 90), Vector2(220, 180)]
const JET_FOG_TINT := 1.22 # Other jets fade into slightly brighter haze than the scenery.

@export var mode_name: String
@export var stage: STAGE = preload("res://stages/archipelago.tres")

var jet: Node3D
var hud: CanvasLayer
var pause_menu: CanvasLayer
var battle: AIR_BATTLE
var sun: DirectionalLight3D
var sky_material: ShaderMaterial
var environment: Environment
var terrain: Node3D
var ocean: Node3D
var clouds: MeshInstance3D
var probe: ReflectionProbe
var _ambience: AudioStreamPlayer


func _ready() -> void:
	add_to_group("quality")
	Global.reset_run()
	_build_environment()
	_build_world()
	_build_jet()
	_build_ui()
	_start_mode()
	_build_audio()
	on_quality_changed(Settings.quality)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _start_mode() -> void:
	pass


func _build_environment() -> void:
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_material = ShaderMaterial.new()
	sky_material.shader = preload("res://shaders/sky.gdshader")
	sky_material.set_shader_parameter("zenith_color", stage.zenith_color)
	sky_material.set_shader_parameter("horizon_color", stage.horizon_color)
	sky_material.set_shader_parameter("haze_color", stage.fog_color)
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = stage.ambient_energy
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = 1.02
	environment.glow_enabled = true
	environment.glow_intensity = 0.62
	environment.glow_bloom = 0.08
	environment.glow_hdr_threshold = 1.05
	environment.fog_enabled = true
	environment.fog_light_color = stage.fog_color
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

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = stage.sun_angles
	sun.light_color = stage.sun_color
	sun.light_energy = stage.sun_energy
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 3200.0
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_fade_start = 0.9
	sun.shadow_blur = 1.2
	sun.shadow_bias = 0.05
	sun.shadow_normal_bias = 1.1
	sun.shadow_opacity = 1.0
	add_child(sun)
	# Keep the visible sun disc, cloud lighting and shadows on one direction.
	sky_material.set_shader_parameter("sun_direction", sun.global_basis.z.normalized())
	sky_material.set_shader_parameter("sun_color", stage.sun_disc_color)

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


func _build_world() -> void:
	terrain = TERRAIN.new()
	terrain.stage = stage
	add_child(terrain)

	ocean = OCEAN.new()
	ocean.stage = stage
	add_child(ocean)

	clouds = CLOUD_VOLUME.new()
	add_child(clouds)
	clouds.set_lighting(sun.global_basis.z)


func _build_jet() -> void:
	jet = JET.instantiate()
	jet.stage = stage
	jet.cloud_volume = clouds
	jet.get_node("ReflectionProbe").cull_mask &= ~CLOUD_VOLUME.RENDER_LAYER
	add_child(jet)
	jet.spawn_transform = stage.spawn_pose()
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


func _spawn_enemy(difficulty: int, aircraft_id: String, pose: Transform3D) -> CharacterBody3D:
	return _spawn_ai(difficulty, aircraft_id, pose, true)


func _spawn_ally(difficulty: int, aircraft_id: String, pose: Transform3D) -> CharacterBody3D:
	return _spawn_ai(difficulty, aircraft_id, pose, false)


func _spawn_ai(difficulty: int, aircraft_id: String, pose: Transform3D, hostile: bool, keep_detailed := false) -> CharacterBody3D:
	var aircraft: CharacterBody3D = JET.instantiate()
	aircraft.stage = stage
	aircraft.keep_detailed = keep_detailed
	aircraft.name = "Bandit" if hostile else "Wingman"
	aircraft.configure_ai(difficulty, aircraft_id, terrain, hostile)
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
	var limit := stage.radius - 900.0
	var best := (origin + forward * distance.y).limit_length(limit)
	var best_gap := -1.0
	for attempt in 24 if leaders.size() < 32 else 8:
		var bearing := forward.rotated(randf_range(-spread, spread))
		var point: Vector2 = (origin + bearing * randf_range(distance.x, distance.y)).limit_length(limit)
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
	for sound in ["gun", "gun_tail", "bullet_pass", "bullet_ground", "hull_hit", "armor_strike_1", "armor_strike_2", "armor_strike_3", "armor_strike_4", "airframe_crunch", "hit", "beep", "flares",
			"missile_launch", "missile_motor", "missile_flyby", "missile_warning", "jet_flyby", "wreck_fall",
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


func on_quality_changed(level: int) -> void:
	if clouds:
		clouds.set_quality(level)
	if sun:
		sun.directional_shadow_max_distance = [1200.0, 1800.0, 2600.0, 3200.0][clampi(level, 0, 3)]
	if environment:
		environment.glow_enabled = level > 0
		environment.fog_density = stage.fog_density * FOG_QUALITY[clampi(level, 0, 3)]
		var tint := stage.fog_color.srgb_to_linear() * JET_FOG_TINT
		RenderingServer.global_shader_parameter_set("jet_fog_air", Vector4(tint.r, tint.g, tint.b, environment.fog_density))
