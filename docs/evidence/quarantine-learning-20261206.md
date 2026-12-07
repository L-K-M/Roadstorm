# Quarantined learning labs: demonstration_corpus and learning_holdout

Date: 2026-12-06 to 2026-12-07. Base: `0d73387`. Engine: Godot
`4.7.2.stable.official.ed1daf0bf`, macOS arm64, headless, fixed 60 Hz.
No training, learning run or learned-artefact regeneration was started. The
committed corpus, its splits and `m4b_holdout_v2.json` are unchanged.

Both labs stay in the `quarantine` tier. `demonstration_corpus` fails for
stale committed data. `learning_holdout` fails for stale preregistered data
and, with a check added in this change, for the open plan 13.5 discrimination
prerequisite. Each needs a coordinator decision, described below.

## Method

Older revisions were extracted with `git archive` into private snapshots, each
with its own `config/name`, imported, and probed with job-local scripts that
are not part of this change: a replay probe (first corpus scenario against the
committed first 100 records, with the validator's 1e-12 relative tolerance), a
one-scenario generator probe, a strict holdout loader probe and a constant
`fixed_left` holdout control over the 27 synthetic rows. The replay was
bisected over the 359 first-parent commits `96fe491..0d73387`.

## demonstration_corpus

**Failure.** `validate_corpus.gd` on the committed corpus: 121,564 checks, 100
failed, all in `first_scenario_replay` ("replay record 0" to "replay record
99"); the other seven cases pass. 19 s through `ci.sh labs`.

**Root cause.** The corpus bytes last changed on 1 December in `9be90a4`,
which committed the current 24,300-transition corpus and its three splits
(`141e792` had added an earlier, smaller corpus). `7357a9b` changed only the
generator and validator, and `96fe491` only the lab README. The replay matches
the committed records exactly (100 of 100) at `96fe491` and at every commit
through `cf550b5`. Three later deliberate changes make today's generator
produce different records:

| Commit | Change | Replay effect |
| --- | --- | --- |
| `dde90a0` | M4B prerequisite repair: neighbour features from one delayed snapshot, exact 0.2/0.6 s history, termination at participant finish (`docs/evidence/learning-prerequisites-20261203.md`) | first divergence; record 0 differs at features 27 to 35 and later neighbour slots |
| `e15763a` | learned intent safety seam | observations gain `action_decode_revision` |
| `e9729b2` | starter grip and drift recipe calibration (`docs/evidence/wave3-j25-20261203.md`) | ego features 0 to 4 differ |

`dde90a0` also stops the generator from rebuilding the corpus: the bridge now
ends an episode at the finish, so scenarios that start at 420 m or 650 m on the
1000 m fixture end before the generator's fixed 100 decisions. Scenario
`1808/slower_lead/rookie/cautious` yields 100 transitions at `cf550b5` and 53
at `dde90a0` (`participant_finished`). The lab-registry classification run of
`generate_corpus.gd` on `d85e97e`
(`work/agents/ci-registry/logs/survey/demonstration_lab__generate_corpus_long.log`,
copied to `work/agents/quarantine-learning/logs/`) left 82 of 243 scenarios
incomplete, 22,283 of 24,300 transitions, with 103 `finished` endings.

**Classification.** Stale committed data, not a code regression. The replay
check is correct: it shows that the committed observations predate the
repaired `ai_shared_v1` semantics. The `dde90a0` evidence calls results
from the old semantics historical only, and the v2 plan (section 10) already
treats this corpus as incompatible v1 data.

**Change.** None to the lab. Making it pass would need a regenerated corpus,
which is outside this job's authority and has knock-on effects:

- the generator's 100-decision scenario contract has to be redesigned (start
  stations, scenario length, or accepting finished scenarios);
- `m4b_holdout_v2.json` pins the train and validation split SHA-256 values, so
  new splits also invalidate the preregistered holdout digest;
- the BC/PPO pilots and earlier evidence cite the current corpus hash.

M4B training stays blocked until J24, and the production backend will change
the observations again, so regenerating now would likely be repeated. The
`labs.list` comment now states this cause.

## learning_holdout

**Failure on `0d73387`, unmodified lab.** 97 checks, 33 failed, and 11
`SCRIPT ERROR: Out of bounds get index '27'` lines from
`validate_holdout_lab.gd:343` to 353.

**Root cause.** `m4b_holdout_v2.json`, preregistered in `b0aa78e`, pins the
SHA-256 of `content/cars/starter/{sparrow,comet,slidewinder}.json`. `e9729b2`
recalibrated those recipes, so the strict loader refuses the committed
manifest (`fixture_digest`, "car_recipe SHA-256 mismatch:
content/cars/starter/sparrow.json"). The loader probe accepts the manifest at
`fa380d3` (the parent of `e9729b2`) and refuses it at `e9729b2`. The
unmodified lab passes at `fa380d3`: 1,279 checks, 0 failed, 326 s.

All other failures were a cascade. The validator builds its private synthetic
manifest by copying the committed one, pins included, so it was refused too
and left no synthetic scenarios. That emptied placement (1 failure), switched
13 loader refusal codes to `fixture_digest`, left the six constant policies
with 0 of 27 rows, and made the false-pass controls index row 27 of an empty
matrix (11 failures and the script errors).

**Classification.** Stale preregistered holdout data after a deliberate
recipe change, plus robustness defects in the lab (no guard when the
synthetic rows are missing, and a constant-policy summary that did not count
executed rows). No product or pipeline regression.

**Changes** (`tools/learning_holdout_lab/validate_holdout_lab.gd`, README):

1. The synthetic manifest re-pins the current plan, engine pin, bridge
   fixture, course and car recipe files, because its placement and policy
   rows run on those files. A change to one of those files now fails only
   `committed_manifest_contract`. The train and validation corpus hashes are
   not re-pinned and the synthetic loader still checks them, so a corpus
   change still fails the synthetic cases too. No check or control was
   removed: the `fixture_digest` refusal control still corrupts the course
   hash and is still refused, and the committed manifest is still loaded with
   its exact committed identity.
2. `validator_false_pass_controls` fails with "synthetic scenarios are
   available" instead of indexing an empty matrix, like
   `explicit_manifest_placement`.
3. Plan 13.5 (`docs/evidence/m4b-experiment-plan-v2-20261203.md`, section 13)
   says the six constant/unsafe policies must not pass the finish/recovery
   gates. The case only recorded this as `plan_13_5_expectation_met`, so the
   lab could pass after re-pinning while the control failed. It is now a
   check: it fails unless all 162 rows ran at full length and every policy is
   rejected by the finish or recovery gates, and it names the policies that
   pass. Actual outcomes are still reported. The gates are unchanged.
4. The constant-policy report derives `actual_rows` and `full_length` from the
   rows actually executed, and `plan_13_5_expectation_met` is false when
   nothing ran. It previously reported 162 rows, `full_length` true and the
   expectation met with zero rows executed, which `run_validation.sh` prints.
   The validation summary now also carries `actual_rows`.

**After.** 1,266 checks, 2 failed, 280 s through `ci.sh labs` (verdict
`exit`, no engine error lines; the earlier runs before change 3 took 210 to
215 s on a less loaded machine):

- `committed_manifest_contract`: "committed manifest loads: car_recipe
  SHA-256 mismatch: content/cars/starter/sparrow.json".
- `constant_unsafe_policy_27_row_negative_controls`: "plan 13.5: no constant
  policy passes the finish/recovery gates (rows 162 of 162, full length true;
  passing: zero_intent, full_brake, full_speed, fixed_left, fixed_right,
  alternating)".

`committed_manifest_contract` runs 15 checks at `fa380d3` and 1 while the
manifest refuses. With changes 1 and 3 but without the synthetic re-pinning
(the guard path), the run gives 76 checks, 24 failed, no script error, and a
summary with `actual_rows` 0, `full_length` false and
`plan_13_5_expectation_met` false.

Both failures are correct and need coordinator decisions:

- The real runner would refuse the holdout on the current fixture. Clearing
  it means re-pinning the recipe hashes in `m4b_holdout_v2.json`, which
  changes the preregistered canonical digest and
  `COMMITTED_SHA256`/`COMMITTED_MANIFEST_SHA256`. `failure_probe.gd`, which
  only the lab's wrapper runs, also derives its rows from the committed
  manifest and exits 1 until then.
- Gate discrimination is an open prerequisite.
  `docs/evidence/m4b-v2-repair-integration-20261203.md` records that the
  gates did not reject zero intent, full brake or full speed, and requires
  J38 to rerun on the production backend with frozen starter handling,
  regenerate affected baselines and record any preregistered discrimination
  change before learned results are seen. The new check would also have
  failed at `fa380d3`, for those three policies.

The row's timeout rises from 600 s to 900 s. The full run took 326 s at
`fa380d3`, and hosted runners measured 1.8 to 2.6 times slower, which gives
about 850 s.

### Constant-policy outcomes

On `0d73387` none of the six policies is rejected: all finish 27 of 27 rows
with 0 recoveries, 0 safety caps and 0 refusals. At `fa380d3`, `fixed_left`
(mean 4.85 recoveries), `fixed_right` (4.22) and `alternating` (3.37, 4
refusals, 23 finishes) were rejected, and the other three were not. The
`fixed_left` probe gives 131 recoveries at `fa380d3` and 0 at `e9729b2` and
`0d73387`, so the change comes with the recipe calibration. The plan 13.5
gap therefore widened from three undiscriminated policies to six.

## Checks run

| Run | Result |
| --- | --- |
| `validate_corpus.gd`, `0d73387` direct | 121,564 checks, 100 failed, 20 s |
| `ci.sh labs --tier quarantine --filter demonstration_corpus` | FAIL (exit), 121,564/100, 19 s |
| unmodified `validate_holdout_lab.gd`, `0d73387` | 97 checks, 33 failed, 11 script errors |
| `validate_holdout_lab.gd` at `fa380d3` | 1,279 checks, 0 failed, 326 s |
| changes 1 and 2 only: direct, then `ci.sh labs` twice | 1,265 checks, 1 failed each time; 210, 213 and 215 s |
| all changes, `ci.sh labs --tier quarantine --filter learning_holdout` | FAIL (exit), 1,266 checks, 2 failed, 280 s, no engine errors |
| all changes without the synthetic re-pinning (guard path) | 76 checks, 24 failed, no script errors, `actual_rows` 0 |
| `ci.sh ... all` (changes 1 and 2) | PASS, 639 s |
| `ci.sh ... labs --tier fast` (changes 1 and 2) | PASS, 111 labs, runner proof pass |
| `ci.sh ... labs --tier fast` (all changes, final `labs.list`) | PASS, 111 labs, runner proof pass, 291 s |

## Integration and reviews

Integrated by the coordinator on main `6cdd07a` (the worker's base was
`0d73387`; the intervening commit only adds an owner decision record).

Coordinator checks on fresh `git archive 6cdd07a` trees with the diff
applied:
- First revision: `ci.sh labs --tier quarantine --list` exit 0;
  `learning_holdout` through `ci.sh labs` FAIL (exit), 1,265 checks,
  1 failed, 224 s, no engine error lines.
- Final revision: the registry lists all four tiers (exit 0);
  `learning_holdout` FAIL (exit), 1,266 checks, 2 failed (the stale
  committed manifest and plan 13.5), 252 s, no engine error lines.

Reviews (`review/implementation/quarantine-learning-{step,glm}-20261207.md`):
- GLM round 1: no important findings; two minors on timeout headroom and
  run-to-run runtimes, both covered by the revised rationale.
- StepFun round 1: two important findings, both applied. The constant
  policy control only recorded plan 13.5, so the lab could pass after a
  re-pin while the control failed; it is now a failing check. The guard
  path reported a full, met expectation with zero executed rows; it now
  reports executed rows. Four minors applied: corpus provenance, README
  isolation wording, timeout rationale, and the source log for the
  generator figures.
- StepFun round 2 (scoped recheck): all six items resolved, no important
  findings. One minor declined for now: on the zero-row guard path each
  policy still reads as rejected by the finish gate, because an empty
  matrix counts as a finish failure. The row count and the false
  expectation already make that path fail, so the wording does not hide a
  failure.

Decision: both labs stay quarantined. Re-pinning `m4b_holdout_v2.json`,
regenerating the demonstration corpus under a revised scenario contract and
restoring constant-policy discrimination are J38 work, done once on the
production backend before training, with the preregistered change recorded
before any learned result is seen.
