extends Node
## Tiny shared registry for the active flight world.

var registry: Node3D
var jet: Node3D
var score := 0
var rings_passed := 0
var rings_total := 0


func reset_run() -> void:
	score = 0
	rings_passed = 0
	rings_total = 0
