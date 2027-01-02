extends Node
## Shared radar tracking and seeker lock. Only the player hears the lock tone.

signal target_changed(target: Node3D)
signal lock_acquired(target: Node3D)
signal lock_lost()

@export var jet: Node3D
@export var max_range := 2500.0
@export var cone_degrees := 20.0
@export var lock_time := 0.65

## Share of the usual time an AI jet needs to lock the player and launch.
const PLAYER_LOCK_TIME := 0.7
# Large battles pick from a random sample of this many contacts.
const MAX_CANDIDATES := 48
## Pilots pick their opponents within this range, however far the radar of the player reaches.
const AI_RADAR := 10000.0
## Contacts up to here are chosen mostly by where the nose points, and farther ones by distance.
const NEARBY := 6800.0
## In a war there are far too many units on the ground to pick the distant ones for the player.
const MASSED_RANGE := 5000.0

var tracked: Node3D = null
var persist_range := NEARBY # How far a target is held. The stage sets it.
var lock_strength := 0.0

var _scan_timer := 0.0
var _beep_timer := 0.0
var _locked := false
var _ready_heard := false # The player has been told of this lock.
var _tone: AudioStreamPlayer
var _ready_tone: AudioStreamPlayer


func _ready() -> void:
	if jet == null:
		jet = get_parent() as Node3D
	persist_range = minf(jet.stage.radar_range, AI_RADAR) if jet.pilot else jet.stage.radar_range
	if jet.pilot:
		return
	_tone = AudioStreamPlayer.new()
	_tone.bus = &"SFX"
	_tone.stream = AudioBank.stream("cockpit/tones/seeker_tick")
	_tone.volume_db = -5.0
	_tone.max_polyphony = 2 # A tick lasts longer than the gap between two.
	add_child(_tone)
	_ready_tone = AudioStreamPlayer.new()
	_ready_tone.bus = &"SFX"
	_ready_tone.stream = AudioBank.stream("cockpit/tones/seeker_ready")
	_ready_tone.volume_db = -2.0
	add_child(_ready_tone)


func _physics_process(delta: float) -> void:
	if jet == null or jet.dead:
		if tracked != null:
			_clear()
		return

	# Tracking persists outside the seeker cone. AI can switch away from a
	# protected respawn or a contact it has lost behind terrain.
	if tracked != null:
		if not is_instance_valid(tracked) or tracked.get("alive") == false or tracked.is_queued_for_deletion():
			if jet.pilot:
				_clear()
			else:
				_replace_destroyed_contact()
		elif jet.pilot and tracked.invulnerable > 0.0:
			_clear()
		elif tracked.global_position.distance_to(jet.global_position) > persist_range:
			_clear()
		elif jet.pilot and not jet.pilot.may_fight(jet, tracked):
			_clear()

	_scan_timer -= delta
	if _scan_timer <= 0.0:
		_scan_timer = 0.18
		if tracked == null:
			var found := _find_target()
			if found:
				track(found)

	if tracked == null:
		lock_strength = 0.0
		_locked = false
		return

	# Missile lock builds only while the tracked target is inside the seeker cone.
	var in_seeker := _is_valid_target(tracked, cone_degrees * 1.4, max_range)
	if in_seeker:
		lock_strength = minf(lock_strength + delta / (lock_time * lock_pace()), 1.0)
		if not jet.pilot and not jet.special_selected:
			beep(lock_strength, delta)
		if lock_strength >= 1.0 and not _locked:
			_locked = true
			lock_acquired.emit(tracked)
	else:
		lock_strength = maxf(lock_strength - delta * 1.2, 0.0)
		if _locked and lock_strength < 1.0:
			_locked = false


