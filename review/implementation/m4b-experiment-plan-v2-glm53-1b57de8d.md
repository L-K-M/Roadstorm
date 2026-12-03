# Independent M4B v2 experiment-plan review (GLM 5.3)

- Reviewer route/model: GLM 5.3 (`zai-coding-plan/glm-5.3`), opencode interactive
  session, plan-review task `work/agents/1b57de8d-b0d6-43a9-b0ab-e1f55199069c/`.
  Review only: no training, no actor generation, no source edits, no Git
  mutation. Scratch work stayed in that ignored directory; this report is the
  only file I wrote outside it.
- Date: 2026-12-03 (UTC).
- Code SHA: HEAD `670806018aeb2234316ad00d32d2cb1b6f484e26`. The plan declares
  base `95b7ad2`; `git diff --name-only 95b7ad2..HEAD` over learning paths shows
  only `tools/learning_pilot/style_tactics.gd` changed (two-line
  `StyledPolicy.predict` signature/validation fix in `f236aa9`), so all
  citations below are valid for both SHAs. The plan document itself is untracked.
- Subject: `docs/evidence/m4b-experiment-plan-v2-20261203.md`, the delta plan for
  the third and final M4B pilot iteration only. It supersedes
  `work/agents/49f514af-afc3-49c2-a449-d8484bb468dc/report.md` and responds to
  my prior revise verdict in
  `review/implementation/m4b-experiment-plan-glm53-884e7297.md`.
- Verdict: **revise** (one targeted pass; see Recommendation). The plan resolves
  all fourteen prior findings, its arithmetic is now internally consistent, and
  it correctly scopes the remaining work against `dde90a0`/`e15763a`. One
  confirmed medium defect in the preregistered holdout table and several minor
  confirmed defects should be fixed before the launch record is frozen. This is
  a plan review; no M4B acceptance is claimed or assessed as met.

## Files and commands inspected

Read at `6708060` (learning files identical at the plan's base `95b7ad2` except
the noted two-line `style_tactics.gd` fix):

- The plan, the prior review, and `work/agents/ae62a1fc-1fa1-452d-a27b-6b232e57a21d/report.md`.
- Code: `src/learning/race_training_bridge.gd`, `src/learning/roadstormer_intent.gd`,
  `src/learning/roadstormer_policy.gd`, `src/learning/roadstormer_inference.gd`,
  `src/race/classic_planner.gd`, `src/race/race_simulation.gd`,
  `src/race/race_state.gd` (safety-cap region), `tools/learning_pilot/{bridge_env,
  style_env,ppo_pilot,pilot}.py`, `tools/learning_pilot/bridge_transport.gd`,
  `tools/learning_pilot/intent_decode.py`,
  `tools/learning_eval_lab/learning_eval_lab.gd`,
  `tools/learning_bridge_lab/learning_bridge_fixture.gd`,
  `tools/demonstration_lab/generate_corpus.gd`.
- Contracts and docs: `docs/OPPONENT_AI.md` (reward recipe and budget lines,
  curriculum and holdout rules), `docs/BENCHMARKS.md` (completion line 56,
  tactical comparison lines 64-68, intervention counting),
  `docs/STATUS.md` M4B entries (lines 837-886).
- Evidence: `learning-prerequisites-20261203.md`, `learning-intent-safety-20261203.md`
  (684-check bridge lab), `learning-styles-20261202.md` (throughput and held-out
  tables), `learning-tactics-metrics-20261202.md` (515 s/243-row measurement),
  `ppo-pilot-20261201.md` (512-step runs and deterministic repeat).
- Artifacts (read-only JSON): `tools/learning_pilot/artifacts/style-eval/
  {switch,surge}-deadline-disabled-summary.json` (cap/recovery breakdowns,
  Classic/BC baselines, actor hashes), `artifacts/environment.json`.

Commands actually run (all read-only; tests use the committed pinned venv):

