extends RefCounted
## Registry of selectable GLB aircraft models for Free Flight and the main menu preview.
## Auto-discovers .glb / .gltf models placed in the folders of res://assets/models/aircraft/.

const MODELS_DIR := "res://assets/models/aircraft"
const DEFAULT_ID := "f35a"
const AI_HEALTH := 6.0
const FLARE_GAP := 4.0
const FLARE_PAIRS := 3 # In one burst, so six flares.
const FLARE_PAIR_GAP := 0.22 # Seconds between two pairs.
## The cannon of most jets. "rounds" is the stock and "interval" the seconds between two of them.
## "spread" is in radians. "damage" scales the harm to aircraft, and "surface_damage" that to
## ground and naval units. "reach" is how far it is heard at full volume. A "heavy" one has a
## longer flame, gun smoke, recoil, and rounds that throw up earth.
const GUN := {
	"rounds": 2400, "interval": 0.055, "spread": 0.0028, "damage": 1.0, "surface_damage": 1.0,
	"sound": "gun", "tail": "gun_tail", "reach": 34.0, "heavy": false,
}
## The special weapon of an aircraft, fired by special_weapon.gd. Each replaces some of these.
##
## kind        "missile" follows aircraft it has locked, "rocket" flies straight, "bomb" falls.
## code, name  For the HUD and the hangar.
## rounds      The stock, and "rails" how many salvos are ready at once. Each reloads in "reload"
##             seconds. A missile is a salvo by itself. Of the others, "salvo" leave in a row.
##             AI pilots drop more bombs at once, see AI_BOMBS in special_weapon.gd.
## interval    Seconds between two rounds.
## targets     How many aircraft it locks at once. Each gets one missile.
## range, cone, lock_time  In metres, degrees off the nose and seconds.
## turn, top_speed, accel, life, flares  How the missile flies, and the chance a flare fools it.
## damage      An AI fighter has 6 hull points, and a standard missile takes 3.
## guided      It only follows while its target stays inside the cone of the nose.
## tenacious   It turns around for another try after a miss.
const SPECIAL := {
	"kind": "missile", "code": "SP", "name": "", "text": "", "rounds": 40, "rails": 2, "salvo": 1, "reload": 7.0,
	"interval": 0.14, "targets": 1, "range": 4000.0, "cone": 25.0, "lock_time": 0.9,
	"turn": 0.8, "top_speed": 920.0, "accel": 620.0, "life": 9.0, "flares": 0.1, "damage": 3.0,
	"guided": false, "tenacious": false,
}
## What an airfield can mount in place of the special weapon of an aircraft. "like" names the
## aircraft whose weapon it is, and the rest replaces some of its values.
const OTHER_SPECIALS := {
	"a10c": [
		{"like": "mig21bis", "name": "HYDRA 70 ROCKETS", "rounds": 560},
		{"like": "f15c", "code": "AAM", "name": "AIM-9M SIDEWINDER", "text": "Two missiles for a ground attacker that has to fend for itself. They lock up close and turn hard.",
			"rounds": 20, "rails": 2, "reload": 8.0, "range": 2200.0, "cone": 30.0, "turn": 1.7, "top_speed": 820.0, "life": 7.0, "flares": 0.15, "damage": 4.0, "guided": false},
	],
	"f14a": [{"like": "f15c"}, {"like": "a10c", "rounds": 60}],
	"f15c": [{"like": "f35a", "rounds": 60}, {"like": "a10c", "rounds": 70}],
	"f35a": [{"like": "typhoon", "rounds": 35}, {"like": "a10c", "rounds": 50}],
	"j20": [{"like": "mig29a", "name": "PL-10", "rounds": 30}, {"like": "a10c", "name": "250 KG BOMBS", "rounds": 50}],
	"mig21bis": [{"like": "mig29a", "code": "AAM", "name": "R-60 APHID", "rounds": 25, "cone": 36.0}, {"like": "a10c", "name": "FAB-250 BOMBS", "rounds": 50}],
	"mig29a": [{"like": "mig21bis", "name": "S-8 ROCKETS", "rounds": 400}, {"like": "a10c", "name": "FAB-250 BOMBS", "rounds": 60}],
	"typhoon": [{"like": "f35a", "rounds": 60}, {"like": "a10c", "name": "MK 82 BOMBS", "rounds": 60}],
}
const ENGINE_SOUNDS := {"engine": "engine", "turbine": "turbine", "flyby": "jet_flyby"}
const PILOTS := {
	"attack": "res://scripts/ai/attack_pilot.gd",
	"bomb": "res://scripts/ai/bomber_pilot.gd",
}
## "features" are what the hangar camera shows: the part to film, as named in hangar_stage.gd,
## then a title and a line about it.

## Handling follows Ace Combat 7. Top speeds, acceleration, High-G gain, turn, roll and yaw
## rates and the loss of turn rate at speed keep the ratios to its F-35C, scaled to this map.
## Its F-22A would reach 416 and 559 m/s here, and the J-20, which it lacks, stays a little below.
## Two deliberate differences: its MiG-21bis pitches 8% and rolls 28% faster than its F-35C,
## while here the F-35A keeps an edge. All of its jets also roll much faster than these.
## Its data has no match for control weight, energy bleed and stall behavior. Those are tuned
## by feel between the F-35A and the MiG-21bis.

## The "post_stall" of a jet built for maneuvers beyond the stall. It fills the bar in the hangar.
## Meant for a Sukhoi with thrust vectoring, and no aircraft has it yet.
const POST_STALL_MASTER := 5.0

## Modern fly-by-wire: the quickest and steadiest handling. Also used for unknown models.
## "post_stall" is how fast the nose swings with the AoA limiter off, in radians per second, and 0
## means no such move. Only a few aircraft have it: the F-15C and the F-35A, with 3.45 at most, and
## the Typhoon, the MiG-29A and the J-20, which do better. The top belongs to the Sukhois.
const DEFAULT_FLIGHT_PROFILE := {
	"handling_label": "MODERN FLY-BY-WIRE",
	"speed_min": 48.0,
	"speed_idle": 166.67,
	"stall_speed": 88.0,
	"stall_recover_speed": 102.0,
	"speed_max": 372.0,
	"speed_ab": 505.0,
	"pitch_rate": 0.56,
	"roll_rate": 1.40,
	"yaw_rate": 0.15,
	"pitch_accel": 1.7,
	"roll_accel": 3.6,
	"yaw_accel": 0.70,
	"corner_speed": 200.0,
	"turn_curve_min": 0.64,
	"high_g_bonus": 0.50,
	"high_g_drag_mult": 1.0,
	"g_drag": 2.1,
	"accel_rate": 34.0,
	"ab_accel_bonus": 56.0,
	"throttle_up_rate": 0.65,
	"throttle_down_rate": 0.55,
	"ab_spool_rate": 2.4,
	"stall_authority": 0.34,
	"stall_nose_drop": 0.42,
	"post_stall": 3.45,
	"stats": {
		"speed": 88,
		"agility": 80,
		"accel": 84,
		"stability": 90,
	},
}

