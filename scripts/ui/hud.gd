extends CanvasLayer
## Modern jet HUD: pitch ladder, tapes, radar, weapon state, lock reticle,
## warnings and score. Pure canvas drawing, no textures.

const GREEN := Color(0.62, 1.0, 0.78, 0.92)
const DIM := Color(0.55, 0.85, 0.68, 0.55)
const WHITE := Color(0.95, 1.0, 0.97, 0.95)
const AMBER := Color(1.0, 0.74, 0.28, 0.95)
const RED := Color(1.0, 0.28, 0.22, 0.98)

@export var jet: Node3D

var canvas: Control
var camera: Camera3D
var font: Font
var message := ""
var message_time := 0.0
var help_time := 13.0
var _flicker := 0.0


func _ready() -> void:
	layer = 20
	font = ThemeDB.fallback_font
	canvas = Control.new()
	canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(canvas)
	canvas.draw.connect(_draw_hud)
	get_tree().root.size_changed.connect(_redraw)
	camera = jet.get_node("CameraRig")
	show_message("FREE FLIGHT\nNO HOSTILES - PRACTICE ROUTE MARKED", 5.5)


func show_message(text: String, duration := 4.0) -> void:
	message = text
	message_time = duration


func _process(delta: float) -> void:
	message_time = maxf(message_time - delta, 0.0)
	help_time = maxf(help_time - delta, 0.0)
	_flicker += delta
	canvas.queue_redraw()


func _redraw() -> void:
	canvas.queue_redraw()


func _draw_hud() -> void:
	if jet == null or not is_instance_valid(jet):
		return
	var view := canvas.size
	if view.x < 64.0 or view.y < 64.0:
		return
	_draw_center(view)
	_draw_gun_reticle(view)
	_draw_ladder(view)
	_draw_heading(view)
	_draw_speed(view)
	_draw_altitude(view)
	_draw_weapons(view)
	_draw_radar(view)
	_draw_target(view)
	_draw_warnings(view)
	_draw_score(view)
	_draw_message(view)
	_draw_help(view)
	if jet.dead:
		_draw_crash(view)


