# M4B v2 repair: orchestration and selection (R2, R5, R6, R7, R8, R10, R12)

Date: 2026-12-03. Scope: the orchestration-selection share of the repairs in
[`m4b-v2-recheck-decision-20261203.md`](m4b-v2-recheck-decision-20261203.md).
The preregistered plan
[`m4b-experiment-plan-v2-20261203.md`](m4b-experiment-plan-v2-20261203.md) is
unchanged: no gate, seed or cap was edited.

No PPO optimization, no 512-decision probe and no holdout scenario
(9907-10869) was run. Everything below is uncommitted work in the shared
checkout at `ddd2fc2`, alongside other workers' concurrent edits. It is not a
frozen candidate and makes no M4B acceptance claim.

## Changed paths

- `tools/learning_pilot/ppo_pilot.py`: conditioned `probe`, `curriculum` and
  `dry-run` modes, the post-update seam, budgets and exit codes. `legacy` mode
  is preserved.
- `tools/learning_pilot/training_callbacks.py`: strict I1 schema, recomputed
  gates, selection and the post-update checkpoint seam.
- `tools/learning_pilot/curriculum.py`: I5 scenario seeds and off-line
  placement.
- `tools/learning_pilot/style_env.py`: exact-budget terminal, active-episode
  record and the v2 revision requirement.
- `tools/learning_pilot/iteration3.py` (new): the single orchestrator, ledger
  and selection CLI.
- `tools/learning_pilot/ITERATION3.md` (new): launch procedure.
- `tools/learning_pilot/test_curriculum.py`,
  `test_training_callbacks.py`, `test_training_orchestration.py`: rewritten
  around production code paths.

`pilot.py` was not changed.

## Fixes

**R2: probe forward.** `run_initialization_probe` calls `policy_action`, which
unpacks the real three-value `PilotPolicy.forward` deterministically. The test
builds the real SB3 `PPO` over the real `PilotPolicy`, transfers the pinned
BC actor (`131ecf06...`) with hash verification, and checks the following:

- 512 decisions pass;
- each action equals `tanh(actor(obs))`;
- the optimizer state stays empty;
- every gate refuses with its named failure;
- a deadline raises `DeadlineReached`;
- a one-byte BC change refuses before any decision.

**R5: post-update seam.** `SeamPPO.train()` invokes `PostUpdateCheckpoints`
after each PPO update. At 2,048, 4,096, 6,144 and 8,192 decisions the seam:

1. writes an atomic checkpoint of the updated policy;
2. exports the intent-v2 actor;
3. checks 10,000-observation parity, where an error above 1e-4 is an
   immediate abort;
4. at 4,096 and 8,192, runs a bounded I1 matrix that must bind the exported
   actor and checkpoint hashes.

The validated actor is the final post-update policy. `actor.json` is a byte
copy of it. The summary, model card, receipt and holdout all carry the same
SHA-256. `_verify_completed_seed` refuses if the live policy differs from the
validated checkpoint.

At exactly 8,192 decisions, `CurriculumTrainingEnv.reset` returns the
terminal observation as a placeholder with no bridge request, so the seed
completes. The test runs the real SB3 learn loop with `PPO.train` replaced by
a parameter-nudging recorder, so no optimizer step is taken. It uses the
production `RaceBridgeEnv` and `CurriculumTrainingEnv` over transport-shaped
responses, with 64-decision episodes. Results:

- 128 episodes end exactly at 8,192, with 64 updates and 8,192 optimized
  decisions;
- each midpoint and final export and validation directly follows its update;
- the exported tensors equal the live final policy.

**R6: strict gates and selection.** `matrix_schema_failures` requires the I1
fields and strict JSON types: a string `"true"` is refused, which is the Sol
repro. It recomputes every counter from the rows, refuses row contradictions
and checks I2 Classic row counts, clean source and actor binding.
`matrix_gate_failures` and `validation_hard_gates` recompute the plan 9.2
gates and require both matrices and all hashes.

`select_checkpoint` admits only 1811 and 1812, each at most once. Eligibility
requires the passed status, a passing final matrix, and one consistent
actor/checkpoint/matrix hash set. Eligible seeds are ranked by mean
recoveries, then I1 `clean_pass_rate`, then material rate, then seed.
`iteration3.py select` rebuilds each seed from on-disk bytes and writes the
I3 receipt.

**R7: orchestration.** `iteration3.py launch` runs these phases with one
ledger and absolute deadlines (see `ITERATION3.md`):

1. the probe (2 min);
2. the plan 3.7 projection;
3. seed 1811 (20 min, everything included);
4. seed 1812, only when plan 9.2 permits;
5. selection.

Supporting rules:

- **Evaluation budget.** One shared 30-minute budget is charged with I1
  `wall_seconds` and starts after the prior re-baseline seconds. A killed
  matrix is charged its outer wall time.
- **Consumption.** Consumed and optimized decisions are recorded separately.
- **Distinct outcomes.** Probe gate, probe incomplete, projection, 1812
  decision, no eligible seed and iteration cap each have their own exit code.
- **Classic matrix.** The first final matrix uses `--classic-out`; later
  ones use `--classic-reference` with a recorded hash.
- **Dry runs.** Dry-run decisions are consumption, imported through
  `--check-only-ledger`.

