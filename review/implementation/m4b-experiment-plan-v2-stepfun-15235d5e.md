# Independent M4B v2 revised-plan review (StepFun 5 Preview)

- Reviewer route/model: StepFun 5 Preview (`stepfun-ai-step-plan/step-5-preview`)
  through OpenCode, task
  `work/agents/15235d5e-95a5-4346-a168-1e554e95b659/`.
- Date: 2026-12-03 (UTC).
- Code SHA reviewed: `1abd1328ee87fe55aab0ad2497de397f5deb0d3d`, HEAD when
  this review began. During review HEAD advanced to
  `23e7c6e8acddf630d45d56cc41009911cde27e21`; the delta is only `docs/STATUS.md`
  and the GLM review record. `git diff --name-only 5ac9b1e6..HEAD` likewise shows
  no learning, race, evaluation, fixture, or pilot-code change from the plan's
  declared base.
- Subject: `docs/evidence/m4b-experiment-plan-v2-20261203.md`.
- Verdict: **revise**. The substantive GLM findings are resolved. One new,
  confirmed medium defect makes a launch prerequisite impossible as written:
  the 64-decision probe is required to measure full-episode throughput. There
  is also a small wall-estimate arithmetic error. This is a plan review only;
  no M4B acceptance is claimed or assessed as met.

## Files and commands inspected

Read:

- This plan; `review/implementation/m4b-experiment-plan-v2-glm53-1b57de8d.md`;
  `review/implementation/m4b-experiment-plan-glm53-884e7297.md`.
- `src/learning/race_training_bridge.gd`, especially reset, `step_intent`,
  observation indices 4/54/55, reward, and paid-pass handling;
  `src/learning/roadstormer_policy.gd`;
  `src/learning/roadstormer_intent.gd` intervention telemetry.
- `src/race/race_simulation.gd`, including the initial-only restore contract and
  per-tick Classic replanning; `src/race/classic_planner.gd` pace envelope and
  legal corridor; `src/race/race_state.gd` safety-cap option/default.
- `tools/learning_pilot/{pilot,ppo_pilot,bridge_env,style_env}.py`,
  `bridge_transport.gd`, `intent_decode.py`, `test_pilot.py`;
  `tools/learning_eval_lab/learning_eval_lab.gd`.
- `docs/OPPONENT_AI.md` training/reward/budget/model-card contracts and
  `docs/BENCHMARKS.md` completion, matched-window, style, and intervention rules.
- Corpus metadata and the full committed corpus, read-only.

Commands/checks actually run:

```sh
git status --short
git branch --show-current
git rev-parse HEAD
git log --oneline -3
git show --stat --oneline 5ac9b1e6
git diff --name-only 5ac9b1e6177b5eac763948b8965eace76bd6e96d..HEAD
git diff --stat 1abd1328ee87fe55aab0ad2497de397f5deb0d3d..HEAD
git check-ignore -v work/agents/15235d5e-95a5-4346-a168-1e554e95b659/verification/check_plan.py
rg -n '<transport, reset, observation, reward, personality, parity, and gate terms>'
python3 work/agents/15235d5e-95a5-4346-a168-1e554e95b659/verification/check_plan.py
cd tools/learning_pilot && python3 -m unittest test_intent_decode -v
cd tools/learning_pilot && ../../work/learning-venv/bin/python -m unittest test_styles test_ppo test_style_tactics
```

Results: intent decode 6 tests OK; styles/PPO/tactics 18 tests OK with one
skip. Scratch scripts and logs are under the assigned ignored verification
directory. No source or Git mutation was performed.

## GLM finding resolution

All fourteen findings in the revision review were checked against the revised
text and current code.

