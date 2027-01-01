extends RefCounted
## The battlefield on any stage: a grid that knows where vehicles and ships can go, the places for
## the sectors, and which of them are neighbors. Everything comes from the heights of the terrain
## and a seed, so new stages need no preparation.

const CELL := 200.0
const HALF := 22000.0 # The grid covers this far from the center of the map each way.
const AREA := Vector2(10000.0, 9500.0) # Sectors lie within this.
const STEEP := 0.46 # Vehicles cannot climb more than this.
const SHIP_DEPTH := -7.0 # Ships need the ground to be this low.
const WATER_COST := 2.6 # Crossing water takes this much longer than driving.
## The steepest ground to build on. Where little is this level, the second one is enough.
const SITE_RISE := 0.16
const SITE_RISE_ROUGH := 0.24
const FEW_SPOTS := 700 # Cells to build on.
const SITE_DRY := 5.0 # Metres above the sea.
const GAP := 3600.0 # Between two sectors.
const TIGHT_GAP := 2300.0 # When there is little room.
const DETOUR := 2.6 # No link where the way is this much longer than a straight line.

## Airfields lie this far from their sector.
const AIRFIELD_REACH := Vector2(1400.0, 6400.0)
const AIRFIELD_CLEAR := 720.0 # Metres between the edge of an airfield and any sector.
const AIRFIELD_BLEND := Vector2(160.0, 420.0) # Width of the slope around it.
## Metres between any two airfields. The first that leaves room for one counts.
const AIRFIELD_GAPS: Array[float] = [12000.0, 10500.0, 9000.0, 7500.0, 6000.0, 4500.0]
## Sectors that may have the second airfield of a side, and how much less they suit than a base.
const SECOND_AIRFIELD := {"base": 0.0, "factory": 8.0, "strongpoint": 14.0}
const FRONT_COST := 20.0 # For a sector beside one of the enemy's, where it would often be closed.
const MOST_DIGGING := 125.0 # Metres. Beyond that, an airfield in the mountains gets fewer runways.
const DECK := 9.0 # Height of an airfield at sea.
const DETOUR_COST := 9.0 # Vehicles drive around airfields where they can.

const PLAN := preload("res://scripts/warfare/airfield_plan.gd")
const NAMES := ["ALPHA", "BRAVO", "CHARLIE", "DELTA", "ECHO", "FOXTROT", "GOLF", "HOTEL", "INDIA", "JULIETT", "KILO", "LIMA", "MIKE", "NOVEMBER", "OSCAR", "PAPA", "QUEBEC", "ROMEO"]


## A place for a sector.
class Site:
	var at: Vector2
	var naval := false
	var links: Array[int] = []
	var hostile := false
	var kind := ""


## A place for an airfield, see airfield_plan.gd. terrain.gd wants all of it but the sector.
class Airfield:
	var site: int
	var at: Vector2
	var yaw: float
	var runways: int
	var height: float
	var blend: float
	var naval := false
	var cost := 0.0 # How badly the place suits, while looking for one.

	func ground() -> Dictionary:
		return {"at": at, "yaw": yaw, "half": PLAN.half_size(runways), "height": height, "blend": blend,
			"runways": runways, "first": PLAN.first_runway(runways)}


var terrain: Node3D
var sites: Array[Site] = []
var airfields: Array[Airfield] = []
var _side := 0 # Cells along each side.
var _heights := PackedFloat32Array()
var _land := AStarGrid2D.new() # Vehicles, which also cross water.
var _sea := AStarGrid2D.new() # Ships.
var _land_area := PackedInt32Array() # Cells with the same number are connected.
var _sea_area := PackedInt32Array()
var _rng := RandomNumberGenerator.new()
var _blocked: Array[Array] = [] # What the grids were before the airfields: grid, cell, solid and weight.


func _init(ground: Node3D) -> void:
	terrain = ground
	_side = int(HALF * 2.0 / CELL)
	_survey()


# --- The grid ---

