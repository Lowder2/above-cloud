extends "res://scripts/world/flight_world.gd"
## Each defeated squadron brings in the next configured wave.

const SETUP := preload("res://scripts/world/endless_setup.gd")
const WAVE_BREAK := 3.5
const SERVICE_INTERVAL := 20
const INGRESS_DISTANCE := 3100.0
const ARRIVALS_PER_TICK := 24 # Spread large waves out so they do not stall a frame.
# Distance from the player to each squad's leader.
const ENEMY_RANGE := Vector2(2600.0, 4200.0)
const ALLY_RANGE := Vector2(450.0, 1400.0)

var round_number := 0
var enemies_remaining := 0
var allies: Array[CharacterBody3D] = []
var _setup: Dictionary
var _allied_slots: Array[Dictionary]
var _next_wave_in := 0.0
var _arrivals: Array[Callable] = []


func _start_mode() -> void:
	_setup = SETUP.normalize(Settings.endless_setup)
	_allied_slots = SETUP.roster(_setup.allies)
	allies.resize(_allied_slots.size())
	enemy_lost.connect(_on_bandit_lost)
	_spawn_wave()


func _physics_process(delta: float) -> void:
	for i in mini(_arrivals.size(), ARRIVALS_PER_TICK):
		_arrivals.pop_front().call()
	if enemies_remaining > 0 or jet.dead:
		return
	_next_wave_in -= delta
	if _next_wave_in <= 0.0:
		_spawn_wave()


func _wave_roster(wave: int) -> Array[Dictionary]:
	var extra := floori((wave - 1) / 5.0) if _setup.grow else 0
	return SETUP.roster(_setup.enemies, extra, wave)


func _reinforce_allies(origin: Vector2, forward: Vector2, center: Vector2) -> void:
	# Survivors fly on. Replacements arrive together in fresh squads.
	var missing: Array[int] = []
	for i in allies.size():
		if not is_instance_valid(allies[i]) or allies[i].dead:
			missing.append(i)
	var ahead := Vector3(center.x, jet.global_position.y, center.y)
	var poses := _squad_poses(missing.size(), origin, forward, PI, ALLY_RANGE, ahead)
	for i in missing.size():
		var slot := _allied_slots[missing[i]]
		_arrive(func(): allies[missing[i]] = _spawn_ally(slot.level, slot.aircraft, poses[i]), i)


func _arrive(spawn: Callable, index: int) -> void:
	if index < ARRIVALS_PER_TICK:
		spawn.call()
	else:
		_arrivals.append(spawn)


func _spawn_wave() -> void:
	round_number += 1
	var roster := _wave_roster(round_number)
	roster.shuffle()
	enemies_remaining = roster.size()

	var player_position := jet.global_position
	var origin := Vector2(player_position.x, player_position.z)
	var forward := Vector2(-jet.global_basis.z.x, -jet.global_basis.z.z).normalized()
	if forward.is_zero_approx():
		forward = Vector2.UP
	# When the player is heading out of bounds, bring the squadron in from over the map.
	var ingress_limit := stage.radius - 2050.0
	if (origin + forward * INGRESS_DISTANCE).length() > ingress_limit:
		forward = -origin.normalized()
	var center := (origin + forward * INGRESS_DISTANCE).limit_length(ingress_limit)
	_reinforce_allies(origin, forward, center)
	var poses := _squad_poses(roster.size(), origin, forward, deg_to_rad(60.0), ENEMY_RANGE, player_position)
	for i in roster.size():
		_arrive(_spawn_enemy.bind(roster[i].level, roster[i].aircraft, poses[i]), i)
	jet.targeting.track(get_tree().get_first_node_in_group("targets"))
	_update_round_status()
	var contact := "HOSTILE" if enemies_remaining == 1 else "HOSTILES"
	hud.show_message("ROUND %d\n%d %s INBOUND" % [round_number, enemies_remaining, contact], 3.0)


func _on_bandit_lost(_bandit: CharacterBody3D, shot_down: bool) -> void:
	enemies_remaining -= 1
	_update_round_status()
	if enemies_remaining > 0:
		hud.show_message("BANDIT DOWN  +500" if shot_down else "BANDIT CRASHED", 1.5)
		return

	_next_wave_in = WAVE_BREAK
	var message := "ROUND %d CLEARED" % round_number
	if round_number % SERVICE_INTERVAL == 0 and not jet.dead:
		jet.repair_and_rearm()
		for ally in allies:
			if is_instance_valid(ally) and not ally.dead:
				ally.repair_and_rearm()
		message += "\nHULL REPAIRED  //  AMMO REPLENISHED"
	hud.show_message(message, WAVE_BREAK)


func _update_round_status() -> void:
	hud.objective_status = "ROUND %d   HOSTILES %d" % [round_number, enemies_remaining]
