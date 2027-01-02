extends Control
## What the HUD shows on top in Endless Warfare: who holds which sector, where the groups are, and
## who calls for support. It also draws the front on the area map.

const SECTOR_RANGE := 16000.0
const GROUP_RANGE := Vector2(3200.0, 13000.0) # Nearer ones show their units instead.
const MAP_WIDTH := 34000.0 # Metres. The war takes up only the middle of the flight area.
const BAR := Vector2(20.0, 11.0) # Of one sector in the line under the score.
const GUIDE_RANGE := 9000.0 # Of an airport, where the way to the runway shows.
const SIGNS := {"headquarters": "HQ", "base": "B", "factory": "F", "strongpoint": "S", "harbor": "H", "platform": "P"}

var world: Node3D
var hud: CanvasLayer
var _flash := 0.0
var _still := Control.new() # What stays in place, redrawn as often as the radar.
var _still_wait := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	show_behind_parent = true
	_still.set_anchors_preset(PRESET_FULL_RECT)
	_still.mouse_filter = MOUSE_FILTER_IGNORE
	_still.draw.connect(_draw_still)
	add_child(_still)
	hud.area_map.underlay = _draw_map
	hud.area_map.width = MAP_WIDTH


func _process(delta: float) -> void:
	_flash = fmod(_flash + delta, 0.8)
	queue_redraw()
	_still_wait -= delta
	if _still_wait <= 0.0:
		_still_wait = maxf(_still_wait + 1.0 / hud.RADAR_RATE, 0.0)
		_still.queue_redraw()


func _draw() -> void:
	if hud.jet.dead or not world.front.running:
		return
	if not hud.area_map.visible:
		_draw_sectors()
		_draw_groups()
		_draw_guide()


func _draw_still() -> void:
	if hud.jet.dead or not world.front.running:
		return
	_draw_line()
	_draw_calls()
	_draw_landing()


func _tint(hostile: bool) -> Color:
	return hud.RED if hostile else hud.CYAN


## A contested sector blinks.
func _sector_tint(sector: RefCounted) -> Color:
	return hud.AMBER if sector.contested and _flash > 0.4 else _tint(sector.is_enemy)


func _text(at: Vector2, text: String, size: int, color: Color, width := 200.0, on: Control = self) -> void:
	hud._text(at - Vector2(width * 0.5, 0.0), text, size, color, HORIZONTAL_ALIGNMENT_CENTER, width, on)


# --- In the view ---

func _draw_sectors() -> void:
	for sector: RefCounted in world.front.sectors:
		var at: Vector3 = sector.position + Vector3.UP * 130.0
		var distance: float = hud.jet.global_position.distance_to(at)
		if distance > SECTOR_RANGE or not hud._in_view(at, size):
			continue
		var pos: Vector2 = hud.camera.unproject_position(at)
		var fade := 1.0 - smoothstep(SECTOR_RANGE * 0.7, SECTOR_RANGE, distance)
		var color := Color(_sector_tint(sector), 0.95 * fade)
		_symbol(self, pos, sector, color, 1.0)
		_text(pos + Vector2(0.0, -19.0), sector.title, 13, color)
		_text(pos + Vector2(0.0, 27.0), "%.1f km" % (distance * 0.001), 11, color)


## A hexagon with the letter of its kind, and a ring that closes while the other side takes it.
func _symbol(on: Control, at: Vector2, sector: RefCounted, color: Color, scale_by: float) -> void:
	var corners := PackedVector2Array()
	for i in 7:
		corners.append(at + Vector2.from_angle(i * TAU / 6.0) * 13.0 * scale_by)
	on.draw_colored_polygon(corners.slice(0, 6), Color(hud.INK, 0.55 * color.a))
	on.draw_polyline(corners, color, 1.8, true)
	_text(at + Vector2(0.0, 5.0 * scale_by), SIGNS[sector.kind], int(14 * scale_by), color, 40.0, on)
	if sector.progress > 0.0:
		on.draw_arc(at, 18.0 * scale_by, -PI * 0.5, -PI * 0.5 + TAU * sector.progress, 32, _tint(not sector.is_enemy), 3.0, true)


