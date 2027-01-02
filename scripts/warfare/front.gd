extends Node3D
## The war on the ground and at sea: owns the map, the sectors, both commanders and every group and
## unit, steps them in turns, and draws all units in one batch per kind.
##
## The mode calls begin() to start an operation and clear() before the next one.

signal sector_captured(sector: RefCounted)
## A headquarters has fallen.
signal decided(won: bool)
signal group_lost(group: RefCounted)

const AIR_BATTLE := preload("res://scripts/world/air_battle.gd")
const MODELS := preload("res://scripts/warfare/placeholder_models.gd")
const CATALOG := preload("res://scripts/surface/surface_catalog.gd")
const WAR_MAP := preload("res://scripts/warfare/war_map.gd")
const SECTOR := preload("res://scripts/warfare/sector.gd")
const GROUP := preload("res://scripts/warfare/war_group.gd")
const UNIT := preload("res://scripts/warfare/war_unit.gd")
const COMMANDER := preload("res://scripts/warfare/commander.gd")
const AIRPORT := preload("res://scripts/warfare/airport.gd")

const UNIT_TICKS := 10 # Each unit is stepped once in this many physics ticks.
const GROUP_TICKS := 30
## Units this close to the view are stepped in every tick, or their turns would look jerky.
const NEAR_RANGE := 2500.0
const MOST_NEAR := 48
const NEAR_TICKS := 15 # Between two looks at who that is.
const COMMAND_TICKS := 180
const SHELL_SLOTS := 384
const BLAST_SLOTS := 320
const SHOWN_RANGE := 11000.0 # From the view. Shots farther away are only worked out.
const HEARD_RANGE := 2600.0
const ARC := 0.24 # How high the shells of artillery rise, as a share of the way.
const HEAVY := 0.8 # Shells with at least this blast go off in a large explosion.
const PLUME_SLOTS := 768 # Puffs of earth, water and smoke from those.
const FIREBALLS := 4
const FIREBALL_SIZE := 1.9 # Compared to the blast of the shell.
const SMOKE_PUFFS := 10
const SMOKE_SIZE := 66.0
const SMOKE_RISE := Vector2(1.5, 24.0)
const SMOKE := Color(0.38, 0.36, 0.34)
const IMPACT_HEARD := 5000.0
## Anti-air guns also fill the sky around hostile AI jets with flak, in turns. It can be seen from far
## away but does very little. The guns that go for the player are in air_defense.gd.
const FLAK_TICKS := 10 # Between the salvos of two guns.
const FLAK_RANGE := 4500.0
const FLAK_FLOOR := 250.0 # Metres above the gun. Jets below that are left to its usual fire.
const FLAK_BURSTS := Vector2i(4, 7)
const FLAK_TIME := Vector2(0.5, 2.4) # Seconds until a shell of the salvo goes off.
const FLAK_SPREAD := Vector2(25.0, 130.0) # Metres from the jet.
const FLAK_REACH := 60.0 # Only a burst this close does damage...
const FLAK_DAMAGE := 0.001 # ...which is this share of the hull.
const FLAK_CLEAR := 300.0 # None go off this close to the view, where they would only block it.
const FLAK_SIZE := 27.0
const FLAK_HEARD := 1800.0
const FLAK_SMOKE := Color(0.13, 0.125, 0.12)
const SPLASH_PUFFS := 7
const SPLASH_RISE := Vector2(20.0, 130.0) # Metres per second.
const SPLASH_SIZE := 24.0
const CLODS := Color(0.42, 0.34, 0.25)
const MAX_SMOKE := 14 # Burning wrecks at a time.
const SMOKE_RANGE := 7000.0
const DUST_SLOTS := 1024
const DUST_LIFE := 10.0 # Matches war_dust.gdshader.
const DUST_RANGE := 7000.0 # From the view.
const DUST_NEAR := 3000.0 # Vehicles farther away raise half as many puffs, but larger ones.
const DUST_TIME := 0.5 # Seconds between two puffs of a vehicle.
const DUST_SIZE := 18.0
const DIRT := Color(0.80, 0.71, 0.56)
const POWDER := Color(0.93, 0.96, 1.0)
const MAX_WORKS := 160 # Abandoned earthworks that stay on the map.
const MISS := 22.0 # Metres beside the target.
const ESCORTED := 4 # One in this many land groups of a side has an anti-air gun.
const CALLSIGNS := {
	false: ["ANVIL", "HAMMER", "SABRE", "LANCER", "GRANITE", "BADGER", "WARDEN", "BULLDOG"],
	true: ["KODIAK", "VOLGA", "SICKLE", "TUNDRA", "COBALT", "JACKAL", "ONYX", "VIPERA"],
}