## Older delta-wing interceptor: tightest at low speed, with weak rudder, sluggish spool,
## higher stall speed and steeper energy bleed in hard turns.
const MIG21_FLIGHT_PROFILE := {
	"handling_label": "LIGHT DELTA  •  ANALOG",
	"speed_min": 52.0,
	"speed_idle": 150.0,
	"stall_speed": 96.0,
	"stall_recover_speed": 111.0,
	"speed_max": 336.0,
	"speed_ab": 469.0,
	"pitch_rate": 0.49,
	"roll_rate": 1.20,
	"yaw_rate": 0.115,
	"pitch_accel": 1.35,
	"roll_accel": 2.4,
	"yaw_accel": 0.50,
	"corner_speed": 170.0,
	"turn_curve_min": 0.64,
	"high_g_bonus": 0.45,
	"high_g_drag_mult": 1.25,
	"g_drag": 2.6,
	"accel_rate": 32.0,
	"ab_accel_bonus": 50.0,
	"throttle_up_rate": 0.42,
	"throttle_down_rate": 0.44,
	"ab_spool_rate": 1.45,
	"stall_authority": 0.26,
	"stall_nose_drop": 0.60,
	"post_stall": 0.0,
	"stats": {
		"speed": 79,
		"agility": 70,
		"accel": 78,
		"stability": 70,
	},
}

## Heavy fleet interceptor: fast with the wings back and a strong rudder, but slow to roll
## and to spool up, and it sheds speed in long turns.
const F14_FLIGHT_PROFILE := {
	"handling_label": "SWING WING  •  HEAVY",
	"speed_min": 48.0,
	"speed_idle": 166.67,
	"stall_speed": 88.0,
	"stall_recover_speed": 102.0,
	"speed_max": 372.0,
	"speed_ab": 514.0,
	"pitch_rate": 0.515,
	"roll_rate": 1.27,
	"yaw_rate": 0.128,
	"pitch_accel": 1.35,
	"roll_accel": 2.6,
	"yaw_accel": 0.58,
	"corner_speed": 206.0,
	"turn_curve_min": 0.63,
	"high_g_bonus": 0.51,
	"high_g_drag_mult": 1.15,
	"g_drag": 2.35,
	"accel_rate": 34.7,
	"ab_accel_bonus": 57.0,
	"throttle_up_rate": 0.50,
	"throttle_down_rate": 0.48,
	"ab_spool_rate": 1.7,
	"stall_authority": 0.30,
	"stall_nose_drop": 0.52,
	"post_stall": 0.0,
	"stats": {
		"speed": 90,
		"agility": 73,
		"accel": 87,
		"stability": 76,
	},
}

## Energy fighter: the fastest and strongest accelerating jet, which also holds its best turn
## rate to a higher speed than any other. Its rudder is weak.
const F15_FLIGHT_PROFILE := {
	"handling_label": "ENERGY FIGHTER",
	"speed_min": 48.0,
	"speed_idle": 166.67,
	"stall_speed": 88.0,
	"stall_recover_speed": 102.0,
	"speed_max": 430.0,
	"speed_ab": 577.0,
	"pitch_rate": 0.532,
	"roll_rate": 1.35,
	"yaw_rate": 0.122,
	"pitch_accel": 1.5,
	"roll_accel": 3.1,
	"yaw_accel": 0.58,
	"corner_speed": 229.0,
	"turn_curve_min": 0.65,
	"high_g_bonus": 0.50,
	"high_g_drag_mult": 1.05,
	"g_drag": 2.2,
	"accel_rate": 37.0,
	"ab_accel_bonus": 61.0,
	"throttle_up_rate": 0.62,
	"throttle_down_rate": 0.52,
	"ab_spool_rate": 2.2,
	"stall_authority": 0.32,
	"stall_nose_drop": 0.46,
	"post_stall": 3.15,
	"stats": {
		"speed": 98,
		"agility": 76,
		"accel": 95,
		"stability": 84,
	},
}

## Agile dogfighter: quick on the stick and forgiving when slow, with less thrust and a
## smaller High-G gain than its western rivals.
const MIG29_FLIGHT_PROFILE := {
	"handling_label": "AGILE DOGFIGHTER",
	"speed_min": 48.0,
	"speed_idle": 166.67,
	"stall_speed": 88.0,
	"stall_recover_speed": 102.0,
	"speed_max": 365.0,
	"speed_ab": 505.0,
	"pitch_rate": 0.523,
	"roll_rate": 1.33,
	"yaw_rate": 0.133,
	"pitch_accel": 1.65,
	"roll_accel": 3.3,
	"yaw_accel": 0.62,
	"corner_speed": 206.0,
	"turn_curve_min": 0.65,
	"high_g_bonus": 0.45,
	"high_g_drag_mult": 1.10,
	"g_drag": 2.3,
	"accel_rate": 32.5,
	"ab_accel_bonus": 53.5,
	"throttle_up_rate": 0.58,
	"throttle_down_rate": 0.50,
	"ab_spool_rate": 2.1,
	"stall_authority": 0.36,
	"stall_nose_drop": 0.42,
	"post_stall": 3.8,
	"stats": {
		"speed": 87,
		"agility": 75,
		"accel": 79,
		"stability": 80,
	},
}

## Canard delta: turns almost as well as the F-35A, with more speed and thrust.
const TYPHOON_FLIGHT_PROFILE := {
	"handling_label": "CANARD DELTA  •  FLY-BY-WIRE",
	"speed_min": 48.0,
	"speed_idle": 166.67,
	"stall_speed": 88.0,
	"stall_recover_speed": 102.0,
	"speed_max": 387.0,
	"speed_ab": 532.0,
	"pitch_rate": 0.543,
	"roll_rate": 1.36,
	"yaw_rate": 0.133,
	"pitch_accel": 1.7,
	"roll_accel": 3.6,
	"yaw_accel": 0.64,
	"corner_speed": 206.0,
	"turn_curve_min": 0.65,
	"high_g_bonus": 0.50,
	"high_g_drag_mult": 1.0,
	"g_drag": 2.05,
	"accel_rate": 35.5,
	"ab_accel_bonus": 58.5,
	"throttle_up_rate": 0.68,
	"throttle_down_rate": 0.56,
	"ab_spool_rate": 2.5,
	"stall_authority": 0.34,
	"stall_nose_drop": 0.42,
	"post_stall": 3.6,
	"stats": {
		"speed": 94,
		"agility": 78,
		"accel": 90,
		"stability": 89,
	},
}

