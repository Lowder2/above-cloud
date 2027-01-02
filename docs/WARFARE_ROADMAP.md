# Endless Warfare roadmap

Small phases, each one playable and testable by itself. The goal: a simulated war that feels like an Ace Combat mission. Ideas come from a brainstorm with Gemini, checked against the code. See the [warfare guide](WARFARE_GUIDE.md) for how things work now.

| Phase | What changes | Main files | Cost per frame |
| --- | --- | --- | --- |
| 1. Formations (built, to be played) | Staggered files on the march, a wedge for attacking armor, faster ground units | `war_group.gd` | None |
| 2. Stutter | Build the distant model of every aircraft while loading. Now it happens when a type first joins the war, and stops the game for 130 to 450 ms | `endless_warfare.gd`, `_flock()` in `air_battle.gd` | Saves the worst spikes |
| 3. Dust | Dust behind moving vehicles, in one batch drawn by the GPU | `front.gd`, a new shader | Small |
| 4. Artillery | Glowing shells of howitzers and destroyers in a high arc, with bursts of earth | `front.gd`, `war_shell.gdshader` | Small |
| 5. Flak | Black puffs around AI jets over a fought-for sector. Only for show, no damage | `air_defense.gd`, `front.gd` | Small |
| 6. Rivals | Ace and Devil flights get a name, a marker of their own, and radio lines when they arrive and fall | `air_wing.gd`, `endless_warfare.gd`, `hud.gd` | None |
| 7. Convoys | Trucks drive from a factory to the front. Destroying them costs the general supply | `commander.gd`, `war_group.gd` | Small, they replace nothing |
| 8. Twist and finale | One big event in the middle of an operation, and both sides going all in at the last headquarters | `commander.gd`, `endless_warfare.gd` | Small, if jets are moved and not added |
| 9. Debrief | Kills, sectors, calls answered and Aces downed after each operation | `endless_warfare.gd`, a UI page | None |

Moving and fighting of the ground army is cheap: with huge armies (512 units) it took 0.5 ms of a 7.6 ms physics step. The anti-air guns and launchers run apart from that, and may cost 2 ms or more. In one rough comparison the step went from 11.7 to 9.3 ms with them off. Measure that properly in phase 2.

## Already in the game

Radio lines for captures, calls and Aces taking off, names for ground groups, towers of smoke, different heights for fighters, attackers and bombers, and the last stand at a headquarters.

## Left out, and why

- **Jammer plane or radar site that lengthens lock times:** it makes the player's weapons worse, which is a chore and not a thrill. A radar site would also work against the forgiving air defenses.
- **Civilian airliners:** nothing to do with them, and one more thing in the sky that is not a target. Perhaps later, as scenery.
- **Long contrails on every jet:** see-through trails across the sky are expensive. Bombers only, if at all.
- **Smoke and particles for every fight:** the same problem. Effects have to go through the batches of `front.gd`.
- **Groups leaping forward in halves:** hardly visible from a jet, and it changes the balance.
