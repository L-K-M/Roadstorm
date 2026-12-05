# Yaw retry review

Reviewer: StepFun Step 5 through Pi (`pi-stepfun`). Reviewed private diff SHA-256 `f2e2e74d7d07c77e65096e202955d4165026429e485094e520161660d08b94a0`.

Reviewed the diff at the requested SHA-256 and read the motion, probe, resolver, motor, and regression code. No files edited and no tests run.

### Findings

1. **[P1] Yaw retry commits velocity and drift state produced by the rejected heading**
   `work/agents/resume-yaw-contact/candidate-backend.gd:442-443` reverts only the proposed basis/heading. It leaves `proposed_velocity_m_s` and `motor_states[id]` derived from the original yaw. At `:518-524`, the original motor state and drift proposal are committed, then the body heading is overwritten with the retained heading while velocity remains the resolver result derived from the rejected yaw’s motor proposal.
   The motor rotates velocity toward the new nose during tire grip, so steering into the wall can change momentum direction even though the committed nose never turns. Repeated blocked ticks can accumulate artificial slip and alter subsequent handling. When drift is enabled, `_commit_drift()` at `:520` also commits state evaluated against the rejected heading. Recompute or consistently roll back these channels when suppressing yaw.

2. **[P2] Invalid-world recovery remains non-transactional across a refused tick**
   This is primarily inherited behavior, but the candidate’s additional retry path exposes the same fail-closed gap. `_recover_invalid_world()` at `candidate-backend.gd:674-694` immediately moves the body and changes runtime progress, recovery count, planner, hold state, and rules immunity through `place_on_route()`. If a later recovery fails, `:451-453` returns without restoring earlier recovered cars. If the retry loop ultimately refuses at `:471-472`, those mutations likewise remain despite no race-clock commit.
   `RaceMotionTick` rolls back body commits, but it cannot roll back these backend-side recovery mutations. A multi-car failure can therefore leave recovered cars physically and logically advanced while the tick reports refusal.

3. **[P2] The regression does not establish that the yaw-retry branch ran or that Comet stayed on the road**
   `work/agents/resume-yaw-contact/targeted-regression.gd:135-136,174-175` checks only whether Comet appears in `last_invalid_world_recoveries`. A successful yaw retry is deliberately absent from that list, so the test passes without observing a retry, retained heading, unchanged velocity, or a valid final trajectory. It also does not check Comet’s lateral position, rules recovery count, or hold state. Passing therefore does not prove the asserted “stays on the road” behavior.

4. **[P2] Retry ordering, fallback recovery, simultaneous failures, and injected recovery lack direct coverage**
   The changed test has no deterministic case where:
   - one car retries yaw and another requires recovery in the same tick;
   - the yaw retry itself fails and must fall back to safe-anchor recovery;
   - multiple cars exhaust their retries or hit the iteration bound;
   - a later failure verifies rollback of earlier recovery mutations.

   The injected-overlap check at `targeted-regression.gd:183-185` also uses the **global** recovery counter, so an unrelated car’s recovery can satisfy it. It does not verify that the injected human was recovered, that its anchor is non-overlapping, or that no other body moved. The supplied targeted run ending at tick 500 does not exercise this injection at all.

### Areas that look sound

- The endpoint-overlap refusal occurs before resolver processing or body commit, and every retry constructs a fresh probe and reruns the complete motion tick.
- Each car gets at most one yaw retry. With eight active cars, the 16-iteration bound accommodates eight retries followed by eight recoveries.
- The retry is restricted to the specific static endpoint-overlap refusal and requires an actual basis change.
- Multi-car resolution is rerun from updated shared inputs rather than retaining an earlier resolver result.
- The candidate does not introduce continuous-rotation checking; the existing endpoint-only guarantee remains explicit in `candidate-world.gd:220-223`.
