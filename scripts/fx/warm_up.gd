extends RefCounted
## Draws every combat effect once in front of the camera, hidden by the loading screen. The
## first missile or explosion would otherwise stop the game while its shaders are prepared.

const BULLET_HOLES := preload("res://scripts/fx/bullet_holes.gd")
const EXPLOSION := preload("res://scripts/fx/explosion.gd")
const SMOKE := preload("res://scripts/fx/smoke_column.gd")
const SPARK := preload("res://scripts/fx/spark.gd")
const EARTH_BURST := preload("res://scripts/fx/earth_burst.gd")
const BOMB := preload("res://scripts/weapons/bomb.gd")
const ROCKET := preload("res://scripts/weapons/rocket.gd")
const TRACER := preload("res://scripts/fx/tracer.gd")
const TRAIL := preload("res://scripts/fx/missile_trail.gd")
const WRECK := preload("res://scripts/fx/aircraft_wreck.gd")
const FLARE := preload("res://scripts/weapons/flare.gd")
const MISSILE := preload("res://scenes/weapons/missile.tscn")
const DISTANCE := 70.0
const FRAMES := 8

static var _done := false # The shaders stay ready for as long as the game runs.


## The world must be paused. Only what is made here moves.
static func run(scene: Node) -> void:
	var camera := scene.get_viewport().get_camera_3d()
	if _done or camera == null:
		return
	_done = true
	var sfx := AudioServer.get_bus_index("SFX")
	var was_mute := AudioServer.is_bus_mute(sfx)
	AudioServer.set_bus_mute(sfx, true)
	var others := scene.get_children()
	var holder := Node3D.new()
	holder.process_mode = Node.PROCESS_MODE_ALWAYS
	scene.add_child(holder)
	holder.global_transform = camera.global_transform.translated_local(Vector3.FORWARD * DISTANCE)

	for surface: EXPLOSION.Surface in EXPLOSION.Surface.values():
		var boom := EXPLOSION.new()
		boom.surface = surface
		boom.missile_hit = true
		boom.blast_scale = 1.6
		holder.add_child(boom)
	var wreck := WRECK.new()
	holder.add_child(wreck)
	wreck.set_physics_process(false)
	var fire := wreck._build_fire()
	wreck.add_child(fire)
	var smoke := TRAIL.new()
	smoke.source = fire
	smoke.kind = TRAIL.Kind.WRECK
	holder.add_child(smoke)
	holder.add_child(SMOKE.new())
	holder.add_child(SPARK.new())
	var holes := BULLET_HOLES.new()
	holder.add_child(holes)
	holes.add(Transform3D.IDENTITY, Vector3(0.0, 0.0, DISTANCE * 0.5), Vector3.BACK, RandomNumberGenerator.new())
	holder.add_child(FLARE.new())
	var missile := MISSILE.instantiate()
	missile.direction = -camera.global_basis.x
	holder.add_child(missile)
	var tracer := TRACER.new()
	holder.add_child(tracer)
	tracer.fly(holder.global_position, camera.global_basis.x, 30.0, 1.0)
	holder.add_child(EARTH_BURST.new())
	var bomb := BOMB.new()
	holder.add_child(bomb)
	bomb.set_physics_process(false)
	var rocket := ROCKET.new()
	holder.add_child(rocket)
	rocket.set_physics_process(false)
	# Some effects put their smoke and sounds beside them in the scene.
	for node in scene.get_children():
		if not others.has(node):
			node.process_mode = Node.PROCESS_MODE_ALWAYS

	for frame in FRAMES:
		await scene.get_tree().process_frame
	for node in scene.get_children():
		if not others.has(node):
			node.queue_free()
	await scene.get_tree().process_frame
	AudioServer.set_bus_mute(sfx, was_mute)
