extends CanvasLayer
## Heading-up flight instruments, targeting, stores and airframe status.

const AIRFRAME_ICON := preload("res://scripts/ui/airframe_icon.gd")
const COCKPIT_FEEDBACK := preload("res://scripts/ui/cockpit_feedback.gd")
const AREA_MAP := preload("res://scripts/ui/area_map.gd")
const MISSILE := preload("res://scripts/weapons/missile.gd")
const OBJECTIVE := preload("res://scripts/missions/objective.gd")
const TARGET := preload("res://scripts/weapons/target.gd")
const GREEN := Color("86ff9a")
const DIM := Color("b0e7c1")
const WHITE := Color("edf9f7")
const AMBER := Color("ffbf4c")
const RED := Color("ff5149")
const SOFT_RED := Color("ff8a80e6") # The selected target.
const CYAN := Color("65dfff")
const INK := Color("031711")
const PANEL := Color("041b1bcb")
const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
## The color of each kind of AI pilot.
const INSIGNIA := {
	PILOT.Skill.NOVICE: Color("b0e7c1"), PILOT.Skill.PILOT: Color("65dfff"), PILOT.Skill.VETERAN: Color("ffbf4c"),
	PILOT.Skill.ACE: Color("ffd75e"), PILOT.Skill.DEVIL: Color("ff5149"),
}
const MARGIN := Vector2(92, 52)
const RADAR_SIZE := 304.0
const RADAR_SCOPE := Rect2(0.0, 0.0, RADAR_SIZE, RADAR_SIZE)
const RADAR_CENTER := Vector2(RADAR_SIZE * 0.5, 192.0) # Toward the rear, for more space ahead.
const RADAR_REACH := 300.0 # Pixels from the center to the full range.
## On wide maps the radar shows the smallest of these ranges, in km, that has a hostile in it.
const RADAR_RANGES: Array[float] = [6.0, 20.0, 60.0]
const RADAR_ZOOM_WAIT := 0.5 # Seconds between looks.
const RADAR_ZOOM_SLACK := 0.85 # Share of a smaller range a hostile has to be within to return to it.
const RADAR_RATE := 20.0 # Updates per second. Nobody sees the difference to every frame.
# How badly a hit upsets the display, and how many seconds until a third of that remains.
const CANNON_GLITCH := 0.32
const CANNON_GLITCH_FADE := 0.10
const MISSILE_GLITCH := 1.0
const MISSILE_GLITCH_FADE := 0.38
const GLITCH_RATE := 26.0 # Fault patterns per second.
const GLITCH_SHAKE := 26.0 # Pixels at full strength on a 1080p screen.

const GUN_RADIUS := 33.0 # Leaves room for the W inside.
const GUN_KICK := 5.0 # Pixels the gun sight jumps with each round.
const GUN_KICK_FADE := 0.07

## Units of a large army are only marked one by one within this range.
const MASSED_RANGE := 3500.0
const SORT_TIME := 0.1 # Seconds between two looks at which ground units are near.
const SORT_MARGIN := 400.0 # Metres that they and the player may move meanwhile.

const SWITCH_TIME := 1.4 # Seconds the name of a newly selected weapon shows.
const SPECIAL_DIAMOND := 23.0 # Around a target of the special weapon.
const GUARD_BAR := Vector2(220.0, 9.0)
const GUARD_FLASH := 0.7 # Seconds after a hit.

const MISSILE_ALARM_DB := 8.0 # The recording is quiet.
const MISSILE_ALARM_DUCK := -7.0 # While the cockpit voice speaks.

@export var jet: Node3D

var canvas: Control
var _panel := Control.new() # Readouts that stay in place. Redrawn RADAR_RATE times a second.
var _pen: Control # The one of the two that is being drawn.
var cockpit_feedback := COCKPIT_FEEDBACK.new()
var _glass := Control.new() # Holds the whole display so a fault affects it as one picture.
var _fault := ShaderMaterial.new()
var _glitch := 0.0
var _glitch_fade := 1.0
var _glitch_time := 0.0
var _glitch_frame := -1
var _glitch_rng := RandomNumberGenerator.new() # Keeps effects out of the gameplay rolls.
var camera: Camera3D
var font: Font
var objective_status := ""
# Missions show a list of objectives instead of the single status line.
var objectives: Array = []
var time_left := INF
var area_time := INF # Until leaving the map fails the mission.
var guarded: Array[Dictionary] = [] # Units that must survive. See guard().
var waypoint: Variant = null # A Vector3 while there is somewhere to go.
var waypoint_title := ""
var message := ""
var message_time := 0.0
var help_time := 13.0
var _flicker := 0.0
var _missile_alarm: AudioStreamPlayer
var _inbound := false
var _result_time := 0.0
var _switch_time := 0.0
var _missile_hit := false
var _damage_flash := 0.0
var _gun_kick := Vector2.ZERO
var _last_health: float
var _scope := Control.new()
var _blips := Control.new()
var area_map := AREA_MAP.new() # Covers the sights while it is open.
var _radar_wait := 0.0
var radar_km := RADAR_RANGES[0]
var _zoom_wait := 0.0

var _icon: AIRFRAME_ICON
var _icon_id := ""
var _icon_sweep := 0.0
var _star_shape := _make_star()
var _devil_shape := PackedVector2Array([Vector2(-9, -10), Vector2(-4.5, -4), Vector2(0, -5.5), Vector2(4.5, -4), Vector2(9, -10),
	Vector2(7.5, 2), Vector2(3.5, 8), Vector2(0, 10), Vector2(-3.5, 8), Vector2(-7.5, 2)])
var _missile_shape := AIRFRAME_ICON.mirror([
	Vector2(0, 0), Vector2(3, 8), Vector2(3, 31), Vector2(7, 38), Vector2(7, 42),
	Vector2(3, 42), Vector2(3, 71), Vector2(9, 81), Vector2(9, 88),
	Vector2(3, 87), Vector2(3, 91), Vector2(0, 91)
])

var _surface := {} # Ground units that are close enough to mark, by group.
var _surface_on_radar := {}
var _sorted_at := INF
var _boxes := PackedVector2Array() # Strokes of their marks: two points and one color for each.
var _box_colors := PackedColorArray()


func _ready() -> void:
	layer = 20
	font = preload("res://assets/fonts/BarlowSemiCondensed-Medium.ttf")
	canvas = Control.new()
	canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glass.set_anchors_preset(Control.PRESET_FULL_RECT)
	_glass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fault.shader = preload("res://shaders/hud_glitch.gdshader")
	add_child(_glass)
	_glass.add_child(canvas)
	canvas.draw.connect(_draw_hud)
	_pen = canvas
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.draw.connect(_draw_panel)
	canvas.add_child(_panel)
	_scope.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_scope.offset_left = MARGIN.x
	_scope.offset_right = MARGIN.x + RADAR_SIZE
	_scope.offset_top = -MARGIN.y - RADAR_SIZE
	_scope.offset_bottom = -MARGIN.y
	_scope.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scope.draw.connect(_draw_scope)
	canvas.add_child(_scope)
	area_map.hud = self
	canvas.add_child(area_map)
	_blips.set_anchors_preset(Control.PRESET_FULL_RECT)
	_blips.clip_contents = true
	_blips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_blips.draw.connect(_draw_blips)
	_scope.add_child(_blips)
	get_tree().root.size_changed.connect(_redraw)
	camera = jet.get_node("CameraRig")
	_missile_alarm = AudioStreamPlayer.new()
	_missile_alarm.bus = &"SFX"
	_missile_alarm.stream = AudioBank.looped("cockpit/tones/inbound_pips")
	add_child(_missile_alarm)
	jet.launcher.missile_result.connect(_show_missile_result)
	jet.gun.ammo_changed.connect(_kick_gun_sight)
	jet.weapon_switched.connect(func(): _switch_time = SWITCH_TIME)
	_last_health = jet.health
	cockpit_feedback.name = "CockpitFeedback"
	add_child(cockpit_feedback)


