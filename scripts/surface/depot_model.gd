extends Node3D
## A supply depot made of simple shapes, until there is a model for it. The origin is on
## the ground in the middle.

const WALL := Color(0.52, 0.51, 0.46)
const ROOF := Color(0.27, 0.31, 0.32)
const CONCRETE := Color(0.42, 0.42, 0.40)
const DARK := Color(0.10, 0.11, 0.12)
const TANK := Color(0.72, 0.72, 0.68)


func _ready() -> void:
	# The foundation reaches well below, so it also fits on a slope.
	_box(Vector3(26, 8, 46), Vector3(0, -3.7, 0), CONCRETE)
	# Two halls with pitched roofs.
	for z in [-11.0, 10.0]:
		_box(Vector3(15, 6.5, 19), Vector3(-3.5, 3.4, z), WALL)
		var roof := PrismMesh.new()
		roof.size = Vector3(16.4, 3.4, 20.2)
		_part(roof, Vector3(-3.5, 8.35, z), ROOF)
		for x in [-7.5, 0.5]:
			_box(Vector3(5.5, 4.6, 0.3), Vector3(x, 2.6, z - 9.55), DARK)
	# Fuel tanks and an office beside them.
	for z in [-13.0, -5.5]:
		var tank := CylinderMesh.new()
		tank.top_radius = 3.0
		tank.bottom_radius = 3.0
		tank.height = 6.4
		tank.radial_segments = 20
		_part(tank, Vector3(8.4, 3.5, z), TANK)
	_box(Vector3(6.5, 4.2, 12), Vector3(8.2, 2.4, 9), WALL)
	_box(Vector3(7.1, 0.5, 12.6), Vector3(8.2, 4.7, 9), ROOF)
	_box(Vector3(0.2, 1.2, 9.5), Vector3(11.5, 2.8, 9), DARK)


func _box(size: Vector3, at: Vector3, color: Color) -> void:
	var box := BoxMesh.new()
	box.size = size
	_part(box, at, color)


func _part(shape: Mesh, at: Vector3, color: Color) -> void:
	var part := MeshInstance3D.new()
	part.mesh = shape
	part.position = at
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	part.material_override = material
	add_child(part)
