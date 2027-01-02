extends RefCounted
## Every kind of ground and naval unit. A new model needs an entry here and nothing else,
## as long as its nose points along -Z and its origin lies on the ground or the waterline.
## Kinds without a "model" are made of simple shapes, see placeholder_models.gd.
##
## size          The hull, for collisions. Measured from the ground or the waterline up.
## hit_radius    See target.gd. Keep it at least half the width of the hull.
## half_length   The same. Together the two should cover the whole length.
## speed, turn   Metres and radians per second on a route. Without a speed it never moves.
## muzzles       Where shots leave, relative to the origin of the model. Models with nodes
##               named GunYaw, GunPitch and Muzzle aim that gun instead.
## defense       Shoots at hostile jets. See DEFENSES.
##
## These only matter in Endless Warfare, see docs/WARFARE_GUIDE.md:
##
## arms          What it fires at other surface units. See ARMS.
## hardness      What kind of target it is for those: soft, armor, ship or building.
## cover         Share of the damage it takes from cannon rounds, from missiles and rockets, and
##               from shells. Bombs always do all of theirs.
## worth         How much it counts when two groups compare their strength.

const DEFAULT := {"naval": false, "speed": 0.0, "turn": 0.5, "defense": "", "muzzles": [],
	"arms": "", "hardness": "soft", "cover": Vector3.ONE, "worth": 0.0}

