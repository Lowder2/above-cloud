extends RefCounted
## Every kind of ground and naval unit. A new model needs an entry here and nothing else,
## as long as its nose points along -Z and its origin lies on the ground or the waterline.
##
## size          The hull, for collisions. Measured from the ground or the waterline up.
## hit_radius    See target.gd. Keep it at least half the width of the hull.
## half_length   The same. Together the two should cover the whole length.
## speed, turn   Metres and radians per second on a route. Without a speed it never moves.
## muzzles       Where shots leave, relative to the origin of the model. Models with nodes
##               named GunYaw, GunPitch and Muzzle aim that gun instead.
## defense       Shoots at hostile jets. See DEFENSES.

const DEFAULT := {"naval": false, "speed": 0.0, "turn": 0.5, "defense": "", "muzzles": []}

const KINDS := {
	"depot": {
		"name": "DEPOT", "health": 12.0, "score": 400, "blast": 3.0,
		"size": Vector3(24.0, 11.0, 42.0), "hit_radius": 13.0, "half_length": 12.0,
	},
	"tank": {
		"name": "TANK", "health": 6.0, "score": 200, "blast": 1.3,
		"model": "res://assets/models/ground/Tank.glb",
		"size": Vector3(3.6, 2.7, 7.2), "hit_radius": 7.0, "half_length": 2.0, "speed": 12.0,
	},
	"apc": {
		"name": "APC", "health": 3.0, "score": 150, "blast": 1.2,
		"model": "res://assets/models/ground/APC.glb",
		"size": Vector3(3.0, 2.8, 7.0), "hit_radius": 7.0, "half_length": 2.0, "speed": 16.0,
	},
	"aa": {
		"name": "AA GUN", "health": 3.0, "score": 250, "blast": 1.3,
		"model": "res://assets/models/ground/AA.glb",
		"size": Vector3(3.2, 3.6, 6.6), "hit_radius": 7.0, "half_length": 2.0, "speed": 12.0,
		"defense": "flak", "muzzles": [Vector3(-1.15, 4.2, -3.1), Vector3(1.15, 4.2, -3.1)],
	},
	"sam": {
		"name": "SAM", "health": 3.0, "score": 300, "blast": 1.6,
		"model": "res://assets/models/ground/SAM.glb",
		"size": Vector3(3.1, 4.2, 9.3), "hit_radius": 7.0, "half_length": 3.0, "speed": 12.0,
		"defense": "missiles", "muzzles": [Vector3(-1.06, 5.4, 4.3), Vector3(1.06, 5.4, 4.3)],
	},
	"patrol_boat": {
		"name": "PATROL BOAT", "health": 9.0, "score": 400, "blast": 2.0, "naval": true,
		"model": "res://assets/models/naval/Patrol.glb",
		"size": Vector3(5.7, 5.0, 26.0), "hit_radius": 8.0, "half_length": 9.0, "speed": 11.0, "turn": 0.14,
		"defense": "deck_gun",
	},
}

## Guns lead a jet that flies straight, so turning throws them off. "spread" is their error
## in metres per metre of range. "delay" is the time from sighting a jet to the first shot.
const DEFENSES := {
	"flak": {"range": 1700.0, "delay": 1.2, "burst": 14, "interval": 0.08, "pause": 2.2, "spread": 0.016},
	"deck_gun": {"range": 1500.0, "delay": 1.6, "burst": 8, "interval": 0.16, "pause": 2.2, "spread": 0.013},
	"missiles": {"range": 3200.0, "min_range": 500.0, "delay": 2.5, "pause": 9.0},
}


static func get_spec(kind: String) -> Dictionary:
	if not KINDS.has(kind):
		push_error("Unknown surface unit '%s'. Available: %s" % [kind, ", ".join(KINDS.keys())])
		return {}
	return KINDS[kind].merged(DEFAULT)
