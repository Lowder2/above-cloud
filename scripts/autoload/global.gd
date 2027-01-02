extends Node
## Tiny shared registry for the active flight world, and the flight being prepared in the menu.

const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const MENU_BATTLE := preload("res://scripts/world/menu_battle.gd")

var registry: Node3D
var jet: Node3D
var score := 0
var rings_passed := 0
var rings_total := 0
## What the hangar launches: "page" it was set up on, "title", "detail", and either the "mission"
## or the "scene" with the IDs of its "aircraft", the "place" in words and the "files" it needs. Empty while the player only looks around.
var sortie := {}
## Where the battle behind the main menu takes place, and who flies in it. See menu_battle.gd.
var menu_place := {}
var menu_cast := {}


func reset_run() -> void:
	score = 0
	rings_passed = 0
	rings_total = 0


func launch_sortie() -> void:
	if sortie.has("mission"):
		Campaign.play(sortie.mission)
	else:
		var files := CATALOG.model_paths([Settings.selected_aircraft] + sortie.aircraft)
		files.append_array(Array(sortie.get("files", []), TYPE_STRING, &"", null))
		Loading.go(sortie.scene, sortie.title, "%s\n%s" % [sortie.detail, sortie.get("place", "")], files)


func pick_menu_battle() -> void:
	menu_place = MENU_BATTLE.pick_place()
	menu_cast = MENU_BATTLE.pick_cast()