## A missile does 3 points. Two destroy a tank, and one is enough for any other vehicle.
const KINDS := {
	"depot": {
		"name": "DEPOT", "health": 12.0, "score": 400, "blast": 3.0,
		"size": Vector3(24.0, 11.0, 42.0), "hit_radius": 13.0, "half_length": 12.0,
		"hardness": "building",
	},
	"tank": {
		"name": "TANK", "health": 6.0, "score": 200, "blast": 1.3,
		"model": "res://assets/models/ground/Tank.glb",
		"size": Vector3(3.6, 2.7, 7.2), "hit_radius": 7.0, "half_length": 2.0, "speed": 12.0,
		"arms": "tank_gun", "hardness": "armor", "worth": 3.0,
	},
	"apc": {
		"name": "APC", "health": 3.0, "score": 150, "blast": 1.2,
		"model": "res://assets/models/ground/APC.glb",
		"size": Vector3(3.0, 2.8, 7.0), "hit_radius": 7.0, "half_length": 2.0, "speed": 16.0,
		"arms": "autocannon", "worth": 1.5,
	},
	"aa": {
		"name": "AA GUN", "health": 3.0, "score": 250, "blast": 1.3,
		"model": "res://assets/models/ground/AA.glb",
		"size": Vector3(3.2, 3.6, 6.6), "hit_radius": 7.0, "half_length": 2.0, "speed": 12.0,
		"defense": "flak", "muzzles": [Vector3(-1.15, 4.2, -3.1), Vector3(1.15, 4.2, -3.1)],
		"worth": 1.0,
	},
	"sam": {
		"name": "SAM", "health": 3.0, "score": 300, "blast": 1.6,
		"model": "res://assets/models/ground/SAM.glb",
		"size": Vector3(3.1, 4.2, 9.3), "hit_radius": 7.0, "half_length": 3.0, "speed": 12.0,
		"defense": "missiles", "muzzles": [Vector3(-1.06, 5.4, 4.3), Vector3(1.06, 5.4, 4.3)],
		"worth": 1.0,
	},
	"patrol_boat": {
		"name": "PATROL BOAT", "health": 9.0, "score": 400, "blast": 2.0, "naval": true,
		"model": "res://assets/models/naval/Patrol.glb",
		"size": Vector3(5.7, 5.0, 26.0), "hit_radius": 8.0, "half_length": 9.0, "speed": 11.0, "turn": 0.14,
		"muzzles": [Vector3(0.0, 5.5, -9.0)], "defense": "deck_gun",
		"arms": "deck_gun", "hardness": "ship", "worth": 3.0,
	},
	"infantry": {
		"name": "INFANTRY", "health": 3.0, "score": 100, "blast": 0.5,
		"size": Vector3(14.0, 2.0, 14.0), "hit_radius": 9.0, "half_length": 0.0, "speed": 4.0, "turn": 2.0,
		"arms": "rockets", "worth": 1.5,
	},
	"howitzer": {
		"name": "HOWITZER", "health": 3.0, "score": 250, "blast": 1.5,
		"model": "res://assets/models/ground/Howitzer.glb",
		"size": Vector3(3.4, 3.2, 8.0), "hit_radius": 7.0, "half_length": 2.5, "speed": 10.0,
		"arms": "howitzer", "worth": 1.5,
	},
	"destroyer": {
		"name": "DESTROYER", "health": 36.0, "score": 1500, "blast": 4.0, "naval": true,
		"model": "res://assets/models/naval/Destroyer.glb",
		"size": Vector3(14.0, 14.0, 118.0), "hit_radius": 13.0, "half_length": 48.0, "speed": 12.0, "turn": 0.08,
		"muzzles": [Vector3(0.0, 9.0, -34.0), Vector3(-5.0, 13.0, 16.0), Vector3(5.0, 13.0, 16.0)],
		"defense": "missiles", "arms": "naval_gun", "hardness": "ship", "cover": Vector3(0.5, 1.0, 1.0), "worth": 9.0,
	},
	"bunker": {
		"name": "BUNKER", "health": 16.0, "score": 500, "blast": 2.0,
		"size": Vector3(15.0, 4.0, 13.0), "hit_radius": 9.0, "half_length": 3.0,
		"arms": "bunker_gun", "hardness": "armor", "cover": Vector3(0.1, 0.5, 0.8), "worth": 5.0,
	},
	"trench": {
		"name": "TRENCH", "health": 9.0, "score": 200, "blast": 0.9,
		"size": Vector3(44.0, 1.8, 12.0), "hit_radius": 22.0, "half_length": 0.0,
		"arms": "rockets", "cover": Vector3(0.5, 0.5, 0.8), "worth": 3.0,
	},
	"gun_pit": {
		"name": "AA SITE", "health": 3.0, "score": 250, "blast": 1.3,
		"size": Vector3(11.0, 3.0, 11.0), "hit_radius": 8.0, "half_length": 0.0,
		"muzzles": [Vector3(-0.5, 4.0, -2.6), Vector3(0.5, 4.0, -2.6)], "defense": "flak", "worth": 1.0,
	},
	"command_post": {
		"name": "COMMAND POST", "health": 40.0, "score": 1500, "blast": 4.0,
		"size": Vector3(46.0, 12.0, 40.0), "hit_radius": 23.0, "half_length": 6.0,
		"hardness": "building", "cover": Vector3(0.3, 0.6, 1.0),
	},
	"barracks": {
		"name": "BASE", "health": 26.0, "score": 800, "blast": 3.6,
		"size": Vector3(70.0, 12.0, 56.0), "hit_radius": 35.0, "half_length": 0.0,
		"hardness": "building", "cover": Vector3(0.5, 0.8, 1.0),
	},
	"factory": {
		"name": "FACTORY", "health": 32.0, "score": 1000, "blast": 4.0,
		"size": Vector3(64.0, 18.0, 52.0), "hit_radius": 32.0, "half_length": 0.0,
		"hardness": "building", "cover": Vector3(0.4, 0.7, 1.0),
	},
	"platform": {
		"name": "PLATFORM", "health": 30.0, "score": 1000, "blast": 4.0, "naval": true,
		"size": Vector3(48.0, 26.0, 48.0), "hit_radius": 26.0, "half_length": 0.0,
		"muzzles": [Vector3(-20.0, 30.0, -20.0), Vector3(20.0, 30.0, 20.0)],
		"defense": "flak", "arms": "deck_gun", "hardness": "building", "cover": Vector3(0.5, 0.8, 1.0), "worth": 7.0,
	},
}