func _show_missile_result(hit: bool) -> void:
	if jet.dead:
		return
	_missile_hit = hit
	_result_time = 1.25


## Each round throws the sight a little to a random side.
func _kick_gun_sight(_ammo: int) -> void:
	if jet.fire_gun: # Not when rearming.
		_gun_kick = Vector2.from_angle(_glitch_rng.randf() * TAU) * GUN_KICK


func _physics_process(_delta: float) -> void:
	# One pausable loop for the whole threat, even during overlapping salvos.
	var inbound: bool = not jet.dead and jet.missile_inbound()
	if inbound != _inbound:
		_inbound = inbound
		if inbound:
			_missile_alarm.play()
		else:
			_missile_alarm.stop()
	_missile_alarm.volume_db = MISSILE_ALARM_DB + (MISSILE_ALARM_DUCK if cockpit_feedback.is_speaking() else 0.0)
	if jet.health < _last_health:
		_damage_flash = 0.45
		_upset_display(_last_health - jet.health >= MISSILE.DAMAGE)
	_last_health = jet.health
	if jet.dead:
		_result_time = 0.0
		_damage_flash = 0.0


func _upset_display(missile_hit: bool) -> void:
	var strength := MISSILE_GLITCH if missile_hit else CANNON_GLITCH
	if strength < _glitch:
		return
	if _glitch == 0.0:
		_glass.material = _fault
		RenderingServer.canvas_item_set_canvas_group_mode(_glass.get_canvas_item(), RenderingServer.CANVAS_GROUP_MODE_TRANSPARENT, 10.0, true, 10.0)
	_glitch = strength
	_glitch_fade = MISSILE_GLITCH_FADE if missile_hit else CANNON_GLITCH_FADE


func _update_glitch(delta: float) -> void:
	if _glitch == 0.0:
		return
	_glitch *= exp(-delta / _glitch_fade)
	if _glitch < 0.04:
		# Back to drawing straight to the screen, at no extra cost.
		_glitch = 0.0
		_glass.material = null
		_glass.position = Vector2.ZERO
		RenderingServer.canvas_item_set_canvas_group_mode(_glass.get_canvas_item(), RenderingServer.CANVAS_GROUP_MODE_DISABLED)
		# Godot leaves the rectangle it drew the group with on this item, as a white screen.
		RenderingServer.canvas_item_clear(_glass.get_canvas_item())
		return
	_glitch_time += delta
	_fault.set_shader_parameter("strength", _glitch)
	var frame := int(_glitch_time * GLITCH_RATE)
	if frame != _glitch_frame:
		_glitch_frame = frame
		_fault.set_shader_parameter("frame", float(frame % 512))
		var reach := GLITCH_SHAKE * _glitch * _glass.size.y / 1080.0
		_glass.position = Vector2(_glitch_rng.randf_range(-1.0, 1.0), _glitch_rng.randf_range(-1.0, 1.0)) * reach


func show_message(text: String, duration := 4.0) -> void:
	message = text
	message_time = duration


## Show the hull of a unit that must survive.
func guard(unit: Node3D, title: String) -> void:
	guarded.append({"unit": unit, "title": title, "health": unit.health, "flash": 0.0})


func _update_guarded(delta: float) -> void:
	guarded = guarded.filter(func(entry): return is_instance_valid(entry.unit) and entry.unit.alive)
	for entry in guarded:
		entry.flash = GUARD_FLASH if entry.unit.health < entry.health else maxf(entry.flash - delta, 0.0)
		entry.health = entry.unit.health


func _process(delta: float) -> void:
	_update_guarded(delta)
	message_time = maxf(message_time - delta, 0.0)
	help_time = maxf(help_time - delta, 0.0)
	_result_time = maxf(_result_time - delta, 0.0)
	_switch_time = maxf(_switch_time - delta, 0.0)
	_damage_flash = maxf(_damage_flash - delta, 0.0)
	_gun_kick *= exp(-delta / GUN_KICK_FADE)
	_flicker += delta
	_update_glitch(delta)
	_scope.visible = not jet.dead
	_panel.visible = not jet.dead
	_radar_wait -= delta
	if _radar_wait <= 0.0:
		_radar_wait = maxf(_radar_wait + 1.0 / RADAR_RATE, 0.0)
		_blips.queue_redraw()
		_panel.queue_redraw()
	_zoom_wait -= delta
	if _zoom_wait <= 0.0 and jet.stage.wide:
		_zoom_wait = RADAR_ZOOM_WAIT
		_zoom_radar()
	canvas.queue_redraw()


func _redraw() -> void:
	canvas.queue_redraw()
	_panel.queue_redraw()


func _draw_hud() -> void:
	if jet == null or not is_instance_valid(jet):
		return
	var view := canvas.size
	if view.x < 64.0 or view.y < 64.0:
		return
	if jet.dead:
		_draw_crash(view)
		return
	_draw_heading(view)
	if not area_map.visible:
		_draw_attitude(view)
		_draw_target(view)
		if not _boxes.is_empty(): # All of an army in one call.
			_pen.draw_multiline_colors(_boxes, _box_colors, 1.6)
			_boxes.clear()
			_box_colors.clear()
		_draw_turn_arrow(view)
		_draw_gun_reticle(view)
		_draw_special_sight(view)
		_draw_waypoint(view)
	_draw_warnings(view)
	_draw_sector(view)
	_draw_message(view)
	_draw_help(view)


## Every shape and text takes the engine a while to build, so those that hardly change are kept.
func _draw_panel() -> void:
	if jet == null or not is_instance_valid(jet) or jet.dead:
		return
	var view := _panel.size
	if view.x < 64.0 or view.y < 64.0:
		return
	_pen = _panel
	_draw_flight_data(view)
	_draw_stores(view)
	_draw_score(view)
	_pen = canvas


func _text(pos: Vector2, text: String, size: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, on: Control = _pen) -> void:
	on.draw_string_outline(font, pos, text, align, width, size, 3, Color(INK, color.a))
	on.draw_string(font, pos, text, align, width, size, color)


func _line(start: Vector2, end: Vector2, color: Color, width: float) -> void:
	_pen.draw_line(start, end, Color(INK, color.a * 0.84), width + 2.2, true)
	_pen.draw_line(start, end, color, width, true)


func _arc(center: Vector2, radius: float, start: float, end: float, steps: int, color: Color, width: float) -> void:
	_pen.draw_arc(center, radius, start, end, steps, Color(INK, color.a * 0.84), width + 2.2, true)
	_pen.draw_arc(center, radius, start, end, steps, color, width, true)


func _wrap_deg(value: float) -> float:
	return fposmod(value, 360.0)


## Where the nose points, which is off center while the camera lags or looks around.
## INF when that is out of view.
func _nose_point(view: Vector2) -> Vector2:
	var ahead := camera.global_position - jet.global_basis.z * 1000.0
	if camera.is_position_behind(ahead):
		return Vector2.INF
	var nose := camera.unproject_position(ahead)
	return nose if Rect2(Vector2.ZERO, view).has_point(nose) else Vector2.INF


## A W on the nose, with the pitch ladder and horizon around it.
func _draw_attitude(view: Vector2) -> void:
	var nose := _nose_point(view)
	if nose == Vector2.INF:
		return
	_draw_ladder(view, nose)
	# The cannon fires along the nose. Without a target in range, the W is its sight.
	var at := nose if _get_gun_target(jet.gun.RETICLE_RANGE, -jet.global_basis.z) else nose + _gun_kick
	var w := PackedVector2Array([Vector2(-27, 0), Vector2(-14, 0), Vector2(-7, 11), Vector2(0, 0), Vector2(7, 11), Vector2(14, 0), Vector2(27, 0)])
	_stroke(Transform2D(0.0, at) * w, GREEN, 2.2)


