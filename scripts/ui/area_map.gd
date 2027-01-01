extends Control
## A large map of the whole flight area in the middle of the view, north up. It shows every jet
## and unit wherever it is, while the game goes on. The HUD draws its warnings over it.
## The squares and their names come from stage.gd.

const SIDE := 760.0
const SPARE := 1.09 # Leaves room for the captions around the flight area.
const RATE := 10.0 # Updates per second of everything that moves.
const GROUP := 14.0 # Pixels. Jets of one side this close together count as one group.
const MAX_COUNTED := 200 # With more on the map the numbers would only cover each other.

var hud: CanvasLayer
## Draws something of its own under the marks, such as the sectors of Endless Warfare. It is called
## with the control to draw on.
var underlay := Callable()
## Metres from one side of the map to the other, to show only the middle. 0 shows everything.
var width := 0.0
var _land := ColorRect.new()
var _grid := Control.new()
var _marks := Control.new()
var _wait := 0.0


func _ready() -> void:
	set_anchors_preset(PRESET_CENTER)
	offset_left = -SIDE * 0.5
	offset_right = SIDE * 0.5
	offset_top = -SIDE * 0.5
	offset_bottom = SIDE * 0.5
	show_behind_parent = true
	for part: Control in [self, _land, _grid, _marks]:
		part.mouse_filter = MOUSE_FILTER_IGNORE
	for part: Control in [_land, _grid, _marks]:
		part.set_anchors_preset(PRESET_FULL_RECT)
		add_child(part)
	_marks.clip_contents = true
	_grid.clip_contents = true
	_marks.draw.connect(_draw_marks)
	_grid.draw.connect(_draw_grid)
	hide()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("area_map") and not hud.jet.dead and not hud.jet.autopilot:
		if visible:
			hide()
		else:
			_open()
		AudioBank.play_ui("click", 0.04, -6.0)
		get_viewport().set_input_as_handled()


func _open() -> void:
	if _land.material == null:
		var stage: Resource = hud.jet.stage
		var terrain: Node3D = hud.jet.battle.terrain
		var material := ShaderMaterial.new()
		material.shader = preload("res://shaders/area_map.gdshader")
		terrain.share_heights(material)
		material.set_shader_parameter("span", _span())
		material.set_shader_parameter("limit", stage.half_width)
		material.set_shader_parameter("pixels", SIDE)
		material.set_shader_parameter("top", maxf(terrain.summit, 100.0))
		_land.material = material
	_wait = 0.0
	show()


func _process(delta: float) -> void:
	if not visible:
		return
	if hud.jet.dead or hud.jet.autopilot:
		hide()
		return
	_wait -= delta
	if _wait <= 0.0:
		_wait = 1.0 / RATE
		_marks.queue_redraw()


## Metres from one side to the other.
func _span() -> float:
	return width if width > 0.0 else hud.jet.stage.half_width * 2.0 * SPARE


## Turns a place in the world, seen from above, into one on the map.
func to_map() -> Transform2D:
	return Transform2D(0.0, Vector2.ONE * SIDE / _span(), 0.0, Vector2.ONE * SIDE * 0.5)


## Everything to show, as [position on the map, direction it points in, color, unit].
func contacts() -> Array:
	var found := []
	var place := to_map()
	for group: Array in [[&"allies", hud.CYAN], [&"targets", hud.RED]]:
		for unit: Node3D in get_tree().get_nodes_in_group(group[0]):
			if unit.get("alive") == false or unit.is_queued_for_deletion():
				continue
			if unit.get("massed") == true: # Shown by the group.
				continue
			var at: Vector3 = unit.current_position()
			var nose := -unit.global_basis.z
			var color: Color = group[1] if unit.needs_lock or group[0] == &"allies" else hud.AMBER
			found.append([place * Vector2(at.x, at.z), Vector2(nose.x, nose.z).normalized(), color, unit])
	return found


## Jets that fly together, as [position, number, color]. Single ones are left out.
func groups(shown: Array) -> Array:
	var found := []
	if shown.size() > MAX_COUNTED:
		return found
	for contact: Array in shown:
		var joined := false
		for group: Array in found:
			if group[2] == contact[2] and group[0].distance_to(contact[0]) < GROUP:
				group[1] += 1
				joined = true
				break
		if not joined:
			found.append([contact[0], 1, contact[2]])
	return found.filter(func(group): return group[1] > 1)


## Where a square lies on the map.
func sector_rect(cell: Vector2i) -> Rect2:
	var stage: Resource = hud.jet.stage
	var corner: Vector2 = Vector2(cell) * stage.sector_size() - Vector2.ONE * stage.half_width
	return to_map() * Rect2(corner, Vector2.ONE * stage.sector_size())


