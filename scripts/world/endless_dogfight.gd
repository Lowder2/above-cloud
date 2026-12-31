extends "res://scripts/world/flight_world.gd"
## Each defeated squadron brings in the next configured wave.

const SETUP := preload("res://scripts/world/endless_setup.gd")
const WAVE_BREAK := 3.5
const SERVICE_INTERVAL := 20
const INGRESS_DISTANCE := 3100.0
const FORMATION_WIDTH := 5

var round_number := 0
var enemies_remaining := 0
var allies: Array[CharacterBody3D] = []
var _setup: Dictionary
var _allied_slots: Array[Dictionary]
var _next_wave_in := 0.0


func _start_mode() -> void:
	_setup = SETUP.normalize(Settings.endless_setup)
	_allied_slots = SETUP.roster(_setup.allies)
	allies.resize(_allied_slots.size())
	enemy_lost.connect(_on_bandit_lost)
	_spawn_wave()


func _physics_process(delta: float) -> void:
	if enemies_remaining > 0 or jet.dead:
		return
	_next_wave_in -= delta
	if _next_wave_in <= 0.0:
		_spawn_wave()


func _wave_roster(wave: int) -> Array[Dictionary]:
	var extra := floori((wave - 1) / 5.0) if _setup.grow else 0
	return SETUP.roster(_setup.enemies, extra, wave)


func _reinforce_allies(origin: Vector2, forward: Vector2, center: Vector2) -> void:
	# Keep survivors in their original slots. Form up in pairs on opposite flanks.
	var anchor := (origin + forward * 450.0).limit_length(jet.WORLD_RADIUS - 1250.0)
	for i in allies.size():
		if is_instance_valid(allies[i]) and not allies[i].dead:
			continue
		var side := -1 if i % 2 == 0 else 1
		var pair := floori(i / 2.0)
		var offset := forward.orthogonal() * side * (260.0 + (pair % 3) * 210.0)
		var point := anchor + offset - forward * (floori(pair / 3.0) * 260.0)
		var floor_y: float = terrain.sample_height(point.x, point.y) + 360.0
		var height := clampf(jet.global_position.y + 60.0, floor_y, jet.CEILING - 450.0)
		var start := Vector3(point.x, height, point.y)
		var heading := Vector3(center.x - point.x, 0.0, center.y - point.y)
		var slot := _allied_slots[i]
		allies[i] = _spawn_ally(slot.level, slot.aircraft, Transform3D(Basis.looking_at(heading), start))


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
	var ingress_limit: float = jet.WORLD_RADIUS - 2050.0
	if (origin + forward * INGRESS_DISTANCE).length() > ingress_limit:
		forward = -origin.normalized()
	var center := (origin + forward * INGRESS_DISTANCE).limit_length(ingress_limit)
	var wing := forward.orthogonal()
	_reinforce_allies(origin, forward, center)
	var rows := ceili(roster.size() / float(FORMATION_WIDTH))
	var row_spacing := minf(360.0, 1150.0 / maxi(rows - 1, 1))
	var lead: CharacterBody3D
	for slot in roster.size():
		# Each row is a shallow V. Reserve space behind the lead as the formation grows.
		var column := slot % FORMATION_WIDTH
		var wing_slot := ceili(column * 0.5) * (1 if column % 2 == 0 else -1)
		var row := floori(slot / float(FORMATION_WIDTH))
		var offset := wing * (wing_slot * 210.0) + forward * (row * row_spacing + absf(wing_slot) * 70.0)
		var point := center + offset
		var safe_altitude: float = terrain.sample_height(point.x, point.y) + 360.0
		var altitude := clampf(player_position.y + 140.0 + absf(wing_slot) * 42.0, safe_altitude, jet.CEILING - 450.0)
		var spawn := Vector3(point.x, altitude, point.y)
		var pose := Transform3D(Basis.looking_at(player_position - spawn), spawn)
		var bandit := _spawn_enemy(roster[slot].level, roster[slot].aircraft, pose)
		if slot == 0:
			lead = bandit

	jet.targeting.track(lead)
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
