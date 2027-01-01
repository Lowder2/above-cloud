extends Node3D
## A free-falling bomb. It has no seeker and no air resistance, so a bomber can work out where it
## lands with fall_time() or impact(). It only hurts hostile ground and naval units.

const EXPLOSION := preload("res://scripts/fx/explosion.gd")
const TARGET := preload("res://scripts/weapons/target.gd")
const GRAVITY := 9.81
const BLAST_RADIUS := 40.0 # From the hull of a unit.
const DAMAGE := Vector2(8.0, 1.5) # Beside the hull and at the edge of the blast.
const BLAST_SIZE := 2.6
const MAX_FULL_BLASTS := 7 # Further ones of the same carpet are drawn by the GPU alone.
const FULL_BLAST_RANGE := 5000.0
const WHISTLE := 2.6 # Seconds from the start of the sound to the ground.

static var _mesh: ArrayMesh
static var _paint: StandardMaterial3D

var velocity := Vector3.ZERO
var target_group: StringName
var battle: Node3D
var whistles := false # One in a few is enough.


func _ready() -> void:
	if _mesh == null:
		_build_mesh()
	var body := MeshInstance3D.new()
	body.mesh = _mesh
	body.material_override = _paint
	add_child(body)
	add_to_group("bombs")


## Seconds to fall from this height above the ground.
static func fall_time(height: float, climb := 0.0) -> float:
	return (climb + sqrt(climb * climb + 2.0 * GRAVITY * maxf(height, 0.0))) / GRAVITY


## Where one dropped here and now would land.
static func impact(terrain: Node3D, from: Vector3, motion: Vector3) -> Vector3:
	var above := from
	for step in range(1, 121):
		var time := step * 0.25
		var at := from + motion * time + Vector3.DOWN * 0.5 * GRAVITY * time * time
		var ground: float = maxf(terrain.surface_height(at.x, at.z), 0.0)
		if at.y <= ground:
			at = above.lerp(at, clampf((above.y - ground) / maxf(above.y - at.y, 0.01), 0.0, 1.0))
			return Vector3(at.x, ground, at.z)
		above = at
	return above


func _physics_process(delta: float) -> void:
	position += velocity * delta + Vector3.DOWN * 0.5 * GRAVITY * delta * delta
	velocity += Vector3.DOWN * GRAVITY * delta
	look_at(global_position + velocity, Vector3.UP if absf(velocity.normalized().y) < 0.98 else Vector3.BACK)
	var ground: float = maxf(battle.terrain.surface_height(global_position.x, global_position.z), 0.0)
	if whistles and global_position.y - ground < -velocity.y * WHISTLE:
		whistles = false
		AudioBank.play_at("bomb_fall", global_position, 110.0, -2.0, self)
	if global_position.y <= ground:
		global_position.y = ground
		_burst(ground > 0.0)


func _burst(on_land: bool) -> void:
	queue_free()
	for unit in get_tree().get_nodes_in_group(target_group):
		if unit.is_aircraft or not unit.alive or not unit.is_in_group("surface"):
			continue
		var gap: float = TARGET.hull_point(unit, global_position, global_position).distance_to(global_position) - unit.hit_radius
		if gap < BLAST_RADIUS:
			unit.take_damage(lerpf(DAMAGE.x, DAMAGE.y, maxf(gap, 0.0) / BLAST_RADIUS), true)
	var camera := get_viewport().get_camera_3d()
	if camera == null or EXPLOSION._active >= MAX_FULL_BLASTS or camera.global_position.distance_to(global_position) > FULL_BLAST_RANGE:
		battle.draw_blast(global_position + Vector3.UP * 6.0, BLAST_SIZE)
		AudioBank.play_at("ground_impact" if on_land else "water_impact", global_position, 300.0, 3.0)
		return
	var boom := EXPLOSION.new()
	boom.surface = EXPLOSION.Surface.GROUND if on_land else EXPLOSION.Surface.WATER
	boom.blast_scale = BLAST_SIZE
	boom.position = global_position
	get_tree().current_scene.add_child(boom)


static func _build_mesh() -> void:
	_paint = StandardMaterial3D.new()
	_paint.albedo_color = Color(0.13, 0.145, 0.10)
	_paint.roughness = 0.7
	_mesh = ArrayMesh.new()
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hull := CapsuleMesh.new()
	hull.radius = 0.24
	hull.height = 1.7
	hull.radial_segments = 10
	hull.rings = 3
	builder.append_from(hull, 0, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO))
	for turn in 2:
		var fin := BoxMesh.new()
		fin.size = Vector3(0.62, 0.03, 0.45)
		builder.append_from(fin, 0, Transform3D(Basis(Vector3.BACK, PI * 0.25 + PI * 0.5 * turn), Vector3(0.0, 0.0, 0.95)))
	builder.commit(_mesh)
