extends Node
## The voice, tones and vibration that warn the player. A child of the HUD, so AI jets have none.
##
## One warning is spoken at a time. A more urgent one cuts in, and most others are dropped when they
## would come too late. The HUD shows the same warnings as text, from pull_up, terrain and low_speed.

signal cue_started(id: String)
signal pulse_requested(weak: float, strong: float, seconds: float)

@export_range(0.0, 1.0, 0.01) var voice_gain := 1.0
@export_range(0.0, 1.0, 0.01) var tone_gain := 1.0
@export_range(0.0, 1.0, 0.01) var vibration_gain := 0.8
@export var enabled := true

const BASE := "res://assets/audio/cockpit/"
const VOICE_DB := 3.0 # Lifts the recordings over the engine and the missile alarm.
const TONE_DB := 4.0
const LOOK_TIME := 0.1 # Between two looks at the ground ahead.
const LOOK_STEP := 0.1 # Seconds of flight between two points of the path.
const LOOK_AHEAD := 5.0
const LOOK_ROOM := 8.0 # Metres over the ground that already count as a crash.
const PULL_UP := Vector2(2.5, 3.2) # Seconds before the crash where the warning starts and ends.
const DIVE := -0.09 # Sine of the path. Whoever flies steeper has seen the ground, so no "Terrain".
## Radians between the nose and the flight path that count as a violent turn, and that end it. Only
## a jet without its AoA limiter gets there, and just holding the button does nothing.
const OVER_STRESS := Vector2(0.4, 0.12)
const LOW_SPEED := 1.1 # Times the stall speed, which is lower with the gear down.
## A jet that loses speed quickly is warned this many seconds before the stall, and the warning ends
## at the second time. Above SLOWING times the stall speed it is only a hard turn.
const STALL_IN := Vector2(1.5, 2.2)
const SLOWING := 1.5
const SLOWING_BLEND := 0.1 # Seconds to even out the loss of speed, as the cannon jolts the jet.
const LOW := Vector2(150.0, 500.0) # Metres over the ground that call "Altitude", and allow it again.
const FLARE_WAIT := 1.3 # Seconds that a missile may follow before the voice asks for flares.
const ONCE_WAIT := 2.0 # How late news such as damage may be spoken.
# Voice priority. The selected track owns the voice channel until a more urgent cue.
const RANK := {
	"pull_up": 100, "missile_inbound": 96, "missile": 96, "wave_off": 94,
	"stall": 92, "terrain": 90, "over_stress": 88, "over_stress_alt": 88,
	"sink_rate": 86, "countermeasures": 83, "critical_damage": 81, "turn_back": 76,
	"ceiling": 74, "radar_lock": 72, "low_speed": 70, "altitude": 68,
	"check_gear": 65, "gear_locked": 64, "reduce_speed": 63, "damage": 60,
	"gun_empty": 42, "weapon_empty": 41, "no_lock": 40, "reloading": 39,
	"ammo_low": 32, "missiles_low": 31,
}
# Each pulse is [time from onset, weak, strong, duration], in seconds.
# Even at full scale all patterns yield to existing cannon and missile hit rumble.
const PATTERNS := {
	"over_stress": [[0.0, 0.28, 0.75, 0.12], [0.23, 0.18, 0.53, 0.11]],
	"terrain": [[0.0, 0.24, 0.6, 0.18]],
	"wave_off": [[0.0, 0.3, 0.6, 0.14], [0.24, 0.3, 0.6, 0.14]],
	"check_gear": [[0.0, 0.3, 0.05, 0.075]],
	"missile_inbound": [[0.0, 0.75, 0.12, 0.065], [0.13, 0.75, 0.12, 0.065], [0.26, 0.75, 0.12, 0.065]],
	"pull_up": [[0.0, 0.24, 0.87, 0.25], [0.34, 0.25, 0.67, 0.14]],
	"stall": [[0.0, 0.58, 0.32, 0.09], [0.16, 0.46, 0.25, 0.08], [0.31, 0.36, 0.19, 0.08]],
	"turn_back": [[0.0, 0.28, 0.2, 0.13]],
	"ceiling": [[0.0, 0.23, 0.21, 0.14]],
	"critical_damage": [[0.0, 0.1, 0.61, 0.18]],
	"radar_lock": [[0.0, 0.42, 0.08, 0.12]],
	"gear_locked": [[0.0, 0.3, 0.05, 0.075]],
	"sink_rate": [[0.0, 0.22, 0.55, 0.12], [0.21, 0.22, 0.55, 0.12]],
}
const REFUSALS := {"NO LOCK": "no_lock", "EMPTY": "weapon_empty", "RELOADING": "reloading"}
# Inbound missiles, the stall, the seeker and the edge of the map have tones elsewhere.
const TONE := {"over_stress": "stress_double", "pull_up": "terrain_whoop", "terrain": "caution",
	"critical_damage": "caution", "sink_rate": "caution", "wave_off": "caution", "radar_lock": "lock_chirp"}
