extends RefCounted
## Registry of selectable GLB aircraft models for Free Flight and the main menu preview.
## Auto-discovers .glb / .gltf models placed in the folders of res://assets/models/aircraft/.

const MODELS_DIR := "res://assets/models/aircraft"
const DEFAULT_ID := "f35a"
## "features" are what the hangar camera shows: the part to film, as named in hangar_stage.gd,
## then a title and a line about it.

## Handling follows Ace Combat 7. Top speeds, acceleration, High-G gain, turn, roll and yaw
## rates and the loss of turn rate at speed keep the ratios to its F-35C, scaled to this map.
## Two deliberate differences: its MiG-21bis pitches 8% and rolls 28% faster than its F-35C,
## while here the F-35A keeps an edge. All of its jets also roll much faster than these.
## Its data has no match for control weight, energy bleed and stall behavior. Those are tuned
## by feel between the F-35A and the MiG-21bis.

## Modern fly-by-wire: the quickest and steadiest handling. Also used for unknown models.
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
	"stats": {
		"speed": 94,
		"agility": 78,
		"accel": 90,
		"stability": 89,
	},
}

## "variant_of" copies every detail of another model, for a second paint scheme.
## "hull" is what cannon rounds can hit, as boxes for the body, wings and tail. Each has half a
## width, bottom, top, front and rear in the aircraft's space. Swing wings are half swept.
## "wing_sweep" turns the wings back by up to angle degrees between two airspeeds in m/s.
## "airbrake_angle" raises the rear of the panel. "airbrake_hinge" is its front edge, if the model
## pivots elsewhere.
const KNOWN_MODELS := {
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
		"description": "Stealth fighter with the sharpest turns of all and steady, forgiving controls. Its single engine gives up some speed to the twin-engine jets.",
		"features": [
			["cockpit", "FLY-BY-WIRE", "The quickest and steadiest controls of all."],
			["tail", "ALL-MOVING TAIL", "Gives it the sharpest turns in the hangar."],
			["engines", "SINGLE F135 ENGINE", "Strong thrust from one engine, with less speed at the top."],
		],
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


## Entries sharing a folder are one aircraft in several paint schemes. Folder to its entries,
## the plain scheme first.
static func by_type() -> Dictionary:
	var types := {}
	for entry in get_all():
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
		"flight_profile": DEFAULT_FLIGHT_PROFILE.duplicate(true),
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
