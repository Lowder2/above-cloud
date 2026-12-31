extends "res://scripts/world/mission_world.gd"
## A mission for tests/story.gd with a fight, a cutscene filmed far from it, and radio lines.

const START := Vector3(0, 1500, 4500)
const LINES := {
	"plain": {"from": "ONE", "text": "A plain line.", "seconds": 1.0},
	"second": {"from": "TWO", "side": RADIO.Side.ENEMY, "text": "Another plain line.", "seconds": 1.0},
	"urgent": {"from": "COMMAND", "side": RADIO.Side.COMMAND, "text": "Listen!", "seconds": 1.0, "priority": RADIO.Priority.URGENT},
	"chatter": {"from": "ONE", "text": "Nice shot.", "seconds": 1.0, "priority": RADIO.Priority.CHATTER},
	"gossip": {"from": "TWO", "text": "Did you see that?", "seconds": 1.0, "priority": RADIO.Priority.CHATTER},
	"missing": {"from": "ONE", "text": "This one has no recording.", "seconds": 0.5, "voice": "res://nowhere.wav"},
	"voiced": {"from": "ONE", "text": "This one does.", "seconds": 0.1, "voice": "res://assets/audio/explosion.wav"},
}

var log: Array[String] = []


func _phases() -> Dictionary:
	return {"quiet": _quiet, "fight": _fight, "after": _after}


func _lines() -> Dictionary:
	return LINES


func _quiet() -> void:
	start_player(START)


func _fight() -> void:
	start_player(START)
	limit_time(60.0)
	add_squadron(6, Skill.PILOT, "mig21bis", Vector3(0, 1700, 2000), START)
	add_squadron(5, Skill.PILOT, "f35a", Vector3(300, 1500, 4600), Vector3(300, 1500, 0), false)
	add_unit("actor", Skill.PILOT, "typhoon", Transform3D(Basis.IDENTITY, Vector3(-4800, 1400, 2500))).pilot.follow_route([Vector3(-4800, 1400, -4000)])


## Six seconds in three shots, the second one far from the player.
func film() -> CUTSCENE:
	var scene := CUTSCENE.new()
	scene.add_shot(2.0, "player", Vector3(-30, 5, -50), Vector3(-20, 5, -40), "player", Vector3.ZERO, Vector2(50, 40))
	scene.add_shot(2.0, "actor", Vector3(30, 5, -50), Vector3(20, 5, -40), "actor")
	scene.add_shot(2.0, "", Vector3(-4700, 1500, 1000), Vector3(-4700, 1500, 900), "actor")
	play_cutscene(scene)
	on_timer(1.0, func(): log.append("cue"))
	on_signal(scene.finished, func():
		log.append("finished")
		say("plain"))
	say("second")
	return scene


func _after() -> void:
	pass
