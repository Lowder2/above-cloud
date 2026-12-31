# Above Cloud

![Four fighters in formation above the clouds](docs/images/banner.jpg)

Above Cloud is an arcade air combat game in the spirit of Ace Combat, built with Godot 4.8. Pick a fighter, climb through volumetric clouds over an island chain, and fight anything from a one-on-one duel to a battle with 1000 AI jets.

It is a playable prototype. There is no download yet, but it [runs from the Godot editor](#run-it) in a few steps.

## Three ways to fly

- **Campaign:** story missions with objectives, radio calls, cutscenes and checkpoints.
- **Endless Dogfight:** wave after wave of enemies. You choose the number, aircraft and skill of both sides.
- **Free Flight:** a relaxed course of nine gates and twelve practice balloons.

![An F-15C locked onto a MiG-21 during a dogfight](docs/images/dogfight.jpg)

## Highlights

**Dogfights against pilots who play by your rules.** AI jets use the same flight model and weapons as you. Novices, Pilots and Aces differ in how they chase, dodge and react. Missiles can be shaken off with a hard turn or decoyed with flares.

**Huge battles.** Up to 1000 AI jets fight at once, and every one is flown by the same AI. A 500 v 500 battle ran at 67 to 76 fps on an RTX 4060 laptop at 1440p Ultra.

![An F-35A in a battle of 200 against 200 jets](docs/images/large_battle.jpg)

**Targets on land and at sea.** Attack or defend tanks, depots and patrol boats while anti-air guns and missile launchers shoot back.

![Missiles streaking toward a defended supply depot](docs/images/ground_attack.jpg)

**Missions with a story.** In *Broken Wing* you clear a path for a damaged F-14 and escort it home while an enemy ace hunts it. *Shakedown* and *Live Fire* are shorter introductions.

![A cutscene showing a burning F-14](docs/images/cutscene.jpg)

## Aircraft

| Aircraft | Second paint scheme | Character |
| --- | --- | --- |
| F-14A Tomcat | Sundown | Fleet interceptor with moving swing wings |
| F-15C Eagle | Redline | Highest top speed and strongest acceleration |
| F-35A Lightning II | | Sharpest turns |
| MiG-21bis | Field | Older delta wing, turns best at low speed, slowest of the six |
| MiG-29A Fulcrum | Splinter | Quick controls, even near a stall |
| Eurofighter Typhoon | Kestrel | Turns almost as well as the F-35A, with more speed |

Each has its own speed, turn rate, stall and control weight.

![Choosing an F-15C in the hangar](docs/images/hangar.jpg)

## Controls

| Action | Keyboard and mouse | Gamepad (Xbox layout) |
| --- | --- | --- |
| Pitch and roll | W/S and A/D, or arrow keys | Left stick |
| Yaw | Q / E | LB / RB |
| Throttle up / down | Shift / Ctrl | RT / LT |
| Fire missile | Space or left mouse button | B |
| Fire cannon | F or right mouse button | A |
| Flares | G | Click right stick |
| Switch target | Tap Tab | Tap Y |
| Look at target | Hold Tab | Hold Y |
| Look around | | Right stick |
| Chase or cockpit view | C | X |
| Mouse flight on / off | M | |
| Respawn at once after a crash (not in missions) | R | Back |
| Pause and settings | Esc | Start |

Braking while you pull hard makes a tighter High-G turn, at the cost of speed.

## Run it

You need [Godot 4.8](https://godotengine.org/download), the standard version. The game has only been tested on Windows.

1. Clone the repository. It takes about 400 MB of disk space.

   ```powershell
   git clone https://github.com/Lowder2/above-cloud.git
   ```

2. Open `project.godot` in Godot and wait for the first import to finish.
3. Press **F5**, then choose **Deploy**.

## For developers

| Document | What it covers |
| --- | --- |
| [Mission guide](docs/MISSION_GUIDE.md) | Build your own mission step by step |
| [Project guide](docs/PROJECT_GUIDE.md) | How every system works, and how to run the tests |
| [Changelog](CHANGELOG.md) | What has been added so far |
| [Bug audit](docs/BUG_AUDIT.md) | Problems found in an early review, and some fixes |

The game is written in GDScript. Aircraft, units and maps are data, so a new one needs little or no code. More than 900 automatic checks cover flight, combat, missions and the AI.
