extends Node
## Run with --headless --fixed-fps 60 res://tests/enemy_ai.tscn.

const PILOT := preload("res://scripts/ai/enemy_pilot.gd")
const FLIGHT := preload("res://scenes/flight/free_flight.tscn")

var world: Node3D
var player: CharacterBody3D
var failures := 0


func _ready() -> void:
	_run.call_deferred()


func _check(label: String, success: bool) -> void:
	if not success:
		failures += 1
	print("PASS " if success else "FAIL ", label)


func _step(frames: int) -> void:
	for frame in frames:
		await get_tree().physics_frame


func _run() -> void:
	Settings.selected_aircraft = "f35a"
	world = FLIGHT.instantiate()
	add_child(world)
	player = world.jet
	await _step(2)
	_check("Solo practice by default", world.enemy == null and get_tree().get_nodes_in_group("targets").size() == 12)
	for level in [PILOT.Difficulty.NOVICE, PILOT.Difficulty.PILOT, PILOT.Difficulty.ACE]:
		await _opening_pass(level)
		await _gun_pass(level)
	for id in ["mig21bis", "f35a"]:
		await _dive(id, PILOT.Difficulty.PILOT)
		await _dive(id, PILOT.Difficulty.ACE)
	await _dive("mig21bis", PILOT.Difficulty.NOVICE)
	await _lost_lock()
	await _defensive_break()
	await _player_attack()
	world.queue_free()
	await _step(2)
	await _deployment()
	print("ENEMY AI RESULT fail=", failures)
	get_tree().quit(1 if failures else 0)


func _spawn(level: int, aircraft: String) -> CharacterBody3D:
	Global.enemy_difficulty = level
	Global.enemy_aircraft = aircraft
	player.respawn()
	player.invulnerable = 0.0
	world._build_enemy()
	return world.enemy


func _clear_fight() -> void:
	if is_instance_valid(world.enemy):
		world.enemy.queue_free()
	for missile in get_tree().get_nodes_in_group("missiles"):
		missile.queue_free()
	await _step(2)


func _opening_pass(level: int) -> void:
	var enemy := _spawn(level, "mig21bis")
	var name_of_level: String = PILOT.Difficulty.keys()[level]
	_check("Player retains camera and registry", Global.registry == player and Global.jet == player and get_viewport().get_camera_3d() == player.camera_rig)
	_check("Independent MiG profile", enemy.aircraft_spec.id == "mig21bis" and enemy._pitch_rate < player._pitch_rate)
	var lock_frame := -1
	var launch_frame := -1
	for frame in 550:
		await _step(1)
		if enemy.targeting.lock_strength == 1.0 and lock_frame < 0:
			lock_frame = frame
		if enemy.launcher.ammo < enemy.launcher.max_ammo:
			launch_frame = frame
			break
	var wait_time := (launch_frame - lock_frame) / 60.0
	var expected: float = [0.0, 4.5, 1.85, 0.4][level]
	_check("%s launch %.2fs after lock" % [name_of_level, wait_time], lock_frame >= 0 and absf(wait_time - expected) < 0.05)
	_check("Warning and real missile", player.missile_inbound() and enemy.targeting.tracked == player)
	# Isolate missile damage from any follow-up gun burst during the merge.
	enemy.gun.set_physics_process(false)
	await _step(155)
	if level == PILOT.Difficulty.NOVICE:
		_check("Late crossing shot misses", not player.missile_inbound() and player.health == player.MAX_HEALTH)
	else:
		_check("Missile damages player once", player.health == player.MAX_HEALTH - 3)
	await _clear_fight()


func _gun_pass(level: int) -> void:
	var enemy := _spawn(level, "f35a")
	player.position = Vector3(0, 1600, 1500)
	enemy.position = player.position + Vector3.BACK * 375.0
	enemy.basis = Basis.IDENTITY
	await _step(100)
	var rounds: int = enemy.gun.MAX_AMMO - enemy.gun.ammo
	var minimum: int = [0, 1, 5, 8][level]
	var maximum: int = [0, 2, 7, 15][level]
	_check("%s fired %d rounds" % [PILOT.Difficulty.keys()[level], rounds], rounds >= minimum and rounds <= maximum)
	_check("Nose-aligned hits damage only the other jet", player.health < player.MAX_HEALTH and enemy.health == enemy.MAX_HEALTH)
	await _clear_fight()


