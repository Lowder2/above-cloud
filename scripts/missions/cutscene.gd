extends Node
## A short scene filmed in the running world by a camera of its own.
##
## Build it with add_shot(), then hand it to play_cutscene() of the mission. The shots become
## an animation of the properties below. Units are known by name: "player", a name from
## add_unit(), or one put into "cast" for this scene.
##
## Meanwhile nobody fires, an autopilot flies the player's jet and nothing can hurt it.
## Skipping runs the rest of the scene behind a black screen, step by step but much faster.
## The world therefore always ends up exactly as if the scene had been watched.

## The scene is over, whether watched or skipped, and the player has control again.
signal finished

const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const TICKS := 60.0 # Physics steps per second.
const SKIP_HOLD := 0.7
const SKIP_SPEED := 16 # A power of two, which keeps the length of each step exact.
const FADE := 0.35
const BAR := 0.105 # Share of the screen height covered by each black bar.
const GROUND_ROOM := 6.0 # Least height of the camera above the ground.

## Whom the camera moves with. The offset is then relative to their heading: X right, Y up
## and Z behind. Without a name it is a place in the world.
var follow := ""
var offset := Vector3.ZERO
## Whom the camera looks at, off by "aim" in world directions. Without a name, "aim" is a place.
var look := ""
var aim := Vector3.ZERO
var zoom := 50.0 # Vertical field of view in degrees.
var shot := -1:
	set(value):
		_cut = _cut or value != shot
		shot = value

var cast := {} # Extra jets by name.
var camera := Camera3D.new()
var world: Node3D # Set by the mission.
var playing := false
var skipping := false
var _film := Animation.new()
var _projector := AnimationPlayer.new()
var _tracks := {}
var _shots := 0
var _tick := 0
var _cut := false
var _places := {} # Last known pose of each unit, in case it is lost during the scene.
var _route: Array[Vector3] = []
var _route_speed := 0.0
var _shield := 0.0 # Protection the player had before.
var _held := 0.0
var _holding := false
var _overlay := CanvasLayer.new()
var _cover := ColorRect.new()
var _bars: Array[ColorRect] = []
var _hint := Label.new()


func _init() -> void:
	process_physics_priority = 3 # After every jet has moved.
	_film.length = 0.0
	for property: String in ["follow", "look", "shot", "offset", "aim", "zoom"]:
		var track := _film.add_track(Animation.TYPE_VALUE)
		_film.track_set_path(track, ".:" + property)
		if property in ["follow", "look", "shot"]:
			_film.value_track_set_update_mode(track, Animation.UPDATE_DISCRETE)
		_tracks[property] = track


## Move the camera from one offset to another. "zoom" is the field of view at both ends.
func add_shot(seconds: float, follow_unit: String, from: Vector3, to: Vector3, look_unit: String, aim_at := Vector3.ZERO, zoom_range := Vector2(50.0, 50.0)) -> void:
	# Whole steps, with the keys between them, so no step ever sees a mix of two shots.
	var length := roundf(seconds * TICKS) / TICKS
	var start := maxf(_film.length - 0.5 / TICKS, 0.0)
	var end := _film.length + length - 0.6 / TICKS
	for key: Array in [["follow", follow_unit], ["look", look_unit], ["shot", _shots], ["offset", from], ["aim", aim_at], ["zoom", zoom_range.x]]:
		_film.track_insert_key(_tracks[key[0]], start, key[1])
	for key: Array in [["offset", to], ["aim", aim_at], ["zoom", zoom_range.y]]:
		_film.track_insert_key(_tracks[key[0]], end, key[1])
	_film.length += length
	_shots += 1


## Where the player's jet flies meanwhile. Without this it holds its course and speed.
func fly_player(points: Array[Vector3], speed := 0.0) -> void:
	_route = points
	_route_speed = speed


func _ready() -> void:
	_projector.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	add_child(_projector)
	var library := AnimationLibrary.new()
	library.add_animation("film", _film)
	_projector.add_animation_library("", library)
	add_child(camera)
	_build_overlay()


func _build_overlay() -> void:
	_overlay.layer = 22 # Above the HUD, below the subtitles.
	_overlay.visible = false
	add_child(_overlay)
	for edge in [Vector2(0.0, BAR), Vector2(1.0 - BAR, 1.0)]:
		var bar := ColorRect.new()
		bar.color = Color.BLACK
		bar.set_anchors_preset(Control.PRESET_FULL_RECT)
		bar.anchor_top = edge.x
		bar.anchor_bottom = edge.y
		_overlay.add_child(bar)
		_bars.append(bar)
	_hint.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hint.offset_right = -48.0
	_hint.offset_bottom = -34.0
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_hint.add_theme_font_size_override("font_size", 16)
	_overlay.add_child(_hint)
	_cover.color = Color(0.0, 0.0, 0.0, 0.0)
	_cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(_cover)
	for item: Control in _bars + [_cover, _hint]:
		item.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _exit_tree() -> void:
	_normal_speed() # These settings would outlast the mission.


# --- Running ---

func _physics_process(delta: float) -> void:
	if not playing:
		_begin()
	else:
		_tick += 1
		if _tick >= roundi(_film.length * TICKS):
			stop()
			finished.emit()
			return
		_projector.advance(delta)
	_place_camera()