func _text(pos: Vector2, text: String, size: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	var cloud_contrast := smoothstep(0.04, 0.55, float(jet.cloud_density))
	if cloud_contrast > 0.0:
		var outline := Color(0.02, 0.10, 0.09, color.a * cloud_contrast)
		canvas.draw_string_outline(font, pos, text, align, width, size, 3, outline)
	canvas.draw_string(font, pos, text, align, width, size, color)


func _wrap_deg(value: float) -> float:
	return fposmod(value, 360.0)


func _draw_center(view: Vector2) -> void:
	var c := view * 0.5
	var color := GREEN
	var targeting := jet.get_node("Targeting")
	if targeting.tracked != null and is_instance_valid(targeting.tracked):
		color = RED if targeting.lock_strength >= 1.0 else AMBER

	canvas.draw_arc(c, 15.0, 0.0, TAU, 32, color, 1.4)
	canvas.draw_circle(c, 2.0, color)
	for side in [-1.0, 1.0]:
		canvas.draw_line(c + Vector2(side * 24.0, 0.0), c + Vector2(side * 44.0, 0.0), color, 1.6)
		canvas.draw_line(c + Vector2(side * 9.0, 24.0), c + Vector2(side * 17.0, 24.0), color, 1.6)


func _get_nearest_gun_target(max_range: float, forward: Vector3) -> Node3D:
	var jet_pos := jet.global_position
	var targeting := jet.get_node("Targeting")
	var tracked: Variant = targeting.tracked
	if is_instance_valid(tracked) and tracked.get("alive") != false:
		var offset: Vector3 = tracked.global_position - jet_pos
		if offset.dot(forward) > 0.0 and offset.length() <= max_range:
			return tracked
	var best: Node3D = null
	var best_dist := max_range
	for node in get_tree().get_nodes_in_group("targets"):
		if not is_instance_valid(node) or node.get("alive") == false:
			continue
		var offset: Vector3 = node.global_position - jet_pos
		if offset.dot(forward) <= 0.0:
			continue
		var d := offset.length()
		if d < best_dist:
			best_dist = d
			best = node
	return best


func _draw_gun_reticle(view: Vector2) -> void:
	var gun := jet.get_node("Gun")
	var gun_range: float = float(gun.RETICLE_RANGE)
	var aim: Dictionary = gun.get_aim_ray()
	var origin: Vector3 = aim.origin
	var dir: Vector3 = aim.direction

	var gun_target := _get_nearest_gun_target(gun_range, dir)
	var target_dist := gun_range
	if gun_target != null:
		target_dist = gun_target.global_position.distance_to(jet.global_position)

	# Project the nose aim even when the camera is looking off-axis.
	var aim_world := origin + dir * clampf(target_dist, 80.0, gun_range)
	if camera.is_position_behind(aim_world):
		return
	var pipper := camera.unproject_position(aim_world)
	if pipper.x < -30.0 or pipper.y < -30.0 or pipper.x > view.x + 30.0 or pipper.y > view.y + 30.0:
		return

	if gun_target == null:
		var base_color := GREEN
		var targeting := jet.get_node("Targeting")
		if targeting.tracked != null and is_instance_valid(targeting.tracked):
			base_color = RED if targeting.lock_strength >= 1.0 else AMBER
		canvas.draw_line(pipper + Vector2(0, 26), pipper + Vector2(0, 44), base_color, 1.1)
		canvas.draw_arc(pipper + Vector2(0, 45), 7.0, 0.0, TAU, 18, base_color, 1.1)
		return

	# Check whether the gun line is actually aligned on the target.
	var to_target := (gun_target.global_position - origin).normalized()
	var aligned := dir.dot(to_target) > cos(deg_to_rad(4.0))
	var color := AMBER if aligned else GREEN
	var r := 16.0 if aligned else 13.0
	var range_frac := clampf(1.0 - (target_dist / gun_range), 0.05, 1.0)

	# Concentric gun aiming ring + range arc + crosshair ticks + center dot.
	canvas.draw_arc(pipper, r, 0.0, TAU, 28, Color(color.r, color.g, color.b, 0.35), 1.2)
	canvas.draw_arc(pipper, r, -PI * 0.5, -PI * 0.5 + TAU * range_frac, 28, color, 2.0)
	canvas.draw_circle(pipper, 2.2, color)
	for axis in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		canvas.draw_line(pipper + axis * (r - 4.0), pipper + axis * (r + 5.0), color, 1.4)

	var label := "GUN"
	canvas.draw_string_outline(font, pipper + Vector2(-36.0, -r - 7.0), label, HORIZONTAL_ALIGNMENT_CENTER, 72.0, 10, 3, Color(0.02, 0.08, 0.06, 0.72))
	canvas.draw_string(font, pipper + Vector2(-36.0, -r - 7.0), label, HORIZONTAL_ALIGNMENT_CENTER, 72.0, 10, color)


func _draw_ladder(view: Vector2) -> void:
	var forward: Vector3 = -jet.global_basis.z
	var pitch := asin(clampf(forward.y, -1.0, 1.0))
	var pitch_deg := rad_to_deg(pitch)
	var bank := atan2(jet.global_basis.x.y, jet.global_basis.y.y)
	var px_per_deg := (view.y * 0.5) / tan(deg_to_rad(clampf(camera.fov, 20.0, 110.0) * 0.5)) / 57.2958
	var c := view * 0.5
	var color := DIM

	for deg in range(-60, 61, 5):
		var delta := deg - pitch_deg
		if absf(delta) > 24.0:
			continue
		var offset := delta * px_per_deg
		var half_width := 54.0 if deg % 10 != 0 else 118.0
		var thickness := 1.0 if deg % 10 != 0 else 1.6
		var left := Vector2(-half_width, offset).rotated(bank) + c
		var right := Vector2(half_width, offset).rotated(bank) + c
		var gap := 20.0
		var gap_l := Vector2(-gap, offset).rotated(bank) + c
		var gap_r := Vector2(gap, offset).rotated(bank) + c
		canvas.draw_line(left, gap_l, color, thickness)
		canvas.draw_line(gap_r, right, color, thickness)
		if deg % 10 == 0:
			var label := "%d" % absi(deg)
			var lp := Vector2(-half_width - 26.0, offset).rotated(bank) + c
			var rp := Vector2(half_width + 26.0, offset).rotated(bank) + c
			_text(lp + Vector2(-4, 4), label, 11, color, HORIZONTAL_ALIGNMENT_RIGHT)
			_text(rp + Vector2(4, 4), label, 11, color)

	# Horizon line.
	var h := -pitch_deg * px_per_deg
	if absf(h) < view.y * 0.42:
		var left := Vector2(-230.0, h).rotated(bank) + c
		var right := Vector2(230.0, h).rotated(bank) + c
		canvas.draw_line(left, right, Color(0.62, 1.0, 0.78, 0.7), 2.0)

	# Bank pointer arc.
	var arc_color := AMBER if absf(bank) > deg_to_rad(60.0) else DIM
	canvas.draw_arc(c, 128.0, -PI * 0.5 - deg_to_rad(38.0), -PI * 0.5 + deg_to_rad(38.0), 32, arc_color, 1.4)
	var tick := Vector2(0, -128).rotated(bank) + c
	canvas.draw_line(tick, (tick - c) * 1.12 + c, arc_color, 2.0)



func _draw_heading(view: Vector2) -> void:
	var heading: float = jet.get_heading_degrees()
	var cx := view.x * 0.5
	var top := 62.0
	canvas.draw_rect(Rect2(cx - 190.0, top - 18.0, 380.0, 34.0), Color(0.0, 0.06, 0.04, 0.25))
	for offset in range(-60, 61, 5):
		var deg := _wrap_deg(heading + offset)
		var x := cx + offset * 3.1
		var major := int(deg) % 10 == 0
		canvas.draw_line(Vector2(x, top + 6.0), Vector2(x, top + (14.0 if major else 10.0)), GREEN, 1.4 if major else 1.0)
		if major:
			_text(Vector2(x - 16.0, top - 2.0), "%03d" % int(deg), 11, DIM, HORIZONTAL_ALIGNMENT_CENTER, 32.0)
	canvas.draw_rect(Rect2(cx - 22.0, top - 4.0, 44.0, 18.0), Color(0.0, 0.08, 0.05, 0.65))
	canvas.draw_rect(Rect2(cx - 22.0, top - 4.0, 44.0, 18.0), GREEN, false, 1.0)
	_text(Vector2(cx - 22.0, top + 10.0), "%03d" % int(heading), 13, WHITE, HORIZONTAL_ALIGNMENT_CENTER, 44.0)
	canvas.draw_rect(Rect2(cx - 4.0, top + 20.0, 8.0, 4.0), GREEN)


func _draw_speed(view: Vector2) -> void:
	var center := Vector2(112.0, view.y * 0.5)
	var kph: float = jet.get_speed_kph()
	canvas.draw_rect(Rect2(center.x - 28.0, center.y - 128.0, 126.0, 256.0), Color(0.0, 0.06, 0.04, 0.22))
	for i in range(-10, 11):
		var value := roundf(kph / 50.0) * 50.0 + i * 50.0
		if value < 0.0:
			continue
		var y: float = center.y + (value - kph) * 0.44
		var major := int(value) % 100 == 0
		canvas.draw_line(Vector2(center.x + 30.0, y), Vector2(center.x + (46.0 if major else 38.0), y), GREEN, 1.2 if major else 0.9)
		if major:
			_text(Vector2(center.x + 50.0, y + 4.0), "%d" % int(value), 12, DIM)
	canvas.draw_rect(Rect2(center.x - 26.0, center.y - 15.0, 56.0, 30.0), Color(0.0, 0.09, 0.06, 0.9))
	canvas.draw_rect(Rect2(center.x - 26.0, center.y - 15.0, 56.0, 30.0), GREEN, false, 1.2)
	_text(Vector2(center.x - 26.0, center.y + 6.0), "%d" % int(kph), 16, WHITE, HORIZONTAL_ALIGNMENT_CENTER, 56.0)
	_text(Vector2(center.x - 22.0, center.y + 36.0), "KM/H", 11, DIM)
	if jet.mouse_flight:
		_text(Vector2(center.x - 22.0, center.y - 34.0), "MOUSE", 10, AMBER)


func _draw_altitude(view: Vector2) -> void:
	var center := Vector2(view.x - 112.0, view.y * 0.5)
	var altitude: float = jet.get_altitude_m()
	canvas.draw_rect(Rect2(center.x - 94.0, center.y - 128.0, 118.0, 256.0), Color(0.0, 0.06, 0.04, 0.22))
	for i in range(-10, 11):
		var value := maxf(roundf(altitude / 100.0) * 100.0 + i * 100.0, 0.0)
		var y: float = center.y + (value - altitude) * 0.33
		var major := int(value) % 500 == 0
		canvas.draw_line(Vector2(center.x - 44.0 if major else center.x - 36.0, y), Vector2(center.x - 26.0, y), GREEN, 1.2 if major else 0.9)
		if major:
			_text(Vector2(center.x - 92.0, y + 4.0), "%d" % int(value), 12, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 46.0)
	canvas.draw_rect(Rect2(center.x - 28.0, center.y - 15.0, 56.0, 30.0), Color(0.0, 0.09, 0.06, 0.9))
	canvas.draw_rect(Rect2(center.x - 28.0, center.y - 15.0, 56.0, 30.0), GREEN, false, 1.2)
	_text(Vector2(center.x - 28.0, center.y + 6.0), "%d" % int(altitude), 16, WHITE, HORIZONTAL_ALIGNMENT_CENTER, 56.0)
	_text(Vector2(center.x - 20.0, center.y + 38.0), "METERS", 10, DIM)


func _draw_weapons(view: Vector2) -> void:
	var gun := jet.get_node("Gun")
	var launcher := jet.get_node("Launcher")
	var base := Vector2(view.x * 0.5 - 150.0, view.y - 48.0)
	canvas.draw_rect(Rect2(base.x, base.y, 300.0, 30.0), Color(0.0, 0.06, 0.04, 0.32))

	_text(base + Vector2(14.0, 20.0), "GUN", 11, DIM)
	_text(base + Vector2(52.0, 21.0), "%04d" % gun.ammo, 15, WHITE if gun.ammo > 0 else RED)

	_text(base + Vector2(150.0, 20.0), "MSL", 11, DIM)
	_text(base + Vector2(188.0, 21.0), "%03d" % launcher.ammo, 15, WHITE if launcher.ammo > 0 else RED)
	for i in 2:
		var filled: bool = launcher.ammo > i and not launcher.reloading
		var pip := Rect2(base + Vector2(236.0 + i * 16.0, 6.0), Vector2(10.0, 18.0))
		canvas.draw_rect(pip, Color(0.2, 0.9, 0.55, 0.9) if filled else Color(0.1, 0.3, 0.2, 0.7))
		canvas.draw_rect(pip, DIM, false, 1.0)
	if launcher.reloading:
		_text(base + Vector2(272.0, 20.0), "RLD", 11, AMBER)

	var throttle_width := 170.0
	var throttle_x := view.x * 0.5 - throttle_width * 0.5
	canvas.draw_rect(Rect2(throttle_x, view.y - 20.0, throttle_width, 7.0), Color(0.0, 0.08, 0.05, 0.8))
	canvas.draw_rect(Rect2(throttle_x, view.y - 20.0, throttle_width * jet.throttle, 7.0), GREEN)
	_text(Vector2(view.x * 0.5 - 11.0, view.y - 24.0), "AB" if jet.afterburner_level > 0.5 else "THR", 10, AMBER if jet.afterburner_level > 0.5 else DIM)


func _draw_radar(view: Vector2) -> void:
	var c := Vector2(142.0, view.y - 152.0)
	var radius := 78.0
	canvas.draw_circle(c, radius, Color(0.0, 0.09, 0.06, 0.4))
	canvas.draw_arc(c, radius, 0.0, TAU, 48, DIM, 1.2)
	canvas.draw_arc(c, radius * 0.5, 0.0, TAU, 32, Color(0.55, 0.85, 0.68, 0.2), 1.0)
	canvas.draw_line(c + Vector2(-radius, 0), c + Vector2(radius, 0), Color(0.55, 0.85, 0.68, 0.18), 1.0)
	canvas.draw_line(c + Vector2(0, -radius), c + Vector2(0, radius), Color(0.55, 0.85, 0.68, 0.18), 1.0)

	var sweep := fmod(_flicker * 1.6, TAU)
	canvas.draw_line(c, c + Vector2(sin(sweep), -cos(sweep)) * radius, Color(0.4, 1.0, 0.65, 0.55), 1.6)
	canvas.draw_circle(c, 2.5, WHITE)
	_text(c + Vector2(-radius, radius + 15.0), "RADAR 6 KM", 9, DIM)

	var heading: float = jet.get_heading_degrees()
	var targeting := jet.get_node("Targeting")
	for node in get_tree().get_nodes_in_group("targets"):
		if not is_instance_valid(node) or node.get("alive") == false:
			continue
		var to: Vector3 = node.global_position - jet.global_position
		if to.length() > 6000.0:
			continue
		var bearing: float = rad_to_deg(atan2(to.x, -to.z)) - heading
		var distance := Vector2(to.x, to.z).length()
		var pos := c + Vector2(sin(deg_to_rad(bearing)), -cos(deg_to_rad(bearing))) * (distance / 6000.0) * radius
		if node is CharacterBody3D:
			var axis := Vector2.UP.rotated(deg_to_rad(node.get_heading_degrees() - heading))
			var wing := axis.orthogonal() * 5.0
			canvas.draw_colored_polygon(PackedVector2Array([pos + axis * 8.0, pos - axis * 5.0 + wing, pos - axis * 5.0 - wing]), RED)
			continue
		var blip := RED if node == targeting.tracked else AMBER
		canvas.draw_rect(Rect2(pos - Vector2(3, 3), Vector2(6, 6)), blip)


func _draw_target(view: Vector2) -> void:
	const HUD_TARGET_RANGE := 6500.0
	var targeting := jet.get_node("Targeting")
	var tracked = targeting.tracked

	# Ace Combat-style green square box highlight on all nearby targets.
	for node in get_tree().get_nodes_in_group("targets"):
		if not is_instance_valid(node) or node.get("alive") == false:
			continue
		if node == tracked:
			continue
		var dist: float = node.global_position.distance_to(jet.global_position)
		if dist > HUD_TARGET_RANGE:
			continue
		if camera.is_position_behind(node.global_position):
			continue
		var pos := camera.unproject_position(node.global_position)
		if pos.x < -20.0 or pos.y < -20.0 or pos.x > view.x + 20.0 or pos.y > view.y + 20.0:
			continue
		var alpha := clampf(1.0 - smoothstep(HUD_TARGET_RANGE * 0.82, HUD_TARGET_RANGE, dist), 0.35, 1.0)
		var gcol := Color(GREEN.r, GREEN.g, GREEN.b, 0.88 * alpha)
		var box_half := clampf(lerpf(22.0, 13.0, dist / HUD_TARGET_RANGE), 13.0, 22.0)
		if node is CharacterBody3D:
			gcol = RED
			_text(pos + Vector2(-66, -box_half - 6), node.aircraft_spec.short_name, 11, RED, HORIZONTAL_ALIGNMENT_CENTER, 132)
		canvas.draw_rect(Rect2(pos - Vector2(box_half, box_half), Vector2(box_half * 2.0, box_half * 2.0)), gcol, false, 1.4)
		_text(pos + Vector2(-46.0, box_half + 13.0), "%d m" % int(dist), 10, gcol, HORIZONTAL_ALIGNMENT_CENTER, 92.0)

	if not is_instance_valid(tracked) or tracked.get("alive") == false:
		return
	if camera.is_position_behind(tracked.global_position):
		return
	var pos := camera.unproject_position(tracked.global_position)
	if pos.x < 0.0 or pos.y < 0.0 or pos.x > view.x or pos.y > view.y:
		return
	var locked: bool = targeting.lock_strength >= 1.0
	var color := RED if locked else (AMBER if targeting.lock_strength > 0.0 else GREEN)
	var size := 28.0 if locked else 32.0
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var p: Vector2 = pos + corner * size
		canvas.draw_line(p, p - Vector2(corner.x * 12.0, 0.0), color, 1.9)
		canvas.draw_line(p, p - Vector2(0.0, corner.y * 12.0), color, 1.9)
	var distance: float = tracked.global_position.distance_to(jet.global_position)
	_text(pos + Vector2(-70.0, size + 16.0), "%d m" % int(distance), 11, color, HORIZONTAL_ALIGNMENT_CENTER, 140.0)
	if tracked is CharacterBody3D:
		var status := "%s   %d%%" % [tracked.aircraft_spec.short_name, roundi(100.0 * tracked.health / tracked.MAX_HEALTH)]
		_text(pos + Vector2(-90, size + 32), status, 12, RED, HORIZONTAL_ALIGNMENT_CENTER, 180)
	if locked:
		_text(pos + Vector2(-70.0, -size - 8.0), "LOCK", 12, RED, HORIZONTAL_ALIGNMENT_CENTER, 140.0)
	if targeting.lock_strength > 0.0:
		canvas.draw_arc(pos, size + 9.0, -PI * 0.5, -PI * 0.5 + TAU * targeting.lock_strength, 40, color, 2.2)


func _draw_warnings(view: Vector2) -> void:
	var flashing := 0.55 + 0.45 * sin(_flicker * 12.0)
	var c := Vector2(view.x * 0.5, view.y * 0.62)
	var warnings: Array[String] = []
	if not jet.dead and jet.missile_inbound():
		warnings.append("MISSILE INBOUND")
	if jet.out_of_bounds:
		warnings.append("OUT OF BOUNDS - TURN BACK")
	if jet.too_high:
		warnings.append("CEILING")
	if (jet.stalling or jet.speed < 100.0) and not jet.dead:
		warnings.append("STALL")
	if jet.get_altitude_m() < 170.0 and not jet.dead:
		warnings.append("PULL UP")
	if jet.get_node("Gun").overheated:
		warnings.append("GUN OVERHEAT")
	var y := c.y
	for warning in warnings:
		_text(Vector2(c.x - 250.0, y), warning, 17, Color(RED, flashing), HORIZONTAL_ALIGNMENT_CENTER, 500.0)
		y += 24.0

	var g: float = jet.get_g_load()
	var g_color := RED if g > 7.5 else AMBER if g > 5.0 else GREEN
	_text(Vector2(view.x - 118.0, view.y - 56.0), "%.1f G" % g, 18, g_color)
	canvas.draw_rect(Rect2(view.x - 118.0, view.y - 40.0, 88.0, 5.0), Color(0.0, 0.08, 0.05, 0.7))
	canvas.draw_rect(Rect2(view.x - 118.0, view.y - 40.0, clampf(g / 9.0, 0.0, 1.0) * 88.0, 5.0), g_color)


func _draw_score(view: Vector2) -> void:
	_text(Vector2(42.0, 52.0), "ABOVE CLOUD", 13, WHITE)
	_text(Vector2(42.0, 76.0), "SCORE %05d" % Global.score, 15, DIM)
	_text(Vector2(42.0, 98.0), "GATES %d/%d" % [Global.rings_passed, Global.rings_total], 12, DIM)
	_text(Vector2(42.0, 120.0), "ALT %.0f m   SPD %d km/h" % [jet.get_altitude_m(), int(jet.get_speed_kph())], 11, DIM)
	if Global.enemy_difficulty > 0:
		var integrity := roundi(100.0 * jet.health / jet.MAX_HEALTH)
		_text(Vector2(42, 143), "HULL  %d%%" % integrity, 13, GREEN if integrity > 35 else RED)

	var fps := Engine.get_frames_per_second()
	var fps_color := GREEN if fps >= 50 else (AMBER if fps >= 30 else RED)
	_text(Vector2(view.x - 142.0, 52.0), "FPS %d" % fps, 13, fps_color, HORIZONTAL_ALIGNMENT_RIGHT, 100.0)


func _draw_message(view: Vector2) -> void:
	if message_time <= 0.0:
		return
	var alpha := clampf(message_time, 0.0, 1.0)
	var c := Vector2(view.x * 0.5, view.y * 0.33)
	var lines := message.split("\n")
	var y := c.y
	for line in lines:
		_text(Vector2(c.x - 330.0, y), line, 21, Color(WHITE, alpha), HORIZONTAL_ALIGNMENT_CENTER, 660.0)
		y += 26.0


func _draw_help(view: Vector2) -> void:
	if help_time <= 0.0:
		return
	var alpha := clampf(help_time * 0.6, 0.0, 1.0)
	# Leave the radar clear during the first pass.
	var panel := Rect2(34.0, view.y - 366.0, 310.0, 118.0)
	canvas.draw_rect(panel, Color(0.01, 0.05, 0.04, 0.55 * alpha))
	canvas.draw_rect(panel, Color(0.4, 0.9, 0.6, 0.3 * alpha), false, 1.0)
	var lines := [
		"W/S  PITCH      A/D  ROLL",
		"Q/E  RUDDER     SHIFT  THROTTLE",
		"SPACE  MISSILE  RMB/F  CANNON",
		"C  CAMERA   M  MOUSE FLIGHT",
		"R  RESPAWN  ESC  PAUSE & SETTINGS",
	]
	var y := panel.position.y + 24.0
	for line in lines:
		_text(Vector2(panel.position.x + 16.0, y), line, 12, Color(GREEN, alpha))
		y += 20.0


func _draw_crash(view: Vector2) -> void:
	canvas.draw_rect(Rect2(Vector2.ZERO, view), Color(0.25, 0.02, 0.01, 0.16))
	var c := Vector2(view.x * 0.5, view.y * 0.46)
	_text(Vector2(c.x - 300.0, c.y), "AIRFRAME LOST", 40, RED, HORIZONTAL_ALIGNMENT_CENTER, 600.0)
	_text(Vector2(c.x - 300.0, c.y + 40.0), "RECOVERY IN %.1f  -  R TO RESPAWN" % maxf(jet._respawn_left, 0.0), 15, WHITE, HORIZONTAL_ALIGNMENT_CENTER, 600.0)
