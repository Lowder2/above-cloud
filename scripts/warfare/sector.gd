extends RefCounted
## One sector of the battlefield: who owns it, its buildings and its garrison, and how far the
## other side is with taking it.

## What stands in each kind of sector, as [kind, offset in metres, degrees to turn]. X is to the
## right and negative Z toward the enemy.
const LAYOUTS := {
	"headquarters": [
		["command_post", Vector2(0, 60), 0], ["barracks", Vector2(-170, 120), 15], ["depot", Vector2(150, 110), -10],
		["bunker", Vector2(-190, -210), 12], ["bunker", Vector2(190, -210), -12], ["bunker", Vector2(0, -270), 0],
		["trench", Vector2(-95, -240), 6], ["trench", Vector2(95, -240), -6],
		["gun_pit", Vector2(-120, -40), 0], ["gun_pit", Vector2(140, -30), 0], ["sam", Vector2(-40, 210), 0], ["sam", Vector2(90, 220), 0],
	],
	"base": [
		["barracks", Vector2(0, 60), 0], ["depot", Vector2(130, 80), 20],
		["bunker", Vector2(0, -220), 0], ["trench", Vector2(-110, -180), 10], ["trench", Vector2(110, -180), -10],
		["gun_pit", Vector2(-110, 20), 0], ["sam", Vector2(40, 180), 0],
	],
	"factory": [
		["factory", Vector2(0, 50), 0], ["depot", Vector2(-110, 70), 12],
		["trench", Vector2(-80, -170), 8], ["trench", Vector2(80, -170), -8], ["gun_pit", Vector2(95, 20), 0],
	],
	"strongpoint": [
		["bunker", Vector2(-130, -120), 14], ["bunker", Vector2(130, -120), -14],
		["trench", Vector2(0, -170), 0], ["trench", Vector2(-60, 40), 0], ["trench", Vector2(70, 50), 0], ["gun_pit", Vector2(0, 0), 0],
	],
	"harbor": [
		["platform", Vector2(-150, 0), 0], ["platform", Vector2(150, 0), 0], ["patrol_boat", Vector2(0, -320), 0], ["patrol_boat", Vector2(260, -260), 0],
	],
	"platform": [["platform", Vector2(0, 0), 0], ["patrol_boat", Vector2(-240, -200), 0]],
}
const TITLES := {"headquarters": "HEADQUARTERS", "base": "BASE", "factory": "FACTORY", "strongpoint": "STRONGPOINT", "harbor": "HARBOR", "platform": "PLATFORM"}
const RADIUS := 620.0
const SEA_RADIUS := 1500.0
const CAPTURE_TIME := 24.0
const RECOVERY := 0.5 # How fast a lost attempt fades, compared to capturing.
const REBUILD_TIME := 38.0 # Seconds for each destroyed building while nobody hostile is near.
const QUIET := 3000.0

var front: Node3D
var title: String
var kind: String
var at: Vector2
var position: Vector3
var naval: bool
var is_enemy: bool
var links: Array[RefCounted] = []
var garrison: RefCounted
var buildings: Array = [] # One unit or null for each entry of its layout.
var progress := 0.0 # Of the other side, from 0 to 1.
var contested := false
var captured_at := -INF

var _rebuild_in := REBUILD_TIME


func radius() -> float:
	return SEA_RADIUS if naval else RADIUS


func layout() -> Array:
	return LAYOUTS[kind]


## Its first building is the one that gives it its purpose.
func _works() -> bool:
	return is_instance_valid(buildings[0]) and buildings[0].alive


## Whether new groups can start here. Bombing its main building stops that until it is rebuilt.
func raises_troops() -> bool:
	return kind in ["headquarters", "base", "harbor", "platform"] and not contested and progress == 0.0 and _works()


## Whether jets are repaired and rearmed above it.
func serves_jets() -> bool:
	return kind in ["headquarters", "base", "harbor"] and not contested


func factory_runs() -> bool:
	return kind == "factory" and _works()


func is_front() -> bool:
	return links.any(func(other): return other.is_enemy != is_enemy)


## Where a group stands in it. Each has its own place, so that they do not pile up. Groups on
## guard stand toward the enemy, and artillery behind.
func stand_point(group: RefCounted) -> Vector2:
	var yaw: float = front.yaw_to_enemy(self, is_enemy)
	var ahead := Vector2(-sin(yaw), -cos(yaw))
	var side := ahead.orthogonal()
	if group.is_enemy != is_enemy:
		return at
	var index: int = front.groups_in(self, group)
	var beside := [0.0, 1.0, -1.0, 2.0, -2.0][index % 5] as float
	var forward := -260.0 if group.rules.get("stays_back", false) else 330.0 - 200.0 * (index / 5)
	var spread := 700.0 if naval else 400.0
	return front.map.open_spot(at + side * beside * spread + ahead * forward * (2.0 if naval else 1.0), naval)


func step(delta: float) -> void:
	var attackers := 0.0
	var defended: bool = not garrison.is_lost()
	var near := false
	for group: RefCounted in front.groups:
		if group.fixed or group.is_lost():
			continue
		var gap: float = group.place_2d().distance_to(at)
		if group.is_enemy != is_enemy:
			near = near or gap < QUIET
			if group.naval == naval and gap < radius():
				attackers += 1.0
		elif group.naval == naval and gap < radius() * 1.15:
			defended = true
	contested = attackers > 0.0
	if contested and not defended:
		progress += delta / CAPTURE_TIME * minf(1.0 + (attackers - 1.0) * 0.3, 2.0)
		if progress >= 1.0:
			_fall()
			return
	else:
		progress = maxf(progress - delta / CAPTURE_TIME * RECOVERY, 0.0)
	if not near:
		_rebuild(delta)


func _fall() -> void:
	progress = 0.0
	contested = false
	is_enemy = not is_enemy
	captured_at = front.battle.now
	_rebuild_in = REBUILD_TIME
	garrison = front.new_garrison(self)
	for unit in buildings:
		if is_instance_valid(unit) and unit.alive:
			unit.change_side(is_enemy)
			if unit.spec.worth > 0.0:
				garrison.add(unit)
	front.sector_fell(self)


func _rebuild(delta: float) -> void:
	_rebuild_in -= delta
	if _rebuild_in > 0.0:
		return
	_rebuild_in = REBUILD_TIME
	for i in buildings.size():
		if not is_instance_valid(buildings[i]) or not buildings[i].alive:
			front.build(self, i)
			return