func _begin() -> void:
	playing = true
	var jet: CharacterBody3D = world.jet
	_shield = jet.invulnerable
	jet.invulnerable = INF
	jet.autopilot = PILOT.new(PILOT.Difficulty.PILOT, jet.aircraft_spec.id, world.terrain)
	if _route.is_empty():
		var ahead := jet.global_position - jet.global_basis.z * 9000.0
		var flat := Vector2(ahead.x, ahead.z).limit_length(world.stage.radius - PILOT.EDGE_MARGIN - 1.0)
		_route = [Vector3(flat.x, minf(jet.global_position.y, world.stage.ceiling - PILOT.CEILING_MARGIN), flat.y)]
		_route_speed = maxf(jet.speed, 180.0)
	jet.autopilot.follow_route(_route, PILOT.ROUTE_RADIUS, _route_speed)
	jet.camera_rig.set_physics_process(false)
	world.battle.cease_fire = true
	world.battle.clear_missiles()
	world.battle.viewer = camera
	world.ocean.jet = camera
	world.hud.visible = false
	camera.near = jet.camera_rig.near
	camera.far = jet.camera_rig.far
	camera.cull_mask = jet.camera_rig.cull_mask
	camera.make_current()
	_overlay.visible = true
	_projector.play("film")
	_projector.advance(0.0)


## End the scene and give everything back. Does not emit "finished" by itself.
func stop() -> void:
	set_physics_process(false)
	if world.cutscene == self:
		world.cutscene = null
	if playing:
		playing = false
		var jet: CharacterBody3D = world.jet
		jet.autopilot = null
		jet.invulnerable = _shield
		jet.camera_rig.set_physics_process(true)
		jet.camera_rig.snap_to_jet()
		jet.camera_rig.make_current()
		world.battle.cease_fire = false
		world.battle.viewer = null
		world.ocean.jet = jet
		world.hud.visible = true
		_jump()
	for item: Control in _bars + [_hint]:
		item.hide()
	if skipping:
		_normal_speed()
		world.radio.catch_up()
	else:
		queue_free()


func skip() -> void:
	if not playing or skipping:
		return
	skipping = true
	_cover.color.a = 1.0
	_hint.hide()
	world.pause_menu.locked = true
	Engine.physics_ticks_per_second = int(TICKS) * SKIP_SPEED
	Engine.time_scale = SKIP_SPEED
	Engine.max_physics_steps_per_frame = SKIP_SPEED * 2
	for bus: String in ["SFX", "Voice"]:
		AudioServer.set_bus_mute(AudioServer.get_bus_index(bus), true)


func _normal_speed() -> void:
	if not skipping:
		return
	skipping = false
	world.pause_menu.locked = false
	Engine.physics_ticks_per_second = int(TICKS)
	Engine.time_scale = 1.0
	Engine.max_physics_steps_per_frame = 8
	for bus: String in ["SFX", "Voice"]:
		AudioServer.set_bus_mute(AudioServer.get_bus_index(bus), false)


func _process(delta: float) -> void:
	if skipping:
		return
	if not playing:
		# Fade back in after a skip.
		_cover.color.a -= delta / FADE
		if _tick > 0 and _cover.color.a <= 0.0:
			queue_free()
		return
	# Holding keeps a player who is still pressing the trigger from skipping by accident.
	if Input.is_action_just_pressed("ui_accept"):
		_holding = true
	elif not Input.is_action_pressed("ui_accept"):
		_holding = false
	_held = _held + delta if _holding else 0.0
	_hint.text = tr("HOLD %s TO SKIP") % ("A" if Settings.active_pad >= 0 else tr("ENTER"))
	_hint.modulate = Color(1.0, 1.0, 1.0, lerpf(0.55, 1.0, _held / SKIP_HOLD))
	if _held >= SKIP_HOLD:
		skip()


# --- Camera ---

func _place_camera() -> void:
	var spot := offset
	if follow:
		spot = _pose_of(follow) * offset
	spot.y = maxf(spot.y, maxf(world.terrain.clearance_height(spot.x, spot.z), 0.0) + GROUND_ROOM)
	var target := _pose_of(look).origin + aim if look else aim
	if spot.distance_squared_to(target) > 0.01:
		var up := Vector3.UP if absf(spot.direction_to(target).y) < 0.99 else Vector3.BACK
		camera.look_at_from_position(spot, target, up)
	camera.fov = zoom
	if _cut:
		_cut = false
		_jump()


## Everything that follows the view must arrive with it.
func _jump() -> void:
	world.battle.refocus()
	world.ocean.recenter()
	world.clouds.forget_history()


## Position and level heading of a unit.
func _pose_of(title: String) -> Transform3D:
	var jet: Variant = world.jet if title == "player" else cast.get(title, world.unit(title))
	if is_instance_valid(jet) and not jet.dead:
		var pose: Transform3D = _places.get(title, Transform3D.IDENTITY)
		pose.origin = jet.current_position()
		var forward := Vector3(-jet.global_basis.z.x, 0.0, -jet.global_basis.z.z)
		if forward.length() > 0.2: # Keep the last heading in a steep climb or dive.
			pose.basis = Basis.looking_at(forward)
		_places[title] = pose
	return _places.get(title, Transform3D.IDENTITY)