func _draw_groups() -> void:
	var farthest := (GROUP_RANGE.y + 300.0) ** 2
	for group: RefCounted in world.front.groups:
		if group.fixed or group.is_lost() or group.center.distance_squared_to(hud.jet.global_position) > farthest:
			continue
		var at: Vector3 = group.current_center() + Vector3.UP * 30.0
		var distance: float = hud.jet.global_position.distance_to(at)
		if distance < GROUP_RANGE.x or distance > GROUP_RANGE.y or not hud._in_view(at, size):
			continue
		var fade := 1.0 - smoothstep(GROUP_RANGE.y * 0.6, GROUP_RANGE.y, distance)
		_group_symbol(self, hud.camera.unproject_position(at), group, Color(_tint(group.is_enemy), 0.8 * fade))


## The frame of a map symbol. Inside is an oval for tanks, a cross for infantry, a dot for
## artillery and waves for ships. A line below means that it is dug in.
func _group_symbol(on: Control, at: Vector2, group: RefCounted, color: Color) -> void:
	var box := Rect2(at - Vector2(9.0, 6.0), Vector2(18.0, 12.0))
	on.draw_rect(box, Color(hud.INK, 0.6 * color.a))
	on.draw_rect(box, color, false, 1.4)
	match group.kind:
		"armor":
			on.draw_arc(at, 3.6, 0.0, TAU, 12, color, 1.3)
		"infantry":
			on.draw_line(box.position, box.end, color, 1.1)
			on.draw_line(Vector2(box.position.x, box.end.y), Vector2(box.end.x, box.position.y), color, 1.1)
		"artillery":
			on.draw_circle(at, 2.6, color)
		"flotilla":
			on.draw_polyline([at + Vector2(-6, 1), at + Vector2(-3, -2), at + Vector2(0, 1), at + Vector2(3, -2), at + Vector2(6, 1)], color, 1.3)
	if group.is_dug_in():
		on.draw_line(at + Vector2(-9.0, 9.5), at + Vector2(9.0, 9.5), color, 2.0)


# --- Landing ---

## The runway, and a row of marks that lead down to it.
func _draw_guide() -> void:
	var landing: Node = world.landing
	if not landing.is_landing() or hud.jet.global_position.distance_to(landing.airport.global_position) > GUIDE_RANGE:
		return
	var outline: PackedVector3Array = landing.runway_outline()
	for i in outline.size() - 1:
		if not hud.camera.is_position_behind(outline[i]) and not hud.camera.is_position_behind(outline[i + 1]):
			draw_line(hud.camera.unproject_position(outline[i]), hud.camera.unproject_position(outline[i + 1]), Color(hud.CYAN, 0.9), 2.0, true)
	if landing.state != landing.State.CLEARED:
		return
	for point: Vector3 in landing.glide_path():
		var distance: float = hud.jet.global_position.distance_to(point)
		if hud._in_view(point, size) and distance > 120.0:
			var half := clampf(9000.0 / distance, 4.0, 30.0)
			draw_rect(Rect2(hud.camera.unproject_position(point) - Vector2(half, half * 0.7), Vector2(half * 2.0, half * 1.4)), Color(hud.CYAN, 0.75), false, 1.6)


## What is left to do, one line at a time.
func _draw_landing() -> void:
	var landing: Node = world.landing
	var key := "D-PAD UP" if Settings.active_pad >= 0 else "H"
	match landing.state:
		landing.State.NONE:
			if landing.hint:
				_tell(landing.hint, 15, Color(hud.WHITE, 0.72))
			return
		landing.State.WAITING:
			_tell("RUNWAY IN USE, STAND BY", 17, hud.AMBER)
		landing.State.CLEARED:
			var refusal: String = landing.gear_refusal()
			var line: String = "GEAR DOWN, TOUCH DOWN ON RUNWAY %d" % (landing.runway + 1)
			if not hud.jet.gear_down:
				line = "%s   GEAR DOWN" % key if refusal.is_empty() else "CLEARED, FLY TO THE AIRFIELD" if refusal.ends_with("AIRFIELD") else "SLOW DOWN TO 800 KM/H FOR THE GEAR"
			_tell(line, 17, hud.CYAN)
		landing.State.READY:
			_tell("%s   THROTTLE UP, THEN PULL" % ("RT" if Settings.active_pad >= 0 else "SHIFT"), 17, hud.CYAN)


## One line on a dark strip, below the jet and above the subtitles.
func _tell(line: String, height: int, color: Color) -> void:
	var at := Vector2(size.x * 0.5, size.y - 150.0)
	var wide: float = hud.font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, height).x + 36.0
	_still.draw_rect(Rect2(at - Vector2(wide * 0.5, height + 7.0), Vector2(wide, height + 19.0)), Color(hud.INK, 0.6 * color.a))
	_text(at, line, height, color, wide, _still)


# --- At the side ---