**R8 (curriculum part).** Each recipe draws `scenario_seed` from
{1101, 1707, 5505} (I5), separate from the PPO seed. The recipe forwards it as
the bridge reset seed and checks it against the realized recipe. Validation
and holdout seeds are refused as leakage. `off_line_recovery` recipes request
`off_corridor_edge_m = 0.8` and require realized `off_corridor_edge`
placement.

**R10.** `CurveCallback` evaluates the more-than-10-recoveries stop on the
active episode as each decision lands, so it does not wait for completion.
Every step must carry the exact v2 reward revision. Each real
`validate_intent_reward` refusal maps to its plan 9.1 category. One ordering
bug was fixed: a nonfinite component is classified before the generic
component check.

**R12.** The launch clones the source and detaches it at `--source-commit`.
It refuses a dirty, non-git, nested or wrong-commit source. Conditioned
outputs go only into fresh directories below `work/` or outside the
repository, and never into tracked artifacts. Seeds are restricted to
1811/1812. Exit codes are distinct and `@unique`. `ITERATION3.md` documents
the procedure, and `dry-run` is a real no-optimization end-to-end check.

## Commands and outcomes

All commands were run from the repository root, using
`PY=work/learning-venv/bin/python` and `PYTHONPATH=tools/learning_pilot`.

| Command | Outcome |
| --- | --- |
| `$PY -m unittest test_curriculum test_training_callbacks test_training_orchestration test_ppo test_pilot test_styles` | 84 tests OK, 1 skip (`test_styles` overlay needs `ROADSTORM_GODOT`) |
| `$PY -m unittest -v test_curriculum.RealBridgeCurriculumTests` (pinned Godot 4.7.2) | OK, 70 s: real resets for both one-hots; realized seed equals `scenario_seed` in {1101, 1707, 5505}; off-line `off_corridor_edge` at 0.8 m; real `policy_action` steps carry the v2 reward revision |
| `$PY -m unittest test_bridge_contract test_intent_decode test_style_tactics` | 22 tests OK |
| `$PY tools/learning_pilot/iteration3.py dry-run --source-commit ddd2fc261b5f8563c0f88dfadc06ba149550e99c --allow-unfrozen-source --run-dir work/agents/m4b-repair-r1-r13/orchestration-selection/dry-run-20261203T164153Z --python $PWD/$PY` | exit 0 in 253 s, `dry_run_passed`, `launch_evidence: false` |
| `git diff --check` on owned tracked paths | clean |

The first suite attempt, wrapped in `lockf` on the coordinator lock,
deadlocked because `PreparedProject` takes that lock itself. It was killed at
1,500 s, and its two empty `work/curriculum-real-bridge-*` directories were
removed.

### Dry-run record (check-only, unfrozen, not launch evidence)

The ledger SHA-256 is `c95479d7...1db944`. It records 194 dirty paths, from
this and other workers' uncommitted edits. The ledger shows:

- **Decisions.** 8 check-only decisions, 0 optimized.
- **Resets.** Scenario seeds 1101 (surge) and 5505 (switch), each distinct
  from PPO seed 1811. Exact one-hots, reward revision
  `roadstorm.reward.m4b3_conditioned.v1` and decode
  `roadstorm.intent_action.v2`.
- **Export parity.** Maximum absolute error 2.65e-6.
- **Midpoint matrix.** The real 54-row matrix ran 0 Classic rows and
  validated personality on 54 rows. I1 `wall_seconds` was 175.4 s (outer
  203.2 s). The untrained BC actor fails its midpoint gates
  (`repeated_recovery_gate` for both styles, `switch:reset_cluster`). This is
  recorded and was not required to pass.
- **Decision-loop rate.** 42.9 decisions/s.

## Risks and decisions for review

- **Evaluation budget is at risk.** The dry-run matrix measured 3.25 s/row,
  against 2.12 s/row historical and 2.30 s/row projected from the
  decision-loop slowdown. The measurement was taken while other agents' Godot
  jobs were running, with an untrained actor that recovers often. At
  3.25 s/row, the 675 rows the code runs need about 36.6 minutes, which is
  above the 30-minute cap before the re-baseline is added.

  The runtime budget still enforces the cap: exhaustion ends the seed with
  exit 82, never a pass. The projection gate itself follows plan 3.7
  unchanged. The coordinator should measure a frozen dry run on a quiet
  machine before authorizing a launch.
- **Holdout counted as 162 rows.** The projection counts the holdout as 162
  rows, because plan 13.7 requires an in-process repeat. The plan table
  counts 81.
- **Re-baseline seconds.** The re-baseline is charged through the required
  `--prior-evaluation-seconds`.
- **Dry-run matrix seconds.** These are recorded but not charged to the
  30-minute cap.
- **Off-line training placement.** Placement is fixed at +0.8 m, the
  committed validation side. Holdout rows use both sides.
- **Holdout is not orchestrated.** `iteration3.py` hands off the receipt and
  the remaining evaluation seconds. It does not enforce the holdout's share of
  the cap.
- **Launch needs a clean checkout.** The shared main checkout with active
  workers is refused. Launch needs a dedicated clean clone at the commit, with
  `--godot-lock` pointing at the shared lock.
- **Coexisting Godot processes.** During midpoint and final matrices the idle
  training bridge process stays alive next to the matrix Godot process, in
  production and in the dry run. Training resumes after the midpoint, so this
  is unavoidable.
