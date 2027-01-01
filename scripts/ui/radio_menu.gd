extends Control
## The radio to the own side in Endless Warfare. Each direction of the D-pad is one call, so the
## player can keep flying. It closes after a call, or by itself.

const OPEN_TIME := 7.0
const WIDTH := 400.0
const BUTTONS := {JOY_BUTTON_DPAD_UP: "land", JOY_BUTTON_DPAD_LEFT: "cover", JOY_BUTTON_DPAD_RIGHT: "attack", JOY_BUTTON_DPAD_DOWN: "close"}
const KEYS := {KEY_1: "land", KEY_2: "cover", KEY_3: "attack", KEY_KP_1: "land", KEY_KP_2: "cover", KEY_KP_3: "attack"}
const LINES := ["land", "cover", "attack", "close"]

var world: Node3D
var hud: CanvasLayer
var is_open := false
var _left := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	if not is_open:
		return
	_left -= delta
	if _left <= 0.0 or not _may_open():
		close()
	queue_redraw()


func _may_open() -> bool:
	return not world.jet.dead and world.front.running and not world.landing.is_busy()


func open() -> void:
	is_open = true
	_left = OPEN_TIME
	AudioBank.play_ui("click", 0.04, -6.0)
	queue_redraw()


func close() -> void:
	is_open = false
	queue_redraw()


## Before anything else, so that the D-pad does not move the gear meanwhile.
func _input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	if not is_open:
		if event.is_action_pressed("radio_menu") and _may_open():
			get_viewport().set_input_as_handled()
			open()
		return
	var call := ""
	if event is InputEventJoypadButton:
		call = BUTTONS.get(event.button_index, "")
	elif event.is_action_pressed("radio_menu"):
		call = "close"
	elif event is InputEventKey:
		call = KEYS.get(event.physical_keycode, "")
	if call:
		get_viewport().set_input_as_handled()
		close()
		AudioBank.play_ui("click", 0.04, -6.0)
		if call != "close":
			world.radio_call(call)


func _title(call: String) -> String:
	match call:
		"land":
			if world.landing.is_landing():
				return "CANCEL LANDING"
			var near: Node3D = world.front.nearest_airport(false, world.jet.global_position)
			return "REQUEST LANDING   %s  %.1f km" % [near.sector.title, near.position.distance_to(world.jet.global_position) * 0.001] if near else "REQUEST LANDING   NO OPEN AIRFIELD"
		"cover":
			return "COVER ME"
		"attack":
			var tracked: Variant = world.jet.targeting.tracked
			return "ATTACK MY TARGET   %s" % tracked.short_name if is_instance_valid(tracked) and tracked.alive else "ATTACK MY TARGET   NONE SELECTED"
	return "CLOSE"


func _draw() -> void:
	if not is_open:
		return
	var pad := Settings.active_pad >= 0
	var at: Vector2 = hud.MARGIN + Vector2(0.0, 300.0)
	var fade := minf(_left * 2.0, 1.0)
	draw_rect(Rect2(at, Vector2(WIDTH, 158.0)), Color(hud.INK, 0.72 * fade))
	draw_rect(Rect2(at, Vector2(3.0, 158.0)), Color(hud.CYAN, fade))
	hud._text(at + Vector2(18.0, 25.0), "RADIO", 15, Color(hud.CYAN, fade), HORIZONTAL_ALIGNMENT_LEFT, -1.0, self)
	for i in LINES.size():
		var line := at + Vector2(30.0, 54.0 + i * 29.0)
		if pad:
			var turn: float = [0.0, -PI * 0.5, PI * 0.5, PI][i]
			var arrow := Transform2D(turn, line + Vector2(0.0, -6.0)) * PackedVector2Array([Vector2(0, -8), Vector2(7, 5), Vector2(-7, 5)])
			draw_colored_polygon(arrow, Color(hud.WHITE, fade))
		else:
			hud._text(line - Vector2(6.0, 0.0), ["1", "2", "3", "B"][i], 17, Color(hud.WHITE, fade), HORIZONTAL_ALIGNMENT_LEFT, -1.0, self)
		hud._text(line + Vector2(22.0, 0.0), _title(LINES[i]), 17, Color(hud.GREEN if LINES[i] != "close" else hud.DIM, fade), HORIZONTAL_ALIGNMENT_LEFT, WIDTH - 60.0, self)
