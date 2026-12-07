# StepFun review rounds, Jolt race backend defects (2026-12-07)

## Round 1

- [minor] `src/race/race_route_motion.gd:408` (also `:296-299`, `:607-609`): the station tolerance is not a general geometric bound. Projection scales a cross-section offset by `station_span / chord_length`, but the bound uses only `chord_sine`; interpolated gate axes are also independently normalized rather than orthogonalized. The 1 mm allowance covers the six measured courses, but a tighter valid bend can still refuse a legal edge/height crossing. Include those terms and add a tight-bend regression.
- [minor] `tests/presentation/test_jolt_stuck_recovery.gd:94-112`: the regression proves the stuck car's progress/pose outcome, but not full rollback parity for telemetry, impact-feed state, rules snapshots, or other cars' recomputed motion. The implementation keeps impacts and telemetry after the final commit, but the evidence's complete-restore claim is not directly covered by this test.
- [minor] `docs/evidence/jolt-defects-20261207.md:171-174`: “All have identical digests” conflicts with the item 1a changes at `:220-223` and the pre-fix `0856ddf472b4` versus post-fix `b40ebbf32792` Alpine seed 1 logs. Qualify which runs are post-fix.

Item 1's route-motion change has no kinematic caller; item 3 is Jolt-only and restores the temporary mask. Item 5's retry is bounded, uses no tick RNG, and restores logical car/rules/recovery state before rerunning. No important defects found.
VERDICT: PASS
