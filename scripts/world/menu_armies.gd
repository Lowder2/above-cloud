extends Node3D
## The armies under the dogfight of the main menu: two groups on each side, which meet in two lanes
## on land or at sea. They are those of Endless Warfare, without its generals and sectors. A group
## that is wiped out is replaced, out of sight.

const FRONT := preload("res://scripts/warfare/front.gd")
const SECTOR := preload("res://scripts/warfare/sector.gd")

## Who fights in each lane, by what a map has in MAPS of battleground.gd. "armor" and "infantry" are
## on land and a "flotilla" at sea.
const LANES := {"land": ["armor", "infantry"], "sea": ["flotilla", "flotilla"], "both": ["armor", "flotilla"]}
const GUN := "aa" # Comes with every group on land.
## How far from the middle of its lane a group starts, on land and at sea. Two fresh groups are in
## range of each other at once.
const START := 800.0
const SEA_START := 1700.0
const COLUMN := 170.0 # Room behind the start for the rest of the group.
const SEA_COLUMN := 620.0
const FLANK := 90.0 # Room to either side.
const REPLACEMENT_DELAY := 9.0
const HIDDEN_BEYOND := 3500.0 # Nobody sees a tank arrive that far from the camera...
const SEA_HIDDEN_BEYOND := 9000.0 # ...or a ship.

const SEARCH := 13000.0 # From the center of the map. The grid of war_map.gd ends at 22 km.
const ATTEMPTS := 1500
const CANDIDATES := 14
const LANE_REACH := 1700.0 # From the middle of the battle to that of a lane.
const LANE_GAP := 1100.0
const LANE_ATTEMPTS := 8
const DRY := 4.0
const SURROUNDINGS := 3000.0
const LOW_GROUND := 500.0 # Hills up to this height leave room for a dogfight.

var front := FRONT.new()
var lanes: Array[Lane] = []
var _world: Node3D
var _waiting: Array[Dictionary] = []


## Where two groups meet head-on.
class Lane:
	var kind: String
	var naval: bool
	var middle: Vector2
	var along: Vector2 # From the allied side to the hostile one.
	var goals := {} # The sector that each side is after, by side.

	func start(hostile: bool) -> Vector2:
		return middle + along * (SEA_START if naval else START) * (1.0 if hostile else -1.0)


func setup(world: Node3D) -> void:
	_world = world
	front.setup(world)


func _ready() -> void:
	add_child(front)
	front.group_lost.connect(_on_group_lost)
	front.running = true


## Look for a place with room for the armies, and low ground around it. "cost" rates a place by
## other means, and less is better. Returns the middle of the battle.
func find_place(war: String, cost: Callable) -> Vector2:
	var best := Vector2.ZERO
	var least := INF
	var found := 0
	for attempt in ATTEMPTS:
		var spot := Vector2(randf_range(-SEARCH, SEARCH), randf_range(-SEARCH, SEARCH))
		var plan := _plan(war, spot)
		var total: float = 1000.0 * (LANES[war].size() - plan.size())
		if total >= least:
			continue
		var highest: float = front.terrain.bounds_within(spot - Vector2.ONE * SURROUNDINGS, spot + Vector2.ONE * SURROUNDINGS).y
		total += maxf(highest - LOW_GROUND, 0.0) / 250.0 + cost.call(spot)
		if total < least:
			least = total
			best = spot
			lanes = plan
		if plan.size() == LANES[war].size():
			found += 1
			if found == CANDIDATES:
				break
	return best


func _plan(war: String, spot: Vector2) -> Array[Lane]:
	var plan: Array[Lane] = []
	for kind: String in LANES[war]:
		for attempt in LANE_ATTEMPTS:
			var lane := Lane.new()
			lane.kind = kind
			lane.naval = FRONT.GROUP.KINDS[kind].get("naval", false)
			lane.middle = spot + Vector2.from_angle(randf() * TAU) * LANE_REACH * sqrt(randf())
			lane.along = Vector2.from_angle(randf() * TAU)
			if plan.all(func(other): return other.middle.distance_to(lane.middle) > LANE_GAP) and _has_room(lane):
				plan.append(lane)
				break
		if plan.is_empty():
			break # Most places fail here already.
	return plan


func _has_room(lane: Lane) -> bool:
	var reach := SEA_START + SEA_COLUMN if lane.naval else START + COLUMN
	for share: float in [0.0, 1.0, -1.0, 0.5, -0.5, 0.75, -0.75, 0.25, -0.25]:
		for side: float in [0.0, 1.0, -1.0]:
			var at := lane.middle + lane.along * reach * share + lane.along.orthogonal() * FLANK * side
			if not front.map.is_open(at, lane.naval) or (not lane.naval and front.terrain.surface_height(at.x, at.y) < DRY):
				return false
	return true


func deploy() -> void:
	for lane in lanes:
		var bases: Array[RefCounted] = []
		for hostile: bool in [false, true]:
			var base := SECTOR.new()
			base.at = lane.start(hostile)
			base.is_enemy = hostile
			bases.append(base)
		for hostile: bool in [false, true]:
			# Each side goes for the middle of the lane, as if it were a sector of the other.
			var goal := SECTOR.new()
			goal.front = front
			goal.at = lane.middle
			goal.naval = lane.naval
			goal.is_enemy = not hostile
			goal.links = bases
			lane.goals[hostile] = goal
			_raise(lane, hostile)


func _raise(lane: Lane, hostile: bool) -> void:
	var at := lane.start(hostile)
	var toward := lane.middle - at
	var yaw := atan2(-toward.x, -toward.y)
	var group := front.raise_group(lane.kind, hostile, at, yaw)
	if not lane.naval:
		group.add(front._raise(GUN, hostile, at - toward.normalized() * COLUMN, yaw))
	group.go_to(lane.goals[hostile], true)


func _on_group_lost(group: RefCounted) -> void:
	for lane in lanes:
		if lane.goals[group.is_enemy] == group.sector:
			_waiting.append({"lane": lane, "hostile": group.is_enemy, "left": REPLACEMENT_DELAY})


func _physics_process(delta: float) -> void:
	for i in range(_waiting.size() - 1, -1, -1):
		var entry := _waiting[i]
		entry.left -= delta
		if entry.left > 0.0:
			continue
		var at: Vector2 = entry.lane.start(entry.hostile)
		if _world.sees(Vector3(at.x, maxf(front.terrain.surface_height(at.x, at.y), 0.0), at.y), SEA_HIDDEN_BEYOND if entry.lane.naval else HIDDEN_BEYOND):
			continue
		_waiting.remove_at(i)
		_raise(entry.lane, entry.hostile)