var world: Node3D
var battle: AIR_BATTLE
var terrain: Node3D
var map: WAR_MAP
var sectors: Array[SECTOR] = []
var airports: Array[AIRPORT] = []
var groups: Array[GROUP] = [] # Garrisons included.
var units: Array[UNIT] = []
var commanders := {} # By side: false for allied and true for enemy.
var running := false
## Shown for the tests: how many units each side has lost.
var losses := {false: 0, true: 0}

var _batches := {} # Look to AIR_BATTLE.Batch.
var _shells: AIR_BATTLE.Batch
var _blasts: AIR_BATTLE.Batch
var _dust: AIR_BATTLE.Batch
var _next_dust := 0
var _flak: Array[Dictionary] = [] # Bursts to come.
var _gunner := 0
var _plumes: AIR_BATTLE.Batch
var _next_plume := 0
var _next_shell := 0
var _next_blast := 0
var _flying: Array[Dictionary] = [] # Shells on their way, with what they will do.
var _works: Array[Array] = [] # Abandoned earthworks, oldest first.
var _smokes: Array[float] = [] # When each burning wreck goes out.
var _tick := 0
var _near: Array[UNIT] = []
var _cursor := 0
var _named := {false: 0, true: 0}
var _headings := {} # Yaw toward the enemy, by side.
var _rng := RandomNumberGenerator.new() # For what is only seen.


func setup(owner_world: Node3D) -> void:
	world = owner_world
	battle = world.battle
	terrain = world.terrain
	map = WAR_MAP.new(terrain)


func _ready() -> void:
	process_physics_priority = 1
	_shells = AIR_BATTLE.Batch.new(_shell_mesh(), SHELL_SLOTS)
	add_child(_shells.node)
	_blasts = AIR_BATTLE.Batch.new(battle._blast_mesh(), BLAST_SLOTS)
	add_child(_blasts.node)
	_dust = AIR_BATTLE.Batch.new(_dust_mesh(), DUST_SLOTS)
	add_child(_dust.node)
	_plumes = AIR_BATTLE.Batch.new(_dust_mesh(), PLUME_SLOTS)
	add_child(_plumes.node)
	for kind: String in CATALOG.KINDS:
		_batch(kind)


func _exit_tree() -> void:
	clear()


# --- Operations ---

## "army" is how many groups each side may have, "land" and "sea" how many sectors there are, and
## "income" multiplies the supply of each side.
func begin(rules: Dictionary, new_seed: int) -> void:
	map.lay_out(rules.land, rules.sea, new_seed)
	terrain.level(map.airfields.filter(func(field): return not field.naval).map(func(field): return field.ground()))
	for site in map.sites:
		var sector := SECTOR.new()
		sector.front = self
		sector.title = WAR_MAP.NAMES[sectors.size() % WAR_MAP.NAMES.size()]
		sector.kind = site.kind
		sector.at = site.at
		sector.naval = site.naval
		sector.is_enemy = site.hostile
		sector.position = Vector3(site.at.x, maxf(terrain.surface_height(site.at.x, site.at.y), 0.0), site.at.y)
		sectors.append(sector)
	for i in sectors.size():
		for link in map.sites[i].links:
			sectors[i].links.append(sectors[link])
	for field in map.airfields:
		var airport := AIRPORT.new()
		airport.setup(self, sectors[field.site], field)
		airports.append(airport)
		add_child(airport)
	for side: bool in [false, true]:
		var home := headquarters(side)
		var far := headquarters(not side)
		var toward := far.at - home.at
		_headings[side] = atan2(-toward.x, -toward.y)
	for sector in sectors:
		sector.garrison = new_garrison(sector)
		sector.buildings.resize(sector.layout().size())
		for i in sector.buildings.size():
			build(sector, i)
	for side: bool in [false, true]:
		commanders[side] = COMMANDER.new(self, side, rules.army[side], rules.income[side], rules.air[side])
		commanders[side].muster()
	running = true


