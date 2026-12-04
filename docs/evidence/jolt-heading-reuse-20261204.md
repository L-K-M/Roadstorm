# F1 follow-up: heading-change static-plan reuse

## Disposition

**Excluded.** The optimization is not generally equivalent to the original fallback. The original `outcome.final_heading_rad == car.start_heading_rad` guard is restored, and `src/race/race_motion_tick.gd` is byte-identical between the baseline and safe candidate snapshots.

The safe candidate retains only:

- Removal of the discarded default-argument `Motor.propose()` call when drift revision is active.
- `ClassicPlanner.follow()` path/tuning caching keyed by decoded target offset and speed, cleared on reset.

## Packaging defect and fix

The second independent review found that the added heading-reuse lab referenced `RaceMotionTick.release_initial_plan_reuse_calls`, a private instrumentation counter absent from the production patch. This was reproduced on a plain `1265fc5` export with the then-current production patch: `heading_reuse_lab.gd:106,108` failed to compile, and the bounded Godot invocation timed out after printing the parse errors. The failing log is `production-only/checks/reproduce-compile-failure/output.log`.

The lab no longer reads or writes any reuse counter. The demonstrated counterexample is protected by an explicit `REFUSED_FINAL_PLAN` assertion, and the pair-contact regression is protected by asserting that contacted participants publish final-phase correction plans. No production counter or other runtime state was added.

A fresh plain export with only the revised production patch imports, compiles and passes the 38-case lab. The production patch still does not modify `src/race/race_motion_tick.gd`.

## Counterexample

Case `start_overlap_tangent_yaw` in `tools/race_motion_tick_lab/heading_reuse_lab.gd`:

- Wall inner face: `x = 1.0 m`.
- Start: hull heading 90 degrees at the origin, already overlapping the wall.
- Proposal: translate `0.5 m` along world +Z and rotate to heading 0, where the final hull is clear.

| Result | Baseline | Rejected optimized candidate |
| --- | --- | --- |
| Historical private reuse-counter delta | 0 | 1 |
| Status | 5, `REFUSED_FINAL_PLAN` | 6, `FAILED_COMMIT` |
| Reason | `accepted endpoint hull overlaps static geometry` | `prediction/commit discrepancy 0.781154 m exceeds 0.001000 m` |
| Rollback flag | false | true |
| Committed cars | none | none |

Both leave the body unmoved, but the refusal classification differs. `RaceJoltBackend._invalid_world_refusal()` includes `REFUSED_FINAL_PLAN` and does not include `FAILED_COMMIT`, so the optimized candidate would change upstream recovery behavior.

Evidence: `measurements/heading-reuse-overlap-comparison.json`.

## Targeted coverage

The real-Jolt lab runs 38 cases:

- Heading-only clear and wall-boundary cases.
- Diagonal translation with yaw.
- Wall grazing at gaps from -1 mm to +1 mm, including exact touch.
- Sliding contact at the same gap range.
- Start-overlap yaw-only, tangent, away and toward cases.
- Pair clear, near-clear, contact and contact-with-clear-third cases.

Each case records input/start/final transforms, initial/travel/correction plans, accepted segments, wall witnesses, pair witnesses, resolver digest and commit result. Collider IDs are normalized to stable ordinals. The lab uses only shipped result data and has no private-counter dependency.

After restoring the guard, baseline and safe candidate match in all 38 cases at `1e-9` tolerance. The production-patch-only comparison is `measurements/heading-reuse-production-only-comparison.json`; the earlier instrumented-snapshot comparison remains `measurements/heading-reuse-safe-comparison.json`.

## Negative controls

1. **Endpoint overlap check disabled:** six expected wall-refusal cases incorrectly committed, and the demonstrated counterexample changed from `REFUSED_FINAL_PLAN` to `FAILED_COMMIT`. The production-patch-only lab exited 1 with `failed: 7`.
   - Log: `production-only-fixed/checks/heading-negative-endpoint/output.log`.
2. **Fast-path guard reduced to heading equality:** the counterexample changed refusal classification and both `pair_contact_yaw` participants omitted required final-phase planning. The production-patch-only lab exited 1 with `failed: 3`.
   - Log: `production-only-fixed/checks/heading-negative-unsafe-reuse/output.log`.

Both source mutations were restored. SHA-256 before/after files are `production-only-fixed/checks/pre-negative-sha256.txt` and `production-only-fixed/checks/post-negative-sha256.txt`.

## Safe-candidate verification

- Shared motion/contact lab: 445/445 on both snapshots; deliberate failure control still exits 1 with `pass:false`.
- Real-Jolt paired-contact lab: 549/549 on both snapshots with identical logs.
- Real-Jolt eight-car contact lab: 13,773/13,773 on both snapshots with identical logs.
- Targeted heading-reuse lab: 38/38 cases and 410 checks on the production-patch-only snapshot; baseline comparison passes at `1e-9`.
- Runtime lab: 54/54 on both snapshots.
- Safe runtime traces are byte-identical, SHA-256 `5ffb8faa27a27c2b42d03c2f23d790827ffe9076872edb29ca4cee1886011883`.
- Safe runtime p99: baseline 5.186 ms, candidate 5.075 ms. One paired run only; the 4 ms gate remains open.
- Production-patch-only project scan passes with 2,687 files, 503 scripts, 16 scenes, zero failures and zero warnings. Canonical `ci.sh validate` passes on that same plain snapshot.

## Reproduction commands

```sh
work/agents/release-resume-jolt/run_check.sh baseline heading-reuse-fixed-packaging 0 \
  --script res://tools/race_motion_tick_lab/heading_reuse_lab_entry.gd
work/agents/release-resume-jolt/run_check.sh production-only-fixed heading-reuse-final 0 \
  --script res://tools/race_motion_tick_lab/heading_reuse_lab_entry.gd
python3 work/agents/release-resume-jolt/analyze_heading_reuse.py \
  work/agents/release-resume-jolt/baseline/checks/heading-reuse-fixed-packaging/output.log \
  work/agents/release-resume-jolt/production-only-fixed/checks/heading-reuse-final/output.log \
  > work/agents/release-resume-jolt/measurements/heading-reuse-production-only-comparison.json
```

The rejected-candidate comparison used `candidate/checks/heading-reuse-overlap/output.log` and is preserved separately.

## Limitations

- The equivalence result after exclusion is empirical on the 38 targeted cases and the 1,500-tick runtime witness, not a formal proof for every possible Jolt geometry.
- The safe candidate's performance improvement is not established by one paired run.
- The second review's packaging defect is fixed and reproduced as resolved on a plain snapshot, but no fresh independent re-review, production integration, full CI test/export, renderer, four-view or cross-platform verification was performed.
