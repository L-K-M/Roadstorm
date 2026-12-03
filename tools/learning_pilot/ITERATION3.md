# M4B iteration 3 launch procedure

This is the operating procedure for the preregistered third and final pilot
iteration in
[`docs/evidence/m4b-experiment-plan-v2-20261203.md`](../../docs/evidence/m4b-experiment-plan-v2-20261203.md).
The plan is authoritative for gates, seeds and caps. This procedure does not
authorize training: `launch` requires a reference to a separate, explicit
training authorization and must not be run without one.

`iteration3.py` is the only supported entry point. It runs every phase as a
child of one process, records everything in one persistent ledger and enforces
absolute deadlines. Do not run `ppo_pilot.py --mode probe|curriculum` by hand
for the real iteration; such a run would be unledgered consumption.

```text
launch: frozen source archive -> probe (512 decisions, 2 min) -> section 3.7 projection
        -> seed 1811 (20 min) -> section 9.2 decision -> seed 1812 (20 min)
        -> selection receipt (I3) -> hand off to tools/learning_holdout_lab
```

## Preconditions

1. The implementation candidate is committed, every required check in plan
   section 12 is green at that commit, and both checkpoint reviews accept it.
2. The 162-row re-baseline (plan 3.2) is recorded. Its evaluation seconds
   count against the 30-minute evaluation cap and are passed as
   `--prior-evaluation-seconds`.
3. Historical check-only decisions (plan 2.1) are summed from their logs and
   passed with the log references.
4. The source repository contains the exact candidate commit. The
   orchestrator archives that commit through read-only Git and verifies
   the archive bytes and extracted files. Agent edits and untracked files
   in the shared checkout are outside the archive. Use the shared
   `work/agents/coordinator/godot-test.lock` for the Godot lock.
5. `godot --version` prints `4.7.2.stable.official.ed1daf0bf`, and
   `work/learning-venv` is the pinned environment.

## 1. Dry run (check-only, no optimization)

```sh
SHA=$(git rev-parse HEAD)
PY="$PWD/work/learning-venv/bin/python"
"$PY" tools/learning_pilot/iteration3.py dry-run --source-commit "$SHA" --python "$PY"
```

The dry run archives the commit, then runs real resets until both style
one-hots appear, four real `PilotPolicy` decisions per style with the pinned
BC transfer, an intent-v2 export with the 10,000-observation parity check, and
one real 54-row midpoint intent matrix. It writes
`work/m4b-iteration3/dry-run-<utc>/ledger.json` with `kind: check_only`. Its
decisions are iteration 3 consumption: pass that ledger to `launch` with
`--check-only-ledger`. Its matrix seconds are recorded but not charged to the
30-minute cap, because they evaluate no candidate actor.

`--allow-unfrozen-source` runs in place on the checkout at the bound commit
for development only. The ledger records `launch_evidence: false` and the
dirty paths; such a run is never launch evidence.

## 2. Launch

```sh
"$PY" tools/learning_pilot/iteration3.py launch \
  --source-commit "$SHA" --python "$PY" \
  --authorization "<reference to the explicit training authorization>" \
  --prior-evaluation-seconds <re-baseline I1 wall_seconds> \
  --prior-evaluation-note "<re-baseline record path and SHA-256>" \
  --historical-check-only-decisions <N> \
  --historical-check-only-source "<log paths summed>" \
  --check-only-ledger work/m4b-iteration3/dry-run-<utc>/ledger.json \
  --godot-lock <shared checkout>/work/agents/coordinator/godot-test.lock
```

The run directory defaults to `work/m4b-iteration3/launch-<sha12>` and must be
new or empty. The orchestrator holds the shared Godot lock for the whole
launch. Every child runs as `<python> <run>/source/tools/learning_pilot/ppo_pilot.py`
from the verified archive extraction. Training staging and the bridge read
that source tree, and each real matrix stages the same verified tar bytes.

### Deadlines and budgets

| Limit | Enforcement |
| --- | --- |
| Probe, 2 min | Absolute deadline `min(start + 120 s, iteration deadline)`. |
| Seed, 20 min | Absolute deadline `min(start + 1200 s, iteration deadline)` covering setup, training, checkpoints, export, parity, both matrices and the summary. |
| Evaluation, 30 min | `1800 - prior_evaluation_seconds - charged`, shared by every matrix. Each I1 matrix is charged its own `wall_seconds`; a killed matrix is charged its outer wall time. No matrix starts with less than 30 s left. |
| Iteration, 500,000 decisions | Consumed decisions plus imported check-only decisions plus the next phase's planned decisions. |
| Iteration, 8 h | `launch + 8 h - (imported dry-run wall + prior evaluation seconds)`. |

Children receive a deadline 15 s earlier than their phase deadline so they
can write a summary. The orchestrator sends SIGTERM to the child's process
group at the phase deadline and SIGKILL 15 s later. A phase without a summary
is charged conservatively: its planned decisions and its full wall time.

