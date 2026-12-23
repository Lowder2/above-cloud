# Above Cloud bug audit

**Baseline:** December 23, 2026, with Godot `4.8.stable.official.6b1d9928d` on Windows. Tests used a temporary project copy and separate settings. The gameplay probes injected input or set up positions at a fixed 60 FPS. The fixes below are proposed.

## Fix first

### Cannon heat and overheat never activate

- **Reproduction:** Run the existing [flight smoke test](../tests/smoke.gd#L51). Six shots dropped ammo from 2,400 to 2,394. Heat stayed at `0.00` and the cannon heat assertion failed.
- **Cause:** [Cannon firing and physics updates](../scripts/weapons/gun_system.gd#L86) contain no heat gain, cooldown, or overheat check. `refill()` resets the fields and the HUD still has a `GUN OVERHEAT` warning.
- **Fix direction:** Confirm whether heat is still part of the intended handling. If it is, implement heat per shot, cooldown, and a firing lockout with a recovery threshold. If unlimited sustained fire is intentional, remove the stale heat state, HUD warning, and smoke expectation.

### Missiles home during incomplete seeker lock

- **Reproduction:** Set up the jet facing a practice balloon around 850 m away and fire as soon as it is tracked. The probe fired with lock strength at `0.82`. Missile ammo dropped to 119, the projectile received the tracked balloon, and the balloon was destroyed for 100 points.
- **Cause:** The [launcher](../scripts/weapons/missile_launcher.gd#L71) gives the projectile any tracked target. The [sensor](../scripts/weapons/targeting.gd#L58) and HUD reserve the full `LOCK` indication for strength `1.0`. The same launcher rule also accepts a tracked target after lock decays.
- **Fix direction:** Decide whether an unlocked launch should go straight or be blocked, then make the seeker state at launch and the HUD agree. Verify tracked-but-unlocked, fully locked, and lost-lock launches.

## Flight handling

### Boundary steering fails on a straight outbound heading

- **Reproduction:** With wings level and no input, place the jet at `(0, 900, -6850)` pointing north along `-Z`. Five seconds later it was at approximately `(0, 900, -7683)`, still heading 0° with the out-of-bounds flag set.
- **Cause:** The [correction](../scripts/player/jet_controller.gd#L291) uses only the cross product between heading and the direction home. That value is zero when the vectors point exactly opposite ways, so the fallback never turns the jet in this case.
- **Fix direction:** Use a signed heading error with a stable turn direction at 180°. Verify direct outbound, angled outbound, and already inbound headings.

### Respawn carries over the angular velocity from the crash

- **Reproduction:** Hold right roll, trigger a sea-level crash, release the control while dead, then wait for automatic respawn. The jet rolled about 12.5° after respawning with no input.
- **Cause:** [Respawn](../scripts/player/jet_controller.gd#L394) restores the spawn transform and linear velocity but leaves the smoothed pitch, roll, and yaw rates intact. The next physics ticks apply those rates until they decay.
- **Fix direction:** Reset the attitude rates and command state on respawn. Verify each control axis with input released before recovery.

## Verification baseline

- **Stock smoke:** 14 checks passed, one failed. The passing checks covered jet component wiring, cannon ammo, gate scoring, target acquisition, missile launch and destruction, crash detection, and automatic respawn. The failing check was cannon heat. The Godot process exited with code zero despite printing `SMOKE RESULT fail=1`.
- **Scene flow:** Main menu to Free Flight, chase-to-cockpit switch, movement stopping and resuming across pause, Restart Flight resetting score, and returning to the main menu passed in a separate headless probe.
- **Environment:** Godot reported a Windows certificate-store error and audio-related ObjectDB leaks at shutdown in the headless runs. Verbose output identified WAV stream and playback objects. The cause and impact of the audio warnings are open. Graphical rendering, physical gamepad input, and audio playback quality were outside the headless checks.