## Models of the other looks that a unit can have, see mesh_of() in placeholder_models.gd.
const LOOKS := {
	"truck": "res://assets/models/ground/Truck.glb",
	"landing_craft": "res://assets/models/naval/LandingCraft.glb",
}

## Guns lead a jet that flies straight, so turning throws them off. "spread" is their error
## in metres per metre of range. "delay" is the time from sighting a jet to the first shot.
const DEFENSES := {
	"flak": {"range": 1700.0, "delay": 1.2, "burst": 14, "interval": 0.08, "pause": 2.2, "spread": 0.016},
	"deck_gun": {"range": 1500.0, "delay": 1.6, "burst": 8, "interval": 0.16, "pause": 2.2, "spread": 0.013},
	"missiles": {"range": 3200.0, "delay": 2.5, "pause": 9.0},
}

## What is different in Endless Warfare when the jet is the player's. Many defenses stand close
## together there, so each of them is a smaller danger: lots of tracers, few hits.
##
## turn    Share of its usual turn rate that a missile has.
## most    How many guns, or launchers, may be after the player at a time. Those at a headquarters
##         do not count, and have no such limit.
const AGAINST_PLAYER := {
	"flak": {"range": 1500.0, "delay": 2.5, "pause": 2.8, "spread": 0.045, "most": 2},
	"deck_gun": {"range": 1350.0, "delay": 2.8, "pause": 2.8, "spread": 0.04, "most": 2},
	"missiles": {"delay": 4.0, "pause": 16.0, "turn": 0.55, "most": 1},
}

## Guns for surface targets. "versus" scales the damage by the hardness of the target, and
## "accuracy" is the share of shots that hit. "flight" is the speed of the shell. Arms that are
## "indirect" fire over hills and do not need to see their target.
const ARMS := {
	"tank_gun": {"range": 1700.0, "damage": 1.5, "pause": 4.5, "accuracy": 0.55, "flight": 900.0, "blast": 0.35,
		"versus": {"soft": 1.0, "armor": 1.0, "ship": 0.6, "building": 0.5}},
	"autocannon": {"range": 1300.0, "damage": 0.7, "pause": 3.0, "accuracy": 0.55, "flight": 900.0, "blast": 0.18, "burst": 3,
		"versus": {"soft": 1.0, "armor": 0.35, "ship": 0.4, "building": 0.3}},
	"rockets": {"range": 1300.0, "damage": 1.1, "pause": 5.0, "accuracy": 0.45, "flight": 420.0, "blast": 0.3,
		"versus": {"soft": 0.8, "armor": 1.1, "ship": 0.5, "building": 0.4}},
	"bunker_gun": {"range": 1800.0, "damage": 1.4, "pause": 3.6, "accuracy": 0.55, "flight": 900.0, "blast": 0.35,
		"versus": {"soft": 1.0, "armor": 1.0, "ship": 0.5, "building": 0.5}},
	"howitzer": {"range": 7000.0, "nearest": 900.0, "damage": 2.2, "pause": 9.0, "accuracy": 0.35, "flight": 420.0, "blast": 0.9, "indirect": true,
		"versus": {"soft": 1.0, "armor": 0.6, "ship": 0.3, "building": 0.6}},
	"deck_gun": {"range": 2600.0, "damage": 1.0, "pause": 3.4, "accuracy": 0.5, "flight": 850.0, "blast": 0.3, "burst": 2,
		"versus": {"soft": 1.0, "armor": 0.5, "ship": 0.8, "building": 0.4}},
	"naval_gun": {"range": 6500.0, "damage": 2.6, "pause": 5.0, "accuracy": 0.45, "flight": 700.0, "blast": 1.0, "indirect": true,
		"versus": {"soft": 1.0, "armor": 0.8, "ship": 1.0, "building": 0.6}},
}


static func get_spec(kind: String) -> Dictionary:
	if not KINDS.has(kind):
		push_error("Unknown surface unit '%s'. Available: %s" % [kind, ", ".join(KINDS.keys())])
		return {}
	return KINDS[kind].merged(DEFAULT)