func _survey() -> void:
	_heights.resize(_side * _side)
	for z in _side:
		for x in _side:
			var at := _middle(Vector2i(x, z))
			_heights[z * _side + x] = terrain.surface_height(at.x, at.y)
	for grid: AStarGrid2D in [_land, _sea]:
		grid.region = Rect2i(0, 0, _side, _side)
		grid.cell_size = Vector2.ONE * CELL
		grid.offset = Vector2.ONE * (CELL * 0.5 - HALF)
		grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
		grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
		grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
		grid.update()
	for z in _side:
		for x in _side:
			var cell := Vector2i(x, z)
			var height := _heights[z * _side + x]
			var rise := _rise(cell)
			if height < 0.0:
				_land.set_point_weight_scale(cell, WATER_COST)
			elif rise > STEEP:
				_land.set_point_solid(cell)
			else:
				_land.set_point_weight_scale(cell, 1.0 + rise * 5.0)
			if height > SHIP_DEPTH or _highest_around(cell) > 0.0:
				_sea.set_point_solid(cell)
	_land_area = _connect(_land)
	_sea_area = _connect(_sea)


func _middle(cell: Vector2i) -> Vector2:
	return Vector2(cell) * CELL + Vector2.ONE * (CELL * 0.5 - HALF)


func _cell(at: Vector2) -> Vector2i:
	return Vector2i(((at + Vector2.ONE * HALF) / CELL).floor()).clamp(Vector2i.ZERO, Vector2i.ONE * (_side - 1))


func _height(cell: Vector2i) -> float:
	cell = cell.clamp(Vector2i.ZERO, Vector2i.ONE * (_side - 1))
	return _heights[cell.y * _side + cell.x]


## How steep the ground is. Below the sea it counts as level.
func _rise(cell: Vector2i) -> float:
	var here := maxf(_height(cell), 0.0)
	var most := 0.0
	for side: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		most = maxf(most, absf(maxf(_height(cell + side), 0.0) - here))
	return most / CELL


func _highest_around(cell: Vector2i) -> float:
	var top := -INF
	for i in 9:
		top = maxf(top, _height(cell + Vector2i(i % 3 - 1, i / 3 - 1)))
	return top


## Number every connected area, from 1. 0 is out of bounds.
func _connect(grid: AStarGrid2D) -> PackedInt32Array:
	var areas := PackedInt32Array()
	areas.resize(_side * _side)
	var count := 0
	for first in _side * _side:
		if areas[first] != 0 or grid.is_point_solid(Vector2i(first % _side, first / _side)):
			continue
		count += 1
		areas[first] = count
		var open := PackedInt32Array([first])
		while not open.is_empty():
			var at := open[-1]
			open.resize(open.size() - 1)
			var x := at % _side
			for next: int in [at - 1 if x > 0 else -1, at + 1 if x < _side - 1 else -1, at - _side, at + _side]:
				if next < 0 or next >= areas.size() or areas[next] != 0 or grid.is_point_solid(Vector2i(next % _side, next / _side)):
					continue
				areas[next] = count
				open.append(next)
	return areas


func area_at(at: Vector2, naval: bool) -> int:
	var cell := _cell(at)
	return (_sea_area if naval else _land_area)[cell.y * _side + cell.x]


## Whether a vehicle or a ship can stand here.
func is_open(at: Vector2, naval: bool) -> bool:
	return not (_sea if naval else _land).is_point_solid(_cell(at))


## The open spot nearest to a place.
func open_spot(at: Vector2, naval: bool) -> Vector2:
	if is_open(at, naval):
		return at
	var from := _cell(at)
	var best := at
	var least := INF
	for reach in range(1, 16):
		for x in range(-reach, reach + 1):
			for z in range(-reach, reach + 1):
				if maxi(absi(x), absi(z)) != reach:
					continue
				var cell := from + Vector2i(x, z)
				if not _land.region.has_point(cell) or (_sea if naval else _land).is_point_solid(cell):
					continue
				var gap := _middle(cell).distance_to(at)
				if gap < least:
					least = gap
					best = _middle(cell)
		if least < INF:
			break
	return best


## The way from one place to another, or nothing if there is none.
func find_way(from: Vector2, to: Vector2, naval: bool) -> Curve2D:
	var grid := _sea if naval else _land
	var cells := grid.get_point_path(_cell(open_spot(from, naval)), _cell(open_spot(to, naval)))
	if cells.is_empty():
		return null
	# Round off the corners of the grid.
	var points := Array(cells)
	for turn in 2:
		for i in range(1, points.size() - 1):
			points[i] = (points[i - 1] + points[i] * 2.0 + points[i + 1]) * 0.25
	var way := Curve2D.new()
	way.bake_interval = 30.0
	way.add_point(from)
	for i in range(1, points.size() - 1):
		way.add_point(points[i])
	way.add_point(to)
	return way


# --- Sectors ---

