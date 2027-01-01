extends RefCounted
## What a player can trade for speed. Settings keeps the choices as a Dictionary of option ID to
## the number of the choice. Whoever draws something looks its own option up there and holds the
## values behind it. Saved choices are numbers, so add new ones at the end or move the presets.

enum Preset {LOW, MEDIUM, HIGH, ULTRA}
const PRESET_NAMES: Array[String] = ["LOW", "MEDIUM", "HIGH", "ULTRA"]
const LEVELS: Array[String] = ["LOW", "MEDIUM", "HIGH", "ULTRA"]
const SWITCH: Array[String] = ["OFF", "ON"]

## "presets" holds the choice of each preset from Low to Ultra.
const OPTIONS := {
	"smoothing": {"name": "ANTI-ALIASING", "choices": ["OFF", "FXAA", "MSAA 2X", "MSAA 4X", "MSAA 8X"], "presets": [1, 2, 2, 3],
		"text": "Smooths jagged edges. FXAA costs almost nothing. Each step of MSAA is sharper, keeps distant jets clearer and costs more."},
	"filtering": {"name": "TEXTURE FILTERING", "choices": ["OFF", "2X", "4X", "8X", "16X"], "presets": [1, 2, 3, 4],
		"text": "Keeps the ground and the sea sharp where you see them at a flat angle."},
	"shadows": {"name": "SHADOWS", "choices": ["OFF", "LOW", "MEDIUM", "HIGH", "ULTRA"], "presets": [1, 2, 3, 4],
		"text": "How sharp the shadows of jets and land are, and how far away they still show. Clouds cast theirs in any case."},
	"clouds": {"name": "CLOUDS", "choices": LEVELS, "presets": [0, 1, 2, 3],
		"text": "How finely the clouds are drawn. Nothing else costs the graphics card as much. Clouds have the same shape at every level, so nobody hides better."},
	"rays": {"name": "SUN SHAFTS", "choices": SWITCH, "presets": [0, 1, 1, 1],
		"text": "Sunlight that breaks through gaps between clouds."},
	"trees": {"name": "TREES", "choices": LEVELS, "presets": [0, 1, 2, 3],
		"text": "How far away single trees stand. Beyond that the forest is painted on the ground."},
	"distance": {"name": "VIEW DISTANCE", "choices": LEVELS, "presets": [0, 1, 2, 3],
		"text": "How clear the air is. Lower levels hide distant land in haze. Costs nothing, so it is a matter of taste."},
	"glow": {"name": "GLOW", "choices": SWITCH, "presets": [0, 1, 1, 1],
		"text": "A soft shine around the sun, afterburners and explosions."},
	"blur": {"name": "DEPTH OF FIELD", "choices": SWITCH, "presets": [0, 0, 1, 1],
		"text": "Blurs the hall behind your aircraft in the hangar. Not used in flight."},
}


static func preset(level: int) -> Dictionary:
	var choice := {}
	for id: String in OPTIONS:
		choice[id] = OPTIONS[id].presets[clampi(level, 0, 3)]
	return choice


## The preset that a choice matches, or -1 for one of the player's own.
static func preset_of(choice: Dictionary) -> int:
	for level in PRESET_NAMES.size():
		if choice == preset(level):
			return level
	return -1


static func preset_name(choice: Dictionary) -> String:
	var level := preset_of(choice)
	return PRESET_NAMES[level] if level >= 0 else "CUSTOM"


## Fill in what is missing or broken from a preset.
static func normalize(saved: Dictionary, fallback: int) -> Dictionary:
	var choice := preset(fallback)
	for id: String in choice:
		if saved.get(id) is int:
			choice[id] = clampi(saved[id], 0, OPTIONS[id].choices.size() - 1)
	return choice
