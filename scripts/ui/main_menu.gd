extends "res://scripts/ui/menu_page.gd"
## The title screen over a live dogfight, and the pages that open from it. Each way to fly has
## its own page, which prepares a sortie and hands over to the hangar.

const MENU_SKY := preload("res://scripts/world/menu_sky.gd")
const CAMPAIGN_MENU := preload("res://scripts/ui/campaign_menu.gd")
const ENDLESS_MENU := preload("res://scripts/ui/endless_menu.gd")
const WARFARE_MENU := preload("res://scripts/ui/warfare_menu.gd")
const BATTLEGROUND_MENU := preload("res://scripts/ui/battleground_menu.gd")
const SETTINGS_MENU := preload("res://scripts/ui/settings_menu.gd")
const FREE_FLIGHT := {"scene": "res://scenes/flight/free_flight.tscn", "title": "FREE FLIGHT", "aircraft": [],
	"detail": "Nine gates and twelve practice balloons. No enemies."}
const FRONT_OFFSET := 0.3 # Keeps the fight clear of the list on the left.
const IDLE_TIME := 6.0 # Seconds without any input until the list makes way for the battle.
const FADE_OUT := 1.2
const FADE_IN := 0.25
const STICK_DRIFT := 0.3 # Less than this is nobody's thumb.
const BACKDROP_VOLUME := -11.0 # The fight stays in the background.

var sky: MENU_SKY
## Effects ask the current scene for its battle.
var battle: Node3D:
	get: return sky.battle if sky else null
var entries := {} # Page name to its button.
var pages := {} # Page name to the page.
var _front := Control.new()
var _idle := 0.0
var _away := false # The list is hidden until somebody touches the controls.
var _fade: Tween
var _list: VBoxContainer
var _hint: Label
var _music := AudioStreamPlayer.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color.TRANSPARENT
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false
	sky = MENU_SKY.new()
	add_child(sky)
	_build_front()
	_add_page("campaign", "CAMPAIGN", "Story missions with objectives, radio calls and checkpoints.", CAMPAIGN_MENU)
	_add_page("endless", "ENDLESS DOGFIGHT", "Wave after wave of enemies. You choose both sides, the map and the weather.", ENDLESS_MENU)
	_add_page("warfare", "ENDLESS WARFARE", "Armies, fleets and jets fight over the whole map. Help your side take it.", WARFARE_MENU)
	_add_page("free_flight", "FREE FLIGHT", "A relaxed course of gates and practice balloons, on any map and at any time of day.", BATTLEGROUND_MENU)
	pages.free_flight.sortie = FREE_FLIGHT
	_add_ground("endless")
	_add_ground("warfare")
	_add_entry("hangar", "HANGAR", "Look at your aircraft up close and choose the one you fly.", _visit_hangar)
	_add_page("settings", "SETTINGS", "Graphics, sound and the list of controls.", SETTINGS_MENU)
	_add_entry("quit", "QUIT", "Leave the game.", get_tree().quit)
	# A missed turn in the hangar leads back to the page the flight was set up on.
	var flown := Global.sortie
	var from: String = flown.get("page", "")
	Global.sortie = {}
	if from in ["endless_ground", "warfare_ground"]:
		pages[from].sortie = flown
	if pages.has(from):
		open_page(from)
	else:
		_show_front("campaign")

	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"), BACKDROP_VOLUME)
	_music.bus = &"Music"
	_music.stream = AudioBank.stream("drone")
	_music.volume_db = -17.0
	add_child(_music)
	_music.play()


func _exit_tree() -> void:
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"), 0.0)
	_music.stop()
	_music.stream = null


