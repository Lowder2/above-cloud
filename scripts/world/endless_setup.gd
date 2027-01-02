extends RefCounted
## Saved flights use aircraft IDs and the names of skills, independent of menu order.

const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const PROGRESSIVE := "progressive"
const ATTACKER_WARNING := "Ground attack aircraft such as the A-10C are slow and bad at dogfighting."
const DEFAULTS := {
	"allies": [{"count": 1, "aircraft": "f35a", "skill": "PILOT"}],
	"enemies": [{"count": 4, "aircraft": "mig21bis", "skill": PROGRESSIVE}],
	"grow": true,
}


static func skills(hostile: bool) -> Dictionary:
	var choices := {}
	if hostile:
		choices[PROGRESSIVE] = "Progressive"
	for level in PILOT.PROFILES:
		var key: String = PILOT.Skill.find_key(level)
		choices[key] = PILOT.PROFILES[level].get("name", key.capitalize())
	return choices


## Whether a pilot with this skill flies an aircraft. Devils are picky.
static func flies(skill: String, aircraft: String) -> bool:
	return skill == PROGRESSIVE or PILOT.Skill[skill] <= PILOT.best_for(aircraft)


## Replaces a pilot who does not fly the aircraft of a flight with the best one who does.
static func settle_pilot(flight: Dictionary) -> void:
	if not flies(flight.skill, flight.aircraft):
		flight.skill = PILOT.Skill.find_key(PILOT.best_for(flight.aircraft))


## Whether an aircraft can take part.
static func offers(model: Dictionary) -> bool:
	return model.get("tactics", "fight") != "bomb"


## Whether either side, or the player, brings aircraft that are made for attacking the ground.
static func has_attackers(setup: Dictionary, player_aircraft: String) -> bool:
	return CATALOG.tactics(player_aircraft) == "attack" \
		or (setup.allies + setup.enemies).any(func(flight): return CATALOG.tactics(flight.aircraft) == "attack")


static func normalize(saved: Variant) -> Dictionary:
	if not saved is Dictionary:
		saved = {}
	var setup := {"grow": saved.grow if saved.get("grow") is bool else DEFAULTS.grow}
	# Bombers need ground targets, which there are none of here.
	var models := CATALOG.get_all().filter(offers).map(func(model): return model.id)
	for side in ["allies", "enemies"]:
		var default_flight: Dictionary = DEFAULTS[side][0]
		var fallback: String = default_flight.aircraft
		if not models.has(fallback) and not models.is_empty():
			fallback = models[0]
		var available := skills(side == "enemies")
		var flights: Array = []
		var source: Variant = saved.get(side)
		if source is Array:
			for row in source:
				if not row is Dictionary or not row.get("count") is int or row.count <= 0:
					continue
				flights.append({
					"count": row.count,
					"aircraft": row.aircraft if models.has(row.get("aircraft")) else fallback,
					"skill": row.skill if available.has(row.get("skill")) else default_flight.skill,
				})
		# An explicitly empty allied flight is a valid solo sortie.
		if flights.is_empty() and not (side == "allies" and source is Array and source.is_empty()):
			flights.append({"count": default_flight.count, "aircraft": fallback, "skill": default_flight.skill})
		flights.map(settle_pilot)
		setup[side] = flights
	return setup


static func total(flights: Array) -> int:
	var count := 0
	for flight in flights:
		count += flight.count
	return count


## Rough enemy-to-friendly strength in round 1. 1.0 is even and 2.0 favors the enemy two to one.
static func balance(setup: Dictionary, player_aircraft: String) -> float:
	var airframes := {}
	for model in CATALOG.get_all():
		var stats: Array = model.flight_profile.stats.values()
		airframes[model.id] = stats.reduce(func(sum, stat): return sum + stat, 0.0) / stats.size()
	var strength := func(flights: Array) -> float:
		var sum := 0.0
		for flight in flights:
			# Progressive flights open with Novices.
			var level: int = PILOT.Skill.NOVICE if flight.skill == PROGRESSIVE else PILOT.Skill[flight.skill]
			sum += flight.count * PILOT.PROFILES[level].threat * airframes[flight.aircraft]
		return sum
	# Rate the human as a Pilot in the selected aircraft.
	var player := [{"count": 1, "aircraft": player_aircraft, "skill": "PILOT"}]
	return strength.call(setup.enemies) / strength.call(setup.allies + player)


static func roster(flights: Array, reinforcements := 0, wave := 1) -> Array[Dictionary]:
	if flights.is_empty():
		return []
	var slots: Array[Dictionary] = []
	for flight in flights:
		for i in flight.count:
			slots.append(flight)
	# Cycle through the original slots to keep each model and skill in proportion.
	var initial := slots.size()
	for i in reinforcements:
		slots.append(slots[i % initial])
	var progressive := slots.filter(func(slot): return slot.skill == PROGRESSIVE)
	var levels := _progression(wave, progressive.size())
	levels.shuffle()
	var result: Array[Dictionary] = []
	for slot in slots:
		var level: int = levels.pop_back() if slot.skill == PROGRESSIVE else PILOT.Skill[slot.skill]
		result.append({"aircraft": slot.aircraft, "level": level})
	return result


static func _progression(wave: int, count: int) -> Array[int]:
	# The classic curve of skills applies only to flights set to Progressive.
	var experienced := ceili(count * clampf((wave - 10) * 0.01, 0.0, 0.90))
	var aces := ceili(count * clampf((wave - 30) * 0.006, 0.0, 0.70))
	var levels: Array[int] = []
	for i in count:
		if i < aces:
			levels.append(PILOT.Skill.ACE)
		elif i < experienced:
			levels.append(PILOT.Skill.PILOT)
		else:
			levels.append(PILOT.Skill.NOVICE)
	return levels