## The selected target if it is roughly ahead, otherwise the contact closest to the nose.
func _get_gun_target(max_range: float, forward: Vector3) -> Node3D:
	const CONE := 0.7 # Cosine of about 45 degrees.
	var jet_pos := jet.global_position
	var targeting := jet.get_node("Targeting")
	var tracked: Variant = targeting.tracked
	if is_instance_valid(tracked) and tracked.get("alive") != false:
		var offset: Vector3 = tracked.current_position() - jet_pos
		if offset.length() <= max_range and offset.normalized().dot(forward) > CONE:
			return tracked
	var best: Node3D = null
	var best_alignment := CONE
	for node in _contacts("targets"):
		if not is_instance_valid(node) or node.get("alive") == false:
			continue
		var offset: Vector3 = node.global_position - jet_pos
		var alignment := offset.normalized().dot(forward)
		if offset.length() <= max_range and alignment > best_alignment:
			best_alignment = alignment
			best = node
	return best


func _draw_gun_reticle(view: Vector2) -> void:
	var gun := jet.get_node("Gun")
	var gun_range: float = float(gun.RETICLE_RANGE)
	var aim: Dictionary = gun.get_aim_ray()
	var gun_target := _get_gun_target(gun_range, aim.direction)
	if gun_target == null:
		return
	# Show where rounds fired now will pass relative to the target.
	var aim_world: Vector3 = gun.predict_impact(gun_target)
	if camera.is_position_behind(aim_world):
		return
	var pipper := camera.unproject_position(aim_world)
	if pipper.x < -30.0 or pipper.y < -30.0 or pipper.x > view.x + 30.0 or pipper.y > view.y + 30.0:
		return

	pipper += _gun_kick

	# Amber means a round fired now will hit if the target holds its turn.
	var depth: Vector3 = aim.direction * (gun_target.reach if gun_target.is_aircraft else TARGET.JET_REACH)
	var aligned: bool = TARGET.strike_point(gun_target, aim_world - depth, aim_world + depth) != null
	var color := AMBER if aligned else GREEN
	var target_dist: float = gun_target.current_position().distance_to(jet.global_position)
	var r := GUN_RADIUS * (1.15 if aligned else 1.0) + _gun_kick.length() * 0.6
	var range_frac := clampf(1.0 - (target_dist / gun_range), 0.05, 1.0)

	# Concentric gun aiming ring + range arc + crosshair ticks + center dot.
	_arc(pipper, r, 0.0, TAU, 48, Color(color.r, color.g, color.b, 0.35), 1.4)
	_arc(pipper, r, -PI * 0.5, -PI * 0.5 + TAU * range_frac, 48, color, 2.4)
	_pen.draw_circle(pipper, 2.6, color)
	for axis in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		_line(pipper + axis * (r - 4.0), pipper + axis * (r + 9.0), color, 1.7)

	_text(pipper + Vector2(-36.0, r + 22.0), "GUN", 13, color, HORIZONTAL_ALIGNMENT_CENTER, 72.0)


## Diamonds on the targets of the special weapon, the circle to keep one in while a missile
## needs guiding, where bombs would land, or where rockets would pass a target.
func _draw_special_sight(view: Vector2) -> void:
	var special: Node3D = jet.special
	var rules: Dictionary = special.rules
	for mark in special.marks:
		if not is_instance_valid(mark.target) or not _in_view(mark.target.current_position(), view):
			continue
		var pos := camera.unproject_position(mark.target.current_position())
		if mark.level >= 1.0:
			_diamond(pos, SPECIAL_DIAMOND, RED if special.can_fire() else AMBER, 2.2)
		else:
			_diamond(pos, lerpf(SPECIAL_DIAMOND * 2.2, SPECIAL_DIAMOND, mark.level), Color(AMBER, 0.35 + 0.4 * mark.level), 1.4)
	var nose := _nose_point(view)
	if special.is_guiding() and nose != Vector2.INF:
		var radius := view.y * 0.5 * tan(deg_to_rad(rules.cone * special.HOLD_CONE)) / tan(deg_to_rad(camera.fov * 0.5))
		_arc(nose, radius, 0.0, TAU, 72, Color(AMBER, 0.8), 1.8)
		_text(nose + Vector2(-100.0, radius + 20.0), "HOLD TARGET INSIDE", 13, AMBER, HORIZONTAL_ALIGNMENT_CENTER, 200.0)
	if not jet.special_selected:
		return
	if rules.kind == "bomb":
		var spot: Vector3 = special.impact_point()
		if _in_view(spot, view):
			var pos := camera.unproject_position(spot)
			var color := GREEN if special.can_fire() else AMBER
			if nose != Vector2.INF and nose.distance_to(pos) > 40.0:
				_line(nose + nose.direction_to(pos) * 26.0, pos + pos.direction_to(nose) * 17.0, Color(color, 0.45), 1.3)
			_arc(pos, 16.0, 0.0, TAU, 32, color, 2.0)
			_pen.draw_circle(pos, 2.4, color)
			_text(pos + Vector2(-50.0, 34.0), "BOMB", 13, color, HORIZONTAL_ALIGNMENT_CENTER, 100.0)
	elif rules.kind == "rocket":
		var prey := _get_gun_target(rules.range, jet.gun.get_aim_ray().direction)
		if prey == null:
			return
		var at: Vector3 = jet.gun.predict_impact(prey, rules.top_speed)
		if _in_view(at, view):
			var pos := camera.unproject_position(at)
			var color := GREEN if special.can_fire() else AMBER
			_pen.draw_rect(Rect2(pos - Vector2.ONE * 13.0, Vector2.ONE * 26.0), color, false, 1.8)
			_text(pos + Vector2(-50.0, 30.0), "RKT", 13, color, HORIZONTAL_ALIGNMENT_CENTER, 100.0)


func _draw_ladder(view: Vector2, c: Vector2) -> void:
	var forward: Vector3 = -jet.global_basis.z
	var pitch := asin(clampf(forward.y, -1.0, 1.0))
	var pitch_deg := rad_to_deg(pitch)
	var bank := atan2(jet.global_basis.x.y, jet.global_basis.y.y)
	var px_per_deg := (view.y * 0.5) / tan(deg_to_rad(clampf(camera.fov, 20.0, 110.0) * 0.5)) / 57.2958
	var color := Color(GREEN, 0.78)

	for deg in range(-60, 61, 5):
		var delta := deg - pitch_deg
		if deg == 0 or absf(delta) > 24.0:
			continue
		var offset := delta * px_per_deg
		var half_width := 54.0 if deg % 10 != 0 else 118.0
		var thickness := 1.0 if deg % 10 != 0 else 1.6
		var left := Vector2(-half_width, offset).rotated(bank) + c
		var right := Vector2(half_width, offset).rotated(bank) + c
		var gap := 20.0
		var gap_l := Vector2(-gap, offset).rotated(bank) + c
		var gap_r := Vector2(gap, offset).rotated(bank) + c
		_line(left, gap_l, color, thickness)
		_line(gap_r, right, color, thickness)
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
		_line(left, Vector2(-48.0, h).rotated(bank) + c, Color(GREEN, 0.85), 1.8)
		_line(Vector2(48.0, h).rotated(bank) + c, right, Color(GREEN, 0.85), 1.8)

	# Bank pointer arc.
	var arc_color := AMBER if absf(bank) > deg_to_rad(60.0) else DIM
	_arc(c, 128.0, -PI * 0.5 - deg_to_rad(38.0), -PI * 0.5 + deg_to_rad(38.0), 32, arc_color, 1.4)
	var tick := Vector2(0, -128).rotated(bank) + c
	_line(tick, (tick - c) * 1.12 + c, arc_color, 2.0)



