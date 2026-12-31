extends Node3D
## Shared archipelago, aircraft, and flight systems. Mode scenes own their objectives.

signal enemy_lost(enemy: CharacterBody3D, shot_down: bool)

const JET := preload("res://scenes/player/jet.tscn")
const HUD := preload("res://scenes/ui/hud.tscn")
const PAUSE := preload("res://scenes/ui/pause_menu.tscn")
const TERRAIN := preload("res://scripts/world/terrain.gd")
const OCEAN := preload("res://scripts/world/ocean.gd")
const AIR_BATTLE := preload("res://scripts/world/air_battle.gd")
const CLOUD_VOLUME := preload("res://scripts/world/cloud_volume.gd")

const SPAWN := Vector3(0.0, 640.0, 5820.0)

@export var mode_name: String

var jet: Node3D
var hud: CanvasLayer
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
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.5
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = 1.02
	environment.glow_enabled = true
	environment.glow_intensity = 0.62
	environment.glow_bloom = 0.08
	environment.glow_hdr_threshold = 1.05
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.60, 0.70, 0.82)
	environment.fog_light_energy = 0.9
	environment.fog_density = 0.00019
	environment.fog_aerial_perspective = 0.75
	environment.fog_sky_affect = 0.35
	environment.adjustment_enabled = true
	environment.adjustment_contrast = 1.04
	environment.adjustment_saturation = 1.08

	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	add_child(world_environment)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-43.0, 38.0, 0.0)
	sun.light_color = Color(1.0, 0.9, 0.76)
	sun.light_energy = 1.55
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
	sky_material.set_shader_parameter("sun_color", Color(1.0, 0.88, 0.72))

	probe = ReflectionProbe.new()
	probe.size = Vector3(3400, 2800, 3400)
	probe.position = Vector3(0, 1150, 400)
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.intensity = 0.65
	probe.max_distance = 9000.0
	probe.box_projection = true
	probe.origin_offset = Vector3.ZERO
	probe.cull_mask &= ~CLOUD_VOLUME.RENDER_LAYER
	add_child(probe)


func _build_world() -> void:
	terrain = TERRAIN.new()
	add_child(terrain)

	ocean = OCEAN.new()
	add_child(ocean)

	clouds = CLOUD_VOLUME.new()
	add_child(clouds)
	clouds.set_lighting(sun.global_basis.z)


func _build_jet() -> void:
	jet = JET.instantiate()
	jet.cloud_volume = clouds
	jet.get_node("ReflectionProbe").cull_mask &= ~CLOUD_VOLUME.RENDER_LAYER
	add_child(jet)
	jet.spawn_transform = Transform3D(Basis.IDENTITY, SPAWN)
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


func _spawn_ai(difficulty: int, aircraft_id: String, pose: Transform3D, hostile: bool) -> CharacterBody3D:
	var aircraft: CharacterBody3D = JET.instantiate()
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
	for opponent in get_tree().get_nodes_in_group(aircraft.target_group):
		if opponent is CharacterBody3D:
			opponent.targeting.on_contact_destroyed(aircraft)
	if not aircraft.is_enemy:
		return
	var shot_down: bool = aircraft.health == 0
	if shot_down:
		Global.score += 500
	enemy_lost.emit(aircraft, shot_down)


func _build_ui() -> void:
	hud = HUD.instantiate()
	hud.set("jet", jet)
	add_child(hud)
	var pause := PAUSE.instantiate()
	pause.mode_name = mode_name
	add_child(pause)


func _build_audio() -> void:
	# Load every combat sound now, since loading one mid-flight could stall the first shot or explosion.
	for sound in ["gun", "gun_tail", "bullet_pass", "bullet_ground", "hull_hit", "armor_strike_1", "armor_strike_2", "armor_strike_3", "armor_strike_4", "airframe_crunch", "hit", "beep", "flares",
			"missile_launch", "missile_motor", "missile_flyby", "missile_warning", "jet_flyby", "wreck_fall",
			"airframe_kill", "missile_impact", "explosion", "ground_impact", "water_impact"]:
		AudioBank.stream(sound)
	_ambience = AudioStreamPlayer.new()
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
		environment.fog_density = [0.00034, 0.00025, 0.00019, 0.00015][clampi(level, 0, 3)]
