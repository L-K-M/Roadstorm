# Independent M4B experiment-plan review (GLM 5.3)

- Reviewer route: GLM 5.3 (`glm-5.3`) through the Pi `zai` provider, session
  `01a23a92-1276-7206-9294-7e4c5c333875`. Review only: no training, no actor
  generation, no source or Git mutation. All scratch work stayed under the
  ignored `work/agents/884e7297-76db-4989-af89-671887e5b19a/` directory; this
  report is the only file I wrote outside it.
- Date: 2026-12-03 (UTC).
- Candidate code: `bade684` ("Record the RaceReplay CLI slice"). The shared
  checkout advanced to `c0048e2` during review; `git diff --name-only
  bade684..c0048e2` shows zero learning, race or pilot files changed between
  them, so all citations below are valid for the candidate. The reviewed
  proposal is `work/agents/49f514af-afc3-49c2-a449-d8484bb468dc/report.md`,
  written at analysis SHA `54e31e2`, which predates both `dde90a0` ("Repair
  M4B training prerequisite semantics") and `e15763a` ("Add the learned intent
  safety seam").
- Subject: the proposed recovery-first, mixed-difficulty, style-conditioned
  curriculum experiment (sections A-F of that report), not the whole project.
- Verdict: **revise**. The experiment direction is justified and mostly
  contract-consistent, and its largest architectural demand is already
  committed. But the proposal is stale against `bade684`, contains a budget
  arithmetic error, an internally contradictory abort criterion, an
  initialization strategy that conflicts with its own schema change, and
  several acceptance items that are not enforceable with committed tooling.
  It must be rewritten as a delta plan and re-reviewed before launch. This is
  a plan review; no M4B acceptance is claimed or assessed as met.

## Files and commands inspected

Read at `bade684` (learning files identical at `c0048e2`):

- `work/agents/49f514af-afc3-49c2-a449-d8484bb468dc/report.md` (the proposal).
- `docs/OPPONENT_AI.md` (architecture/schema lines 21-64, training/reward
  lines 72-100, acceptance lines 114-130, budget line 98, holdout rule line
  102); `docs/BENCHMARKS.md` (completion line 56, tactical comparison lines
  64-68, interventions lines 76-80); `PLAN.md` M4B.1-M4B.8 (lines 122-133);
  `docs/STATUS.md` (M4B entries, lines 830-870 region).
- Evidence: `docs/evidence/learning-intent-safety-20261203.md`,
  `learning-prerequisites-20261203.md`, `learning-styles-20261202.md`,
  `ppo-pilot-20261201.md`, `learning-tactics-metrics-20261202.md`.
- Code: `src/learning/race_training_bridge.gd`, `roadstormer_intent.gd`,
  `roadstormer_policy.gd`, `src/race/classic_planner.gd`,
  `tools/learning_pilot/{style_env,bridge_env,ppo_pilot}.py`,
  `tools/learning_pilot/bridge_transport.gd`, `styles.json`,
  `tools/learning_eval_lab/learning_eval_lab.gd`,
  `tools/learning_eval_lab/validate_learning_eval_lab.gd`,
  `tools/learning_pilot/intent_decode.py`.
- Artifacts (read-only JSON): `tools/learning_pilot/artifacts/styles/{surge,
  switch}/summary.json`, `artifacts/style-eval/{surge,switch}-deadline-disabled
  -summary.json`, `corrected-deadline-disabled-all-summary.json`,
  `artifacts/environment.json`; corpus metadata
  `tools/demonstration_lab/classic_demonstrations.jsonl.meta.json` and the
  first records of the corpus/evaluation split.

Commands actually run (all read-only):

```sh
git log/show/diff for 54e31e2, dde90a0, e15763a, bade684, c0048e2
python3 -m unittest test_intent_decode -v   # 6 tests, OK (from tools/learning_pilot)
python3 (spot checks over the committed style-eval and corpus-meta JSON)
```

Spot checks I ran confirmed, from the committed artifacts: Switch 63/81
finishes with termination reasons `{participant_finished: 63, safety_cap: 18}`
and recovery counts 97-101 on capped episodes at stations 908.3/926.9/928.8;
Classic 81/81 with 0.2346 mean recoveries at 38.12 m/s; BC 81/81 with 1.2222
(in the Surge process) and 1.6667 (Switch process) mean recoveries; corrected
tactical totals Surge 351 / Switch 147 realized passes, Switch 42,552 commit
decisions, 2,421 commit runs, 2,631 cutback commands; corpus seed splits
train 1101/1707/5505, validation 1808/1909/4404, evaluation 2202/3303/6606.

## What changed between the proposal's SHA and the candidate

The proposal was written against `54e31e2`. Two commits landed afterwards and
implement large parts of it. This is the single most important review fact:
the proposal as written misstates the remaining work.

Implemented by `dde90a0` (evidence: `learning-prerequisites-20261203.md`):

- Scenario manifest: ordered 27 `(seed, family, difficulty)` records with
  realized-record assertions at reset and step
  (`tools/learning_pilot/style_env.py:16,59,83,105`;
  `bridge_env.py:_assert_scenario`). The seed-keyed dictionary collapse the
  proposal's root cause 1 describes no longer exists.
- Full episodes: `ppo_pilot.py:155` defaults `--max-episode-steps` to `None`;
  the bridge terminates on participant finish. The 100-decision wrapper the
  proposal asks to remove is already optional.
- Delayed-consistent neighbor features (proposal indices 28/34/40/46 and
  31/37/43/49), the exact 0.2/0.6 s history ring for indices 51/52, the
  two-second contact window at the delayed timestamp for index 56, and the
  one-time recovery history clearing, all in
  `src/learning/race_training_bridge.gd` (verified against the `dde90a0`
  diff; current lines 265-268, 289-296, 322-329, 379-396).
- The evaluation gap the proposal's root cause 6 describes: learned v1
  policies now record `safety_layer_available: false` and
  `uninstrumented_safety_absence_decisions` instead of a hard-coded zero.

Implemented by `e15763a` (evidence: `learning-intent-safety-20261203.md`):

- The v2 intent seam: `roadstorm.intent_action.v2` actor contract
  (`roadstormer_intent.gd:16-60`), decode through the shared safety and
  follower pipeline without Classic tactics or personality rescaling
  (`classic_planner.gd:592` `plan_proposed`), single-decode
  `RaceTrainingBridge.step_intent` (`race_training_bridge.gd:172-199`),
  proposal/corrected/final telemetry with categories and magnitudes, the
  Python mirror `intent_decode.py` with parity tests, and negative controls
  for unsafe lane/speed/commitment proposals. The proposal's section C is
  substantially this design.

## Assessment

### 1. Is the curriculum still justified after the intent-safety seam?

Yes, with one cheap prerequisite missing. The seam repairs decode and
evaluation, but the committed actors were trained on a collapsed three-group
Rookie distribution with 100-decision truncation, so no evaluation-side
repair can rescue them; a retrain is justified and the pilot caps easily
absorb it (consumed so far: 512 + 512 + 8,192 training decisions plus
check-only runs, versus ceilings of three iterations of 500,000 decisions;
see finding 9). The recovery-first emphasis, however, rests on failure
measurements taken at commit `1f59aa1`, before the observation repairs, and
the prerequisites evidence itself states old actor results "are historical
only: the repaired observation semantics require rerunning inference/evaluation
before actor reuse." Nobody has re-run the existing Surge/Switch actors under
the repaired bridge. That re-baseline is evaluation-only, costs minutes, and
should precede the training launch; without it the recovery-first emphasis
and the "mean recoveries <= 1.0" thresholds are calibrated on stale numbers.

### 2. Do the observation/reward/action changes match the documented contracts?

Largely yes. The action section matches `docs/OPPONENT_AI.md`'s action table
and the implemented decode (lateral times the legal corridor
`(road_width - 1.8)/2 - 0.5`, matching `classic_planner.gd`'s
`corridor_half_width_m()`; pace `(a+1)/2`; commitment at -1/3 and +1/3;
drift at +/-0.25; `intent_decode.py:84-100`). The single conditioned policy
matches the documented "one style-conditioned MLP" and is an improvement over
the current two fixed-style actors. The reward revision creates a new
revision as the docs require, and its style bonuses match the documented
at-most +0.5 realized-maneuver bonuses. Remaining mismatches are findings 7,
8 and 11 below: indices 54/55 do not match their documented meanings today,
the pace interval parameterization is ambiguous, and the index-4 change
requires the schema ratification the prerequisites evidence lists as
unresolved.

### 3. Are the budget and acceptance/abort criteria enforceable?

Partially. The step and wall caps are enforceable with existing flags, and
most reliability gates can be measured with the committed labs. Not
enforceable today: mid-run validation at 4,096 decisions and checkpoint
selection by validation (the pilot has no checkpoint/validation callback),
per-recovery station clustering ("no three-or-more-reset cluster at one
route interval"), matched-window style metrics (see finding 12), the fresh
9907 holdout (finding 8), and the guard-abort semantics (finding 4). The
budget total itself is misstated (finding 3).

### 4. Evaluation leakage and reward hacking

Leakage: seed disjointness holds (verified from corpus metadata) and
reclassifying the 81-episode set as validation exactly follows
`docs/OPPONENT_AI.md:102` ("Holdout data used to tune a model becomes
validation data and needs a fresh final holdout"). Remaining leakage risks
are structural and partly acknowledged: training, validation and holdout all
share `LearningEvalLab._arrange_traffic` geometry
 (`learning_eval_lab.gd:151-176`, also used by
`bridge_transport.gd:60-70` for training resets), and a single holdout seed
collapses to one station/lateral pair (finding 8).

Reward hacking: one confirmed live vector remains in the training reward.
`race_training_bridge.gd:406-409` pays +0.5 for any ego-minus-opponent gap
crossing with no exclusion for recovery teleports, wraps or nonfinite steps,
so a backward opponent recovery pays the trainable car a clean pass; the
corrected tactical instrumentation excludes these, but the training reward
does not. The proposal's exclusion list must state that both ego and
opponent teleports are excluded (finding 6). The no-progress term, shared
base reward and realized-maneuver bonus gates are sound anti-farming
measures; the safety layer masking weak behavior is handled by the
raw-versus-corrected reporting and the material-correction gate.

### 5. Proposals now obsolete or redundant

Because of `e15763a` (and `dde90a0`, which also postdates the proposal):

- Section C as a design: implemented for decode/evaluation. What remains is
  training-side wiring (finding 2), not architecture.
- Section E's manifest, realized assertions and full-episode items: implemented.
- Section B's indices 28/34/40/46, 31/37/43/49, 52 and 56, and the
  one-time recovery history clearing: implemented.
- Root cause 6's instrumentation demand: implemented for the v2 path.
- Negative controls 1 (scenario collapse), 3 (stale observation), 4
  (history/reset) and 6 (safety-seam): already exist as committed regression
  suites (`validate_learning_bridge_lab.gd`, `test_intent_decode.py`,
  `validate_intent_decode.gd`); the proposal should rerun them, not build them.
- "Version as ai_shared_v2; reject v1 actors at the new seam": partially
  obsolete and partly wrong as worded. The seam already refuses v1 at
  `step_intent` via the `action_decode_revision` gate, while `e15763a`
  deliberately preserves v1 raw-control evaluation for historical evidence.
  Blanket rejection would destroy failed-evidence reproducibility; narrow the
  wording to "v1 actors are refused by the v2 seam and evaluated only in
  explicit raw-control mode."

## Ranked findings

Confirmed defects are marked C; hypotheses H.

1. **C (important): the proposal is stale against `bade684` and presents
   committed work as new work.** Sections B/C/E overlap `dde90a0` and
   `e15763a` as listed above. A coordinator reading it would mis-size the
   remaining implementation, and the "implementation-ready" claim (report,
   section "Recommended experiment") is wrong: what remains is a training
   transport change, a schema revision, a reward revision with detectors, a
   curriculum scheduler, per-episode style sampling, checkpoint/validation
   callbacks, and holdout tooling. Evidence: `style_env.py:16,59,83`,
   `ppo_pilot.py:155`, `race_training_bridge.gd:172-199`,
   `roadstormer_intent.gd:16-60`, `classic_planner.gd:592`, plus the two
   evidence documents. Rewrite as a delta plan.
2. **C (important): training still bypasses the v2 seam; this is the
   proposal's real remaining core.** `bridge_transport.gd:74-76` exposes only
   a raw-control `step`; `bridge_env.py` sends raw actions; `ppo_pilot.py`
   exports v1-schema actors. The eval lab's v2 path uses a fixed fixture
   action `[0.0, 1.0, 0.5, 0.5]` (`learning_eval_lab.gd:286`), not a real v2
   actor, and `RoadstormerPolicy.predict` returns a decoded command with no
   public action seam, so evaluating a trained v2 actor through the
   instrumented single-decode path also needs new glue. The proposal is right
   that this must be closed before any observation/reward claim about root
   cause 2; it should say that this, not the seam design, is the work.
3. **C (important): budget arithmetic error.** "Two training seeds, 1811 and
   1812, 8,192 decisions each: 32,768 decisions total" is wrong: 2 x 8,192 =
   16,384. The per-seed schedule (4 x 2,048) and the 4,096-decision midpoint
   confirm 8,192 per seed, so the total and the 12.2-minute training estimate
   are about 2x overstated. Caps are unaffected either way, but a
   preregistered pilot record under `docs/OPPONENT_AI.md:98` must carry the
   exact number.
4. **C (important): the 300-decision guard contradicts the 90% finish
   criterion.** The abort list fires on "any training episode hits the
   300-decision guard", which makes "fewer than 90% of late-curriculum
   episodes reach a valid finish" unreachable (the first non-finishing
   episode would already abort the run). The committed wrapper also treats a
   guard hit as an ordinary Gymnasium truncation (`bridge_env.py:234`), not an
   abort. Revise to a fraction-based guard (for example: guard-hit episodes
   are truncated samples before the first 2,048 decisions and counted, and
   abort only when the guard-hit fraction or the non-finish fraction exceeds
   a threshold in late curriculum bins).
5. **H (important): BC initialization under changed semantics is untested and
   interacts badly with finding 4.** The proposal keeps BC actor `131ecf06`
   as initialization while changing the observation layout and reinterpreting
   the four outputs: the corpus's demonstrated actions are v1 raw controls
   (first corpus record: `action` = steer/throttle/brake/handbrake), so the
   transferred actor's steer output is read as lateral target, brake as
   commitment, handbrake as drift. Initialization is only a starting point,
   but early episodes plausibly exceed 300 decisions, which under the current
   abort rule kills the run at launch. Either justify the transfer with a
   pre-launch probe (a few hundred decisions of the transferred actor under
   the v2 seam, no optimization), or plan a v2 BC stage, which additionally
   requires a regenerated corpus because the committed corpus embeds v1
   feature vectors and v1 action semantics (corpus record keys verified).
   The proposal budgets neither.
6. **C (medium): the pass-payment teleport defect is real; the fix's scope
   must be pinned.** `race_training_bridge.gd:406-409` pays on any gap
   crossing; the corrected tactical instrumentation excludes recovery/wrap
   teleports, the training reward does not. State explicitly that teleports
   of both the ego and the opponent are excluded, plus nonfinite steps, and
   keep the per-pair-per-lap key (the current `_paid_passes` key is
   per-episode only, `race_training_bridge.gd:338-345` region).
7. **C (medium): indices 54 and 55 do not match their documented meanings;
   the proposal's replacements are justified, and one gets worse under v2.**
   Feature 54 is `(sampled_tick - planner.last_decision_tick)/3 s`
   (`race_training_bridge.gd:351-352`), a planner-state substitute exactly as
   the proposal forbids; under v1 raw training it saturates at 1.0, and under
   the v2 decode it becomes a near-constant ~0.067 because the planner runs
   every decision. Feature 55 measures progress since the delayed traffic
   snapshot (0.12-0.3 s) normalized by the documented 195 m / 3 s window
   (`race_training_bridge.gd:353`), roughly a 15x window mismatch. Keep both
   proposed fixes.
8. **C (medium): the fresh 9907 holdout is not implementable with the
   committed lab and is structurally weak.** `load_heldout` validates the
   evaluation corpus SHA against the committed manifest
   (`learning_eval_lab.gd:46-49,86-88`), so new seeds need new corpus records,
   a manifest change or a new lab; and `_arrange_traffic` derives station and
   lateral from seed parity (`learning_eval_lab.gd:151-158`), so one seed
   yields one station/lateral for all 27 episodes while training, validation
   and holdout share the same arrangement generator. The proposal
   acknowledges the weakness but "seed matrix, seed 9907" is ambiguous (one
   seed or a seed family); preregister the exact scenario list and the
   tooling that will run it.
9. **C (medium): no cumulative pilot-consumption ledger exists, and the
   iteration classification is unsettled.** Consumption is scattered across
   evidence files (512 steps at `a940b23`, 512 retrained at `43263f0` after
   the bridge fix, 8,192 style decisions, plus check-only runs), while
   `docs/OPPONENT_AI.md:98` requires recording cumulative consumption
   including failed runs and M4B.8 caps pilot iterations at three. If the two
   feasibility runs count as separate iterations, the proposed experiment
   would be the fourth and impermissible; the coordinator must settle the
   ledger and the iteration count in writing before launch, as the proposal
   itself demands but does not resolve.
10. **C (minor): the failure baseline is pre-repair.** The Switch 63/81
    evidence, the BC control recoveries and the 25.33 mean recovery count
    were measured at `1f59aa1` before `dde90a0`'s observation repairs (the
    artifacts' heldout SHA `9b87baaf...` and both summaries predate the
    repair). Add the evaluation-only re-baseline of the existing v1 actors
    under the repaired bridge as a launch prerequisite. One accuracy error in
    the proposal's source report: "All 18 Switch caps are Expert episodes" is
    wrong; the artifact shows 15 Expert and 3 Racer (families 6/9/3 as
    stated, recovery range 97-101, stations 908.3/926.9/928.8 as stated).
11. **C (minor): pace interval ambiguity.** `docs/OPPONENT_AI.md`'s action
    table says the desired speed-profile interval; the implemented v2 decode
    maps into the planner's provisional `PACE_ENVELOPE_FRACTION` top-speed
    envelope, and `classic_planner.gd:66,120-125` documents the two as
    deliberately unreconciled. The proposal's "existing speed-profile
    interval" must pin which parameterization is used and record it in the
    model card.
12. **C (minor): matched-window style metrics and reset-cluster diagnostics
    do not exist.** The committed tactical instrumentation
    (`style_tactics.gd`, `corrected-deadline-disabled-all-summary.json`) is
    episode-level counters; `docs/BENCHMARKS.md:64-68` requires matched
    opportunity windows (2 s warm-up, up to 3 s, matched initial states) for
    the style criteria, and the per-recovery station logging for the
    route-interval cluster criterion is absent from the eval lab. Both need
    new instrumentation, within the 30-minute evaluation allowance.
13. **C (minor): no-progress term spec is ambiguous.** "-0.02 per decision
    ... capped at -0.2 per decision" cannot be read literally; a per-decision
    term needs no per-decision cap. Presumably per-episode or per-window;
    also specify grid/countdown behavior. Reward versions must be exact.
14. **H (minor): recovery penalty -5 is an untested coefficient.** It teaches
    avoidance rather than escape; the escape signal is progress plus the
    no-progress term and the new recovery-age features. Keep it, but label it
    a hypothesis and log components separately as the proposal already does.

## Recommendation

**Revise** before launch; do not approve as written. The direction survives
review: a single style-conditioned actor trained through the committed v2
intent seam, on the repaired manifest and full-episode semantics, with a
corrected reward and a mixed-difficulty curriculum, is the right next bounded
experiment and fits the remaining budget. Required revisions:

1. Rewrite the plan as a delta against `bade684`, dropping the items
   `dde90a0`/`e15763a` already implemented and listing the genuinely missing
   pieces (training-side `step_intent` transport, v2 actor export contract,
   real-actor v2 evaluation path, curriculum scheduler with per-episode style
   sampling and parameter randomization, reward revision with detectors,
   checkpoint/validation callback, 9907 holdout tooling).
2. Fix the arithmetic (16,384 total, not 32,768) and preregister the
   cumulative consumption ledger plus the coordinator's iteration
   classification in writing before any training starts.
3. Replace the any-guard-hit abort with a fraction-based criterion so the
   90% late-curriculum finish gate is reachable.
4. Justify or replace the v1 BC initialization under v2 semantics with a
   pre-launch probe; state the corpus incompatibility if BC retraining is
   chosen.
5. Add the evaluation-only re-baseline of the existing actors under the
   repaired bridge as a prerequisite, and correct the "all 18 caps are
   Expert" statement wherever it is reused.
6. Pin the pass-payment exclusion scope (ego and opponent teleports, wraps,
   nonfinite steps), the pace interval parameterization, the no-progress cap
   semantics, and the exact 9907 scenario list.

With those revisions, the experiment is worth its budget as the likely third
and final pilot iteration; if both seeds then fail the recovery gate, the
proposal's own stopping rule (report, do not increase steps or relax gates)
applies.

## Capability limits

- Static review plus read-only artifact inspection and one pure-Python unit
  suite (`test_intent_decode`, 6 tests, OK). I did not run any Godot lab, the
  684-check bridge validation, the 5,820-check evaluation regressions, any
  training, any evaluation matrix, or the tactical runner; for those I relied
  on the committed evidence records, which I cross-checked against the
  artifacts where feasible.
- No training was launched and no actor was produced or replaced; the
  existing Surge/Switch actors were only read.
- Single host, single reading of a moving shared checkout (candidate
  `bade684`; later commits `d440850`/`c0048e2` verified not to touch the
  reviewed files). No cross-host or engine-version variation.
- Text and JSON only: no visual, audio, gameplay, contact-physics or style
  readability assessment. Jolt contact, whole-course behavior, and M4B/M5
  acceptance remain unassessed here.
- Findings marked H are hypotheses grounded in code reading, not reproduced
  failures.
- This review makes no M4B acceptance claim and no pilot-progress claim; it
  only gates the launch of the proposed experiment.
