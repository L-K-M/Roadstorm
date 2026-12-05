Reviewer route: Mistral Large 4 via Pi.

Initial candidate before failure-path pose restoration.

Review complete. Both files were read in full and cross-checked against the supporting modules (`race_motion_tick.gd`, `race_world_physics.gd`, `runtime_lab.gd`). No files changed, no commands run, no tests executed.

## Scope of the change

The worktree `race_jolt_backend.gd` is byte-identical to `src/race/race_jolt_backend.gd` except for one hunk in `step()` (work lines 257-270 vs main 257-260). Main's hold branch blindly submits a zero-motion proposal from the current body pose; the fix inserts, before that:

```gdscript
if start != item.last_safe_transform:
    var hold_error := _recover_invalid_world(id)
    if not hold_error.is_empty():
        return _refuse("Jolt held-body recovery refused: " + hold_error)
    last_invalid_world_recoveries.append(id)
    invalid_world_recoveries += 1
    start = item.body.global_transform
```

So a held racer whose body no longer sits at its validated static-safe anchor is re-anchored via `_recover_invalid_world` → `place_on_route` → `_install_safe_anchor` before the zero-motion proposal commits. The hold counter is still decremented afterward (12 set by recovery becomes 11), `recovered[id] = true` is set in both paths, and `start` is re-read after recovery so `_zero_input` uses the new anchor.

## Findings on the fix

**Correct / supported:**

1. **Anchor ownership is sound.** `_install_safe_anchor` sets the body transform first, then validates with `WorldPhysics.Session.plan(pose)`, which endpoint-overlap-checks the hull against the static mask (`race_world_physics.gd:232-236`, `_hull_overlaps` at 386-393) and only then writes `item.last_safe_transform = pose` (backend line 205). So `last_safe_transform` is never recorded for a pose that failed static validation, and `place_on_route` has the last-safe-anchor fallback (line 195) when the route anchor is scenery-blocked. A held body teleported into a static overlap is therefore re-anchored to a pose proven overlap-free.

2. **Exact transform equality is safe here, not fragile.** The comparison `start != item.last_safe_transform` uses exact `Transform3D` equality, which is normally risky. But `race_motion_tick.gd:297` sets `car_result.final_transform = item.input.body.global_transform` — the value is read back from the body itself, so for non-recovered cars `last_safe_transform` (line 416) is bit-identical to the body pose at commit. The bodies are kinematic `CharacterBody3D` with `collision_mask = 0` outside `_sense`, so nothing moves them between ticks unless code does. An unmoved held body will satisfy `start == last_safe_transform` exactly; the lab's "unmoved hold does not invent a recovery" expectation is consistent with this.

3. **No false repeated recovery within or across ticks.** The hold-branch recovery sets `recovered[id] = true`, so the post-tick retry loop (which skips `recovered.has(candidate)`) cannot recover the same car twice in one step, and the counter increments once. On later hold ticks the anchor was updated by `_install_safe_anchor` during recovery, so an unmoved body matches again. Progress is also protected: recovered cars get `crossings_by_id[id] = []`, `result = null`, and `next_distance = runtime.distance_m` unchanged — recovery cannot manufacture crossings or forward gain.

4. **Error path exists.** If re-anchoring fails (e.g., "no static road beneath"), the step returns `_refuse("Jolt held-body recovery refused: ...")` instead of committing an overlapping zero-motion hull.

**Observations / risks:**

5. **Any displacement during hold triggers a full recovery, including physics-driven ones.** The check cannot distinguish an "outside move" from pair resolution pushing the held car in the previous tick. Held cars submit zero motion with `respawn_immune = true`, but I could not verify from the code read whether `MotionTick`'s resolver can still displace an immune zero-motion car; if it can, sustained contact would reset hold to 12 and increment `recovery_count` each tick. That matches the stated intent (treat deviation as invalid world) but could look like repeated recoveries under contact. Evidence limit: `race_motion_tick.gd` resolver path not fully audited.

6. **The unmoved-anchor case is not revalidated.** If `start == last_safe_transform`, the anchor's static safety is trusted from when it was installed; acceptable because course collision is fixed, but it is an assumption, not a check.

7. **Minor:** hold ticks are not decremented during countdown (`_step_countdown` bypasses the hold logic), so a hold set right before a phase change lasts longer in wall-clock terms. Low impact.

## Findings on the test (`tools/jolt_recovery_hold_lab/validate_hold.gd`)

8. **All helpers it calls exist** in `tools/race_backend_runtime_lab/runtime_lab.gd` (`_instantiate`, `_check`, `_shutdown_world`, `_overlap_target`, `_finish`, `sim_setup_ok`) or on `WorldScript` (`advance_fixed_tick`, `last_step_error`, `HUMAN_ID`). `_overlap_target` returns the origin/center of the first static shape found, which for a box/concave road mesh is inside static geometry, so it is a plausible overlap target; `Vector3.INF` fallback is guarded by the `is_finite(target.x)` check. There is no counterpart lab under main `tools/`, so this test is new.

9. **Global-counter assertions are flake-prone.** The checks compare the backend-wide `invalid_world_recoveries` counter (e.g., `== first_recoveries`, `== shifted_before + 1`, `== before_recoveries + 1` after 15 more ticks). AI rivals race concurrently in the same world; any unrelated rival invalid-world recovery in those exact ticks increments the same counter and fails the assertion spuriously. Per-car evidence already exists in `last_invalid_world_recoveries` and `runtime.recovery_count`, which would make the assertions robust.

10. **Coverage gaps (minor).** After the small-shift recovery the test never asserts `item.body.global_transform == item.last_safe_transform` (the actual anchor restored), only the counter. The progress check is one-sided (`<= before + 0.01`); the recovered path keeps distance exactly unchanged, so this is fine but the slack is unexplained.

## Evidence limits

- Read-only review; no tests were run and no runtime behavior was observed. All "passes" statements above are code-reading inferences, not test results.
- `MotionTick` resolver behavior toward `respawn_immune` zero-motion cars (finding 5) and the exact Jolt sync timing behind the deferred `_place_all` were not exhaustively traced.
- The test's end-to-end validity (181-tick warmup reaching RUNNING, overlap target actually colliding) is unverified without execution.
