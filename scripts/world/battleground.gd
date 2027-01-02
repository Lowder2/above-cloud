extends RefCounted
## Where and when a flight takes place: the map, the date and time, and the clouds. Saved
## choices use IDs, so the order of these lists can change freely.

const YEAR := 2026 # Sets the phase of the moon.
const DAY_MINUTES := 30.0 # Of play in which a whole day passes in the endless modes.
## "text" describes the map in the menu, which shows assets/ui/maps/<ID>.webp above it. "war" is who
## fights there in Endless Warfare, next to the aircraft: an army, a fleet or both.
const MAPS := {
	"archipelago": {"name": "Archipelago", "stage": "res://stages/islands.tres", "war": "both", "text": "Green islands in a warm sea."},
	"ocean": {"name": "Open Ocean", "stage": "res://stages/ocean.tres", "war": "sea", "text": "Nothing but water, from horizon to horizon."},
	"farmland": {"name": "Farmland", "stage": "res://stages/farmland.tres", "war": "land", "text": "A wide plain of fields, villages and a river."},
	"highlands": {"name": "Highlands", "stage": "res://stages/highlands.tres", "war": "land", "text": "Snowy peaks up to 1900 m around a long lake."},
}
## What the menu says about a map in Endless Warfare instead.
const WARS := {
	"land": "Land and air. Two armies.",
	"sea": "Sea and air. Two fleets.",
	"both": "Land, sea and air. Armies cross in landing craft.",
}
## "cover" and "high" are explained at set_cover() in cloud_volume.gd. "haze" and "sea" multiply the fog and
## the waves of the map, and "gloom" is how much the sky darkens, from 0 to 1. "start" is the
## least height to begin at, if any.
const CLOUDS := {
	"clear": {"name": "Clear", "text": "no clouds", "cover": Vector3(1.0, 1.4, 1.0), "high": 0.0, "haze": 0.85, "gloom": 0.0, "sea": 0.85},
	"few": {"name": "Few", "text": "few clouds", "cover": Vector3(0.66, 1.05, 0.85), "high": 0.35, "haze": 0.9, "gloom": 0.0, "sea": 0.95},
	"scattered": {"name": "Scattered", "text": "scattered clouds", "cover": Vector3(0.40, 0.86, 1.0), "high": 0.45, "haze": 1.0, "gloom": 0.0, "sea": 1.0},
	"broken": {"name": "Broken", "text": "broken clouds", "cover": Vector3(0.10, 0.62, 1.0), "high": 0.5, "haze": 1.1, "gloom": 0.12, "sea": 1.05},
	"deck": {"name": "Low deck", "text": "a low deck of cloud", "cover": Vector3(-0.60, 0.10, 0.5), "high": 0.4, "haze": 1.15, "gloom": 0.1, "sea": 0.9, "start": 2700.0},
	"storm": {"name": "Storm", "text": "storm clouds", "cover": Vector3(-0.25, 0.35, 1.0), "high": 0.8, "haze": 1.9, "gloom": 0.8, "sea": 1.3},
}
## Dates near the equinox keep the sun at about the same height on every map.
const PRESETS := [
	{"name": "Fair Afternoon", "month": 6, "day": 21, "hour": 15.0, "clouds": "scattered"},
	{"name": "High Noon", "month": 6, "day": 21, "hour": 12.0, "clouds": "few"},
	{"name": "First Light", "month": 9, "day": 23, "hour": 5.6, "clouds": "few"},
	{"name": "Sea of Clouds", "month": 9, "day": 23, "hour": 6.6, "clouds": "deck"},
	{"name": "Golden Hour", "month": 9, "day": 23, "hour": 17.0, "clouds": "scattered"},
	{"name": "Burning Sky", "month": 9, "day": 23, "hour": 17.8, "clouds": "broken"},
	{"name": "Storm Front", "month": 10, "day": 14, "hour": 14.0, "clouds": "storm"},
	{"name": "Full Moon", "month": 9, "day": 26, "hour": 22.5, "clouds": "few"},
	{"name": "Starlight", "month": 9, "day": 11, "hour": 23.0, "clouds": "clear"},
]
## "cycle" lets day and night pass in the endless modes. The others ignore it.
const DEFAULTS := {"map": "archipelago", "month": 6, "day": 21, "hour": 15.0, "clouds": "scattered", "cycle": true}
const MONTHS := ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]


static func normalize(saved: Variant) -> Dictionary:
	var choice := DEFAULTS.duplicate()
	if not saved is Dictionary:
		return choice
	if MAPS.has(saved.get("map")):
		choice.map = saved.map
	if CLOUDS.has(saved.get("clouds")):
		choice.clouds = saved.clouds
	if saved.get("cycle") is bool:
		choice.cycle = saved.cycle
	for key: String in ["month", "day", "hour"]:
		if saved.get(key) is int or saved.get(key) is float:
			choice[key] = saved[key]
	choice.month = clampi(choice.month, 1, 12)
	choice.day = clampi(choice.day, 1, days_in(choice.month))
	choice.hour = clampf(choice.hour, 0.0, 23.99)
	return choice


static func days_in(month: int) -> int:
	return 28 if month == 2 else 30 if month in [4, 6, 9, 11] else 31


## Minutes of play for a whole day in the endless modes, or 0 if the clock stands still.
static func day_minutes(choice: Dictionary) -> float:
	return DAY_MINUTES if normalize(choice).cycle else 0.0


## The position of the preset that a choice matches, whatever its map, or -1.
static func preset_of(choice: Dictionary) -> int:
	return PRESETS.find_custom(func(preset):
		return preset.month == choice.month and preset.day == choice.day and absf(preset.hour - choice.hour) < 0.001 and preset.clouds == choice.clouds)


static func clock(hour: float) -> String:
	var minutes := roundi(hour * 60.0) % 1440
	return "%02d:%02d" % [minutes / 60, minutes % 60]


static func date(choice: Dictionary) -> String:
	return "%s %d" % [MONTHS[choice.month - 1], choice.day]


## One line for the loading screen.
static func summary(choice: Dictionary) -> String:
	return "%s, %s, %s, %s." % [MAPS[choice.map].name, date(choice), clock(choice.hour), CLOUDS[choice.clouds].text]
