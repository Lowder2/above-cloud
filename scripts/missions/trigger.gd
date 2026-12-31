extends RefCounted
## Fires once when its condition becomes true, or every time it does if "repeats" is set.
## mission_world.gd checks its triggers each physics tick and stops them when their phase
## ends, so callbacks always run between simulation steps and never while paused.

signal fired

var repeats := false
var active := true
var _condition: Callable
var _was_met := false
var _source: Signal
var _heard := false


func _init(condition := Callable()) -> void:
	_condition = condition if condition.is_valid() else _take_heard


## Wait for any signal, whatever its arguments.
func listen(source: Signal) -> void:
	_source = source
	_source.connect(_hear)


func _hear(..._arguments: Array) -> void:
	_heard = true


func _take_heard() -> bool:
	var heard := _heard
	_heard = false
	return heard


func poll() -> void:
	if not active:
		return
	var met: bool = _condition.call()
	var fires := met and not _was_met
	_was_met = met
	if fires:
		if not repeats:
			stop()
		fired.emit()


func stop() -> void:
	active = false
	if is_instance_valid(_source.get_object()) and _source.is_connected(_hear):
		_source.disconnect(_hear)
