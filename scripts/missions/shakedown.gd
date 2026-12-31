extends "res://scripts/world/mission_world.gd"
## A short mission that shows how phases, objectives, checkpoints, orders and reinforcements work.

const RENDEZVOUS := Vector3(0, 900, 2200)
const WING := Vector3(50, 6, -65) # Slightly ahead, where the player can see them.
const EXIT := Vector3(4600, 1000, 1800)
const NORTH := Vector3(0, 1200, -2200)
const EAST := Vector3(4200, 1300, -600)


func _phases() -> Dictionary:
	return {"ingress": _ingress, "intercept": _intercept, "egress": _egress}


func _ingress() -> void:
	start_player(Vector3(0, 640, 5820))
	add_objective("rendezvous", "Fly to the patrol area")
	if _join_wingman():
		unit("wingman").pilot.hold_formation(jet, WING)
	hud.show_message("SHAKEDOWN\nFOLLOW THE MARKER TO THE PATROL AREA", 5.0)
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
	hud.show_message("TWO BANDITS TO THE NORTH", 4.0)
	var first := add_squadron(2, Skill.NOVICE, "mig21bis", NORTH, RENDEZVOUS)
	# The second flight arrives while the first is still fighting.
	on_destroyed(first, func():
		hud.show_message("REINFORCEMENTS FROM THE EAST", 4.0)
		var second := add_squadron(2, Skill.PILOT, "mig29a", EAST, jet.global_position)
		on_destroyed(first + second, func():
			complete_objective("intercept")
			next_phase()), 1)


func _egress() -> void:
	save_checkpoint()
	start_player(Vector3(-600, 1100, 0), 90.0)
	add_objective("egress", "Leave the area in time")
	if _join_wingman():
		unit("wingman").pilot.escort(jet, WING)
	hud.show_message("MORE FIGHTERS ON THE WAY\nLEAVE BEFORE THEY ARRIVE", 5.0)
	limit_time(75.0)
	mark(EXIT, "EXIT")
	on_area(EXIT, 500.0, func():
		complete_objective("egress")
		complete_objective("wingman")
		next_phase())


## The wingman flies along until lost, and stays lost after a retry. Returns whether they are here.
func _join_wingman() -> bool:
	add_objective("wingman", "Bring your wingman home", true)
	if is_open("wingman"):
		var wingman := add_unit("wingman", Skill.PILOT, "f15c", beside_player(WING))
		on_destroyed([wingman], func(): fail_objective("wingman"))
	return is_open("wingman")
