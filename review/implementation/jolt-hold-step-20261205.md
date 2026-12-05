Reviewer route: `stepfun/step-5` through Pi.

Initial candidate before failure-path pose restoration.

Read-only review completed. I did not change files, run commands, or execute tests.

## Production change

The functional delta is the new held-body displacement check in `work/agents/resume-recovery-hold/source/src/race/race_jolt_backend.gd:257-267`. The baseline at `src/race/race_jolt_backend.gd:257-261` immediately decremented the hold and submitted a zero-motion proposal.

The new path correctly:

- Detects any exact transform displacement, including the tested safe `0.05 m` move.
- Calls `_recover_invalid_world()` before proposing motion.
- Marks the car as recovered, suppressing route sweep progress and crossings.
- Re-establishes a 12-tick hold, then consumes one tick.
- Keeps `last_safe_transform` per `CarBody`; I found no cross-car anchor ownership bug.

## Findings

### 1. Medium: failed held-body recovery is not transactional

`work/agents/resume-recovery-hold/source/src/race/race_jolt_backend.gd:262-264` returns a refusal when recovery fails, but recovery has already mutated the body.

Evidence:

- `_place_initial_or_recovery()` assigns the provisional route pose before validating it at lines 177-188.
- `_install_safe_anchor()` assigns the candidate pose before planning it at lines 199-205.
- If the ray misses, or both the route anchor and fallback fail, the function returns an error without restoring the original body transform.
- The new held-body branch then returns `_refuse()` without rollback.

Consequently, a refused tick can leave the racer at an unvalidated or overlapping provisional pose. `last_safe_transform` remains the previous successful anchor, so body and anchor ownership diverge until another attempt. This is inherited behavior in the placement helper, but the new hold path exposes it earlier.

### 2. Medium: the static-overlap test does not distinguish the fix from baseline

The overlap case in `validate_hold.gd:36-58` would also pass on the baseline implementation.

Baseline held behavior submits the overlapping transform as a zero-motion proposal. `RaceMotionTick` rejects that with `REFUSED_STATIC_PLAN` at `src/race/race_motion_tick.gd:219-222`. The existing backend retry loop at baseline `src/race/race_jolt_backend.gd:362-378` already recovers that car and retries.

Thus, the overlap case verifies existing generic invalid-world recovery, not the new held-body guard. The differentiating regression is the earlier safe `0.05 m` displacement case at `validate_hold.gd:28-35`.

### 3. Medium: recovery assertions use a global counter, not the human car

`validate_hold.gd:23,32,44,48,57` checks `backend.invalid_world_recoveries`, which is global across all racers. The test advances the full eight-car race without overriding the AI.

A rival recovery could therefore satisfy an expected `+1`, or cause an unexpected extra increment. The assertions do not prove that the human car was recovered. They should inspect:

- `backend.last_invalid_world_recoveries` for `world.HUMAN_ID`,
- the human runtime’s `recovery_count`, and
- equality between the human body transform and its validated anchor.

### 4. Low: the test cannot detect whether displacement resets the hold lifetime

The test sets `recovery_hold_ticks = 12` immediately before both displacement injections at `validate_hold.gd:31,41`.

After the recovery tick, both a correct implementation and one that fails to reset the hold would report 11 ticks remaining. The subsequent 15-tick loop cannot distinguish them. A shorter pre-displacement hold, such as 2 ticks, followed by an explicit assertion that the hold was restored, is needed.

### 5. Low: the “static overlap target” is weakly established

`_overlap_target()` in `tools/race_backend_runtime_lab/runtime_lab.gd:53-70` returns the first `StaticBody3D` shape origin or bounds center. It does not verify:

- collision layer `STATIC_MASK`,
- that the returned point lies inside the selected shape,
- or that the racer hull actually overlaps it.

Additionally, `validate_hold.gd:37` records a failed finite-target check but continues and assigns the nonfinite target at line 40. The test should abort that case cleanly if no target exists.

### 6. Low, pre-existing: missing body-validity error path

`step()` reads `item.body.global_transform` at candidate line 256 before checking `is_instance_valid(item.body)`. The freed-body check in `_place_initial_or_recovery()` at lines 174-175 cannot protect this path. A freed held body would produce an engine/runtime error instead of the backend’s normal refusal dictionary.

## Evidence limits

By inspection, the recovered-car branch retains distance/station and supplies no gate crossings, so the intended no-forward-progress behavior is present. The test only checks `distance_m <= before_distance + 0.01`; it does not verify unchanged station, lateral position, participant progress, lap, gates, or prohibit backward rules resets.

I found no concrete false-repeated-recovery defect in the normal zero-motion commit round trip, and the test covers one ordinary post-recovery sequence. Coverage does not establish exact-transform stability for rotated, elevated, banked, fallback-anchor, or repeatedly displaced states.

No runtime evidence was gathered. In particular, failure rollback, unavailable anchors, freed bodies, hold established before initial placement, multiple simultaneously held racers, and hold-expiry timing remain unverified.