## All sectors in a row, from the own headquarters to the enemy's.
func _draw_line() -> void:
	var home: Vector2 = world.front.headquarters(false).at
	var sectors: Array = world.front.sectors.duplicate()
	sectors.sort_custom(func(a, b): return (not a.is_enemy and b.is_enemy) or (a.is_enemy == b.is_enemy and a.at.distance_squared_to(home) < b.at.distance_squared_to(home)))
	var at: Vector2 = hud.MARGIN + Vector2(0.0, 64.0)
	for sector: RefCounted in sectors:
		var box := Rect2(at, BAR)
		_still.draw_rect(box.grow(1.5), Color(hud.INK, 0.8))
		_still.draw_rect(box, Color(_sector_tint(sector), 0.85))
		if sector.progress > 0.0:
			_still.draw_rect(Rect2(box.position, Vector2(BAR.x * sector.progress, BAR.y)), _tint(not sector.is_enemy))
		at.x += BAR.x + 5.0


func _draw_calls() -> void:
	var support: RefCounted = world.support
	var at: Vector2 = hud.MARGIN + Vector2(0.0, 104.0)
	if support.calls.is_empty():
		return
	var key := "MAP + Y" if Settings.active_pad >= 0 else "T"
	hud._text(at, "CALLS FOR SUPPORT" + ("   %s  NEXT" % key if support.calls.size() > 1 else ""), 14, hud.DIM, HORIZONTAL_ALIGNMENT_LEFT, -1.0, _still)
	for call: RefCounted in support.calls:
		at.y += 24.0
		var chosen: bool = call == support.selected
		var color: Color = hud.AMBER if chosen else Color(hud.GREEN, 0.75)
		if chosen:
			_still.draw_colored_polygon([at + Vector2(0.0, -12.0), at + Vector2(9.0, -6.0), at + Vector2(0.0, 0.0)], color)
		var place: float = hud.jet.global_position.distance_to(call.at)
		hud._text(at + Vector2(16.0, 0.0), "%s  %s" % [call.title, call.caller], 16, color, HORIZONTAL_ALIGNMENT_LEFT, -1.0, _still)
		hud._text(at, "%.1f km" % (place * 0.001), 16, color, HORIZONTAL_ALIGNMENT_RIGHT, 304.0, _still)


# --- On the area map ---

func _draw_map(on: Control) -> void:
	var front: Node3D = world.front
	if not front.running:
		return
	var place: Transform2D = hud.area_map.to_map()
	for sector: RefCounted in front.sectors:
		for other: RefCounted in sector.links:
			if sector.get_instance_id() < other.get_instance_id():
				var color: Color = _tint(sector.is_enemy) if sector.is_enemy == other.is_enemy else hud.AMBER
				on.draw_line(place * sector.at, place * other.at, Color(color, 0.45), 1.6, true)
	for naval: bool in [false, true]:
		var target: RefCounted = front.commanders[false].focus.get(naval)
		if target:
			on.draw_arc(place * target.at, 21.0, 0.0, TAU, 32, Color(hud.CYAN, 0.8), 1.4, true)
	for airport: Node3D in front.airports:
		_draw_airport(on, place, airport)
	for sector: RefCounted in front.sectors:
		var at: Vector2 = place * sector.at
		_symbol(on, at, sector, _sector_tint(sector), 0.9)
		_text(at + Vector2(0.0, -16.0), sector.title, 11, Color(hud.WHITE, 0.8), 120.0, on)
	for group: RefCounted in front.groups:
		if not group.fixed and not group.is_lost():
			_group_symbol(on, place * group.place_2d(), group, _tint(group.is_enemy))
	for call: RefCounted in world.support.calls:
		on.draw_arc(place * Vector2(call.at.x, call.at.z), 15.0 + _flash * 10.0, 0.0, TAU, 24, Color(hud.AMBER, 1.0 - _flash), 2.0, true)


## One stroke for each runway.
func _draw_airport(on: Control, place: Transform2D, airport: Node3D) -> void:
	var color := Color(_tint(airport.is_enemy), 0.95 if airport.is_open() else 0.4)
	for i: int in airport.runways:
		var x: float = (i - (airport.runways - 1) * 0.5) * 330.0 # Wider apart than they are, to tell them apart.
		var ends := PackedVector2Array()
		for z: float in [-1200.0, 1200.0]:
			var point: Vector3 = airport.to_global(Vector3(x, 0.0, z))
			ends.append(place * Vector2(point.x, point.z))
		on.draw_line(ends[0], ends[1], color, 2.0, true)
