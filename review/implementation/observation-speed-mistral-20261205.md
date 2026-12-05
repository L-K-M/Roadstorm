# Observation speed independent review

Reviewer route: Mistral Large 4 via Pi. The reviewer examined the candidate before the explanatory comment and added boundary and trace checks. Its full-race and repeated-recovery comparison remains open.

Review complete. I compared all four files in full. Here is the independent assessment.

## What changed

The candidate differs from `src/race/race_simulation.gd` in exactly one hunk, inside `_observation()`'s neighbor loop:

```gdscript
# original: ego projection recomputed per neighbor
neighbour.rel_forward_speed_m_s = other.car.forward_speed_m_s() - p_runtime.car.forward_speed_m_s()
neighbour.rel_lateral_speed_m_s = other.car.lateral_speed_m_s() - p_runtime.car.lateral_speed_m_s()

# candidate: cached ego projection reused
neighbour.rel_forward_speed_m_s = other.car.forward_speed_m_s() - observation.ego_speed_m_s
neighbour.rel_lateral_speed_m_s = other.car.lateral_speed_m_s() - observation.ego_lateral_speed_m_s
```

Everything else (both files scanned line by line) is identical: ego field assignment order, ranking selection, the `absf(gap) > NEIGHBOR_AHEAD_M` filter, neighbor append order, recovery, and tick plumbing are untouched.

## Exact numeric preservation: holds

- `CarState.forward_speed_m_s()` is `velocity_m_s.dot(forward_vector())` and `lateral_speed_m_s()` is `velocity_m_s.dot(right_vector())` — pure, side-effect-free functions of `velocity_m_s` and `heading_rad` (`src/simulation/car_state.gd`). No RNG, no clock, no mutation.
- Between the ego assignment (`observation.ego_speed_m_s = ...`) and the neighbor loop, `p_runtime.car` is never mutated in `_observation`, so the recomputed value in the original is bit-identical to the cached one. The subtraction operands are therefore exactly the same floats, and GDScript float arithmetic is deterministic — `rel_forward_speed_m_s`/`rel_lateral_speed_m_s` are bit-exact, not approximately equal.
- `observation.ego_speed_m_s` / `ego_lateral_speed_m_s` themselves carry the same values as before, so downstream planner consumption and `is_valid()` finiteness checks are unchanged.
- The validator's independent recomputation (`velocity_m_s.dot(Vector2(sin(h), cos(h)))`) uses the identical expression as `forward_vector()`, so its `==` assertions are a valid bit-exactness check, and they pass by construction.

## Neighbor validation, ordering, recovery: preserved

- The `NEIGHBOR_AHEAD_M` gap filter, gap/lateral computations, and iteration over `ranking` are unchanged; neighbor list order and membership are identical.
- NaN/Inf behavior is preserved: NaN ego velocity propagates to cached ego and to every relative speed (`x - NaN = NaN`), so `is_valid()` fails via the `_finite(ego_...)` and per-neighbor `is_finite()` checks exactly as before. Same for a NaN neighbor velocity. The validator's two NaN cases cover this.
- Recovery: `_recover()` zeroes heading and sets velocity to `(0, RECOVERY_SPEED_M_S)`, clears `last_planner_telemetry` so the next running tick replans; `_observation` is called fresh each replan, and the cache is per-call, so recovery and observation ordering are unaffected. Post-recovery `forward_speed_m_s()` = 2.0 either way.

## Corner cases and assumptions

1. **Purity assumption**: caching is only exact because the projections are pure and deterministic. True today; any future side effect in those methods would silently change relative speeds.
2. **Immutability-during-loop assumption**: the cache assumes the ego car is not mutated inside the neighbor loop. True now, but not enforced or commented in the candidate — a worthwhile one-line comment.
3. **Zero-neighbor case**: ego projections still computed exactly once; no division or lazy path affected.
4. **Instrumented subclasses**: the only observable behavioral difference is call count (`CountingCar` sees 1 call instead of 1+N). This is the intended optimization and matters only for test doubles.
5. **Jolt backend**: `_observation` still reads the route-local `CarState`; caching is backend-independent.

## Tests required / recommended

The provided `work/agents/resume-observation-speed/validate_speed.gd` is a sound integration check (call counts == 1, bit-exact ego and per-neighbor projections, NaN ego/neighbor invalidity, neighbors actually present), but it verifies internal consistency, not equivalence to the original. Required additions:

- **Digest-equivalence regression**: run identical seeds/participants/options through both versions over full races (including stuck/shortcut-heavy and multi-car traffic scenarios) and compare `RaceSimulation.digest(...)` outputs and telemetry arrays — the strongest proof of exact preservation, including recovery paths.
- **Recovery-path test**: force repeated stuck/shortcut recoveries and assert `recovery_count`, post-recovery observations, and reset-generation values match the baseline.
- **Boundary test**: a neighbor exactly at `NEIGHBOR_AHEAD_M` (filter uses strict `>`) and zero-neighbor observation.

**Verdict**: the cached ego projections preserve exact numeric values and all neighbor validation, ordering, and recovery behavior; the change is safe as written, subject to the purity/immutability assumptions above and the digest-equivalence test. No files were edited.
