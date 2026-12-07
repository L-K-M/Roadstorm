# StepFun review rounds, quarantine-learning (2026-12-07)

## Round 1


Scope: read-only review of `work/agents/quarantine-learning/fix.diff`, the applied tree at `work/agents/ql-verify/src/`, its evidence, worker logs and cited commits. No Godot, build, export, network, agent or external-repository access was used.

## Important findings

1. **The constant-policy negative control still cannot enforce plan 13.5.** The plan says all six constant/unsafe policies must not pass the finish/recovery gates (`work/agents/ql-verify/src/docs/evidence/m4b-experiment-plan-v2-20261203.md:306`). The lab only records rejection and never fails on non-discrimination (`work/agents/ql-verify/src/tools/learning_holdout_lab/validate_holdout_lab.gd:394-442`). At `0d73387`, all six finish 27/27 with zero recoveries, caps and refusals, so `plan_13_5_expectation_met` is false (`work/agents/quarantine-learning/logs/holdout-src-run1.log:10`). After the stale manifest is re-pinned, this lab can therefore pass while its required negative control fails. The prior integration record already made discrimination a pre-training prerequisite (`work/agents/ql-verify/src/docs/evidence/m4b-v2-repair-integration-20261203.md:32-38`). M4B holdout evidence is not discriminative until the coordinator resolves the gates/calibration and re-registers that decision.

2. **The new guard fails closed, but the empty-scenario summary remains misleading.** The guard records an explicit failure when scenarios are missing (`work/agents/ql-verify/src/tools/learning_holdout_lab/validate_holdout_lab.gd:341-344`), so it does not hide the lab's nonzero exit. However, `constant_policy_control` still derives `actual_rows` from six policies rather than executed rows and computes expectation from an empty `not_discriminated` list (`work/agents/ql-verify/src/tools/learning_holdout_lab/validate_holdout_lab.gd:438-442`). The guard-only log consequently reports `actual_rows:162`, `full_length:true` and `plan_13_5_expectation_met:true` with zero executed rows (`work/agents/quarantine-learning/logs/holdout-guard-only.log:9-10`). The wrapper prints that false expectation (`work/agents/ql-verify/src/tools/learning_holdout_lab/run_validation.sh:197-203`). This is misleading evidence on exactly the failure path the guard adds.

## Minor findings

3. **Corpus provenance attribution is wrong.** The evidence says the corpus was generated at `7357a9b` and last changed at `96fe491` (`work/agents/ql-verify/src/docs/evidence/quarantine-learning-20261206.md:27-29`). Git history shows the corpus bytes changed at `141e792` and `9be90a4`; `7357a9b` changed the generator/validator, while `96fe491` changed only the demonstration README. The replay conclusion itself is supported by the logs below.

4. **The README overstates the isolation provided by re-pinning.** It says any file pinned by the committed manifest now fails only `committed_manifest_contract` (`work/agents/ql-verify/src/tools/learning_holdout_lab/README.md:43-48`). The manifest also pins train/validation corpus hashes (`work/agents/ql-verify/src/tools/learning_holdout_lab/m4b_holdout_v2.json:399-420`), and the synthetic loader still checks them (`work/agents/ql-verify/src/tools/learning_holdout_lab/load_manifest.gd:269-280`). Corpus drift therefore still cascades; the statement should be limited to the files actually re-pinned.

5. **The timeout rationale is incomplete, though 900 s is defensible.** The evidence computes headroom from 210 s locally and 1.8 to 2.6 times slower hosted runners (`work/agents/ql-verify/src/docs/evidence/quarantine-learning-20261206.md:117-119`), but 210 x 2.6 = 546 s, below the old 600 s limit. The earlier full `fa380d3` run took 326 s (`work/agents/quarantine-learning/logs/holdout-fa380d3.log:10-12`), giving about 848 s at 2.6 times and supporting cautious headroom. The row itself is correctly updated to 900 s (`work/agents/ql-verify/src/tools/ci/labs.list:379`).

6. **One evidence figure is not reproducible from the supplied logs.** The 82 of 243 incomplete scenarios and 22,283 of 24,300 transitions claim (`work/agents/ql-verify/src/docs/evidence/quarantine-learning-20261206.md:42-44`) has no corresponding worker log. The preserved generator probe only proves the single-scenario 100 to 53 transition regression (`work/agents/quarantine-learning/logs/gen_probe-dde90a0.log:3`).

## Verified