```sh
git rev-parse/log/show/diff for 95b7ad2, 6708060, f236aa9, dde90a0, e15763a,
    a940b23, 96fe491, 43263f0, 1f59aa1, e39fb87
python3 -m unittest test_intent_decode -v            # 6 tests, OK
work/learning-venv/bin/python -m unittest test_styles test_ppo   # 13 tests, OK (1 skipped)
work/learning-venv/bin/python -m unittest test_style_tactics     # 5 tests, OK
python3 spot checks (scratch): corpus feature 54/55 distributions over 5,002
    records; style-eval cap counts by difficulty; holdout seed/station/gap
    table; stage-D cycle and style-sampling counts; validation-subset
    selection combinatorics; ledger, parameter-count (3,268) and wall/row
    arithmetic; train-seed station parity (1101/1707/5505 mod 3)
```

## What I verified as consistent

- **Ledger and arithmetic.** Iteration 1 = 512 (`a940b23`) + 512 (corrected
  retrain `43263f0` on the `96fe491` bridge) + 512 deterministic repeat
  (byte-identical actor, ppo evidence) = 1,536. Iteration 2 = 4,096 x 2 styles
  (`1f59aa1`) = 8,192. Prior cumulative 9,728; iteration 3 = 16,384 optimized +
  512 probe = 16,896; cumulative 26,624. All reproduced, and the plan correctly
  demands the coordinator record the classification before launch and treats
  check-only decisions as additional logged consumption. 16,384 = 2 x 8,192 =
  4 x 2,048 stages; probe = 8 x 64; stage boundaries and the stage-D cycle
  (5 Expert/3 Racer/1 Rookie, each family 3x) check out, as does the modulo-4
  50/50 style sampling and the 12 + digest % 29 = 12-40 m gap range.
- **Wall caps and estimates.** Training 44.12-46.50 decisions/s reproduced from
  `learning-styles` (4,096/92.84 s and 4,096/88.09 s); 16,384 decisions ->
  352-372 s, x1.25 reserve -> 440-464 s. Evaluation rate 515 s/243 rows
  reproduced from `learning-tactics-metrics`; 162 + 108 + 405 + 81 = 756 rows
  -> 26.7 min vs the 30-min cap; per-row times in the plan's table all
  reproduce. Hard ceiling 72 min = 40 (training) + 2 (probe) + 30 (evaluation),
  within the 500,000-decision/8-hour iteration cap and the 24 machine-hour
  M4B total.
- **Action semantics and pace.** Action order matches
  `roadstormer_intent.gd:14` and `intent_decode.py:33`. The pace table equals
  `PACE_ENVELOPE_FRACTION` (`classic_planner.gd:66`: rookie 0.70-0.82, racer
  0.80-0.90, expert 0.88-0.98) and the plan's formula equals the implemented
  `interval_min + pace_norm * (interval_max - interval_min)` on the
  learned-decode path, before safety. Index 4's divisor
  `(road_width - 1.8)/2 - 0.5` equals `corridor_half_width_m()`
  (`classic_planner.gd:281-282`, `LATERAL_MARGIN_M = 0.5`) and matches the
  lateral decode, with refusal on nonpositive corridor already implemented.
  Actor 64-32-32-4 = 3,268 parameters, matching `pilot.py`'s `Actor`.
- **Reward contract fit.** The teleport defect is real
  (`race_training_bridge.gd:402-410` pays any gap crossing with a per-episode
  key), and I traced a live false-crossing vector: an opponent wrap resets its
  distance while the ego's stays, flipping the gap sign; recovery rewinds the
  ego ~one gate (`race_simulation.gd:398-410`), producing ~-100 m deltas. The
  plan's per-ego-lap keys, once-per-lap payment, continuity requirements and
  [0,25] m delta bands close these, including the recovery-grace and wrap
  exclusions, and match `docs/OPPONENT_AI.md`'s "+0.5 per clean pass", "each
  pair/lap pass pays once", and realized-maneuver-only bonuses. Per-tick
  distances/speeds/recovery counts exist in telemetry
  (`race_simulation.gd:464-478`), so the detectors are implementable.