func clear() -> void:
	running = false
	for airport in airports:
		airport.close()
	airports.clear()
	for unit in get_children():
		if unit is UNIT:
			unit.undress()
			unit.group = null
			unit.queue_free()
			for name: StringName in [&"targets", &"friendlies", &"allies", &"surface"]:
				if unit.is_in_group(name):
					unit.remove_from_group(name)
	for entry: Array in _works:
		release_slot(entry[0], entry[1])
	_works.clear()
	# These refer to each other, which would keep them in memory.
	for group in groups:
		group.contacts.clear()
		group.units.clear()
		group.sector = null
	for sector in sectors:
		sector.links.clear()
		sector.buildings.clear()
		sector.garrison = null
	for side in commanders:
		commanders[side].dismiss()
	commanders.clear()
	groups.clear()
	units.clear()
	_near.clear()
	sectors.clear()
	_flying.clear()
	_flak.clear()
	_named = {false: 0, true: 0}
	losses = {false: 0, true: 0}


## The land headquarters of a side, or its harbor on a map without land.
func headquarters(hostile: bool) -> SECTOR:
	var harbor: SECTOR
	for i in sectors.size():
		if map.sites[i].hostile == hostile:
			if map.sites[i].kind == "headquarters":
				return sectors[i]
			if map.sites[i].kind == "harbor":
				harbor = sectors[i]
	return harbor


func sectors_of(hostile: bool) -> Array[SECTOR]:
	return sectors.filter(func(sector): return sector.is_enemy == hostile)


func airports_of(hostile: bool) -> Array[AIRPORT]:
	return airports.filter(func(airport): return airport.is_enemy == hostile)


## The open airport of a side that is closest to a place, or null.
func nearest_airport(hostile: bool, to: Vector3) -> AIRPORT:
	var best: AIRPORT
	for airport in airports_of(hostile):
		if airport.is_open() and (best == null or airport.position.distance_squared_to(to) < best.position.distance_squared_to(to)):
			best = airport
	return best


func yaw_to_enemy(sector: SECTOR, hostile: bool) -> float:
	# Toward the neighbors that belong to the other side, if there are any.
	var toward := Vector2.ZERO
	for other in sector.links:
		if other.is_enemy != hostile:
			toward += (other.at - sector.at).normalized()
	return atan2(-toward.x, -toward.y) if toward.length() > 0.2 else _headings[hostile]


## Which place a group takes among those of its side in a sector.
func groups_in(sector: SECTOR, group: GROUP) -> int:
	var index := 0
	for other in groups:
		if other == group:
			break
		if other.sector == sector and other.is_enemy == group.is_enemy and not other.fixed \
				and other.rules.get("stays_back", false) == group.rules.get("stays_back", false):
			index += 1
	return index


# --- Raising units ---

func new_garrison(sector: SECTOR) -> GROUP:
	var group := GROUP.new(self, "garrison", sector.is_enemy, sector.title)
	group.naval = sector.naval
	group.sector = sector
	groups.append(group)
	return group


## Put up one building of a sector, in place of its ruin if there is one.
func build(sector: SECTOR, index: int) -> void:
	var ruin: Variant = sector.buildings[index]
	if is_instance_valid(ruin):
		ruin.undress()
		ruin.queue_free()
	var entry: Array = sector.layout()[index]
	var yaw := yaw_to_enemy(sector, sector.is_enemy)
	var at := _building_place(sector, (entry[1] as Vector2).rotated(-yaw))
	var unit := _raise(entry[0], sector.is_enemy, at, yaw + deg_to_rad(entry[2]))
	sector.buildings[index] = unit
	if unit.spec.worth > 0.0:
		sector.garrison.add(unit)


