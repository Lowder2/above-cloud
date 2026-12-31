extends "res://scripts/ui/menu_panel.gd"
## Shown once a mission has ended, over the paused world.

const OBJECTIVE := preload("res://scripts/missions/objective.gd")
const MARKS := {
	OBJECTIVE.State.ACTIVE: ["OPEN", MUTED],
	OBJECTIVE.State.COMPLETE: ["DONE", CYAN],
	OBJECTIVE.State.FAILED: ["FAILED", RED],
}
const BUTTON_DELAY := 0.6 # The confirm buttons also fire weapons, so ignore the first moment.

var retry_button: Button
var restart_button: Button
var menu_button: Button


func _ready() -> void:
	hide()


func open(mission: Node3D) -> void:
	var won: bool = mission.state == mission.State.COMPLETE
	var column := _build_frame()
	var titles := VBoxContainer.new()
	column.add_child(titles)
	_label(titles, mission.mode_name, 15, ORANGE)
	_label(titles, "MISSION COMPLETE" if won else "MISSION FAILED", 36, Color.WHITE if won else RED)
	if not won:
		_label(titles, mission.failure_text, 18, AMBER)

	var figures := _line(column, 60)
	for figure in [["TIME", Campaign.clock(mission.elapsed)], ["SCORE", "%05d" % Global.score]]:
		var box := VBoxContainer.new()
		figures.add_child(box)
		_label(box, figure[0], 14, MUTED)
		_label(box, figure[1], 26)

	var list := VBoxContainer.new()
	list.custom_minimum_size.x = 620
	list.add_theme_constant_override("separation", 10)
	column.add_child(list)
	for objective: OBJECTIVE in mission.objectives:
		var row := _line(list, 18)
		_label(row, MARKS[objective.state][0], 16, MARKS[objective.state][1]).custom_minimum_size.x = 74
		_label(row, objective.text + ("   (optional)" if objective.optional else ""), 18)
	column.add_child(HSeparator.new())

	var actions := _line(column, 14)
	var flow: CanvasLayer = mission.pause_menu
	if not won and not Campaign.checkpoint.is_empty():
		retry_button = _button(actions, "RETRY FROM CHECKPOINT", flow._retry, 260)
	restart_button = _button(actions, "FLY AGAIN" if won else "RESTART MISSION", flow._restart, 200)
	menu_button = _button(actions, "MAIN MENU", flow._to_menu, 160)
	var primary := menu_button if won else retry_button if retry_button else restart_button
	_make_primary(primary)
	for button: Button in [retry_button, restart_button, menu_button]:
		if button:
			button.disabled = true
	show()
	await get_tree().create_timer(BUTTON_DELAY).timeout
	for button: Button in [retry_button, restart_button, menu_button]:
		if button:
			button.disabled = false
	primary.grab_focus()