- **Stop rules and gates.** The 300-decision value is diagnostic-only; the
  fraction/finish/recovery aborts have reachable thresholds and explicit
  minimum-episode counts; the 90% late-finish gate is now reachable (prior
  finding 4 resolved). 81/81 finishes is reachable (v1 BC finished 81/81);
  mean recoveries <= 1.0 sits between Classic (0.2346) and BC (1.22/1.67) and
  is demanding but not unreachable. The 0.90-1.10 pace band overlaps the
  envelope Classic itself uses.
- **Leakage.** Train 1101/1707/5505, validation 2202/3303/6606, holdout
  9907-10869 (27 unique, step 37, all fresh stations 140-800): disjoint, and the
  holdout abandons `_arrange_traffic` seed-parity placement with its own
  manifest, loader refusals, pre-open freezing of actor/code hashes, and an
  in-process repeat with identical digests. Seed selection for holdout uses
  validation only. The validation-subset rule (family+difficulty mod 3
  personality) yields exactly 27 rows, 9 per family/difficulty/personality.
- **Reuse, not reimplementation.** Every keep-list item is verified in code:
  the 27-record manifest and realized assertions (`style_env.py:16-62`),
  full-episode default and participant-finish termination
  (`bridge_env.py:139-155`, `race_training_bridge.gd:224-265`), history/reset
  semantics, `step_intent` single decode (`race_training_bridge.gd:172-194`),
  `plan_proposed` (`classic_planner.gd:592-606`), v1 refusal at the v2 seam,
  and `transfer_bc_actor`'s actor-tensors-only probe-to-PPO copy
  (`ppo_pilot.py:45-77`). The remaining-work list matches the real gaps: raw-only
  transport (`bridge_transport.gd:74-76`), v1-only export schemas and
  `ai_shared_v1`/`ai_shared_v1_norm` hard-codes (`pilot.py:59-60,161-196`,
  `roadstormer_policy.gd:117-119`, `roadstormer_inference.gd:11-22`,
  `bridge_env.py:183`), `m4b2_spike` reward, fixed-style env, no
  checkpoint/validation callback, the fixed fixture action `[0,1,0.5,0.5]` and
  hard-coded surge style in the v2 eval path (`learning_eval_lab.gd:240,286`),
  corpus-SHA-locked holdout loading, and episode-level-only tactics counters.
  No obsolete or redundant task found; all fourteen prior findings are
  addressed. Existing suites pass at the review SHA (18 tests, one skip).
- **Re-baseline correction.** Switch 63/81 with 18 safety caps, 15 Expert +
  3 Racer, recoveries 97-101 at station 180: reproduced from
  `switch-deadline-disabled-summary.json`. The BC actor hash in the plan
  matches the artifact (`131ecf06...`), and the corpus-incompatibility claim is
  verified (`pilot.validate_record` requires `ai_shared_v1` and raw-control
  actions).

## Ranked findings

Confirmed defects are marked C; hypotheses H.

1. **C (medium): the holdout's `off_line_recovery` rows do not materialize the
   family's defining condition.** The committed family semantics place the ego
   0.8 m beyond the legal corridor edge (`learning_eval_lab.gd:156-157`,
   `generate_corpus.gd:67-69`), and training/validation episodes keep that
   placement. The plan's section 10 places every holdout ego at a listed
   fraction of the legal corridor, and all nine `off_line_recovery` rows list
   -0.6/0/+0.6, i.e. on-corridor. Those rows reduce to "pass a centered 18 m/s
   opponent from a legal-corridor start" and never test the off-line recovery
   condition on fresh seeds. The holdout therefore carries no fresh-seed test
   of the experiment's central recovery hypothesis, and the 27/27 family-
   stratified holdout claim is partially vacuous for that family. Fix within
   the plan's own table: place that family's rows at/beyond the corridor edge
   (as validation does), or state the deviation and drop the family label from
   the holdout claim. Not scope expansion: a table correction.
2. **C (minor): the probe's "without a safety cap" criterion is vacuous.** A
   safety cap is the 600 s episode cap (`race_state.gd:1232-1234`,
   `SAFETY_CAP_SECONDS = 600` in `learning_eval_lab.gd:26`; the artifacts'
   safety-cap terminations are exactly that timeout). A 64-decision probe
   episode is 12.8 simulated seconds and cannot hit it, so plan section 3.5's
   "at least 6/8 episodes reaching 64 decisions without a safety cap" can never
   fail on that clause. Remove the clause or give the probe its own scaled cap.
