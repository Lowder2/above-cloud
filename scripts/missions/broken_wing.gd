extends "res://scripts/world/mission_world.gd"
## A complete mission of about five minutes: clear the way for a damaged F-14, then bring it
## out while an enemy ace hunts it. docs/MISSION_GUIDE.md explains how to write another one.

const TRAIL := preload("res://scripts/fx/missile_trail.gd")
const START := Vector3(-5200, 750, 3400)
const RENDEZVOUS := Vector3(2600, 900, 700)
const SITE := Vector3(3300, 0, -2950)
const HERON_START := Vector3(-2600, 1000, -5000)
const EXIT := Vector3(5900, 900, 1800)
const SABLE_START := Vector3(3000, 1800, -5000)
const WING := Vector3(55, 6, -65) # Slightly ahead, where the player can see them.
const RESERVE := Vector3(80, 60, 900) # A replacement arrives from behind.

const HERON_SPEED := 145.0
const HERON_HULL := 18.0
const SABLE_HULL := 24.0
const SABLE_RETREAT := 1500.0
const SABLE_ANGER := 14.0 # Seconds the ace hunts the player after being hurt.

const LINES := {
	"start": {"from": "OVERWATCH", "side": RADIO.Side.COMMAND, "text": "Viper flight, Heron 1 took a hit up north and is limping home. You are opening the door for them."},
	"two_ready": {"from": "VIPER 2", "text": "Two is on your right wing."},
	"chat_1": {"from": "VIPER 2", "text": "Heron. That's the F-14 crew who still owe me dinner."},
	"chat_2": {"from": "OVERWATCH", "side": RADIO.Side.COMMAND, "text": "Then you have a reason to get them back. Continue to the marker."},
	"chat_3": {"from": "VIPER 2", "text": "Copy. Quiet up here so far. I don't like it."},
	"bandits": {"from": "OVERWATCH", "side": RADIO.Side.COMMAND, "text": "Four bandits, north-east of you and closing. Clear them out.", "priority": RADIO.Priority.URGENT},
	"splash": {"from": "VIPER 2", "text": "Splash one!", "priority": RADIO.Priority.CHATTER},
	"two_down": {"from": "OVERWATCH", "side": RADIO.Side.COMMAND, "text": "Viper 2 is out. Viper 3 is on the way to take their place.", "priority": RADIO.Priority.URGENT},
	"site": {"from": "OVERWATCH", "side": RADIO.Side.COMMAND, "text": "Missile radar on the ridge! That site covers Heron's whole route. Take it out."},
	"site_wingman": {"from": "WINGMAN", "text": "I'll go for the nearest launcher. Watch the gun."},
	"wingman_lost": {"from": "OVERWATCH", "side": RADIO.Side.COMMAND, "text": "Your wingman is down. You're on your own.", "priority": RADIO.Priority.URGENT},
	"heron": {"from": "HERON 1", "text": "Heron 1 here. One engine is burning and I can't turn hard."},
	"sable": {"from": "SABLE 1", "side": RADIO.Side.ENEMY, "text": "A wounded bird. This won't take long."},
	"escort": {"from": "OVERWATCH", "side": RADIO.Side.COMMAND, "text": "An enemy ace is going after Heron! Keep them alive until they leave the area!", "priority": RADIO.Priority.URGENT},
	"heron_hit": {"from": "HERON 1", "text": "I'm hit! Get them off me!", "priority": RADIO.Priority.URGENT},
	"heron_weak": {"from": "HERON 1", "text": "She's coming apart! I can't take another one!", "priority": RADIO.Priority.URGENT},
	"sable_angry": {"from": "SABLE 1", "side": RADIO.Side.ENEMY, "text": "Persistent. Fine, you first."},
	"sable_down": {"from": "OVERWATCH", "side": RADIO.Side.COMMAND, "text": "The ace is down! Stay with Heron."},
	"home": {"from": "HERON 1", "text": "We're through. Dinner is on me."},
}


func _phases() -> Dictionary:
	return {"ingress": _ingress, "intercept": _intercept, "strike": _strike, "ace": _ace, "escort": _escort}


func _lines() -> Dictionary:
	return LINES


# --- Phases ---

func _ingress() -> void:
	start_player(START, 71.0)
	add_objective("rendezvous", "Fly to the marker")
	_wingman(WING).pilot.hold_formation(jet, WING)
	var scene := CUTSCENE.new()
	scene.add_shot(4.0, "player", Vector3(-30, 6, -58), Vector3(-17, 3, -36), "player", Vector3(0, 1, 0), Vector2(46, 42))
	scene.add_shot(4.0, "wingman", Vector3(37, 9, -14), Vector3(30, 8, -10), "player", Vector3.ZERO, Vector2(50, 46))
	play_cutscene(scene)
	for line in ["start", "two_ready", "chat_1", "chat_2", "chat_3"]:
		say(line)
	mark(RENDEZVOUS, "MARKER")
	on_area(RENDEZVOUS, 600.0, func():
		complete_objective("rendezvous")
		next_phase())


func _intercept() -> void:
	start_player(RENDEZVOUS, 45.0)
	add_objective("intercept", "Shoot down the enemy fighters")
	var wingman := _wingman(WING)
	wingman.pilot.escort(jet, WING)
	on_destroyed([wingman], func(): say("two_down"))
	radio.clear()
	say("bandits")
	var bandits := add_squadron(2, Skill.NOVICE, "mig21bis", Vector3(5000, 1300, -1800), RENDEZVOUS)
	bandits += add_squadron(2, Skill.NOVICE, "mig29a", Vector3(4000, 1500, -3000), RENDEZVOUS)
	on_destroyed(bandits, func():
		complete_objective("intercept")
		next_phase())