func _build_front() -> void:
	_front.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_front.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_front)
	# Dark enough on the left to read the list over a bright sky.
	var fade := GradientTexture2D.new()
	fade.gradient = Gradient.new()
	fade.gradient.set_color(0, Color(STYLE.INK, 0.88))
	fade.gradient.set_color(1, Color(STYLE.INK, 0.0))
	fade.gradient.add_point(0.55, Color(STYLE.INK, 0.5))
	fade.height = 4
	var shade := TextureRect.new()
	shade.texture = fade
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.mouse_filter = MOUSE_FILTER_IGNORE
	shade.anchor_right = 0.5
	shade.anchor_bottom = 1.0
	_front.add_child(shade)

	var column := _stack(_front, 4)
	column.set_anchors_preset(PRESET_LEFT_WIDE)
	column.offset_left = MARGIN.x
	column.offset_top = MARGIN.y
	column.offset_bottom = -MARGIN.y
	column.custom_minimum_size.x = 470
	for word: Array in [["ABOVE", STYLE.TEXT], ["CLOUD", STYLE.ORANGE]]:
		var label := _label(column, word[0], &"Title", word[1])
		label.add_theme_font_size_override("font_size", 138)
		label.add_theme_constant_override("line_spacing", 0)
		label.custom_minimum_size.y = 116
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var gap := Control.new()
	gap.size_flags_vertical = SIZE_EXPAND_FILL
	column.add_child(gap)
	_list = _stack(column, 4)
	_hint = _paragraph(column, "", &"Caption")
	_hint.custom_minimum_size.y = 62
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM


func _add_entry(id: String, title: String, hint: String, action: Callable) -> void:
	var entry := _entry(_list, title, action)
	entry.add_theme_font_size_override("font_size", 36)
	entry.focus_entered.connect(func(): _hint.text = hint)
	entries[id] = entry


func _add_page(id: String, title: String, hint: String, script: GDScript) -> void:
	_add_entry(id, title, hint, open_page.bind(id))
	var page: Control = script.new()
	page.closed.connect(_show_front.bind(id))
	if not id in ["endless", "warfare"] and page.has_signal("chosen"):
		page.chosen.connect(func(sortie: Dictionary): _prepare(sortie.merged({"page": id}, true)))
	_place_page(id, page)


func _place_page(id: String, page: Control) -> void:
	if page is BATTLEGROUND_MENU:
		page.previewed.connect(sky.preview)
	add_child(page)
	pages[id] = page


## The second step of the endless modes, after both sides are set up.
func _add_ground(mode: String) -> void:
	var id := mode + "_ground"
	var ground := BATTLEGROUND_MENU.new()
	ground.mode = mode
	ground.closed.connect(open_page.bind(mode))
	ground.chosen.connect(func(sortie: Dictionary): _prepare(sortie.merged({"page": id}, true)))
	_place_page(id, ground)
	pages[mode].chosen.connect(func(sortie: Dictionary):
		ground.sortie = sortie
		open_page(id))


func open_page(id: String) -> void:
	_front.hide()
	for page: Control in pages.values():
		page.hide()
	if not pages[id] is BATTLEGROUND_MENU:
		sky.end_preview()
	sky.offset = 0.0
	pages[id].open()


func _show_front(focused: String) -> void:
	for page: Control in pages.values():
		page.hide()
	_front.show()
	sky.end_preview()
	_come_back()
	entries[focused].grab_focus.call_deferred()


# --- Left alone ---

func _process(delta: float) -> void:
	if _away or not _front.visible:
		return
	_idle += delta
	if _idle > IDLE_TIME:
		_away = true
		sky.offset = 0.0
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
		_fade_front(0.0, FADE_OUT)


func _input(event: InputEvent) -> void:
	if not _front.visible or not _is_deliberate(event):
		return
	# Whatever brings the list back does not press anything on it yet.
	if (_away or _front.modulate.a < 1.0) and not event is InputEventMouseMotion:
		get_viewport().set_input_as_handled()
	_come_back()


func _is_deliberate(event: InputEvent) -> bool:
	if event is InputEventJoypadMotion:
		return absf(event.axis_value) > STICK_DRIFT
	if event is InputEventMouseMotion:
		return not event.relative.is_zero_approx()
	return event.is_pressed()


func _come_back() -> void:
	_idle = 0.0
	sky.offset = FRONT_OFFSET
	if _away:
		_away = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_fade_front(1.0, FADE_IN)


func _fade_front(to: float, seconds: float) -> void:
	if _fade:
		_fade.kill()
	_fade = create_tween()
	_fade.tween_property(_front, "modulate:a", to, seconds)


func _prepare(sortie: Dictionary) -> void:
	Global.sortie = sortie
	Loading.to_hangar()


func _visit_hangar() -> void:
	_prepare({})


func _unhandled_input(event: InputEvent) -> void:
	if not (event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause")):
		return
	for id: String in pages:
		if pages[id].visible:
			AudioBank.play_ui("click")
			pages[id].closed.emit()
			return
