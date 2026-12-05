# Yaw retry review

Reviewer: StepFun Step 5 through Pi (`pi-stepfun`). Reviewed private diff SHA-256 `b32efbc092950419b1c3433f7e0e986a612780b2876845f9e47045e33ac37314`.

Reviewed the exact v4 candidate read-only. No tests or edits were run, `HOME` was unchanged, and the forbidden watchdog source path was not inspected.

## Verdict

No new production-backend correctness defect was found in the v4 delta. The explicit recovery cap is correct, and the witness fixes the live-retry and static-safe-pose concerns. The committed neutral velocity/travel concern is only partially addressed, and the inherited non-transactional recovery issue remains.

`candidate-v4.diff` SHA-256 matches:

`b32efbc092950419b1c3433f7e0e986a612780b2876845f9e47045e33ac37314`

## Confirmed behavior

### Eight-recovery cap and doubled bound

`candidate-backend-v4.gd:423-424,506-508` now has:

- A 16-iteration loop, `MAX_INVALID_WORLD_RECOVERIES_PER_TICK * 2`.
- An independent `invalid_recovery_attempts` counter.
- A hard refusal before a ninth recovery.

This has no off-by-one error for eight cars. Eight yaw retries plus eight recoveries consume exactly 16 iterations, and the eighth recovery still reruns `motion.tick` before the loop exits. Exhaustion with a remaining failure reaches the fail-closed refusal at `:529`.

### Same-tick successful retry

The observer fires immediately before the retry tick at `candidate-backend-v4.gd:490-504`. The witness processes only entries appended during the current `advance_fixed_tick`, then requires:

- `last_result.ok`
- A non-null Comet result
- Committed basis equal to the tick-start basis
- Body, result, and saved safe pose equality
- No invalid-world or rules recovery
- A successful static-clearance plan

These assertions are at `witness-regression-final.gd:188-220`. They address the v3 stale-result and post-retry rules-relocation false-positive paths.

### Static safety and no recovery

The new `WorldPhysics.Session.plan(committed)` check at `witness-regression-final.gd:218-220` is a genuine static-collision check, unlike route projection. Together with body/result/safe-pose equality and the recovery-count assertions, this fixes review concern 3.

### Same-tick injected recovery

`witness-regression-final.gd:185-187` directly checks that the injected human appears in `last_invalid_world_recoveries` immediately after tick 750. This fixes the prior global-counter false positive. It proves same-tick recovery reporting, though it does not independently assert the recovered human’s final safe pose or an exact recovery-counter delta.

## Remaining findings

### 1. Committed neutral velocity/travel remains unproven

`witness-regression-final.gd:193-206` independently verifies the neutral motor’s proposed velocity and planar travel. It does not inspect the committed `CarResult.final_velocity_m_s` or `accepted_travel_m`.

The later body/result/safe-pose checks prove internal consistency, not that committed travel equals the neutral proposal. An arbitrary static-clear committed translation with the original basis could still satisfy those assertions.

This is a coverage gap, not evidence of a production defect. **Committed velocity must not be required to equal the neutral proposal unconditionally: wall limiting and car-contact resolution may validly change it.** A stronger test should use a deterministic no-contact case for equality, or explicitly model the expected wall/resolver adjustment.

### 2. Inherited recovery transactionality issue remains

`_recover_invalid_world()` still immediately mutates body placement, progress, command, recovery count, planner, intent, hold state, air velocity, and rules immunity at `candidate-backend-v4.gd:732-747`. If a later retry/recovery fails or the loop refuses at `:529`, those backend mutations are not rolled back.

`RaceMotionTick` rolls back body commits, but not these backend-side changes. This is inherited from v2/v3, not introduced by v4, but remains a real correctness risk.

### 3. Failure and boundary branches remain untested

The supplied witness still does not deterministically exercise:

- Neutral-motor refusal followed by recovery
- A retry whose `motion.tick` fails
- Multiple yaw retries in one tick
- Eight retries plus eight recoveries reaching the 16-iteration boundary
- A ninth recovery being refused
- A later failure after an earlier successful retry or recovery
- Refused-tick rollback of backend recovery mutations
- Controlled airborne and drift-enabled retry branches

## Supplied evidence

`full-witness-final-v4.log` reports 98 checks and zero failures. Its functional witness passes, but it reports `eight_car_tick_budget_pass: false` with p99 `5.718 ms` against a `4.0 ms` budget, so it must not be used as a performance-pass claim.