## Near the planned offset, where the ground is dry and even.
func _building_place(sector: SECTOR, offset: Vector2) -> Vector2:
	var best := sector.at + offset
	if sector.naval:
		return best
	var least := INF
	for share: float in [1.0, 0.8, 0.6]:
		for turn: float in [0.0, 0.25, -0.25, 0.5, -0.5]:
			var at := sector.at + (offset * share).rotated(turn)
			var height: float = terrain.surface_height(at.x, at.y)
			var rise: float = absf(terrain.surface_height(at.x + 25.0, at.y) - terrain.surface_height(at.x - 25.0, at.y)) \
				+ absf(terrain.surface_height(at.x, at.y + 25.0) - terrain.surface_height(at.x, at.y - 25.0))
			var cost := rise + (1000.0 if height < 2.0 else 0.0) + absf(turn) * 4.0 + (1.0 - share) * 6.0
			if cost < least:
				least = cost
				best = at
	return best


## A new group of one of the kinds in war_group.gd, in column at a place.
func raise_group(kind: String, hostile: bool, at: Vector2, yaw: float) -> GROUP:
	_named[hostile] += 1
	var names: Array = CALLSIGNS[hostile]
	var number: int = _named[hostile] - 1
	var group := GROUP.new(self, kind, hostile, "%s %d" % [names[number % names.size()], number / names.size() + 1])
	var back := Vector2(sin(yaw), cos(yaw))
	var gap: float = group.rules.get("gap", GROUP.COLUMN_GAP)
	var kinds: Array = group.rules.units + (["aa"] if _wants_escort(group) else [])
	for i in kinds.size():
		var spot: Vector2 = at + back * i * gap
		if not map.is_open(spot, group.naval):
			spot = at + back.orthogonal() * (i % 3 - 1) * 14.0
		group.add(_raise(kinds[i], hostile, spot, yaw))
	groups.append(group)
	group.settle(at, yaw)
	return group


## Whether its side has fewer anti-air guns on the move than it should. Most groups have none, so
## that an attacker finds some to go for.
func _wants_escort(group: GROUP) -> bool:
	if group.naval:
		return false
	var others := groups.filter(func(other): return other.is_enemy == group.is_enemy and not other.fixed and not other.naval)
	var escorted := others.filter(func(other): return other.units.any(func(unit): return unit.kind == "aa")).size()
	return (escorted + 1) * ESCORTED <= others.size() + 1


func _raise(kind: String, hostile: bool, at: Vector2, yaw: float) -> UNIT:
	var unit := UNIT.new()
	unit.front = self
	unit.setup(kind, hostile, terrain, battle)
	unit.deploy(at, yaw)
	unit.destroyed.connect(_on_unit_destroyed.bind(unit), CONNECT_ONE_SHOT)
	add_child(unit)
	units.append(unit)
	return unit


func _on_unit_destroyed(unit: UNIT) -> void:
	units.erase(unit)
	losses[unit.is_enemy] += 1
	var group := unit.group
	unit.group = null
	if group:
		group.lose(unit)
		if group.is_lost() and not group.fixed:
			groups.erase(group)
			group_lost.emit(group)
			group.sector = null
			group.contacts.clear()
	world.surface_unit_destroyed(unit)


## Tell every jet that may have been after a unit that it is out of reach.
func drop_contact(unit: Node3D) -> void:
	world._drop_contact(unit)


func sector_fell(sector: SECTOR) -> void:
	groups = groups.filter(func(group): return not group.fixed or not group.is_lost() or group == sector.garrison \
		or sectors.any(func(other): return other.garrison == group))
	sector_captured.emit(sector)
	for side: bool in [false, true]:
		if sector == headquarters(side) and sector.is_enemy != side:
			running = false
			decided.emit(side)


# --- Steps ---

func _physics_process(_delta: float) -> void:
	_tick += 1
	_land_shells()
	_burst_flak()
	if running:
		if _tick % FLAK_TICKS == 0:
			_fire_flak()
		if _tick % NEAR_TICKS == 0:
			_find_near()
		for unit in _near:
			if unit.alive:
				unit.step(battle.now)
		for i in mini(ceili(units.size() / float(UNIT_TICKS)), units.size()):
			_cursor = (_cursor + 1) % units.size()
			units[_cursor].step(battle.now)
		var seconds := GROUP_TICKS * get_physics_process_delta_time()
		for i in range(groups.size() - 1, -1, -1):
			if i < groups.size() and (i + _tick) % GROUP_TICKS == 0:
				groups[i].step(seconds)
		for i in sectors.size():
			if running and (i * 3 + _tick) % GROUP_TICKS == 0:
				sectors[i].step(seconds)
		for side: bool in commanders:
			if running and (_tick + (COMMAND_TICKS / 2 if side else 0)) % COMMAND_TICKS == 0:
				commanders[side].step(COMMAND_TICKS * get_physics_process_delta_time())
	for batch: AIR_BATTLE.Batch in _batches.values():
		batch.upload(battle.now)
	_shells.upload(battle.now)
	_blasts.upload(battle.now)
	_dust.upload(battle.now)
	_plumes.upload(battle.now)


