extends ColorRect
## A centered panel over a dimmed screen, with the look shared by the setup, campaign
## and mission report screens.

const ORANGE := Color("ff904d")
const CYAN := Color("62e5ed")
const RED := Color("ff8273")
const AMBER := Color("ffcc88")
const MUTED := Color("a2bfbd")
const FIELD := Color("193239")
const LINE := Color("355157")


func _build_frame() -> VBoxContainer:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color(0.01, 0.035, 0.05, 0.61)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	var frame := _box(Color("07161b"), LINE, 34, 30)
	frame.border_width_top = 3
	panel.add_theme_stylebox_override("panel", frame)
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 22)
	panel.add_child(column)
	return column


func _button(parent: Control, title: String, callback: Callable, width: int) -> Button:
	var button := Button.new()
	button.text = title
	button.pressed.connect(func():
		AudioBank.play_ui("click")
		callback.call())
	_style_button(parent, button, width)
	return button


func _style_button(parent: Control, button: Button, width: int) -> void:
	button.custom_minimum_size = Vector2(width, 42)
	button.add_theme_stylebox_override("normal", _box(FIELD, LINE))
	button.add_theme_stylebox_override("hover", _box(Color("244852"), MUTED))
	button.add_theme_stylebox_override("disabled", _box(Color("10262c"), Color("223c42")))
	var focus := _box(Color.TRANSPARENT, Color("ffcc88"))
	focus.set_border_width_all(2)
	button.add_theme_stylebox_override("focus", focus)
	parent.add_child(button)


func _box(bg: Color, border: Color, x := 8, y := 4) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_left = x
	style.content_margin_right = x
	style.content_margin_top = y
	style.content_margin_bottom = y
	return style


func _line(parent: Control, gap := 8) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", gap)
	parent.add_child(line)
	return line


func _label(parent: Control, title: String, size_px: int, tint := Color.WHITE) -> Label:
	var label := Label.new()
	label.text = title
	label.add_theme_font_size_override("font_size", size_px)
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label


func _make_primary(button: Button) -> void:
	button.custom_minimum_size.y = 52
	button.add_theme_font_size_override("font_size", 19)
	button.add_theme_stylebox_override("normal", _box(Color("b74914"), ORANGE))
	button.add_theme_stylebox_override("hover", _box(Color("da591c"), ORANGE))
