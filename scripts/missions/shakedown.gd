extends "res://scripts/world/mission_world.gd"
## A short mission that shows how phases, objectives, checkpoints, orders, radio lines, cutscenes and
## reinforcements work.

const RENDEZVOUS := Vector3(0, 900, 2200)
const WING := Vector3(50, 6, -65) # Slightly ahead, where the player can see them.
const LINES := {
	"start": {"from": "OVERWATCH", "side": RADIO.Side.COMMAND, "text": "Shakedown flight, your patrol area is marked. Head there and stay together."},
	"join": {"from": "VIPER 2", "text": "Two is on your right wing. Lead the way."},
	"bandits": {"from": "OVERWATCH", "side": RADIO.Side.COMMAND, "text": "Two bandits to the north, closing on you. Take them down."},
	"splash": {"from": "VIPER 2", "text": "Splash one!", "priority": RADIO.Priority.CHATTER},
	"reinforcements": {"from": "OVERWATCH", "side": RADIO.Side.COMMAND, "text": "New contacts from the east! Two fast movers!", "priority": RADIO.Priority.URGENT},
	"taunt": {"from": "BANDIT LEAD", "side": RADIO.Side.ENEMY, "text": "There they are. The leader is mine."},
	"leave": {"from": "OVERWATCH", "side": RADIO.Side.COMMAND, "text": "Another wave is on the way. Get out before it arrives."},
	"wingman_down": {"from": "OVERWATCH", "side": RADIO.Side.COMMAND, "text": "Viper 2 is down. You are on your own.", "priority": RADIO.Priority.URGENT},
}
const EXIT := Vector3(4600, 1000, 1800)
const NORTH := Vector3(0, 1200, -2200)
const EAST := Vector3(4200, 1300, -600)


func _phases() -> Dictionary:
	return {"ingress": _ingress, "intercept": _intercept, "egress": _egress}


func _lines() -> Dictionary:
	return LINES


func _ingress() -> void:
	start_player(Vector3(0, 640, 5820))
	add_objective("rendezvous", "Fly to the patrol area")
	if _join_wingman():
		unit("wingman").pilot.hold_formation(jet, WING)
	_opening()
	mark(RENDEZVOUS, "PATROL AREA")
	on_area(RENDEZVOUS, 500.0, func():
		complete_objective("rendezvous")
		next_phase())


func _intercept() -> void:
	save_checkpoint()
	start_player(RENDEZVOUS)
	add_objective("intercept", "Shoot down the enemy fighters")
	if _join_wingman():
		unit("wingman").pilot.escort(jet, WING)
	say("bandits")
	var first := add_squadron(2, Skill.NOVICE, "mig21bis", NORTH, RENDEZVOUS)
	# The second flight arrives while the first is still fighting.
	on_destroyed(first, func():
		var second := add_squadron(2, Skill.PILOT, "mig29a", EAST, jet.global_position)
		_arrival(second[0])
		on_destroyed(first + second, func():
			complete_objective("intercept")
			next_phase()), 1)


func _egress() -> void:
	save_checkpoint()
	start_player(Vector3(-600, 1100, 0), 90.0)
	add_objective("egress", "Leave the area in time")
	if _join_wingman():
		unit("wingman").pilot.escort(jet, WING)
	say("leave")
	limit_time(75.0)
	mark(EXIT, "EXIT")
	on_area(EXIT, 500.0, func():
		complete_objective("egress")
		complete_objective("wingman")
		next_phase())


func _opening() -> void:
	var scene := CUTSCENE.new()
	scene.add_shot(4.0, "player", Vector3(-26, 5, -52), Vector3(-15, 3, -34), "player", Vector3(0, 1, 0), Vector2(46, 42))
	scene.add_shot(3.5, "wingman", Vector3(34, 6, -22), Vector3(27, 4, -18), "player", Vector3(0, 0, -10), Vector2(46, 42))
	play_cutscene(scene)
	say("start")
	say("join")


## Shows the second flight on its way in.
func _arrival(leader: CharacterBody3D) -> void:
	var scene := CUTSCENE.new()
	scene.cast = {"leader": leader}
	scene.add_shot(3.0, "leader", Vector3(30, -5, -75), Vector3(14, 2, -38), "leader", Vector3.ZERO, Vector2(44, 40))
	scene.add_shot(2.5, "leader", Vector3(-12, 9, 48), Vector3(-9, 7, 40), "player", Vector3.ZERO, Vector2(52, 46))
	play_cutscene(scene)
	radio.clear()
	say("reinforcements")
	say("taunt")


func _on_aircraft_lost(aircraft: CharacterBody3D, shot_down: bool) -> void:
	super(aircraft, shot_down)
	if aircraft.is_enemy and shot_down and is_open("wingman"):
		say("splash")


## The wingman flies along until lost, and stays lost after a retry. Returns whether they are here.
func _join_wingman() -> bool:
	add_objective("wingman", "Bring your wingman home", true)
	if is_open("wingman"):
		var wingman := add_unit("wingman", Skill.PILOT, "f15c", beside_player(WING))
		on_destroyed([wingman], func():
			fail_objective("wingman")
			say("wingman_down"))
	return is_open("wingman")
