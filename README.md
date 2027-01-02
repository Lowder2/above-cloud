# Above Cloud

![Four fighters in formation above the clouds](docs/images/banner.jpg)

Above Cloud is an arcade air combat game in the spirit of Ace Combat, built with Godot 4.8. Pick a fighter, climb through volumetric clouds over islands, farmland or snowy mountains, and fight anything from a one-on-one duel to a battle with 1000 AI jets.

It is a playable prototype. There is no download yet, but it [runs from the Godot editor](#run-it) in a few steps.

## Four ways to fly

- **Campaign:** story missions with objectives, radio calls, cutscenes and checkpoints.
- **Endless Dogfight:** wave after wave of enemy squadrons, arriving from up to 50 km away while allied squadrons fight their own battles across the map. You choose the number, aircraft and skill of both sides.
- **Endless Warfare:** two armies fight for the map, on land, at sea and in the air. They take bases, factories and bunkers from each other, dig in, and call for your help. Land at an airfield to repair, rearm or change your jet. Ground units are still simple shapes. The [warfare guide](docs/WARFARE_GUIDE.md) has the rules.
- **Free Flight:** a relaxed course of nine gates and twelve practice balloons.

In the last three you also pick the battleground: islands, open ocean, farmland or snowy mountains, at any date and hour, from a clear sky to a storm. Nine presets, such as Golden Hour, Sea of Clouds and Full Moon, set the scene in one click. In the two endless modes the day then goes on, from dawn to night and back in 30 minutes, unless you turn that off.

![An F-15C locked onto a MiG-21 during a dogfight](docs/images/dogfight.jpg)

## Highlights

**Dogfights against pilots who play by your rules.** AI jets use the same flight model, cannon and missiles as you. Novices, Pilots, Veterans and Aces differ in how they chase, dodge and react. Above them all, Devils throw their jets into cobras and kulbits in the middle of a fight. Missiles can be shaken off with a hard turn or decoyed with flares.

**Maneuvers beyond the stall.** In five of the fighters you can switch off the AoA limiter and pull: the nose whips around far ahead of the flight path, and the speed is gone just as fast.

**Huge battles.** Up to 1000 AI jets fight at once, and every one is flown by the same AI. A 500 v 500 battle ran at 67 to 76 fps on an RTX 4060 laptop at 1440p Ultra.

![An F-35A in a battle of 200 against 200 jets](docs/images/large_battle.jpg)

**Targets on land and at sea.** Attack or defend tanks, depots and patrol boats while anti-air guns and missile launchers shoot back.

![Missiles streaking toward a defended supply depot](docs/images/ground_attack.jpg)

**Missions with a story.** In *Broken Wing* you clear a path for a damaged F-14 and escort it home while an enemy ace hunts it. *Shakedown* and *Live Fire* are shorter introductions.

![A cutscene showing a burning F-14](docs/images/cutscene.jpg)

## Aircraft

| Aircraft | Second paint scheme | Character | Special weapon |
| --- | --- | --- | --- |
| A-10C Thunderbolt II | Timber | Armored ground attacker with a 30 mm cannon. Slow, and bad at dogfighting | Mk 82 bombs, one with each press |
| F-14A Tomcat | Sundown | Fleet interceptor with moving swing wings | AIM-54 Phoenix: two targets, up to 10 km away |
| F-15C Eagle | Redline | Highest top speed and strongest acceleration | AIM-7M Sparrow: one hit destroys a fighter, if you keep it in the circle |
| F-35A Lightning II | | Very sharp turns, steady and forgiving | AIM-120 AMRAAM: four targets at once |
| J-20 Mighty Dragon | Eclipse | Sharpest turns, just ahead of the F-35A, and faster | PL-15: four targets at once |
| MiG-21bis | Field | Older delta wing, turns best at low speed, slowest of the fighters | S-5 rockets, 16 in a salvo |
| MiG-29A Fulcrum | Splinter | Quick controls, even near a stall | R-73 Archer: locks far off the nose and comes back after a miss |
| Eurofighter Typhoon | Kestrel | Turns almost as well as the F-35A, with more speed | Meteor: twice as fast as a standard missile |

Each has its own speed, turn rate, stall and control weight.

![An F-14A in the hangar, where you choose your aircraft](docs/images/hangar.jpg)

## Controls

| Action | Keyboard and mouse | Gamepad (Xbox layout) |
| --- | --- | --- |
| Pitch and roll | W/S and A/D, or arrow keys | Left stick |
| Yaw | Q / E | LB / RB |
| Throttle up / down | Shift / Ctrl | RT / LT |
| Fire selected missile | Space or left mouse button | B |
| Fire cannon | F or right mouse button | A |
| Switch between standard missiles and special weapon | X or middle mouse button | X |
| AoA limiter off, while held | V, or Shift and Ctrl together | RT and LT together |
| Flares | G | Click left stick |
| Area map | N | Click right stick |
| Switch target | Tap Tab | Tap Y |
| Look at target | Hold Tab | Hold Y |
| Radio (Endless Warfare) | B | D-pad down |
| Landing gear (Endless Warfare) | H | D-pad up |
| Look around | | Right stick |
| Chase or cockpit view | C | Select (Back) |
| Mouse flight on / off | M | |
| Respawn at once after a crash (not in missions) | R | Select (Back) |
| Pause and settings | Esc | Start |

Braking while you pull up hard makes a tighter High-G turn, at the cost of speed. Pitching down turns much slower and has no High-G turn, so roll first and pull.

The **Wingbreak** is the move you fly with the **AoA limiter off**: pulling up swings the nose about four times as fast as a High-G turn while the jet keeps sliding the old way. Pushing down gains nothing from it. Use it to point at a target that no normal turn would reach, or to make a chaser overshoot. It costs so much speed that holding it for a few seconds ends in a stall. Only the F-15C, F-35A, J-20, MiG-29A and Typhoon can do it.

## Run it

You need [Godot 4.8](https://godotengine.org/download), the standard version. The game has only been tested on Windows.

1. Clone the repository. It takes about 400 MB of disk space.

   ```powershell
   git clone https://github.com/Lowder2/above-cloud.git
   ```

2. Open `project.godot` in Godot and wait for the first import to finish.
3. Press **F5** and choose a way to fly.

## For developers

| Document | What it covers |
| --- | --- |
| [Mission guide](docs/MISSION_GUIDE.md) | Build your own mission step by step |
| [Project guide](docs/PROJECT_GUIDE.md) | How every system works, and how to run the tests |
| [Changelog](CHANGELOG.md) | What has been added so far |
| [Bug audit](docs/BUG_AUDIT.md) | Problems found in an early review, and some fixes |

The game is written in GDScript. Aircraft, units and maps are data, so a new one needs little or no code. More than 900 automatic checks cover flight, combat, missions and the AI.

## Credits

- The aircraft, vehicle and boat models were generated with ChatGPT Astra.
- The meadow, rock and sand textures are based on aerial scans from [Poly Haven](https://polyhaven.com) (CC0): Rocky Terrain 02, Aerial Rocks 02 and Aerial Beach 01.
- The menu font is [Barlow](https://github.com/jpt/barlow) by Jeremy Tribby, under the [SIL Open Font License](assets/fonts/OFL.txt).
- The cockpit voice and its warning tones were generated with ChatGPT.
- The other sounds, clouds, waves and forest textures are generated by scripts in this repository.

## License

Above Cloud is released under the [MIT License](LICENSE). Feel free to fork it and build your own version.