## Stealth air superiority fighter, a little short of an F-22A: it handles slightly better than the
## F-35A and is clearly faster, and its nose swings as quickly as that of the MiG-29A.
const J20_FLIGHT_PROFILE := {
	"handling_label": "CANARD DELTA  •  FLY-BY-WIRE",
	"speed_min": 48.0,
	"speed_idle": 166.67,
	"stall_speed": 88.0,
	"stall_recover_speed": 102.0,
	"speed_max": 405.0,
	"speed_ab": 546.0,
	"pitch_rate": 0.572,
	"roll_rate": 1.42,
	"yaw_rate": 0.152,
	"pitch_accel": 1.75,
	"roll_accel": 3.7,
	"yaw_accel": 0.71,
	"corner_speed": 206.0,
	"turn_curve_min": 0.65,
	"high_g_bonus": 0.50,
	"high_g_drag_mult": 1.0,
	"g_drag": 2.05,
	"accel_rate": 35.1,
	"ab_accel_bonus": 57.8,
	"throttle_up_rate": 0.66,
	"throttle_down_rate": 0.56,
	"ab_spool_rate": 2.4,
	"stall_authority": 0.35,
	"stall_nose_drop": 0.42,
	"post_stall": 3.8,
	"stats": {
		"speed": 95,
		"agility": 82,
		"accel": 88,
		"stability": 91,
	},
}

## Ground attack aircraft: far slower than any fighter in a straight line, a turn and a roll, but
## it stays in the air at half their speed. It has no afterburner, so both top speeds are the same.
const A10_FLIGHT_PROFILE := {
	"handling_label": "STRAIGHT WING  •  ARMORED",
	"speed_min": 28.0,
	"speed_idle": 105.0,
	"stall_speed": 44.0,
	"stall_recover_speed": 53.0,
	"sink_speed": 70.0,
	"speed_max": 236.5,
	"speed_ab": 236.5,
	"pitch_rate": 0.429,
	"roll_rate": 0.92,
	"yaw_rate": 0.135,
	"pitch_accel": 1.25,
	"roll_accel": 2.0,
	"yaw_accel": 0.6,
	"corner_speed": 125.0,
	"turn_curve_min": 0.72,
	"high_g_bonus": 0.30,
	"high_g_drag_mult": 1.1,
	"g_drag": 2.3,
	"accel_rate": 33.0,
	"ab_accel_bonus": 0.0,
	"throttle_up_rate": 0.55,
	"throttle_down_rate": 0.50,
	"ab_spool_rate": 1.6,
	"stall_authority": 0.42,
	"stall_nose_drop": 0.34,
	"post_stall": 0.0,
	"stats": {
		"speed": 42,
		"agility": 49,
		"accel": 40,
		"stability": 96,
	},
}

## Heavy bomber, only ever flown by bomber_pilot.gd. It cannot do more than wide, flat turns.
const B29_FLIGHT_PROFILE := {
	"handling_label": "HEAVY BOMBER",
	"speed_min": 40.0,
	"speed_idle": 120.0,
	"stall_speed": 52.0,
	"stall_recover_speed": 60.0,
	"sink_speed": 75.0,
	"speed_max": 150.0,
	"speed_ab": 150.0,
	"pitch_rate": 0.14,
	"roll_rate": 0.24,
	"yaw_rate": 0.11,
	"pitch_accel": 0.10,
	"roll_accel": 0.16,
	"yaw_accel": 0.08,
	"corner_speed": 130.0,
	"turn_curve_min": 1.0,
	"high_g_bonus": 0.0,
	"high_g_drag_mult": 1.0,
	"g_drag": 1.0,
	"accel_rate": 16.0,
	"ab_accel_bonus": 0.0,
	"throttle_up_rate": 0.35,
	"throttle_down_rate": 0.35,
	"ab_spool_rate": 1.0,
	"stall_authority": 0.5,
	"stall_nose_drop": 0.2,
	"post_stall": 0.0,
	"stats": {
		"speed": 24,
		"agility": 10,
		"accel": 14,
		"stability": 92,
	},
}

