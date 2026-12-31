extends CanvasLayer
## Helps to place things in a mission. F3 shows where the jet is and which spot the view is
## aimed at. F4 copies both as code. Only debug builds have it, see flight_world.gd.

const REACH := 12000.0
const SLOPE_SPAN := 8.0 # About the length of a vehicle.
const COPIED_TIME := 1.5
const COLOR := Color("ffbf4c")

var world: Node3D
var _label := Label.new()
var _copied := 0.0


func _ready() -> void:
	layer = 32 # Above the pause menu, so numbers can be read and copied while paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()
	set_physics_process(false)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.01, 0.05, 0.05, 0.82)
	style.set_content_margin_all(12.0)
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.position += Vector2(-92.0, 86.0)
	add_child(panel)
	_label.add_theme_font_size_override("font_size", 15)
	_label.add_theme_color_override("font_color", COLOR)
	panel.add_child(_label)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed or event.echo:
		return
	if event.physical_keycode == KEY_F3:
		visible = not visible
		set_physics_process(visible)
	elif event.physical_keycode == KEY_F4 and visible:
		DisplayServer.clipboard_set(as_code())
		_copied = COPIED_TIME


func _physics_process(delta: float) -> void:
	_copied -= delta
	var at: Vector3 = world.jet.global_position
	var lines := [
		"JET   %d, %d, %d   COMPASS %03d" % [roundi(at.x), roundi(at.y), roundi(at.z), _compass()],
		"BELOW   " + _ground(at),
		"EDGE OF THE MAP   %.1f km away" % ((world.stage.radius - Vector2(at.x, at.z).length()) * 0.001),
	]
	var aim: Variant = aimed_at()
	if aim == null:
		lines.append("AIMED AT   sky")
	else:
		lines.append("AIMED AT   %d, %d   %.1f km away" % [roundi(aim.x), roundi(aim.z), at.distance_to(aim) * 0.001])
		lines.append("THERE   " + _ground(aim))
	lines.append("COPIED" if _copied > 0.0 else "F4 COPY   F3 HIDE")
	_label.text = "\n".join(lines)


## Ready to paste. The first line fits start_player(), the second add_surface() and others.
func as_code() -> String:
	var at: Vector3 = world.jet.global_position
	var code := "Vector3(%d, %d, %d), %.1f # The jet" % [roundi(at.x), roundi(at.y), roundi(at.z), _compass()]
	var aim: Variant = aimed_at()
	if aim != null:
		code += "\nVector3(%d, 0, %d) # Aimed at: %s" % [roundi(aim.x), roundi(aim.z), _ground(aim)]
	return code


## The point on the ground or the sea in the middle of the view, or null.
func aimed_at() -> Variant:
	var camera := get_viewport().get_camera_3d()
	var from := camera.global_position
	var to := from - camera.global_basis.z * REACH
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	query.exclude = [world.jet.get_rid()]
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(query)
	if hit and hit.position.y >= 0.0:
		return hit.position
	return Plane(Vector3.UP, 0.0).intersects_segment(from, to)


func _compass() -> int:
	return roundi(world.jet.get_heading_degrees()) % 360


func _ground(at: Vector3) -> String:
	var height: float = world.terrain.surface_height(at.x, at.z)
	if height < 0.0:
		return "sea, %d m deep" % roundi(-height)
	var half := SLOPE_SPAN * 0.5
	var rise := Vector2(
		world.terrain.surface_height(at.x + half, at.z) - world.terrain.surface_height(at.x - half, at.z),
		world.terrain.surface_height(at.x, at.z + half) - world.terrain.surface_height(at.x, at.z - half))
	return "%d m high, slope %d degrees" % [roundi(height), roundi(rad_to_deg(atan(rise.length() / SLOPE_SPAN)))]