## Seconds between two calls while the danger lasts.
const REPEAT := {"pull_up": 2.1, "missile_inbound": 4.2, "stall": 3.3, "terrain": 4.0,
	"countermeasures": 5.0, "turn_back": 5.0, "ceiling": 6.0}
## And for those that are not repeated, or that the landing reports, before they may come again.
const REST := {"over_stress": 1.35, "radar_lock": 8.0, "altitude": 10.0, "check_gear": 6.0,
	"sink_rate": 3.0, "wave_off": 8.0}

## The jet is about to hit the ground.
var pull_up := false
## It flies toward higher ground.
var terrain := false
## It is close to a stall.
var low_speed := false

var _speech := AudioStreamPlayer.new()
var _tone := AudioStreamPlayer.new()
var _sounds := {}
var _settings: Node
var _active := ""
var _best := ""
var _pending := ""
var _prev := {}
var _next := {}
var _time := 0.0
var _busy_until := 0.0
var _onset := 0.0
var _stress_expiry := -1.0
var _once := {} # News that waits for a gap, and until when.
var _calls := {} # How often each warning was spoken, to vary the words.
var _look_in := 0.0
var _crash_in := INF # Seconds.
var _was_high := false
var _last_speed := -1.0
var _speed_loss := 0.0 # Metres per second, each second.
var _chased := 0.0 # Seconds that a missile has followed the jet.
var _pattern: Array = []
var _index := 0
var _previous_jet := 0
var _health := 1.0
var _gun := 1.0
var _msl := 1.0
var _pad := -1
var _motors := Vector2.ZERO


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	process_physics_priority = 10
	_settings = get_node_or_null("/root/Settings")
	for id in RANK:
		_sounds[id] = load(BASE + "voice/" + id + ".wav")
	for id in TONE.values():
		_sounds[id] = load(BASE + "tones/" + id + ".wav")
	add_child(_speech)
	add_child(_tone)
	_speech.bus = &"Voice"
	_tone.bus = &"SFX"


func is_speaking() -> bool:
	return _speech.playing


## A warning from elsewhere for the next physics tick, such as from landing.gd. It may come again in
## every tick while the danger lasts.
func post(id: String) -> void:
	if enabled and RANK.has(id) and is_inside_tree() and not get_tree().paused:
		if RANK[id] > RANK.get(_pending, 0):
			_pending = id


