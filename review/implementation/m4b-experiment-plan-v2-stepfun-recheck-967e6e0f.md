# Targeted M4B v2 plan recheck (StepFun 5 Preview)

- Reviewer route/model: StepFun 5 Preview (`step-5-preview`) through Pi's direct
  `stepfun` provider, reasoning level `medium`, task `967e6e0f` (per the assigned
  report name).
- Date: 2026-12-03 (UTC).
- Code SHA: `23e7c6e8acddf630d45d56cc41009911cde27e21`, unchanged during this
  recheck. `git diff --name-only 5ac9b1e6177b5eac763948b8965eace76bd6e96d..HEAD`
  lists only `docs/STATUS.md` and the prior GLM revision review, so the plan's
  declared learning/race-code base remains current. The plan is untracked.
- Subject: `docs/evidence/m4b-experiment-plan-v2-20261203.md`, SHA-256
  `f7786bea5f72aec14dc863a207ddb0ca7308131f290bb1e6e009f571b7b82e60`.
- This is a targeted plan recheck after
  `review/implementation/m4b-experiment-plan-v2-stepfun-15235d5e.md`. No
  training, actor generation, source edit, or Git mutation was performed. This
  report makes no M4B acceptance claim.

## Targeted corrections verified

1. **Short-run probe and projection basis: resolved.** Section 3.7 explicitly
   says the 512-decision probe measures short-run v2 decision throughput and
   observed progress/termination behavior, not a full-episode timing sample. It
   excludes full episode-length distribution and terminal cleanup from the
   probe's claims, projects training from measured v2 decisions/s, and projects
   the 756 evaluation rows by applying that rate to historical full-episode
   row/decision counts. Residual full-episode timing uncertainty must be
   recorded, with a 30-minute evaluation projection abort. Section 14 repeats
   this basis and the incomplete-matrix rule. This addresses prior finding 1
   without adding training or an unbudgeted evaluation campaign.
2. **Expected end-to-end time: resolved.** Section 14 states 40.7-41.1 minutes.
   Independent arithmetic reproduces 40.74-41.14 minutes from its components;
   the 72-minute hard ceiling is unchanged.
3. **Matched-window replay ownership and mechanism: resolved.** Section 11 has
   T5 own a deterministic action-prefix replay fork: capture initial state and
   executed actions, restore the initial state in a fresh bridge, replay the
   prefix, require opportunity-tick state-digest equality, and continue from the
   reconstructed full state. It explicitly includes traffic/executed history,
   intent planner state, and paid dictionaries, rejects initial-state-only
   restore, and requires no mid-race `RaceSimulation` restore API. T5's owned
   paths include the bridge prefix capture/replay helper. The current
   `RaceSimulation.restore_initial` contract (`src/race/race_simulation.gd:125-141`)
   is initial-only and starts planner/rules/runtime history empty, consistent
   with the plan avoiding that unowned API. This addresses prior finding 3.
4. **Production v2 demonstration prerequisite: resolved as explicit deferral.**
   Section 10 states that at least 20,000 legal v2 demonstration transitions
   remain deferred and unsatisfied by this pilot. It records the committed
   corpus's 8,100 training-split rows and incompatible v1 features/actions, and
   labels tensor transfer an experimental warm start rather than v2 BC. This
   matches the production prerequisite in `docs/OPPONENT_AI.md:88` and addresses
   prior finding 4 without expanding pilot scope.

GLM's two trivial wording notes are also fixed: the status names both reviews,
and the deferral paragraph now cites section 3.5 instead of saying "below".

## Prior findings remain resolved

No second-revision change reopens a settled issue. The prior GLM findings
concerning off-corridor holdout rows, the impossible probe safety cap, feature
54 rationale, personality/station ownership, preregistered seeds, hard cluster
semantics, evaluation reserve, full-state matched windows, and grouped contract
notes remain addressed in the current text. The first-round findings likewise
remain addressed: bounded delta scope, 16,384 optimized decisions, reachable
fraction-based stop gates, probe-gated warm start, evaluation-only v1
re-baseline, both-car pass continuity, versioned index 4, and fresh exact
holdout manifests. Nothing found here justifies reopening those conclusions.

## Checks performed

Read the current plan, the prior StepFun review, and GLM's recheck. Read the
`RaceSimulation.restore_initial` contract and searched the production
prerequisite in `docs/OPPONENT_AI.md`.

Read-only commands/checks run:

```sh
date -u '+%Y-%m-%dT%H:%M:%SZ'
git rev-parse HEAD
git status --short
git diff --name-only 5ac9b1e6177b5eac763948b8965eace76bd6e96d..HEAD
git diff --name-only 1abd1328ee87fe55aab0ad2497de397f5deb0d3d..HEAD
git diff --check
rg -n '<probe, projection, timing, replay, restore, and demonstration terms>' \
    docs/evidence/m4b-experiment-plan-v2-20261203.md
rg -n '20,000|demonstration transitions' docs/OPPONENT_AI.md
shasum -a 256 docs/evidence/m4b-experiment-plan-v2-20261203.md
cd tools/learning_pilot && python3 -m unittest test_intent_decode -v
cd tools/learning_pilot && ../../work/learning-venv/bin/python -m unittest \
    test_styles test_ppo test_style_tactics test_pilot
```

Results: 6 intent-decode tests passed; 26 styles/PPO/tactics/pilot tests passed
with one skip. `git diff --check` produced no diagnostics. Working-tree status
was unchanged by these checks. Independent arithmetic confirmed 756 evaluation
rows, 26.70 minutes at 515 s/243 rows (89.0% of the cap), 7.34-7.74 reserved
training minutes, 40.74-41.14 end-to-end minutes, 26,624 cumulative decisions,
12.8 seconds per probe episode, 3,268 actor parameters, and 27 unique disjoint
holdout seeds from 9907 through 10869.

## Remaining ranked findings

None. No blocking or minor finding remains from the targeted recheck.

## Recommendation

**Approve** the plan as reviewed, for proceeding only through its own launch
prerequisites and separately authorized implementation/probe process. The prior
StepFun findings remain resolved. This is not M4B acceptance and establishes
no pilot result, gameplay quality, or release readiness.

## Capability limits

Static plan/code review, read-only repository inspection, arithmetic
reproduction, and 32 pure-Python tests (31 passed, one skipped). The skipped
test was not investigated. I did not run Godot bridge, inference,
evaluation-regression, or export labs; training; actor generation; an evaluation
matrix; or matched-window tooling. Projection figures reproduce stated inputs,
not new measurements. Single shared checkout; unrelated untracked course
catalog files and labs belong to other active work. The only file written is
this report.
