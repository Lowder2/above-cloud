# Above Cloud project guide

Above Cloud is a Godot 4.8 arcade flight prototype. The main menu has a page each for the **Campaign**, **Endless Dogfight**, **Endless Warfare** and **Free Flight**. Endless Warfare has [its own guide](WARFARE_GUIDE.md). Set up the flight there, choose your aircraft in the [hangar](#menus-hangar-and-loading), then take off. All but the campaign let you [choose the battleground](#battlegrounds): a map, a date and time, and the clouds. In **Free Flight**, fly through nine gates for 250 points each and shoot twelve hovering practice balloons for 100 points each. Gates count once and can be taken in any order. The last gate displays a completion message and you can keep flying. A crash respawns the jet at the original spawn with full hull and ammunition. Score and objective progress persist across a respawn. **Restart Flight** starts a fresh run in the current mode.

## Endless Dogfight

Choose **Endless Dogfight** in the main menu. The two lists control AI jets only. You choose your own aircraft afterwards. The default is one Pilot F-35A ally against four Novice MiG-21bis enemies in round 1.

- Type a flight's size, or use **+** and **-**. Hold a button to change it faster. Pick its aircraft and pilot skill. **Add Flight** lets you mix models and skills on the same team. Use **×** to remove a flight. There is no upper limit on either side. You need at least one enemy.
- The line above the buttons compares both sides for round 1 using jet count, pilot skill and aircraft stats, and counts you as a Pilot in the aircraft you flew last. It warns when enemies are at least 1.5 times stronger, or when your side is at least twice as strong. A separate note appears above 1000 AI jets. Neither blocks deployment.
- **Add 1 enemy every 5 rounds** increases the enemy count in rounds 6, 11, 16 and so on. Reinforcements cycle through the original enemy slots in list order.
- **Progressive** enemy flights start at Novice. Pilot enters the mix in round 11 and Ace in round 31. Veteran and Devil only appear if you choose them. A Devil only flies aircraft that can do a [Wingbreak](#aoa-limiter), and is grayed out for any other. If you change the aircraft of a Devil to one of those, an Ace takes over. Named skill choices stay fixed. To repeat the same matchup, choose a named skill for each flight and turn off enemy growth.
- **Ground attack aircraft** such as the A-10C can fly on either side, and you can bring one. The setup page and the hangar then warn that they are bad at dogfighting. Bombers are not offered.
- **Choose Aircraft** saves the setup for restarts and later sessions and opens the hangar. **Reset Defaults** restores the original matchup in the editor. **Back**, Esc or gamepad B returns to the main menu and discards changes.

Both sides arrive in four-jet wing formations at random positions and heights. Leftover jets form a smaller squad, and models and skills are mixed within enemy squads. The first enemy squad starts 10 to 14 km away, usually ahead of you. The others are spread out behind it, up to 50 km away, so they join the fight one after another. One allied squad starts beside you, or two if there are four or more. The other allied squads start anywhere on the map 10 to 50 km from you. `WIDE_RANGE`, `WIDE_FIRST` and `GUARDS` in [endless dogfight](../scripts/world/endless_dogfight.gd) set this. On a stage with a `half_width` of 15 km or less, enemies start 2.6–4.2 km away, allies start close to you, and nobody flies as a [squadron](#squadrons).

Surviving allies carry over between rounds. Each lost ally returns in the same aircraft with the same skill at the next wave. Friendly fire is disabled.

When both you and allies are visible and in radar range, each enemy rolls once when choosing a target. Novices pick an ally 80% of the time, Pilots 50%, Veterans 35%, Aces 20% and Devils 19%, regardless of allied team size. If only one target is available, the enemy takes it. When choosing among AI aircraft, pilots give a jet at half the distance twice the chance of being picked. Pilots keep their target through turns and can choose again after a kill, loss of radar contact or sustained loss of sight.

**At most two enemies chase you at once**, in battles of any size. When both places are taken, a more skilled enemy replaces the least skilled one. The rest fight your allies, or circle 1.5–2.5 km from you until a place opens or an ally comes into range.

When every hostile in a squadron is down, the next squadron arrives after 3.5 seconds. Each enemy shot down by you or an ally awards 500 points. Hostiles lost to terrain clear their slot without awarding points. The HUD shows the current round and remaining hostiles.

Completing rounds 20, 40, 60, and each subsequent multiple of 20 while alive restores hull, cannon ammo, and missile ammo for you and surviving allies in flight. AI jets never run out of either. A player crash still uses the sandbox respawn and preserves the current round.

One squad leader starts selected on radar. When your selected target goes down, the radar immediately selects the remaining contact best aligned with your heading, even outside the missile seeker cone. The seeker builds a fresh lock on that contact. Red triangles show hostile headings on radar, and the selected marker shows the aircraft name, its range and an **insignia for its pilot**: one chevron for a Novice, two for a Pilot, three for a Veteran, a star for an Ace and a horned head for a Devil. It does not show the hull, but any jet with half of it or less trails black smoke. **MISSILE INBOUND** and a repeating double tone mean at least one missile is guiding on you. Missiles chase the engine exhaust, not the middle of the aircraft, and must pass close to it to explode: about four meters for enemy missiles against you, six for allied ones and eight for yours. A hard turn drags many of them past your tail. Flying straight does not. The alarm stops when the last missile loses track or detonates.

Press **LSB** (click the left stick) or **G** to release six [flares](../scripts/weapons/flare.gd), two at a time. A B-29 releases ten. Each AI missile already tracking your jet has an independent **90% chance** to chase a flare instead. Your own missiles fall for a flare only **10%** of the time, whatever the target. A missile that resists keeps tracking you. Keep maneuvering, since even a diverted missile can still hit you or explode close enough to cause damage. Every missile gets one chance per burst, however many flares there are. Missiles launched after the burst has started are unaffected.

Every jet can release flares once every **four seconds**, and an A-10C every 2.5 seconds, with unlimited bursts. Press again for each burst. Allied and enemy pilots check for the same inbound warning at their normal reaction intervals and use the same cooldown. Novices never dodge or release flares, except in a bomber, whose crew looks out for them.

All aircraft need full seeker lock for guided shots against aircraft. An early player launch flies straight. AI missiles, allied and enemy, turn 20% slower than yours. Your missiles also have a 30% larger hitbox and enemy missiles a 20% smaller one. That covers the fuse, the missile body and the blast radius. Allied missiles keep the normal size. Your own aircraft is a 20% smaller target than an AI jet, for cannon rounds, missile fuses and collisions. Cannon rounds have to pass within 1.5 m of the body, wings or tail of a jet, and within 1.2 m of yours. `GRAZE` in [target](../scripts/weapons/target.gd) sets it, and the `hull` boxes in the [aircraft catalog](../scripts/player/aircraft_catalog.gd) hold the shape of each aircraft. AI jets lock you and launch in 30% less time than against each other, set by `PLAYER_LOCK_TIME` in [targeting](../scripts/weapons/targeting.gd). No AI jet fires a missile from closer than 900 m and no ground launcher from closer than 1500 m, at anyone. Only Devils fire from any distance (`missile_min` in their profile). This leaves time to dodge and makes for long flights to watch. `AI_MIN_RANGE` in [missile](../scripts/weapons/missile.gd) sets it. Your own missiles and all cannon have no minimum range. The cannon fires along the nose, including while holding the target camera. Your rounds fly at 1800 m/s, so a crossing target needs lead. When your missile detonates, **MISSILE HIT** confirms actual damage with a sharp blast, fireball, hot fragments and smoke. **MISSILE MISSED** means the missile detonated or expired without causing damage.

Each missile leaves a [thick gray smoke trail](../scripts/fx/missile_trail.gd) that follows its turns, widens and disperses over six seconds. The animated exhaust shortens after the initial boost. Ignition plays at the launcher, while a separate 3D motor sound follows the missile and shifts pitch as it approaches or moves away. Missiles that reach the ground or the sea burst at the surface.

### Aircraft shootdowns

When cannon or missile damage destroys an aircraft, the [burning wreck](../scripts/fx/aircraft_wreck.gd) keeps its velocity, rolls, and falls under gravity and drag. It explodes on contact with terrain or the sea, or in midair after a random 2.25 to 3 seconds, whichever happens first. A direct crash into terrain or water still explodes immediately.

A **bomber** never explodes in the air. It plummets to the ground or the sea and explodes there, which damages every surface unit within 75 m and every jet within 45 m, on both sides. In 30% of the cases its crew steers for a hostile surface unit that it can still reach. `last_target()` and `crash_heavy()` in [air_battle.gd](../scripts/world/air_battle.gd) do this for complete and distant bombers alike.

The kill counts and radar releases the aircraft at the moment of defeat. The wreck of a fighter cannot fire, take damage, damage other aircraft, or award more points. The player camera follows the wreck until it explodes or you respawn. Automatic respawn takes 3.4 seconds. You can respawn early while the old wreck continues falling.

### Squadrons

On wide maps, each squad of up to four is a [squadron](../scripts/ai/squadron.gd) with a leader and wingmen, on both sides:

- **In formation** it flies to its goal without looking for targets or showing off. The slowest jet leads on afterburner, a little below its top speed, so that the others can keep their places. It slows down while someone is more than 900 m behind.
- **It breaks formation** about 2 km from any hostile, or when a missile comes for one of its jets. Everyone then fights on their own, as described below. Two squadrons that meet head-on have only a moment before they are inside the 900 m minimum range of AI missiles, so the first pass is mostly a matter for the cannon.
- **It forms up again** after three seconds without a hostile within 5 km, and looks for its next goal.

| Squadron | Goal |
| --- | --- |
| Enemy | The first and every other one come for you. The rest go after the nearest allied squadron away from you, and for you once none is left |
| Allied, beside you | Circles you at 1.5–2.5 km, and meets enemies that come within 10 km of you |
| Allied, elsewhere | The nearest enemy squadron, above all one that is coming for it, but rather not one that others are after already |

Enemies only go elsewhere if you have allies to spare, which takes more than four of them. Survivors keep their squadron in the next round, and replacements arrive in new ones. The constants at the top of the script set all distances. Campaign missions do not use squadrons. They direct each jet with [orders](#orders-for-ai-jets).

### Pilot behavior

| AI skill | Pursuit and breakaway | Dodges a missile | Extra time holding full lock, 30% less against you | Cannon bursts |
| --- | --- | --- | --- | --- |
| Novice | Follows old sightings, retreats for 5.5 s and reacts late to the ground while chasing | Never | 4.5 s | Rare, within 420 m |
| Pilot | Leads turns, opens space for 2.8 s when outmaneuvered and anticipates terrain | 50% | 1.85 s | Regular, within 790 m |
| Veteran | Between Pilot and Ace in everything, breaks for 2.1 s | 65% | 1.35 s | Regular, within 830 m |
| Ace | Cuts across the flight path, breaks for 1.4 s and anticipates terrain | 80% | 0.85 s | Frequent, within 875 m |
| Devil | An Ace with every number 5% better, who also flies [with the AoA limiter off](#the-maneuvers-of-a-devil) and fires missiles from any distance | 84% | 0.81 s | Frequent, within 919 m |

Allied and enemy aircraft share the [pilot profiles](../scripts/ai/enemy_pilot.gd). They supply stick, throttle, brake and trigger inputs to the same jet scene as the player. Each jet uses its aircraft's handling, stall and energy model, cloud effects, terrain collision, seeker range, cooldowns and reload. Only their ammunition is unlimited. Every rank above Novice estimates pullout distance from speed, descent angle, roll and pitch performance, and terrain ahead. They have no ground immunity.

Every rank above Novice rolls once for each missile it notices. On a success the pilot stops chasing and turns across its path until it loses track or detonates. Dodging beats most shots from the side or head-on. A missile from behind is only shaken by a hard turn that starts early enough.

**Throttle.** Pilots fly flat out on afterburner toward any target farther than 2.5 km away, where missiles start to lock, whether it is you or an AI jet (`CHASE_RANGE`). Closer in, they match its speed to stay behind it, and brake for tight turns.

**Turning.** Pilots roll until their target is above them and then pull, because [pushing the nose down](#aircraft-handling) is slower. They only push toward something less than 17 degrees off the nose, or while rolling upright to get away from the ground. `PUSH_ANGLE` sets the limit. Once they fly straight, they roll upright within about three seconds, also while chasing someone. In a turn they keep their bank. `STRAIGHT` sets the turn rates that separate the two.

**Breaking off.** An enemy has to leave the chase after one to three attacks, chosen at random each time. A cannon burst or a missile counts as one. It then turns away for 4 to 9 seconds, less for better pilots, or flies a climb, dive or sprint from the list below. Allies keep chasing. Attack runs on surface units end by themselves. A mission can set `breaks_off` to false on a pilot and decide this itself, as Broken Wing does while the ace hunts Heron.

**Overshooting.** A pilot 250 to 750 m behind a jet that flies at 720 km/h or less sometimes comes in too fast on purpose, whether that jet is you or another AI jet. It holds its fire, shoots past about 30 m beside it and ends up in front of its guns.

- **How often:** 35% every six seconds, and 50% in place of another way for an enemy to break off.
- **Once past,** most pilots light the afterburner and run. A Devil passes more slowly and rears up into a cobra, which puts it back behind in three to four seconds.
- **AI jets help it along.** One with a chaser that close behind sometimes eases off to 540 to 670 km/h for 6 to 10 seconds, and the chaser then goes for it 70% of the time. The jet that was passed turns on the one that passed it. They do not slow down like this for you.
- **Who does not:** jets that follow orders such as a route, a formation or an escort, bombers, and pilots whose `breaks_off` a mission has turned off.

In a minute of 8 against 8 this happens two to four times among Pilots, Veterans and Aces. Novices rarely get close enough. The `OVERSHOOT` and `SLOW` constants in the pilot script set all of it.

**Near misses.** Enemies chasing you also fire short bursts that streak past you on purpose. These rounds never hit, cost no ammunition and do not count as attacks. The `PAST` constants set how often and from how far.

**Fights between AI jets** last longer because their cannon and missiles do half damage to each other. Damage to you and to ground and naval units is not reduced. See `DUEL_DAMAGE` in [target.gd](../scripts/weapons/target.gd).

#### Ground attackers and bombers

`tactics` in the [aircraft catalog](../scripts/player/aircraft_catalog.gd) decides who flies an aircraft. Without it, that is the fighter pilot described above.

**`attack`**, for the A-10C: the [attack pilot](../scripts/ai/attack_pilot.gd) goes for hostile ground and naval units within 8 km by itself, one after another, mostly with the cannon. Several of them spread over the targets. While there is a target, this pilot fights no jets and runs from fighters that come after it. With nothing to attack on the ground, it dogfights like everybody else, as well as the aircraft allows.

| AI skill | Notices a fighter | Runs for up to | Then attacks for at least | Cannon from |
| --- | --- | --- | --- | --- |
| Novice | 1.5 km | 11 s, almost straight | 6 s | 900 m |
| Pilot | 2 km | 7 s, low and weaving | 11 s | 1300 m |
| Veteran | 2.15 km | 5.8 s, low and weaving. Destroys air defenses first, like the ranks above | 13.5 s | 1450 m |
| Ace | 2.3 km | 4.5 s, low and weaving hard. Destroys air defenses first | 16 s | 1600 m |

On the way over a target it also drops four of its [bombs](#special-weapons), as soon as they would land there. `bomb_gap` and `bomb_error` in the same table set how often, from every 26 s for a Novice to every 12 s for an Ace, and how far they stray.

**`bomb`**, for the B-29: the [bomber pilot](../scripts/ai/bomber_pilot.gd) flies level over one hostile surface unit after another and lays a carpet of 24 [bombs](../scripts/weapons/bomb.gd) across each. It reloads for 22 seconds and comes around again. Up to four bombers that start close together fly as a box and drop together. They keep the height they start at. A bomb does up to 8 points of damage within 40 m, and only to hostile surface units. Better pilots scatter their bombs less.

The B-29 never dogfights. Its five [turrets](../scripts/weapons/turrets.gd) each cover their own arc and fire at the nearest hostile jet within 1300 m. About 5% of their rounds hit (`HIT_CHANCE`), whatever the skill. The player can never fly an aircraft marked `ai_only`.

#### Preset moves

Between attacks, pilots of every rank fly a preset move for spectacle. They hold fire during it. A pilot with a missile shot building or a target in gun range ahead waits before starting one, and a dodge or a pullout cancels it.

| Move | What it looks like | Novice odds | Pilot odds | Veteran odds | Ace odds | Devil odds |
| --- | --- | --- | --- | --- | --- | --- |
| Climb | Flies straight, then pulls up hard for 3–5 s | 12% | 21% | 22% | 23% | 25% |
| Dive | Flies straight, then plunges for 3–5 s and levels off | 8% | 17% | 20% | 23% | 25% |
| Roll | Corkscrews through one full roll. Better ranks may do two, and Devils three | 24% | 17% | 16% | 15% | 17% |
| Low pass | Drops to the ground and follows it for 1–2 s | 8%, 140 m up | 17%, 95 m up | 20%, 78 m up | 23%, 60 m up | 25%, 57 m up |
| Sprint | Leaves the dogfight on full afterburner for 5–8 s | 16% | 17% | 14% | 12% | 8% |
| Cruise | Flies straight and does nothing for 1–1.5 s | 32% | 12% | 8% | 4% | Never |
| Time between moves | | 8–14 s | 14–24 s | 16–27 s | 18–30 s | 18–30 s |

Moves that do not fit are left out: no climb near the ceiling, no dive without 700 m above the highest summit, no sprint without an opponent. The same move never comes twice in a row.

The seventh move answers a missile. A pilot who does not dodge may **slow almost to a stall** instead, with the nose raised. The chance is 60% for Novices, 25% for Pilots, 28% for Veterans and 30% for Aces, and better pilots speed up again sooner. It is a showy mistake more often than an escape, and Devils never make it.

The odds and timing are in `PROFILES`. Shared durations are constants in the same script.

#### The maneuvers of a Devil

A pilot whose profile has `stunts` turns the [AoA limiter](#aoa-limiter) off in a dogfight. That is only the Devil, who never flies an aircraft without the [Wingbreak](#aoa-limiter). `best_for()` in [enemy_pilot.gd](../scripts/ai/enemy_pilot.gd) holds that rule for the menus, the generals and every mission: ask for a Devil in such an aircraft, and an Ace flies it. The [maneuvers](../scripts/ai/stunts.gd) use the same controls as yours, 3.5 to 7 seconds apart, and each has its situation:

| Move | What it looks like | When |
| --- | --- | --- |
| Cobra | Rears up until it flies belly first, hangs there and drops back onto its course | A chaser within 480 m, or about to overshoot a slower jet |
| Kulbit | Flips nose over tail once around without leaving its course | The same, and with a chaser within 950 m |
| J-turn | Rears up, swings around on its tail and comes back the way it came | A chaser 480 to 950 m behind, or a target far behind |
| Hook | Lies on its side and snaps the nose across the turn, firing once it points at the target | A target to the side, 160 to 650 m away |

After a cobra the Devil looks back. If its opponent is still behind and will not fly past within a second (`COBRA_PATIENCE`), it lights the afterburner and runs.

A maneuver needs enough speed and 550 m of room below, and gives up when the ground or a stall comes near. Turning away from the ground always goes first.

In the duels of the [special weapon checks](../tests/specials.gd) a Devil does about 19% more damage to an Ace than it takes, averaged over 12 runs of 24 duels. Single runs differ widely, from 81% to 168%. The reach and length of the hook, `HOOK_RANGE` and `HOOK_TIME`, change this the most.

### Large battles

Battles of up to 24 AI jets run every aircraft in full. Beyond that, [air battle](../scripts/world/air_battle.gd) keeps the nearest 24 to 32 complete, plus your target, anything chased by a complete missile and jets marked `keep_detailed`. The rest are distant jets:

- **Same pilot and flight model.** `far_step()` in the [jet controller](../scripts/player/jet_controller.gd) runs them at 20 Hz for up to 480 distant jets. The rate falls gradually to about 10 Hz at 1000.
- **Drawn in batches.** Each aircraft type is one MultiMesh, using a [simplified mesh](../scripts/world/far_jet_mesh.gd) merged and simplified when the battle loads. Shaders move jets between steps, so motion stays smooth.
- **Lighter effects.** Distant jets have no engine or cannon audio, tracers, vapor or physics body. Their missiles follow the same guidance and damage rules without nodes. Missiles aimed at you are always complete.
- **Radar.** Distant contacts appear as short strokes and are not pinned to the edge of the scope.

Measured on an RTX 4060 laptop with an i7-13620H at 1440p Ultra, 300 v 300 ran at 76 to 92 fps, and 100 v 500 and 500 v 500 at 67 to 76 fps. The CPU sets the limit. `DETAILED`, `MAX_STEPS` and `PLAYER_HUNTERS` are the main settings to adjust.

### Extending the setup menu

The [setup menu](../scripts/ui/endless_menu.gd) reads the [aircraft catalog](../scripts/player/aircraft_catalog.gd) and [pilot profiles](../scripts/ai/enemy_pilot.gd). Add aircraft under `assets/models/aircraft/` with unique IDs. Register a new skill in `Skill` and `PROFILES` to offer it on both sides. Its `threat` value sets its weight in the balance estimate, where Novice is 1. The optional profile field `name` overrides the title derived from the enum key. Keep IDs and enum keys stable across releases. Saved flights use those identifiers so list ordering can change safely.

[Endless setup](../scripts/world/endless_setup.gd) validates settings, expands flights into spawn slots and defines the classic Progressive mix separately. Adding a new selectable tier leaves the mix unchanged until you explicitly tune `_progression()`.

## Battlegrounds

Endless Dogfight, Endless Warfare and Free Flight take place on a map, at a date and time, and under clouds of your choice. The endless modes ask for them after the teams. `war` in `MAPS` says whether armies, fleets or both fight there in [Endless Warfare](WARFARE_GUIDE.md#which-map-has-what). Each mode remembers its own choice.

| Map | What it is like |
| --- | --- |
| **Archipelago** | About a hundred green islands in a warm sea, the largest over 20 km long and up to 580 m high |
| **Open Ocean** | No land at all, so nothing to hide behind |
| **Farmland** | A plain of fields, hedges, woods, villages and lakes, with three rivers and wooded hills up to 340 m |
| **Highlands** | Snowy mountains up to 1900 m, a lake that runs through the whole map, and winding valleys to hide in |

Each map is a square of 90 by 90 km. Land or sea goes on past that limit without an end, so you never see an edge.

A preset fills in the date, the time and the clouds together, and every value can still be changed. The sky behind the menu shows the result. Low decks start you above the clouds.

**Time passes in the endless modes:** a whole day takes 30 minutes of play, starting at the chosen hour. `DAY_MINUTES` in the battleground script sets this. **Cycle** on the page turns it off for that mode, and the chosen hour stays. It is on by default. Free Flight and missions stay at their hour.

[battleground.gd](../scripts/world/battleground.gd) lists the maps, clouds and presets, and the [page](../scripts/ui/battleground_menu.gd) builds itself from those lists:

- **A new map** needs a [stage](#stages) with `latitude` and `longitude`, an entry in `MAPS`, and a picture at `assets/ui/maps/<ID>.webp`.
- **A new preset** is one line in `PRESETS`. The checks make sure that each preset suits its name on every map, so add the height you want the sun at to `sun_limits` in the [battleground checks](../tests/battlegrounds.gd).
- **IDs are saved**, so keep them stable. Unknown ones fall back to the defaults.

Missions ignore all this and keep the stage, hour and clouds of their own scene. To try a combination without the menu, start the scene of either mode with `-- --map=highlands --clouds=storm --hour=18.5`.

## Campaign missions

Choose **Campaign** in the main menu, then a mission and your aircraft. **Shakedown** is a short example mission with three phases, **Live Fire** shows every ground and naval unit, and **Broken Wing** is a complete mission of about five minutes. Objectives are listed under the score, an amber diamond in the view and on radar shows where to go, and the aircraft does not respawn.

A mission fails when you are shot down or crash, a protected aircraft is lost, time runs out, or you stay outside the map for 15 seconds. The warning counts down, and coming back resets it. The report then offers **Retry from Checkpoint** and **Restart Mission**, which are also in the pause menu. Winning saves the best score and time to `user://campaign.cfg`, separate from the settings.

### How a mission is built

To add one, follow the [mission guide](MISSION_GUIDE.md). This section is the reference.

A mission is a script in `scripts/missions/` that extends [mission_world.gd](../scripts/world/mission_world.gd), and a scene that sets its `mission_id` and `stage`. Add it to `MISSIONS` in [campaign.gd](../scripts/autoload/campaign.gd) to list it in the menu.

`_phases()` maps phase names to the functions that start them, in order. `next_phase()` moves on, and after the last phase the mission is won.

**Each phase must set up everything it needs**, because a checkpoint can enter it directly:

- `start_player()` places the player only when the phase is entered directly.
- `add_objective()` keeps the state of an objective that already exists. Optional objectives that are still open at the end count as missed.
- `add_unit()` returns the named jet if it is still flying and spawns it otherwise.
- `save_checkpoint()` goes first. It stores the phase, score, time and objectives, but no aircraft. `has_failed()` tells whether an objective was missed, for example the one about keeping a wingman.

| Trigger | Fires when |
| --- | --- |
| `on_area()` | The player is within a horizontal distance of a point |
| `on_reached()` | A unit is within a distance of a point |
| `on_timer()` | Some seconds have passed |
| `on_destroyed()` | A group is gone, or only `left` of them remain |
| `on_health_below()` | A unit is below a share of its hull and not lost yet |
| `on_signal()` | Any other signal is emitted |

A trigger fires once unless its `repeats` is set, and stops when its phase ends. `protect()` and `limit_time()` add failures to the current phase, and `mark()` sets the marker. The HUD shows the name and hull of every protected unit below the objectives.

- **Make battles feel bigger with reinforcements.** Call `on_destroyed()` with `left` set and send the next `add_squadron()` while the last few jets are still fighting.
- **In callbacks, use `unit("name")`** instead of a variable holding a jet. The jet may be gone by then, and `unit()` returns null.
- **Named units stay complete.** Jets from `add_unit()` keep their model and physics body in a large battle, however far away they are. Squadrons do not.
- **Set `max_health`** on any AI jet or surface unit to make it tougher or weaker. This also repairs it.
- **To find positions**, press **F3** in flight and **F4** to copy them. Only debug builds have this [readout](../scripts/ui/position_readout.gd).
- **To test any phase directly**, run `godot --path . -- --mission=shakedown --phase=egress`. Wins from such a run are not saved.

### Orders for AI jets

A new jet fights on its own. To direct it, call one of these on its `pilot`:

| Order | What the pilot does |
| --- | --- |
| `follow_route(points)` | Flies over each point in turn without fighting. Optional arguments set the arrival radius, speed and looping |
| `attack(target)` | Fights only this jet or surface unit until it is lost |
| `escort(unit)` | Flies beside the unit, or circles above a [surface unit](#ground-and-naval-units). Fights hostile jets within 2.5 km of it, and returns when they are gone or 3.5 km away |
| `hold_formation(leader, offset)` | Holds a position without fighting. X is right, Y up and Z behind |
| `patrol(unit)` | Flies to a unit from any distance without fighting, flat out or at a given pace. Circles a friend, and goes straight for a hostile |
| `go_free()` | Fights on its own again |

```gdscript
var pilot = unit("wingman").pilot
pilot.follow_route([Vector3(0, 900, -2000), Vector3(3000, 900, 0)])
on_signal(pilot.order_finished, next_phase)
```

- **When an order ends:** `order_finished` fires after the last point of a route, or once the target, unit or leader is lost. The pilot is free again by then. Giving a new order does not fire it.
- **What comes first:** avoiding the ground, dodging missiles and staying on the map. The order then resumes by itself. Novices avoid the ground under orders, during preset moves until they are level again, and whenever they have nobody to fight. Only a Novice chasing an opponent of their own choice reacts too late.
- **Holding fire:** set `hold_fire` to stop a pilot from shooting. It works with every order and stays set until you clear it.
- **Preset moves** are only flown when free or attacking a jet.
- **Route points** count as reached at any height, because jets climb over hills on the way. Points too close to the ground are raised to 260 m above it. Points less than 450 m from the edge of the map or 300 m from the ceiling are moved inside, with an error in the log.
- **Attacking the player** counts toward the limit of two hunters. An ordered jet replaces one that chose the player itself. If both are under orders, it circles until a place is free.

Orders work the same for complete and distant jets.

### Radio lines

Keep everything a mission says in one table, return it from `_lines()`, and queue a line with `say("id")`. [Subtitles](../scripts/ui/subtitles.gd) have their own place at the bottom of the screen, so `hud.show_message()` stays free for gameplay.

```gdscript
const LINES := {
	"bandits": {"from": "OVERWATCH", "side": RADIO.Side.COMMAND, "text": "Two bandits to the north."},
	"splash": {"from": "VIPER 2", "text": "Splash one!", "priority": RADIO.Priority.CHATTER},
}
```

| Field | Meaning |
| --- | --- |
| `from`, `text` | Speaker and line. Both go through `tr()` |
| `side` | `ALLY` by default, `ENEMY` or `COMMAND`. Sets the speaker's color |
| `priority` | `NORMAL` by default, `CHATTER` or `URGENT` |
| `seconds` | Time on screen. Without it, the length of the text decides |
| `voice` | Optional sound file. The line lasts at least as long as the recording, and works without the file |

- **Urgent lines cut in.** An interrupted normal line starts over afterwards. Call `radio.clear()` first when events have overtaken the old lines.
- **Chatter is dropped** if it repeats within 12 seconds, waits longer than 3 seconds or is interrupted.
- **To wait for a line**, use `on_signal(say("bandits").finished, next_phase)`. Dropped lines also emit `finished`, so a mission never gets stuck.

Sounds play on the `Music`, `Voice` and `SFX` buses. Set `bus` on every new audio player. Music drops by 6 dB while someone speaks. So far only the main menu has music.

### Cutscenes

A [cutscene](../scripts/missions/cutscene.gd) films the running world with its own camera:

```gdscript
var scene := CUTSCENE.new()
scene.add_shot(4.0, "player", Vector3(-26, 5, -52), Vector3(-15, 3, -34), "player")
play_cutscene(scene)
on_signal(scene.finished, next_phase)
```

`add_shot()` takes the length, the unit the camera moves with, its offset at the start and end, and the unit to look at. Offsets are relative to the unit's heading: X is right, Y up and Z behind. Use `""` instead of a unit to give places in the world. Optional arguments shift the aim and change the field of view. Units are `"player"`, names from `add_unit()`, or jets put into `scene.cast` by name.

- **During a scene** the HUD is hidden, nobody fires, missiles are removed and the player cannot be hurt. An autopilot holds the player's course, or flies the points given to `fly_player()`.
- **Clocks wait**, both the time limit and the mission time. Triggers and `on_timer()` go on, so they can time events to the scene.
- **Skipping:** hold Enter, Space or **A** on a gamepad. The rest of the scene runs behind a black screen at 16 times the speed, with the same simulation steps. The world ends up exactly as if the scene had been watched, so a mission never has to handle a skip.
- **Keep it that way:** anything that changes the game during a scene must run in `_physics_process()` and use its `delta`, not real time.
- **A scene ends early** when its phase ends or the mission fails. It then gives everything back but does not emit `finished`.
- **Never set `pilot` on the player's jet.** It marks AI jets everywhere. `autopilot` is the separate control source for scenes.

## Ground and naval units

Missions place buildings, vehicles and ships with `add_surface(id, kind, position, compass, hostile)`. The height of the position is ignored, because units rest on the ground or the sea.

```gdscript
add_surface("sam", "sam", Vector3(-4180, 0, -1800), 120.0)
var depot := add_surface("home", "depot", Vector3(3350, 0, -3050), 20.0, false)
depot.max_health = 36.0
protect(depot, "the depot")
raider.pilot.attack(depot)
```

| Kind | Hull | Score | Shoots back |
| --- | --- | --- | --- |
| `depot` | 12 | 400 | No. Built from simple shapes until it gets a model |
| `tank` | 6 | 200 | No |
| `apc` | 3 | 150 | No |
| `aa` | 3 | 250 | Gun, up to 1.7 km |
| `sam` | 3 | 300 | Missiles, from 1.5 to 3.2 km, every 9 s |
| `patrol_boat` | 9 | 400 | Gun, up to 1.5 km |

[Endless Warfare](WARFARE_GUIDE.md) adds infantry, howitzers, destroyers, bunkers, trenches, bases, factories and more, built from simple shapes for now. They work in missions too, but only fight each other in that mode.

A missile does 3 points. A cannon round does 1 from the player, 0.8 from an allied jet, and 0.6 from an enemy jet or any surface unit.

- **Named units** work with `unit("id")`, `protect()`, `on_destroyed()`, `on_health_below()`, `on_reached()` and cutscenes, like jets. The world emits `surface_lost` when one is destroyed. The wreck stays, and ships sink.
- **Either side** can own any unit. Allied sites shoot at enemy jets, and allied units show in cyan on the HUD.
- **Routes:** `follow_route(points, loops)` drives or sails through the points. There is no path finding, so keep ships in open water. `route_finished` fires at the end.
- **Air defenses** fire at the nearest hostile jet they can see. Hills hide low flyers. Guns lead a jet that flies straight, so turning throws them off, and flares work against missiles.
- **Locks:** missiles need a full lock on every surface unit. Only balloons do without.
- **Fighter pilots leave surface units alone** unless given `attack()`. [Ground attackers and bombers](#ground-attackers-and-bombers) go for them by themselves. They then approach 700 m above the target, dive from 2.4 km, fire, pull out about 230 m above the ground and come around again. A run usually brings one missile hit per jet, about every 30 seconds.
- **In large battles** surface units stay complete and are always on the HUD and radar. Distant jets and their missiles fight them as usual, but pass through buildings. Put tall structures in the [stage](#stages) instead.

### Adding a unit

Put the model in `assets/models/ground/` or `assets/models/naval/` and add an entry to [surface_catalog.gd](../scripts/surface/surface_catalog.gd), which explains each field. The nose points along `-Z` and the origin lies on the ground or the waterline. These node names are optional:

| Node | Effect |
| --- | --- |
| `GunYaw`, with `GunPitch` and `Muzzle` below it | The gun turns to its target |
| `Radar` | Spins |
| `Wake...` | Leaves foam behind a moving ship |

The tank, APC, AA and SAM models are single meshes, so their turrets do not turn yet.

### What counts as a target

[target.gd](../scripts/weapons/target.gd) lists what jets and surface units have in common. Weapons, sensors and the HUD rely on that list instead of checking for a type. Use `is_aircraft` where jets differ.

The hull of a surface unit is a line with a radius around it, so hits on the bow of a long ship count. Keep `half_length + hit_radius` at least half as long as the model.

## Stages

A stage describes one map: its size, terrain, trees, light, fog and starting point. Stages are [Stage](../scripts/world/stage.gd) resources, edited in the inspector. `stages/archipelago.tres` is the default, 13.6 km across, which the campaign uses unless a mission scene sets another `stage`. The [battleground page](#battlegrounds) offers four others, each 90 km across. Its archipelago is `stages/islands.tres`.

To make a new one, duplicate the archipelago, change it, and create a scene whose root uses `flight_world.gd` or a mode script with your stage assigned. `tests/stages/strait.tscn` is a small working example. Open it and press **F6** to fly there.

**Terrain** comes from one of two sources:

- **Islands.** A list of centers, radii and peaks shaped by seeded noise. The height is a smooth function that the mesh follows to within 2 m.
- **A heightmap image.** Red is the height between `heightmap_low` and `heightmap_high`, and north is up. Select **Image** as the import type and prefer EXR, since 8-bit files only hold 256 heights. Heights match the mesh exactly. Keep the edges below the sea, or turn on `mirrored`: the land then goes on as its own mirror image, without a seam or an end. Leave about 20 km between the `half_width` and the edge of the land, so nobody gets to see the same hill twice.

**Objects** come from an optional scene. Every `StaticBody3D` on collision layer 1 is solid and must stay where it is. An [obstacle map](../scripts/world/obstacle_map.gd) records the outline and top of each collision shape for code that cannot use physics:

- A shape blocks everything from the ground up to its top, including the air under a bridge. Build large structures from several simple shapes, so each part gets its own height.
- All ranks above Novice climb over objects from five seconds away. Tests cover a tower 310 m high. Novices do not look ahead while chasing an opponent and can hit them, as with the ground.

| Height function in [terrain.gd](../scripts/world/terrain.gd) | Returns | Used for |
| --- | --- | --- |
| `sample_height()` | The ground itself | Placing trees, gates and balloons |
| `clearance_height()` | The ground or the object on top of it | Impacts of distant jets, missiles and wrecks, and squad spawns |
| `safe_height()` | The same, with objects 50 m wider | Pullouts and low passes |

**Fog** is set for a High view distance and the other levels of that option scale it. The same color and density reach the scenery, the sea, the horizon and other jets. The sea mirrors the stage's own sky colors. Above 1500 m the haze thins out as the camera climbs, or the ground would vanish from high up. See `thinning()` in the [daylight](../scripts/world/daylight.gd) script, and set its `haze` instead of the fog density of the environment. `cloud_cover` on the root of a scene sets the clouds and, with them, adjusts the haze, the waves and the light.

**Size.** The flight area is a square, and `half_width` is the distance from the center to each side. The largest supported value is 50 km. Above 15 km a stage counts as `wide`, which changes how fights work there:

- Enemies start [10 to 50 km away](#endless-dogfight), and the gates of Free Flight stand 2.5 times farther apart.
- `radar_range` is how far you can hold a target. The wide maps use 60 km. The radar zooms by itself, and target markers reach 15 km instead of 6.5 km.
- AI pilots pick opponents within 10 km, set by `AI_RADAR` in [targeting](../scripts/weapons/targeting.gd). Farther away they fly straight to the player at top speed.

Other things to know about size:

- The camera draws 70 km ahead, so nothing appears suddenly.
- `resolution` should grow with `terrain_size`. It is 32 times a power of two, up to 2048. The campaign's archipelago has 53 m cells and the wide maps have 64 m cells.
- `trees` is a density, so it does not depend on the size.

On an i7-13620H a whole world builds in 0.7 to 0.8 s on the wide land maps and in 0.35 s over the open ocean.

## Land and sea

**Ground.** The [terrain shader](../shaders/terrain.gdshaderinc) blends meadow, forest, rock and sand by height and slope. Meadow, rock and sand are aerial scans, and the forest is a generated canopy. A second texture adds gullies and spurs to the lighting that the mesh is too coarse for. Far away each layer switches to a larger scale, so no pattern repeats in view.

- **Detail follows the camera.** [Ground mesh](../scripts/world/ground_mesh.gd) covers everything in view with 300 to 350 copies of one flat patch. Each step outward doubles the size of its cells. The shader lifts the patches to the heights of the map, and blends one size into the next so nothing pops or leaves a gap. Nearby the picture matches the solid ground to the centimetre.
- **Trees and houses** stand in squares of 1 km that come and go around the camera, built by [scenery](../scripts/world/scenery.gd). Trees show up to 4.2 km away and houses up to 8 km. Each instance finds the ground in its [shader](../shaders/planted.gdshaderinc), so a new square costs the CPU almost nothing.
- **Forests** grow where `forest_cover()` in the [forest rule](../shaders/forest.gdshaderinc) says. Ground and trees share it, so the trees always stand on the forest floor.
- **Snow** lies above `snow_line` and slides off slopes steeper than `snow_slope`. It covers the trees too.
- **Farmland** covers low, even ground when a stage has `fields`. One 12 km pattern of fields repeats across the plain. Near the ground the shader draws rows, hedges and roads from `fields`, and far away it uses the colors in `field_colors`. `field_spots` places the trees and the houses, which are scenery without collision.
- **Rivers and lakes** are the sea showing through land below 0 m. Use a `sea_state` of 0.5 or less to remove the surf, and turn off `beaches`.
- **Patches** more than 8 m under water are solid but not drawn, because the sea is opaque. This saves shading ground nobody sees.

**Sea.** The [ocean shader](../shaders/ocean.gdshader) draws one looping recording of waves at four sizes. A size that has become too small to see turns into roughness, so the sea neither shimmers nor repeats from high up. Its reflection uses the same [sky function](../shaders/sky_color.gdshaderinc) as the skybox. `water_color` sets how deep the blue is and `sea_state` how rough the water is.

The textures and the wide land maps come from bake scripts that need Python, NumPy and Pillow. With Numba as well, each land map takes half a minute to a minute and a half. Without it, they take far longer. Afterwards open the editor or run `godot --headless --import`, or the game keeps using the old version:

```powershell
python assets/terrain/source/bake.py ground
python assets/terrain/source/bake.py relief
python assets/ocean/source/bake.py
python stages/source/bake.py islands
python stages/source/bake.py highlands
python stages/source/bake.py farmland
python stages/source/bake.py fields
```

The first downloads its scans from Poly Haven when they are missing.

[Scenery check](../tests/scenery.gd) captures fixed views of the sea, the land and the sky and reports GPU time. It needs a graphical renderer. Run it alone when measuring:

```powershell
godot --path . res://tests/scenery.tscn -- --out=C:/some/folder --quality=3 --size=2560x1440
```

`--only=sea_low,land_mid` limits the views, `--hours=6.5,12,22` repeats them at other times, and `--hide=ocean` leaves a part out to see its cost. `--map=highlands` tours another map, `--clouds=storm` changes the weather, and `--presets` repeats the views in every preset. Every tour ends with `HIGH_VIEWS`, from the climb up to the ceiling.

On an RTX 4060 laptop at 1440p Ultra, the GPU takes 2.6 to 3.7 ms for these views of the archipelago, 1.5 to 2.1 ms for the ocean, 3.0 to 4.8 ms for the farmland and 2.7 to 4.3 ms for the highlands. A dogfight of 192 AI jets runs at about 95 to 115 frames per second on every map, limited by the CPU.

## Date and time

[Daylight](../scripts/world/daylight.gd) owns the sun, the moon, the sky and the light they give. A stage works in one of two ways:

- **Fixed sun.** `hour` is -1, the default. The sun stays at `sun_angles` with the stage's own colors. The campaign does this unless a mission names an hour.
- **Clock.** The [battleground page](#battlegrounds) does this for its two modes. For a stage of your own, set `hour`, `date`, `latitude` and `longitude`. The [ephemeris](../scripts/world/ephemeris.gd) then works out where the sun, the moon and the stars really stood, and how full the moon was.

The height of the sun decides the colors. From 24 degrees up they are the stage's own. Below that they blend through the `HOURS` table in the daylight script, down to night. One light casts all shadows: the sun by day, and the moon after dark. `SHADOW_STEPS` in the [flight world](../scripts/world/flight_world.gd) keeps the first shadow map short, so that jets near the camera cast sharp shadows on themselves.

| To do this | Use |
| --- | --- |
| Give a mission its own hour on a shared stage | `hour` on the root of its scene |
| Change the hour while flying | `world.set_time(18.5)` |
| Change the date as well | `world.daylight.set_date(2026, 12, 24, 22.0)` |
| Let time pass | `day_minutes` before the world is built, as the endless modes do, or `world.daylight.clock_speed = 60.0` for an hour each minute |
| Ask whether it is dark | `world.daylight.is_night()` or `sun_height()` |

Hours are solar time at the stage's longitude, without time zones. To try one:

```powershell
godot --path . res://scenes/flight/free_flight.tscn -- --hour=18.5
```

- **Night is brighter than real**, so the ground can be read. `NIGHT_AMBIENT`, `MOON_ENERGY` and the first rows of `HOURS` set how much. Add light there rather than exposure, because the Mobile renderer has too few steps in the dark and would show bands.
- **New effects** that are not lit by the engine must multiply daylight by the shader globals `air_sun` and `air_sky`, or they will glow at night. Things that give off light must not.
- **Bad weather** dulls the sun and the sky by `gloom`, which comes with the clouds.
- **Not there yet:** lights on aircraft and buildings, and AI pilots that see less at night.

## Looks and exposure

A [look](../scripts/world/look.gd) decides how the finished picture is graded. It names a LUT, which is a table that turns every color into another, and sets how far auto exposure may go. Looks are files in `looks/`, edited in the inspector. **High Noon** is the look of the game: deep blue skies, cool shadows and clean white light.

| To do this | Use |
| --- | --- |
| Give a map its own look | `look` in its stage |
| Give a scene or a mission its own look | `look` on the root of the scene, which goes before the stage |
| Change it during a mission | `change_look(preload("res://looks/storm.tres"), 4.0)` fades over four seconds |
| Return to the one it started with | `change_look()` |
| Do the same outside a mission | `world.set_look(look, seconds)` |
| Try one, or see none at all | `-- --look=high_noon` or `-- --look=none` on the command line |

A new change may begin while another is still fading. Both the colors and the exposure go on from what is on screen.

**To add a look:**

1. Make the LUT with the [bake script](../assets/luts/source/bake.py), in one of three ways. Each writes a PNG to `assets/luts/` along with its import settings.
   - Add a function to `LOOKS`, next to `high_noon()`, and run the script with its name.
   - Run it with a `.cube` file from another program to convert that.
   - Run it with `neutral` for an unchanged strip. Paste that into a screenshot taken with `--look=none`, grade the whole image in any editor, cut the strip out again and save it under a new name.
2. Let Godot import it. A strip you saved yourself has to be imported as **Texture3D** with as many horizontal slices as the image is high, and one vertical slice.
3. Duplicate `looks/high_noon.tres`, and set its `title` and `lut`.

- `strength` mixes the LUT with the original colors. `after_dark` is the share of it that is left at night. High Noon keeps half, so that sunsets stay warm.
- **Auto exposure** brightens dark views and darkens bright ones, like an eye that gets used to the light. `brighten` and `darken` limit it in stops, and 0 turns it off. `exposure` shifts everything, for a gloomy or a glaring mission.
- [Color grading](../scripts/world/color_grading.gd) does the work. `COMPENSATION` sets how much of a difference is evened out, and `TO_BRIGHT` and `TO_DARK` how fast. Exposure is measured against an ordinary view at that hour and in that weather, so a night stays dark and a storm gloomy.
- The [light meter](../scripts/world/light_meter.gd) replaces the auto exposure of the engine, which the Mobile renderer does not have. It measures the 3D view before the HUD is drawn.
- **The HUD and the menus keep their colors**, because they are drawn after the look.
- Call `grading.settle()` when the camera jumps, or the picture will take a moment to adapt.

## Aircraft handling

The [aircraft profiles](../scripts/player/aircraft_catalog.gd) follow a [community data sheet](https://docs.google.com/spreadsheets/d/1BKWbxQ8D6JemnWy4QNVH3Kn1WwUVxyXw7yZbXjsaCow/htmlview) of Ace Combat 7, scaled to this map. AI pilots fly the same numbers. The F-35A uses its F-35C, and the others have an exact match, except for the J-20, which the sheet lacks. It is meant as a slightly weaker F-22A. That one would reach 1498 and 2012 km/h here. Its handling is set just above the F-35A instead, because the sheet's F-22A turns less well than its F-35C.

| | F-35A | J-20 | MiG-21bis | F-14A | F-15C | MiG-29A | Typhoon | A-10C |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Best pitch rate, normal / High-G, deg/s | 32 / 48 | 33 / 49 | 28 / 40 | 30 / 45 | 30 / 46 | 30 / 43 | 31 / 47 | 25 / 32 |
| Roll / yaw rate, deg/s | 80 / 8.6 | 81 / 8.7 | 69 / 6.6 | 73 / 7.3 | 77 / 7.0 | 76 / 7.6 | 78 / 7.6 | 53 / 7.7 |
| Best turning speed, up to, km/h | 720 | 742 | 612 | 742 | 824 | 742 | 742 | 450 |
| Top speed, normal / afterburner, km/h | 1339 / 1818 | 1458 / 1966 | 1210 / 1688 | 1339 / 1850 | 1548 / 2077 | 1314 / 1818 | 1393 / 1915 | 851 / none |
| Nose rate with the AoA limiter off, deg/s | 198 | 218 | none | none | 180 | 218 | 206 | none |

The A-10C and the B-29 are tuned by feel. The A-10C stalls at 158 km/h and has no afterburner. The B-29 reaches 540 km/h and turns very slowly.

Two things differ from Ace Combat 7 on purpose. Its MiG-21bis pitches 8% and rolls 28% faster than its F-35C, while here the F-35A keeps an edge. All of its jets also roll much faster.

The sheet has no match for control weight, throttle response, energy bleed in turns and stall behavior. Those values are tuned by feel, between the F-35A and the MiG-21bis for most of the newer jets.

**Pitching down** turns at 60% of these rates, and High-G turns only work while pulling up. This holds for every jet, so the quick way to turn in any direction is to roll and pull. `PITCH_DOWN_RATE` in the flight controller sets it.

Gravity and air resistance matter moderately. The constants sit at the top of the [flight controller](../scripts/player/jet_controller.gd):

- **Dives** build speed, up to 12% above the afterburner top speed. Drag bleeds the excess off after you level out.
- **Climbs** cost speed. On afterburner even a near-vertical climb holds more than 90% of top speed. At idle throttle, steep climbs approach the stall.
- **Height** barely matters. Every jet turns and rolls the same all the way up. Only acceleration weakens, from 6000 m upward and by 15% at the ceiling.
- **The ceiling** is the stage's `ceiling`, 12000 m unless it says otherwise. That is about where players report that Ace Combat 7 forces a stall, a little below its hard limit near 13000 m. Above it the HUD warns, top speed drops by 18%, and the nose is pushed down harder with every metre. Even a vertical climb ends about 650 m higher.
- **Top speed** is approached gradually, because thrust fades over the last 400 km/h.

### AoA limiter

The move you fly with the limiter off is called the **Wingbreak**. Only the F-15C, F-35A, J-20, MiG-29A and Typhoon can do it. Give it to another aircraft only if that is decided for it.

Normally a jet flies where its nose points. While `limiter_off` is held, pulling up swings the nose at `post_stall` radians per second, from the flight profile, and the flight path only follows at about a third of that. `aoa` is the angle between the two, and exactly 0 in normal flight.

- **Turning:** an F-35A points its nose 90 degrees away in 0.6 s, where a High-G turn takes 3.4 s. Its flight path gets there after 1.4 s. Near top speed the nose swings at half the rate.
- **Speed** bleeds off with the angle, fastest when the jet flies broadside (`POST_STALL_DRAG`). Holding on for about 3.3 s ends in a stall. The limiter comes back on by itself then, and stays on until the jet has recovered.
- **Only pulling up** does this. Pushing with the limiter off turns as slowly as with it on. It only brings a raised nose back to the path quickly, and stops it there. The rudder is quicker as well, but only once a pull has raised the nose (`POST_STALL_RAISED`). The flight model enforces this, so it holds for Devils too.
- **Letting go** brings path and nose together again.
- **Gun, rockets and missiles** leave along the nose, and the camera stays with the flight path.

The HUD shows **AOA LIMITER OFF** and the angle. The `POST_STALL` constants in the [flight controller](../scripts/player/jet_controller.gd) hold for every jet. A `post_stall` of 0 keeps the limiter on for good, and the button and both triggers together do nothing special then. That is also what a model without an entry in the catalog gets. `can_wingbreak()` in the catalog tells them apart.

Every aircraft that can do it has a `post_stall`, and the **Post-stall** bar in the hangar shows it as a share of `POST_STALL_MASTER`. Devils read the same number, so their maneuvers adapt to whatever they fly. Pick the value of a new aircraft by its kind:

| `post_stall` | Hangar bar | For |
| --- | --- | --- |
| 0 | 0 | All that cannot do it, such as the A-10C, F-14A, MiG-21bis and B-29. The default for a new aircraft |
| 3.1 to 3.45 | 62 to 69 | American fighters, modest at it: F-15C, F-35A |
| 3.6 to 3.8 | 72 to 76 | Agile European, Russian and Chinese fighters: Typhoon, MiG-29A, J-20 |
| 4.3 to 5.0 | 86 to 100 | Reserved for the Sukhois, the masters of it. None is in the game yet |

### Swing wings

The F-14A sweeps its wings from 20 to 68 degrees by itself. They start to move at 190 m/s (684 km/h) and are fully back at 400 m/s (1440 km/h). Sweep changes the look only. Its handling profile already covers both ends.

- The [aircraft model](../scripts/player/glb_jet_model.gd) turns the wings at up to 15 degrees per second, about twice the real rate, and eases in and out. The `WingSweep` animation in the model file is not used.
- As the wings go back, the flaps lock first, the spoilers lock at 62 degrees, and the tail loses travel. At 68 degrees the tail lies under the wing and would cut into it at full deflection. The `FLAP_LOCK`, `SPOILER_LOCK`, `TAIL_LIMIT` and `TAIL_TRAVEL` constants set this.
- Wingtip trails and wing vapor follow the wingtips. The damage display on the HUD sweeps too.
- Distant jets in large battles do the same in the [far_jet shader](../shaders/far_jet.gdshader), directly from airspeed.

### Adding an aircraft

Put the `.glb` in its own folder under `assets/models/aircraft/`, such as `aircraft/F15C/`, and describe it in `KNOWN_MODELS` in the catalog. A second paint scheme only needs `variant_of`, an ID, names and a description. Moving parts are found by node name, listed in `PARTS` in the aircraft model, and must have their hinge along local X. Draw its damage display in [airframe_icon.gd](../scripts/ui/airframe_icon.gd). Without one it uses the F-35A's. List what the hangar should point out under `features`.

Its flight profile needs a `post_stall`, which sets how good it is [with the AoA limiter off](#aoa-limiter). Use 0 unless it is meant to have the Wingbreak.

These optional fields make an aircraft more than another fighter:

| Field | Meaning |
| --- | --- |
| `health` | Hull points, 6 without it. The player gets three times as many |
| `flare_gap` | Seconds between two bursts of flares, 4 without it |
| `flare_pairs` | Pairs of flares in a burst, 3 without it |
| `gun` | What differs from `GUN`: rounds, rate of fire, spread, damage, sound. `heavy` adds a long flame, smoke, recoil and fountains of earth |
| `special` | Its [special weapon](#special-weapons), as what differs from `SPECIAL` |
| `sounds` | What differs from `ENGINE_SOUNDS` |
| `tactics` | `attack` or `bomb`, see [ground attackers and bombers](#ground-attackers-and-bombers) |
| `turrets` | The arcs and barrels of its turrets. The model needs a `..._Yaw` node with a `..._Pitch` node in it for each |
| `ai_only` | Never offered to the player |

Nodes called `Prop_...` and `Fan_...` spin.

`Bay_Main_L` and `Bay_Main_R` are the doors of a weapon bay under the belly, as on the J-20. They snap open whenever a missile or bomb leaves and close about a second after the last one. This is only for show and never delays a shot. Put `hardpoint_offsets` right below them. The J-20 also has doors on its sides, `Bay_Side_L` and `Bay_Side_R`, which stay closed, and the `BayDoors` animation in its file is not used.

Every current model has landing gear, but it is optional. The aircraft model looks for two nodes. `Gear_Down` holds the legs, wheels, wheel wells and open doors, and `Gear_Up` the closed doors. Only one of them shows, and in flight that is always `Gear_Up`. With gear the aircraft stands on its wheels in the hangar, and without it on jacks. Keep the bottom of every tyre at the same height and nothing below it, because `wheel_height()` and the shadows under the wheels are measured from there. Nothing else has to change.

The Mobile renderer has no ambient occlusion of its own, so it is baked into the models. Run the [bake script](../assets/models/source/bake_ao.py) on a new or changed model, then let Godot reimport it:

```powershell
blender -b --factory-startup --python assets/models/source/bake_ao.py -- assets/models/aircraft/F15C/F15C.glb
```

It needs Blender 5 and takes well under a minute. The script changes the `.glb` itself: painted surfaces get a second texture layout and an occlusion texture, and the gear gets darker vertex colors. Gear with textures, as on the J-20, gets an occlusion texture of its own instead. Running it again replaces the earlier bake. `OCCLUSION_IN_SUN` in the aircraft model sets how much of it shows in direct light.

## Special weapons

Every aircraft you can fly has a second weapon next to its cannon and standard missiles, described under `special` in the [aircraft catalog](../scripts/player/aircraft_catalog.gd) and fired by [special_weapon.gd](../scripts/weapons/special_weapon.gd). A standard missile does 3 points of damage, and an AI fighter has 6.

| Aircraft | HUD | Weapon | Stock | Damage | What it does |
| --- | --- | --- | --- | --- | --- |
| A-10C | UGB | Mk 82 bombs | 100 | 8 | One with each press, for ground and naval units. Four are ready at a time |
| F-14A | LAAM | AIM-54 Phoenix | 30 | 6 | Locks two targets up to 10 km away, steers wide |
| F-15C | SAAM | AIM-7M Sparrow | 40 | 6 | Ignores flares, but only follows while the target is inside the circle |
| F-35A | 4AAM | AIM-120 AMRAAM | 80 | 3 | Locks up to four targets and fires at all of them at once |
| J-20 | 4AAM | PL-15 | 80 | 3 | The same as the AIM-120 of the F-35A |
| MiG-21bis | RKT | S-5 rockets | 480 | 1.2 | 16 unguided rockets that burst near a jet |
| MiG-29A | QAAM | R-73 Archer | 40 | 3 | Locks 48 degrees off the nose within 2.2 km, turns hardest and tries again after a miss |
| Typhoon | HVAA | Meteor | 45 | 4.5 | Flies at 1900 m/s, twice as fast as a standard missile |

- **Switching:** X selects the special weapon or goes back to the standard missiles (`special_selected`), and the missile button fires whichever is selected. A frame on the HUD marks it. Every flight and respawn starts with the standard missiles.
- **Locking** needs no button, but only happens while the weapon is selected. An amber diamond closes in on each target in reach and turns red when the lock is complete. Your selected target comes first. Without a lock the weapon does not fire, and the HUD says why.
- **Sights:** while selected, a circle marks where the bombs would land, and a square where the rockets would pass.
- **Stock** comes back with a repair or respawn, and in Endless Dogfight after every cleared round.
- **AI jets** have no special weapons, except for the bombs of the A-10C. They drop four at a time (`AI_BOMBS`).

Adding one takes only data. `kind` is `missile`, `rocket` or `bomb`, and the comment above `SPECIAL` explains every field.

## Reading the flight HUD

The lower-left radar rotates with your heading. To save time its marks update 20 times a second (`RADAR_RATE` in the HUD) and are drawn in a few batches, over a grid that is drawn once. Each ring marks another sixth of the range above the scope, so a kilometre at 6 km. Over the wide maps the range changes by itself between 6, 20 and 60 km, whichever is the smallest to show a hostile. Cyan triangles show allied headings and a cyan **ALLY** marker identifies the aircraft in view. Red triangles point along enemy headings, squares mark practice balloons, and a white circle identifies your selected target. White darts are missiles, whoever fired them. One that chases you stays at the edge of the scope while it is farther out. Hollow symbols at the edge show the bearing of contacts beyond the visible grid, up to the same range.

The lower-right **GUN** and **MSL** counters show remaining ammunition. **MSL** counts the whole stock, while the two missile symbols beside your aircraft show what is ready to fire. Each rail reloads separately in three seconds, filling in amber and turning green when loaded. **RLD** appears while both rails are empty. Spending the last missile brings a fresh stock with the next reload.

**FLR** shows **READY** in green or the remaining cooldown in amber. Flares are ready immediately after respawn.

Within 2 km of a target ahead, the **GUN** reticle shows where rounds fired now will pass relative to it, allowing for its speed and current turn. Put the reticle on the target rather than the nose. It turns amber when a round would hit, and jumps a little with every round you fire.

The small **W** shows where the nose points, with the pitch ladder and horizon around it. It drifts off center while the camera catches up in a turn, and leaves the view when you look around. With no target in gun range, aim with the W. Enemies have thin green boxes, and the selected target has soft red brackets with a ring that closes as the seeker locks. When that target is out of view, a green arrow near the W shows which way to turn. It points as you see it from your seat, so roll until it points up, then pull.

**DMG** starts at 0% and reaches 100% at destruction. Red fills your aircraft's silhouette from tail to nose as the hull takes damage. The player has three times the hull points of an AI jet of the same type, regardless of difficulty: 18 against 6 in a fighter, and 30 against 10 in an A-10C. A B-29 has 18. Your cannon hits cost one point, those of an enemy 0.6, and a missile hit costs three. From full health, the sixth missile destroys a player in a fighter and the second an AI fighter. An A-10C survives three missiles and falls to the fourth, or to the tenth with you in it.

### Area map

Click the right stick or press **N** to open a [large map](../scripts/ui/area_map.gd) in the middle of the view, and again to close it. North is up. It shows the whole flight area with its limit in amber, whatever the range of the radar: you in white, hostiles in red, allies in cyan, practice balloons in amber, and a white circle around your selected target. A number beside a mark says how many jets fly there together.

The area is divided into nine by nine squares, **A1** in the northwest to **I9** in the southeast: letters run from north to south, numbers from west to east. On a 90 km map each side is 10 km long. Your own square is slightly brighter, and **AREA** over the right corner of the radar always names it, with the map closed too. `sector()` in [stage.gd](../scripts/world/stage.gd) gives the name of the square at any point, for radio lines or objectives, as in `stage.sector(unit("convoy").global_position)`.

The game goes on while the map is open. It covers the sights, so speed and altitude move to its sides, and warnings appear on top of it. It closes when you are shot down or a cutscene begins. The [shader](../shaders/area_map.gdshader) draws the ground from the height map of the stage, so a new map needs no picture for it.

`underlay` lets a mode draw below the marks, and `width` shows only the middle of the area. Endless Warfare uses both for the front, and shows its units as groups.

### Taking hits

Every hit on your jet tilts the view, rocks the visible aircraft and rumbles the gamepad, if that was the last device you used. A cannon round gives a short, sharp jolt. A missile knocks the airframe a few degrees off, and the shaking dies away in about a second. Your flight path and aim are not disturbed. The `BUFFET` and `KNOCK` constants in the [flight controller](../scripts/player/jet_controller.gd) set the strength and settling time, and `HIT_TILT` in the [camera rig](../scripts/player/camera_rig.gd) sets how far the view tilts.

The HUD jolts, tears and loses lines for a moment too, briefly for cannon rounds and for just over a second after a missile. The [glitch shader](../shaders/hud_glitch.gdshader) is only attached during that time. Tune it with the `GLITCH` constants in the [HUD](../scripts/ui/hud.gd).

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
| Pitch up / down | S / W or Down / Up arrows | Left stick back / forward |
| Roll left / right | A / D or Left / Right arrows | Left stick left / right |
| Yaw left / right | Q / E | LB / RB |
| Throttle / airbrake | Shift / Ctrl | RT / LT |
| Cannon / missile | F or right click / Space or left click | A / B |
| Switch between standard missiles and special weapon | X or middle click | X |
| AoA limiter off, while held | V, or Shift and Ctrl together | RT and LT together |
| Release flares | G | LSB / L3 (click left stick) |
| Show or hide the area map | N | RSB / R3 (click right stick) |
| Chase or cockpit camera | C | Back / Select |
| Select target / track it with the camera | Tab tap / hold | Y tap / hold |
| Next call for support in Endless Warfare | T | Y while the area map is open |
| Radio in Endless Warfare | B, then 1 to 3 | D-pad down, then a direction |
| Landing gear in Endless Warfare, once cleared to land | H | D-pad up |
| Free look | | Right stick |
| Toggle mouse steering | M | |
| Respawn after crash | R | Back / Select |
| Pause | Esc | Start |

## Menus, hangar and loading

The game starts in the [boot scene](../scripts/ui/boot.gd), which only raises the loading screen. Each page of the main menu prepares a sortie in `Global.sortie`, the hangar launches it with `Global.launch_sortie()`, and every step goes through the loading screen.

- **Style:** every page extends [menu_page.gd](../scripts/ui/menu_page.gd), which has the title, the margins, the row of buttons at the bottom and helpers for labels, buttons and panels. Fonts and control styles are in the [theme](../assets/ui/theme.tres), and colors in [style.gd](../scripts/ui/style.gd). Solid orange marks the button in focus or the main action. Use the theme variations `Title`, `Heading`, `Caption`, `Entry` and `Primary` before you set a size or a color by hand.
- **Main menu:** the [battle behind it](../scripts/world/menu_sky.gd) is a real one. On each side fly two Devils in fighters, an Ace in an A-10C, ten Pilots and a B-29, and two groups fight on the ground or at sea. [menu_battle.gd](../scripts/world/menu_battle.gd) picks the cast, the map, the date, the time and the clouds for every visit. Maps, kinds of light and weather take turns, so none returns before all others were shown, and nights always have a moon. To see a certain one, run `godot --path . res://scenes/ui/main_menu.tscn -- --map=highlands --clouds=storm --hour=18`.
  - **Place:** [menu_armies.gd](../scripts/world/menu_armies.gd) looks for low ground with room for two lanes, in which groups of Endless Warfare meet without generals or sectors. A lost group is replaced out of sight. `center` of the stage moves a small flight area there, which keeps the fight together on a 90 km map. A low `CEILING` keeps it under the clouds.
  - **Camera:** it only follows the four Devils and the two Aces, one at a time, from below and behind, in line with the target. Over a target on the ground it looks down instead. When that jet is lost or has had nobody to fight for a moment, the camera glides to the one with the best fight, chosen by `_rate()`. Replacements enter behind the camera.
  - **Left alone:** after `IDLE_TIME` without input, the front page of the [menu](../scripts/ui/main_menu.gd) fades out. Any input brings it back, and that first press does nothing else.
  - **Speed:** `MOST_DETAILED` sends most Pilots to the cheap path for distant jets, see `most_detailed` in [air_battle.gd](../scripts/world/air_battle.gd). `shows_markers` is off, since those belong to a HUD.
- **Battleground:** [one page](../scripts/ui/battleground_menu.gd) serves both open modes. It previews the light, clouds and waves of the choice in the sky behind the menu, and restores them when you go back.
- **Hangar:** the [stage](../scripts/world/hangar_stage.gd) builds the hall and films the aircraft. `features` in the catalog lists the shots as a part of the aircraft, a title and a text. `_plan_shots()` places the camera for each part from the size of the aircraft, so new models need no camera work.
- **Loading:** call `Loading.go(path, title, detail, files)` instead of `change_scene_to_file()`. It reads the scene and `files` in the background, then holds the new scene paused while [warm_up.gd](../scripts/fx/warm_up.gd) draws every combat effect once. It lifts when frames take an even time, or after five seconds at the latest. Add new effects to the warm-up, or their first use may stutter. Headless runs skip the screen and change the scene at once.

## Graphics settings

The settings page and the pause menu share one [list of tabs](../scripts/ui/settings_list.gd): Display, Graphics, Game and Controls. Everything applies at once and is saved.

- **Display:** mode, monitor, resolution, render scale, V-Sync, frame rate limit, brightness and the FPS counter. The resolutions are those of `RESOLUTIONS` in [Settings](../scripts/autoload/settings.gd) that fit the monitor and have its shape. Godot does not switch the mode of a monitor, so a lower resolution in fullscreen draws the 3D view smaller and stretches it. The HUD and the menus stay sharp.
- **Graphics:** the presets Low, Medium, High and Ultra, and nine options that they set. Changing one of them makes the preset **Custom**.

[graphics.gd](../scripts/world/graphics.gd) lists the options, their choices and the presets. To add one:

1. Add it to `OPTIONS`. The page, the presets and the saved file pick it up from there.
2. Read `Settings.graphics.<id>` where it takes effect, in `on_graphics_changed()` of a node in the `graphics` group. The call also comes while the game is paused.

What the options cost at 1080p on an Intel UHD, where a frame on High takes 17 to 23 ms: clouds about 6 ms, trees 2 to 4 ms and shadows 2 ms. Nearly everything else grows with the number of pixels.

**Performance check.** The [check](../scripts/ui/benchmark.gd) runs before the first menu on a new computer, and from the settings page at any time. It looks at the highlands from two fixed cameras with eight jets in the air and no limit on the frame rate, for about 12 seconds in all. It recommends the highest preset that reaches `GOAL`, 60 FPS, with a quarter to spare. If not even Low does, it also measures Low at half the size and works out the largest render scale that will do. The player can choose any preset from the results.

To see a first start again, rename `user://settings.cfg`.

## Scene and code map

| Area | Ownership |
| --- | --- |
| App and preferences | [Main menu](../scripts/ui/main_menu.gd), [hangar](../scripts/ui/hangar.gd) and [loading screen](../scripts/autoload/loading.gd) lead into a flight. See [Menus, hangar and loading](#menus-hangar-and-loading). [Pause menu](../scripts/ui/pause_menu.gd) handles continuing, restarting, returning to the menu, and editing settings. `Settings` registers input actions at startup and saves preferences to `user://settings.cfg`. See [Graphics settings](#graphics-settings). |
| Run and objectives | [Flight world](../scripts/world/flight_world.gd) builds the [stage](#stages), player, HUD, and pause overlay and handles enemy spawning and losses. [Free Flight](../scripts/world/free_flight.gd) owns the gates and practice targets. [Endless Dogfight](../scripts/world/endless_dogfight.gd) owns squadron placement, round progression, and resupply. [Endless Warfare](../scripts/world/endless_warfare.gd) owns operations, calls and the radio, and its [front](../scripts/warfare/front.gd) runs the war below, see [its guide](WARFARE_GUIDE.md#how-it-is-built). [Mission world](../scripts/world/mission_world.gd) runs [campaign missions](#campaign-missions). `enemy_lost` reports hostile jets and `aircraft_lost` every AI jet. `_squad_poses()` and `_wing_poses()` place formations for any mode. [Global](../scripts/autoload/global.gd) stores the active jet references and run counters. [Campaign](../scripts/autoload/campaign.gd) holds the mission list, checkpoint and saved progress. |
| Flight and camera | [Jet scene](../scenes/player/jet.tscn) wires the [flight controller](../scripts/player/jet_controller.gd), camera, collision hull, gun, launcher, sensor, and hardpoints. The controller applies [aircraft profiles](../scripts/player/aircraft_catalog.gd) to every jet and owns throttle and energy, local-axis attitude, stall recovery, High-G turns, boundary assistance, damage, crash, and respawn. [Camera rig](../scripts/player/camera_rig.gd) owns chase, cockpit, free look, target tracking, camera shake, terrain avoidance, and the crash orbit. [Jet model](../scripts/player/glb_jet_model.gd) loads the airframe and animates control surfaces, swing wings, afterburners, and vapor. |
| Weapons and targets | [Targeting](../scripts/weapons/targeting.gd) selects and tracks contacts, tests line of sight, and accumulates seeker lock separately from tracking. [Cannon](../scripts/weapons/gun_system.gd) fires along the nose and draws tracers from alternating muzzle markers. Player rounds travel with their tracers, and `predict_impact()` places the HUD reticle. Whether an AI round hits is settled as it is fired, but its tracer follows the target and does the damage on arrival. `strike_point()` in [target](../scripts/weapons/target.gd) decides what a round hits. [Launcher](../scripts/weapons/missile_launcher.gd) owns hardpoints, ammo, cooldown and reload. [Special weapon](../scripts/weapons/special_weapon.gd) does the same for the one of each aircraft, with its own locks, see [Special weapons](#special-weapons). [Missile](../scripts/weapons/missile.gd) advances each physics tick and checks collision along its travel segment plus target proximity. `aim_point()` and `fuse_radius()` give jets their exhaust and a six-meter fuse, and every other target its center and 15 meters. `PLAYER_HIT_SCALE` and `ENEMY_HIT_SCALE` adjust both, along with the blast, which reaches 8 m from the hull of a jet. [Balloons](../scripts/world/target_drone.gd) are bobbing practice targets with three hit points by default. |
| Terrain and rendering | [Terrain](../scripts/world/terrain.gd) builds a [stage](#stages) from seeded islands or a heightmap, with a height field for collision, [ground](../scripts/world/ground_mesh.gd) whose detail follows the camera, and [trees and houses](../scripts/world/scenery.gd) around it. Gates, balloons, and enemy formations reuse its height sampling. [Ocean](../scripts/world/ocean.gd) follows the player out to the horizon, and [daylight](../scripts/world/daylight.gd) lights it all. See [Land and sea](#land-and-sea) and [Date and time](#date-and-time). Both modes and the menu share the [sky shader](../shaders/sky.gdshader) and the [cloud layer](../scripts/world/cloud_volume.gd), whose density also drives light buffeting and speed loss. See [Clouds](#clouds). |
| Feedback | [HUD](../scripts/ui/hud.gd) draws flight instruments, radar, target markers and lock, weapons, messages, and score. [AudioBank](../scripts/autoload/audio_bank.gd) caches and plays sounds. See [Sound](#sound). [Explosion](../scripts/fx/explosion.gd) and [spark](../scripts/fx/spark.gd) build transient effects. [Bullet holes](../scripts/fx/bullet_holes.gd) mark the paint where cannon rounds struck, stay on the falling wreck, and go when the jet is repaired. |

## Clouds

There are two layers. Drifting cumulus sits between 1350 m and 3100 m. High above it, between 8600 m and 9800 m, lie thin streaks of ice cloud along the wind, which blows four times as fast up there. They are at most 4.5% as dense as cumulus, so jets fly through them nearly undisturbed, and they cast no shadows.

Their shapes come from three tiling noise textures in `assets/clouds/`, built by a [bake script](../assets/clouds/source/bake.py) that needs Python, NumPy and Pillow. Run `python assets/clouds/source/bake.py weather` to rebake one of them, then let Godot reimport it.

`set_cover()` sets how much of the sky they fill: three numbers for the cumulus and one for the high layer. The shader globals `cloud_cover` and `cloud_high` and the script hold the same numbers, which [battlegrounds](#battlegrounds) take from `cover` and `high` in `CLOUDS`. Even a low deck leaves about a quarter of the sky open.

Each frame is drawn in four steps:

1. The [march](../shaders/cloud_march.gdshader) renders the clouds into a buffer at 34% to 60% of the screen resolution and blends it with the reprojected previous frames. Its noise is only meant to be seen after about 15 frames of blending. High cloud takes a few steps of its own in the same pass. Cumulus is drawn up to 36 km away, and up to 60 km seen from high up.
2. The [shadow map](../shaders/cloud_shadow.gdshader) records how much sun gets through the layer over 22 km around the camera. It updates every sixth frame.
3. The [god rays](../shaders/cloud_rays.gdshader) follow each view ray through the air at a quarter of the resolution and record how much of it the sun reaches, using the shadow map below the layer and a short march inside it. The Low preset skips them.
4. The [composite](../shaders/cloud_composite.gdshader) lays clouds, shadows and god rays over the opaque scene. Aircraft inside the layer get their own short march, so they sink into cloud at the right depth.

Things to know when changing them:

- **Transparent effects draw after the clouds** and have no depth for the clouds to test. Every new effect shader should include [clouds.gdshaderinc](../shaders/clouds.gdshaderinc) and multiply its opacity by `cloud_veil()`, or it will shine through cloud. Use [glow.gdshader](../shaders/glow.gdshader) for simple additive light.
- **Shape changes go in two places:** `cloud_density()` in the include and `density_at()` in the script. The cloud check below fails if they differ.
- **God ray strength** is `RAY_ENERGY` in the script for lit air and `ray_shade` in the composite for shaded air. `CLOUD_HAZE` in the include sets how quickly shafts build up with distance.
- **Reflection probes** must exclude `RENDER_LAYER`, because the composite only suits the main camera.
- **Cost** is set by `QUALITY` in the script: buffer scale, step length, step limit, light samples, god ray steps and steps through high cloud.

[Cloud check](../tests/clouds.gd) captures fixed views, reports frame times and compares the two densities at every level of cover. It needs a graphical renderer. Run it alone when measuring:

```powershell
godot --path . res://tests/clouds.tscn -- --out=C:/some/folder --quality=3 --size=2560x1440
```

On an RTX 4060 laptop at 1440p Ultra, whole frames in these views take 3 to 5.6 ms. God rays account for about 0.2 ms of that.

## Smoke, tracers and vapor

- **[Smoke columns](../scripts/fx/smoke_column.gd)** rise from destroyed surface units. Buildings and ships, three in ten vehicles and every crashed bomber burn with a tower instead: flames at the foot and smoke that climbs several hundred metres, visible from 10 km and more. No more than `MAX_TOWERS` burn at a time.
- **[Smoke trails](../scripts/fx/missile_trail.gd)** serve missiles, flares, wrecks and damaged jets, chosen by `kind`. Jets start to smoke at `SMOKE_HEALTH` in the flight controller. The player's own smoke is thinner and fades before it reaches the chase camera. Distant ones do so within `SMOKE_RANGE` of the view, while no more than `MAX_SMOKE` jets are smoking. Each puff is placed once, then the [smoke shader](../shaders/smoke_trail.gdshader) grows, lights and fades it as a small volume.
- **[Tracers](../shaders/tracer.gdshader)** have a core bright enough to trigger the environment glow, plus a halo of their own, because the Low preset turns glow off. They keep a minimum width on screen so distant rounds stay visible. The A-10C and the turrets of the B-29 also have a [muzzle flame](../shaders/muzzle_flame.gdshader), which thins out close to the camera to keep the cockpit view clear.
- **[Wing vapor](../shaders/wing_vapor.gdshader)** is a volume over the wings that appears in hard turns. Wingtip trails start at lower G. The `VAPOR` constants in the [flight controller](../scripts/player/jet_controller.gd) set the speeds and G loads. Damp air near cloud makes both appear sooner.

## Spotting other jets

Allied and enemy jets carry extra light so they stand out against cloud and sea. The player's own aircraft and falling wrecks do not.

- **Rim light** in cyan for allies and red for enemies grows from barely visible within 250 m to full strength at 1100 m. Colors, strength and range are at the top of [jet presence](../shaders/jet_presence.gdshaderinc).
- **Thinner haze.** Jets get 40% of the fog that scenery gets at the same range, set by `FOG_SHARE`. The fog itself comes from the [stage](#stages).
- **Engine glow and sun glint** are [sprites](../shaders/jet_spark.gdshaderinc) that never shrink below a few pixels. The glow has a team-colored halo, brightens with afterburner and is weaker from ahead. The glint flashes when the wings line up to mirror the sun.
- **Wingtip trails** of AI jets start at lower G and last 1.4 seconds. See the `AI_TRAIL` constants in the [aircraft model](../scripts/player/glb_jet_model.gd) and `AI_TIP_VAPOR_G` in the flight controller. In large battles they fade out by `VAPOR_RANGE`.

Complete jets use the [hull shader](../shaders/jet_hull.gdshader) and distant ones use [far_jet](../shaders/far_jet.gdshader). Both include the same file, so change the look there to keep jets from flickering when they switch. The `teams`, `teams_far`, `teams_batch`, `teams_vapor` and `glint` views of the effect check show the result.

Effects must not call the global random functions while a fight is running. Gameplay rolls such as flare diversion share that stream, so use a separate `RandomNumberGenerator`.

[Effect check](../tests/effects.gd) captures each effect from fixed viewpoints and needs a graphical renderer. `--only=launch,guns_side` limits the views. `surfaces` shows the moving parts of every airframe. `sweep` and `sweep_batch` show the F-14A at three airspeeds, complete and as a distant jet. The `hit` view also prints `PASS` or `FAIL` for whether a hit on the player ever whites out the screen:

```powershell
godot --path . res://tests/effects.tscn -- --out=C:/some/folder --quality=3 --size=2560x1440
```

On an RTX 4060 laptop at 1440p Ultra, full wing vapor adds about 0.3 ms. Flying through 16 smoke trails at once adds about 4.5 ms. At 1080p High, 32 damaged jets smoking ahead add about 0.3 ms.

## Sound

Engine, weapon and impact sounds are WAV files in `assets/audio/`, built by a [synthesis script](../assets/audio/source/synthesize.py) that needs Python and NumPy. Edit a sound's function there, run `python assets/audio/source/synthesize.py <name>`, and let Godot reimport the file. AudioBank generates warning tones and interface sounds itself.

- **One-shots in the world** go through `AudioBank.play_at()`. `reach` is the distance in metres at which the sound starts to fade. Up to 24 play at once, and a nearer sound replaces the farthest. A limiter on the Master bus prevents clipping.
- **Impacts** differ for ground, sea, airbursts and missile hits. Set `surface` on the [explosion](../scripts/fx/explosion.gd) before adding it to the scene. A destroyed jet explodes audibly at once, burns as it falls, then explodes again.
- **Size** of the blasts is set by the constants at the top of the explosion script, for near and distant jets alike. A blast right beside the camera stays smaller, so it does not white out the view.
- **[Flybys](../scripts/fx/flyby.gd)** shift the engine pitch of AI jets and missiles, and play a rush of air when one passes close to the camera at high relative speed.
- **Engines** differ by aircraft. Jets roar, the A-10C has the hum and whine of its turbofans, and the B-29 four radial engines and propellers.
- **Cannon** fire is a loop held while the trigger is down, followed by an echo. Enemy rounds crack as they pass the camera, thud into the ground and clang on the hull. Hits on you use their own sounds, four alternating `armor_strike` recordings for cannon rounds and `airframe_crunch` for missiles, and play at full volume. The hit marker tone only confirms your own hits.
- **Cockpit warnings** come from [cockpit_feedback.gd](../scripts/ui/cockpit_feedback.gd), a child of the HUD: a voice, a tone and a vibration for each. `RANK` decides which one is spoken, and `PATTERNS`, `TONE` and `REPEAT` hold the rest. It follows the flight path, including the current turn, to where it meets the ground: **Pull up** comes 2.5 s before that, and **Terrain** up to 5 s before high ground ahead. **Low speed** comes 10% above the stall speed of the aircraft, or 1.5 s before the stall if it loses speed quickly, and **Over stress** on the angle between the nose and the flight path. Other scripts call `post()`, as [landing.gd](../scripts/warfare/landing.gd) does for the gear and the approach. The recordings are in `assets/audio/cockpit/`. They and the tones there are not built by the synthesis script.

## Conventions and coupling

- The jet points along local `-Z`. Positive `Y` is up. Positions are in metres and speed is in metres per second internally. The HUD converts speed to km/h.
- Flight integration and weapon updates run in physics ticks. Gate scoring samples the jet in the gate's local aperture during the world's frame update. The visual ocean sits at sea level and the jet controller handles the low-altitude crash.
- Collision bits are `1` for terrain, `2` for the player and allies, `4` for missiles, and `8` for balloons and enemy jets. Surface units use `1` plus the bit of their side, so they are solid. All jets collide with terrain. Player and allied weapons query `targets` with mask `9`. Enemy weapons query `friendlies` with mask `3`. Fighter pilots only select aircraft, unless ordered to attack a surface unit.
- Target acquisition, target persistence, and full lock are different states. A target can remain tracked out of the seeker cone. Inspect both the launcher and sensor when changing lock behavior, and both the camera and cannon when changing aiming.
- Outside the square set by the stage's `half_width`, `_homing_turn()` in the flight controller steers every jet back at up to 20 degrees per second, on top of the pilot's own input. AI pilots turn back 450 m earlier by themselves.
- Score and objective progress are in-memory run data. User settings persist across sessions.

## Verification

Run the [enemy flight and mode checks](../tests/enemy_ai.gd) directly after import. They cover every aircraft and its moving parts, the main menu and its backdrop, the hangar, the way into both modes, mixed and solo rosters, squad formations, balance warnings, saved settings, allied replacements, AI combat behavior, preset moves, flare diversion and cooldown, shootdown timing and impacts, combat sounds, squadron progression, and the round-20 resupply. The scene exits with a nonzero status for failed checks. Expect `ENEMY AI RESULT fail=0`. The [large battle checks](../tests/large_battle.gd) cover 1000 jets, switching between complete and distant aircraft, and wave changes. Expect `LARGE BATTLE RESULT fail=0`. The [stage checks](../tests/stages.gd) cover both terrain sources, fog, solid objects and the edge of the map. Expect `STAGES RESULT fail=0`. The [daylight checks](../tests/daylight.gd) compare the sun and moon with known events, such as the eclipse of April 8, 2024, and follow the light through a whole day. Expect `DAYLIGHT RESULT fail=0`. The [mission checks](../tests/missions.gd) cover phases, triggers, objectives, every failure, retries, saved progress and the mission menu. Expect `MISSIONS RESULT fail=0`. The [order checks](../tests/orders.gd) fly every order with all six fighters, complete and distant. They cover high ground, a tower, a missile dodge on a route, the hunter limit and story aircraft. Expect `ORDERS RESULT fail=0`, and one logged error for a route point off the map and one for an empty route. The [story checks](../tests/story.gd) cover the radio, cutscenes, pausing and unusual endings, and compare the whole world after watching and after skipping. Expect `STORY RESULT fail=0`. The [surface checks](../tests/surface.gd) cover ground and naval units, attack runs by every airframe and skill, air defenses, a battle with distant jets, and Live Fire. Expect `SURFACE RESULT fail=0`, and one logged error each for a tank at sea and a boat on land. The [Broken Wing checks](../tests/broken_wing.gd) go through every phase and checkpoint of that mission, let an AI pilot win it, and fly the example from the mission guide. Expect `BROKEN WING RESULT fail=0`. The [battleground checks](../tests/battlegrounds.gd) cover the choices and presets, the way through the menus and back, the ground and borders of each map, where enemies start, and a dogfight over each in which no Pilot or Ace may fly into the ground. Expect `BATTLEGROUNDS RESULT fail=0`. The [squadron checks](../tests/squadrons.gd) cover where both sides start, how well formations hold, when they break and form up again, battles away from the player, full throttle toward a target, and the area map. Expect `SQUADRONS RESULT fail=0`. The [heavies checks](../tests/heavies.gd) cover the A-10C and the B-29: hull, cannon, ground attacks, running from fighters, dogfights, orders, bombing, boxes of bombers, turrets, and all of it far from the camera. Expect `HEAVIES RESULT fail=0`. The [special weapon checks](../tests/specials.gd) cover the buttons, the AoA limiter of every aircraft, every special weapon, the bomb runs of the A-10C, the maneuvers of a Devil, and duels between neighboring ranks. Expect `SPECIALS RESULT fail=0`. The [warfare checks](../tests/warfare.gd) cover Endless Warfare, see [its guide](WARFARE_GUIDE.md#trying-and-testing). Expect `WARFARE RESULT fail=0`. The [cockpit warning checks](../tests/cockpit_feedback_check.gd) cover when each warning is spoken, which one goes first, and the vibration. Expect `failures=0`. Check every log for `SCRIPT ERROR`.

```powershell
godot --headless --path . --fixed-fps 60 res://tests/enemy_ai.tscn
godot --headless --path . --fixed-fps 60 res://tests/large_battle.tscn
godot --headless --path . --fixed-fps 60 res://tests/stages.tscn
godot --headless --path . --fixed-fps 60 res://tests/daylight.tscn
godot --headless --path . --fixed-fps 60 res://tests/grading.tscn
godot --headless --path . --fixed-fps 60 res://tests/graphics.tscn
godot --headless --path . --fixed-fps 60 res://tests/missions.tscn
godot --headless --path . --fixed-fps 60 res://tests/orders.tscn
godot --headless --path . --fixed-fps 60 res://tests/story.tscn
godot --headless --path . --fixed-fps 60 res://tests/surface.tscn
godot --headless --path . --fixed-fps 60 res://tests/broken_wing.tscn
godot --headless --path . --fixed-fps 60 res://tests/battlegrounds.tscn
godot --headless --path . --fixed-fps 60 res://tests/squadrons.tscn
godot --headless --path . --fixed-fps 60 res://tests/heavies.tscn
godot --headless --path . --fixed-fps 60 res://tests/specials.tscn
godot --headless --path . --fixed-fps 60 res://tests/warfare.tscn
godot --headless --path . --script res://tests/cockpit_feedback_check.gd
```

All but the daylight, grading and graphics checks accept a part to run on its own, so the parts can run side by side: `-- --part=airframes`, `combat`, `teams`, `turning`, `chase`, `overshoot`, `melee`, `acts`, `acts_f14a`, `acts_f15c`, `acts_j20`, `acts_mig29a`, `acts_typhoon`, `menu` or `modes` for the first, `skies` or `waves` for the second, `archipelago`, `strait` or `tower` for the third, `flow`, `failures`, `progress`, `shakedown` or `readout` for the fourth, `route`, `tower`, `dodge`, `formation`, `escort`, `attack` or `limits` for the fifth, `radio`, `scene`, `skip`, `trouble` or `crowd` for the sixth, `units`, `player`, `strike`, `defense`, `battle` or `mission` for the seventh, `phases`, `retries`, `flown` or `guide` for the eighth, `choices`, `menu`, `archipelago`, `ocean`, `farmland` or `highlands` for the battlegrounds, and `spread`, `approach`, `hunt`, `throttle` or `map` for the squadrons, and `rules`, `hull`, `gun`, `attack`, `flee`, `duel`, `bombs`, `squadron`, `boat`, `turrets`, `orders` or `far` for the heavies, and `input`, `limiter`, `path`, `weapons`, `rockets`, `bombs`, `ai`, `attackers`, `stunts`, `chase`, `far` or `ranks` for the special weapons. There `--level=DEVIL` limits `attackers`, `chase` and `ranks` to one skill, and `--seed=7` changes the dice.

The [grading checks](../tests/grading.gd) cover looks and auto exposure. Run them without `--headless` as well, which adds what only a graphics card can do: the color table and the light meter. Expect `GRADING RESULT fail=0`. The [graphics checks](../tests/graphics.gd) cover presets, saving, resolutions, the settings page and the advice of the performance check. Without `--headless` they also move the window over all monitors. Expect `GRAPHICS RESULT fail=0`.

Import a fresh copy first if it has no Godot cache. In that copy, temporarily add `Smoke="*res://tests/smoke.gd"` under `[autoload]` in `project.godot`, then run:

```powershell
godot --headless --path . --editor --import --quit
godot --headless --path . --fixed-fps 60 --quit-after 1500 res://scenes/flight/free_flight.tscn
```

Read the final `SMOKE RESULT` line. The harness reports failures in its output and the engine can still exit with code zero. [Screenshot harness](../tests/shots.gd) can be registered separately as `Shots="*res://tests/shots.gd"` in a test copy. Run it with a graphical renderer to capture the sky at different altitudes, the ocean, cockpit, and menu into `shots/`.

See [bug audit](BUG_AUDIT.md) for the observed baseline and reproduction details.
