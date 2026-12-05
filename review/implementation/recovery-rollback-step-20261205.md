# Recovery rollback independent review

Reviewer: StepFun Step 5 through Pi (`pi-stepfun`). Reviewed diff SHA-256 `1ed9d8807db2db5bdabef6a66627b0503515b2845b8989dfc625fd5fefd5538e`.

## Scoped verdict

No concrete correctness defect found in the exact candidate files for the stated scope: recovery and held-timer rollback before coordinated motion commit, not full-step atomicity afterward.

Verified:
- Diff SHA-256 matches `1ed9d8807db2db5bdabef6a66627b0503515b2845b8989dfc625fd5fefd5538e`.
- Base is `main` at `128f286f296ab066b2495a5cbef3b1b8d9baf0ff`.
- Applying the diff to that base reproduces `candidate-backend-v2.gd` byte-for-byte.

## Review details

- **Mutated fields:** The snapshot covers every field changed by `place_on_route()` and `_recover_invalid_world()`: body transform, safe anchor, projection cursor/validity, station/distance/lateral, car state, commands, recovery count, planner telemetry, intent, hold count, and air velocity.
- **Aliases:** `runtime.car` is copied before provisional mutation, preserving the original object on rollback. Commands, telemetry, and intent are replaced rather than mutated, so retaining their references is sufficient. No live internal cached alias to `runtime.car` was found that would invalidate this approach.
- **Early failures:** Failures during proposal generation, later recovery preparation, yaw retry processing, or motion refusal restore all journaled cars. A failed recovery is snapshotted before `place_on_route()`, so partial anchor-probing damage is restored.
- **Held timers:** Pre-decrement hold values are journaled and restored on refusal. Prepared held recoveries also restore their snapshotted hold value. Successful ticks retain the existing decrement and recovery-hold behavior.
- **Counters:** `invalid_world_recoveries` and `last_invalid_world_recoveries` are restored on precommit failure.
- **Successful recovery:** `planner.reset()` and `rules.note_respawn()` now run immediately after successful motion and before `rules.advance_tick()`, preserving their effective successful-tick ordering.
- **Immunity:** Recovered proposals are explicitly collision-immune. Respawn immunity is not granted on refused motion and is applied before rules processing on success.
- **Yaw retries:** Retry-only proposal changes do not require rollback journaling. If a later recovery or motion attempt fails, prepared recoveries are restored normally.
- **Snapshot lifecycle:** Journals are cleared at tick entry and exit. `_recovery_precommit_active` is cleared at motion success, intentionally preventing rollback of postcommit processing.
- **Regressions:** The supplied tests cover later recovery failure, motion refusal, and held-count preservation. They do not directly exercise successful recovery immunity/reset ordering, held displacement followed by later failure, or rollback after a yaw retry. Those paths appear correct by inspection but remain uncovered by this test file.

Read-only review completed. No edits or tests were run, `HOME` was unchanged, and the forbidden watchdog source path was not accessed.
