# Endless Warfare guide

Endless Warfare is a war between two sides on land, at sea and in the air. Both armies push along a front, take sectors from each other and dig in. You fly for one of them. The war goes on without you, and what you do from the air decides who wins it.

This guide holds the rules, how the code is put together, and [what comes next](#what-comes-next). Numbers that are likely to change are named by their constant, not repeated here.

## The idea in short

1. The battlefield is divided into **sectors**, named ALPHA, BRAVO and so on. Each has buildings and defenders, and belongs to one side.
2. Each side has a **commander**, played by the computer. It earns supply from its sectors, buys **groups** of units with it, and sends them to attack or defend.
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
| Headquarters | Command post, bunkers, trenches, air defenses | New groups start here. Losing it loses the operation. Repairs and rearms your jet |
| Base | Barracks and hangars, a bunker, trenches, air defenses | New groups start here. Repairs and rearms your jet |
| Factory | Factory, depot, trenches, an anti-air gun | More supply, for as long as the factory stands |
| Strongpoint | Bunkers and trenches | Blocks the way |
| Harbor (sea) | Two platforms with guns, patrol boats | The headquarters of a fleet. On a map without land, losing it loses the operation. Repairs and rearms your jet |
| Platform (sea) | Platform with guns, a patrol boat | Supply, and a place for new ships |

**Capturing.** A sector falls to a group that stands in it for a while with no defender left: no hostile group nearby, and no bunker, trench or gun of the garrison still firing. Buildings that survive change sides. Destroyed ones are rebuilt one after another while no enemy is near.

**Bombing.** The first building in each layout gives the sector its purpose. Without its factory a sector pays no extra supply, and without its barracks or command post it raises no groups, until the building stands again.

**The last stand.** Nobody attacks a headquarters or harbor before holding twice as many sectors as the other side, on land or at sea (`_may_storm()` in [commander.gd](../scripts/warfare/commander.gd)). An operation is therefore won by taking the map, not by a lucky rush.

## Units

| Group | Units | Role |
| --- | --- | --- |
| Armor | Tanks, APCs, an anti-air gun | Attacks |
| Infantry | Squads in trucks, APCs, an anti-air gun | Holds ground. Squads get out of their trucks to fight and dig in fastest |
| Artillery | Howitzers, an anti-air gun | Shells from far behind the front |
| Flotilla | A destroyer and patrol boats | Takes sea sectors and shells the coast |

### Digging in

A group digs in when it holds a place for some seconds, or when an attack is stuck against an enemy that is too strong. Infantry takes 14 seconds to dig foxholes and vehicles take 24 to push up a bank of earth. Cover is lost as soon as the group moves, and the holes stay in the ground. On the HUD and the map a line under the symbol of a group means that it is dug in.

### What hurts what

| Target | Cannon | Missiles and rockets | Bombs | Shells of ground units |
| --- | --- | --- | --- | --- |
| In the open | Full | Full | Full | Full |
| Dug in, trenches | Half | Half | Full | Half |
| Bunkers | A tenth | Half | Full | Half |

**This is what bombers are for.** Bunkers and dug-in groups stop an army for a long time, and bombs are the one thing that ignores their cover: two that land on a bunker destroy it, against 11 missiles. The B-29 stays an AI aircraft. You escort your own bombers, shoot down the enemy's, or bring an A-10C and drop bombs yourself.

## How a commander thinks

Both commanders follow the same rules. Every few seconds each of them

1. earns supply and buys the next group, in a fixed order, at the base closest to the fighting,
2. sends the nearest groups to a sector that is under attack,
3. gives every other group a **post**, one of its own sectors on the front, and
4. attacks a neighbor of each post as soon as the groups there are strong enough, or after a while with somewhat less.

With a full army and full supply it spends the supply on a **push** instead: for 80 seconds its groups go on with their attacks against worse odds. That is what breaks up a front that has dug in.

Without you, two even armies take a sector from each other every three to five minutes, and an operation can last well over half an hour. The player is meant to tip it.

## The war in the air

Each side keeps a few flights in the air and sends a new one some time after one is lost, so the sky stays busy with no more than 24 AI jets. `FLIGHTS` in [warfare_setup.gd](../scripts/world/warfare_setup.gd) lists them for each setting:

- **Fighters** patrol in formation over the sector that is being fought for. [patrol_squadron.gd](../scripts/warfare/patrol_squadron.gd) is their [squadron](PROJECT_GUIDE.md#squadrons).
- **Attackers** (A-10C) go for ground units around it.
- **Bombers** (B-29) go for bunkers, factories and bases.

## You

You start behind your headquarters and can fly any aircraft from the hangar. Only what is destroyed from the air counts for your score, by you or by allied jets. Capturing a sector and winning an operation earn points as well.

Fly low over a headquarters, base or harbor of your side to repair and rearm, at most every 45 seconds and only while it is not under attack. A crash costs nothing but the way back.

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
| [commander.gd](../scripts/warfare/commander.gd) | Supply, new groups, and where they go |
| [air_wing.gd](../scripts/warfare/air_wing.gd) | The flights of one side |
| [support.gd](../scripts/warfare/support.gd) | Calls for support |
| [front.gd](../scripts/warfare/front.gd) | Owns all of the above and steps it, a few units per tick |
| [placeholder_models.gd](../scripts/warfare/placeholder_models.gd) | The stand-in models, and one mesh of each model to draw in batches |
| [war_overlay.gd](../scripts/ui/war_overlay.gd) | Sectors, groups and calls on the HUD and the area map |

### Why so many units are possible

Each unit is a body for weapons to hit, but it has no model and no script of its own running. The front steps a few units per tick, and one MultiMesh per kind draws them. The GPU moves them between steps, as for [distant jets](PROJECT_GUIDE.md#large-battles). Shells are only drawn. Whether one hits is settled when it is fired.

Measured with [war_shots.gd](../tests/war_shots.gd) and `--measure`, which flies along the front for 20 seconds, on an RTX 4060 laptop at 1920x1080 with the High preset:

| Map and army size | Units | Average frame | 99% of frames under | Draw calls |
| --- | --- | --- | --- | --- |
| Farmland, medium | 372 | 10.0 ms (99 FPS) | 16.7 ms | 1194 |
| Archipelago, large | 578 | 7.8 ms (128 FPS) | 13.8 ms | 509 |
| Farmland, huge | 942 | 12.8 ms (78 FPS) | 19.2 ms | 852 |

Each row is one run, and what is in view changes the result, so compare runs of the same map and size. A physics step took 9 to 10 ms in all three, out of the 16.7 ms it may take. Most of that is the jets, not the ground units.

### Replacing a placeholder

Everything without a `model` in [surface_catalog.gd](../scripts/surface/surface_catalog.gd) is made of simple shapes by [placeholder_models.gd](../scripts/warfare/placeholder_models.gd). To replace one, put a `.glb` into `assets/models/ground/` or `assets/models/naval/` and name it in the `model` field. The nose points along `-Z`, and the origin lies on the ground or the waterline. Use one mesh with vertex colors, as the tank has, and about 300 to 800 triangles, because there may be a hundred of them.

Still placeholders: infantry squad, truck, howitzer, landing craft, destroyer, command post, base, factory, bunker, trench, platform, and the earthworks of dug-in units.

### Trying and testing

To start with a certain map and layout:

```powershell
godot --path . res://scenes/flight/endless_warfare.tscn -- --map=farmland --war-seed=7
```

[The warfare checks](../tests/warfare.gd) cover the layouts on every map, damage and cover, digging in, capturing, operations, calls, flights, the player and the menu. `--part=` runs one of them: `maps`, `units`, `digging`, `capture`, `operation`, `support`, `air`, `player` or `menu`. Expect `WARFARE RESULT fail=0`.

[war_watch.gd](../tests/war_watch.gd) plays a war without a player, several times faster than real time, and prints every minute who holds what. Use it after changing any number that affects the balance, with several seeds, because single wars differ widely:

```powershell
godot --headless --path . --fixed-fps 20 res://tests/war_watch.tscn -- --map=farmland --war-seed=7 --minutes=20 --no-air
```

[war_shots.gd](../tests/war_shots.gd) takes pictures of a war and of the menu, and measures frame times with `--measure`.

## What comes next

Not built yet, roughly in order of value:

1. Real models for the placeholders above.
2. Calls the other way around: you ask for a bomber strike or artillery on your target.
3. Saving a war, to go on later.
4. Aircraft carriers, and taking off from captured bases.
5. Troops landed on purpose behind the front, by sea or by parachute.
6. Roads and bridges that can be bombed to slow an army down.
7. Lights and searchlights at night.
