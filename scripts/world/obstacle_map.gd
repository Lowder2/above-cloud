extends RefCounted
## Footprints of the solid objects placed by hand in a stage, so pilots and distant jets
## can find them without physics. Each collision shape blocks everything from the ground
## up to its own highest point, including the air under a bridge.

const CELL := 250.0
## Pilots treat an object as this much wider, which gives their wings room.
const MARGIN := 50.0

## Top of the tallest object.
var summit := -INF
var _cells := {} # Vector2i to an array of Obstacles.


class Obstacle:
	var top: float
	var outline: PackedVector2Array
	var wide: PackedVector2Array


func add_all(root: Node) -> void:
	for body: StaticBody3D in root.find_children("*", "StaticBody3D", true, false):
		if not body.collision_layer & 1:
			continue
		for shape: CollisionShape3D in body.find_children("*", "CollisionShape3D", true, false):
			if shape.shape and not shape.disabled:
				_add(shape)


func _add(node: CollisionShape3D) -> void:
	var obstacle := Obstacle.new()
	obstacle.top = -INF
	var footprint := PackedVector2Array()
	for corner in _corners(node.shape):
		var point := node.global_transform * corner
		obstacle.top = maxf(obstacle.top, point.y)
		footprint.append(Vector2(point.x, point.z))
	obstacle.outline = Geometry2D.convex_hull(footprint)
	if obstacle.outline.size() < 4: # The hull repeats its first point.
		return
	obstacle.outline.remove_at(obstacle.outline.size() - 1)
	obstacle.wide = Geometry2D.offset_polygon(obstacle.outline, MARGIN, Geometry2D.JOIN_ROUND)[0]
	summit = maxf(summit, obstacle.top)
	var area := Rect2(obstacle.wide[0], Vector2.ZERO)
	for point in obstacle.wide:
		area = area.expand(point)
	var first := _cell(area.position.x, area.position.y)
	var last := _cell(area.end.x, area.end.y)
	for x in range(first.x, last.x + 1):
		for z in range(first.y, last.y + 1):
			_cells.get_or_add(Vector2i(x, z), []).append(obstacle)


static func _corners(shape: Shape3D) -> PackedVector3Array:
	if shape is ConvexPolygonShape3D:
		return shape.points
	if shape is ConcavePolygonShape3D:
		return shape.get_faces()
	var box := shape.get_debug_mesh().get_aabb()
	var corners := PackedVector3Array()
	for i in 8:
		corners.append(box.get_endpoint(i))
	return corners


static func _cell(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / CELL), floori(z / CELL))


## The highest object at a point, or -INF. "wide" includes the margin.
func top_at(x: float, z: float, wide := false) -> float:
	var top := -INF
	var found: Variant = _cells.get(_cell(x, z))
	if found == null:
		return top
	var point := Vector2(x, z)
	for obstacle: Obstacle in found:
		if obstacle.top > top and Geometry2D.is_point_in_polygon(point, obstacle.wide if wide else obstacle.outline):
			top = obstacle.top
	return top


## The highest object along a straight path, with its margin, or -INF.
func top_along(from: Vector3, motion: Vector3) -> float:
	var top := -INF
	# With the margin on both sides, no object is thin enough to fall between two samples.
	var steps := ceili(Vector2(motion.x, motion.z).length() / (MARGIN * 1.5))
	for i in steps + 1:
		var point := from + motion * (float(i) / maxi(steps, 1))
		top = maxf(top, top_at(point.x, point.z, true))
	return top