func _physics_process(delta: float) -> void:
	var hud = get_parent()
	var jet = hud.jet
	if not enabled or not hud.visible or not is_instance_valid(jet) or jet.dead \
			or jet.pilot != null or jet.autopilot != null or jet.run != null:
		reset()
		return
	if _previous_jet != jet.get_instance_id():
		var pending := _pending
		reset()
		_previous_jet = jet.get_instance_id()
		_pending = pending
	_time += delta
	_best = ""
	if not _pending.is_empty():
		_offer(_pending)
		_pending = ""

	_look_at_ground(jet, delta)
	_watch_speed(jet, delta)
	_state("pull_up", pull_up)
	_state("terrain", terrain)
	_state("missile_inbound", jet.missile_inbound())
	_chased = _chased + delta if jet.missile_inbound() else 0.0
	if _chased == 0.0:
		_calls.erase("missile_inbound")
	_state("countermeasures", _chased > FLARE_WAIT and jet.flare_cooldown <= 0.0)
	_state("radar_lock", not jet.missile_inbound() and _is_locked_on(jet))
	_state("stall", jet.stalling)
	# A missile is often the very reason for such a turn. Fit the call into the first gap after any
	# urgent one, but never once the turn is over.
	var turning: bool = _prev.get("over_stress", false)
	var stressed: bool = jet.aoa > (OVER_STRESS.y if turning else OVER_STRESS.x)
	if not stressed:
		_stress_expiry = -1.0
	elif not turning and _time >= _next.get("over_stress", 0.0):
		_stress_expiry = _time + 1.4
	_prev["over_stress"] = stressed
	if _stress_expiry >= _time:
		_offer("over_stress")
	_state("low_speed", low_speed and not jet.limiter_off and not stressed)
	_state("turn_back", hud.area_time < INF or jet.out_of_bounds)
	_state("ceiling", jet.too_high)
	var hp: float = jet.health / maxf(1.0, jet.max_health)
	var gun: float = float(jet.gun.ammo) / maxi(1, jet.gun.max_ammo)
	var msl: float = float(jet.launcher.ammo) / maxi(1, jet.launcher.max_ammo)
	if hp <= 0.25 and _health > 0.25:
		_once.erase("damage")
		_tell("critical_damage")
	elif hp <= 0.50 and _health > 0.50:
		_tell("damage")
	if gun <= 0.0 and _gun > 0.0:
		_once.erase("ammo_low")
		_tell("gun_empty")
	elif gun <= 0.10 and _gun > 0.10:
		_tell("ammo_low")
	if msl <= 0.10 and _msl > 0.10:
		_tell("missiles_low")
	for id: String in _once.keys():
		if _once[id] < _time:
			_once.erase(id)
		else:
			_offer(id)
	_health = hp
	_gun = gun
	_msl = msl
	var reason: String = jet.special.refusal if jet.special != null and jet.special_selected else ""
	if reason != _prev.get("refusal", "") and REFUSALS.has(reason):
		_offer(REFUSALS[reason])
	_prev["refusal"] = reason
	if _best == "low_speed" and (_prev.stall or _prev.missile_inbound or _prev.pull_up):
		# Never talk over a current escape warning, including its quiet repeat interval.
		_best = ""
	if not _best.is_empty() and (_time >= _busy_until or RANK[_best] > RANK.get(_active, 0)):
		_play(_best)
	_tick_pattern()


## Follow the path ahead, including the current turn, to where it meets the ground.
func _look_at_ground(jet: Node3D, delta: float) -> void:
	_look_in -= delta
	if _look_in <= 0.0:
		_look_in += LOOK_TIME
		var ground: Node = jet.battle.terrain
		var from: Vector3 = jet.global_position
		_crash_in = INF
		var ahead := LOOK_STEP
		while ahead <= LOOK_AHEAD and _crash_in == INF:
			var at: Vector3 = from + jet.path_ahead(ahead)
			if at.y < maxf(ground.clearance_height(at.x, at.z), 0.0) + LOOK_ROOM:
				_crash_in = ahead
			ahead += LOOK_STEP
		var height := from.y - maxf(ground.clearance_height(from.x, from.z), 0.0)
		if height > LOW.y:
			_was_high = true
		elif height < LOW.x and _was_high:
			_was_high = false
			if not jet.gear_down and _crash_in == INF: # Or a more urgent warning is on.
				_tell("altitude")
	# With the gear down the jet is meant to meet the ground. The landing has its own warnings.
	pull_up = not jet.gear_down and _crash_in < (PULL_UP.y if pull_up else PULL_UP.x)
	terrain = not jet.gear_down and not pull_up and _crash_in < INF and jet.velocity.normalized().y > DIVE


func _watch_speed(jet: Node3D, delta: float) -> void:
	if _last_speed >= 0.0:
		_speed_loss = lerpf((_last_speed - jet.speed) / delta, _speed_loss, exp(-delta / SLOWING_BLEND))
	_last_speed = jet.speed
	var stall: float = jet._stall_speed
	var left: float = (jet.speed - stall) / maxf(_speed_loss, 0.01)
	var soon: bool = jet.speed < stall * SLOWING and left < (STALL_IN.y if low_speed else STALL_IN.x)
	low_speed = not jet.stalling and (soon or jet.speed < stall * LOW_SPEED)


