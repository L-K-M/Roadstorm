Reviewer route: Command Code `stealth/glyph-cluster:free`.

# Scoped review: witness status-enum correction

## Scope
Reviewed only the stated correction: remove the unused `RaceMotionTick.Status.REFUSED_RESPONSE_WITNESS` enum value and add the probe assertion that `FAILED_COMMIT` remains numeric `6`. Compared current working files and `work/agents/release-resume-witness-integration/source` copies against the provided negative/fixed status logs; I did not run Godot/tests and did not edit shared files.

Patch hash `132e91a4698e2d99516a896d5d4eadc46310e7fbd23448eed55b8dc91445f3a1` is not present in this local git object set, so I could not `git show` it. Source equivalence was checked by diffing the integration source snapshot against the working files.

## Actual change (matches stated correction)

- `src/race/race_motion_tick.gd`: removed `REFUSED_RESPONSE_WITNESS` from `Status`, leaving `FAILED_COMMIT` as the final enum member. This restores `FAILED_COMMIT == 6`.
- `tools/contact_witness_lab/response_operation_probe.gd`: added `check(int(RaceMotionTick.Status.FAILED_COMMIT) == 6, "failed commit telemetry status remains 6")` in `_commit_rollback()`.
- `work/agents/release-resume-witness-integration/source/src/race/race_motion_tick.gd` and `.../source/tools/contact_witness_lab/response_operation_probe.gd` are identical to the corresponding working files (`diff -u` empty).
- `src/simulation/car_car_resolver.gd` working copy has the larger witness-patch changes relative to HEAD, but is identical to the integration source copy (`diff -u` empty); no status-enum correction was needed there.

Relative to HEAD the working tree includes the full witness integration (large diffs in tick/resolver/probe). The scoped correction within that is only the enum-slot removal plus the numeric assertion; no other `RaceMotionTick.Status` members, names, or ordering changed.

## Evidence from provided logs

- `status-negative.log`: fails only `commit_rollback` (`failed 1`, `pass false`) with `RACE_MOTION_TICK_FAIL [commit_rollback] failed commit telemetry status remains 6`; summary reports `commit_rollback.status = 7`.
- `status-fixed.log`: same probe passes (`failed 0`, `pass true`, `checks 273`) and reports `commit_rollback.status = 6`.
- The two summaries are otherwise equivalent on the checked committed witness outcomes: same case set, same digests (`legacy_digest`/`witness_digest` values), same operation/kind counts, same refusal/rollback flags, same `default_disabled` baseline digest `3c43e01e...`, and same trace-guard bound/late probe count. The only observed delta is the expected `commit_rollback.status` value.

## Important effects / risk

- Positive/required: preserves existing `FAILED_COMMIT` numeric telemetry (`6`) for consumers that persist or compare status integers. The added probe assertion makes this contract executable.
- No behavior change in resolver/tick control flow: `RaceMotionTick` still emits `Status.FAILED_COMMIT` by name at the same rollback/refusal sites; only the removed unused enum slot affected numeric value.
- Low regression surface: repo search shows `FAILED_COMMIT` referenced by name in tick code and tests/probes (`tools/impact_feed_lab/validate_impact_feed_lab.gd` also assigns `RaceMotionTick.Status.FAILED_COMMIT` by name). I found no `REFUSED_RESPONSE_WITNESS` references.

## Validation gaps

- I did not run `tools/contact_witness_lab` or other suites locally; this review relies on the provided status logs and source comparison.
- I could not verify the named patch hash object directly (not present in local git objects). Equivalence is established against the current working/source-snapshot files and the stated symptom/fix.
- `tools/contact_witness_lab/response_operation_probe.gd` is not in `HEAD` (untracked/new in this working state), so its “against HEAD” comparison is only that it is newly added; the correction-specific assertion is present in both the working copy and the integration source snapshot.