## "variant_of" copies every detail of another model, for a second paint scheme.
## "hull" is what cannon rounds can hit, as boxes for the body, wings and tail. Each has half a
## width, bottom, top, front and rear in the aircraft's space. Swing wings are half swept.
## "wing_sweep" turns the wings back by up to angle degrees between two airspeeds in m/s.
## "airbrake_angle" raises the rear of the panel. "airbrake_hinge" is its front edge, if the model
## pivots elsewhere.
##
## Only some aircraft have these:
##
## tactics       "attack" goes for ground targets first and runs from fighters, and "bomb" drops
##               carpets of bombs. Without it, AI pilots fight other jets. See pilot_for().
## ai_only       The player can never choose it.
## health        Hull points of an AI jet, AI_HEALTH by default. The player always has three times
##               as many.
## afterburner   False for engines without one. Make "speed_max" and "speed_ab" the same then.
## flare_gap     Seconds between two bursts of flares, FLARE_GAP by default.
## flare_pairs   Pairs of flares in a burst, FLARE_PAIRS by default.
## gun           Replaces values of GUN. One entry in "muzzle_offsets" makes it a single gun.
## special       Replaces values of SPECIAL. AI jets only use theirs if it is a bomb.
## sounds        Replaces engine sounds of ENGINE_SOUNDS.
## smoke_offset  Where it burns once it is badly damaged, on the right side.
## hinged_elevators  The tail only moves its trailing edges, which do not help to roll.
## turrets       Machine guns that defend it, see turrets.gd. "part" names two nodes of the model,
##               such as Tail_Yaw and Tail_Pitch below it. "at" is the pivot and "muzzle" how far
##               the barrels reach beyond it. "rear" turrets rest facing backward. "traverse" is
##               how far they turn to either side, and "elevation" how far down and up, in degrees.
const KNOWN_MODELS := {
	"A10C.glb": {
		"id": "a10c",
		"name": "A-10C THUNDERBOLT II",
		"short_name": "A-10C",
		"role": "GROUND ATTACK",
		"propulsion": "TWIN TURBOFAN  •  TF34",
		"description": "Flying tank built around a 30 mm cannon. It shrugs off hits that destroy a fighter and stays in the air at half their speed, but it is slow and clumsy in a dogfight.",
		"features": [
			["cannon", "GAU-8 AVENGER", "One 30 mm cannon that fires four times as fast as any other."],
			["cockpit", "TITANIUM TUB", "Takes two thirds more punishment than a fighter."],
			["engines", "TWIN TF34 TURBOFANS", "Quiet and frugal, without an afterburner."],
			["wings", "STRAIGHT WING", "Keeps it flying at speeds where a fighter falls out of the sky."],
		],
		"tactics": "attack",
		"health": 10.0,
		"flare_gap": 2.5,
		"afterburner": false,
		"gun": {
			"rounds": 4800, "interval": 1.0 / 60.0, "spread": 0.0042, "damage": 0.5, "surface_damage": 1.0,
			"sound": "avenger", "tail": "avenger_tail", "reach": 70.0, "heavy": true,
		},
		"special": {
			"kind": "bomb", "code": "UGB", "name": "MK 82 BOMBS", "text": "Unguided bombs for ground and naval targets, one with each press. The HUD shows where they land.",
			"rounds": 100, "rails": 4, "reload": 9.0, "interval": 0.13, "damage": 8.0,
		},
		"sounds": {"engine": "turbofan", "turbine": "turbofan_fan", "flyby": "turbofan_flyby"},
		"smoke_offset": Vector3(1.43, 0.6, 5.2),
		"hinged_elevators": true,
		"cockpit_offset": Vector3(0.0, 1.12, -6.55),
		"chase_height": 4.3,
		"chase_distance": 18.5,
		"collision_size": Vector3(13.0, 2.6, 16.0),
		"collision_offset": Vector3(0.0, 0.1, -0.1),
		"hull": [
			[0.7, -0.9, 1.2, -8.1, -3.0], [0.9, -0.9, 1.0, -3.0, 7.0], [5.0, -0.7, -0.1, -1.8, 1.8],
			[8.6, -0.3, 0.2, -1.6, 1.6], [2.2, -0.2, 1.3, 0.0, 5.5], [2.9, -0.6, 2.0, 5.4, 7.8],
		],
		"muzzle_offsets": [Vector3(-0.092, -0.804, -8.113)],
		"hardpoint_offsets": [
			Vector3(3.54, -1.2, -0.07),
			Vector3(-3.54, -1.2, -0.07),
		],
		"exhaust_offsets": [Vector3(-1.426, 0.468, 5.46), Vector3(1.426, 0.468, 5.46)],
		"exhaust_radius": 0.42,
		"exhaust_length": 3.0,
		"body_vapor_anchor": Vector3(1.6, 0.1, -1.4),
		"tip_vapor_anchor": Vector3(8.68, 0.2, 0.9),
		"exhaust_vapor_anchor": Vector3(1.426, 0.468, 5.5),
		"flight_profile": A10_FLIGHT_PROFILE,
	},
	"A10C_Timber.glb": {
		"variant_of": "A10C.glb",
		"id": "a10c_timber",
		"name": "A-10C TIMBER",
		"short_name": "A-10C TIMBER",
		"description": "Thunderbolt II in woodland camouflage. It flies exactly like the grey one.",
	},
	"B29.glb": {
		"id": "b29",
		"name": "B-29 SUPERFORTRESS",
		"short_name": "B-29",
		"role": "HEAVY BOMBER",
		"propulsion": "FOUR RADIAL ENGINES  •  R-3350",
		"description": "Heavy bomber that lays carpets of bombs over ground targets while five turrets keep fighters away.",
		"tactics": "bomb",
		"ai_only": true,
		"health": 18.0,
		"flare_pairs": 5,
		"afterburner": false,
		"sounds": {"engine": "radials", "turbine": "propellers", "flyby": "radials_flyby"},
		"smoke_offset": Vector3(4.3, 0.9, 1.6),
		"hinged_elevators": true,
		"cockpit_offset": Vector3(0.0, 1.4, -12.3),
		"chase_height": 8.0,
		"chase_distance": 42.0,
		"collision_size": Vector3(18.0, 3.4, 30.0),
		"collision_offset": Vector3(0.0, 0.2, 2.8),
		"hull": [
			[1.6, -1.5, 1.6, -12.0, 7.0], [1.1, -0.8, 1.9, 7.0, 18.4], [10.3, -0.7, 1.2, -5.8, 2.4],
			[12.0, -0.3, 1.0, -3.0, 2.2], [21.4, 0.6, 1.4, -2.0, 1.8], [6.5, 1.0, 1.4, 13.2, 16.5], [0.3, 1.8, 7.0, 11.5, 17.0],
		],
		"turrets": [
			{"part": "TopFront", "at": Vector3(0.0, 1.68, -7.586), "muzzle": 1.4, "rear": false, "traverse": 180.0, "elevation": Vector2(0.0, 85.0)},
			{"part": "TopRear", "at": Vector3(0.0, 1.68, 6.14), "muzzle": 1.4, "rear": true, "traverse": 180.0, "elevation": Vector2(0.0, 85.0)},
			{"part": "BellyFront", "at": Vector3(0.0, -1.68, -7.302), "muzzle": 1.4, "rear": false, "traverse": 180.0, "elevation": Vector2(-85.0, 0.0)},
			{"part": "BellyRear", "at": Vector3(0.0, -0.62, 11.67), "muzzle": 1.4, "rear": true, "traverse": 180.0, "elevation": Vector2(-85.0, 0.0)},
			{"part": "Tail", "at": Vector3(0.0, 0.88, 17.348), "muzzle": 1.45, "rear": true, "traverse": 60.0, "elevation": Vector2(-45.0, 45.0)},
		],
		"muzzle_offsets": [],
		"hardpoint_offsets": [],
		"exhaust_offsets": [Vector3(-9.44, 0.2, 1.6), Vector3(-4.3, 0.0, 1.6), Vector3(4.3, 0.0, 1.6), Vector3(9.44, 0.2, 1.6)],
		"exhaust_radius": 0.3,
		"exhaust_length": 2.0,
		"body_vapor_anchor": Vector3(2.0, 0.6, -2.0),
		"tip_vapor_anchor": Vector3(21.4, 1.3, 1.0),
		"exhaust_vapor_anchor": Vector3(4.3, -0.2, 2.0),
		"flight_profile": B29_FLIGHT_PROFILE,
	},
	"F14A.glb": {
		"id": "f14a",
		"name": "F-14A TOMCAT",
		"short_name": "F-14A",
		"role": "FLEET DEFENSE INTERCEPTOR",
		"propulsion": "TWIN-ENGINE  •  TF30",
		"description": "Heavy carrier interceptor whose wings sweep back by themselves as speed builds. Fast in a straight line with a strong rudder, but slow to roll and to spool up.",
		"features": [
			["wings", "SWING WINGS", "They sweep back by themselves as speed builds."],
			["engines", "TWIN TF30 ENGINES", "Fast in a straight line, but slow to spool up."],
			["tail", "TWIN RUDDERS", "Strong enough to swing the nose onto a target."],
		],
		"special": {
			"code": "LAAM", "name": "AIM-54 PHOENIX", "text": "Reaches two targets up to 10 km away and destroys a fighter with one hit, but steers wide.",
			"rounds": 30, "targets": 2, "reload": 11.0, "range": 10000.0, "cone": 22.0, "lock_time": 1.5,
			"turn": 0.62, "top_speed": 1350.0, "accel": 480.0, "life": 15.0, "damage": 6.0,
		},
		"cockpit_offset": Vector3(0.0, 1.31, -6.85),
		"chase_height": 4.3,
		"chase_distance": 19.5,
		"collision_size": Vector3(13.0, 2.6, 18.8),
		"collision_offset": Vector3(0.0, 0.3, -0.5),
		"hull": [
			[0.9, -1.0, 1.3, -10.5, -4.0], [2.5, -1.5, 0.9, -4.0, 8.5], [7.0, -0.3, 0.3, 1.0, 5.5],
			[4.9, -0.9, -0.1, 5.5, 9.3], [2.2, 0.5, 2.7, 5.5, 9.0],
		],
		"muzzle_offsets": [Vector3(-0.72, -0.2, -6.9), Vector3(0.72, -0.2, -6.9)],
		"hardpoint_offsets": [
			Vector3(2.6, -0.9, 0.5),
			Vector3(-2.6, -0.9, 0.5),
		],
		"exhaust_offsets": [Vector3(-1.509, -0.551, 8.48), Vector3(1.509, -0.551, 8.48)],
		"exhaust_radius": 0.42,
		"exhaust_length": 5.8,
		"body_vapor_anchor": Vector3(2.0, 0.35, -1.6),
		"tip_vapor_anchor": Vector3(9.65, -0.09, 3.6),
		"exhaust_vapor_anchor": Vector3(1.509, -0.551, 8.51),
		# The collision hull is narrower than the spread wings, as a compromise with the swept ones.
		"wing_sweep": {"angle": 48.0, "from": 190.0, "to": 400.0},
		"airbrake_angle": -50.0,
		"flight_profile": F14_FLIGHT_PROFILE,
	},
	"F14A_Sundown.glb": {
		"variant_of": "F14A.glb",
		"id": "f14a_sundown",
		"name": "F-14A SUNDOWN",
		"short_name": "F-14A SUNDOWN",
		"description": "Tomcat in navy blue with sunset stripes along its swinging wings. It flies exactly like the grey one.",
	},
	"F15C.glb": {
		"id": "f15c",
		"name": "F-15C EAGLE",
		"short_name": "F-15C",
		"role": "AIR SUPERIORITY FIGHTER",
		"propulsion": "TWIN-ENGINE  •  F100",
		"description": "Air superiority fighter with the highest top speed and strongest acceleration. Turns best at speeds where other jets already lose their edge, with a modest rudder.",
		"features": [
			["engines", "TWIN F100 ENGINES", "The highest top speed and the strongest acceleration."],
			["airbrake", "DORSAL AIRBRAKE", "Brake while you pull hard for a tighter High-G turn."],
			["wings", "BROAD WING", "Keeps its best turn at speeds where others fade."],
		],
		"special": {
			"code": "SAAM", "name": "AIM-7M SPARROW", "text": "Destroys a fighter with one hit and ignores flares. Keep the target inside the circle until it strikes.",
			"rounds": 40, "reload": 6.0, "range": 6000.0, "cone": 16.0, "lock_time": 0.7,
			"turn": 1.15, "top_speed": 1150.0, "accel": 760.0, "life": 10.0, "flares": 0.0, "damage": 6.0, "guided": true,
		},
		"cockpit_offset": Vector3(0.0, 1.21, -6.88),
		"chase_height": 4.3,
		"chase_distance": 19.5,
		"collision_size": Vector3(13.0, 2.7, 19.2),
		"collision_offset": Vector3(0.0, 0.4, -0.4),
		"hull": [
			[0.8, -0.9, 1.1, -10.5, -5.0], [1.8, -1.0, 0.9, -5.0, 8.5], [4.5, -0.2, 0.2, 0.0, 5.0],
			[6.5, -0.2, 0.2, 2.5, 5.8], [4.2, -0.3, 0.0, 6.0, 9.5], [2.0, 0.5, 3.4, 5.0, 8.8],
		],
		"muzzle_offsets": [Vector3(-1.55, 0.25, -3.6), Vector3(1.55, 0.25, -3.6)],
		"hardpoint_offsets": [
			Vector3(2.6, -0.6, 1.2),
			Vector3(-2.6, -0.6, 1.2),
		],
		"exhaust_offsets": [Vector3(-0.731, -0.165, 7.875), Vector3(0.731, -0.165, 7.875)],
		"exhaust_radius": 0.42,
		"exhaust_length": 5.8,
		"body_vapor_anchor": Vector3(1.7, 0.3, -1.2),
		"tip_vapor_anchor": Vector3(6.48, -0.11, 3.6),
		"exhaust_vapor_anchor": Vector3(0.731, -0.165, 7.905),
		"airbrake_angle": -42.0,
		"flight_profile": F15_FLIGHT_PROFILE,
	},
	"F15C_Redline.glb": {
		"variant_of": "F15C.glb",
		"id": "f15c_redline",
		"name": "F-15C REDLINE",
		"short_name": "F-15C REDLINE",
		"description": "Eagle in black with red striped wings and lightning on the fins. It flies exactly like the grey one.",
	},
	"F35A.glb": {
		"id": "f35a",
		"name": "F-35A LIGHTNING II",
		"short_name": "F-35A",
		"role": "STEALTH MULTIROLE",
		"propulsion": "SINGLE-ENGINE  •  F135",
		"description": "Stealth fighter with very sharp turns and steady, forgiving controls. Its single engine gives up some speed to the twin-engine jets.",
		"features": [
			["cockpit", "FLY-BY-WIRE", "Quick and steady controls that forgive mistakes."],
			["tail", "ALL-MOVING TAIL", "Only the J-20 turns a little tighter."],
			["engines", "SINGLE F135 ENGINE", "Strong thrust from one engine, with less speed at the top."],
		],
		"special": {
			"code": "4AAM", "name": "AIM-120 AMRAAM", "text": "Locks up to four targets and sends a missile after each at once.",
			"rounds": 80, "rails": 4, "targets": 4, "reload": 9.0, "range": 4500.0, "cone": 30.0,
		},
		"cockpit_offset": Vector3(0.0, 1.15, -6.50),
		"chase_height": 3.8,
		"chase_distance": 16.5,
		"collision_size": Vector3(10.8, 2.4, 15.8),
		"collision_offset": Vector3(0.0, 0.2, -0.3),
		"hull": [
			[0.7, -0.7, 1.1, -8.5, -4.0], [1.8, -0.9, 1.0, -4.0, 6.0], [3.6, 0.0, 0.3, -0.5, 4.0],
			[5.3, 0.0, 0.3, 1.2, 4.0], [3.4, -0.2, 0.1, 4.0, 7.8], [2.7, 0.8, 2.4, 4.0, 7.0],
		],
		"muzzle_offsets": [Vector3(-0.85, 0.08, -5.4), Vector3(0.85, 0.08, -5.4)],
		"hardpoint_offsets": [
			Vector3(2.4, -0.45, 1.0),
			Vector3(-2.4, -0.45, 1.0),
		],
		"exhaust_offsets": [Vector3(0.0, -0.017, 5.97)],
		"exhaust_radius": 0.48,
		"exhaust_length": 5.6,
		"body_vapor_anchor": Vector3(1.50, 0.34, -0.55),
		"tip_vapor_anchor": Vector3(5.32, 0.10, 3.30),
		"exhaust_vapor_anchor": Vector3(0.0, -0.017, 6.00),
		"flight_profile": DEFAULT_FLIGHT_PROFILE,
	},
	"J20.glb": {
		"id": "j20",
		"name": "J-20 MIGHTY DRAGON",
		"short_name": "J-20",
		"role": "STEALTH AIR SUPERIORITY",
		"propulsion": "TWIN-ENGINE  •  WS-10C",
		"description": "Large stealth fighter with the sharpest turns of all, a little ahead of the F-35A, and more speed from its two engines. Without the AoA limiter its nose swings as fast as that of a MiG-29A.",
		"features": [
			["canards", "FOREPLANES", "They help it to the sharpest turns in the hangar."],
			["tail", "ALL-MOVING FINS", "Both fins turn as a whole, for a strong rudder."],
			["engines", "TWIN WS-10C ENGINES", "Only the F-15C is faster."],
		],
		"special": {
			"code": "4AAM", "name": "PL-15", "text": "Locks up to four targets and sends a missile after each at once.",
			"rounds": 80, "rails": 4, "targets": 4, "reload": 9.0, "range": 4500.0, "cone": 30.0,
		},
		"cockpit_offset": Vector3(0.0, 1.42, -7.53),
		"chase_height": 4.4,
		"chase_distance": 20.3,
		"collision_size": Vector3(13.4, 2.7, 20.2),
		"collision_offset": Vector3(0.0, 0.3, -0.4),
		"hull": [
			[0.7, -0.8, 0.6, -10.3, -7.3], [0.9, -0.9, 1.3, -7.3, -5.2], [1.9, -0.9, 1.0, -5.2, 7.0], [2.1, -1.2, 0.6, 7.0, 9.8],
			[3.5, 0.2, 0.6, -3.4, -1.3], [4.4, -0.1, 0.3, 1.8, 7.3], [6.7, -0.1, 0.2, 4.6, 6.7], [2.8, 0.3, 2.4, 6.2, 9.4],
		],
		"muzzle_offsets": [Vector3(-1.2, 0.55, -5.3), Vector3(1.2, 0.55, -5.3)],
		# In front of the doors of the main weapon bay.
		"hardpoint_offsets": [
			Vector3(0.6, -1.2, 0.5),
			Vector3(-0.6, -1.2, 0.5),
		],
		"exhaust_offsets": [Vector3(-0.827, -0.073, 9.91), Vector3(0.827, -0.073, 9.91)],
		"exhaust_radius": 0.45,
		"exhaust_length": 5.8,
		"body_vapor_anchor": Vector3(1.9, 0.35, -0.6),
		"tip_vapor_anchor": Vector3(6.74, 0.02, 5.9),
		"exhaust_vapor_anchor": Vector3(0.827, -0.073, 9.94),
		"flight_profile": J20_FLIGHT_PROFILE,
	},
	"J20_Eclipse.glb": {
		"variant_of": "J20.glb",
		"id": "j20_eclipse",
		"name": "J-20 ECLIPSE",
		"short_name": "J-20 ECLIPSE",
		"description": "Mighty Dragon in charcoal with red dragons on its fins and wings. It flies exactly like the grey one.",
	},
	"MiG21bis.glb": {
		"id": "mig21bis",
		"name": "MiG-21BIS",
		"short_name": "MiG-21",
		"role": "SUPERSONIC INTERCEPTOR",
		"propulsion": "SINGLE-ENGINE  •  R-25-300",
		"description": "Older delta-wing interceptor that turns best at low speed, with a weak rudder, higher stall speed, and steep energy bleed in tight turns.",
		"features": [
			["nose", "NOSE INTAKE", "A light, simple interceptor from an older age."],
			["wings", "DELTA WING", "Turns best at low speed and loses speed fast in hard turns."],
			["engines", "SINGLE R-25 ENGINE", "Takes its time to spool up, so plan ahead."],
		],
		"special": {
			"kind": "rocket", "code": "RKT", "name": "S-5 ROCKETS", "text": "A salvo of 16 unguided rockets that burst beside aircraft and tear up ground targets.",
			"rounds": 480, "rails": 1, "salvo": 16, "reload": 6.0, "interval": 0.05, "range": 2400.0, "top_speed": 1000.0, "damage": 1.2,
		},
		"cockpit_offset": Vector3(0.0, 1.12, -4.45),
		"chase_height": 3.5,
		"chase_distance": 15.5,
		"collision_size": Vector3(7.4, 2.5, 15.8),
		"collision_offset": Vector3(0.0, 0.2, -0.5),
		"hull": [
			[0.7, -0.8, 1.1, -8.5, 7.5], [2.2, -0.2, 0.0, -1.5, 4.0], [3.6, -0.2, 0.0, 1.5, 4.0],
			[1.9, -0.3, 0.1, 5.0, 8.0], [0.3, 0.8, 2.3, 3.5, 7.8],
		],
		"muzzle_offsets": [Vector3(-0.62, -0.25, -4.2), Vector3(0.62, -0.25, -4.2)],
		"hardpoint_offsets": [
			Vector3(1.65, -0.32, 0.9),
			Vector3(-1.65, -0.32, 0.9),
		],
		"exhaust_offsets": [Vector3(0.0, -0.02, 6.27)],
		"exhaust_radius": 0.40,
		"exhaust_length": 5.4,
		"body_vapor_anchor": Vector3(1.15, 0.16, 0.40),
		"tip_vapor_anchor": Vector3(3.55, -0.15, 3.20),
		"exhaust_vapor_anchor": Vector3(0.0, -0.02, 6.29),
		"flight_profile": MIG21_FLIGHT_PROFILE,
	},
	"MiG21bis_Field.glb": {
		"variant_of": "MiG21bis.glb",
		"id": "mig21bis_field",
		"name": "MiG-21BIS FIELD",
		"short_name": "MiG-21 FIELD",
		"description": "MiG-21bis in field camouflage. It flies exactly like the bare metal one.",
	},
	"MiG29A.glb": {
		"id": "mig29a",
		"name": "MiG-29A FULCRUM",
		"short_name": "MiG-29A",
		"role": "AIR SUPERIORITY FIGHTER",
		"propulsion": "TWIN-ENGINE  •  RD-33",
		"description": "Agile dogfighter with quick controls that stay usable near the stall. Less thrust and a smaller High-G gain than its western rivals.",
		"features": [
			["tail", "QUICK CONTROLS", "They stay usable even near a stall."],
			["engines", "TWIN RD-33 ENGINES", "Less thrust than the western twin-engine jets."],
			["wings", "LIFTING BODY", "Body and wing work together in a close fight."],
		],
		"special": {
			"code": "QAAM", "name": "R-73 ARCHER", "text": "Aimed with the helmet far off the nose. It turns tighter than any jet and comes back after a miss.",
			"rounds": 40, "reload": 8.0, "range": 2200.0, "cone": 48.0, "lock_time": 0.5,
			"turn": 2.5, "top_speed": 760.0, "life": 8.0, "flares": 0.05, "tenacious": true,
		},
		"cockpit_offset": Vector3(0.0, 1.13, -5.62),
		"chase_height": 4.0,
		"chase_distance": 17.5,
		"collision_size": Vector3(11.4, 2.6, 17.2),
		"collision_offset": Vector3(0.0, 0.3, -1.1),
		"hull": [
			[0.7, -0.5, 1.1, -9.5, -4.0], [1.7, -1.1, 0.9, -4.0, 6.5], [3.5, -0.1, 0.2, -0.5, 5.0],
			[5.6, -0.2, 0.2, 1.8, 5.2], [3.9, -0.4, -0.1, 5.0, 8.0], [1.9, 0.6, 2.9, 2.5, 6.0],
		],
		"muzzle_offsets": [Vector3(-0.9, 0.1, -5.0), Vector3(0.9, 0.1, -5.0)],
		"hardpoint_offsets": [
			Vector3(2.7, -0.45, 0.8),
			Vector3(-2.7, -0.45, 0.8),
		],
		"exhaust_offsets": [Vector3(-0.87, -0.229, 6.13), Vector3(0.87, -0.229, 6.13)],
		"exhaust_radius": 0.37,
		"exhaust_length": 5.4,
		"body_vapor_anchor": Vector3(1.7, 0.25, -0.8),
		"tip_vapor_anchor": Vector3(5.62, -0.09, 3.3),
		"exhaust_vapor_anchor": Vector3(0.87, -0.229, 6.16),
		"flight_profile": MIG29_FLIGHT_PROFILE,
	},
	"MiG29A_Splinter.glb": {
		"variant_of": "MiG29A.glb",
		"id": "mig29a_splinter",
		"name": "MiG-29A SPLINTER",
		"short_name": "MiG-29A SPLINTER",
		"description": "Fulcrum in blue splinter camouflage. It flies exactly like the green one.",
	},
	"Typhoon.glb": {
		"id": "typhoon",
		"name": "EUROFIGHTER TYPHOON",
		"short_name": "TYPHOON",
		"role": "MULTIROLE FIGHTER",
		"propulsion": "TWIN-ENGINE  •  EJ200",
		"description": "Canard delta that nearly matches the F-35A in a turn, with more speed and thrust.",
		"features": [
			["canards", "FOREPLANES", "They help it turn almost as well as the F-35A."],
			["engines", "TWIN EJ200 ENGINES", "More speed and thrust than the F-35A."],
			["airbrake", "DORSAL AIRBRAKE", "Brake while you pull hard for a tighter High-G turn."],
		],
		"special": {
			"code": "HVAA", "name": "METEOR", "text": "Twice as fast as a standard missile, which leaves the target little time to dodge.",
			"rounds": 45, "reload": 6.5, "range": 6000.0, "cone": 20.0, "lock_time": 0.8,
			"turn": 0.95, "top_speed": 1900.0, "accel": 1500.0, "life": 7.0, "damage": 4.5,
		},
		"cockpit_offset": Vector3(0.0, 1.73, -5.98),
		"chase_height": 4.1,
		"chase_distance": 17.0,
		"collision_size": Vector3(10.9, 2.8, 15.8),
		"collision_offset": Vector3(0.0, 0.5, -0.3),
		"hull": [
			[0.7, 0.0, 1.2, -8.8, -5.5], [1.2, -0.8, 1.6, -5.5, 6.5], [1.9, 0.5, 0.9, -6.0, -3.8],
			[3.6, -0.2, 0.2, -0.5, 5.8], [5.5, -0.3, 0.1, 2.0, 5.8], [0.3, 1.0, 3.8, 3.5, 7.5],
		],
		"muzzle_offsets": [Vector3(-1.0, 0.1, -4.1), Vector3(1.0, 0.1, -4.1)],
		"hardpoint_offsets": [
			Vector3(2.6, -0.45, 1.2),
			Vector3(-2.6, -0.45, 1.2),
		],
		"exhaust_offsets": [Vector3(-0.615, -0.038, 6.58), Vector3(0.615, -0.038, 6.58)],
		"exhaust_radius": 0.36,
		"exhaust_length": 5.4,
		"body_vapor_anchor": Vector3(1.3, 0.1, -1.7),
		"tip_vapor_anchor": Vector3(5.44, -0.07, 3.1),
		"exhaust_vapor_anchor": Vector3(0.615, -0.038, 6.61),
		"airbrake_angle": -50.0,
		"airbrake_hinge": Vector3(0.0, 0.2, -1.87),
		"flight_profile": TYPHOON_FLIGHT_PROFILE,
	},
	"Typhoon_Kestrel.glb": {
		"variant_of": "Typhoon.glb",
		"id": "typhoon_kestrel",
		"name": "TYPHOON KESTREL",
		"short_name": "TYPHOON KESTREL",
		"description": "Typhoon in black and gold with a kestrel on the fin. It flies exactly like the grey one.",
	},
}