func _draw_heading(view: Vector2) -> void:
	var heading: float = jet.get_heading_degrees()
	var cx := view.x * 0.5
	var top := 62.0
	for offset in range(-60, 61, 5):
		if abs(offset) < 10:
			continue
		var deg := _wrap_deg(heading + offset)
		var x := cx + offset * 3.8
		var major := offset % 10 == 0
		_line(Vector2(x, top + 6.0), Vector2(x, top + (14.0 if major else 10.0)), GREEN, 1.4 if major else 1.0)
		if major:
			_text(Vector2(x - 16.0, top), "%03d" % int(deg), 13, GREEN, HORIZONTAL_ALIGNMENT_CENTER, 32.0)
	var box := Rect2(cx - 22, top - 12, 44, 26)
	_pen.draw_rect(box.grow(2), Color(INK, 0.55))
	_pen.draw_rect(box, GREEN, false, 1.5)
	_text(Vector2(cx - 22, top + 7), "%03d" % int(heading), 17, WHITE, HORIZONTAL_ALIGNMENT_CENTER, 44)


func _draw_flight_data(view: Vector2) -> void:
	# Beside the sights, or beside the map while that is open.
	var aside := AREA_MAP.SIDE * 0.5 + 24.0 if area_map.visible else 264.0
	var speed := view * 0.5 + Vector2(-aside - 106.0, 0)
	var alt := view * 0.5 + Vector2(aside, 0)
	_draw_readout(speed, "SPEED", "KM/H", int(jet.get_speed_kph()), 1)
	_draw_readout(alt, "ALT", "M", int(jet.get_altitude_m()), -1)

	var burning: bool = jet.afterburner_level > 0.5
	var thrust_color := AMBER if burning else GREEN
	_text(speed + Vector2(0, 39), "AB" if burning else "THR", 14, thrust_color)
	var bar := Rect2(speed + Vector2(36, 29), Vector2(62, 9))
	_pen.draw_rect(bar.grow(1.5), INK)
	_pen.draw_rect(bar, Color(GREEN, 0.22))
	bar.size.x *= jet.throttle
	_pen.draw_rect(bar, thrust_color)
	if jet.mouse_flight:
		_text(speed + Vector2(0, 60), "MOUSE", 14, AMBER)
	if jet.gear_down:
		_text(speed + Vector2(0, 81), "GEAR DOWN", 15, GREEN)
		_text(speed + Vector2(0, 99), "MAX 800", 12, DIM)
	var g: float = jet.get_g_load()
	var g_color := RED if g > 7.5 else AMBER if g > 5.0 else GREEN
	_text(alt + Vector2(0, 40), "%.1f G" % g, 16, g_color, HORIZONTAL_ALIGNMENT_RIGHT, 106)
	if jet.aoa > 0.05 or jet.limiter_off:
		_text(alt + Vector2(0, 60), "AOA %d" % rad_to_deg(jet.aoa), 16, AMBER, HORIZONTAL_ALIGNMENT_RIGHT, 106)


func _draw_readout(pos: Vector2, label: String, unit: String, value: int, side: int) -> void:
	var edge := pos if side > 0 else pos + Vector2(106, 0)
	var tip := edge + Vector2(106 * side, 0)
	var box := PackedVector2Array([
		edge + Vector2(0, -18), tip + Vector2(-16 * side, -18), tip,
		tip + Vector2(-16 * side, 18), edge + Vector2(0, 18), edge + Vector2(0, -18)
	])
	_pen.draw_colored_polygon(box, Color(INK, 0.36))
	_stroke(box, GREEN, 1.8)
	var origin := pos + Vector2(0 if side > 0 else 16, 0)
	_text(origin + Vector2(0, -25), label, 17, GREEN)
	_text(origin + Vector2(0, -25), unit, 11, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 90)
	_text(origin + Vector2(0, 9), str(value), 25, GREEN, HORIZONTAL_ALIGNMENT_CENTER, 90)


func _stroke(points: PackedVector2Array, color: Color, width := 1.6) -> void:
	_pen.draw_polyline(points, Color(INK, color.a * 0.8), width + 2.0, true)
	_pen.draw_polyline(points, color, width, true)


## The part of the radar that never changes. Godot keeps it after the first time.
func _draw_scope() -> void:
	var scope := Rect2(Vector2.ZERO, _scope.size)
	var c := RADAR_CENTER
	var grid := Color(GREEN, 0.56)
	_scope.draw_rect(scope, Color(INK, 0.65))
	_scope.draw_rect(scope.grow(1), INK, false, 2.0)
	_scope.draw_rect(scope, GREEN, false, 1.8)
	_scope.draw_line(Vector2(0.0, c.y), Vector2(scope.end.x, c.y), grid, 1.2)
	_scope.draw_line(Vector2(c.x, 0.0), Vector2(c.x, scope.end.y), grid, 1.2)
	for sixth in range(1, 4):
		var radius := sixth * RADAR_REACH / 6.0
		var cut := acos(minf((scope.end.y - c.y) / radius, 1.0))
		_scope.draw_arc(c, radius, PI * 0.5 + cut, TAU + PI * 0.5 - cut, 96, grid, 1.3, true)
	for side in [-1, 1]:
		_scope.draw_line(c, c + Vector2(side * scope.size.x * 0.5, -c.y), grid, 1.3, true)
	_text(Vector2(0, -9), "RADAR   %d KM" % int(radar_km), 14, GREEN, HORIZONTAL_ALIGNMENT_LEFT, -1.0, _scope)
	_scope.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -10), c + Vector2(7, 8), c + Vector2(0, 5), c + Vector2(-7, 8)]), GREEN)


static func _distance_text(metres: float) -> String:
	return "%d m" % int(metres) if metres < 10000.0 else "%.1f km" % (metres * 0.001)


## Zoom out until somebody hostile is on the radar, and back in when they come close.
func _zoom_radar() -> void:
	var nearest := INF
	for node in get_tree().get_nodes_in_group("targets"):
		if node.get("alive") != false:
			nearest = minf(nearest, Vector2(node.global_position.x - jet.global_position.x, node.global_position.z - jet.global_position.z).length())
	var wanted := RADAR_RANGES[0]
	if nearest < INF:
		for reach in RADAR_RANGES:
			wanted = reach
			if nearest < reach * 1000.0 * (RADAR_ZOOM_SLACK if reach < radar_km else 1.0):
				break
	if wanted == radar_km:
		return
	radar_km = wanted
	jet.battle.blip_time = 0.4 * radar_km / RADAR_RANGES[0]
	_scope.queue_redraw()


