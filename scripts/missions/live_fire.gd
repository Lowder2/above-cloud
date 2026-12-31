extends "res://scripts/world/mission_world.gd"
## Shows every ground and naval unit: a defended base to destroy, a boat to sink and a
## depot to protect.

const WING := Vector3(60, 8, -40)
const BASE := Vector3(-4400, 0, -1950)
const BOAT := Vector3(-1400, 0, -4600)
const DEPOT := Vector3(3350, 0, -3050)
const RAIDERS := Vector3(5900, 1300, -1200)
const DEPOT_HULL := 36.0 # Lasts more than a minute without help.
const LINES := {
	"base": {"from": "OVERWATCH", "side": RADIO.Side.COMMAND, "text": "Enemy supply base ahead. Destroy the depot. Watch for missiles and guns around it."},
	"two": {"from": "VIPER 2", "text": "I'll take the anti-air gun. The rest is yours."},
	"base_down": {"from": "OVERWATCH", "side": RADIO.Side.COMMAND, "text": "The depot is gone. A patrol boat is leaving the area to the east. Sink it."},
	"boat_down": {"from": "VIPER 2", "text": "She's going under."},
	"raid": {"from": "OVERWATCH", "side": RADIO.Side.COMMAND, "text": "Fighters are heading for our own depot! Stop them before they level it!", "priority": RADIO.Priority.URGENT},
	"hit": {"from": "OVERWATCH", "side": RADIO.Side.COMMAND, "text": "The depot can't take much more!", "priority": RADIO.Priority.URGENT},
}


func _phases() -> Dictionary:
	return {"strike": _strike, "boat": _boat, "defend": _defend}


func _lines() -> Dictionary:
	return LINES


func _strike() -> void:
	save_checkpoint()
	start_player(Vector3(-900, 900, 900), 309.0)
	add_objective("depot", "Destroy the supply depot")
	add_objective("sam", "Destroy the missile launcher", true)
	add_surface("depot", "depot", BASE, 40.0)
	add_surface("sam", "sam", Vector3(-4180, 0, -1800), 120.0)
	add_surface("aa", "aa", Vector3(-4500, 0, -2250), 130.0)
	add_surface("tank", "tank", Vector3(-4000, 0, -2350), 0.0).follow_route(_loop_around(Vector3(-4050, 0, -2300)), true)
	add_surface("apc", "apc", Vector3(-4020, 0, -2290), 0.0).follow_route(_loop_around(Vector3(-4050, 0, -2300)), true)
	_wingman().pilot.attack(unit("aa"))
	on_signal(unit("wingman").pilot.order_finished, _regroup)
	say("base")
	say("two")
	_guide_to(BASE + Vector3.UP * 180.0, "BASE")
	on_destroyed([unit("sam")], complete_objective.bind("sam"))
	on_destroyed([unit("depot")], func():
		complete_objective("depot")
		next_phase())


func _boat() -> void:
	save_checkpoint()
	start_player(Vector3(-3300, 900, -2600), 60.0)
	add_objective("boat", "Sink the patrol boat")
	add_surface("boat", "patrol_boat", BOAT, 90.0).follow_route([Vector3(-300, 0, -4700), Vector3(-300, 0, -3600), Vector3(-1600, 0, -3700), BOAT], true)
	_wingman()
	_regroup()
	say("base_down")
	_guide_to(BOAT, "PATROL BOAT")
	on_destroyed([unit("boat")], func():
		say("boat_down")
		complete_objective("boat")
		next_phase())


func _defend() -> void:
	save_checkpoint()
	start_player(Vector3(-600, 1100, -4000), 80.0)
	add_objective("defend", "Protect the allied depot")
	var depot := add_surface("home", "depot", DEPOT, 20.0, false)
	depot.max_health = DEPOT_HULL
	add_surface("home_aa", "aa", Vector3(3150, 0, -3150), 100.0, false)
	_wingman()
	_regroup()
	say("raid")
	_guide_to(DEPOT + Vector3.UP * 150.0, "DEPOT")
	var raiders := add_squadron(4, Skill.PILOT, "mig21bis", RAIDERS, DEPOT)
	for raider in raiders:
		raider.pilot.attack(depot)
	protect(depot, "the depot")
	on_health_below(depot, 0.4, func(): say("hit"))
	on_destroyed(raiders, func():
		complete_objective("defend")
		next_phase())


## The marker goes away nearby, where it would cover the targets.
func _guide_to(point: Vector3, title: String) -> void:
	mark(point, title)
	on_area(point, 2500.0, mark)


func _loop_around(center: Vector3) -> Array[Vector3]:
	return [center + Vector3(130, 0, 0), center + Vector3(0, 0, 130), center + Vector3(-130, 0, 0), center + Vector3(0, 0, -130)]


func _wingman() -> CharacterBody3D:
	return add_unit("wingman", Skill.PILOT, "f15c", beside_player(WING))


func _regroup() -> void:
	if unit("wingman"):
		unit("wingman").pilot.escort(jet, WING)