## Those that can move, nearest first, and whatever the player has selected.
func _find_near() -> void:
	var eye: Vector3 = battle._eye()
	var ranks := PackedInt64Array() # Distance in the high bits and index in the low ones.
	for i in units.size():
		var gap := units[i].global_position.distance_squared_to(eye)
		if gap < NEAR_RANGE * NEAR_RANGE and units[i].spec.speed > 0.0:
			ranks.append((int(gap) << 16) | i)
	ranks.sort()
	_near.clear()
	for rank in mini(ranks.size(), MOST_NEAR):
		_near.append(units[ranks[rank] & 0xffff])
	var player: Variant = world.get("jet") # The battle behind the main menu has none.
	var tracked: Variant = player.targeting.tracked if player else null
	if is_instance_valid(tracked) and tracked is UNIT and tracked.alive and not _near.has(tracked):
		_near.append(tracked)


# --- Shooting ---

## A unit fires at another. Whether it hits is settled, but takes effect when the shell arrives.
func fire(shooter: UNIT, prey: Node3D, arms: Dictionary, hits: bool) -> void:
	var from := shooter.muzzle()
	var at: Vector3 = prey.global_position
	if not hits:
		at += Vector3(_rng.randf_range(-MISS, MISS), 0.0, _rng.randf_range(-MISS, MISS))
		at.y = maxf(terrain.surface_height(at.x, at.z), 0.0)
	var time: float = from.distance_to(at) / arms.flight
	var indirect: bool = arms.get("indirect", false)
	if indirect: # Long enough on the way that the target has to be led.
		at += prey.velocity * time
	_flying.append({"at": at, "prey": prey if hits else null, "until": battle.now + time, "blast": arms.blast,
		"damage": arms.damage * arms.versus[prey.spec.hardness]})
	var eye: Vector3 = battle._eye()
	if minf(eye.distance_to(from), eye.distance_to(at) if indirect else INF) > SHOWN_RANGE:
		return
	_flash(from, 1.6 + arms.blast * 3.0)
	var tint := Color(1.0, 0.42, 0.20) if shooter.is_enemy else Color(0.55, 1.0, 0.62)
	if indirect:
		_streak(from, (at - from) / time, time, tint, 0.0, 8.0 * ARC * from.distance_to(at) / (time * time))
	else:
		for i: int in arms.get("burst", 1):
			_streak(from, from.direction_to(at) * arms.flight, time, tint, i * 0.14)
	if eye.distance_to(from) < HEARD_RANGE:
		AudioBank.play_at("ground_impact", from, 60.0 + arms.blast * 90.0, -7.0)


func _land_shells() -> void:
	for i in range(_flying.size() - 1, -1, -1):
		var shell := _flying[i]
		if battle.now < shell.until:
			continue
		_flying.remove_at(i)
		if is_instance_valid(shell.prey) and shell.prey.alive:
			shell.prey.take_shell(shell.damage)
		if battle._eye().distance_to(shell.at) < SHOWN_RANGE:
			if shell.blast >= HEAVY:
				_explode(shell.at, shell.blast, shell.prey != null)
			else:
				_fireball(shell.at + Vector3.UP * 1.5, shell.blast)


# --- Flak ---

