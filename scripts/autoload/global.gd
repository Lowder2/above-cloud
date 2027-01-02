extends Node
## Tiny shared registry for the active flight world, and the flight being prepared in the menu.

const CATALOG := preload("res://scripts/player/aircraft_catalog.gd")
const ACES := 4

var registry: Node3D
var jet: Node3D
var score := 0
var rings_passed := 0
var rings_total := 0
## What the hangar launches: "page" it was set up on, "title", "detail", and either the "mission"
## or the "scene" with the IDs of its "aircraft", the "place" in words and the "files" it needs. Empty while the player only looks around.
var sortie := {}
## Aircraft IDs of the dogfight behind the main menu.
var menu_aces: Array = []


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


## The four fighters that are best with the AoA limiter off, in any order and paint scheme.
func pick_aces() -> void:
	var types := CATALOG.by_type().values().filter(func(paints: Array): return CATALOG.tactics(paints[0].id) == "fight")
	types.sort_custom(func(a: Array, b: Array): return a[0].flight_profile.post_stall > b[0].flight_profile.post_stall)
	types = types.slice(0, ACES)
	types.shuffle()
	menu_aces = types.map(func(paints: Array): return paints.pick_random().id)