## Whether an enemy jet is ready to launch a missile at this one.
func _is_locked_on(jet: Node3D) -> bool:
	for hunter in jet.battle.hunters:
		if is_instance_valid(hunter) and not hunter.dead and is_same(hunter.targeting.tracked, jet) and hunter.targeting.lock_strength >= 1.0:
			return true
	return false


## News that is still worth hearing after a more urgent call.
func _tell(id: String) -> void:
	_once[id] = _time + ONCE_WAIT


func _state(id: String, present: bool) -> void:
	var entered: bool = present and not _prev.get(id, false)
	_prev[id] = present
	if entered or (present and REPEAT.has(id)):
		_offer(id)


func _offer(id: String) -> void:
	if _time >= _next.get(id, 0.0) and RANK[id] > RANK.get(_best, 0):
		_best = id


func _play(id: String) -> void:
	_stop_output()
	_active = id
	if id == "over_stress":
		_stress_expiry = -1.0
	_once.erase(id)
	_next[id] = _time + float(REPEAT.get(id, REST.get(id, 2.5)))
	_speech.stream = _sounds[_words(id)]
	_calls[id] = _calls.get(id, 0) + 1
	_onset = _time
	_busy_until = _time + _speech.stream.get_length() + 0.09
	if voice_gain > 0.0:
		_speech.volume_db = linear_to_db(voice_gain) + VOICE_DB
		_speech.play()
	if tone_gain > 0.0 and TONE.has(id):
		_tone.stream = _sounds[TONE[id]]
		_tone.volume_db = linear_to_db(tone_gain) + TONE_DB
		_tone.play()
	_pattern = PATTERNS.get(id, [])
	_index = 0
	cue_started.emit(id)


## The recording for a warning. A missile that stays behind the jet is only called "Missile" from
## then on, and the two deliveries of "Over stress" take turns.
func _words(id: String) -> String:
	var calls: int = _calls.get(id, 0)
	if id == "missile_inbound" and calls > 0:
		return "missile"
	if id == "over_stress" and calls % 2 == 1:
		return "over_stress_alt"
	return id


func _tick_pattern() -> void:
	if _index >= _pattern.size():
		return
	var elapsed := _time - _onset
	while _index < _pattern.size() and _pattern[_index][0] <= elapsed + 0.0001:
		var p: Array = _pattern[_index]
		_index += 1
		if vibration_gain <= 0.0 or elapsed >= p[0] + p[3]:
			continue
		var weak: float = p[1] * vibration_gain
		var strong: float = p[2] * vibration_gain
		pulse_requested.emit(weak, strong, p[3])
		if _settings != null and _settings.active_pad >= 0:
			_pad = _settings.active_pad
			_motors = Vector2(weak, strong)
			_settings.rumble(weak, strong, p[3])


func _stop_output() -> void:
	if is_instance_valid(_speech):
		_speech.stop()
		_tone.stop()
	if _pad >= 0 and Input.get_joy_vibration_strength(_pad).is_equal_approx(_motors):
		Input.stop_joy_vibration(_pad)
	_pad = -1
	_pattern = []
	_active = ""
	_busy_until = 0.0


func reset() -> void:
	if _previous_jet != 0 or not _active.is_empty():
		_stop_output()
		_previous_jet = 0
		_stress_expiry = -1.0
		_prev.clear()
		_next.clear()
		_once.clear()
		_calls.clear()
		_look_in = 0.0
		_crash_in = INF
		_was_high = false
		_chased = 0.0
		_last_speed = -1.0
		_speed_loss = 0.0
		_health = 1.0
		_gun = 1.0
		_msl = 1.0
		_time = 0.0
	_pending = ""
	pull_up = false
	terrain = false
	low_speed = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED and is_node_ready():
		_pending = ""
		_stress_expiry = -1.0
		_stop_output()


func _exit_tree() -> void:
	reset()