## The next gun fires a salvo at the nearest hostile jet, if there is one. Those that guard a sector
## far behind the front keep quiet.
func _fire_flak() -> void:
	if battle.cease_fire:
		return
	for i in units.size():
		_gunner = (_gunner + 1) % units.size()
		var gun := units[_gunner]
		if not gun.spec.defense in ["flak", "deck_gun"] or not gun.alive:
			continue
		if gun.group and gun.group.fixed and gun.group.sector and not gun.group.sector.is_front():
			continue
		var prey := _flak_target(gun)
		if prey:
			for burst in _rng.randi_range(FLAK_BURSTS.x, FLAK_BURSTS.y):
				var aside := Vector3(_rng.randfn(), _rng.randfn() * 0.6, _rng.randfn()).normalized() * _rng.randf_range(FLAK_SPREAD.x, FLAK_SPREAD.y)
				_flak.append({"prey": prey, "aside": aside, "until": battle.now + _rng.randf_range(FLAK_TIME.x, FLAK_TIME.y)})
		return


func _flak_target(gun: UNIT) -> CharacterBody3D:
	var best: CharacterBody3D
	var least := FLAK_RANGE
	for jet in battle.jets:
		if jet.is_enemy == gun.is_enemy or jet.dead or jet.run or jet == battle.player:
			continue
		var at: Vector3 = jet.current_position()
		var gap := at.distance_to(gun.global_position)
		if gap < least and at.y > gun.global_position.y + FLAK_FLOOR:
			least = gap
			best = jet
	return best


func _burst_flak() -> void:
	for i in range(_flak.size() - 1, -1, -1):
		var burst := _flak[i]
		if battle.now < burst.until:
			continue
		_flak.remove_at(i)
		if not is_instance_valid(burst.prey) or burst.prey.dead:
			continue
		var at: Vector3 = burst.prey.current_position() + burst.aside
		var gap: float = battle._eye().distance_to(at)
		if gap < FLAK_CLEAR:
			continue
		if burst.aside.length() < FLAK_REACH:
			burst.prey.take_flak(FLAK_DAMAGE)
		if gap > SHOWN_RANGE:
			continue
		_flash(at, 15.0)
		# Between -1 and 0 means a puff that is there at once, see war_dust.gdshader.
		_plume(at, FLAK_SMOKE.srgb_to_linear(), FLAK_SIZE * _rng.randf_range(0.75, 1.25), -0.5)
		if gap < FLAK_HEARD:
			AudioBank.play_at("explosion", at, 90.0, -9.0)


func _flash(at: Vector3, size: float) -> void:
	_next_blast = (_next_blast + 1) % BLAST_SLOTS
	_blasts.write(_next_blast, Transform3D(Basis.IDENTITY, at), Color(), Color(battle.now - 0.75, size * 3.0, 1.0, _rng.randf()))


func _fireball(at: Vector3, size: float, delay := 0.0) -> void:
	_next_blast = (_next_blast + 1) % BLAST_SLOTS
	_blasts.write(_next_blast, Transform3D(Basis.IDENTITY, at), Color(), Color(battle.now + delay, size, 0.0, _rng.randf()))


## A shell of artillery lands: a flash, a cluster of fireballs, a fountain of earth or water, and dark
## smoke that hangs in the air for a while. One that misses at sea only throws up water.
func _explode(at: Vector3, blast: float, struck: bool) -> void:
	var wet: bool = terrain.surface_height(at.x, at.z) < 0.0
	var tint := (POWDER if wet or _is_snowy(at) else CLODS).srgb_to_linear()
	for i in SPLASH_PUFFS:
		var share := i / (SPLASH_PUFFS - 1.0)
		_plume(at, tint, SPLASH_SIZE * lerpf(1.3, 0.7, share) * _rng.randf_range(0.85, 1.15), lerpf(SPLASH_RISE.x, SPLASH_RISE.y, share))
	if battle._eye().distance_to(at) < IMPACT_HEARD:
		AudioBank.play_at("water_impact" if wet and not struck else "explosion", at, 260.0)
	if wet and not struck:
		return
	_flash(at + Vector3.UP * 12.0, 30.0 * blast)
	for i in FIREBALLS:
		var aside := Vector3.ZERO if i == 0 else Vector3(_rng.randf_range(-22.0, 22.0), _rng.randf_range(4.0, 26.0), _rng.randf_range(-22.0, 22.0))
		_fireball(at + Vector3.UP * 8.0 + aside, blast * FIREBALL_SIZE * (1.0 if i == 0 else _rng.randf_range(0.45, 0.75)), i * 0.07)
	for i in SMOKE_PUFFS:
		var share := i / (SMOKE_PUFFS - 1.0)
		var aside := Vector3(_rng.randf_range(-16.0, 16.0), 0.0, _rng.randf_range(-16.0, 16.0))
		# Less than 0 means smoke, see war_dust.gdshader.
		_plume(at + aside, SMOKE.srgb_to_linear() * _rng.randf_range(0.75, 1.25), SMOKE_SIZE * lerpf(0.75, 1.1, share), -lerpf(SMOKE_RISE.x, SMOKE_RISE.y, share), 0.25 + 0.5 * share)