func _dive(id: String, level: int) -> void:
	var enemy := _spawn(level, id)
	player.position = Vector3(0, 330, 1400)
	enemy.position = Vector3(0, 560, 2800)
	enemy.basis = Basis(Vector3.RIGHT, -0.9)
	enemy.speed = 320.0
	enemy.throttle = 0.95
	var before := Global.score
	var climbed := false
	for frame in 200:
		await _step(1)
		if not is_instance_valid(enemy):
			break
		if enemy.velocity.y > 50.0:
			climbed = true
	if level == PILOT.Difficulty.NOVICE:
		_check("Late novice pullout crashes without awarding a kill", not is_instance_valid(enemy) and Global.score == before)
	else:
		_check("%s %s recovers by steering" % [id, PILOT.Difficulty.keys()[level]], is_instance_valid(enemy) and climbed and enemy.invulnerable == 0)
	await _clear_fight()


func _lost_lock() -> void:
	var enemy := _spawn(PILOT.Difficulty.PILOT, "mig21bis")
	player.position = Vector3(0, 1800, 1800)
	enemy.position = player.position + Vector3.BACK * 1600.0
	enemy.basis = Basis.IDENTITY
	await _step(122)
	_check("Pilot waits even with a full lock", enemy.targeting.has_firing_lock() and not player.missile_inbound())
	# Put solid cover across the line of sight before the firing delay expires.
	var wall := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(500, 500, 10)
	collision.shape = box
	wall.add_child(collision)
	wall.position = enemy.position.lerp(player.position, 0.5)
	add_child(wall)
	await _step(70)
	_check("Cover interrupts lock and launch", not enemy.targeting.has_firing_lock() and enemy.launcher.ammo == enemy.launcher.max_ammo)
	wall.queue_free()
	await _step(85)
	_check("Pilot must wait again after reacquiring", enemy.targeting.has_firing_lock() and not player.missile_inbound())
	await _clear_fight()


func _defensive_break() -> void:
	var enemy := _spawn(PILOT.Difficulty.ACE, "f35a")
	player.position = Vector3(0, 1800, 1800)
	enemy.position = player.position + Vector3.FORWARD * 1500.0
	enemy.basis = Basis(Vector3.UP, PI)
	await _step(45)
	Input.action_press("fire_missile")
	await _step(2)
	Input.action_release("fire_missile")
	await _step(8)
	_check("Ace reacts to the player's launch without mirroring input", enemy.pilot.mode == PILOT.Mode.EXTEND and enemy.launcher.ammo == enemy.launcher.max_ammo)
	await _step(75)
	_check("Ace quickly resumes pursuit", enemy.pilot.mode == PILOT.Mode.PURSUE)
	await _clear_fight()


func _player_attack() -> void:
	var enemy := _spawn(PILOT.Difficulty.ACE, "mig21bis_field")
	player.position = Vector3(0, 1800, 1800)
	enemy.position = player.position + Vector3.FORWARD * 1000.0
	enemy.basis = Basis.IDENTITY
	player.set_physics_process(false)
	enemy.set_physics_process(false)
	await _step(55)
	_check("Player can lock field MiG", player.targeting.tracked == enemy and player.targeting.has_firing_lock())
	player.launcher._launch()
	_check("Opponent receives the same warning", enemy.missile_inbound())
	await _step(95)
	_check("Equal missile damage", enemy.health == enemy.MAX_HEALTH - 3)
	var before := Global.score
	for i in 9:
		player.gun._fire()
	await _step(3)
	_check("Gun kill is scored once and clears tracking", not is_instance_valid(enemy) and Global.score == before + 500 and not is_instance_valid(player.targeting.tracked))
	player.set_physics_process(true)
	player.take_damage(player.MAX_HEALTH)
	await _step(215)
	_check("Combat death respawns with fresh hull", not player.dead and player.health == player.MAX_HEALTH)


func _deployment() -> void:
	var menu := preload("res://scenes/ui/main_menu.tscn").instantiate()
	add_child(menu)
	menu._open_hangar()
	await _step(3)
	var options: Array[Node] = menu._hangar_panel.find_children("*", "OptionButton", true, false)
	var skill: OptionButton = options[0]
	var aircraft: OptionButton = options[1]
	skill.item_selected.emit(PILOT.Difficulty.OFF)
	_check("Solo disables opponent aircraft", aircraft.disabled)
	skill.item_selected.emit(PILOT.Difficulty.PILOT)
	aircraft.item_selected.emit(0)
	var id: String = menu._aircraft_list[0].id
	menu.queue_free()
	await _step(2)
	for flight in 2:
		world = FLIGHT.instantiate()
		add_child(world)
		await _step(5)
		_check("Hangar selections survive deployment and restart", world.enemy.pilot.difficulty == PILOT.Difficulty.PILOT and world.enemy.aircraft_spec.id == id)
		world.queue_free()
		await _step(2)
