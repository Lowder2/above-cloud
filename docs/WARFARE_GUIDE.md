# Endless Warfare guide

Endless Warfare is a war between two sides on land, at sea and in the air. Both armies push along a front, take sectors from each other and dig in. You fly for one of them. The war goes on without you, and what you do from the air decides who wins it.

This guide holds the rules, how the code is put together, and [what comes next](#what-comes-next). Numbers that are likely to change are named by their constant, not repeated here.

## The idea in short

1. The battlefield is divided into **sectors**, named ALPHA, BRAVO and so on. Each has buildings and defenders, and belongs to one side.
2. Each side has a **commander**, played by the computer. It earns supply from its sectors, buys **groups** of units with it, and sends them to attack or defend. It also [hires the pilots](#pilots-for-hire) of its side.
3. Groups march from sector to sector, fight what they meet, **capture** the sector, and **dig in** when they have to hold.
4. Groups in trouble **call you for support**.
5. Once your side holds most of the map, it storms the enemy **headquarters**. Take it, and the operation is won. The next one starts on a new layout with a stronger enemy. Lose yours and the same operation starts over.

## Which map has what

| Map | Land | Sea | Air |
| --- | --- | --- | --- |
| Archipelago | Yes | Yes | Yes |
| Farmland | Yes | | Yes |
| Highlands | Yes | | Yes |
| Open Ocean | | Yes | Yes |

`war` in `MAPS` of [battleground.gd](../scripts/world/battleground.gd) sets this. Land units cross rivers, lakes and straits by themselves in landing craft. That is slow, and units in landing craft or trucks take half as much damage again.

## Sectors

| Kind | Buildings | What it is good for |
| --- | --- | --- |
| Headquarters | Command post, bunkers, trenches, air defenses | New groups start here. Losing it loses the operation. Has an [airport](#airports) |
| Base | Barracks and hangars, a bunker, trenches, air defenses | New groups start here. Often has the second [airport](#airports) of a side |
| Factory | Factory, depot, trenches, an anti-air gun | More supply, for as long as the factory stands |
| Strongpoint | Bunkers and trenches | Blocks the way |
| Harbor (sea) | Two platforms with guns, patrol boats | The headquarters of a fleet. On a map without land, losing it loses the operation. Has a floating airport there |
| Platform (sea) | Platform with guns, a patrol boat | Supply, and a place for new ships |

**Capturing.** A sector falls to a group that stands in it for a while with no defender left: no hostile group nearby, and no bunker, trench or gun of the garrison still firing. Buildings that survive change sides. Destroyed ones are rebuilt one after another while no enemy is near.

**Bombing.** The first building in each layout gives the sector its purpose. Without its factory a sector pays no extra supply, and without its barracks or command post it raises no groups, until the building stands again.

**The last stand.** Nobody attacks a headquarters or harbor before holding twice as many sectors as the other side, on land or at sea (`_may_storm()` in [commander.gd](../scripts/warfare/commander.gd)). An operation is therefore won by taking the map, not by a lucky rush.

## Units

| Group | Units | Role |
| --- | --- | --- |
| Armor | 4 tanks, 2 APCs | Attacks |
| Infantry | 5 squads in trucks, 2 APCs | Holds ground. Squads get out of their trucks to fight and dig in fastest |
| Artillery | 3 howitzers | Shells from far behind the front |
| Flotilla | A destroyer, 3 patrol boats | Takes sea sectors and shells the coast |

One in four land groups of each side also has an anti-air gun (`ESCORTED` in [front.gd](../scripts/warfare/front.gd)). When it is lost, the next new group gets one.

Groups march in two staggered files. In a fight they spread out in a line, and armor that attacks forms a wedge. Vehicles raise dust on the move, or powder on snow, which shows from up to 7 km away. Howitzers and destroyers fire glowing shells in a high arc, red for the enemy and green for your side, that land in a large explosion and leave a column of smoke for about 20 seconds. Those that miss at sea throw up water.

### Air defenses

On land only anti-air guns and missile launchers shoot at aircraft, and at sea ships and platforms. Launchers only stand in bases (one) and headquarters (two). Fly at a group and you will usually find it without cover. Fly at a headquarters and you will not.

**They go easy on you.** So many defenses stand close together in this mode that each is a smaller danger to your jet than to an AI jet, and a smaller one than in the campaign. `AGAINST_PLAYER` in [surface_catalog.gd](../scripts/surface/surface_catalog.gd) holds the numbers:

- Guns fire just as many tracers in a burst, but spread them almost three times as wide and take twice as long to aim.
- Missiles turn at 55% of their usual rate and come at most every 16 s from each launcher.
- No more than two guns and one launcher go for you at a time. Those of a headquarters do not count toward that and have no limit.

On Huge, one straight pass over enemy troops at 260 m/s costs about 1 of the 18 hull points of a fighter, and one over a headquarters about 7. Weaving brings that down to about 3.

**Flak marks the front.** The same guns fill the sky around hostile AI jets with black puffs, up to 4.5 km away. A burst close to a jet costs it 0.1% of its hull. None go off within 300 m of you, and destroying the guns ends it. The numbers start with `FLAK_` in [front.gd](../scripts/warfare/front.gd).

### Digging in

A group digs in when it holds a place for some seconds, or when an attack is stuck against an enemy that is too strong. Infantry takes 14 seconds to dig foxholes and vehicles take 24 to push up a bank of earth. Cover is lost as soon as the group moves, and the holes stay in the ground. On the HUD and the map a line under the symbol of a group means that it is dug in.

### What hurts what

| Target | Cannon and rockets | Missiles | Bombs | Shells of ground units |
| --- | --- | --- | --- | --- |
| In the open | Full | Full | Full | Full |
| Dug in | Half | Full | Full | Half |
| Trenches | Half | Half | Full | Four fifths |
| Bunkers | A tenth | Half | Full | Four fifths |

**Two missiles destroy a tank and one any other vehicle**, squad or anti-air site, dug in or not.

**This is what bombers are for.** Bunkers and trenches stop an army for a long time, and bombs are the one weapon that ignores their cover: two that land on a bunker destroy it, against 11 missiles. The B-29 stays an AI aircraft. You escort your own bombers, shoot down the enemy's, or bring an A-10C and drop bombs yourself.

## How a commander thinks

Both commanders follow the same rules. Every few seconds each of them

1. earns supply and buys the next group, in a fixed order, at the base closest to the fighting,
2. sends the nearest groups to a sector that is under attack,
3. gives every other group a **post**, one of its own sectors on the front, and
4. attacks a neighbor of each post as soon as the groups there are strong enough, or after a while with somewhat less.

With a full army and full supply it spends the supply on a **push** instead: for 80 seconds its groups go on with their attacks against worse odds. Then it rests for at least as long (`PUSH_REST`), whatever the size of the army. That is what breaks up a front that has dug in.

Without you, two even armies take a sector from each other about every five minutes, and an operation can last well over half an hour. The player is meant to tip it.

## The war in the air

Each side keeps a few flights in the air and sends a new one some time after one is lost, so the sky stays busy. `FLIGHTS` in [warfare_setup.gd](../scripts/world/warfare_setup.gd) lists them for each setting, with the most jets each can have. Both sides always have the same number, 12, 18 or 24, and a budget in step with it:

- **Fighters** patrol in formation over the sector that is being fought for. [patrol_squadron.gd](../scripts/warfare/patrol_squadron.gd) is their [squadron](PROJECT_GUIDE.md#squadrons).
- **Attackers** (A-10C) go for ground units around it.
- **Bombers** (B-29) go for bunkers, factories and bases.

Two kinds of fighters come on top, and cost the general nothing:

- **Escorts:** every flight of bombers, even a single one, has two fighters beside it while it is in the air (`_escort()` in [air_wing.gd](../scripts/warfare/air_wing.gd)). They turn on whoever comes near the bombers, and a lost one is replaced after about half a minute.
- **Guards:** one Novice circles over each group of the army (`_guard_groups()`), but not over garrisons. A new one takes over after a minute or two. With huge armies that is up to 40 more jets for each side.

**Where they come from.** The general can call in most flights out of nowhere. They appear over an own sector close to the fighting, or beside the friend they are to guard, but never within 12 km of you (`SPAWN_FAR`) or right beside a hostile jet (`_entry()`). **Aces, Devils and bombers are the exception.** They take off from an airport, one after another, and circle over it until the whole flight is there (`is_heavy()` and `_gather()` in [air_wing.gd](../scripts/warfare/air_wing.gd)). If the general cannot wait, they leave at once and the rest follow: during a push, when a sector is about to fall, or with an enemy in the headquarters (`needs_haste()` in [commander.gd](../scripts/warfare/commander.gd)). Without an open airport they stay on the ground. Some of the other flights start from an airport as well, and the general makes up for their losses out of nowhere, a minute or so later.

**A bomber that is shot down falls all the way to the ground** and explodes there, which hurts every unit and every jet nearby, on both sides. Three in ten crews steer for a hostile unit on the way down, if there is one they can reach (`STEER_CHANCE` in [air_battle.gd](../scripts/world/air_battle.gd)).

After five to eight minutes in the air a flight goes home, lands jet by jet and gets ready for the next sortie.

### Pilots for hire

Novice, Pilot, Veteran, Ace and Devil say **how a pilot flies**. They are not difficulty levels. Who flies is up to the general of each side, and both follow the same rules (`# --- Pilots ---` in [commander.gd](../scripts/warfare/commander.gd)):

| Pilot | Price | Jets in a flight of up to four | Comes from |
| --- | --- | --- | --- |
| Novice | 10 | 4, and sooner than others | Anywhere |
| Pilot | 20 | 3 | Anywhere |
| Veteran | 32 | 3 | Anywhere |
| Ace | 50 | 2 | An airport |
| Devil | 75 | 2 | An airport |

- **The budget** grows with every sector and every working factory, next to the supply for the army. Bomb the enemy's factories, and it has to fly with worse pilots. An A-10C costs 1.2 times as much and a B-29 1.5 times. A-10Cs get Aces at best, and B-29s Veterans. Devils only fly aircraft that can do a [Wingbreak](PROJECT_GUIDE.md#aoa-limiter), so MiG-21bis fighters get Aces at best as well.
- **Every general has a taste** of its own, drawn anew for each operation. One floods the sky with Novices, another saves up for Aces and Devils. A full budget makes any of them pickier.
- **In a hurry it takes numbers.** When its army pushes, a sector is about to fall or the other side has more than twice as many fighters up, it hires nobody who has to gather first, and takes what it can pay for at once.
- **Losses cost money, landings do not.** Replacing a lost jet costs its price again. Whoever lands is paid back.
- **Enemy strength** also scales the budget of the enemy, and it grows with every operation you win.

The radio tells you when Aces or Devils take off on either side.

### Difficulty

**Work in progress.** The menu shows a difficulty, fixed at Elite, which is what the game is balanced for now. The plan is that other levels strengthen or weaken the player and the AI jets, without touching how the pilots fly or whom the generals hire.

## Airports

Each headquarters has an airport, and each side has a second one as far from all the others as the land allows, at a base, factory or strongpoint (`_place_airfields()` in [war_map.gd](../scripts/warfare/war_map.gd)). On a map without land, only the harbors have one. An airport has **one to four runways**, a row of hangars, an apron and a tower. On land the ground is leveled for it, with fewer runways where the land is too steep. At sea it floats. It belongs to whoever holds its sector, and is closed while the enemy is there.

- **AI jets** roll out of a hangar, taxi, wait for a free runway and take off. Others land, roll out and taxi into a hangar. While you are near, visitors keep the place busy. Jets on the ground can be shot, by either side.
- **Your runway:** with two or more runways, the last one is kept free for you. A single one is shared, so you may have to wait for the jet on it. You are next after that. While you wait on the ground, a camera over the airport follows the nearest dogfight. Look around with the mouse or the right stick, and tap **Tab** or **Y** for another jet.

### Landing

1. Open the **radio** with **B** or **D-pad down** and **request landing**. The nearest open airport answers. When your jet is damaged or low on ammunition, a small line on the HUD reminds you now and then.
2. Once you are **cleared**, the HUD marks the runway and the way down to it. You can land from either end.
3. Lower the **landing gear** with **H** or **D-pad up**. That takes a clearance, less than 8 km to the airport, and 800 km/h or less. With the gear down no jet flies faster than that, and its flaps let it fly slower than usual.
4. **Raising the gear cancels the landing.** You have to ask again. So does asking for it on the radio a second time.
5. **Touch down** on any runway, roughly level and along it. The view fades to your jet at the base, where you choose: **repair and rearm**, or **change aircraft**. Each aircraft has three special weapons to choose from there, its own first.
6. You are back on the runway, good as new. Throttle up and pull. The gear comes up by itself two seconds or so after the take-off, and also whenever a landing is called off.

You cannot be hurt between the touchdown and the first seconds after the take-off. The war goes on meanwhile.

### The radio

| Call | Keyboard | Gamepad | What happens |
| --- | --- | --- | --- |
| Request or cancel landing | 1 | D-pad up | See above |
| Cover me | 2 | D-pad left | The nearest fighters stay with you for a while |
| Attack my target | 3 | D-pad right | Fighters go for the jet you have selected, attackers for a ground target |
| Close | B | D-pad down | It also closes by itself |

## You

You start behind your headquarters and can fly any aircraft from the hangar. Only what is destroyed from the air counts for your score, by you or by allied jets. Capturing a sector and winning an operation earn points as well.

[Land at an airport](#landing) of your side to repair and rearm, or to change your aircraft. A crash costs nothing but the way back.

## Calls for support

| Call | When | Done when |
| --- | --- | --- |
| Close air support | A group is losing a fight | Half of the enemy's strength around it is gone |
| Bunker | A bunker holds up an attack | The bunker is destroyed |
| Defend | One of your sectors is under attack by a stronger group | The same as close air support |
| Intercept | Enemy bombers are on their way | They are shot down |

The most urgent call is marked with the amber diamond. **T** picks the next one, or **Y** on a gamepad while the area map is open. Helping earns a bonus if you are nearby when it is done. A call that nobody answers runs out. Nothing else happens then, but the group may not survive it.

## How it is built

| File | What it does |
| --- | --- |
| [endless_warfare.gd](../scripts/world/endless_warfare.gd) | The mode: operations, score, player base, messages |
| [warfare_setup.gd](../scripts/world/warfare_setup.gd), [warfare_menu.gd](../scripts/ui/warfare_menu.gd) | The options and their page |
| [war_map.gd](../scripts/warfare/war_map.gd) | Finds sites on any stage, links them and finds ways between them |
| [sector.gd](../scripts/warfare/sector.gd) | One sector: owner, capture, buildings, garrison |
| [war_unit.gd](../scripts/warfare/war_unit.gd) | One vehicle, squad, ship or building. Builds on `surface_unit.gd`, so every weapon works on it |
| [war_group.gd](../scripts/warfare/war_group.gd) | A dozen or so units that march, fight and dig in together |
| [commander.gd](../scripts/warfare/commander.gd) | Supply, new groups and where they go, and the pilots it hires |
| [air_wing.gd](../scripts/warfare/air_wing.gd) | The flights of one side |
| [airfield_plan.gd](../scripts/warfare/airfield_plan.gd) | The layout of an airport and the ways of jets on it. [airfield.gdshaderinc](../shaders/airfield.gdshaderinc) paints the ground with the same measures |
| [airport.gd](../scripts/warfare/airport.gd) | One airport: who may use which runway, hangars, visitors, buildings |
| [ground_run.gd](../scripts/warfare/ground_run.gd) | Moves an AI jet from a hangar into the air, or back |
| [landing.gd](../scripts/warfare/landing.gd), [service_screen.gd](../scripts/ui/service_screen.gd) | The landing of the player, and the choice at the base |
| [radio_menu.gd](../scripts/ui/radio_menu.gd) | The radio |
| [support.gd](../scripts/warfare/support.gd) | Calls for support |
| [front.gd](../scripts/warfare/front.gd) | Owns all of the above and steps it, a few units per tick |
| [placeholder_models.gd](../scripts/warfare/placeholder_models.gd) | The stand-in models, and one mesh of each model to draw in batches |
| [war_overlay.gd](../scripts/ui/war_overlay.gd) | Sectors, groups and calls on the HUD and the area map |

### Jets on the ground

A jet with a `run` is moved by that object instead of its pilot and the flight model, see `_ride()` in [jet_controller.gd](../scripts/player/jet_controller.gd). `TERRAIN.level()` changes the real heights under an airport before an operation starts, so collisions, trees and distant ground all agree with it. It takes about 0.3 seconds.

### Why so many units are possible

Each unit is a body for weapons to hit, but it has no model and no script of its own running. The front steps a few units per tick, and up to 48 within 2.5 km of you in every tick (`_find_near()`), so that they turn smoothly. Ask `current_position()` for where a distant one is now, since `global_position` is from its last step. One MultiMesh per kind draws them. The GPU moves them between steps, as for [distant jets](PROJECT_GUIDE.md#large-battles). Shells are only drawn. Whether one hits is settled when it is fired.

Measured with [war_shots.gd](../tests/war_shots.gd) and `--measure`, which flies along the front for 20 seconds, on an RTX 4060 laptop at 1920x1080 with the High preset:

| Map and army size | Units | Average frame | 99% of frames under | Draw calls |
| --- | --- | --- | --- | --- |
| Farmland, medium | 372 | 10.0 ms (99 FPS) | 16.7 ms | 1194 |
| Archipelago, large | 578 | 7.8 ms (128 FPS) | 13.8 ms | 509 |
| Farmland, huge | 942 | 12.8 ms (78 FPS) | 19.2 ms | 852 |
| Farmland, huge, many aircraft, smaller groups | 507 | 8.4 ms (119 FPS) | 14.8 ms | 882 |
| The same with twice the aircraft, escorts and guards | 513 | 11.6 ms (85 FPS) | 19.7 ms | 1035 |

Each row is one run, and what is in view changes the result, so compare runs of the same map and size. The first three are from before the groups were halved. The physics step it prints is the slowest of each second, not the average: about 18 ms with huge armies and many aircraft, out of the 16.7 ms a step may take. The game still ran all 60 steps a second there. Most of the work is the 24 to 32 jets nearest to you, which are complete. The distant ones cost little.

### Replacing a placeholder

Everything without a `model` in [surface_catalog.gd](../scripts/surface/surface_catalog.gd) is made of simple shapes by [placeholder_models.gd](../scripts/warfare/placeholder_models.gd). To replace one, put a `.glb` into `assets/models/ground/` or `assets/models/naval/` and name it in the `model` field. Trucks and landing craft are only looks of other units, so theirs are in `LOOKS` in the same file. The nose points along `-Z`, and the origin lies on the ground or the waterline. Use one mesh with vertex colors, as the tank has, and about 300 to 800 triangles, because there may be a hundred of them.

The truck, howitzer, landing craft and destroyer are written by [build_units.py](../assets/models/source/build_units.py), which needs Blender 5. Change a measure or a color there and run it again.

Still placeholders: infantry squad, command post, base, factory, bunker, trench, platform, and the earthworks of dug-in units.

### Trying and testing

To start with a certain map and layout:

```powershell
godot --path . res://scenes/flight/endless_warfare.tscn -- --map=farmland --war-seed=7
```

[The warfare checks](../tests/warfare.gd) cover the layouts on every map, damage and cover, digging in, capturing, operations, calls, flights, where jets come in, escorts, guards, hiring pilots, airports and their traffic, landing, the radio, the player and the menu. `--part=` runs one of them: `maps`, `units`, `defenses`, `digging`, `capture`, `operation`, `support`, `air`, `entry`, `escorts`, `guards`, `losses`, `hiring`, `airports`, `traffic`, `traffic_bomber`, `traffic_attacker`, `crowd`, `gather`, `landing`, `service`, `radio`, `player` or `menu`. Several can run side by side. Expect `WARFARE RESULT fail=0`.

[war_watch.gd](../tests/war_watch.gd) plays a war without a player, several times faster than real time, and prints every minute who holds what. Use it after changing any number that affects the balance, with several seeds, because single wars differ widely. `--flights` adds what every flight of jets is doing, who flies it, and the air budgets:

```powershell
godot --headless --path . --fixed-fps 20 res://tests/war_watch.tscn -- --map=farmland --war-seed=7 --minutes=20 --no-air
```

[war_shots.gd](../tests/war_shots.gd) takes pictures of a war, of the menu, and of an airport and a landing with `--airport`, and measures frame times with `--measure`.

## What comes next

Not built yet, roughly in order of value:

1. [Difficulty levels](#difficulty) besides Elite.
2. Commanders that choose between more groups and more anti-air guns or launchers, and pay for them.
3. Real models for the placeholders above.
4. More to ask for on the radio, such as a bomber strike or artillery on your target.
5. Saving a war, to go on later.
6. Aircraft carriers.
7. Troops landed on purpose behind the front, by sea or by parachute.
8. Roads and bridges that can be bombed to slow an army down.
9. Lights and searchlights at night.
