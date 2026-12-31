extends Node
## Shared radar tracking and seeker lock. Only the player hears the lock tone.

signal target_changed(target: Node3D)
signal lock_acquired(target: Node3D)
signal lock_lost()

@export var jet: Node3D
@export var max_range := 2500.0
@export var persist_range := 6800.0
@export var cone_degrees := 20.0
@export var lock_time := 0.65

var tracked: Node3D = null
var lock_strength := 0.0

var _scan_timer := 0.0
var _beep_timer := 0.0
var _locked := false
var _tone: AudioStreamPlayer


func _ready() -> void:
	if jet == null:
		jet = get_parent() as Node3D
	_tone = AudioStreamPlayer.new()
	_tone.stream = AudioBank.stream("beep")
	_tone.volume_db = -18.0
	add_child(_tone)


func _physics_process(delta: float) -> void:
	if jet == null or jet.dead:
		if tracked != null:
			_clear()
		return

	# Ace Combat target persistence: keep tracking the locked target even if it
	# leaves the nose cone during a dogfight, dropping only when destroyed or
	# out of realistic radar tracking range.
	if tracked != null:
		if not is_instance_valid(tracked) or tracked.get("alive") == false or tracked.is_queued_for_deletion():
			if jet.pilot:
				_clear()
			else:
				_replace_destroyed_contact()
		elif tracked.global_position.distance_to(jet.global_position) > persist_range:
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
		lock_strength = minf(lock_strength + delta / lock_time, 1.0)
		_beep_timer -= delta
		if not jet.pilot and _beep_timer <= 0.0:
			_beep_timer = 0.1 if lock_strength < 1.0 else 0.34
			_tone.pitch_scale = 0.8 + lock_strength * 0.9
			_tone.play()
		if lock_strength >= 1.0 and not _locked:
			_locked = true
			lock_acquired.emit(tracked)
	else:
		lock_strength = maxf(lock_strength - delta * 1.2, 0.0)
		if _locked and lock_strength < 1.0:
			_locked = false


func has_firing_lock() -> bool:
	return _locked and is_instance_valid(tracked) and _is_valid_target(tracked, cone_degrees * 1.4, max_range)


func _find_target() -> Node3D:
	var best: Node3D = null
	var best_score := -1.0
	var forward := -jet.global_basis.z
	# An AI pilot can select a radar contact just as the player can with Tab.
	var cone := 180.0 if jet.pilot else cone_degrees
	var reach := persist_range if jet.pilot else max_range
	for node in get_tree().get_nodes_in_group(jet.target_group):
		if not is_instance_valid(node) or not _is_valid_target(node, cone, reach):
			continue
		var to_target: Vector3 = node.global_position - jet.global_position
		var score := forward.dot(to_target.normalized()) - to_target.length() / max_range * 0.35
		if node is CharacterBody3D:
			score += 1.0
		if score > best_score:
			best_score = score
			best = node
	return best


func _is_valid_target(node: Node3D, cone: float, range_m: float) -> bool:
	if node.get("alive") == false or node.is_queued_for_deletion():
		return false
	var to_target: Vector3 = node.global_position - jet.global_position
	var distance := to_target.length()
	if distance > range_m:
		return false
	if (-jet.global_basis.z).angle_to(to_target.normalized()) > deg_to_rad(cone):
		return false
	return has_line_of_sight(node)


func has_line_of_sight(node: Node3D) -> bool:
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
	if contact == tracked:
		_replace_destroyed_contact()


func _replace_destroyed_contact() -> void:
	lock_lost.emit()
	# Radar selection can move to another contact outside the seeker cone.
	track(_best_radar_contact() if not jet.dead else null)


func _best_radar_contact(excluded: Node3D = null) -> Node3D:
	var best: Node3D = null
	var best_score := -INF
	var forward := -jet.global_basis.z
	for node in get_tree().get_nodes_in_group(jet.target_group):
		if node == excluded or not is_instance_valid(node) or node.get("alive") == false or node.is_queued_for_deletion():
			continue
		var to_target: Vector3 = node.global_position - jet.global_position
		var distance := to_target.length()
		if distance > persist_range:
			continue
		var alignment := forward.dot(to_target.normalized())
		# Strongly favor whatever the nose is currently pointing at.
		var score := alignment - (distance / persist_range) * 0.2
		if score > best_score:
			best_score = score
			best = node
	return best


func track(contact: Node3D) -> void:
	tracked = contact
	lock_strength = 0.0
	_locked = false
	_beep_timer = 0.0
	target_changed.emit(tracked)


func _clear() -> void:
	if tracked != null:
		lock_lost.emit()
	track(null)
