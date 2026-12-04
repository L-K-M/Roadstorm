# Cosmetic race integration review

Reviewer: Command Code `stealth/glyph-cluster:free`

**Scope**
Inspected (read-only): `work/agents/resume-cosmetic-race-integration/{cosmetic-race-integration.patch,REPORT.md,COORDINATOR_NOTES.md}` and candidate source/tests under `work/agents/resume-cosmetic-race-integration/source/` (`src/presentation/race_world.gd`, `src/presentation/cosmetic_damage_controller.gd`, `tools/cosmetic_race_integration_lab/validate_cosmetic_race_integration.gd`, `tools/cosmetic_race_integration_lab/run_validation.sh`, `src/race/race_jolt_backend.gd`, `src/race/race_impact_feed.gd`, local-race camera/viewport plumbing). I did not inspect full game-design docs beyond what the patch/report claim.

**Concrete bugs**

1. **Frustum visibility test is not conservative (can hide visible debris).** `source/src/presentation/race_world.gd:1591-1601` (`_cosmetic_bounds_visible`) marks a bounds visible only if the center or any of its 8 corners passes `camera.is_position_in_frustum(...)`; otherwise it returns `false`. An AABB can intersect a frustum while all 9 sampled points are outside (edge/near-plane crossing cases). Impact: active-camera debris can be classified offscreen, then faded/recycled by the visibility path (`controller.update_debris_visibility`/`advance_visuals`), causing visible debris to disappear early in 1–4 camera views.

2. **Invalid/empty camera visibility batch freezes debris instead of advancing conservatively.** `source/src/presentation/race_world.gd:1566-1588,1613-1620`: when cameras are empty or `> MAX_CAMERA_VIEWS`, `_update_cosmetic_visibility()` records a failure and calls `controller.update_debris_visibility(0, {})`, then returns `false`; `_advance_cosmetic_damage()` returns immediately on that `false` and never calls `advance_visuals()`. The controller’s invalid-batch handling makes debris conservatively visible (`source/src/presentation/cosmetic_damage_controller.gd:635-649`), but skipping `advance_visuals()` means age/motion/gravity/offscreen timers do not advance on those frames (`source/src/presentation/cosmetic_damage_controller.gd:302-337` is the normal stale-but-advance path). Impact: during missing/invalid active-camera batches, debris freezes in place rather than progressing conservatively.

**No other concrete bug found in the requested focus areas** from source inspection. The committed-event gate is present (`race_world.gd:1498-1529`: requires committed non-rolled-back motion result, current tick, committed event, per-tick event-id dedupe, and retained-ledger payload match before consume). Disabled/teardown wiring is opt-in and controller teardown clears debris/assemblies (`race_world.gd:163-167,1163-1165,1474-1496,1613-1621,2472-2476`; `cosmetic_damage_controller.gd:225-243,302-337`). The prior coordinator note about missing-dependency null-world script errors appears guarded in current source (`validate_cosmetic_race_integration.gd:82-89,173-189`), but I did not run it.

**Verification limits**
- Could not verify patch SHA-256 (`sha256sum`/shell commands are permission-blocked in this session).
- No tests/builds executed by me (read-only, no shell). I relied on the candidate source/tests and the patch/REPORT claims.
- Did not run Godot, the integration lab, or any 1–4 camera render/performance checks; no runtime confirmation of the two findings above.