## Choose places for the sectors of both sides and link neighbors. The allied headquarters is in
## the south and the enemy's in the north. "land" and "sea" are how many sectors of each there are.
func lay_out(land: int, sea: int, new_seed: int) -> void:
	_rng.seed = new_seed
	sites.clear()
	_unblock()
	if land > 0:
		_place_sites(land, false)
	if sea > 0:
		_place_sites(sea, true)
	for naval: bool in [false, true]:
		_link(naval)
		_share_out(naval)
	_place_airfields()


func _place_sites(count: int, naval: bool) -> void:
	var spots := _building_spots(naval, SITE_RISE)
	if not naval and spots.size() < FEW_SPOTS:
		spots = _building_spots(naval, SITE_RISE_ROUGH)
	if spots.is_empty():
		return
	# Everything has to be within reach of the largest area.
	var sizes := {}
	for spot in spots:
		var area := area_at(spot, naval)
		sizes[area] = sizes.get(area, 0) + 1
	var home: int = sizes.keys().reduce(func(best, area): return area if sizes[area] > sizes[best] else best)
	spots = spots.filter(func(spot): return area_at(spot, naval) == home)
	var chosen: Array[Vector2] = []
	var shift := _rng.randf_range(-0.5, 0.5) * AREA.x
	for z in [1.0, -1.0]: # The headquarters, or the harbor of each side.
		var corner := Vector2(shift * z, AREA.y * 0.9 * z)
		chosen.append(spots.reduce(func(best, spot): return spot if spot.distance_squared_to(corner) < best.distance_squared_to(corner) else best))
	var gap := GAP
	while chosen.size() < count and gap >= TIGHT_GAP:
		for attempt in 400:
			if chosen.size() >= count:
				break
			var spot: Vector2 = spots[_rng.randi() % spots.size()]
			if chosen.all(func(other): return other.distance_to(spot) > gap) \
					and sites.all(func(other): return other.at.distance_to(spot) > TIGHT_GAP):
				chosen.append(spot)
		gap -= 350.0
	for at in chosen:
		var site := Site.new()
		site.at = at
		site.naval = naval
		sites.append(site)


## Every cell with level ground or open water around it.
func _building_spots(naval: bool, steepest: float) -> Array[Vector2]:
	var spots: Array[Vector2] = []
	var from := _cell(-AREA)
	var to := _cell(AREA)
	for z in range(from.y, to.y + 1):
		for x in range(from.x, to.x + 1):
			var cell := Vector2i(x, z)
			var good := true
			for i in 9:
				var near := cell + Vector2i(i % 3 - 1, i / 3 - 1)
				if naval:
					good = good and not _sea.is_point_solid(near) and _height(near) < -15.0
				else:
					good = good and _height(near) > SITE_DRY and _rise(near) < steepest
				if not good:
					break
			if good:
				spots.append(_middle(cell))
	return spots


## Two sectors are neighbors if no third one lies between them. That also connects them all.
func _link(naval: bool) -> void:
	var own: Array[int] = []
	for i in sites.size():
		if sites[i].naval == naval:
			own.append(i)
	for a in own.size():
		for b in range(a + 1, own.size()):
			var from := sites[own[a]].at
			var to := sites[own[b]].at
			var middle := (from + to) * 0.5
			var reach := from.distance_to(to) * 0.5
			if own.any(func(i): return i != own[a] and i != own[b] and sites[i].at.distance_to(middle) < reach):
				continue
			sites[own[a]].links.append(own[b])
			sites[own[b]].links.append(own[a])
	# Drop links with a long way around, as long as both keep another one.
	for a in own:
		for b: int in sites[a].links.duplicate():
			if b < a or sites[a].links.size() < 2 or sites[b].links.size() < 2:
				continue
			var way := find_way(sites[a].at, sites[b].at, naval)
			if way == null or way.get_baked_length() > sites[a].at.distance_to(sites[b].at) * DETOUR:
				sites[a].links.erase(b)
				sites[b].links.erase(a)
				if not _is_connected(own):
					sites[a].links.append(b)
					sites[b].links.append(a)


func _is_connected(own: Array[int]) -> bool:
	var seen := {own[0]: true}
	var open := [own[0]]
	while not open.is_empty():
		for next: int in sites[open.pop_back()].links:
			if not seen.has(next):
				seen[next] = true
				open.append(next)
	return seen.size() == own.size()


