extends Node
## Run with --headless --fixed-fps 60 res://tests/large_battle.tscn.
## Add -- --part=skies or --part=waves to run one half.
## Covers battles beyond AirBattle.DETAILED jets, where most aircraft are simulated in bulk.

const SETUP := preload("res://scripts/world/endless_setup.gd")
const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const DOGFIGHT := "res://scenes/flight/endless_dogfight.tscn"

var world: Node3D
var player: CharacterBody3D
var battle: Node3D
var failures := 0


func _ready() -> void:
	_run.call_deferred()


func _check(label: String, success: bool) -> void:
	if not success:
		failures += 1
	print("PASS " if success else "FAIL ", label)


func _wants(part: String) -> bool:
	var args := OS.get_cmdline_user_args()
	return args.is_empty() or args.has("--part=" + part)


func _step(frames: int) -> void:
	for frame in frames:
		await get_tree().physics_frame


func _deploy(allies: int, enemies: int) -> void:
	Settings.endless_setup = SETUP.normalize({"grow": false,
		"allies": [{"count": allies, "aircraft": "f35a", "skill": "PILOT"}] if allies else [],
		"enemies": [{"count": enemies, "aircraft": "mig21bis", "skill": "PILOT"}]})
	get_tree().change_scene_to_file(DOGFIGHT)
	await get_tree().scene_changed
	world = get_tree().current_scene
	player = world.jet
	battle = world.battle
	player.health = 1000000


func _run() -> void:
	seed(4242)
	Settings.selected_aircraft = "f35a" # The saved choice would change the fights.
	Settings.battlegrounds.endless = {} # The island stage of the campaign, where a fight starts at once.
	get_tree().current_scene = null
	if _wants("skies"):
		await _small_battle()
		await _thousand_jets()
		await _swapping()
		await _lost_in_line()
		await _far_combat()
	if _wants("waves"):
		await _wave_change()
	print("LARGE BATTLE RESULT fail=", failures)
	get_tree().quit(1 if failures else 0)


func _small_battle() -> void:
	await _deploy(12, 12)
	await _step(30)
	_check("Battles of 24 AI jets stay fully detailed", not battle.is_large() and battle.jets.size() == 24 and battle.jets.all(func(jet): return jet.detailed and jet.model != null))


func _thousand_jets() -> void:
	await _deploy(500, 500)
	await _step(45)
	_check("1000 AI jets take off", battle.jets.size() == 1000 and world._arrivals.is_empty() and get_tree().get_nodes_in_group("targets").size() == 500)
	_check("Only the nearest keep a full model", battle.near.size() <= battle.DETAILED + battle.DETAIL_SLACK and battle.near.size() + battle.far.size() == 1000)
	var before := {}
	for jet: CharacterBody3D in battle.far:
		before[jet] = jet.current_position()
	await _step(60)
	var flew := true
	var thinking := true
	for jet: CharacterBody3D in battle.far:
		flew = flew and (not before.has(jet) or jet.current_position().distance_to(before[jet]) > 60.0)
		thinking = thinking and battle.now - jet.far_time < 0.15 and jet.pilot.mode != PILOT.Mode.SEARCH
	_check("Every distant jet flies under its own pilot", flew and thinking)
	var worst := 0.0
	for i in 200:
		var jet: CharacterBody3D = battle.far.pick_random()
		var drawn: Vector3 = jet.current_position()
		var delta: float = battle.now - jet.far_time
		jet.far_time = battle.now
		jet.far_step(delta)
		if is_instance_valid(jet) and not jet.dead:
			worst = maxf(worst, drawn.distance_to(jet.current_position()))
	_check("Steps continue exactly from the drawn position", worst < 0.01)
	var pursuers: Array = battle.jets.filter(func(jet): return jet.targeting.tracked == player)
	_check("Only a limited group hunts the player", not pursuers.is_empty() and pursuers.size() <= battle.PLAYER_HUNTERS)