## The ticks of a lock that builds up from 0 to 1, and the tone that confirms it. Also used by the
## special weapon.
func beep(level: float, delta: float) -> void:
	_beep_timer -= delta
	if level < 1.0:
		_ready_heard = false
	elif not _ready_heard:
		_ready_heard = true
		_beep_timer = 0.6
		_ready_tone.play()
	if _beep_timer <= 0.0:
		_beep_timer = 0.1 if level < 1.0 else 0.34
		_tone.pitch_scale = 0.8 + level * 0.9
		_tone.play()


func lock_pace() -> float:
	return PLAYER_LOCK_TIME if jet.pilot and tracked == jet.battle.player else 1.0


func has_firing_lock() -> bool:
	return _locked and is_instance_valid(tracked) and _is_valid_target(tracked, cone_degrees * 1.4, max_range)


func _find_target() -> Node3D:
	if jet.pilot:
		if not jet.pilot.looks_for_targets():
			return null
		if jet.pilot.order != jet.pilot.Order.FREE:
			return _find_ordered_target()
		var own: Node3D = jet.pilot.own_target(jet)
		return own if own else _find_ai_target()
	var best: Node3D = null
	var best_score := -1.0
	var forward := -jet.global_basis.z
	for node in get_tree().get_nodes_in_group(jet.target_group):
		if not is_instance_valid(node) or not _is_valid_target(node, cone_degrees, max_range):
			continue
		var to_target: Vector3 = node.global_position - jet.global_position
		var score := forward.dot(to_target.normalized()) - to_target.length() / max_range * 0.35
		if node.is_aircraft:
			score += 1.0
		if score > best_score:
			best_score = score
			best = node
	return best


## The ordered target, or the hostile jet nearest to the unit being escorted.
func _find_ordered_target() -> Node3D:
	if not is_instance_valid(jet.pilot.subject):
		return null
	var subject: Node3D = jet.pilot.subject
	var contacts: Array = [subject] if jet.pilot.order == jet.pilot.Order.ATTACK else get_tree().get_nodes_in_group(jet.target_group)
	var best: Node3D
	var closest := INF
	for node in contacts:
		# Pilots only fight surface units they were told to attack.
		if not node.is_aircraft and node != subject:
			continue
		if node.dead or node.invulnerable > 0.0 or (node.is_aircraft and node.run) or not jet.pilot.may_fight(jet, node):
			continue
		if node == jet.battle.player and not jet.battle.can_hunt_player(jet):
			continue
		var distance: float = node.global_position.distance_to(subject.global_position)
		if distance < closest and _is_valid_target(node, 180.0, persist_range):
			best = node
			closest = distance
	return best


func _find_ai_target() -> CharacterBody3D:
	# Roll once on acquisition. Keep the contact through turns and seeker lock loss.
	var player: CharacterBody3D
	var contacts: Array[CharacterBody3D] = []
	var weights := PackedFloat32Array()
	var total_weight := 0.0
	var position: Vector3 = jet.global_position
	var nodes := get_tree().get_nodes_in_group(jet.target_group)
	if nodes.size() > MAX_CANDIDATES: # Most may be units on the ground.
		nodes = nodes.filter(func(node): return node.is_aircraft)
	var sampled := nodes.size() > MAX_CANDIDATES
	for i in mini(nodes.size(), MAX_CANDIDATES):
		var node: Node = nodes.pick_random() if sampled else nodes[i]
		if not node.is_aircraft or not node.pilot or node.dead or node.run or node.invulnerable > 0.0:
			continue
		var distance: float = position.distance_to(node.global_position)
		if distance > persist_range:
			continue
		# Half the distance gives twice the odds.
		var weight := 1.0 / maxf(1.0, distance)
		contacts.append(node)
		weights.append(weight)
		total_weight += weight

	# The player is always considered, however large the allied side is.
	# Enemies without a place among the player's hunters ignore the player.
	if jet.is_enemy and jet.battle.can_hunt_player(jet):
		player = get_tree().get_first_node_in_group("player_jet")
		if player != null and (player.invulnerable > 0.0 or player.run or not _is_valid_target(player, 180.0, persist_range)):
			player = null
	# Check sight lines only for the pick. Redraw when terrain hides it.
	var choice: CharacterBody3D
	while choice == null and total_weight > 0.0 and not contacts.is_empty():
		var roll := randf() * total_weight
		var index := 0
		while index < contacts.size() - 1 and roll >= weights[index]:
			roll -= weights[index]
			index += 1
		if _is_valid_target(contacts[index], 180.0, persist_range):
			choice = contacts[index]
		else:
			total_weight -= weights[index]
			contacts.remove_at(index)
			weights.remove_at(index)
	# Decide between the player and the allied flight independently of its size.
	if player != null and (choice == null or randf() >= jet.pilot.ally_priority):
		return player
	return choice


