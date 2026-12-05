# Yaw retry review

Reviewer: StepFun Step 5 through Pi (`pi-stepfun`). Reviewed private diff SHA-256 `84caef5ba50db7807fca3ad114e6df342e4df9b83c8391eaf76c6ea55ed6abb0`.

Reviewed the exact candidate diff, `candidate-backend-v3.gd`, `witness-regression.gd`, v2, and `review-step-v2.log`. No edits or tests run.

Scope verified:

- Diff SHA-256: `84caef5ba50db7807fca3ad114e6df342e4df9b83c8391eaf76c6ea55ed6abb0`
- Base `main`: `7a6fc5ae13c90e2d6f6f23c1c1700adf1cb5882c`
- v3 adds only the observer and witness assertions to v2.

## Actionable findings

### 1. [P2] The witness records an attempted retry, not a successfully committed live retry

`candidate-backend-v3.gd:487-503` calls `_yaw_retry_observer` before rerunning `motion.tick`. `witness-regression.gd:183-204` then checks the witness and `comet.last_result`, but never binds that witness to a successful same-tick retry outcome.

There is a concrete false-positive path: rules recovery can relocate the body at `candidate-backend-v3.gd:598-603`, after `item.last_result` was assigned at `:534`. The assertion at `witness-regression.gd:203` reads that stale `last_result`, not `comet.body.global_transform`, so it can report the original committed heading even if rules subsequently moved the body. The aggregate check at `:205-206` only tracks invalid-world recovery, not rules recovery.

**Action:** include tick and attempt identity plus the retry result in the witness. On that same tick, assert `last_result.ok`, the matching car result exists, Comet was not recovered, and `comet.body.global_transform` equals the published final transform.

### 2. [P2] Neutral velocity and travel are checked only on the pre-commit proposal

`witness-regression.gd:193-201` compares expected neutral-motor values with `witness["velocity_world"]` and `witness["proposed_transform"]`. Those are the values supplied to the retry at `candidate-backend-v3.gd:481-486`, not the committed resolver result.

The test therefore does not prove that neutral travel or velocity survived the complete motion tick. An arbitrary committed translation with the original basis could still pass. The final-basis assertion at `witness-regression.gd:203` checks only basis, not final origin or actual body pose.

**Action:** compare the same-tick committed `CarResult` with the expected neutral proposal. For a deterministic no-contact case, assert final origin, accepted travel, and final velocity directly. If wall or resolver modification is allowed, encode those expected adjustments explicitly rather than checking only the input proposal.

### 3. [P2] The “validated route pose” assertion does not prove a safe pose

`witness-regression.gd:140-145` treats `projection_valid` plus zero recovery hold as safety evidence. However, `projection_valid` is derived from route sweeping at `candidate-backend-v3.gd:541-542`; it is not a static-collision safety check. It can also describe the pre-rules pose while the body has since been relocated.

The check also occurs at tick 500, not on each witnessed retry tick, so it does not establish the safety of the actual retry commit.

**Action:** on each witness tick, assert body equals `last_result.final_transform`, `last_safe_transform` equals that transform, no recovery occurred, and a `WorldPhysics.Session.plan(final_transform)` succeeds without overlap. Retain `projection_valid` as a separate route-validity assertion.

### 4. [P2] Retry failure and multi-car failure semantics remain unproven

No new case exercises:

- neutral motor refusal followed by safe-anchor recovery;
- a retry whose `motion.tick` fails;
- multiple cars retrying in one tick;
- eight retries plus eight recoveries reaching the 16-iteration bound;
- a later failure after an earlier successful retry;
- refused-tick rollback.

Source inspection suggests the intended fail-closed behavior is present: neutral-motor refusal falls through to recovery at `candidate-backend-v3.gd:460-461,505-524`, retries rerun the full tick at `:500-504`, and final failure refuses at `:525-526`. The 16-iteration bound is sufficient for eight cars under the one-retry/one-recovery design. These conclusions are not established by `witness-regression.gd`.

**Action:** add focused controlled cases for those paths and assert bodies, runtime state, recovery counters, and iteration exhaustion after each case.

## Inherited issue, not introduced by v3

Invalid-world recovery remains non-transactional. `_recover_invalid_world()` immediately mutates body placement, progress, command, recovery count, planner, intent, hold state, air velocity, and rules immunity at `candidate-backend-v3.gd:728-747`, with callers recording recovery at `:505-510`. If a later retry or recovery fails, or the loop finally refuses at `:525-526`, those backend-side mutations are not rolled back. `RaceMotionTick` only rolls back body commits.

This is the same inherited finding from `review-step-v2.log`; v3 increases the number of paths exposed to it but does not introduce it.

## Overall

I found no new production-backend correctness defect in the v3 observer additions. The new witness improves coverage, but `witness-regression.gd` still does not fully prove a successful live retry, committed neutral velocity/travel, original committed body basis, or static-safe pose. The supplied `full-witness-v3.log` reports 77 checks and zero failures, but those checks retain the gaps above.