- The demonstration root cause is correct. `cf550b5` matches all 100 checked records, its direct child `dde90a0` first diverges at record 0 in neighbour features, `e15763a` adds `action_decode_revision`, and `e9729b2` changes ego features 0 to 4 (`work/agents/quarantine-learning/logs/replay_diff_probe-cf550b5.log:3`, `work/agents/quarantine-learning/logs/replay_diff_probe-dde90a0.log:3`, `work/agents/quarantine-learning/logs/replay_diff_probe-e15763a.log:3`, `work/agents/quarantine-learning/logs/replay_diff_probe-e9729b2.log:3`).
- The holdout root cause is correct. `b0aa78e` added the unchanged manifest; its direct parent `fa380d3` loads it, while `e9729b2` refuses the Sparrow recipe hash (`work/agents/quarantine-learning/logs/holdout_loader_probe-fa380d3.log:3`, `work/agents/quarantine-learning/logs/holdout_loader_probe-e9729b2.log:3`).
- The synthetic re-pinning does not remove a check or weaken the fixture-digest control. The committed manifest is still loaded with exact identity, and the corrupted-course control still requires `fixture_digest` (`work/agents/ql-verify/src/tools/learning_holdout_lab/validate_holdout_lab.gd:88-159`, `work/agents/ql-verify/src/tools/learning_holdout_lab/validate_holdout_lab.gd:637-664`).
- The reported counts match the logs: base 97/33, guard-only 75/23 without script errors, changed 1,265/1, and prior `fa380d3` 1,279/0 (`work/agents/quarantine-learning/logs/holdout-base-0d73387.log:76-77`, `work/agents/quarantine-learning/logs/holdout-guard-only.log:10-11`, `work/agents/quarantine-learning/logs/holdout-src-run1.log:10-11`, `work/agents/quarantine-learning/logs/holdout-fa380d3.log:10-11`).
- Both rows correctly remain quarantined with zero-failure markers, and the current-main relevant files are unchanged from `0d73387`; the evidence's all/fast CI pass claims match the preserved logs (`work/agents/quarantine-learning/logs/ci-all-1.log:865-867`, `work/agents/quarantine-learning/logs/ci-labs-fast-1.log:616-618`).

Verdict: Important findings remain: the repair is technically sound, but M4B gate discrimination is invalid and the guard-path summary is misleading.

## Round 2 (scoped recheck)


Scope: read-only recheck of the revised `work/agents/quarantine-learning/fix.diff`, applied tree `work/agents/ql-verify2/src/`, and preserved worker logs. No Godot, builds, exports, network, agents, HOME changes, or writes outside this report were used. Reverse-apply and diff checks passed.

## Round 1 items

1. **Plan 13.5 enforcement: resolved.** `validate_holdout_lab.gd:441-452` now requires full row count plus an empty undiscriminated-policy list, and `:445` records a failing check. Empty execution gives `0/162`, `full_length=false`, and `plan_13_5_expectation_met=false`; it cannot pass vacuously. The final log records the intended failure with all six passing policies (`logs/holdout-ci-run3.log:9-11`).
2. **Guard-path evidence: resolved.** `actual_rows` sums executed outcome rows; `full_length` also requires `actual_rows == expected_rows`; the expectation requires both (`validate_holdout_lab.gd:439-452`). The summary carries `actual_rows` (`:726-731`). The guard log reports 0 rows, false/false, and 24 failures (`logs/holdout-guard-only-2.log:9-11`), matching the evidence.
3. **Corpus attribution: resolved.** Evidence now identifies `9be90a4` as the corpus-byte change and distinguishes `141e792`, `7357a9b`, and `96fe491` (`docs/evidence/quarantine-learning-20261206.md:29-32`); read-only history agrees.
4. **Isolation wording: resolved.** README and evidence now explicitly exclude train/validation corpus hashes and state that corpus drift still fails synthetic cases (`README.md:43-50`; evidence `:100-108`).
5. **Timeout rationale: resolved.** Evidence now derives approximately 850 s from the 326 s full run at 2.6x (`docs/evidence/quarantine-learning-20261206.md:158-160`), and `labs.list` uses 900 s.
6. **Generator figures: resolved.** The cited survey log contains 82 incomplete scenarios, 22,283 transitions, and 103 finished endings (`logs/survey-d85e97e-demonstration_lab__generate_corpus_long.log:246`), matching evidence `:47-51`.

## New findings

- **Minor:** On the zero-row guard path, each policy is still reported as `rejected_by_finish_gate=true` and the new failure says `passing: none` (`logs/holdout-guard-only-2.log:9`). These fields derive from `validate_policy_matrix` treating an empty matrix as a finish failure, not an executed policy outcome. The corrected row count and false expectation prevent a false pass, but the per-policy rejection wording remains mildly misleading.

No important new issue found. The two final failures are the intended stale-manifest and plan-13.5 discrimination failures, not removed or weakened checks.

Verdict: All six round 1 items are correctly resolved; no important findings remain, with one minor guard-path reporting wording issue.
