extends ColorRect
## A full-screen page with a title, a body and a row of actions. Every screen of the menu,
## the hangar, the pause menu and the mission report use this one layout.

const STYLE := preload("res://scripts/ui/style.gd")
const MARGIN := Vector2i(112, 64)

var title_label: Label
var subtitle_label: Label
## Left and right ends of the bottom row.
var back_actions: HBoxContainer
var next_actions: HBoxContainer


## Returns the column to fill between the title and the actions.
func _build_page(title: String, subtitle := "", shade := 0.80) -> VBoxContainer:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color(STYLE.INK, shade)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	margin.mouse_filter = MOUSE_FILTER_IGNORE
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, MARGIN.x)
	for side: String in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, MARGIN.y)
	add_child(margin)
	var column := _stack(margin, 28)

	var header := _stack(column, -4)
	title_label = _label(header, title, &"Title")
	subtitle_label = _label(header, subtitle, &"Caption")
	subtitle_label.visible = not subtitle.is_empty()

	var body := _stack(column, 20)
	body.size_flags_vertical = SIZE_EXPAND_FILL

	var actions := _line(column, 14)
	back_actions = _line(actions, 14)
	back_actions.size_flags_horizontal = SIZE_EXPAND_FILL
	next_actions = _line(actions, 14)
	return body


func _button(parent: Control, title: String, callback: Callable, width := 0, kind := &"") -> Button:
	var button := Button.new()
	button.text = title
	button.theme_type_variation = kind
	button.custom_minimum_size.x = width
	button.pressed.connect(func():
		AudioBank.play_ui("click")
		callback.call())
	parent.add_child(button)
	if parent == back_actions or parent == next_actions:
		_link_actions()
	return button


## Left and right step along the bottom row. On its own, the focus goes to whatever is nearest,
## which can be an option far above instead of the button at the other end.
func _link_actions() -> void:
	var row := back_actions.get_children() + next_actions.get_children()
	for i in range(1, row.size()):
		row[i - 1].focus_neighbor_right = row[i - 1].get_path_to(row[i])
		row[i].focus_neighbor_left = row[i].get_path_to(row[i - 1])


## A line of a list, such as the main menu. Pointing at it selects it.
func _entry(parent: Control, title: String, callback: Callable) -> Button:
	var entry := _button(parent, title, callback, 0, &"Entry")
	entry.alignment = HORIZONTAL_ALIGNMENT_LEFT
	entry.mouse_entered.connect(func():
		if not entry.disabled:
			entry.grab_focus())
	return entry


func _line(parent: Control, gap := 8) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", gap)
	line.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(line)
	return line


func _stack(parent: Control, gap := 8) -> VBoxContainer:
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", gap)
	stack.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(stack)
	return stack


func _panel(parent: Control, gap := 14) -> VBoxContainer:
	var panel := PanelContainer.new()
	parent.add_child(panel)
	return _stack(panel, gap)


## Kinds are Title, Heading and Caption, or none for plain text.
func _label(parent: Control, text: String, kind := &"", tint := Color.TRANSPARENT) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = kind
	if tint.a > 0.0:
		label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label


## Text that wraps inside its container.
func _paragraph(parent: Control, text: String, kind := &"") -> Label:
	var label := _label(parent, text, kind)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 200
	return label