# Scanning the folder takes over a millisecond, too slow to repeat for every jet.
static var _entries: Array[Dictionary] = []


static func get_all() -> Array[Dictionary]:
	if not _entries.is_empty():
		return _entries
	var list: Array[Dictionary] = []
	for path in _list_model_files():
		list.append(_entry_for_file(path))
	_entries = list
	return list


static func get_by_id(id: String) -> Dictionary:
	var all := get_all()
	if all.is_empty():
		return {}
	for entry: Dictionary in all:
		if entry.id == id:
			return entry
	for entry: Dictionary in all:
		if entry.id == DEFAULT_ID:
			return entry
	return all[0]


## Whether it can swing its nose off the flight path with the AoA limiter off.
static func can_wingbreak(id: String) -> bool:
	return get_by_id(id).flight_profile.post_stall > 0.0


## Whether the player may choose this aircraft.
static func is_playable(id: String) -> bool:
	return not get_by_id(id).get("ai_only", false)


## What AI pilots do with it: "fight", "attack" or "bomb".
static func tactics(id: String) -> String:
	return get_by_id(id).get("tactics", "fight")


## The script of an AI pilot that suits this aircraft.
static func pilot_for(id: String) -> GDScript:
	return load(PILOTS.get(tactics(id), "res://scripts/ai/enemy_pilot.gd"))


