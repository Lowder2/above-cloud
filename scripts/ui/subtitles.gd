extends CanvasLayer
## Shows the radio line on air. Separate from the HUD, so it also works during cutscenes.

const RADIO := preload("res://scripts/missions/radio.gd")
const HUD := preload("res://scripts/ui/hud.gd")
const COLORS := {RADIO.Side.ALLY: HUD.CYAN, RADIO.Side.ENEMY: HUD.RED, RADIO.Side.COMMAND: HUD.AMBER}
const WIDTH := 760.0

var _panel := PanelContainer.new()
var _speaker := Label.new()
var _text := Label.new()


func _ready() -> void:
	layer = 25 # Above the HUD and cutscene bars, below the pause menu.
	var anchor := VBoxContainer.new()
	anchor.set_anchors_preset(Control.PRESET_FULL_RECT)
	anchor.offset_bottom = -36.0
	anchor.alignment = BoxContainer.ALIGNMENT_END
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(anchor)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(HUD.INK, 0.78)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(12.0)
	_panel.add_theme_stylebox_override("panel", style)
	_panel.custom_minimum_size.x = WIDTH
	_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor.add_child(_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	_panel.add_child(column)
	_speaker.add_theme_font_size_override("font_size", 16)
	_text.add_theme_font_size_override("font_size", 23)
	_text.add_theme_color_override("font_color", HUD.WHITE)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for label: Label in [_speaker, _text]:
		label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED # The radio already did.
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(label)
	_panel.hide()


func show_line(line: RADIO.Line) -> void:
	_panel.visible = line != null
	if line:
		_speaker.text = line.speaker
		_speaker.add_theme_color_override("font_color", COLORS[line.side])
		_text.text = line.text
