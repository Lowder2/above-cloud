extends Node
## Plays Endless Warfare by itself, as fast as it can, and writes down how the front moves.
##
##   godot --headless --path . --fixed-fps 20 res://tests/war_watch.tscn -- --map=farmland --war-seed=7 --minutes=20
##
## "--size", "--enemy" and "--air" take the choices of warfare_setup.gd. "--no-air" leaves the jets
## out, and "--follow=3" writes down what the third group does.
## "--flights" writes down what every flight of jets does, who flies it, and the air budgets.

const WORLD := preload("res://scenes/flight/endless_warfare.tscn")

var world: Node3D
var _minutes := 15.0
var _time := 0.0
var _next := 0.0
var _counts := {}
var _follow := -1
var _followed: RefCounted
var _started := Time.get_ticks_msec()


func _ready() -> void:
	Settings.config_path = "user://test_settings.cfg"
	var setup := {}
	for argument in OS.get_cmdline_user_args():
		for key: String in ["size", "enemy", "air"]:
			if argument.begins_with("--%s=" % key):
				setup[key] = argument.get_slice("=", 1)
		if argument.begins_with("--minutes="):
			_minutes = argument.get_slice("=", 1).to_float()
		if argument.begins_with("--follow="):
			_follow = argument.get_slice("=", 1).to_int()
	Settings.warfare_setup = setup
	world = WORLD.instantiate()
	add_child(world)
	get_tree().current_scene = world if world.get_parent() == get_tree().root else get_tree().current_scene
	if "--no-air" in OS.get_cmdline_user_args():
		for side: bool in world.wings:
			world.wings[side].flights.clear()
			world.wings[side].guards_army = false
	world.jet.invulnerable = INF
	world.support.called.connect(func(call): _count("call " + call.kind))
	world.support.closed.connect(func(call, done, _helped): _count(("done " if done else "lost ") + call.kind))
	world.front.sector_captured.connect(func(sector): print("%5.1f min  %s (%s) falls to %s" % [_time / 60.0, sector.title, sector.kind, "the enemy" if sector.is_enemy else "the allies"]))
	world.front.decided.connect(func(won):
		print("%5.1f min  DECIDED  won=%s" % [_time / 60.0, won])
		_finish())
	for sector in world.front.sectors:
		print("%s %s %s at %s links %s" % ["E" if sector.is_enemy else "A", sector.title, sector.kind, sector.at.round(), sector.links.map(func(other): return other.title)])


func _count(what: String) -> void:
	_counts[what] = _counts.get(what, 0) + 1


func _physics_process(delta: float) -> void:
	_time += delta
	world.jet.invulnerable = INF
	if _follow >= 0 and fmod(_time, 10.0) < delta:
		if _followed == null:
			_followed = world.front.groups.filter(func(group): return not group.fixed)[_follow]
		var group := _followed
		print("   %s %s state %d at %s for %s %s along %d of %d, strength %.0f of %.0f against %.0f, pinned %.0f, dug %s" % [group.title, group.kind, group.state, group.place_2d().round(),
			group.sector.title if group.sector else "-", "attack" if group.attacking else "hold", group._along, group._length, group.strength, group.full_strength, group.threat, group.pinned, group.is_dug_in()])
	_next -= delta
	if _next <= 0.0:
		_next = 60.0
		var line := "%5.1f min " % (_time / 60.0)
		for side: bool in [false, true]:
			var groups: Array = world.front.groups.filter(func(group): return group.is_enemy == side and not group.fixed)
			var states := [0, 0, 0]
			for group in groups:
				states[group.state] += 1
			var focus: Dictionary = world.front.commanders[side].focus
			line += " | %s sectors %d groups %d (hold %d march %d fight %d, dug %d) units %d lost %d jets %d supply %d -> %s %s" % [
				"ENEMY" if side else "ALLIED", world.front.sectors_of(side).size(), groups.size(), states[0], states[1], states[2],
				groups.filter(func(group): return group.is_dug_in()).size(),
				world.front.units.filter(func(unit): return unit.is_enemy == side).size(), world.front.losses[side],
				world.wings[side].flying("fighter").size() + world.wings[side].flying("attacker").size() + world.wings[side].flying("bomber").size(),
				world.front.commanders[side].supply, focus[false].title if focus.get(false) else "-", focus[true].title if focus.get(true) else "-"]
		print(line)
		if "--flights" in OS.get_cmdline_user_args(): # What every flight is doing, with its jets in the air and on the ground.
			for side: bool in [false, true]:
				print("          ", "ENEMY " if side else "ALLIED", " budget %.0f taste %.2f " % [world.front.commanders[side].air_supply, world.front.commanders[side].taste], "  ".join(world.wings[side].flights.map(func(flight): return "%s %s %s %.0f s, %d up %d down" % [flight.title, world.SETUP.PILOT.Skill.find_key(flight.skill),
					world.wings[side].State.find_key(flight.state), flight.clock, flight.jets.filter(func(jet): return is_instance_valid(jet) and jet.run == null).size(), flight.jets.filter(func(jet): return is_instance_valid(jet) and jet.run != null).size()])))
	if _time > _minutes * 60.0:
		_finish()


func _finish() -> void:
	set_physics_process(false)
	print("calls ", _counts, "  score ", Global.score)
	print("WATCH END after %.0f s" % ((Time.get_ticks_msec() - _started) * 0.001))
	get_tree().quit()