## Everything that moves on the radar, RADAR_RATE times a second. All filled marks go to the
## GPU in one call and all strokes of a kind in another, which matters with a hundred jets.
func _draw_blips() -> void:
	if jet.dead:
		return
	var heading := deg_to_rad(jet.get_heading_degrees())
	for i in 4:
		var axis := Vector2.UP.rotated(i * PI * 0.5 - heading)
		_text(RADAR_CENTER + axis * 86 + Vector2(-10, 6), "NESW"[i], 16, GREEN, HORIZONTAL_ALIGNMENT_CENTER, 20, _blips)
	var to_scope := _to_scope(heading)
	var battle: Node3D = jet.battle
	if battle.is_large():
		for far in [[battle.allied_blips, CYAN], [battle.hostile_blips, RED]]:
			if not far[0].is_empty():
				_blips.draw_multiline(to_scope * far[0], far[1], 2.0)

	var tracked: Node3D = jet.targeting.tracked
	var fills := PackedVector2Array() # Three points and three colors for each triangle.
	var fill_colors := PackedColorArray()
	var strokes := PackedVector2Array() # Two points and one color for each line.
	var stroke_colors := PackedColorArray()
	var ring := Vector2.INF
	for node in _radar_contacts("targets") + _radar_contacts("allies"):
		if not is_instance_valid(node) or node.get("alive") == false:
			continue
		var at: Vector3 = node.global_position
		var place := to_scope * Vector2(at.x, at.z)
		if place.distance_squared_to(RADAR_CENTER) > RADAR_REACH * RADAR_REACH:
			continue
		var pos := _radar_position(RADAR_CENTER, RADAR_SCOPE, place - RADAR_CENTER)
		var clipped := not pos.is_equal_approx(place)
		var color := CYAN if node.is_in_group("allies") else RED
		var shape: PackedVector2Array
		if node.is_aircraft:
			var nose: Vector3 = -node.global_basis.z
			var axis := to_scope.basis_xform(Vector2(nose.x, nose.z)).normalized()
			var wing := axis.orthogonal() * 4.0
			shape = [pos + axis * 7, pos - axis * 5 + wing, pos - axis * 5 - wing]
		else:
			if not node.needs_lock and node != tracked:
				color = AMBER
			if node.get("massed") == true:
				if clipped:
					continue
				shape = [pos + Vector2(-2, -2), pos + Vector2(2, -2), pos + Vector2(2, 2), pos + Vector2(-2, 2)]
			else:
				shape = [pos + Vector2(-4, -4), pos + Vector2(4, -4), pos + Vector2(4, 4), pos + Vector2(-4, 4)]
		if clipped:
			for i in shape.size():
				strokes.append(shape[i])
				strokes.append(shape[(i + 1) % shape.size()])
				stroke_colors.append(color)
		else:
			for i in range(1, shape.size() - 1):
				for corner in [0, i, i + 1]:
					fills.append(shape[corner])
					fill_colors.append(color)
		if node == tracked:
			ring = pos
	if not fills.is_empty():
		RenderingServer.canvas_item_add_triangle_array(_blips.get_canvas_item(), PackedInt32Array(range(fills.size())), fills, fill_colors)
	if not strokes.is_empty():
		_blips.draw_multiline_colors(strokes, stroke_colors, 1.6)
	if ring != Vector2.INF:
		_blips.draw_arc(ring, 8.0, 0.0, TAU, 24, WHITE, 1.6)
	var missiles := _missile_strokes(to_scope)
	if not missiles.is_empty():
		_blips.draw_multiline(missiles, WHITE, 3.0)
	if waypoint != null:
		var pos := _radar_position(RADAR_CENTER, RADAR_SCOPE, to_scope * Vector2(waypoint.x, waypoint.z) - RADAR_CENTER)
		_blips.draw_polyline([pos + Vector2(0, -6), pos + Vector2(6, 0), pos + Vector2(0, 6), pos + Vector2(-6, 0), pos + Vector2(0, -6)], AMBER, 2.0)


## Turns a place in the world, seen from above, into one on the radar.
func _to_scope(heading: float) -> Transform2D:
	var here := Vector2(jet.global_position.x, jet.global_position.z)
	return Transform2D(-heading, Vector2.ONE * RADAR_REACH / (radar_km * 1000.0), 0.0, RADAR_CENTER) * Transform2D(0.0, -here)


## Two points for every missile on the scope, whoever fired it. One that chases the player
## stays at the edge when it is farther out.
func _missile_strokes(to_scope: Transform2D) -> PackedVector2Array:
	var strokes := PackedVector2Array()
	for missile in jet.battle.missiles():
		var at: Vector3 = missile.global_position if missile is Node3D else missile.position
		var place := to_scope * Vector2(at.x, at.z)
		if not RADAR_SCOPE.has_point(place):
			if not is_same(missile.target, jet):
				continue
			place = _radar_position(RADAR_CENTER, RADAR_SCOPE, place - RADAR_CENTER)
		var axis := to_scope.basis_xform(Vector2(missile.direction.x, missile.direction.z)).normalized() * 6.5
		strokes.append(place - axis)
		strokes.append(place + axis)
	return strokes


## Contacts to draw one by one. In a large battle that is the detailed jets and the surface units.
## The rest use far_marker.gdshader in the view and the blips of the battle on the radar.
func _contacts(group: StringName) -> Array:
	if not jet.battle.is_large():
		return get_tree().get_nodes_in_group(group)
	_sort_surface()
	return jet.battle.near.filter(func(node): return node.is_in_group(group)) + _surface[group]


## The same for the radar, which reaches farther.
func _radar_contacts(group: StringName) -> Array:
	if not jet.battle.is_large():
		return get_tree().get_nodes_in_group(group)
	_sort_surface()
	return jet.battle.near.filter(func(node): return node.is_in_group(group)) + _surface_on_radar[group]


## An army has hundreds of units, and most are too far away to draw. Looking at each of them several
## times in a frame would take longer than the rest of the HUD, so they are sorted now and then.
func _sort_surface() -> void:
	var now: float = jet.battle.now
	if now >= _sorted_at and now < _sorted_at + SORT_TIME:
		return
	_sorted_at = now
	_surface = {&"targets": [], &"allies": []}
	_surface_on_radar = {&"targets": [], &"allies": []}
	var here := jet.global_position
	for node in get_tree().get_nodes_in_group("surface"):
		var group: StringName = &"allies" if node.is_in_group(&"allies") else &"targets" if node.is_in_group(&"targets") else &""
		if group.is_empty():
			continue
		var distance: float = node.global_position.distance_to(here)
		var massed: bool = node.get("massed") == true
		if not massed or distance < MASSED_RANGE + SORT_MARGIN:
			_surface[group].append(node)
		if not massed or distance < radar_km * 1000.0 + SORT_MARGIN:
			_surface_on_radar[group].append(node)


func _radar_position(center: Vector2, scope: Rect2, offset: Vector2) -> Vector2:
	# Fit distant contacts to the bezel without changing their bearing.
	var bounds := scope.grow(-12)
	var edge := Vector2(bounds.end.x if offset.x > 0 else bounds.position.x,
			bounds.end.y if offset.y > 0 else bounds.position.y)
	var ratio := offset / (edge - center)
	return center + offset / maxf(1.0, maxf(ratio.x, ratio.y))


