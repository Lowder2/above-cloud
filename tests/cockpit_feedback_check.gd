extends SceneTree
## The cockpit warnings on a made-up jet. Run after an import:
## godot --headless --path . --script res://tests/cockpit_feedback_check.gd
const FEEDBACK := preload("res://scripts/ui/cockpit_feedback.gd")

class MockGround extends Node:
	var height := 0.0
	func clearance_height(_x: float, _z: float) -> float: return height

class MockHunter extends Node:
	var dead := false
	var targeting := {"tracked": null, "lock_strength": 0.0}

class MockJet extends Node3D:
	var battle := {"terrain": MockGround.new(), "hunters": []}
	var velocity := Vector3(0, 0, -320)
	var flare_cooldown := 1.0
	var aoa := 0.0
	var _stall_speed := 88.0
	func path_ahead(time: float) -> Vector3: return velocity * time
	var dead := false
	var pilot = null
	var autopilot = null
	var run = null
	var limiter_off := false
	var stalling := false
	var gear_down := false
	var inbound := false
	var too_high := false
	var out_of_bounds := false
	var speed := 320.0
	var health := 100.0
	var max_health := 100.0
	var gun := {"ammo": 500, "max_ammo": 500}
	var launcher := {"ammo": 120, "max_ammo": 120}
	var special_selected := false
	var special := {"refusal": ""}
	func missile_inbound() -> bool: return inbound

class MockHud extends CanvasLayer:
	var area_time := INF
	var jet := MockJet.new()

var hud := MockHud.new()
var jet := hud.jet
var unit := FEEDBACK.new()
var events: Array[String] = []
var pulses: Array[Vector3] = []
var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", label)


func _ticks(n: int) -> void:
	for i in n:
		unit._physics_process(1.0 / 60.0)


func _fresh() -> void:
	unit.reset()
	events.clear()
	pulses.clear()