## What an AI jet of this kind takes. The player's own takes more.
static func hull_points(id: String) -> float:
	return get_by_id(id).get("health", AI_HEALTH)


static func gun(spec: Dictionary) -> Dictionary:
	return spec.get("gun", {}).merged(GUN)


static func special(spec: Dictionary) -> Dictionary:
	return spec.get("special", {}).merged(SPECIAL)


## Everything the aircraft can carry as its special weapon, its own first.
static func specials(spec: Dictionary) -> Array[Dictionary]:
	var list: Array[Dictionary] = [special(spec)]
	var plain: String = spec.model_path.get_base_dir()
	for entry in get_all(): # Other paint schemes share the list of the first.
		if entry.model_path.get_base_dir() == plain and OTHER_SPECIALS.has(entry.id):
			for other: Dictionary in OTHER_SPECIALS[entry.id]:
				list.append(other.merged(special(get_by_id(other.like))))
	return list


## How good an aircraft is with the AoA limiter off, from 0 to 100 like the other stats. It is kept
## out of them because they also rate how strong a side is in Endless Dogfight.
static func post_stall_rating(spec: Dictionary) -> float:
	return clampf(spec.flight_profile.post_stall / POST_STALL_MASTER, 0.0, 1.0) * 100.0


static func sounds(spec: Dictionary) -> Dictionary:
	return spec.get("sounds", {}).merged(ENGINE_SOUNDS)