func _strike() -> void:
	save_checkpoint()
	start_player(Vector3(2300, 1000, 1200), 14.0)
	add_objective("site", "Destroy the anti-air site")
	add_objective("wingman", "Don't lose your wingman at the site", true)
	var site := [
		add_surface("sam_south", "sam", SITE + Vector3(200, 0, 200), 200.0),
		add_surface("sam_north", "sam", SITE + Vector3(0, 0, -200), 220.0),
		add_surface("aa", "aa", SITE + Vector3(-250, 0, 100), 210.0),
	]
	var wingman := _wingman(RESERVE)
	_send_to_site()
	on_destroyed([wingman], func():
		fail_objective("wingman")
		say("wingman_lost"))
	say("site")
	say("site_wingman")
	mark(SITE + Vector3.UP * 200.0, "SITE")
	on_area(SITE, 2500.0, mark) # The marker would cover the targets.
	on_destroyed(site, func():
		complete_objective("site")
		complete_objective("wingman")
		next_phase())


## Introduces the two jets the last phase is about.
func _ace() -> void:
	start_player(Vector3(2300, 1000, -2500), 330.0)
	_place_cast()
	var scene := CUTSCENE.new()
	scene.add_shot(4.0, "heron", Vector3(-26, 5, -40), Vector3(-20, 4, -24), "heron", Vector3.ZERO, Vector2(48, 44))
	scene.add_shot(4.0, "sable", Vector3(24, -4, -62), Vector3(12, 2, -34), "sable", Vector3.ZERO, Vector2(44, 40))
	scene.add_shot(3.0, "sable", Vector3(-9, 7, 34), Vector3(-7, 5, 26), "heron", Vector3.ZERO, Vector2(40, 24))
	scene.fly_player([Vector3(-1200, 1150, -3700)]) # Still on the way when the scene ends.
	play_cutscene(scene)
	radio.clear()
	say("heron")
	say("sable")
	on_signal(scene.finished, next_phase)


func _escort() -> void:
	save_checkpoint()
	start_player(Vector3(-2300, 1100, -4300), 129.0)
	add_objective("heron", "Escort Heron 1 out of the area")
	add_objective("sable", "Shoot down the ace", true)
	_place_cast()
	var heron := unit("heron")
	var sable := unit("sable")
	if not has_failed("wingman"):
		_wingman(WING).pilot.escort(jet, WING)
	say("escort")
	mark(EXIT, "EXIT")
	protect(heron, "Heron 1")
	_show_heron_hull()
	on_timer(0.5, _show_heron_hull).repeats = true
	# Two passes hurt Heron badly and the third is the last.
	on_health_below(heron, 0.67, func():
		say("heron_hit")
		_sable_breaks_off())
	on_health_below(heron, 0.34, func():
		say("heron_weak")
		_sable_breaks_off())
	on_health_below(sable, 0.55, func():
		say("sable_angry")
		unit("sable").pilot.attack(jet)
		on_timer(SABLE_ANGER, _sable_returns))
	on_destroyed([sable], func():
		say("sable_down")
		complete_objective("sable"))
	on_reached(heron, EXIT, 600.0, func():
		radio.clear()
		say("home")
		complete_objective("heron")
		next_phase())


# --- Units ---

func _wingman(offset: Vector3) -> CharacterBody3D:
	return add_unit("wingman", Skill.PILOT, "f15c", beside_player(offset))


## One target after another, until none is left.
func _send_to_site() -> void:
	var wingman := unit("wingman")
	if wingman == null:
		return
	for id in ["sam_south", "sam_north", "aa"]:
		if unit(id):
			wingman.pilot.attack(unit(id))
			on_signal(wingman.pilot.order_finished, _send_to_site)
			return
	wingman.pilot.escort(jet, WING)


## A retry enters the last phase directly, so both phases with these two call this.
func _place_cast() -> void:
	if unit("heron"):
		return
	var course := HERON_START.direction_to(EXIT) * Vector3(1, 0, 1)
	var heron := add_unit("heron", Skill.NOVICE, "f14a", Transform3D(Basis.looking_at(course), HERON_START))
	heron.max_health = HERON_HULL
	heron.speed = HERON_SPEED
	heron.pilot.follow_route([EXIT], 300.0, HERON_SPEED)
	var smoke := TRAIL.new()
	smoke.kind = TRAIL.Kind.WRECK
	smoke.source = heron
	smoke.nozzle_z = 7.0
	add_child(smoke)
	var sable := add_unit("sable", Skill.ACE, "typhoon", Transform3D(Basis.looking_at(HERON_START - SABLE_START), SABLE_START), true)
	sable.max_health = SABLE_HULL
	sable.pilot.attack(heron)


## The ace flies off toward the middle of the map before the next pass at Heron.
func _sable_breaks_off() -> void:
	var sable := unit("sable")
	if sable == null or sable.pilot.subject != unit("heron"):
		return
	var from: Vector3 = unit("heron").current_position()
	var inward := (from * Vector3(-1, 0, -1)).normalized()
	sable.pilot.follow_route([from + inward * SABLE_RETREAT + Vector3.UP * 600.0])
	on_signal(sable.pilot.order_finished, _sable_returns)


func _sable_returns() -> void:
	if unit("sable") and unit("heron"):
		unit("sable").pilot.attack(unit("heron"))


func _show_heron_hull() -> void:
	if unit("heron"):
		_objective("heron").text = "Escort Heron 1 out of the area (hull %d%%)" % ceili(100.0 * unit("heron").health / HERON_HULL)


func _on_aircraft_lost(aircraft: CharacterBody3D, shot_down: bool) -> void:
	super(aircraft, shot_down)
	if aircraft.is_enemy and shot_down and phase == "intercept" and unit("wingman"):
		say("splash")
