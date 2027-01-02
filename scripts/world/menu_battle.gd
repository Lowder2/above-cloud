extends RefCounted
## Who fights behind the main menu, where and when. Every visit gets another map, sky and cast.

const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const BATTLEGROUND := preload("res://scripts/world/battleground.gd")
const EPHEMERIS := preload("res://scripts/world/ephemeris.gd")

const PILOTS := 10 # On each side.
const PILOT_TYPES := 2 # Per side. Every model has to be loaded first.
const BOMBER := "b29"

enum Light { DAY, LOW_SUN, NIGHT }
## How high the sun stands, in degrees.
const SUN := {Light.DAY: Vector2(14.0, 90.0), Light.LOW_SUN: Vector2(-3.0, 11.0), Light.NIGHT: Vector2(-90.0, -14.0)}
const LIGHTS := [Light.DAY, Light.DAY, Light.LOW_SUN, Light.LOW_SUN, Light.NIGHT]
## At night the moon has to shine, or there would be little to see.
const MOON_HEIGHT := 20.0
const MOON_LIT := 0.5
const NIGHT_GLOOM := 0.05 # Of the darkest weather that lets it through.
const ATTEMPTS := 600

static var _bags := {}


## A choice like those of the player, see battleground.gd.
static func pick_place() -> Dictionary:
	var choice := BATTLEGROUND.DEFAULTS.duplicate()
	choice.map = _draw("maps", BATTLEGROUND.MAPS.keys())
	var light: Light = _draw("lights", LIGHTS)
	choice.clouds = _draw("clouds", BATTLEGROUND.CLOUDS.keys())
	if light == Light.NIGHT:
		while BATTLEGROUND.CLOUDS[choice.clouds].gloom > NIGHT_GLOOM:
			choice.clouds = BATTLEGROUND.CLOUDS.keys().pick_random()
	var stage: Resource = load(BATTLEGROUND.MAPS[choice.map].stage)
	for attempt in ATTEMPTS:
		var month := randi_range(1, 12)
		var day := randi_range(1, BATTLEGROUND.days_in(month))
		var hour := snappedf(randf_range(0.0, 23.9), 0.1)
		if _suits(light, stage, month, day, hour):
			choice.merge({"month": month, "day": day, "hour": hour}, true)
			break
	return choice


static func _suits(light: Light, stage: Resource, month: int, day: int, hour: float) -> bool:
	var moment := EPHEMERIS.day_number(BATTLEGROUND.YEAR, month, day, hour - stage.longitude / 15.0)
	var sun := _degrees(EPHEMERIS.sun_direction(moment, stage.latitude, stage.longitude))
	if sun < SUN[light].x or sun > SUN[light].y:
		return false
	return light != Light.NIGHT or (EPHEMERIS.moon_phase(moment) > MOON_LIT
		and _degrees(EPHEMERIS.moon_direction(moment, stage.latitude, stage.longitude)) > MOON_HEIGHT)


static func _degrees(direction: Vector3) -> float:
	return rad_to_deg(asin(clampf(direction.y, -1.0, 1.0)))


## Aircraft IDs: "aces" are four fighters of different types that can do a Wingbreak, "attackers"
## and "bombers" one for each side, and "pilots" the types that the many others fly, for each side.
static func pick_cast() -> Dictionary:
	var fighters := []
	var attackers := []
	for paints: Array in CATALOG.by_type().values():
		match CATALOG.tactics(paints[0].id):
			"fight":
				fighters.append(paints)
			"attack":
				attackers.append_array(paints)
	fighters.shuffle()
	attackers.shuffle()
	var paint := func(paints: Array) -> String: return paints.pick_random().id
	var pilots := []
	for side in 2:
		# Both sides fly other types, as far as there are enough.
		var types := range(PILOT_TYPES).map(func(i): return fighters[(side * PILOT_TYPES + i) % fighters.size()])
		pilots.append(types.map(paint))
	fighters = fighters.filter(func(paints): return CATALOG.can_wingbreak(paints[0].id))
	fighters.shuffle()
	return {
		"aces": fighters.slice(0, 4).map(paint),
		"attackers": range(2).map(func(side): return attackers[side % attackers.size()].id),
		"pilots": pilots,
		"bombers": [BOMBER, BOMBER],
	}


## Everything the scene needs, to load it behind the cover.
static func files(place: Dictionary, cast: Dictionary) -> Array[String]:
	var paths := CATALOG.model_paths(cast.aces + cast.attackers + cast.pilots[0] + cast.pilots[1] + cast.bombers)
	paths.append(BATTLEGROUND.MAPS[place.map].stage)
	return paths


## Takes turns: nothing comes again before all others have.
static func _draw(bag: String, entries: Array) -> Variant:
	var state: Dictionary = _bags.get_or_add(bag, {"left": [], "last": null})
	if state.left.is_empty():
		state.left = entries.duplicate()
		state.left.shuffle()
		if state.left[-1] == state.last:
			state.left.reverse()
	state.last = state.left.pop_back()
	return state.last
