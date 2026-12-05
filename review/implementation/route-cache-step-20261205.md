# Route cache independent review

Reviewer route: StepFun Step 5 through Pi (`pi-stepfun`). Reviewed candidate diff SHA-256 `8457d8fd6290ea85ae4382d2215fe18d0dc8933e26ae1041c8834be3cfd3f2e2`.

## Result

No blocking correctness or behavioral regression found in the exact candidate.

`route-cache.diff` SHA-256 matches the supplied `8457d8fd6290ea85ae4382d2215fe18d0dc8933e26ae1041c8834be3cfd3f2e2`. The candidate script SHA-256 is `8df9d95e9a826900b1936d2787cf19b47cdd39b48e23b0ec29671f7da1524eac`.

## Findings

No actionable findings within the supported `CourseProgress.Progress` contract.

Two limitations are worth recording:

1. **Cache assumes sample positions remain immutable.**
   `work/agents/resume-route-cache/candidate/src/race/race_route_motion.gd:153-158` snapshots chords and squared lengths once, while `:230-231` still reads current sample positions. Mutating a sample position after construction would mix a new anchor with an old chord, unlike the baseline. However, the sample contract exposes getter-only properties at `work/agents/resume-route-cache/candidate/src/course/course_progress.gd:251-267`, and `Progress.make()` copies the sample array at `:951`; normal course replacement constructs a new route backend. I found no supported mutation path, so this is a private-member-escape limitation, not a demonstrated regression.

2. **Cache size is proportional to the entire route, without an independent cap.**
   `race_route_motion.gd:136-137,153-158` adds one `Vector3` plus one float64 per sample segment, roughly 40 bytes per segment plus container overhead. This is bounded by the supplied sample count, not the search radius. Construction also performs this full-route pass. Given existing route sizes, I do not consider this a concrete defect, but unusually large synthetic routes should be included in any future memory qualification.

## Review notes

- For immutable samples, cached chords and squared lengths use the same `Vector3` arithmetic and types as the baseline. The projection formulas, comparison tolerances, tie-breaking, closed-course unwrapping, virtual prestart segment, frames, statuses, and sweep logic are otherwise unchanged.
- Initialization creates exactly `max(0, sample_count - 1)` entries. Null progress skips the cache; zero/one-sample routes cannot pass `_input_valid()`. Ordinary builder validation rejects nonfinite frame positions and nonmonotonic stations.
- Existing search bounds remain intact: candidate selection is still local and bounded. This cache does not introduce a per-query all-route scan.
- Production construction is once per backend at `work/agents/resume-route-cache/candidate/src/race/race_jolt_backend.gd:99-106`. Placement and tick sweeps use the same route instance at `:192-194` and `:465-477`; successful sweeps advance its cursor, while failed/recovered sweeps retain the prior valid projection.

## Verification limitations

Per instruction, I edited nothing and invoked no tests. I accepted the reported 15,000 randomized comparisons, open-route tests, and real Jolt traces without independently inspecting their complete logs or reproducing them. The randomized comparison covers `project()` on three fixtures; it does not directly compare `sweep()` sequences, cache allocation behavior, or private-member mutation of samples.
