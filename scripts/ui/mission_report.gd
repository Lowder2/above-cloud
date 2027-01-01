extends "res://scripts/ui/menu_page.gd"
## Shown once a mission has ended, over the paused world.

const OBJECTIVE := preload("res://scripts/missions/objective.gd")
const MARKS := {
	OBJECTIVE.State.ACTIVE: ["OPEN", STYLE.MUTED],
	OBJECTIVE.State.COMPLETE: ["DONE", STYLE.CYAN],
	OBJECTIVE.State.FAILED: ["FAILED", STYLE.RED],
}
const BUTTON_DELAY := 0.6 # The confirm buttons also fire weapons, so ignore the first moment.

var retry_button: Button
var restart_button: Button
var menu_button: Button


func _ready() -> void:
	hide()


func open(mission: Node3D) -> void:
	var won: bool = mission.state == mission.State.COMPLETE
	var column := _build_page("MISSION COMPLETE" if won else "MISSION FAILED", mission.mode_name if won else "%s. %s" % [mission.mode_name, mission.failure_text], 0.88)
	if not won:
		title_label.add_theme_color_override("font_color", STYLE.RED)
	var panel := _panel(column, 20)
	panel.get_parent().size_flags_horizontal = SIZE_SHRINK_BEGIN
	panel.custom_minimum_size.x = 820

	var figures := _line(panel, 70)
	for figure in [["Time", Campaign.clock(mission.elapsed)], ["Score", "%05d" % Global.score]]:
		var box := _stack(figures, -2)
		_label(box, figure[0], &"Caption")
		_label(box, figure[1], &"Heading")
	panel.add_child(HSeparator.new())
	for objective: OBJECTIVE in mission.objectives:
		var row := _line(panel, 18)
		_label(row, MARKS[objective.state][0], &"", MARKS[objective.state][1]).custom_minimum_size.x = 84
		_label(row, objective.text + ("   (optional)" if objective.optional else ""))

	var flow: CanvasLayer = mission.pause_menu
	menu_button = _button(back_actions, "MAIN MENU", flow._to_menu, 190, &"Primary" if won else &"")
	var can_retry: bool = not won and not Campaign.checkpoint.is_empty()
	restart_button = _button(next_actions, "FLY AGAIN" if won else "RESTART MISSION", flow._restart, 230, &"Primary" if not won and not can_retry else &"")
	if can_retry:
		retry_button = _button(next_actions, "RETRY FROM CHECKPOINT", flow._retry, 300, &"Primary")
	var primary := menu_button if won else retry_button if retry_button else restart_button
	for button: Button in [retry_button, restart_button, menu_button]:
		if button:
			button.disabled = true
	show()
	await get_tree().create_timer(BUTTON_DELAY).timeout
	for button: Button in [retry_button, restart_button, menu_button]:
		if button:
			button.disabled = false
	primary.grab_focus()
