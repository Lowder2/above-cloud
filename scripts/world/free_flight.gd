extends Node3D
## Free flight world: archipelago, ocean, volumetric sky, gate route
## and practice drones, with an optional one-on-one dogfight.

const JET := preload("res://scenes/player/jet.tscn")
const ENEMY_PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const HUD := preload("res://scenes/ui/hud.tscn")
const PAUSE := preload("res://scenes/ui/pause_menu.tscn")
const TERRAIN := preload("res://scripts/world/terrain.gd")
const OCEAN := preload("res://scripts/world/ocean.gd")
const CLOUD_VOLUME := preload("res://scripts/world/cloud_volume.gd")
const DRONE := preload("res://scripts/world/target_drone.gd")
const RING := preload("res://scripts/world/ring_gate.gd")

const SPAWN := Vector3(0.0, 640.0, 5820.0)

var jet: Node3D
var enemy: CharacterBody3D
var hud: CanvasLayer
var sun: DirectionalLight3D
var sky_material: ShaderMaterial
var environment: Environment
var terrain: Node3D
var ocean: Node3D
var clouds: MeshInstance3D
var probe: ReflectionProbe
var gate_material: ShaderMaterial
var rings: Array[Node3D] = []
var _ambience: AudioStreamPlayer


func _ready() -> void:
	add_to_group("quality")
	Global.reset_run()
	_build_environment()
	_build_world()
	_build_jet()
	_build_ui()
	if Global.enemy_difficulty != ENEMY_PILOT.Difficulty.OFF:
		_build_enemy()
	_build_audio()
	on_quality_changed(Settings.quality)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _build_environment() -> void:
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_material = ShaderMaterial.new()
	sky_material.shader = preload("res://shaders/sky.gdshader")
	sky_material.set_shader_parameter("render_clouds", false)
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

	gate_material = ShaderMaterial.new()
	gate_material.shader = preload("res://shaders/gate.gdshader")
	_build_route()
	_build_drones()


func _build_route() -> void:
	var route := [
		Vector3(0, 470, 4780),
		Vector3(0, 620, 3350),
		Vector3(-620, 760, 2100),
		Vector3(520, 980, 990),
		Vector3(1550, 720, -290),
		Vector3(350, 500, -1620),
		Vector3(-900, 460, -2320),
		Vector3(-1720, 700, -920),
		Vector3(-540, 900, 640),
	]
	for point: Vector3 in route:
		var ring: Node3D = RING.new()
		ring.set("radius", 27.0)
		var material := gate_material.duplicate() as ShaderMaterial
		ring.set("gate_material", material)
		add_child(ring)
		ring.position = Vector3(point.x, maxf(point.y, terrain.sample_height(point.x, point.z) + 180.0), point.z)
		ring.rotation_degrees.y = randf_range(-40.0, 40.0)
		ring.rotation_degrees.x = randf_range(-16.0, 16.0)
		rings.append(ring)
	Global.rings_total = rings.size()


func _build_drones() -> void:
	var placements := [
		Vector3(300, 690, 3900),
		Vector3(-300, 760, 2700),
		Vector3(-800, 900, 1500),
		Vector3(900, 1050, 400),
		Vector3(1400, 780, -900),
		Vector3(200, 560, -2100),
		Vector3(-1200, 620, -1900),
		Vector3(-1800, 820, -400),
		Vector3(-900, 1000, 900),
		Vector3(0, 1300, 300),
		Vector3(2300, 900, 1800),
		Vector3(-2600, 1000, -3000),
	]
	for position: Vector3 in placements:
		var drone: StaticBody3D = DRONE.new()
		drone.position = Vector3(position.x, maxf(position.y, terrain.sample_height(position.x, position.z) + 160.0), position.z)
		drone.destroyed.connect(_on_drone_destroyed)
		add_child(drone)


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
	if ocean:
		ocean.set("jet", jet)


func _build_enemy() -> void:
	enemy = JET.instantiate()
	enemy.name = "Opponent"
	enemy.configure_enemy(Global.enemy_difficulty, Global.enemy_aircraft, terrain)
	enemy.cloud_volume = clouds
	enemy.position = Vector3(1050.0, 930.0, 2450.0)
	enemy.basis = Basis.looking_at(SPAWN - enemy.position)
	enemy.crashed.connect(_on_enemy_crashed)
	add_child(enemy)
	jet.targeting.track(enemy)
	var level: String = ENEMY_PILOT.Difficulty.keys()[Global.enemy_difficulty]
	hud.show_message("FREE FLIGHT\n%s  //  %s INBOUND" % [level, enemy.aircraft_spec.short_name], 4.0)


func _on_enemy_crashed(_position: Vector3, _impact: float) -> void:
	if enemy.health == 0:
		Global.score += 500
		hud.show_message("BANDIT DOWN  +500", 3.0)
	else:
		hud.show_message("BANDIT CRASHED", 3.0)
	enemy.queue_free()


func _build_ui() -> void:
	hud = HUD.instantiate()
	hud.set("jet", jet)
	add_child(hud)
	add_child(PAUSE.instantiate())


func _build_audio() -> void:
	_ambience = AudioStreamPlayer.new()
	_ambience.stream = AudioBank.stream("wind")
	_ambience.volume_db = -25.0
	add_child(_ambience)
	_ambience.play()


func _exit_tree() -> void:
	if _ambience:
		_ambience.stop()
		_ambience.stream = null


func _process(_delta: float) -> void:
	if jet == null or not is_instance_valid(jet) or jet.dead:
		return
	for ring in rings:
		if ring.is_passed:
			continue
		# Aperture test in the ring's local frame: fly the disc, not the center.
		var local: Vector3 = ring.global_transform.affine_inverse() * jet.global_position
		var radius: float = ring.get("radius")
		if absf(local.z) < 26.0 and Vector2(local.x, local.y).length() < radius - 1.0:
			ring.mark_passed()
			Global.rings_passed += 1
			Global.score += 250
			AudioBank.play_ui("ring", 0.03, -4.0)
			if Global.rings_passed >= Global.rings_total:
				hud.show_message("ROUTE COMPLETE\nSCORE %05d" % Global.score, 6.0)
			else:
				hud.show_message("GATE %d/%d  +250" % [Global.rings_passed, Global.rings_total], 2.2)


func _on_drone_destroyed(_position: Vector3) -> void:
	Global.score += 100
	hud.show_message("TARGET DESTROYED  +100", 1.6)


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