3. **C (minor): the index-54 rationale misstates current behavior.** The plan
   says feature 54 "is currently near-constant 1.0 under raw training". The
   committed corpus disagrees: 4,951 of 5,002 records have f54 = 0.0667 and the
   maximum is 0.0667. Code reading agrees: the ego's simulation planner replans
   every 12 ticks for every active participant regardless of raw or intent
   mode (`race_simulation.gd:255-258`, `_needs_replan`, `PERIOD_TICKS = 12`),
   so `race_training_bridge.gd:351-352` yields ~0.2 s / 3 = 0.067 in both modes
   (1.0 is reachable only transiently for at most one decision after a
   recovery resets the planner state to `last_decision_tick = -1`). The
   replacement is still justified, indeed more so, since the feature is
   near-constant and a planner-state substitute either way, but the stated
   evidence is wrong and was propagated from the superseded proposal through
   my prior review. Correct the rationale text; the v2 spec itself needs no
   change.
4. **C (minor): per-episode opponent personality and ego station are
   underspecified and not owned.** Personality is a simulation-level option
   (`race_simulation.gd:47,78`) that the bridge's `reset(p_seed, p_difficulty)`
   cannot vary per episode and the transport does not carry
   (`race_training_bridge.gd:104-111`, `bridge_transport.gd:59-67`), yet the
   curriculum randomizes it and section 12 names no owning task for the
   plumbing. Likewise, section 8 derives gap/lateral/personality/style from
   the digest but not the ego station: with train seeds 1101/1707/5505 all
   0 mod 3, `_arrange_traffic` fixes every training episode at station 180
   (`learning_eval_lab.gd:150`), so training stays single-station; the plan
   should either state that or derive the station from the same digest. Also
   note the current eval lab applies row personality only to the Classic
   baseline (`learning_eval_lab.gd:242-246`), not opponents; the holdout
   should state which semantic its personality column uses.
5. **C (minor): the two training seeds are not preregistered.** Only "seed
   1812" appears (section 9.2); the superseded proposal used 1811/1812. A
   preregistered ledger should name both seed IDs in the plan or T0's
   `m4b_experiment_v2.json`.
6. **H (minor): the recovery-cluster gate's semantics and joint reachability
   are unpinned.** Section 9.2 makes "no (difficulty, 100 m bin) cluster >= 3"
   a hard per-style/seed PASS gate, while `docs/BENCHMARKS.md` (line 56)
   prescribes diagnosis at >= 3 resets, and section 11's own wording
   ("requiring failure/diagnosis") is ambiguous. With mean <= 1.0 over a
   27-episode difficulty batch (~27 events over 10 bins, ~2.7/bin average,
   concentrated at corners), a marginal cluster could fail an otherwise strong
   seed, and Classic-level performance (0.2346 mean) may itself cluster at hard
   corners. Pin whether a cluster fails the seed or triggers diagnosis, and
   against which reference rate.
