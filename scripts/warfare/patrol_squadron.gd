extends "res://scripts/ai/squadron.gd"
## Fighters in Endless Warfare. They keep formation, fight and form up like every squadron, but
## patrol over a place instead of crossing the map after somebody. Fighters that are close to that
## place are still met by the break-up rule of the squadron.

const MOVED := 1500.0 # Metres the place has to move before the leader gets a new route.
const ROUTE_TURN := 2600.0 # Half the length of the box that it flies.

var station := Vector3.ZERO
var strays: Array = [] # Hostile jets that fly without a squadron.
var _flown := Vector3.INF


func _goal(_rivals: Array, _allies: Array, _player: CharacterBody3D) -> CharacterBody3D:
	return null


## Strays only count up close. There are always some over the front.
func _meets(rivals: Array, player: CharacterBody3D, distance: float) -> bool:
	return super(rivals, player, distance) or strays.any(func(jet): return is_instance_valid(jet) and not jet.dead and _is_near(jet.current_position(), BREAK_RANGE))


func _keep_formation(goal: CharacterBody3D) -> void:
	var leader := members[0]
	if station != Vector3.ZERO and (leader.pilot.order != leader.pilot.Order.FOLLOW_ROUTE or _flown.distance_to(station) > MOVED):
		_flown = station
		var box := []
		for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			var flat: Vector2 = leader.stage.within(Vector2(station.x, station.z) + corner * ROUTE_TURN, 900.0)
			box.append(Vector3(flat.x, station.y, flat.y))
		var far := leader.global_position.distance_to(station) > 9000.0
		leader.pilot.follow_route(box, 900.0, _pace() if far and members.size() > 1 else 0.0, true)
	super(goal)
