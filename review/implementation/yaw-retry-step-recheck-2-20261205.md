# Yaw retry review

Reviewer: StepFun Step 5 through Pi (`pi-stepfun`). Reviewed private diff SHA-256 `5a0638c82d4b5ec5fa8a2b425931b9f5ae632ffd90169fb2f34937fff34bd71b`.

Reviewed the supplied diff at SHA-256 `5a0638c82d4b5ec5fa8a2b425931b9f5ae632ffd90169fb2f34937fff34bd71b`, the exact `candidate-backend-v2.gd`, prior `review-step.log`, and supporting source. No edits or tests run.

## Assessment

The revised retry fixes the original inconsistent-heading defect for the normal grounded path:

- `candidate-backend-v2.gd:445-483` recomputes the motor with neutral steering, then consistently replaces the transform, heading, velocity, and motor state.
- With zero steering, `ArcadeMotor.propose()` cannot perform stability-assist nose correction because that requires slip-growing yaw. The retained start basis and `input.start_heading_rad` therefore agree with the recomputed motor heading.
- Displacement comes from the recomputed motor rather than the rejected steering proposal.
- Grounded vertical displacement is reconstructed using the original support witness and start basis.
- Airborne vertical movement reuses the original proposal’s Y delta at `:476-477`, avoiding a second gravity integration.
- The original drift proposal remains in `drift_states` and is committed unchanged; only the motor is recomputed with its blend/stability values.
- Each retry reruns the complete motion tick with a fresh probe, so static checks, car contacts, resolver results, and final plans are recomputed for all cars.

I found no remaining inconsistency in those revised channels.

## Actionable findings

### 1. [P2] The regression still does not prove a yaw retry occurred or corrected the original defect

`work/agents/resume-yaw-contact/targeted-regression.gd:134-136,174-175`

The new assertion checks only that Comet was absent from `last_invalid_world_recoveries` during the first 500 ticks. That remains compatible with:

- no endpoint-overlap refusal occurring;
- the original steering proposal succeeding;
- an unrelated failure path suppressing recovery;
- a yaw retry occurring but committing inconsistent velocity or heading.

The test never observes the rejected proposal, retained heading, recomputed velocity, or committed basis on the retry tick. It also does not directly assert Comet’s lateral position or road validity.

**Action:** instrument the retry with an explicit per-tick witness, such as car ID, rejected heading, retained heading, and retry result. Add a deterministic endpoint-overlap case that asserts the witness exists, final basis equals start basis, and velocity/displacement match an independently computed neutral-steering proposal. Retain the no-recovery assertion as a secondary check.

### 2. [P2] New retry branches still lack deterministic failure and multi-car coverage

`candidate-backend-v2.gd:420-500`; `targeted-regression.gd:127-185`

The supplied regression does not deterministically exercise:

- one car retrying yaw while another requires safe-anchor recovery;
- a neutral-steering retry failing and falling back to recovery;
- multiple cars retrying in one tick;
- iteration exhaustion with eight cars;
- a later failure after an earlier successful retry;
- rollback of backend-side recovery mutations after a refused tick.

The implementation appears to handle these paths correctly: each car is limited to one retry, the 16-iteration bound accommodates eight retries plus eight recoveries, and a failed retry proceeds to recovery. However, that conclusion is source-based, not established by the supplied test.

**Action:** add focused backend cases with controlled proposals and failure injection for these paths. Assert all bodies and runtime state after each case, including the refused-tick cases.

### 3. [P2, inherited] Invalid-world recovery remains non-transactional

`candidate-backend-v2.gd:714-737`, called at `:306-320,326-334,490-492`

This is the unresolved portion of prior finding 2. `_recover_invalid_world()` immediately moves the body and mutates progress, recovery count, planner, hold state, intent, air velocity, and rules immunity. If a later proposal/recovery fails, or the retry loop ultimately refuses, earlier recovery mutations are not rolled back.

`RaceMotionTick` rolls back body commits, but it cannot roll back these backend-side mutations. The expanded retry loop increases the number of paths where this matters.

**Action:** snapshot recovery-affected backend state before the first mutation and restore it on every refusal path, or defer recovery mutations until the tick is known to commit.

## Prior findings

- **Prior finding 1: resolved.** Motor state, velocity, displacement, and heading are now recomputed consistently.
- **Prior finding 2: still open, inherited.** See finding 3.
- **Prior findings 3 and 4: partially improved but still open.** Early Comet recovery is now detected, and rivals must clear the former blockage, but retry execution and failure/rollback behavior remain unproven. See findings 1 and 2.

The existing endpoint-only rotation guarantee remains unchanged and explicitly documented in `candidate-world.gd:220-223`; this patch does not introduce continuous-rotation checking.