## Entries sharing a folder are one aircraft in several paint schemes. Folder to its entries,
## the plain scheme first. Aircraft the player cannot choose are left out.
static func by_type() -> Dictionary:
	var types := {}
	for entry in get_all():
		if entry.get("ai_only", false):
			continue
		types.get_or_add(entry.model_path.get_base_dir(), []).append(entry)
	return types


## Model files of these aircraft, or of all.
static func model_paths(ids: Array = []) -> Array[String]:
	var paths: Array[String] = []
	for entry in get_all() if ids.is_empty() else ids.map(get_by_id):
		if not paths.has(entry.model_path):
			paths.append(entry.model_path)
	return paths


## Middle of the nozzles, in the aircraft's space.
static func exhaust_center(spec: Dictionary) -> Vector3:
	var nozzles: Array = spec.get("exhaust_offsets", [])
	if nozzles.is_empty():
		# Models without exhaust data use the rear of the hull.
		var hull: Vector3 = spec.get("collision_size", Vector3.ZERO)
		return spec.get("collision_offset", Vector3.ZERO) + Vector3.BACK * hull.z * 0.5
	var total := Vector3.ZERO
	for nozzle: Vector3 in nozzles:
		total += nozzle
	return total / nozzles.size()


## The boxes of "hull", with everything scaled around the middle of the aircraft.
static func hull_boxes(spec: Dictionary, size := 1.0) -> Array[AABB]:
	var boxes: Array[AABB] = []
	for row: Array in spec.get("hull", []):
		boxes.append(AABB(Vector3(-row[0], row[1], row[3]) * size, Vector3(row[0] * 2.0, row[2] - row[1], row[4] - row[3]) * size))
	if boxes.is_empty(): # A model nobody has measured.
		var whole: Vector3 = spec.get("collision_size", Vector3(11.5, 2.2, 16.0))
		boxes.append(AABB((spec.get("collision_offset", Vector3.ZERO) - whole * 0.5) * size, whole * size))
	return boxes


