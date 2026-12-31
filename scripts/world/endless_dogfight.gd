extends "res://scripts/world/flight_world.gd"
## Dogfight sandbox. Each defeated squadron brings in another MiG-21bis wave.

const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const ENEMY_AIRCRAFT := "mig21bis"
const ALLIED_AIRCRAFT := "f35a"
const WAVE_BREAK := 3.5
const SERVICE_INTERVAL := 20
const INGRESS_DISTANCE := 3100.0
const FORMATION_WIDTH := 5

var round_number := 0
var enemies_remaining := 0
var wingman: CharacterBody3D
var _next_wave_in := 0.0


func _start_mode() -> void:
	enemy_lost.connect(_on_bandit_lost)
	_spawn_wave()


func _physics_process(delta: float) -> void:
	if enemies_remaining > 0 or jet.dead:
		return
	_next_wave_in -= delta
	if _next_wave_in <= 0.0:
		_spawn_wave()


func _wave_roster(wave: int) -> Array[int]:
	var count := 4 + floori((wave - 1) / 5.0)
	# Introduce Pilot in round 11 and Ace in round 31, keeping lower tiers in the mix.
	var experienced_share := clampf((wave - 10) * 0.01, 0.0, 0.90)
	var ace_share := clampf((wave - 30) * 0.006, 0.0, 0.70)
	var experienced_count := ceili(count * experienced_share)
	var ace_count := ceili(count * ace_share)
	var roster: Array[int] = []
	for i in count:
		if i < ace_count:
			roster.append(PILOT.Difficulty.ACE)
		elif i < experienced_count:
			roster.append(PILOT.Difficulty.PILOT)
		else:
			roster.append(PILOT.Difficulty.NOVICE)
	return roster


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
	if not is_instance_valid(wingman):
		# Bring a replacement in alongside the player only between waves.
		var flank := (origin + forward * 450.0 - wing * 260.0).limit_length(jet.WORLD_RADIUS - 500.0)
		var floor_y: float = terrain.sample_height(flank.x, flank.y) + 360.0
		var height := clampf(player_position.y + 60.0, floor_y, jet.CEILING - 450.0)
		var start := Vector3(flank.x, height, flank.y)
		var heading := Vector3(center.x - flank.x, 0.0, center.y - flank.y)
		wingman = _spawn_ally(PILOT.Difficulty.PILOT, ALLIED_AIRCRAFT, Transform3D(Basis.looking_at(heading), start))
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
		var bandit := _spawn_enemy(roster[slot], ENEMY_AIRCRAFT, pose)
		if slot == 0:
			lead = bandit

	jet.targeting.track(lead)
	_update_round_status()
	hud.show_message("ROUND %d\n%d MiG-21s INBOUND" % [round_number, enemies_remaining], 3.0)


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
		if is_instance_valid(wingman) and not wingman.dead:
			wingman.repair_and_rearm()
		message += "\nHULL REPAIRED  //  AMMO REPLENISHED"
	hud.show_message(message, WAVE_BREAK)


func _update_round_status() -> void:
	hud.objective_status = "ROUND %d   HOSTILES %d" % [round_number, enemies_remaining]