| GLM finding | Resolution |
| --- | --- |
| 1. Nine off-line holdout rows were on-corridor | **Resolved.** Plan lines 234-242 put all nine at signed `edge +/-0.8 m`; line 244 requires `off_corridor_edge_m` with magnitude 0.8 and refuses an on-corridor row. T5 and the required regression controls repeat this requirement (lines 287, 290). |
| 2. Vacuous 600-second probe criterion | **Resolved.** Line 62 explicitly says the cap cannot trigger in 12.8 seconds and removes it from the probe criteria. Current `RaceState.DEFAULT_SAFETY_CAP_SECONDS` is 600 seconds and `LearningEvalLab.SAFETY_CAP_SECONDS` is also 600. |
| 3. Feature 54 rationale wrong | **Resolved.** Line 75 now says near-constant 0.067 and 4,951/5,002 sampled records. The first 5,002 full-corpus records reproduce exactly that distribution. The full corpus has 22,265/24,300 at 0.0667, the train split 8,019/8,100. Current simulation replans active cars every 12 ticks (`race_simulation.gd:255-258`), and bridge feature 54 derives age from planner state (`race_training_bridge.gd:351-352`). The rationale now matches code and evidence. |
| 4. Personality/station ownership and holdout personality semantics | **Resolved.** Station is digest-derived at lines 166-168. T2 explicitly owns per-episode personality reset/transport and realized-value verification at lines 176-179 and 284. Line 210 applies holdout personality to simulation opponents for Classic and both learned styles. |
| 5. Training seeds not preregistered | **Resolved.** Line 195 names 1811 then 1812; line 16 and the ledger retain two 8,192-decision seeds. |
| 6. Cluster semantics unpinned | **Resolved as an explicit pilot choice.** Lines 202 and 276 make >=3 events a hard seed-selection failure, not diagnosis-only. This is stricter than BENCHMARKS' diagnosis rule and is labeled as the pilot's own gate; Classic context does not waive it. |
| 7. Evaluation estimate had no v2 reserve | **Resolved in procedure, with a measurement defect below.** Lines 317-322 acknowledge the old raw-path rate and require a fresh v2 projection before training. The specified probe cannot supply the full-episode measurement that this procedure demands. |
| 8. Matched windows needed a full-state fork | **Resolved in the required semantics.** Line 256 explicitly requires complete bridge state, traffic/executed history, intent planner state, and paid dictionaries, restored into a fresh bridge for each policy. Initial-state-only restore is rejected. Ownership detail remains a hypothesis below. |
| 9. Grouped smaller notes | **Resolved.** Lines 127 and 138-141 record -5 versus -3; line 132 marks lane reversal unavailable/zero; lines 4-6 record the current base and learning-path delta; line 290 includes `test_pilot.py`; lines 260-262 explain the BC-pair omission. |

The prior plan review's larger findings remain addressed: this is still a
delta against committed `dde90a0`/`e15763a`, training still must add explicit
`step_intent` transport, the arithmetic is 16,384 optimized decisions, the
300-decision rule is fraction-based and nontruncating, BC transfer is probe-
gated, the old actors get an evaluation-only re-baseline, pass continuity
covers both cars, index 4 is explicitly versioned, and the holdout has a fresh
manifest and exact scenario table.

## Arithmetic and consistency verified

- Iteration totals: 1,536 + 8,192 = 9,728 prior optimized decisions; iteration
  3 = 16,384 optimized + 512 probe = 16,896; cumulative = 26,624.
- Four stages x 2,048 = 8,192 per seed; midpoint is 4,096; probe is 8 x 64.
- Actor parameter count is 3,268 for 64-32-32-4 including biases.
- Training at 44.12-46.50 decisions/s is 352.34-371.35 seconds; with 25% reserve,
  440.43-464.19 seconds, matching the plan.
- Evaluation rows are 162 + 108 + 405 + 81 = 756. At 515 seconds/243 rows this is
  26.70 minutes, matching the plan and leaving 3.30 minutes of headroom.
- Stage D's nine-record cycle contains five Expert, three Racer, one Rookie and
  three occurrences of each family. The modulo-four style schedule is 50/50.
- The holdout table has 27 unique seeds, all disjoint from train 1101/1707/5505
  and validation 2202/3303/6606. All nine off-line rows have signed 0.8 m edge
  placement. The 27-row validation selection yields nine rows per family,
  difficulty, and personality.
- Current pace-envelope values and index-4 divisor match the committed planner
  and intent decode. The planned 10,000-observation, <=1e-4 parity gate matches
  the project contract.
- Current transport is raw-only, current export is v1-only, and current v2 eval
  uses a fixed fixture action. The proposed owned work therefore targets real
  gaps rather than reimplementing committed behavior.

## Ranked findings

Confirmed defects are C; hypotheses are H.

1. **C (medium): the probe cannot measure the full-episode throughput required
   for the launch projection.** Section 3.5 defines eight diagnostic episodes
   of exactly 64 decisions (line 61), with at least 6/8 merely reaching that
   limit (line 62). Section 3.7 and section 14 then require those 512 decisions
   to measure "full-episode/v2 throughput" (lines 66, 319-320). At 12 ticks per
   decision, each probe episode ends after at most 12.8 simulated seconds;
   none observes the episode-length distribution, terminal cleanup, or complete
   finish/timeout behavior used by the 756 full evaluation rows. A decisions/s
   rate from this probe is useful, but it is not a full-episode rate and cannot
   satisfy the stated prerequisite. Correct the measurement description and
   projection basis within the existing probe/caps, or state explicitly that
   this is a short-run v2 rate with residual full-episode timing uncertainty.
   Do not add a fourth pilot or an unbudgeted evaluation campaign.

