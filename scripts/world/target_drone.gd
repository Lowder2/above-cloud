extends StaticBody3D
## Hovering practice target balloon. Gently bobs and turns in the wind and
## bursts in an explosion when destroyed.

signal destroyed(position: Vector3)

const EXPLOSION := preload("res://scripts/fx/explosion.gd")

@export var max_health := 3
@export var bob_amplitude := 5.0
@export var bob_speed := 0.55

# What target.gd asks for.
const is_aircraft := false
const needs_lock := false
const hit_radius := 10.5
const half_length := 0.0
const invulnerable := 0.0
const velocity := Vector3.ZERO

var alive := true
var dead: bool:
	get: return not alive
var health := 3.0
var _phase := 0.0
var _base_position := Vector3.ZERO
var _body: Node3D
var _beacon_material: StandardMaterial3D
var _envelope_material: StandardMaterial3D


func _ready() -> void:
	collision_layer = 8
	collision_mask = 0
	add_to_group("targets")
	health = max_health
	_phase = randf() * TAU
	_base_position = global_position

	var collision := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 4.2
	collision.shape = shape
	collision.position = Vector3(0.0, 1.4, 0.0)
	add_child(collision)

	_body = Node3D.new()
	add_child(_body)

	# Main target balloon envelope (high-visibility orange-red matte fabric).
	_envelope_material = StandardMaterial3D.new()
	_envelope_material.albedo_color = Color(0.90, 0.24, 0.14)
	_envelope_material.roughness = 0.85
	_envelope_material.metallic = 0.05

	var white_band_mat := StandardMaterial3D.new()
	white_band_mat.albedo_color = Color(0.92, 0.90, 0.86)
	white_band_mat.roughness = 0.85
	white_band_mat.metallic = 0.05

	var envelope := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 3.6
	sphere.height = 8.4
	sphere.radial_segments = 24
	sphere.rings = 14
	envelope.mesh = sphere
	envelope.scale = Vector3(1.0, 1.15, 1.0)
	envelope.position = Vector3(0.0, 1.8, 0.0)
	envelope.material_override = _envelope_material
	_body.add_child(envelope)

	# White equatorial stripe band for crisp target contrast against sky and sea.
	var band := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 3.66
	cyl.bottom_radius = 3.66
	cyl.height = 1.5
	cyl.radial_segments = 24
	band.mesh = cyl
	band.position = Vector3(0.0, 1.8, 0.0)
	band.material_override = white_band_mat
	_body.add_child(band)

	# Three small stabilizer fins around the lower neck (barrage/weather balloon silhouette).
	var fin_mesh := BoxMesh.new()
	fin_mesh.size = Vector3(0.22, 1.8, 1.6)
	for i in 3:
		var angle := TAU * float(i) / 3.0
		var fin := MeshInstance3D.new()
		fin.mesh = fin_mesh
		fin.position = Vector3(sin(angle) * 2.3, -1.3, cos(angle) * 2.3)
		fin.rotation_degrees = Vector3(-18.0, rad_to_deg(angle), 0.0)
		fin.material_override = white_band_mat
		_body.add_child(fin)

	# Tether cords leading down to the instrument gondola basket.
	var rope_mat := StandardMaterial3D.new()
	rope_mat.albedo_color = Color(0.16, 0.16, 0.17)
	rope_mat.roughness = 0.9
	var rope_mesh := CylinderMesh.new()
	rope_mesh.top_radius = 0.045
	rope_mesh.bottom_radius = 0.045
	rope_mesh.height = 2.6
	rope_mesh.radial_segments = 6
	for side in [-1.0, 1.0]:
		var rope := MeshInstance3D.new()
		rope.mesh = rope_mesh
		rope.position = Vector3(side * 0.55, -3.1, 0.0)
		rope.rotation_degrees.z = side * -12.0
		rope.material_override = rope_mat
		_body.add_child(rope)

	var gondola := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(1.15, 0.85, 1.15)
	gondola.mesh = box
	gondola.position = Vector3(0.0, -4.4, 0.0)
	gondola.material_override = rope_mat
	_body.add_child(gondola)

	# Pulsing amber beacon underneath so the balloon reads clearly at long range.
	_beacon_material = StandardMaterial3D.new()
	_beacon_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beacon_material.albedo_color = Color(1.0, 0.65, 0.2)
	_beacon_material.emission_enabled = true
	_beacon_material.emission = Color(1.0, 0.5, 0.1)
	_beacon_material.emission_energy_multiplier = 2.8
	var beacon := MeshInstance3D.new()
	var beacon_sphere := SphereMesh.new()
	beacon_sphere.radius = 0.35
	beacon_sphere.height = 0.7
	beacon.mesh = beacon_sphere
	beacon.position = Vector3(0.0, -5.05, 0.0)
	beacon.material_override = _beacon_material
	beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_body.add_child(beacon)

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.58, 0.22)
	light.light_energy = 1.6
	light.omni_range = 14.0
	light.position = Vector3(0.0, -5.05, 0.0)
	add_child(light)


func _physics_process(delta: float) -> void:
	if not alive:
		return
	_phase += delta * bob_speed
	global_position = _base_position + Vector3(0.0, sin(_phase) * bob_amplitude, 0.0)
	_body.rotate_y(delta * 0.22)
	_body.rotation.z = sin(_phase * 0.7) * 0.045
	_beacon_material.emission_energy_multiplier = 2.2 + sin(_phase * 4.2) * 1.1


func current_position() -> Vector3:
	return global_position


func aim_point() -> Vector3:
	return global_position


func take_damage(amount: float, missile_hit := false) -> bool:
	if not alive or amount <= 0:
		return false
	health -= amount
	_envelope_material.albedo_color = Color(1.0, 0.88, 0.62)
	var tween := create_tween()
	tween.tween_property(_envelope_material, "albedo_color", Color(0.90, 0.24, 0.14), 0.18)
	if health <= 0:
		_die(missile_hit)
	return true


func _die(missile_hit: bool) -> void:
	alive = false
	set_physics_process(false)
	if not missile_hit:
		var boom := EXPLOSION.new()
		boom.blast_scale = 1.55
		boom.position = global_position + Vector3(0.0, 1.4, 0.0)
		get_tree().current_scene.add_child(boom)
		AudioBank.play_ui("hit", 0.1, -6.0)
	destroyed.emit(global_position)
	queue_free()
