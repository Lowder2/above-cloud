extends RefCounted
## One line of the mission's objective list.

enum State { ACTIVE, COMPLETE, FAILED }

var id: String
var text: String
var optional := false
var state := State.ACTIVE
var listed := true # Whether the HUD still shows it. Finished ones leave with their phase.


func save() -> Dictionary:
	return {"id": id, "text": text, "optional": optional, "state": state, "listed": listed}


static func restore(data: Dictionary) -> RefCounted:
	var objective := new()
	for key: String in data:
		objective.set(key, data[key])
	return objective
