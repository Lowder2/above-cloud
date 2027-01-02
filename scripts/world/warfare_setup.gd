extends RefCounted
## The options of Endless Warfare. Saved choices use these IDs, so the order can change freely.

const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const BATTLEGROUND := preload("res://scripts/world/battleground.gd")

const OPTIONS := {
	"size": {"name": "Armies", "text": "How many groups each side can have. Large and Huge also fight over more sectors, and need a faster processor.",
		"choices": {"small": "Small", "medium": "Medium", "large": "Large", "huge": "Huge"}},
	"enemy": {"name": "Enemy strength", "text": "How quickly the enemy replaces its losses, and how good the pilots are that it can pay for. It grows with every operation you win.",
		"choices": {"easy": "Weak", "normal": "Even", "hard": "Strong"}},
	"air": {"name": "Aircraft", "text": "How many fighters, attackers and bombers fly for each side.",
		"choices": {"low": "Few", "normal": "Normal", "high": "Many"}},
	# Not built yet. Other levels will help or hinder the player and the AI jets. They have nothing to
	# do with the skill of a pilot, which the generals decide.
	"difficulty": {"name": "Difficulty", "text": "Work in progress. The game plays at Elite for now. Other levels will strengthen or weaken your jet and the enemy's.",
		"choices": {"elite": "Elite (WIP)"}},
}
const DEFAULTS := {"size": "medium", "enemy": "normal", "air": "normal", "difficulty": "elite"}

## Groups of each side, with three to eight units in each.
const GROUPS := {"small": 8, "medium": 14, "large": 24, "huge": 40}
const GROUPS_PER_INCOME := 10.0 # Larger armies lose more, so they also earn more.
const INCOME := {"easy": 0.8, "normal": 1.0, "hard": 1.3}
const AIR_INCOME := {"low": 1.1, "normal": 1.6, "high": 2.2} # In step with the jets in FLIGHTS.
const GROWTH := 0.12 # Added to the income of the enemy for every operation won.
## Sectors on land and at sea, by what a map has.
const SECTORS := {"land": Vector2i(11, 0), "sea": Vector2i(0, 9), "both": Vector2i(8, 5)}
## Larger armies spread out over this many more.
const MORE_SECTORS := {"small": 0, "medium": 0, "large": 2, "huge": 4}
## Flights as [role, aircraft, most jets]. Only Novices come in such numbers. Both sides have the
## same: 12, 18 or 24 jets. A formation has room for four. Two escorts for each flight of bombers and
## a guard for each group of the army come on top, see air_wing.gd.
const FLIGHTS := {
	"low": {
		false: [["fighter", "f15c", 3], ["fighter", "f15c", 3], ["attacker", "a10c", 2], ["bomber", "b29", 2], ["bomber", "b29", 2]],
		true: [["fighter", "mig29a", 3], ["fighter", "mig29a", 3], ["attacker", "a10c_timber", 2], ["bomber", "b29", 2], ["bomber", "b29", 2]],
	},
	"normal": {
		false: [["fighter", "f15c", 3], ["fighter", "typhoon", 2], ["attacker", "a10c", 2], ["bomber", "b29", 2],
			["fighter", "f15c", 3], ["fighter", "typhoon", 2], ["attacker", "a10c", 2], ["bomber", "b29", 2]],
		true: [["fighter", "mig29a", 3], ["fighter", "mig21bis", 2], ["attacker", "a10c_timber", 2], ["bomber", "b29", 2],
			["fighter", "mig29a", 3], ["fighter", "mig21bis", 2], ["attacker", "a10c_timber", 2], ["bomber", "b29", 2]],
	},
	"high": {
		false: [["fighter", "f15c", 4], ["fighter", "typhoon", 3], ["attacker", "a10c", 2], ["bomber", "b29", 3],
			["fighter", "f15c", 4], ["fighter", "typhoon", 3], ["attacker", "a10c", 2], ["bomber", "b29", 3]],
		true: [["fighter", "mig29a", 4], ["fighter", "mig21bis", 3], ["attacker", "a10c_timber", 2], ["bomber", "b29", 3],
			["fighter", "mig29a", 4], ["fighter", "mig21bis", 3], ["attacker", "a10c_timber", 2], ["bomber", "b29", 3]],
	},
}
## What the escorts of bombers and the guards of the army fly.
const GUARDS := {false: "f15c", true: "mig29a"}


static func normalize(saved: Variant) -> Dictionary:
	var setup := DEFAULTS.duplicate()
	if saved is Dictionary:
		for id: String in OPTIONS:
			if OPTIONS[id].choices.has(saved.get(id)):
				setup[id] = saved[id]
	return setup


## What an operation is played with. The first is number 1.
static func rules(setup: Dictionary, operation: int, map: String) -> Dictionary:
	var sectors: Vector2i = SECTORS[BATTLEGROUND.MAPS.get(map, {}).get("war", "land")]
	# A map with both shares the further ones out.
	var more: int = MORE_SECTORS[setup.size] / (2 if sectors.x > 0 and sectors.y > 0 else 1)
	sectors += Vector2i(more if sectors.x > 0 else 0, more if sectors.y > 0 else 0)
	var scale: float = GROUPS[setup.size] / GROUPS_PER_INCOME
	var air: float = AIR_INCOME[setup.air]
	var strength: float = INCOME[setup.enemy] + GROWTH * (operation - 1)
	return {
		"army": {false: GROUPS[setup.size], true: GROUPS[setup.size]},
		"income": {false: scale, true: scale * strength},
		"air": {false: air, true: air * strength},
		"land": sectors.x,
		"sea": sectors.y,
	}


static func aircraft(setup: Dictionary) -> Array:
	var ids := []
	for side: bool in [false, true]:
		for flight: Array in FLIGHTS[setup.air][side]:
			if not ids.has(flight[1]):
				ids.append(flight[1])
		if not ids.has(GUARDS[side]):
			ids.append(GUARDS[side])
	return ids


static func summary(setup: Dictionary) -> String:
	return "%s armies, enemy strength %s, %s aircraft." % [OPTIONS.size.choices[setup.size],
		OPTIONS.enemy.choices[setup.enemy].to_lower(), OPTIONS.air.choices[setup.air].to_lower()]
