Reviewer route: `stepfun/step-5` through Pi.

Final backend SHA-256 729358700e1a4a4cdd1af7072d303f7aed8a66b0b00e0deb19dd5bbc71a4c8d7; lab SHA-256 647e9d04190f2e0863c13d060aa37a799f640c148c8f8a44671f395abe5d565b.

## Result

No concrete important defect found in the scoped failure path.

### Failed held-body re-anchor

`race_jolt_backend.gd:265-267` now restores `start`, the held body’s exact pre-attempt transform, before returning the refusal. Inspection of `_recover_invalid_world()` shows it calls `place_on_route()` first and returns immediately on placement failure, before mutating runtime position, heading, velocity, command, recovery count, planner state, drift-support velocity, hold duration, or rules respawn state. `_install_safe_anchor()` updates `last_safe_transform` only after successful validation.

Therefore, the body rollback is sufficient for this failure path:

- Pre-attempt displaced pose is restored, not replaced by `last_safe_transform`.
- `last_safe_transform` remains unchanged.
- `recovery_hold_ticks` is not decremented because the failure returns before the decrement.
- Race tick and per-car `recovery_count` remain unchanged.
- Backend recovery counters are not incremented because their updates follow the error check.

The failure control in `validate_hold.gd:111-138` directly exercises this path by overriding recovery to move the body and return an error. Its 19 checks pass in `evidence/rollback-after.log`; `evidence/rollback-before.log` specifically fails the pre-attempt-pose check.

### Counters and controls

The current test uses per-car `last_invalid_world_recoveries` rather than relying solely on the backend-wide counter. This addresses the earlier global-counter finding. The failure case checks race tick, per-car recovery count, safe anchor, and hold duration. It does not explicitly assert backend-wide counters or every command/planner field; those are supported by code inspection rather than direct assertions.

The small-displacement case now starts with a two-tick hold and verifies recovery restores it to 11, addressing the earlier hold-lifetime coverage gap.

### Prior-review correction

The first review’s inference that baseline overlap recovery should succeed through the generic retry loop is contradicted by the recorded baseline:

- `evidence/before-final.log`: five failures, including overlap refusal with `accepted endpoint hull overlaps static geometry`.
- `evidence/after-final.log`: all 13 checks pass.
- `evidence/before-expanded.log`: three failures; `after-expanded.log`: all 11 pass.

The overlap case therefore demonstrably distinguishes the baseline from the fix.

### Remaining non-blocking observations

- The freed-held-body path still dereferences `item.body` before a validity check, but this is pre-existing and low impact.
- The overlap target remains heuristically selected rather than explicitly proven to overlap the hull, although the baseline refusal and post-fix recovery provide strong behavioral evidence for this fixture.
- Failure rollback restores only the held body. Earlier proposal-loop processing of other cars is not globally transactional, but I found no concrete harmful persistent mutation on the exercised path.

## Not independently tested

I did not change files or run commands or tests. I did not independently execute the Godot labs, reproduce Jolt synchronization, validate target geometry, or exercise unavailable anchors, freed bodies, multiple displaced held cars, fallback anchors, or exact-transform behavior on rotated/banked/elevated roads. Runtime conclusions are based on the supplied evidence logs and static inspection.