func _draw_target(view: Vector2) -> void:
	const ALLY_RANGE := 6500.0
	var hostile_range: float = jet.stage.marker_range
	var targeting := jet.get_node("Targeting")
	var tracked = targeting.tracked

	for ally in _contacts("allies"):
		if not is_instance_valid(ally) or ally.dead or camera.is_position_behind(ally.global_position):
			continue
		var distance := jet.global_position.distance_to(ally.global_position)
		if ally.get("massed") == true:
			_draw_massed(view, ally, distance, CYAN)
			continue
		var pos := camera.unproject_position(ally.current_position())
		# Jets on the ground of an airfield stand close together, so they only show up close.
		if distance > (400.0 if ally.get("run") else ALLY_RANGE) or not Rect2(Vector2.ZERO, view).has_point(pos):
			continue
		_stroke(PackedVector2Array([pos + Vector2(-12, -5), pos + Vector2(0, -13), pos + Vector2(12, -5)]), CYAN, 2.0)
		var title: String = "ALLY" if ally.is_aircraft else ally.short_name
		for entry in guarded:
			if is_same(entry.unit, ally):
				title = entry.title
		_text(pos + Vector2(-80, -20), "%s  %d m" % [title, int(distance)], 13, CYAN, HORIZONTAL_ALIGNMENT_CENTER, 160)

	# Leave the combat sight clear of overlapping practice markers.
	var fighting: bool = is_instance_valid(tracked) and tracked.needs_lock
	var fighter_pos := Vector2.INF
	if fighting and not camera.is_position_behind(tracked.current_position()):
		fighter_pos = camera.unproject_position(tracked.current_position())
	for node in _contacts("targets"):
		if not is_instance_valid(node) or node.get("alive") == false:
			continue
		if node == tracked:
			continue
		var bandit: bool = node.needs_lock
		var dist: float = node.global_position.distance_to(jet.global_position)
		if node.get("massed") == true:
			_draw_massed(view, node, dist, GREEN)
			continue
		if dist > hostile_range or (not bandit and fighting and dist > 2000.0):
			continue
		if camera.is_position_behind(node.global_position):
			continue
		var pos := camera.unproject_position(node.current_position())
		if not bandit and fighting and (pos.distance_to(fighter_pos) < 116.0 or pos.distance_to(view * 0.5) < 70.0):
			continue
		if pos.x < -20.0 or pos.y < -20.0 or pos.x > view.x + 20.0 or pos.y > view.y + 20.0:
			continue
		var alpha := clampf(1.0 - smoothstep(hostile_range * 0.82, hostile_range, dist), 0.35, 1.0)
		var marker_color := Color(GREEN, 0.88 * alpha)
		var range_fraction := dist / hostile_range
		var box_half := lerpf(18.0, 10.0, range_fraction) if bandit else lerpf(22.0, 13.0, range_fraction)
		var box := Rect2(pos - Vector2.ONE * box_half, Vector2.ONE * box_half * 2.0)
		_pen.draw_rect(box, Color(INK, marker_color.a * 0.45), false, 2.8)
		_pen.draw_rect(box, marker_color, false, 1.4)
		if bandit and not node.is_aircraft:
			_text(pos + Vector2(-60.0, box_half + 13.0), node.short_name, 11, marker_color, HORIZONTAL_ALIGNMENT_CENTER, 120.0)
		elif not bandit:
			_text(pos + Vector2(-46.0, box_half + 13.0), _distance_text(dist), 10, marker_color, HORIZONTAL_ALIGNMENT_CENTER, 92.0)

	if not is_instance_valid(tracked) or tracked.get("alive") == false or not _in_view(tracked.current_position(), view):
		return
	var pos := camera.unproject_position(tracked.current_position())
	# This is the lock of the standard missiles. The special weapon has its own diamonds.
	var lock: float = 0.0 if jet.special_selected else targeting.lock_strength
	var locked := lock >= 1.0
	var color := SOFT_RED
	var size := 28.0 if locked else 32.0
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var p: Vector2 = pos + corner * size
		_line(p, p - Vector2(corner.x * 12.0, 0.0), color, 1.5)
		_line(p, p - Vector2(0.0, corner.y * 12.0), color, 1.5)
	var distance: float = tracked.current_position().distance_to(jet.global_position)
	# Beside the target, where it leaves the gun sight and the nose symbol clear.
	var label := pos + Vector2(size + 18.0, -3.0)
	if fighting:
		_text(label, tracked.short_name, 14, WHITE)
	_text(label + Vector2(0, 16), _distance_text(distance), 14, color)
	if tracked.is_aircraft and tracked.pilot:
		_draw_insignia(label + Vector2(11.0, 36.0), tracked.pilot.skill)
	if locked:
		_text(pos + Vector2(-70.0, -size - 15.0), "LOCK", 13, color, HORIZONTAL_ALIGNMENT_CENTER, 140.0)
	if lock > 0.0:
		_arc(pos, size + 9.0, -PI * 0.5, -PI * 0.5 + TAU * lock, 40, color, 1.6)


## Who flies the selected jet: one to three chevrons from Novice to Veteran, a star for an Ace, and
## a horned head for a Devil.
func _draw_insignia(at: Vector2, skill: int) -> void:
	if not INSIGNIA.has(skill):
		return
	var color: Color = INSIGNIA[skill]
	match skill:
		PILOT.Skill.ACE:
			_badge(_star_shape, at, color)
		PILOT.Skill.DEVIL:
			_badge(_devil_shape, at, color)
			for side: float in [-1.0, 1.0]: # Its eyes.
				_pen.draw_colored_polygon(PackedVector2Array([at + Vector2(side * 1.4, 1.2), at + Vector2(side * 5.2, -1.6), at + Vector2(side * 4.4, 2.2)]), INK)
		_:
			var count := skill - PILOT.Skill.NOVICE + 1
			for i in count:
				var y := (count - 1) * 2.5 - i * 5.0
				_stroke(PackedVector2Array([at + Vector2(-8.0, y + 3.0), at + Vector2(0.0, y - 3.0), at + Vector2(8.0, y + 3.0)]), color, 2.2)
	_text(at + Vector2(15.0, 5.0), PILOT.Skill.find_key(skill), 13, color)


func _badge(shape: PackedVector2Array, at: Vector2, color: Color) -> void:
	var points := Transform2D(0.0, at) * shape
	var closed := points.duplicate()
	closed.append(points[0])
	_pen.draw_polyline(closed, INK, 3.0, true)
	_pen.draw_colored_polygon(points, color)


static func _make_star() -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in 10:
		points.append(Vector2.UP.rotated(i * TAU / 10.0) * (10.0 if i % 2 == 0 else 4.2))
	return points


## One of many units in an army, with little more than a dot.
func _draw_massed(view: Vector2, unit: Node3D, distance: float, color: Color) -> void:
	if distance > MASSED_RANGE:
		return
	var at: Vector3 = unit.current_position()
	if camera.is_position_behind(at):
		return
	var pos := camera.unproject_position(at)
	if not Rect2(Vector2.ZERO, view).has_point(pos):
		return
	var share := distance / MASSED_RANGE
	color.a = lerpf(0.85, 0.3, share)
	if unit.is_enemy:
		var half := lerpf(11.0, 4.0, share)
		var corners: Array[Vector2] = [pos + Vector2(-half, -half), pos + Vector2(half, -half), pos + Vector2(half, half), pos + Vector2(-half, half)]
		for i in 4:
			_boxes.append(corners[i])
			_boxes.append(corners[(i + 1) % 4])
			_box_colors.append(color)
		if distance < MASSED_RANGE * 0.45:
			_text(pos + Vector2(-60.0, 24.0), unit.short_name, 11, color, HORIZONTAL_ALIGNMENT_CENTER, 120.0)
	else:
		var half := lerpf(7.0, 4.0, share)
		var tip := pos + Vector2(0.0, -12.0 - half * 0.6)
		_boxes.append_array([pos + Vector2(-half, -12.0), tip, tip, pos + Vector2(half, -12.0)])
		_box_colors.append_array([color, color])


func _in_view(point: Vector3, view: Vector2) -> bool:
	return not camera.is_position_behind(point) and Rect2(Vector2.ZERO, view).has_point(camera.unproject_position(point))


## Which way the selected target lies from the nose while it is out of view, as seen by the
## pilot: up means pull. ZERO when no arrow is needed.
func _turn_direction(view: Vector2) -> Vector2:
	var tracked: Variant = jet.targeting.tracked
	if not is_instance_valid(tracked) or tracked.get("alive") == false or _in_view(tracked.current_position(), view):
		return Vector2.ZERO
	var offset: Vector3 = (tracked.current_position() - jet.global_position) * jet.global_basis
	var side := Vector2(offset.x, -offset.y)
	# Straight behind, every way is as good. Pulling up is the fastest.
	return side.normalized() if side.length() > offset.length() * 0.02 else Vector2.UP


func _draw_turn_arrow(view: Vector2) -> void:
	var side := _turn_direction(view)
	if side == Vector2.ZERO:
		return
	var nose := _nose_point(view)
	var center := nose if nose != Vector2.INF else view * 0.5
	var arrow := Transform2D(side.angle(), center + side * 84.0) * PackedVector2Array([Vector2(32, 0), Vector2(-4, 16), Vector2(4, 0), Vector2(-4, -16)])
	arrow.append(arrow[0])
	_stroke(arrow, GREEN, 2.0)