## The part that never changes. Godot keeps it after the first time.
func _draw_grid() -> void:
	var stage: Resource = hud.jet.stage
	var area := sector_rect(Vector2i.ZERO).merge(sector_rect(Vector2i.ONE * (stage.SECTORS - 1)))
	for i in stage.SECTORS + 1:
		var at: float = area.size.x * i / stage.SECTORS
		_grid.draw_line(area.position + Vector2(at, 0.0), area.position + Vector2(at, area.size.y), Color(hud.GREEN, 0.22), 1.0)
		_grid.draw_line(area.position + Vector2(0.0, at), area.position + Vector2(area.size.x, at), Color(hud.GREEN, 0.22), 1.0)
	for i in stage.SECTORS * stage.SECTORS:
		var cell := Vector2i(i % stage.SECTORS, i / stage.SECTORS)
		var square := sector_rect(cell)
		var middle: Vector3 = Vector3(cell.x + 0.5, 0.0, cell.y + 0.5) * stage.sector_size() - Vector3(stage.half_width, 0.0, stage.half_width)
		_grid.draw_string(hud.font, Vector2(square.position.x, square.get_center().y + 10.0), stage.sector(middle), HORIZONTAL_ALIGNMENT_CENTER, square.size.x, 28, Color(hud.WHITE, 0.2))
	_grid.draw_rect(Rect2(Vector2.ZERO, Vector2.ONE * SIDE).grow(-1.0), hud.GREEN, false, 2.0)
	_grid.draw_rect(area, Color(hud.AMBER, 0.7), false, 1.6)
	hud._text(Vector2(0.0, 22.0), "N", 18, hud.GREEN, HORIZONTAL_ALIGNMENT_CENTER, SIDE, _grid)
	hud._text(Vector2(12.0, 22.0), "AREA MAP", 16, hud.GREEN, HORIZONTAL_ALIGNMENT_LEFT, -1.0, _grid)
	hud._text(Vector2(0.0, 22.0), "SQUARE %s KM" % String.num(stage.sector_size() * 0.001, 1).trim_suffix(".0"), 14, hud.GREEN, HORIZONTAL_ALIGNMENT_RIGHT, SIDE - 12.0, _grid)


func _draw_marks() -> void:
	var jet: CharacterBody3D = hud.jet
	var place := to_map()
	if jet.stage.sector(jet.global_position):
		_marks.draw_rect(sector_rect(jet.stage.sector_cell(jet.global_position)), Color(hud.WHITE, 0.09))

	if underlay.is_valid():
		underlay.call(_marks)

	var fills := PackedVector2Array()
	var colors := PackedColorArray()
	var tracked: Node3D = jet.targeting.tracked
	var ring := Vector2.INF
	var hostiles := 0
	var allies := 0
	var shown := contacts()
	for contact: Array in shown:
		var at: Vector2 = contact[0]
		var unit: Node3D = contact[3]
		var ahead: Vector2 = contact[1]
		if unit.is_in_group("allies"):
			allies += 1
		else:
			hostiles += 1
		if unit.is_aircraft:
			_triangle(fills, colors, at, ahead, 6.5, contact[2])
		else:
			_square(fills, colors, at, 3.5, contact[2])
		if is_same(unit, tracked):
			ring = at
	if not fills.is_empty():
		RenderingServer.canvas_item_add_triangle_array(_marks.get_canvas_item(), PackedInt32Array(range(fills.size())), fills, colors)
	for group: Array in groups(shown):
		hud._text(group[0] + Vector2(10.0, -5.0), str(group[1]), 13, group[2], HORIZONTAL_ALIGNMENT_LEFT, -1.0, _marks)
	if ring != Vector2.INF:
		_marks.draw_arc(ring, 10.0, 0.0, TAU, 24, hud.WHITE, 1.6, true)
	if hud.waypoint != null:
		var at: Vector2 = place * Vector2(hud.waypoint.x, hud.waypoint.z)
		_marks.draw_polyline([at + Vector2(0, -8), at + Vector2(8, 0), at + Vector2(0, 8), at + Vector2(-8, 0), at + Vector2(0, -8)], hud.AMBER, 2.0, true)

	# The player last, on top of everything.
	var here: Vector2 = place * Vector2(jet.global_position.x, jet.global_position.z)
	var nose: Vector3 = -jet.global_basis.z
	var course := Vector2(nose.x, nose.z).normalized()
	_marks.draw_line(here, here + course * 34.0, Color(hud.WHITE, 0.6), 1.4, true)
	var own := PackedVector2Array()
	_triangle(own, PackedColorArray(), here, course, 12.0, hud.INK)
	_marks.draw_colored_polygon(own, hud.INK)
	own.clear()
	_triangle(own, PackedColorArray(), here, course, 9.0, hud.WHITE)
	_marks.draw_colored_polygon(own, hud.WHITE)

	hud._text(Vector2(12.0, SIDE - 12.0), "HOSTILES %d" % hostiles, 14, hud.RED, HORIZONTAL_ALIGNMENT_LEFT, -1.0, _marks)
	hud._text(Vector2(0.0, SIDE - 12.0), "ALLIES %d" % allies, 14, hud.CYAN, HORIZONTAL_ALIGNMENT_RIGHT, SIDE - 12.0, _marks)


func _triangle(points: PackedVector2Array, colors: PackedColorArray, at: Vector2, ahead: Vector2, length: float, color: Color) -> void:
	var wing := ahead.orthogonal() * length * 0.62
	for corner: Vector2 in [at + ahead * length, at - ahead * length * 0.75 + wing, at - ahead * length * 0.75 - wing]:
		points.append(corner)
		colors.append(color)


func _square(points: PackedVector2Array, colors: PackedColorArray, at: Vector2, half: float, color: Color) -> void:
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		points.append(at + corner * half)
		colors.append(color)
