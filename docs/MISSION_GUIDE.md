# How to add a mission

A mission is one script, one scene and one entry in the mission list. Nothing else has to change. This guide builds a small mission called **Milk Run**, then covers what makes a longer one work. [Campaign missions](PROJECT_GUIDE.md#campaign-missions) in the project guide lists every trigger, order and option.

| Example | Look here for |
| --- | --- |
| [broken_wing.gd](../scripts/missions/broken_wing.gd) | A complete mission: story, checkpoints, a ground attack, an ace and an escort |
| [shakedown.gd](../scripts/missions/shakedown.gd) | Reinforcements and a time limit |
| [live_fire.gd](../scripts/missions/live_fire.gd) | Every ground and naval unit, and defending a building |

## 1. Write the script

Save this as `scripts/missions/milk_run.gd`:

```gdscript
extends "res://scripts/world/mission_world.gd"

const MEETING := Vector3(0, 900, 2200)
const HOME := Vector3(4600, 1000, 1800)
const WING := Vector3(60, 8, 60) # Right, up and behind.
const LINES := {
	"start": {"from": "OVERWATCH", "side": RADIO.Side.COMMAND, "text": "Meet the transport ahead and stay close."},
	"attack": {"from": "OVERWATCH", "side": RADIO.Side.COMMAND, "text": "Two bandits from the north!", "priority": RADIO.Priority.URGENT},
	"thanks": {"from": "TRANSPORT", "text": "Thanks for the company."},
}


func _phases() -> Dictionary:
	return {"meet": _meet, "guard": _guard}


func _lines() -> Dictionary:
	return LINES


func _meet() -> void:
	start_player(Vector3(0, 640, 5820))
	add_objective("meet", "Meet the transport")
	say("start")
	mark(MEETING, "TRANSPORT")
	on_area(MEETING, 600.0, func():
		complete_objective("meet")
		next_phase())


func _guard() -> void:
	save_checkpoint()
	start_player(MEETING)
	add_objective("guard", "Bring the transport home")
	var transport := add_unit("transport", Skill.NOVICE, "f14a", beside_player(WING))
	transport.max_health = 18.0
	transport.pilot.follow_route([HOME], 300.0, 170.0)
	protect(transport, "the transport")
	say("attack")
	for bandit in add_squadron(2, Skill.NOVICE, "mig21bis", Vector3(0, 1200, -2200), MEETING):
		bandit.pilot.attack(transport)
	mark(HOME, "HOME")
	on_reached(transport, HOME, 500.0, func():
		say("thanks")
		complete_objective("guard")
		next_phase())
```

## 2. Make the scene

Copy `scenes/missions/shakedown.tscn` to `scenes/missions/milk_run.tscn`. In the copy, set the root's script to the new file and its `mission_id` to `milk_run`. Assign another `stage` there to use a different map.

## 3. Add it to the list

Add an entry to `MISSIONS` in [campaign.gd](../scripts/autoload/campaign.gd). Its position is its place in the menu.

```gdscript
{"id": "milk_run", "title": "MILK RUN", "scene": "res://scenes/missions/milk_run.tscn",
	"briefing": "Bring a transport home safely."},
```

Keep the `id` for good, because saved results use it.

## 4. Fly it

Start it from the Campaign menu, or go straight to any phase:

```powershell
godot --path . -- --mission=milk_run --phase=guard
```

## Plan the map first

- The archipelago reaches 6.8 km from its center. North is `-Z`, east is `+X`, and headings are compass degrees.
- A jet covers a kilometre in about four seconds. A flight of 8 km takes half a minute, which is enough for three or four radio lines.
- Radar reaches 6 km. Bring squadrons in 3 to 5 km from the player, so they are seen coming.
- Look for flat land for ground units. The height does not matter, because units rest on the ground.
- Keep the way out more than 450 m from the edge of the map, or AI jets will not reach it.

**Press F3 in flight to read positions.** It shows where the jet is and which spot the middle of the view is aimed at, with the height and slope of the ground there. **F4** copies both as code, also while paused:

```text
Vector3(2300, 1000, 1200), 14.0 # The jet
Vector3(3300, 0, -2950) # Aimed at: 106 m high, slope 2 degrees
```

The first line fits `start_player()` and the second `add_surface()`. Both keys work in every mode when the game runs from the editor. An exported release does not have them.

## Rules for phases

1. **Call `save_checkpoint()` first**, or leave it out. Then a retry goes back to the last phase that has it.
2. **Set up everything the phase needs.** After a retry, nothing from earlier phases exists. `start_player()` and `add_unit()` do nothing when the player or the unit is already there, so call them every time.
3. **Give orders again in every phase.** A jet that is still flying keeps its old order.
4. **Put a cast that two phases share into one function.** `_place_cast()` in Broken Wing is an example.
5. **Only objectives survive a retry.** To remember that a wingman was lost, make it an optional objective and ask `has_failed("wingman")`.
6. **Use `unit("name")` in callbacks** and expect null, since the unit may be gone.

## Pacing and story

- **Checkpoints** belong right after a hard fight. A cutscene works best in a phase of its own, just before the checkpoint. A retry then skips it.
- **A lost wingman** can be replaced: `add_unit()` with a place some 900 m behind the player lets the new one catch up out of sight.
- **When events move on,** call `radio.clear()` before the next line, or it waits behind the old ones.
- **After a cutscene** the player should fly level toward what comes next. Give `fly_player()` a point far enough ahead that the jet is still on its way when the scene ends.
- **Hide the marker** close to the targets with `on_area(point, 2500.0, mark)`.

## Set the mood

`hour` and `cloud_cover` on the root of the scene set the light and the weather, and `look` the colors and the exposure. To change the look as the story turns, make one, such as `looks/storm.tres`, and call this in a phase:

```gdscript
change_look(preload("res://looks/storm.tres"), 4.0) # Fades over four seconds.
```

A retry starts with the mission's own look, so every phase that needs another one calls it. Then it is there at once, without the fade. `change_look()` alone goes back. [Looks and exposure](PROJECT_GUIDE.md#looks-and-exposure) explains how to make one.

## Bring ground attackers and bombers

Aircraft `a10c` and `b29` find hostile ground and naval units by themselves, so they need no orders. Place the units before the aircraft, and give a bomber some 4 km to line up:

```gdscript
add_surface("depot", "depot", BASE, 0.0, false)
add_squadron(4, Skill.PILOT, "b29", BASE + Vector3(0, 1500, 5000), BASE)
```

Bombers keep the height they start at, and four from one `add_squadron()` fly and drop together. An `attack()` order makes either of them go for one unit first. An A-10C drops bombs as well, and runs from fighters while it has ground targets, so send an escort. [Ground attackers and bombers](PROJECT_GUIDE.md#ground-attackers-and-bombers) has the details.

## Set the difficulty

- **Hull:** set `max_health` on any unit after adding it. AI fighters start with 6, an A-10C with 10 and a B-29 with 18. The player has three times as many as an AI jet of the same type. A missile takes 3 and an enemy cannon round 0.6. Between two AI jets both do half of that.
- **An ace kills a jet that flies straight within seconds.** Broken Wing lets the ace break off after each pass, which gives the player time to step in.
- **`protect()` shows the unit's name and hull on the HUD**, so the player can see how it is doing.
- **Do nothing for once.** If an escort succeeds without the player, it is too easy. Lose it a few seconds before the end, and any help makes the difference.
- **Try it with different aircraft.** The player brings the one selected in the hangar.

## Test it

[broken_wing.gd](../tests/broken_wing.gd) in `tests/` is the example to copy. It covers what usually breaks:

- Every phase can be entered directly and runs for a few seconds.
- The mission can be finished, failed and retried from each checkpoint.
- Losing the wingman or an escort at a bad moment does not get the mission stuck.
- An AI pilot can win it in the player's jet, and doing nothing loses it.

The same test reads Milk Run from this page and flies it, so keep the example complete.