7. **H (minor): the v2 evaluation estimate carries no reserve against decode
   overhead.** The 515 s/243-row rate was measured on the v1 raw path with the
   pre-repair bridge (`learning-tactics-metrics`, 2 December). Each v2 decision
   adds one intent decode (planner, safety, follow) on top of the simulation's
   own per-decision replanning. The 26.7-minute estimate sits at 89% of the
   30-minute cap with no reserve; shorter successful episodes (~110-125
   decisions vs Switch's 228) partially offset. The cap's honest
   "incomplete matrix is incomplete evidence" rule contains the failure mode,
   but the plan should note the reserve or accept the risk explicitly.
8. **H (minor): matched-window instrumentation needs a state fork, more than
   telemetry.** "Use the same stored initial state and history for each
   policy" (section 11) requires capturing and restoring mid-episode bridge
   state, including `_traffic_history`, `_executed_history`, the intent
   planner state and the paid dictionaries, none of which `RaceSimulation
   .restore_initial` covers (`race_training_bridge.gd:112-131`). BENCHMARKS
   line 64 explicitly permits "stored scenario snapshots", so the requirement
   is contract-compatible, but the plan's "do not launch a second simulation
   merely to count windows" phrasing conflicts with the fork mechanism the
   gate requires. Feasible within T5; state the mechanism.
9. **C (minor, grouped smaller notes).** (a) The recovery coefficient -5.0
   differs from the documented initial recipe's -3 per reset
   (`docs/OPPONENT_AI.md`) and the committed `m4b2` reward's -3.0; legitimate
   under a new revision, but the plan should state the delta. (b) `lane_reversal`
   is absent from the section 7 component table; list it with contact/heavy
   contact as explicitly unavailable. (c) The plan's base `95b7ad2` predates
   HEAD `6708060` by the `f236aa9` `style_tactics.gd` signature fix; the
   freeze step covers this, but note the delta or rebase the plan. (d)
   `test_pilot.py` (8 tests) is missing from section 12's required-checks
   list. (e) The pilot's matched-window pairs omit BENCHMARKS' cloning-only
   policy; justified because the v1 BC actor is incompatible with v2 semantics
   (plan section 10), but worth one sentence.

No reward-hacking vector survives the plan's rules: per-ego-lap keys block pass
re-farming on the one-lap fixture, forward-only valid deltas block
recovery/wrap credit, valid progress cannot be farmed without finishing
(the wrap is the finish), and bonuses require realized qualifying passes.
False-PASS paths are otherwise well controlled: constant/unsafe policies get
reported outcomes rather than assumed refusal (control 5), counter corruption
must exit nonzero (control 8), unavailable blinded review leaves style
unverified, and an incomplete matrix is incomplete evidence. The negative
controls in section 13, including the teleport and payment-key mutations,
match the defects they guard.

## Recommendation

**Revise** before the launch record is frozen; do not approve as written and
do not reject. The experiment design is sound, bounded, within budget, and
correctly delta-scoped against committed work; all fourteen prior findings are
resolved and the arithmetic reproduces exactly. Required revisions, all local
to the plan document:

1. Fix the section 10 holdout table so `off_line_recovery` rows materialize
   the family's off-line ego start (or explicitly relabel/justify those rows).
2. Remove or rescale the probe's vacuous "without a safety cap" clause.
3. Correct the index-54 rationale (near-constant 0.067, not 1.0).
4. Name the owning task for opponent-personality/ego-station plumbing, state
   the training station policy, and pin the holdout's personality semantics.
5. Preregister both training seed IDs; pin the recovery-cluster gate
   semantics (fail versus diagnose) and note the -5.0 versus -3 recipe delta,
   the lane-reversal unavailability, `test_pilot.py`, and the base-SHA delta.

With those corrections the plan is launchable as pilot iteration 3 of 3 under
its own prerequisites, and its stopping rules (report unsupported, do not
increase steps or relax gates) remain the honest end state if both seeds fail.

## Capability limits

- Static review plus read-only artifact inspection and the committed
  pure-Python suites (`test_intent_decode` 6 OK; `test_styles`/`test_ppo` 13
  OK with 1 skipped; `test_style_tactics` 5 OK, via `work/learning-venv`). I
  did not run the Godot bridge/eval labs (684-check suite, 5,820-check
  evaluation regressions), any training, any evaluation matrix, the tactics
  runner, or the matched-window tooling; for those I relied on the committed
  evidence records, cross-checked against artifacts where feasible.
- No training was launched, no actor was produced or replaced, and no source
  or Git state was modified; the plan document itself remains untracked and
  non-authorizing, consistent with its own status line.
- Single host, single reading of a shared checkout (HEAD `6708060`); the
  one skipped Python test was not investigated. No cross-host,
  engine-version, visual, audio, contact-physics or gameplay assessment.
- Findings marked H are code-grounded hypotheses, not reproduced failures;
  the cluster-gate reachability and throughput-reserve estimates in
  particular are arithmetic projections, not measurements.
- This review gates only the launch of the proposed bounded experiment. It
  makes no M4B acceptance claim, no pilot-progress claim, and no judgment on
  Jolt contacts, whole-course behavior, or M4B/M5 acceptance.