func _plume(at: Vector3, tint: Color, size: float, rise: float, delay := 0.0) -> void:
	_next_plume = (_next_plume + 1) % PLUME_SLOTS
	_plumes.write(_next_plume, Transform3D(Basis.IDENTITY, at), tint, Color(battle.now + delay, size, _rng.randf(), rise))


func _is_snowy(at: Vector3) -> bool:
	return at.y > terrain.stage.snow_line + terrain.stage.snow_blend * 0.5


func _puff(at: Vector3, tint: Color, size: float) -> void:
	_next_dust = (_next_dust + 1) % DUST_SLOTS
	_dust.write(_next_dust, Transform3D(Basis.IDENTITY, at), tint, Color(battle.now, size, _rng.randf(), 0.0))


## "fall" bends the way of a shell into an arc. It is how fast it falls, in metres per second squared.
func _streak(from: Vector3, motion: Vector3, time: float, tint: Color, delay: float, fall := 0.0) -> void:
	_next_shell = (_next_shell + 1) % SHELL_SLOTS
	_shells.write(_next_shell, Transform3D(Basis.from_scale(Vector3.ONE * (1.0 + fall)), from), Color(tint, time), Color(motion.x, motion.y, motion.z, battle.now + delay))


## Only so many wrecks burn at a time, and only those near the view.
func may_smoke(at: Vector3) -> bool:
	_smokes = _smokes.filter(func(until): return until > battle.now)
	if _smokes.size() >= MAX_SMOKE or battle._eye().distance_to(at) > SMOKE_RANGE:
		return false
	_smokes.append(battle.now + 45.0)
	return true


# --- Drawing ---

func _batch(look: String) -> AIR_BATTLE.Batch:
	if not _batches.has(look):
		var batch := AIR_BATTLE.Batch.new(MODELS.mesh_of(look), 64)
		batch.node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(batch.node)
		_batches[look] = batch
	return _batches[look]


func take_slot(look: String) -> int:
	return _batch(look).take()


func release_slot(look: String, slot: int) -> void:
	_batch(look).release(slot)


func write(look: String, slot: int, pose: Transform3D, tint: Color, motion: Vector3) -> void:
	_batch(look).write(slot, pose, tint, Color(motion.x, motion.y, motion.z, battle.now))


## The holes of a unit that has moved on. The oldest disappear when there are too many.
func abandon_works(look: String, slot: int) -> void:
	_works.append([look, slot])
	if _works.size() > MAX_WORKS:
		var oldest: Array = _works.pop_front()
		release_slot(oldest[0], oldest[1])


## One puff behind a vehicle on the move. The oldest makes room for it. Returns the seconds until the
## vehicle should raise the next one.
func raise_dust(at: Vector3) -> float:
	var gap: float = battle._eye().distance_to(at)
	if gap > DUST_RANGE:
		return DUST_TIME * 2.0
	var far := gap > DUST_NEAR
	var tint := POWDER if _is_snowy(at) else DIRT
	_puff(at, tint.srgb_to_linear(), DUST_SIZE * (1.5 if far else 1.0) * _rng.randf_range(0.8, 1.2))
	return DUST_TIME * (2.0 if far else 1.0)


func _dust_mesh() -> Mesh:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 2.0
	quad.material = battle._material(preload("res://shaders/war_dust.gdshader"), 99)
	return quad


func _shell_mesh() -> Mesh:
	var strip := PlaneMesh.new()
	strip.size = Vector2(2.0, 1.0)
	strip.subdivide_depth = 7 # Arcs have bent trails.
	strip.center_offset = Vector3(0.0, 0.0, 0.5)
	strip.material = battle._material(preload("res://shaders/war_shell.gdshader"), 103)
	return strip