## Where to go next. Off-screen points sit at the edge of the view, on the side to turn to.
func _draw_waypoint(view: Vector2) -> void:
	if waypoint == null:
		return
	var local: Vector3 = waypoint * camera.global_transform # Seen from the camera.
	var center := view * 0.5
	var pos := camera.unproject_position(waypoint)
	var half := center - Vector2(430.0, 150.0) # Clear of the radar and counters.
	if local.z > -1.0:
		pos = center + Vector2(-half.x if local.x < 0.0 else half.x, 0.0)
	else:
		var reach := (pos - center).abs() / half
		pos = center + (pos - center) / maxf(1.0, maxf(reach.x, reach.y))
	_diamond(pos, 13.0, AMBER, 2.2)
	var distance: float = jet.global_position.distance_to(waypoint)
	_text(pos + Vector2(-90, -22), waypoint_title, 14, AMBER, HORIZONTAL_ALIGNMENT_CENTER, 180)
	_text(pos + Vector2(-90, 32), "%.1f km" % (distance * 0.001), 13, AMBER, HORIZONTAL_ALIGNMENT_CENTER, 180)


func _diamond(pos: Vector2, size: float, color: Color, width: float) -> void:
	_stroke(PackedVector2Array([pos + Vector2(0, -size), pos + Vector2(size, 0), pos + Vector2(0, size), pos + Vector2(-size, 0), pos + Vector2(0, -size)]), color, width)


func damage_percent() -> int:
	return 100 if jet.dead else roundi(100.0 * (jet.max_health - jet.health) / jet.max_health)


func _draw_stores(view: Vector2) -> void:
	var origin := view - MARGIN - Vector2(198, 238)
	var gun := jet.get_node("Gun")
	var launcher := jet.get_node("Launcher")
	var damage := damage_percent()
	var damage_color := RED if damage >= 75 else AMBER if damage >= 50 else GREEN
	var missile_color := GREEN if launcher.can_fire() else AMBER
	var special: Node3D = jet.special
	# The missile button fires the one in the frame.
	var chosen := Rect2(origin + Vector2(-12, -26 if jet.special_selected else -60), Vector2(202, 34))
	_pen.draw_rect(chosen, Color(GREEN, 0.14))
	_pen.draw_rect(chosen, Color(GREEN, 0.9), false, 1.6)
	_draw_counter(origin, special.rules.code, str(special.ammo), RED if special.ammo == 0 else GREEN if special.can_fire() else AMBER)
	if special.ammo > 0 and special.loaded_count() == 0:
		var bar := Rect2(origin + Vector2(76, -12), Vector2(42, 6))
		_pen.draw_rect(bar, Color(AMBER, 0.25))
		_pen.draw_rect(Rect2(bar.position, Vector2(bar.size.x * special.readiness(), bar.size.y)), AMBER)
	_draw_counter(origin - Vector2(0, 68), "GUN", str(gun.ammo), RED if gun.ammo == 0 else GREEN)
	_draw_counter(origin - Vector2(0, 34), "MSL", str(launcher.ammo), missile_color)
	var cooling := not is_zero_approx(jet.flare_cooldown)
	var status := "%.1fs" % (ceilf(jet.flare_cooldown * 10.0) / 10.0) if cooling else "READY"
	_draw_counter(origin + Vector2(0, 34), "FLR", status, AMBER if cooling else GREEN)
	_draw_counter(origin + Vector2(0, 68), "DMG", "%d%%" % damage, damage_color)
	if not launcher.can_fire():
		_text(origin + Vector2(70, -34), "RLD", 16, AMBER)

	var nose := origin + Vector2(88, 94)
	_draw_airframe(nose, damage)
	for i in launcher.hardpoints.size():
		var side := signf(launcher.hardpoints[i].position.x)
		var mount := nose + Vector2(side * 80, 42)
		var loaded: bool = launcher.rail_loaded(i)
		var color := Color(DIM, 0.5) if jet.dead else GREEN if loaded else AMBER
		_pen.draw_set_transform(mount)
		_pen.draw_colored_polygon(_missile_shape, Color(INK, 0.72))
		if not jet.dead:
			for part in _filled_region(_missile_shape, 91, launcher.readiness(i)):
				_pen.draw_colored_polygon(part, Color(color, 0.7))
		_stroke(_missile_shape, color, 1.5)
	_pen.draw_set_transform(Vector2.ZERO)
	if _damage_flash > 0.0:
		var strength := _damage_flash / 0.45
		_pen.draw_rect(Rect2(Vector2.ZERO, view).grow(-4), Color(RED, strength * 0.8), false, 8.0)


func _draw_counter(pos: Vector2, label: String, value: String, color: Color) -> void:
	_text(pos, label, 24, GREEN)
	_text(pos, value, 25, color, HORIZONTAL_ALIGNMENT_RIGHT, 178)


func _filled_region(shape: PackedVector2Array, height: float, level: float) -> Array[PackedVector2Array]:
	if level <= 0.0:
		return []
	if level >= 1.0:
		return [shape]
	var y := height * (1.0 - level)
	var mask := PackedVector2Array([Vector2(-80, y), Vector2(80, y), Vector2(80, height), Vector2(-80, height)])
	return Geometry2D.intersect_polygons(shape, mask)


func _draw_airframe(nose: Vector2, damage: int) -> void:
	if _icon_id != jet.aircraft_spec.id:
		_icon_id = jet.aircraft_spec.id
		_icon = AIRFRAME_ICON.new(_icon_id)
	if is_instance_valid(jet.model): # A wreck takes the model with it.
		_icon_sweep = jet.model.sweep()
	_pen.draw_set_transform(nose)
	var shape := _icon.outline(_icon_sweep)
	_pen.draw_colored_polygon(shape, Color(INK, 0.76))
	_pen.draw_colored_polygon(shape, Color(GREEN, 0.25))
	for part in _filled_region(shape, _icon.height, damage * 0.01):
		_pen.draw_colored_polygon(part, Color(RED, 0.94))
	var pen := WHITE if damage > 0 else GREEN
	_stroke(shape, RED if damage == 100 else GREEN, 1.9)
	# Canopy, spine, control surfaces and exhaust.
	_pen.draw_polyline(_icon.canopy, pen, 1.4, true)
	_pen.draw_line(_icon.canopy[_icon.canopy.size() / 2], Vector2(0, _icon.spine), pen, 1.2, true)
	for side in [-1, 1]:
		_pen.draw_set_transform(nose, 0, Vector2(side, 1))
		for line in _icon.details:
			_pen.draw_polyline(line, pen, 1.2, true)
	_pen.draw_line(Vector2(-5, _icon.height - 10), Vector2(5, _icon.height - 10), pen, 1.4, true)


