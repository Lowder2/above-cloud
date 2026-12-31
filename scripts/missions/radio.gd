extends Node
## Plays a mission's radio lines one at a time. Lines run on simulation time, so they stop
## with a paused game and need no voice file.
##
## Urgent lines cut in. The line they interrupt starts over afterwards, unless it was chatter.
## Chatter is dropped when it repeats itself or would come too late to make sense.

## The line now on air, or null.
signal line_changed(line: Line)

enum Side { ALLY, ENEMY, COMMAND }
enum Priority { CHATTER, NORMAL, URGENT }

const GAP := 0.3 # Seconds of silence between lines.
const READING := Vector3(1.4, 0.055, 2.2) # Seconds per line, per character, and at least.
const CHATTER_WAIT := 3.0
const CHATTER_REPEAT := 12.0 # Seconds before the same chatter is heard again.
const DUCK_DB := -6.0 # Music under a line.
const DUCK_RATE := 24.0 # Decibels per second.

var on_air: Line
var queue: Array[Line] = []
var _dropped: Array[Line] = []
var _heard := {} # When each piece of chatter was last accepted, by ID.
var _clock := 0.0
var _spoken := 0.0
var _silence := 0.0
var _voice := AudioStreamPlayer.new()


class Line:
	## Also emitted for a line that was dropped, so nothing waits for it forever.
	signal finished
	var id: String
	var speaker: String
	var side: Side
	var text: String
	var seconds: float
	var priority: Priority
	var voice: AudioStream
	var _since: float


func _ready() -> void:
	_voice.bus = &"Voice"
	add_child(_voice)


func _exit_tree() -> void:
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), 0.0)


## "data" holds "from" and "text", and optionally "side", "priority", "seconds" and "voice",
## the path of a sound file.
func say(id: String, data: Dictionary) -> Line:
	var line := Line.new()
	line.id = id
	line.speaker = tr(data.from)
	line.text = tr(data.text)
	line.side = data.get("side", Side.ALLY)
	line.priority = data.get("priority", Priority.NORMAL)
	line.seconds = data.get("seconds", maxf(READING.x + READING.y * line.text.length(), READING.z))
	var file: String = data.get("voice", "")
	if file and ResourceLoader.exists(file):
		line.voice = load(file)
		line.seconds = maxf(line.seconds, line.voice.get_length())
	line._since = _clock
	if line.priority == Priority.CHATTER:
		if _clock - _heard.get(id, -INF) < CHATTER_REPEAT:
			_dropped.append(line)
			return line
		_heard[id] = _clock
	elif line.priority == Priority.URGENT and on_air and on_air.priority != Priority.URGENT:
		_interrupt()
	# After everything at least as important.
	var place := queue.size()
	while place > 0 and queue[place - 1].priority < line.priority:
		place -= 1
	queue.insert(place, line)
	return line


## Drop everything said or waiting so far, when events have overtaken it.
func clear() -> void:
	_dropped.append_array(queue)
	queue.clear()
	if on_air:
		_dropped.append(on_air)
		on_air = null
		_voice.stop()
		_silence = 0.0
		line_changed.emit(null)


## Match the sound to a line whose start was skipped over.
func catch_up() -> void:
	if on_air and _voice.playing:
		_voice.seek(_spoken)


func _interrupt() -> void:
	if on_air.priority == Priority.CHATTER:
		_dropped.append(on_air)
	else:
		queue.push_front(on_air)
	_voice.stop()
	on_air = null
	_silence = 0.0


func _physics_process(delta: float) -> void:
	_clock += delta
	# Dropped lines report here rather than in say(), once the caller could connect.
	var dropped := _dropped
	_dropped = []
	for line in queue.duplicate():
		if line.priority == Priority.CHATTER and _clock - line._since > CHATTER_WAIT:
			queue.erase(line)
			dropped.append(line)
	for line in dropped:
		line.finished.emit()
	if on_air:
		_spoken += delta
		if _spoken < on_air.seconds:
			return
		var done := on_air
		on_air = null
		_silence = GAP
		_voice.stop()
		done.finished.emit()
		if on_air == null and queue.is_empty():
			line_changed.emit(null)
		return
	_silence -= delta
	if _silence > 0.0 or queue.is_empty():
		return
	on_air = queue.pop_front()
	_spoken = 0.0
	if on_air.voice:
		_voice.stream = on_air.voice
		_voice.play()
	else:
		AudioBank.play_ui("click", 0.04, -10.0)
	line_changed.emit(on_air)


func _process(delta: float) -> void:
	var bus := AudioServer.get_bus_index("Music")
	var level := AudioServer.get_bus_volume_db(bus)
	AudioServer.set_bus_volume_db(bus, move_toward(level, DUCK_DB if on_air else 0.0, DUCK_RATE * delta))
