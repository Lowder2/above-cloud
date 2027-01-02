extends RefCounted
## The options of Endless Warfare. Saved choices use these IDs, so the order can change freely.

const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const BATTLEGROUND := preload("res://scripts/world/battleground.gd")

const OPTIONS := {
	"size": {"name": "Armies", "text": "How many groups each side can have. Huge needs a fast processor.",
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

## Groups of each side, with about a dozen units in each.
const GROUPS := {"small": 8, "medium": 14, "large": 24, "huge": 40}
const GROUPS_PER_INCOME := 10.0 # Larger armies lose more, so they also earn more.
const INCOME := {"easy": 0.8, "normal": 1.0, "hard": 1.3}
const AIR_INCOME := {"low": 0.55, "normal": 1.0, "high": 1.5} # More jets cost more.
const GROWTH := 0.12 # Added to the income of the enemy for every operation won.
## Sectors on land and at sea, by what a map has.
const SECTORS := {"land": Vector2i(11, 0), "sea": Vector2i(0, 9), "both": Vector2i(8, 5)}
## Flights as [role, aircraft, most jets]. Only Novices come in such numbers. A formation has
## room for four, and a detailed battle for 24 jets in all, see DETAILED in air_battle.gd.
const FLIGHTS := {
	"low": {
		false: [["fighter", "f15c", 3], ["attacker", "a10c", 1]],
		true: [["fighter", "mig29a", 3], ["attacker", "a10c_timber", 1], ["bomber", "b29", 2]],
	},
	"normal": {
		false: [["fighter", "f15c", 4], ["fighter", "typhoon", 2], ["attacker", "a10c", 2], ["bomber", "b29", 3]],
		true: [["fighter", "mig29a", 4], ["fighter", "mig21bis", 3], ["attacker", "a10c_timber", 2], ["bomber", "b29", 3]],
	},
	"high": {
		false: [["fighter", "f15c", 4], ["fighter", "typhoon", 2], ["attacker", "a10c", 2], ["bomber", "b29", 3]],
		true: [["fighter", "mig29a", 4], ["fighter", "mig21bis", 4], ["attacker", "a10c_timber", 2], ["bomber", "b29", 3]],
	},
}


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
	return ids


static func summary(setup: Dictionary) -> String:
	return "%s armies, enemy strength %s, %s aircraft." % [OPTIONS.size.choices[setup.size],
		OPTIONS.enemy.choices[setup.enemy].to_lower(), OPTIONS.air.choices[setup.air].to_lower()]