func _is_valid_target(node: Node3D, cone: float, range_m: float) -> bool:
	if node.get("alive") == false or node.is_queued_for_deletion():
		return false
	var to_target: Vector3 = node.global_position - jet.global_position
	var distance := to_target.length()
	if distance > range_m:
		return false
	if cone < 180.0 and (-jet.global_basis.z).angle_to(to_target.normalized()) > deg_to_rad(cone):
		return false
	return has_line_of_sight(node)


func has_line_of_sight(node: Node3D) -> bool:
	# Distant pairs above every summit have nothing between them.
	if not jet.detailed and minf(jet.global_position.y, node.global_position.y) > jet.battle.summit:
		return true
	var space: PhysicsDirectSpaceState3D = jet.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(jet.global_position, node.global_position, jet.weapon_mask, [jet.get_rid(), node.get_rid()])
	return space.intersect_ray(query).is_empty()


func select_target_in_view() -> Node3D:
	if jet == null or jet.dead:
		return null
	var chosen := _best_radar_contact()
	# If the best contact is already selected, switch to the next best one.
	if chosen != null and chosen == tracked:
		chosen = _best_radar_contact(tracked)
	if chosen != null:
		track(chosen)
		AudioBank.play_ui("click", 0.04, -6.0)
	return tracked


func on_contact_destroyed(contact: Node3D) -> void:
	if contact != tracked:
		return
	if jet.pilot:
		_clear()
		_scan_timer = 0.0
	else:
		_replace_destroyed_contact()


func _replace_destroyed_contact() -> void:
	lock_lost.emit()
	var was_aircraft: Variant = tracked.is_aircraft if is_instance_valid(tracked) else null
	# Radar selection can move to another contact outside the seeker cone.
	track(_best_radar_contact(null, was_aircraft) if not jet.dead else null)


## "aircraft" prefers jets or units on the ground, whichever the last target was.
func _best_radar_contact(excluded: Node3D = null, aircraft: Variant = null) -> Node3D:
	var best: Node3D = null
	var best_score := -INF
	var forward := -jet.global_basis.z
	for node in get_tree().get_nodes_in_group(jet.target_group):
		if node == excluded or not is_instance_valid(node) or node.get("alive") == false or node.is_queued_for_deletion():
			continue
		var to_target: Vector3 = node.global_position - jet.global_position
		var distance := to_target.length()
		if distance > persist_range or (distance > MASSED_RANGE and node.get("massed") == true):
			continue
		var alignment := forward.dot(to_target.normalized())
		# Strongly favor whatever the nose is currently pointing at.
		var score := alignment - minf(distance / NEARBY, 1.0) * 0.2 - maxf(distance - NEARBY, 0.0) / persist_range
		if aircraft != null and node.is_aircraft != aircraft:
			score -= 1.0
		if score > best_score:
			best_score = score
			best = node
	return best


func track(contact: Node3D) -> void:
	if contact != null and not contact.is_in_group(jet.target_group):
		return
	if jet.is_enemy:
		jet.battle.update_hunter(jet, contact)
	tracked = contact
	lock_strength = 0.0
	_locked = false
	_beep_timer = 0.0
	target_changed.emit(tracked)


func _clear() -> void:
	if tracked != null:
		lock_lost.emit()
	track(null)
