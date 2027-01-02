extends CanvasLayer
## What the player sees after landing in Endless Warfare: the choice between repairs and another
## aircraft beside the parked jet, and the dark screen in between. landing.gd runs it.

signal chosen(aircraft_id: String, special: int)
## The player is considering this aircraft, so it should stand there.
signal looked_at(aircraft_id: String)

const PAGE := preload("res://scripts/ui/menu_page.gd")
const CHOICE := preload("res://scripts/ui/choice_button.gd")
const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const STYLE := preload("res://scripts/ui/style.gd")

## From 0 to 1.
var darkness := 0.0:
	set(value):
		darkness = value
		_cover.modulate.a = value
		_cover.visible = value > 0.0

var service_button: Button
var change_button: Button
var go_button: Button
var weapon_choice := CHOICE.new()
var type_choice := CHOICE.new()
var paint_choice := CHOICE.new()

var _page := PAGE.new()
var _cover := ColorRect.new()
var _work := Label.new()
var _bar := ProgressBar.new()
var _wait := VBoxContainer.new()
var _wait_keys := Label.new()
var _state_label: Label
var _service := VBoxContainer.new()
var _change := VBoxContainer.new()
var _actions: HBoxContainer
var _weapon_text: Label
var _role: Label
var _types := CATALOG.by_type()
var _own := "" # The aircraft that has landed.
var _own_special := 0
var _id := ""
var _special := 0


func _ready() -> void:
	layer = 24 # Below radio subtitles and the pause menu.
	_build()
	_page.hide()
	_wait.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_wait.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_wait.offset_top = 56.0
	_wait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var notice := Label.new()
	notice.text = "RUNWAY IN USE, STAND BY"
	notice.theme_type_variation = &"Heading"
	for label: Label in [notice, _wait_keys]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_color_override("font_outline_color", STYLE.INK)
		label.add_theme_constant_override("outline_size", 8)
		_wait.add_child(label)
	_wait.hide()
	add_child(_wait)
	_cover.color = STYLE.INK
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cover)
	_work.theme_type_variation = &"Heading"
	_work.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_work.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_work.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cover.add_child(_work)
	_bar.show_percentage = false
	_bar.max_value = 1.0
	_bar.step = 0.001
	_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_bar.offset_left = -180.0
	_bar.offset_right = 180.0
	_bar.offset_top = 46.0
	_bar.offset_bottom = 50.0
	_cover.add_child(_bar)
	show_work("", 0.0)
	darkness = 0.0


func _build() -> void:
	add_child(_page)
	var body := _page._build_page("AIRFIELD", "", 0.0)
	_page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := _page._panel(body, 18)
	panel.get_parent().custom_minimum_size.x = 620
	panel.get_parent().size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_state_label = _page._label(panel, "", &"Caption")
	for list: VBoxContainer in [_service, _change]:
		list.add_theme_constant_override("separation", 10)
		panel.add_child(list)
	service_button = _page._entry(_service, "REPAIR AND REARM", _take_off)
	change_button = _page._entry(_service, "CHANGE AIRCRAFT", _open_change)
	_row(_change, "Aircraft", type_choice)
	_row(_change, "Paint", paint_choice)
	_role = _page._paragraph(_change, "", &"Caption")
	_role.custom_minimum_size.y = 26
	type_choice.chosen.connect(func(index: int): _pick(_types.values()[index][0].id))
	paint_choice.chosen.connect(func(index: int): _pick(_schemes()[index].id))
	panel.add_child(HSeparator.new())
	_row(panel, "Special weapon", weapon_choice)
	weapon_choice.chosen.connect(func(index: int):
		_special = index
		_refresh())
	_weapon_text = _page._paragraph(panel, "", &"Caption")
	_weapon_text.custom_minimum_size.y = 62
	_actions = _page._line(panel, 14)
	_page._button(_actions, "BACK", _close_change, 130)
	go_button = _page._button(_actions, "TAKE OFF", _take_off, 300, &"Primary")


func _row(parent: Control, title: String, choice: Button) -> void:
	var row := _page._line(parent, 20)
	_page._label(row, title).custom_minimum_size.x = 180
	row.add_child(choice)


func open(title: String, jet: CharacterBody3D) -> void:
	_page.title_label.text = title
	_own = jet.aircraft_spec.id
	_id = _own
	var list := CATALOG.specials(jet.aircraft_spec)
	_own_special = maxi(list.find_custom(func(rules): return rules.name == jet.special.rules.name), 0)
	_special = _own_special
	_state_label.text = "HULL %d%%      GUN %d      MISSILES %d      %s %d" % [roundi(100.0 * jet.health / jet.max_health), jet.gun.ammo, jet.launcher.ammo, jet.special.rules.code, jet.special.ammo]
	_service.show()
	_change.hide()
	_actions.hide()
	_refresh()
	_page.show()
	service_button.grab_focus.call_deferred()


func close() -> void:
	_page.hide()


func is_open() -> bool:
	return _page.visible


func take_focus() -> void:
	(go_button if _change.visible else service_button).grab_focus.call_deferred()


## Over the view of the fight, while another jet is on the runway.
func show_wait(shown: bool) -> void:
	_wait.visible = shown
	_wait_keys.text = "Right stick: look around    Y: next jet" if Settings.active_pad >= 0 else "Mouse: look around    Tab: next jet"


func show_work(text: String, share: float) -> void:
	_work.text = text
	_bar.value = share
	_bar.visible = not text.is_empty()


func _open_change() -> void:
	_service.hide()
	_change.show()
	_actions.show()
	_refresh()
	type_choice.grab_focus.call_deferred()


func _close_change() -> void:
	_change.hide()
	_actions.hide()
	_service.show()
	_pick(_own)
	_special = _own_special
	_refresh()
	change_button.grab_focus.call_deferred()


func _schemes() -> Array:
	return _types[CATALOG.get_by_id(_id).model_path.get_base_dir()]


func _pick(id: String) -> void:
	if id == _id:
		return
	if CATALOG.get_by_id(id).model_path.get_base_dir() != CATALOG.get_by_id(_id).model_path.get_base_dir():
		_special = 0
	_id = id
	looked_at.emit(id)
	_refresh()


func _refresh() -> void:
	var spec := CATALOG.get_by_id(_id)
	var names: Array[String] = []
	names.assign(_types.values().map(func(schemes): return schemes[0].short_name))
	type_choice.display(names, _types.keys().find(spec.model_path.get_base_dir()))
	names = []
	names.assign(_schemes().map(func(scheme): return scheme.name))
	paint_choice.display(names, _schemes().find_custom(func(scheme): return scheme.id == _id))
	_role.text = "%s  •  %s" % [spec.role, spec.propulsion]
	var weapons := CATALOG.specials(spec)
	names = []
	names.assign(weapons.map(func(rules): return rules.name))
	weapon_choice.display(names, _special)
	_weapon_text.text = "%s  %d rounds. %s" % [weapons[_special].code, weapons[_special].rounds, weapons[_special].text]
	go_button.text = "TAKE OFF IN THE %s" % spec.short_name


func _take_off() -> void:
	if darkness < 0.5:
		chosen.emit(_id, _special)
