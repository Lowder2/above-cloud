extends MeshInstance3D
## An unguided rocket. It flies straight and bursts on what it strikes, or beside an aircraft that
## it passes closely.

const TRAIL := preload("res://scripts/fx/missile_trail.gd")
const TARGET := preload("res://scripts/weapons/target.gd")
const FLAME := preload("res://shaders/glow.gdshader")
const FUSE := 7.0 # From the hull of a jet.
const BLAST := 16.0 # From the hull of a ground or naval unit, where it still does half the damage.
const BLAST_SIZE := 0.9

static var _tube: ArrayMesh

var course := Vector3.FORWARD
var speed := 1000.0
var reach := 2400.0
var damage := 1.0
var target_group: StringName
var battle: Node3D
var smokes := false # One in a few is enough.
var _prey: Array = [] # Whatever lay ahead at launch.


func _ready() -> void:
	if _tube == null:
		_build_mesh()
	mesh = _tube
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_to_group("rockets")
	for node in get_tree().get_nodes_in_group(target_group):
		var offset: Vector3 = node.current_position() - global_position
		if node.alive and offset.length() < reach * 1.3 and course.angle_to(offset) < 0.9:
			_prey.append(node)
	if smokes:
		var trail := TRAIL.new()
		trail.source = self
		trail.nozzle_z = 0.9
		trail.lifetime = 1.6
		trail.top_speed = speed
		get_tree().current_scene.add_child(trail)


func _physics_process(delta: float) -> void:
	var from := global_position
	var to := from + course * speed * delta
	reach -= speed * delta
	for node in _prey:
		if not is_instance_valid(node) or not node.alive:
			continue
		var at: Variant = _strike(node, from, to, delta)
		if at != null:
			_burst(at, true)
			return
	var ground: float = maxf(battle.terrain.surface_height(to.x, to.z), 0.0)
	if to.y <= ground:
		_burst(Vector3(to.x, ground, to.z), false)
	elif reach <= 0.0:
		queue_free()
	else:
		global_position = to


## Where it goes off on or beside a target during a step, or null.
func _strike(node: Node3D, from: Vector3, to: Vector3, delta: float) -> Variant:
	if not node.is_aircraft:
		return TARGET.strike_point(node, from, to)
	# The jet moves as well. Measure on a path relative to where it is now.
	var near := Geometry3D.get_closest_point_to_segment(node.current_position(), from + node.velocity * delta, to)
	return near if TARGET.distance_to_jet(node, near) < FUSE else null


func _burst(at: Vector3, struck: bool) -> void:
	queue_free()
	for node in _prey:
		if not is_instance_valid(node) or not node.alive:
			continue
		if node.is_aircraft:
			if TARGET.distance_to_jet(node, at) < FUSE + 1.0:
				node.take_damage(damage, false)
		else:
			var gap: float = TARGET.hull_point(node, at, at).distance_to(at) - node.hit_radius
			if gap < BLAST:
				node.take_damage(damage * lerpf(1.0, 0.5, maxf(gap, 0.0) / BLAST), false)
	battle.draw_blast(at + Vector3.UP, BLAST_SIZE)
	AudioBank.play_at("explosion" if struck else "ground_impact" if at.y > 0.0 else "water_impact", at, 160.0, 0.0)


static func _build_mesh() -> void:
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tube := CylinderMesh.new()
	tube.top_radius = 0.03
	tube.bottom_radius = 0.07
	tube.height = 1.5
	tube.radial_segments = 8
	builder.append_from(tube, 0, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3.ZERO))
	_tube = builder.commit()
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.5, 0.52, 0.5)
	paint.roughness = 0.6
	_tube.surface_set_material(0, paint)
	builder.clear()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	var flame := SphereMesh.new()
	flame.radius = 0.16
	flame.height = 2.6
	flame.radial_segments = 8
	flame.rings = 5
	builder.append_from(flame, 0, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, 0.0, 1.9)))
	builder.commit(_tube)
	var glow := ShaderMaterial.new()
	glow.shader = FLAME
	glow.set_shader_parameter("tint", Color(2.4, 1.4, 0.5, 0.9))
	_tube.surface_set_material(1, glow)