## Each side gets the half nearer to its headquarters, and every sector a purpose.
func _share_out(naval: bool) -> void:
	var own := sites.filter(func(site): return site.naval == naval)
	if own.size() < 2:
		return
	var home: Site = own[0]
	var far: Site = own[1]
	var others := own.slice(2)
	others.sort_custom(func(a, b): return _leaning(a, home, far) < _leaning(b, home, far))
	for i in others.size():
		others[i].hostile = i >= ceili(others.size() * 0.5) if others.size() % 2 == 0 else i > others.size() / 2 or (i == others.size() / 2 and _rng.randf() < 0.5)
		others[i].kind = "platform" if naval else "strongpoint"
	home.kind = "harbor" if naval else "headquarters"
	far.kind = home.kind
	far.hostile = true
	if naval:
		return
	# Counted from the headquarters outward: a base, then a factory, then strongpoints.
	for side: bool in [false, true]:
		var mine := others.filter(func(site): return site.hostile == side)
		if side:
			mine.reverse()
		for i in mine.size():
			mine[i].kind = ["factory", "base", "strongpoint"][i % 3]


## Below 0 near the allied headquarters and above 0 near the enemy's.
func _leaning(site: Site, home: Site, far: Site) -> float:
	return site.at.distance_to(home.at) - site.at.distance_to(far.at)


## Open water on the edge of the grid that is connected to a place at sea, on the side of one army.
func sea_entry(hostile: bool, near: Vector2) -> Vector2:
	var wanted := area_at(near, true)
	var best := near
	var least := INF
	var row := 6 if hostile else _side - 7
	for x in range(6, _side - 6, 4):
		if _sea_area[row * _side + x] != wanted:
			continue
		var at := _middle(Vector2i(x, row))
		if absf(at.x - near.x) < least:
			least = absf(at.x - near.x)
			best = at
	return best


# --- Airfields ---

## Each headquarters has an airfield, and each side has a second one far from all the others. Where
## there is no land, the harbors have them.
func _place_airfields() -> void:
	airfields.clear()
	var homes: Array[Site] = []
	for side: bool in [false, true]:
		for kind: String in ["headquarters", "harbor"]:
			var found := sites.filter(func(site): return site.hostile == side and site.kind == kind)
			if not found.is_empty():
				homes.append(found[0])
				break
	for home in homes:
		_place_airfield([home], _rng.randi_range(1, 4) if home.naval else _rng.randi_range(2, 4))
	for home in homes:
		var others := sites.filter(func(site): return site.hostile == home.hostile and site != home and SECOND_AIRFIELD.has(site.kind))
		if not others.is_empty():
			_place_airfield(others, _rng.randi_range(1, 2))
	for field in airfields:
		_block(field)


## At one of these sectors, as far from the other airfields as possible. Fewer runways fit in more
## places.
func _place_airfield(candidates: Array, most_runways: int) -> void:
	for gap: float in AIRFIELD_GAPS:
		for runways in range(most_runways, 0, -1):
			var best: Airfield
			for site: Site in candidates:
				var field := _find_airfield(site, runways, gap)
				if field and (best == null or field.cost < best.cost):
					best = field
			# On the last try, even a place that takes a lot of digging will do.
			if best and (_digging(best.at, best.yaw, runways, best.naval) <= MOST_DIGGING or (runways == 1 and gap == AIRFIELD_GAPS[-1])):
				best.height = _level_for(best.at, best.yaw, runways, best.naval)
				best.blend = clampf(_roughness(best.at, best.yaw, runways).z * 5.0, AIRFIELD_BLEND.x, AIRFIELD_BLEND.y)
				airfields.append(best)
				return


## Look for the place around a sector that needs the least digging and has a clear sky at both ends.
func _find_airfield(site: Site, runways: int, gap: float) -> Airfield:
	var enemy: Site = sites.filter(func(other): return other.hostile != site.hostile and other.kind in ["headquarters", "harbor"])[0]
	var toward := site.at.direction_to(enemy.at)
	var base_cost: float = SECOND_AIRFIELD.get(site.kind, 0.0)
	if site.kind not in ["headquarters", "harbor"] and site.links.any(func(i): return sites[i].hostile != site.hostile):
		base_cost += FRONT_COST
	var best: Airfield
	var least := INF
	var turn := _rng.randf() * TAU
	for ring in 13:
		var reach := lerpf(AIRFIELD_REACH.x, AIRFIELD_REACH.y, ring / 12.0)
		for bearing in 14:
			var away := Vector2.from_angle(turn + bearing * TAU / 14.0)
			var at := site.at + away * reach
			if airfields.any(func(other): return other.at.distance_to(at) < gap):
				continue
			for heading in 8:
				var yaw := turn + heading * PI / 8.0
				if not _is_clear(at, yaw, PLAN.half_size(runways)):
					continue
				var cost := base_cost + _digging(at, yaw, runways, site.naval) + reach * 0.006 + away.dot(toward) * 9.0
				if cost >= least:
					continue
				for end: float in [0.0, PI]: # Which way to land and take off.
					var total := cost + _in_the_way(at, yaw + end, _level_for(at, yaw, runways, site.naval))
					if total < least:
						least = total
						best = Airfield.new()
						best.at = at
						best.yaw = wrapf(yaw + end, -PI, PI)
	if best:
		best.site = sites.find(site)
		best.naval = site.naval
		best.runways = runways
		best.cost = least
	return best


