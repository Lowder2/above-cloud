extends Button
## One of several choices between two arrows. Left and right step through them, and so does a
## click on either side. Enter or the A button goes on to the next and starts over at the end.

signal chosen(index: int)

const ARROW := Vector2(5.0, 8.0)
const INSET := 20.0

var choices: Array[String] = []
var index := 0
var _clicked_left := false


func _init() -> void:
	custom_minimum_size = Vector2(250, 42)
	size_flags_horizontal = SIZE_EXPAND_FILL
	clip_text = true
	pressed.connect(func():
		if _clicked_left:
			_step(-1)
		else:
			_go(wrapi(index + 1, 0, maxi(choices.size(), 1))))


## Show a choice without choosing it. Any title can stand in for it.
func display(names: Array[String], current: int, title := "") -> void:
	choices = names
	index = clampi(current, 0, maxi(names.size() - 1, 0))
	text = title if title else (names[index] if names else "")
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	_clicked_left = event is InputEventMouse and event.position.x < size.x * 0.35
	for side: Array in [[&"ui_left", -1], [&"ui_right", 1]]:
		if event.is_action_pressed(side[0], true):
			accept_event() # Or the focus would move on.
			_step(side[1])


func _step(by: int) -> void:
	_go(clampi(index + by, 0, maxi(choices.size() - 1, 0)))


func _go(to: int) -> void:
	if to != index:
		AudioBank.play_ui("click")
		chosen.emit(to)


func _draw() -> void:
	var color := get_theme_color("font_focus_color" if has_focus() else "font_color")
	for side: int in [-1, 1]:
		var ends_here := index == (0 if side < 0 else choices.size() - 1)
		var tip := Vector2(INSET if side < 0 else size.x - INSET, size.y * 0.5)
		var back := Vector2(-side * ARROW.x, ARROW.y)
		draw_polyline([tip + back, tip + Vector2(side * ARROW.x, 0.0), tip + Vector2(back.x, -back.y)], Color(color, 0.3 if ends_here else 1.0), 2.0, true)
