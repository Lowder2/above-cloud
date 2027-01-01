extends "res://scripts/world/flight_world.gd"
## Solo flight practice with a gate route and stationary targets.

const DRONE := preload("res://scripts/world/target_drone.gd")
const RING := preload("res://scripts/world/ring_gate.gd")

## On wide maps the course is this much longer, measured from where the player starts.
const WIDE_COURSE := 2.5

var rings: Array[Node3D] = []


func _ready() -> void:
	_use_battleground(Settings.battlegrounds.free_flight)
	super()


func _start_mode() -> void:
	_build_route()
	_build_drones()
	_update_gate_status()
	hud.show_message("FREE FLIGHT\nNO HOSTILES - PRACTICE ROUTE MARKED", 5.5)


func _build_route() -> void:
	var gate_material := ShaderMaterial.new()
	gate_material.shader = preload("res://shaders/gate.gdshader")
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
	for spot: Vector3 in route:
		var point := _stretched(spot)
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


func _stretched(spot: Vector3) -> Vector3:
	if not stage.wide:
		return spot
	return Vector3(spot.x * WIDE_COURSE, spot.y, stage.spawn.z + (spot.z - stage.spawn.z) * WIDE_COURSE)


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
	for spot: Vector3 in placements:
		var position := _stretched(spot)
		var drone: StaticBody3D = DRONE.new()
		drone.position = Vector3(position.x, maxf(position.y, terrain.sample_height(position.x, position.z) + 160.0), position.z)
		drone.destroyed.connect(_on_drone_destroyed.bind(drone))
		add_child(drone)


func _process(_delta: float) -> void:
	if jet.dead:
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
			_update_gate_status()
			AudioBank.play_ui("ring", 0.03, -4.0)
			if Global.rings_passed >= Global.rings_total:
				hud.show_message("ROUTE COMPLETE\nSCORE %05d" % Global.score, 6.0)
			else:
				hud.show_message("GATE %d/%d  +250" % [Global.rings_passed, Global.rings_total], 2.2)


func _update_gate_status() -> void:
	hud.objective_status = "GATES %d/%d" % [Global.rings_passed, Global.rings_total]


func _on_drone_destroyed(_position: Vector3, drone: StaticBody3D) -> void:
	jet.targeting.on_contact_destroyed(drone)
	Global.score += 100
	hud.show_message("TARGET DESTROYED  +100", 1.6)
