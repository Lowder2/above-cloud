# Above Cloud project guide

Above Cloud is a Godot 4.8 arcade flight prototype. Start at the main menu, enter Free Flight, fly through nine gates for 250 points each, and shoot twelve hovering practice balloons for 100 points each. Gates count once and can be taken in any order. The last gate displays a completion message and free flight continues. A crash replaces the jet with an explosion, then respawns it at the original spawn with fresh ammunition. Score, cleared gates, and destroyed targets persist across a respawn. Restart Flight rebuilds the world and resets the run.

## Free Flight dogfights

Open **Deploy** from the main menu. In the hangar, pick your aircraft, change **Opponent** from **Off** to **Novice**, **Pilot** or **Ace**, and choose the opposing aircraft independently. Select **Deploy Free Flight**. The choices last for the session. Starting the flight scene directly defaults to solo practice.

The opponent starts selected on radar. Look for the red triangle showing its heading, the aircraft name beside the target marker and the remaining hull percentage under the range. **MISSILE INBOUND** and a repeating double tone mean at least one missile is guiding on you. Make a hard break to try to shake it. The alarm stops when the last missile loses track or detonates.

Both jets need full seeker lock for guided shots against aircraft. An early player launch flies straight. The cannon fires along the nose, including while holding the target camera. When your missile detonates, **MISSILE HIT** confirms actual damage with a loud blast, fireball, hot fragments and smoke. **MISSILE MISSED** means the missile detonated or expired without causing damage.

Each missile leaves a [continuous smoke trail](../scripts/fx/missile_trail.gd) that follows its turns and disperses over 1.45 seconds. The animated exhaust shortens after the initial boost. Ignition plays at the launcher, while a separate 3D motor sound follows the missile and shifts pitch as it approaches or moves away.

| Opponent | Pursuit and breakaway | Extra time holding full lock | Cannon bursts |
| --- | --- | --- | --- |
| Novice | Follows old sightings, retreats for 5.5 s and reacts late to the ground | 4.5 s | Rare, within 420 m |
| Pilot | Leads turns, opens space for 2.8 s when outmaneuvered and anticipates terrain | 1.85 s | Regular, within 790 m |
| Ace | Cuts across the flight path, breaks for 1.4 s and anticipates terrain | 0.85 s | Frequent, within 875 m |

The [pilot](../scripts/ai/enemy_pilot.gd) supplies stick, throttle, brake and trigger inputs to the same jet scene as the player. Both jets use the selected aircraft's handling, stall and energy model, cloud effects, terrain collision, seeker, ammunition, cooldowns and reload. Pilot and Ace estimate pullout distance from speed, descent angle, roll and pitch performance, and terrain ahead. They have no ground immunity. A missile warning can trigger a defensive break.

The **DMG** gauge at lower right starts at 0% and reaches 100% at destruction. Each green segment represents one missile's worth of remaining hull. Damaged portions turn red. The player has 18 hull points and each opponent has six, regardless of difficulty. A cannon hit costs one point and a missile hit costs three. From full health, the sixth missile destroys the player and the second destroys the opponent.

Shooting down the opponent awards 500 points. A terrain crash awards none. The route and balloons stay active. Player respawns restore the hull and stores. Use **Restart Flight** for another duel with the same choices.

## Run the project

Open `project.godot` in Godot 4.8 and press **F6** with `scenes/flight/free_flight.tscn` open to start directly in flight, or press **F5** to start at the menu. The checked configuration uses the Mobile renderer, D3D12 on Windows, and Jolt Physics. The machine-specific editor location is in `.vscode/settings.json`. Use the console executable for command-line output on Windows.

```powershell
godot --path .
godot --path . res://scenes/flight/free_flight.tscn
```

These commands assume the Godot console executable is available as `godot` on PATH. Use its full path otherwise. Godot builds `.godot/` on import. The scene files are mostly entry points. GDScript creates the world, UI, jet geometry, effects, and audio at runtime.

## Controls

Actual bindings live in [Settings](../scripts/autoload/settings.gd). Mouse flight starts off by default.

| Action | Keyboard and mouse | Xbox-style gamepad |
| --- | --- | --- |
| Pitch up / down | S / W or Down / Up arrows | Left stick back / forward or D-pad down / up |
| Roll left / right | A / D or Left / Right arrows | Left stick or D-pad left / right |
| Yaw left / right | Q / E | LB / RB |
| Throttle / airbrake | Shift / Ctrl | RT / LT |
| Cannon / missile | F or right click / Space or left click | A / B |
| Chase or cockpit camera | C | R3 |
| Select target / track it with the camera | Tab tap / hold | Y tap / hold |
| Free look | | Right stick |
| Toggle mouse steering | M | |
| Respawn after crash | R | Back |
| Pause | Esc | Start |

## Scene and code map