func _swapping() -> void:
	var jet: CharacterBody3D = battle.far.filter(func(node): return node.is_enemy)[0]
	var id: String = jet.aircraft_spec.id
	var spot: Vector3 = jet.current_position()
	var speed: float = jet.speed
	battle._swap(jet)
	_check("Approaching jet becomes complete in place", jet.detailed and jet.model != null and jet.model.is_visible_in_tree() and jet.position.distance_to(spot) < 0.01 and jet.speed == speed and jet.far_slot == -1 and battle.near.has(jet))
	var hull: Material = jet.model._painted[0].get_active_material(0)
	_check("Complete jets carry their team's rim light", jet.model._team == 1.0 and hull is ShaderMaterial and jet.model._painted[0].get_instance_shader_parameter("team") == 1.0 and jet.model._spark.visible)
	for i in 300:
		jet.model.update_trails(0.0, 1.0, 1.0, 1.0 / 60.0)
	_check("Long wingtip trails keep few samples: %d" % jet.model._trail_samples.size(), jet.model._trail_samples.size() <= 31)
	_check("The player's aircraft keeps its own look", player.model._team < 0.0 and player.model._spark == null and player.model._painted[0].get_active_material(0) is StandardMaterial3D)
	spot = jet.position
	battle._swap(jet)
	_check("Departing jet returns its model for reuse", not jet.detailed and jet.model == null and not battle._models[id].is_empty() and jet.current_position().distance_to(spot) < 0.01 and battle.far.has(jet))
	var spare: Node3D = battle.take_model(id)
	player.add_child(spare)
	spare.set_team(0.0)
	_check("A reused model takes its new team", spare._painted[0].get_instance_shader_parameter("team") == 0.0)
	spare.set_team(-1.0)
	_check("A wreck stops standing out", not spare._spark.visible and spare._painted[0].get_active_material(0) is StandardMaterial3D)
	player.remove_child(spare)
	battle.return_model(id, spare)
	player.targeting.track(jet)
	battle._sort_by_distance()
	await _step(40)
	_check("The player's target is always complete", not is_instance_valid(jet) or jet.detailed)


## A jet lost while it waits for its full model leaves the queue with it.
func _lost_in_line() -> void:
	var lost: CharacterBody3D = battle.far[0]
	battle._swaps.append(lost)
	lost.free()
	_check("A lost jet gives up its place in line", battle._swaps.all(func(jet): return is_instance_valid(jet)))
	await _step(3)


func _far_combat() -> void:
	var shooter: CharacterBody3D = battle.far.filter(func(node): return not node.is_enemy)[0]
	var victim: CharacterBody3D = battle.far.filter(func(node): return node.is_enemy)[0]
	victim.health = victim.max_health
	for old in victim.inbound.keys():
		old.target = null
	battle.launch(shooter.global_transform, 500.0, victim)
	var missile: RefCounted = battle._missiles.back()
	_check("Distant missiles warn their target", victim.missile_inbound())
	missile.position = victim.aim_point() - missile.direction * missile.speed * 0.05
	var alive: bool = battle._step_missile(missile, 0.05)
	_check("Distant missiles use the same damage", not alive and victim.health == victim.max_health - 3)
	missile.target = null
	battle._missiles.erase(missile)
	var score := Global.score
	var remaining: int = world.enemies_remaining
	var slot_owner: int = victim.far_slot
	victim.take_damage(victim.health)
	_check("A distant kill scores once and leaves the battle", Global.score == score + 500 and world.enemies_remaining == remaining - 1 and not battle.jets.has(victim) and slot_owner >= 0 and victim.far_slot == -1)
	await _step(2)
	_check("Destroyed jet is freed", not is_instance_valid(victim))


func _wave_change() -> void:
	# Let 600 jets fight for 25 s, then finish the round.
	await _deploy(300, 300)
	var lost := {"shot": 0, "crashed": 0}
	world.enemy_lost.connect(func(_jet, shot_down): lost["shot" if shot_down else "crashed"] += 1)
	await _step(1500)
	print("INFO after 25 s: shot down ", lost.shot, ", flew into terrain ", lost.crashed, ", allies left ", get_tree().get_nodes_in_group("allies").size(), ", player hits ", 1000000 - player.health)
	_check("Pilots win and lose fights at a distance", lost.shot > 12)
	_check("Pilots rarely hit the ground", lost.crashed * 10 <= lost.shot)
	var round_before: int = world.round_number
	for jet in get_tree().get_nodes_in_group("targets"):
		jet.take_damage(99)
	_check("Clearing the field ends the round", world.enemies_remaining == 0)
	await _step(260)
	_check("The next wave refills both sides", world.round_number == round_before + 1 and get_tree().get_nodes_in_group("targets").size() > 280 and get_tree().get_nodes_in_group("allies").size() > 280)
	var listed: Array = battle.jets
	_check("No destroyed jets linger", listed.all(func(jet): return is_instance_valid(jet) and not jet.dead) and battle.near.size() + battle.far.size() == listed.size())