func _run() -> void:
	for bus in ["Voice", "SFX"]:
		if AudioServer.get_bus_index(bus) == -1:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
	jet.position.y = 1200.0
	root.add_child(hud)
	hud.add_child(jet)
	hud.add_child(unit)
	unit.set_physics_process(false)
	unit.cue_started.connect(func(id): events.append(id))
	unit.pulse_requested.connect(func(w, s, t): pulses.append(Vector3(w, s, t)))
	# No real controller is needed or driven during this test.
	unit._settings = null
	var imported := 0
	for folder in ["voice", "tones"]:
		for name in DirAccess.get_files_at(FEEDBACK.BASE + folder):
			if not name.ends_with(".wav"): continue
			var wav := load(FEEDBACK.BASE + folder + "/" + name) as AudioStreamWAV
			if wav and wav.mix_rate == 48000 and not wav.stereo and wav.loop_mode == AudioStreamWAV.LOOP_DISABLED:
				imported += 1
	_check(imported == 34, "All 34 mono 48 kHz assets imported without loops")
	_ticks(20)
	_check(events.is_empty(), "Normal flight stays quiet")
	jet.limiter_off = true
	_ticks(60)
	_check(events.is_empty(), "So does the limiter button without a sharp turn")
	jet.limiter_off = false
	jet.aoa = 1.0
	_ticks(1)
	_check(events == ["over_stress"] and pulses.size() == 1, "A violent turn speaks and pulses immediately")
	_check(unit._speech.stream.resource_path.ends_with("/over_stress.wav") and unit._tone.stream.resource_path.ends_with("/stress_double.wav"), "Correct voice and pulse tone")
	_ticks(14)
	_check(pulses.size() == 2 and pulses[0].y > pulses[1].y, "Second pulse is lighter")
	_ticks(280)
	_check(events.size() == 1 and pulses.size() == 2, "A long one gives one call, two pulses")
	jet.aoa = 0.0
	_ticks(1)
	jet.aoa = 1.0
	_ticks(1)
	_check(events.size() == 2, "The next one is called again")
	jet.aoa = 0.0
	_ticks(1)
	jet.aoa = 1.0
	_ticks(1)
	_check(events.size() == 2, "Wobbling does not repeat it")
	jet.inbound = true
	_ticks(1)
	_check(events.back() == "missile_inbound", "Inbound preempts over stress")
	_check(unit._speech.stream.resource_path.ends_with("/missile_inbound.wav"), "  in full the first time")
	_ticks(60)
	_check(events.size() == 3, "An overlapping salvo does not retrigger speech")
	jet.position.y = 110.0
	jet.velocity = Vector3(0, -80, -300)
	_ticks(7)
	_check(events.back() == "pull_up", "Pull up preempts missile voice")
	jet.inbound = false
	jet.aoa = 0.0
	jet.gear_down = true
	_fresh()
	jet.position.y = 110.0
	_ticks(15)
	_check(events.is_empty(), "Normal approach suppresses pull up")
	jet.velocity = Vector3(0, 0, -300)
	jet.position.y = 60.0
	_ticks(7)
	jet.gear_down = false
	_ticks(300)
	_check(events.is_empty() and not unit.pull_up, "Neither does a low pass over flat ground call for anything")
	jet.velocity = Vector3(0, -30, -300)
	_ticks(7)
	_check(events == ["pull_up"] and unit.pull_up, "Sinking toward the ground does")
	jet.velocity = Vector3(0, 30, -300)
	_ticks(7)
	_check(not unit.pull_up, "  until the jet climbs")
	_fresh()
	jet.position.y = 1200.0
	_ticks(7)
	jet.position.y = 140.0
	jet.velocity = Vector3(0, 0, -300)
	_ticks(14)
	_check(events == ["altitude"], "Coming down from high above calls the altitude once")
	_fresh()
	jet.position.y = 600.0
	jet.velocity = Vector3(0, -20, -300)
	jet.battle.terrain.height = 500.0
	_ticks(7)
	_check(events == ["terrain"] and unit.terrain, "High ground ahead is terrain")
	jet.battle.terrain.height = 0.0
	jet.position.y = 1200.0
	_fresh()
	var hunter := MockHunter.new()
	jet.battle.hunters.append(hunter)
	hunter.targeting.tracked = jet
	_ticks(5)
	_check(events.is_empty(), "A hunter without a lock is not announced")
	hunter.targeting.lock_strength = 1.0
	_ticks(200)
	_check(events == ["radar_lock"] and unit._tone.stream.resource_path.ends_with("/lock_chirp.wav"), "One with a lock is, once")
	jet.battle.hunters.clear()
	hunter.free()
	_fresh()
	jet.inbound = true
	jet.flare_cooldown = 0.0
	_ticks(200)
	_check(events == ["missile_inbound", "countermeasures"], "A missile that stays calls for flares")
	_ticks(60)
	_check(events.back() == "missile_inbound" and unit._speech.stream.resource_path.ends_with("/missile.wav"), "  and is then called Missile for short")
	jet.flare_cooldown = 1.0
	jet.inbound = false
	_fresh()
	jet.health = 45.0
	jet.inbound = true
	_ticks(90)
	_check(events == ["missile_inbound", "damage"], "Damage waits for a more urgent call to end")
	jet.health = 100.0
	jet.inbound = false
	_fresh()
	jet._stall_speed = 44.0
	jet.speed = 85.0
	_ticks(5)
	_check(events.is_empty() and not unit.low_speed, "What is slow for a fighter is not for an A-10C")
	jet._stall_speed = 88.0
	jet.speed = 88.0 * 1.11
	_ticks(5)
	_check(events.is_empty(), "Low speed is silent 11% above the stall")
	jet.speed = 88.0 * 1.09
	_ticks(1)
	_check(events == ["low_speed"], "  and called 9% above it")
	for loss: float in [20.0, 90.0]:
		jet.speed = 200.0
		_fresh()
		while events.is_empty() and jet.speed > 88.0:
			jet.speed -= loss / 60.0
			_ticks(1)
		var left := (jet.speed - 88.0) / loss
		_check(events == ["low_speed"] and (absf(left - 1.5) < 0.1 if loss < 30.0 else absf(jet.speed - 132.0) < 2.0), "Losing %d m/s each second, it comes %.1f s before the stall" % [loss, left])
	jet.speed = 85.0
	_fresh()
	_ticks(1)
	jet.stalling = true
	_ticks(1)
	_check(events == ["low_speed", "stall"], "Low speed and the actual stall are distinct")
	jet.stalling = false
	jet.speed = 270.0
	_fresh()
	jet.pilot = RefCounted.new()
	jet.aoa = 1.0
	_ticks(5)
	jet.pilot = null
	jet.autopilot = RefCounted.new()
	_ticks(5)
	jet.autopilot = null
	jet.run = RefCounted.new()
	_ticks(5)
	jet.run = null
	jet.dead = true
	_ticks(5)
	jet.dead = false
	hud.visible = false
	_ticks(5)
	_check(events.is_empty(), "AI, cutscene, ground roll, death and hidden HUD suppressed")
	hud.visible = true
	jet.aoa = 0.0
	jet.health = 22.0
	_ticks(10)
	_check(events == ["critical_damage"], "Damage skips directly to critical")
	jet.health = 100.0
	_ticks(180)
	jet.health = 45.0
	_ticks(1)
	_check(events.back() == "damage", "Repair re-arms health threshold")
	jet.health = 100.0
	_fresh()
	jet.aoa = 1.0
	_ticks(1)
	paused = true
	paused = false
	_ticks(20)
	_check(pulses.size() == 1 and events.size() == 1, "Pause cancels delayed rumble without replay")
	jet.aoa = 0.0
	_fresh()
	unit.vibration_gain = 0.0
	unit.post("gear_locked")
	_ticks(30)
	_check(events == ["gear_locked"] and pulses.is_empty(), "Event input works with rumble muted")
	unit.vibration_gain = 1.0
	unit.voice_gain = 0.0
	unit.tone_gain = 0.0
	_fresh()
	jet.aoa = 1.0
	_ticks(30)
	_check(pulses.size() == 2 and not unit._speech.playing and not unit._tone.playing, "Haptics work independently of audio")
	jet.aoa = 0.0
	_fresh()
	hud.area_time = 15.0
	jet.out_of_bounds = true
	_ticks(3)
	_check(events == ["turn_back"], "Boundary and countdown coalesce")
	hud.area_time = INF
	jet.out_of_bounds = false
	_fresh()
	jet.special_selected = true
	jet.special.refusal = "NO LOCK"
	_ticks(180)
	_check(events == ["no_lock"], "Sustained refusal speaks once")
	_fresh()
	jet.special_selected = false
	jet.launcher.ammo = 6
	_ticks(1)
	jet.launcher.ammo = 0
	_ticks(90)
	_check(events == ["missiles_low"], "No false permanent missile depletion")
	jet.launcher.ammo = 120
	jet.gun.ammo = 0
	_ticks(1)
	_check(events.back() == "gun_empty", "Last round announces gun empty")
	_fresh()
	jet.gun.ammo = 500
	jet.inbound = true
	jet.aoa = 1.0
	_ticks(1)
	_check(events == ["missile_inbound"], "Simultaneous launch warning has priority")
	_ticks(82)
	_check(events == ["missile_inbound", "over_stress"], "A turn that lasts is called in the first quiet gap")
	_fresh()
	_ticks(1)
	jet.aoa = 0.0
	_ticks(100)
	_check(events == ["missile_inbound"], "One that is over is never called late")
	_fresh()
	jet.inbound = false
	jet.aoa = 1.0
	_ticks(1)
	jet.stalling = true
	jet.aoa = 0.0
	_ticks(20)
	_check(events == ["over_stress", "stall"] and pulses.size() == 4, "A stall cuts in and cancels the second pulse")
	_fresh()
	jet.stalling = false
	jet.too_high = true
	_ticks(421)
	_check(events == ["ceiling", "ceiling"], "Persistent ceiling warning repeats only on cooldown")
	_fresh()
	jet.too_high = false
	jet.aoa = 1.0
	_ticks(1)
	jet.dead = true
	_ticks(30)
	_check(pulses.size() == 1, "Death cancels remaining haptic pulses")
	jet.battle.terrain.free()
	hud.free()
	# Let the audio mixer release stopped playback objects before exiting.
	await create_timer(0.35, true, false, true).timeout
	print("COCKPIT FEEDBACK checks=", checks, " failures=", failures)
	quit(1 if failures > 0 else 0)