## Whether no sector is under it or right beside it.
func _is_clear(at: Vector2, yaw: float, half: Vector2) -> bool:
	for site in sites:
		var place := (site.at - at).rotated(yaw)
		if (place.abs() - half).max(Vector2.ZERO).length() < AIRFIELD_CLEAR:
			return false
	return true


## The lowest, mean and the largest difference to the mean of the ground under it.
func _roughness(at: Vector2, yaw: float, runways: int) -> Vector3:
	var half := PLAN.half_size(runways) + Vector2.ONE * 60.0
	var lowest := INF
	var highest := -INF
	var sum := 0.0
	for z in 9:
		for x in 4:
			var height := _height(_cell(at + (Vector2(x / 1.5 - 1.0, z / 4.0 - 1.0) * half).rotated(-yaw)))
			lowest = minf(lowest, height)
			highest = maxf(highest, height)
			sum += height
	var mean := sum / 36.0
	return Vector3(lowest, mean, maxf(highest - mean, mean - lowest))


func _level_for(at: Vector2, yaw: float, runways: int, naval: bool) -> float:
	return DECK if naval else maxf(_roughness(at, yaw, runways).y, 8.0)


func _digging(at: Vector2, yaw: float, runways: int, naval: bool) -> float:
	var ground := _roughness(at, yaw, runways)
	if naval:
		return maxf(ground.y + ground.z + 12.0, 0.0) * 20.0 # The water has to be deep all over.
	return ground.z + maxf(3.0 - ground.x, 0.0) * 12.0


## How far the land rises into the ways that jets fly to and from the runways.
func _in_the_way(at: Vector2, yaw: float, level: float) -> float:
	var ahead := Vector2(0.0, -1.0).rotated(-yaw)
	var sum := 0.0
	for i in range(1, 15):
		var beyond := i * 500.0
		var start := PLAN.RUNWAY_END + beyond
		var glide := minf((beyond + PLAN.RUNWAY_END - PLAN.TOUCHDOWN) * PLAN.GLIDE, 400.0)
		for side: float in [-250.0, 250.0]:
			sum += maxf(_height(_cell(at - ahead * start + ahead.orthogonal() * side)) - level - glide + 40.0, 0.0)
			if beyond <= PLAN.CLIMB_END + 1500.0:
				sum += maxf(_height(_cell(at + ahead * start + ahead.orthogonal() * side)) - level - beyond * PLAN.CLIMB, 0.0)
	return sum * 0.6


## Ships sail around airfields at sea. Vehicles avoid those on land, but may have to cross one.
func _block(field: Airfield) -> void:
	var half := PLAN.half_size(field.runways) + Vector2.ONE * CELL * 0.5
	var reach := Vector2.ONE * half.length()
	var from := _cell(field.at - reach)
	var to := _cell(field.at + reach)
	var grid := _sea if field.naval else _land
	for z in range(from.y, to.y + 1):
		for x in range(from.x, to.x + 1):
			var cell := Vector2i(x, z)
			var place := (_middle(cell) - field.at).rotated(field.yaw).abs()
			if place.x > half.x or place.y > half.y:
				continue
			_blocked.append([grid, cell, grid.is_point_solid(cell), grid.get_point_weight_scale(cell)])
			grid.set_point_solid(cell, field.naval)
			if not field.naval: # It is level now.
				grid.set_point_weight_scale(cell, DETOUR_COST)


func _unblock() -> void:
	for entry in _blocked:
		entry[0].set_point_solid(entry[1], entry[2])
		entry[0].set_point_weight_scale(entry[1], entry[3])
	_blocked.clear()