2. **C (minor): the expected end-to-end time omits part of its own table.**
   Section 14's expected components sum to 5.7 + 1.0 + 7.3-7.7 + 26.7 =
   **40.7-41.1 minutes**, not the stated 36-40 minutes (line 324). The hard
   72-minute ceiling is unaffected. Correct the expected range to about 41
   minutes, or identify which component is excluded and say so.

3. **H (minor): the complete-fork requirement still has ambiguous path
   ownership.** Section 11 now specifies the right state (line 256), but T5's
   owned-path row (line 287) names `style_tactics.gd`, the new holdout lab,
   evaluation schema, and a bridge fork, not
   `src/race/race_simulation.gd`. That file explicitly implements only
   initial-state restore and says planner/rules/runtime state starts empty
   (`race_simulation.gd:125-141`). A bridge-owned serialization layer may be
   sufficient, so this is not a confirmed incompatibility. However, if the
   implementation requires a mid-race simulation restore API, section 12 does
   not authorize its path. Pin the owning path before implementation to avoid
   either an incomplete fork or unowned source changes.

4. **H (contract question, not a demonstrated blocker): the production BC
   prerequisite is not reconciled with this pilot.** `docs/OPPONENT_AI.md:88`
   requires a committed pre-training contract with at least 20,000 legal
   demonstration transitions and balanced coverage. The committed corpus has
   24,300 full records but only 8,100 train-split transitions, and the plan
   correctly says those v1 actions/features are not a v2 BC corpus (line 61).
   The plan treats the optional tensor transfer as an experimental warm start,
   not v2 BC (line 333), which is a defensible pilot distinction. It should
   state whether the production BC prerequisite is deferred rather than
   silently treated as satisfied. This does not justify expanding this pilot
   into corpus regeneration.

## Leakage, reward hacking, gates, and false PASS assessment

- **Leakage controls are credible.** Seeds and scenario IDs are disjoint;
  placement no longer depends on validation seed parity; actor/code/manifests
  are frozen before holdout results; seed selection uses validation only; and
  the frozen evaluation must repeat with identical state digests. Holdout
  personality now has one defined meaning for all three policies.
- **No confirmed reward-farming vector survives the specified reward.**
  Per-pair/per-ego-lap keys block repeat payment on the one-lap fixture;
  forward-only bounded deltas exclude recovery/wrap credit; both participants
  must be continuous for a pass; bonuses require a realized qualifying pass;
  no-progress is capped at -0.20 per window; and contact/lane reversal are
  honestly unavailable rather than fabricated proxies. The -5 recovery
  coefficient is explicitly a new hypothesis, not claimed optimal.
- **The principal reliability gates are nonvacuous.** The 600-second cap is
  impossible only in the probe and is now excluded there; full evaluation can
  reach it. Full episodes make finish rates meaningful. Mean <=1.0 recovery is
  demanding but has historically been approached by Classic and not by old
  learned actors. The hard cluster rule is strict but explicit. An incomplete
  evaluation matrix is never a pass.
- **False-PASS protections are substantially improved.** Counter-corruption
  probes, constant/unsafe policy outcomes, schema/style refusal, terminal
  refusal, unknown reward-component refusal, correction denominators, and
  mandatory blinded review prevent several silent-success paths. Unavailable
  blinded review leaves style unverified.
- **Residual risks are disclosed rather than hidden.** No Jolt contact claim,
  no whole-course pace claim, no final 200-window/six-family claim, no BC
  equivalence, and no claim that safety corrections represent learned skill.
  Two seeds and 27 holdout rows remain pilot evidence only.

## Recommendation

**Revise.** All substantive GLM findings are resolved, and the bounded
experiment is arithmetically and contractually close to launchable. Before
freezing the launch record, correct the impossible full-episode measurement
attributed to the 64-decision probe and the 40.7-41.1-minute arithmetic. The
two H items should be clarified if applicable, but are not confirmed blockers.
No scope expansion or fourth pilot iteration is recommended.

## Capability limits

- Static plan/code review plus read-only artifact/corpus inspection and 24
  pure-Python tests (23 passed, one skipped). I did not run Godot bridge,
  inference, evaluation-regression, or export labs; training; actor generation;
  any evaluation matrix; or matched-window tooling.
- No source, actor, manifest, or Git state was modified. The only report write
  outside the ignored verification directory is this assigned report.
- Single host and a shared checkout that advanced only in status/review files
  during review. No cross-host, engine-version, visual, audio, gameplay, or
  contact-physics assessment. The skipped test was not investigated.
- H findings are code-grounded hypotheses, not reproduced failures. This
  review does not establish M4B acceptance, pilot success, or release
  readiness.