## How far the wings are swept back at this airspeed, in radians. far_jet.gdshader does the same.
static func wing_sweep(spec: Dictionary, speed: float) -> float:
	if not spec.has("wing_sweep"):
		return 0.0
	var wing: Dictionary = spec.wing_sweep
	return deg_to_rad(wing.angle) * smoothstep(wing.from, wing.to, speed)


## Paths of all models, sorted by file name. Each aircraft has a folder for its paint schemes and textures.
static func _list_model_files() -> Array[String]:
	var found: Array[String] = []
	# ResourceLoader.list_directory works in both editor and exported builds (Godot 4.4+).
	for folder: String in ResourceLoader.list_directory(MODELS_DIR):
		if not folder.ends_with("/"):
			continue
		var path := MODELS_DIR.path_join(folder)
		# Also check DirAccess so freshly dropped files appear in editor before re-export.
		for raw_name: String in ResourceLoader.list_directory(path) + DirAccess.get_files_at(path):
			var clean := _normalize_model_filename(raw_name)
			if not clean.is_empty() and not found.has(path.path_join(clean)):
				found.append(path.path_join(clean))
	found.sort_custom(func(a, b): return a.get_file() < b.get_file())
	return found


static func _normalize_model_filename(raw_name: String) -> String:
	var name := raw_name
	if name.ends_with(".import"):
		name = name.trim_suffix(".import")
	if name.ends_with(".remap"):
		name = name.trim_suffix(".remap")
	var lower := name.to_lower()
	if lower.ends_with(".glb") or lower.ends_with(".gltf"):
		return name
	return ""


static func _entry_for_file(model_path: String) -> Dictionary:
	var file_name := model_path.get_file()
	var base: String = file_name.get_basename()
	var fallback_id := base.to_lower().replace(" ", "_").replace("-", "_")
	var entry: Dictionary = {
		"id": fallback_id,
		"name": base.replace("_", " ").to_upper(),
		"short_name": base.to_upper(),
		"role": "CUSTOM AIRFRAME",
		"propulsion": "GLB MODEL",
		"description": "External 3D model loaded from %s." % model_path.trim_prefix("res://"),
		"source_label": "GLB MODEL  •  %s" % file_name,
		"model_path": model_path,
		"cockpit_offset": Vector3(0.0, 1.05, -5.5),
		"chase_height": 3.8,
		"chase_distance": 16.5,
		"collision_size": Vector3(11.5, 2.2, 16.0),
		"collision_offset": Vector3.ZERO,
		"hull": [],
		"muzzle_offsets": [Vector3(-0.85, 0.05, -5.4), Vector3(0.85, 0.05, -5.4)],
		"hardpoint_offsets": [
			Vector3(2.5, -0.30, 1.0),
			Vector3(-2.5, -0.30, 1.0),
		],
		"exhaust_offsets": [],
		"exhaust_radius": 0.44,
		"exhaust_length": 5.0,
		"body_vapor_anchor": Vector3.ZERO,
		"tip_vapor_anchor": Vector3.ZERO,
		"exhaust_vapor_anchor": Vector3.ZERO,
		"features": [],
		"flight_profile": DEFAULT_FLIGHT_PROFILE.merged({"post_stall": 0.0}, true),
	}
	if KNOWN_MODELS.has(file_name):
		var meta: Dictionary = KNOWN_MODELS[file_name]
		if meta.has("variant_of"):
			meta = meta.merged(KNOWN_MODELS[meta.variant_of])
		for k: String in meta.keys():
			if meta[k] is Dictionary:
				entry[k] = (meta[k] as Dictionary).duplicate(true)
			else:
				entry[k] = meta[k]
		entry["source_label"] = "GLB MODEL  •  %s" % file_name
		entry["model_path"] = model_path
	return entry