func _draw_warnings(view: Vector2) -> void:
	var flashing := 0.83 + 0.17 * sin(_flicker * 12.0)
	var c := Vector2(view.x * 0.5, view.y * 0.66)
	var warnings: Array[String] = []
	if _inbound:
		var banner := Rect2(c - Vector2(135, 25), Vector2(270, 38))
		_pen.draw_rect(banner, Color("410909ed"))
		_pen.draw_rect(banner, Color(RED, flashing), false, 2.5)
		_text(c + Vector2(-135, 2), "MISSILE INBOUND", 21, WHITE, HORIZONTAL_ALIGNMENT_CENTER, 270)
		c.y += 38.0
	if _result_time > 0.0:
		var pos := Vector2(view.x * 0.5, view.y * 0.5 - 160.0)
		var alpha := minf(_result_time * 4.0, 1.0)
		var color := Color(GREEN if _missile_hit else AMBER, alpha)
		var box := Rect2(pos - Vector2(95, 24), Vector2(190, 34))
		_pen.draw_rect(box, Color(INK, alpha * 0.92))
		_pen.draw_rect(Rect2(box.position, Vector2(4, box.size.y)), color)
		_text(pos - Vector2(95, 0), "MISSILE HIT" if _missile_hit else "MISSILE MISSED", 18, color, HORIZONTAL_ALIGNMENT_CENTER, 190)
	if jet.limiter_off:
		_text(Vector2(c.x - 250.0, view.y * 0.5 + 176.0), "AOA LIMITER OFF", 17, Color(AMBER, flashing), HORIZONTAL_ALIGNMENT_CENTER, 500.0)
	if _switch_time > 0.0:
		var weapon: String = jet.special.rules.name if jet.special_selected else "STANDARD MISSILES"
		_text(Vector2(c.x - 250.0, view.y * 0.5 + 200.0), weapon, 17, Color(GREEN, minf(_switch_time * 3.0, 1.0)), HORIZONTAL_ALIGNMENT_CENTER, 500.0)
	elif jet.special.refusal:
		_text(Vector2(c.x - 250.0, view.y * 0.5 + 200.0), "%s  %s" % [jet.special.rules.code, jet.special.refusal], 17, AMBER, HORIZONTAL_ALIGNMENT_CENTER, 500.0)
	if area_time < INF:
		_draw_area_warning(view, flashing)
	elif jet.out_of_bounds:
		warnings.append("OUT OF BOUNDS - TURN BACK")
	if jet.too_high:
		warnings.append("CEILING")
	if jet.stalling:
		warnings.append("STALL")
	elif cockpit_feedback.low_speed:
		warnings.append("LOW SPEED")
	if cockpit_feedback.pull_up:
		warnings.append("PULL UP")
	elif cockpit_feedback.terrain:
		warnings.append("TERRAIN")
	var y := c.y
	for warning in warnings:
		_text(Vector2(c.x - 250.0, y), warning, 17, Color(RED, flashing), HORIZONTAL_ALIGNMENT_CENTER, 500.0)
		y += 24.0


## In a mission, staying away fails it, so this warning is hard to miss.
func _draw_area_warning(view: Vector2, flashing: float) -> void:
	var banner := Rect2(view.x * 0.5 - 220.0, view.y * 0.25, 440.0, 76.0)
	_pen.draw_rect(banner, Color("410909ed"))
	_pen.draw_rect(banner, Color(RED, flashing), false, 2.5)
	_text(banner.position + Vector2(0, 29), "LEAVING THE MISSION AREA", 21, WHITE, HORIZONTAL_ALIGNMENT_CENTER, 440)
	_text(banner.position + Vector2(0, 60), "TURN BACK   %d" % ceili(area_time), 25, AMBER, HORIZONTAL_ALIGNMENT_CENTER, 440)


## Which square of the area map the player is in, over the right corner of the radar.
func _draw_sector(view: Vector2) -> void:
	var sector: String = jet.stage.sector(jet.global_position)
	if sector:
		_text(Vector2(MARGIN.x, view.y - MARGIN.y - RADAR_SIZE - 9.0), "AREA   " + sector, 14, Color(GREEN, 0.9), HORIZONTAL_ALIGNMENT_RIGHT, RADAR_SIZE)


func _draw_score(view: Vector2) -> void:
	_text(MARGIN + Vector2(0, 19), "SCORE  %05d" % Global.score, 24, GREEN)
	if objectives.is_empty():
		_text(MARGIN + Vector2(0, 50), objective_status, 20, GREEN)
	else:
		_draw_objectives()
	if not Settings.show_fps:
		return
	var fps := Engine.get_frames_per_second()
	var fps_color := GREEN if fps >= 50 else (AMBER if fps >= 30 else RED)
	_text(Vector2(view.x - MARGIN.x - 100, MARGIN.y + 18), "FPS %d" % fps, 14, fps_color, HORIZONTAL_ALIGNMENT_RIGHT, 100)


func _draw_objectives() -> void:
	var at := MARGIN + Vector2(0, 50)
	if time_left < INF:
		_text(at, "TIME LEFT  " + Campaign.clock(time_left), 20, RED if time_left < 15.0 else AMBER)
		at.y += 28.0
	for objective: OBJECTIVE in objectives:
		var color := GREEN
		var line := objective.text + ("  (OPTIONAL)" if objective.optional else "")
		match objective.state:
			OBJECTIVE.State.COMPLETE:
				color = Color(DIM, 0.6)
				line += "  -  DONE"
			OBJECTIVE.State.FAILED:
				color = RED
				line += "  -  FAILED"
		_text(at, line.to_upper(), 16, color)
		at.y += 24.0
	for entry in guarded:
		_draw_guarded(at, entry)
		at.y += 38.0


## Turns amber and red as the hull goes, and blinks when hit.
func _draw_guarded(at: Vector2, entry: Dictionary) -> void:
	if not is_instance_valid(entry.unit):
		return
	var share := clampf(entry.unit.health / entry.unit.max_health, 0.0, 1.0)
	var color := CYAN if share > 0.6 else AMBER if share > 0.3 else RED
	if entry.flash > 0.0 and fmod(entry.flash, 0.2) > 0.1:
		color = WHITE
	_text(at + Vector2(0, 4), entry.title, 16, color)
	_text(at + Vector2(0, 4), "%d%%" % ceili(share * 100.0), 16, color, HORIZONTAL_ALIGNMENT_RIGHT, GUARD_BAR.x)
	var bar := Rect2(at + Vector2(0, 11), GUARD_BAR)
	_pen.draw_rect(bar.grow(2.0), PANEL)
	_pen.draw_rect(Rect2(bar.position, Vector2(bar.size.x * share, bar.size.y)), color)
	_pen.draw_rect(bar.grow(2.0), Color(color, 0.7), false, 1.2)


func _draw_message(view: Vector2) -> void:
	if message_time <= 0.0:
		return
	var alpha := clampf(message_time, 0.0, 1.0)
	var c := Vector2(view.x * 0.5, view.y * 0.155)
	var lines := message.split("\n")
	var y := c.y
	for line in lines:
		_text(Vector2(c.x - 330.0, y), line, 21, Color(WHITE, alpha), HORIZONTAL_ALIGNMENT_CENTER, 660.0)
		y += 26.0


func _draw_help(view: Vector2) -> void:
	if help_time <= 0.0:
		return
	var alpha := clampf(help_time * 0.6, 0.0, 1.0)
	var panel := Rect2(MARGIN.x, view.y - MARGIN.y - RADAR_SIZE - 200, RADAR_SIZE, 158)
	_pen.draw_rect(panel, Color(0.01, 0.05, 0.04, 0.55 * alpha))
	_pen.draw_rect(panel, Color(0.4, 0.9, 0.6, 0.3 * alpha), false, 1.0)
	var lines := [
		"W/S  PITCH      A/D  ROLL",
		"Q/E  RUDDER     SHIFT  THROTTLE",
		"SPACE  MISSILE  X  SWITCH MISSILE",
		"RMB/F  CANNON  V  AOA LIMITER OFF" if jet.aircraft_spec.flight_profile.post_stall > 0.0 else "RMB/F  CANNON",
		"G / LSB  FLARES    N / RSB  MAP",
		"C  CAMERA   M  MOUSE FLIGHT",
		"R  RESPAWN  ESC  PAUSE & SETTINGS" if jet.respawns else "ESC  PAUSE & SETTINGS",
	]
	var y := panel.position.y + 24.0
	for line in lines:
		_text(Vector2(panel.position.x + 16.0, y), line, 12, Color(GREEN, alpha))
		y += 20.0


func _draw_crash(view: Vector2) -> void:
	_pen.draw_rect(Rect2(Vector2.ZERO, view), Color(0.25, 0.02, 0.01, 0.16))
	var c := Vector2(view.x * 0.5, view.y * 0.18)
	_text(Vector2(c.x - 300.0, c.y), "AIRFRAME LOST", 40, RED, HORIZONTAL_ALIGNMENT_CENTER, 600.0)
	if jet.respawns:
		_text(Vector2(c.x - 300.0, c.y + 40.0), "RECOVERY IN %.1f  -  R TO RESPAWN" % maxf(jet._respawn_left, 0.0), 15, WHITE, HORIZONTAL_ALIGNMENT_CENTER, 600.0)