Consumption is recorded separately as consumed decisions (every bridge
decision, including a partial unoptimized rollout) and optimized decisions
(decisions that completed a PPO update).

### Section 3.7 projection

After the probe passes, the projection uses the probe's decision-loop rate:

- seed seconds = probe setup + 8,192 / rate + the seed's matrix rows x s/row;
- s/row = 515 s / 243 rows x max(1, 46.50 / rate), the historical rate scaled
  by the measured v2/v1 training-path slowdown and never reduced;
- rows actually executed: midpoint 54 per seed, final 162 learned per seed,
  81 Classic once, and holdout 162 (81 plus the plan 13.7 in-process repeat);
- evaluation seconds include `--prior-evaluation-seconds`.

The launch stops with exit 64 if training or any seed projects above
20 minutes, evaluation above 30 minutes, or the iteration above its decision
or hour cap. At the historical rate with a 5.7-minute re-baseline the
evaluation projection is about 29.6 minutes, so a v2 slowdown above about 1%
stops the launch. That is the preregistered cap working, not a defect.

### Classic reuse (I2)

Midpoint matrices run no Classic. The first final matrix runs Classic once
with `--classic-out <run>/classic-final-81-from-seed-<seed>.json`. The ledger
records that file's SHA-256, and every later final matrix uses
`--classic-reference` with that hash and must run zero Classic rows.

### Seed 1812 (plan 9.2)

Seed 1812 starts automatically only after seed 1811 passes both validations.
Any other outcome stops with exit 65 and ledger outcome
`awaiting_seed_1812_decision`. After the confirmed defect has been reviewed
and the decision recorded:

```sh
"$PY" tools/learning_pilot/iteration3.py resume --ledger <run>/ledger.json \
  --authorize-seed-1812 "<operator decision reference and basis>" \
  --python "$PY" --godot-lock <shared lock>
```

`resume` re-verifies the archive and extracted source, then runs seed 1812 and selection.

## 3. Selection receipt

Selection runs automatically after the last permitted seed. The `select`
subcommand runs it from a launch ledger when the launch was interrupted after
the seed phases:

```sh
"$PY" tools/learning_pilot/iteration3.py select --ledger <run>/ledger.json
```

Selection re-hashes each seed's summary, validated actor, final checkpoint and
both matrices against the recorded hashes. It then recomputes every hard gate from the
producer's matrix bytes. It ranks eligible seeds by hard gates, mean
recoveries, I1 `clean_pass_rate`, material-correction rate, then lower seed.
It writes `<run>/selection_receipt.json` with schema
`roadstorm.m4b3.selection_receipt.v1` and the I3 fields, prints its SHA-256,
and records it as `ledger.selection.receipt_sha256`. Both seeds' outcomes are
preserved under `seeds`. With no eligible seed it exits 66 and writes no
receipt. An existing receipt is never overwritten (exit 61).

## 4. Holdout handoff

The orchestrator does not open holdout scenarios. Run the freeze and the
holdout as documented in
[`tools/learning_holdout_lab/README.md`](../learning_holdout_lab/README.md),
with `--selection-receipt=<run>/selection_receipt.json`,
`--selection-receipt-sha256=<printed SHA-256>` and
`--actor=<selected_actor_path>`. The holdout's evaluation time must fit within
`ledger.selection.evaluation_seconds_remaining_for_holdout`. The holdout tool
enforces its own timeout; record its `wall_seconds` against that remainder.

## Ledger

`<run>/ledger.json` (`roadstorm.m4b3.iteration_ledger.v1`) is rewritten
atomically after every event. It contains:

- the authorization and the plan 2.1 classification;
- the source binding (commit, tree, archive SHA-256 and extracted source path);
- the experiment manifest hash and caps;
- the absolute deadlines;
- prior consumption: the 9,728 prior optimized decisions, historical and
  imported check-only decisions, and the re-baseline seconds;
- running consumption;
- one record per phase (command, exit code, orchestrator signal, wall time,
  log hash, record path and hash, status, stop reason);
- the probe record hash and timing, the projection, the Classic reference,
  per-seed summaries, the seed 1812 decision, the selection, and the outcome.

## Exit codes

`iteration3.py`: 0 success; 2 usage; 60 source refused (dirty, non-git,
wrong commit, snapshot mismatch, manifest caps differ); 61 ledger or run
directory refused, or evidence changed on disk; 62 probe gate failed (plan
3.5: stop before training); 63 probe incomplete; 64 projection exceeds a cap;
65 seed 1812 requires an operator decision; 66 no eligible seed; 67 iteration
cap reached; 68 dry run failed; 69 shared Godot lock unavailable.

`ppo_pilot.py` (child, recorded per phase): 0 pass; 2 usage; 70 internal
error; 71 provenance refused; 72 output refused; 75 BC transfer refused; 76
probe gate failed; 77 midpoint validation failed; 78 absolute deadline
(partial, inconclusive); 79 immediate abort (plan 9.1); 80 online stop; 81
final validation failed; 82 evaluation budget exhausted; 83 evaluation
evidence invalid; 84 dry-run check failed.
