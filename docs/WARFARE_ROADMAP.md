# Endless Warfare roadmap

Small phases, each one playable and testable by itself. The goal: a simulated war that feels like an Ace Combat mission. Ideas come from a brainstorm with Gemini, checked against the code. See the [warfare guide](WARFARE_GUIDE.md) for how things work now.

| Phase | What changes | Main files | Cost per frame |
| --- | --- | --- | --- |
| 1. Formations (built) | Staggered files on the march, a wedge for attacking armor, faster ground units | `war_group.gd` | None |
| 2. Stutter (built) | Every aircraft type is built while loading. Before, the game stopped for 80 to 450 ms when a type first joined the war | `endless_warfare.gd`, `prepare()` in `air_battle.gd` | Removes the worst spikes |
| 3. Dust (built) | Dust behind vehicles on the move, white powder on snow, in one batch drawn by the GPU | `raise_dust()` in `front.gd`, `war_dust.gdshader` | Small |
| 4. Artillery (built) | Glowing shells of howitzers and destroyers in a high arc, with large explosions and lasting smoke. Also: no more stutter when the player looks at ground units and ships | `_streak()` and `_explode()` in `front.gd`, `war_shell.gdshader` | Small |
| 5. Flak | Black puffs around AI jets over a fought-for sector. Only for show, no damage | `air_defense.gd`, `front.gd` | Small |
| 6. Rivals | Ace and Devil flights get a name, a marker of their own, and radio lines when they arrive and fall | `air_wing.gd`, `endless_warfare.gd`, `hud.gd` | None |
| 7. Convoys | Trucks drive from a factory to the front. Destroying them costs the general supply | `commander.gd`, `war_group.gd` | Small, they replace nothing |
| 8. Twist and finale | One big event in the middle of an operation, and both sides going all in at the last headquarters | `commander.gd`, `endless_warfare.gd` | Small, if jets are moved and not added |
| 9. Debrief | Kills, sectors, calls answered and Aces downed after each operation | `endless_warfare.gd`, a UI page | None |

Moving and fighting of the ground army is cheap: with huge armies (512 units) it took 0.5 ms of a 7.6 ms physics step. The anti-air guns and launchers add 0.4 ms. The jets take most of the rest.

## Already in the game

Radio lines for captures, calls and Aces taking off, names for ground groups, towers of smoke, different heights for fighters, attackers and bombers, and the last stand at a headquarters.

## Left out, and why

- **Jammer plane or radar site that lengthens lock times:** it makes the player's weapons worse, which is a chore and not a thrill. A radar site would also work against the forgiving air defenses.
- **Civilian airliners:** nothing to do with them, and one more thing in the sky that is not a target. Perhaps later, as scenery.
- **Long contrails on every jet:** see-through trails across the sky are expensive. Bombers only, if at all.
- **Smoke and particles for every fight:** the same problem. Effects have to go through the batches of `front.gd`.
- **Groups leaping forward in halves:** hardly visible from a jet, and it changes the balance.
