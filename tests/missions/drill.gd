extends "res://scripts/world/mission_world.gd"
## A mission for tests/missions.gd that uses every trigger, objective and failure.

signal called(number: int, text: String)

const START := Vector3(0, 900, 3000)

var log: Array[String] = []


func _phases() -> Dictionary:
	return {"approach": _approach, "escort": _escort, "race": _race}


func _approach() -> void:
	start_player(START)
	add_objective("approach", "Reach the area")
	add_objective("spare", "Do something extra", true)
	mark(Vector3(0, 900, 0), "AREA")
	on_timer(0.5, func(): log.append("timer"))
	on_timer(0.5, func(): log.append("tick")).repeats = true
	on_area(Vector3(0, 0, 0), 400.0, func():
		complete_objective("approach")
		next_phase())


func _escort() -> void:
	save_checkpoint()
	start_player(Vector3(0, 900, 0))
	add_objective("spare", "Do something extra", true)
	add_objective("escort", "Protect the transport")
	var transport := add_unit("transport", Skill.PILOT, "f15c", beside_player(Vector3(200, 0, 0)))
	protect(transport, "Transport")
	on_health_below(transport, 0.5, func(): log.append("hurt"))
	on_reached(transport, Vector3(3000, 900, 0), 100.0, func(): log.append("reached"))
	var bandits := add_squadron(6, Skill.NOVICE, "mig21bis", Vector3(0, 1200, -2500), START)
	on_destroyed(bandits, func(): log.append("thinned"), 2)
	on_destroyed(bandits, func():
		complete_objective("escort")
		next_phase())


func _race() -> void:
	save_checkpoint()
	start_player(Vector3(0, 900, 0))
	add_objective("race", "Beat the clock")
	limit_time(3.0)
	on_signal(called, next_phase)