| Area | Ownership |
| --- | --- |
| App and preferences | [Main menu](../scripts/ui/main_menu.gd) builds an animated 3D backdrop and opens Free Flight. [Pause menu](../scripts/ui/pause_menu.gd) handles continuing, restarting, returning to the menu, and editing settings. `Settings` registers input actions at startup and saves preferences to `user://settings.cfg`. Nodes in the `quality` group respond to preset changes. |
| Run and objectives | [Free Flight](../scripts/world/free_flight.gd) builds environment, terrain, sea, clouds, targets, route, jet, HUD, and pause overlay. It owns placement, scoring, and crash/respawn messages and cursor transitions. [Global](../scripts/autoload/global.gd) stores the active jet references and run counters. [Ring gate](../scripts/world/ring_gate.gd) handles the gate mesh and its passed state. |
| Flight and camera | [Jet scene](../scenes/player/jet.tscn) wires the [flight controller](../scripts/player/jet_controller.gd), camera, collision hull, gun, launcher, sensor, and hardpoints. The controller applies [aircraft profiles](../scripts/player/aircraft_catalog.gd) to both jets and owns throttle and energy, local-axis attitude, stall recovery, High-G turns, boundary assistance, damage, crash, and respawn. [Camera rig](../scripts/player/camera_rig.gd) owns chase, cockpit, free look, target tracking, camera shake, terrain avoidance, and the crash orbit. [Jet model](../scripts/player/glb_jet_model.gd) loads the airframe and animates control surfaces, afterburners, and vapor. |
| Weapons and targets | [Targeting](../scripts/weapons/targeting.gd) selects and tracks contacts, tests line of sight, and accumulates seeker lock separately from tracking. [Cannon](../scripts/weapons/gun_system.gd) uses a nose-aligned hitscan and draws tracers from alternating muzzle markers. [Launcher](../scripts/weapons/missile_launcher.gd) owns hardpoints, ammo, cooldown and reload. [Missile](../scripts/weapons/missile.gd) advances each physics tick and checks collision along its travel segment plus target proximity. [Balloons](../scripts/world/target_drone.gd) are bobbing practice targets with three hit points by default. |
| Terrain and rendering | [Terrain](../scripts/world/terrain.gd) uses seeded height sampling, 64 render chunks, a concave collision mesh, and instanced trees. Gate and balloon placement reuse its height sampling. [Ocean](../scripts/world/ocean.gd) follows the player in grid-sized steps. Free Flight uses a [depth-aware cloud volume](../scripts/world/cloud_volume.gd) whose density also drives light buffeting and speed loss. The menu uses the shared [sky shader](../shaders/sky.gdshader) and [cloud billboards](../scripts/world/cloud_field.gd). |
| Feedback | [HUD](../scripts/ui/hud.gd) draws flight instruments, radar, target markers and lock, weapons, messages, and score. [AudioBank](../scripts/autoload/audio_bank.gd) synthesizes and caches WAV streams. [Explosion](../scripts/fx/explosion.gd) and [spark](../scripts/fx/spark.gd) build transient effects. |

## Conventions and coupling

- The jet points along local `-Z`. Positive `Y` is up. Positions are in metres and speed is in metres per second internally. The HUD converts speed to km/h.
- Flight integration and weapon updates run in physics ticks. Gate scoring samples the jet in the gate's local aperture during the world's frame update. The visual ocean sits at sea level and the jet controller handles the low-altitude crash.
- Collision bits are `1` for terrain, `2` for the player, `4` for missiles, and `8` for balloons and the opposing jet. Both jets collide with terrain. Weapons and seekers query terrain and the opposing group, using mask `9` for the player's `targets` and mask `3` for the enemy's `player_jet`.
- Target acquisition, target persistence, and full lock are different states. A target can remain tracked out of the seeker cone. Inspect both the launcher and sensor when changing lock behavior, and both the camera and cannon when changing aiming.
- Score and target/gate completion are in-memory run data. User settings are the persisted data. There is no campaign or multiplayer.

## Verification

Run the [enemy flight checks](../tests/enemy_ai.gd) directly after import. The scene exits with a nonzero status for failed checks. Expect `ENEMY AI RESULT fail=0`.

```powershell
godot --headless --path . --fixed-fps 60 res://tests/enemy_ai.tscn
```

Import a fresh copy first if it has no Godot cache. In that copy, temporarily add `Smoke="*res://tests/smoke.gd"` under `[autoload]` in `project.godot`, then run:

```powershell
godot --headless --path . --editor --import --quit
godot --headless --path . --fixed-fps 60 --quit-after 1500 res://scenes/flight/free_flight.tscn
```

Read the final `SMOKE RESULT` line. The harness reports failures in its output and the engine can still exit with code zero. [Screenshot harness](../tests/shots.gd) can be registered separately as `Shots="*res://tests/shots.gd"` in a test copy. Run it with a graphical renderer to capture the sky at different altitudes, the ocean, cockpit, and menu into `shots/`.

See [bug audit](BUG_AUDIT.md) for the observed baseline and reproduction details.
