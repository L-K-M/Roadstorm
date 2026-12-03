# M4B v2 review repairs: probe gates and training orchestration

Date: 2026-12-03 UTC. Scope: findings 1 and 2 from
`review/implementation/m4b-v2-stepfun-d1b1cc96.md`.

No training, optimization, actor generation, checkpoint selection, holdout race,
or Git mutation was performed. The only Godot execution was the intent-matrix
self-test, which loads the committed validation manifest and source corpus but
runs zero episodes.

## Finding 1 repair

`tools/learning_pilot/ppo_pilot.py` now applies the section 3.5 initialization
probe gates instead of reporting an unconditional pass:

- zero nonfinite, schema, decode, refusal, or environment-error outcomes;
- exact four Surge `[1,0]` and four Switch `[0,1]` episodes, checked at reset and
  every decision;
- mean recoveries at most 2.0;
- no episode above five recoveries;
- no three-event `(course_revision, difficulty, 100 m route bin)` cluster;
- at least six of eight episodes reaching 64 decisions;
- unchanged optimizer state.

The probe consumes the bridge-owned cumulative `recovery_events` ledger exposed
by `bridge_env.py`, validates its schema and sequence, and refuses missing or
mismatched event evidence. A failed probe writes `pass:false` evidence and
returns exit code 76. Legacy raw mode remains unpinned; curriculum and probe
modes require BC actor SHA-256
`131ecf06c37fe5d0c7707188b7b15bec250b5aeda3ec4310711d82f04b826278`.
A wrong actor hash returns exit code 75 with `PPO_TRANSFER_REFUSED`.

## Finding 2 repair

### Real validation matrix

New `tools/learning_eval_lab/validate_intent_matrix.gd` and
`run_intent_matrix.sh` implement the committed
`tools/learning_pilot/m4b_validation_v2.json` matrix:

- recomputes and verifies the exact 27-row midpoint subset from the full 81-row
  validation split;
- verifies source and metadata SHA-256, manifest self-hash, row counts, ID
  ordering, and the personality selection rule;
- runs full episodes with `LearningEvalLab.run_episode`, using a real loaded
  intent-v2 actor for both Surge and Switch one-hots;
- runs matched Classic episodes for per-family and aggregate finish-time ratios;
- records per-row finish, recovery, refusal, environment-error, 300-decision,
  realized personality, initial placement, intervention, material-correction,
  emergency-replacement, clean-pass-success, and recovery-event data;
- applies midpoint and final hard gates, including recovery clusters, repeated
  midpoint gates, final 81/81 finishes, correction rate, emergency replacements,
  and 0.90 to 1.10 Classic pace ratios.

The shell runner uses a private `git archive` stage, overlays the current owned
learning files, pins Godot `4.7.2.stable.official.ed1daf0bf`, and never mutates
Git. Direct invocations take the coordinator engine lock; the production caller
passes `--no-lock` because its paused `PreparedProject` already owns that
serialization seam, avoiding a self-deadlock. Its staged evaluator overlay only
exposes bridge-owned evidence that the historical `LearningEvalLab.run_episode`
return schema did not include: recovery
rows, realized personality, initial lateral placement, material/emergency
counters, and per-decision intervention rows. Episode execution still goes
through the committed `LearningEvalLab.run_episode` function.

`run_validation.sh --intent-matrix both|midpoint|final` delegates to this runner
without changing the default held-out evaluation path.

### Production curriculum orchestration

`ppo_pilot.py` now:

- supplies a real midpoint/final validator to the checkpoint callback;
- exports every 2,048, 4,096, 6,144, and 8,192 checkpoint as an intent-v2 actor;
- invokes the matrix runner at 4,096 and 8,192 and records actor, checkpoint,
  matrix, manifest, and validation SHA-256 values;
- stops on a failed matrix and refuses completion when either validation is
  absent or fails;
- applies early, late, recovery, and immediate stop rules from completed
  curriculum episode records;
- records online stop reasons, immediate abort categories, and errors;
- marks wall-capped or stopped partial runs as unoptimized and returns nonzero;
- includes final actor and checkpoint hashes in each per-seed summary/model
  card for the separately owned selection receipt.

Legacy raw mode retains its previous transfer and completion behavior.

## Verification

Focused commands run from the repository root:

```sh
work/learning-venv/bin/python -m unittest discover -s tools/learning_pilot -p 'test_training_orchestration.py' -v
work/learning-venv/bin/python -m unittest discover -s tools/learning_pilot -p 'test_curriculum.py' -v
work/learning-venv/bin/python -m unittest discover -s tools/learning_pilot -p 'test_training_callbacks.py' -v
work/learning-venv/bin/python -m unittest discover -s tools/learning_pilot -p 'test_ppo.py' -v
work/learning-venv/bin/python -m unittest discover -s tools/learning_pilot -p 'test_styles.py' -v
work/learning-venv/bin/python -m unittest discover -s tools/learning_pilot -p 'test_pilot.py' -v
ROADSTORM_GODOT_LOCK=/tmp/roadstorm-intent-matrix-self-test.lock \
  tools/learning_eval_lab/run_intent_matrix.sh --self-test --timeout 300
work/learning-venv/bin/python -m py_compile \
  tools/learning_pilot/ppo_pilot.py tools/learning_pilot/bridge_env.py \
  tools/learning_pilot/style_env.py tools/learning_pilot/test_curriculum.py \
  tools/learning_pilot/test_training_orchestration.py
sh -n tools/learning_eval_lab/run_intent_matrix.sh
sh -n tools/learning_eval_lab/run_validation.sh
git diff --check -- tools/learning_pilot/ppo_pilot.py \
  tools/learning_pilot/bridge_env.py tools/learning_pilot/style_env.py \
  tools/learning_pilot/test_curriculum.py tools/learning_eval_lab/run_validation.sh
```

Results:

- orchestration: 13 tests passed;
- curriculum: 12 tests passed;
- callbacks: 17 tests passed;
- PPO: 6 tests passed;
- styles: 7 tests passed, one pinned-engine overlay control skipped because
  `ROADSTORM_GODOT` was unset;
- pilot: 8 tests passed;
- total: 63 tests, 62 passed and one skipped;
- intent-matrix self-test: 18 checks, zero failures, 27 midpoint rows and 81
  final rows selected;
- Python compilation, shell syntax, and diff whitespace checks passed.

The self-test used frozen source commit
`ee27a3913956ec10c00852d79ebcb8da9e89d847` and source archive SHA-256
`95d5bd7119bc1c1cc9cfaae968c28773a1405042482627c19d3c39ec83f4135d`.
The archive hash describes the committed base, not the uncommitted repair
overlay. Exact overlay hashes are below.

Additional controls:

- valid pinned BC transfer: `pass:true`, 3,268 parameters, fresh critic and
  optimizer;
- whitespace-changed BC actor: exit 75, `PPO_TRANSFER_REFUSED`, SHA-256 mismatch;
- fake failing probes refuse for excessive mean/max recoveries, route-bin
  clustering, short episodes, nonfinite failures, missing decode evidence,
  missing recovery rows, and invalid one-hots;
- callback supplier fixture exports an actor, invokes the matrix seam, and binds
  actor/checkpoint/matrix hashes without optimization;
- all four checkpoint exports and failed-matrix stopping pass without
  optimization;
- early, late, and immediate stop fixtures pass without optimization.

## SHA-256

| Path | SHA-256 |
| --- | --- |
| `tools/learning_pilot/ppo_pilot.py` | `b8d8df3a4e814d944a8d62f18a2571d9fa3bab9ba832aac1ce3ed33c4fd276c2` |
| `tools/learning_pilot/bridge_env.py` | `35b35289fe4aa300a26ad8b838ab0d77b331373de4e1fefd4357904246ff9f44` |
| `tools/learning_pilot/style_env.py` | `e29c1adf21021416040aba4c1fad1b0ec81bb9b6f0140dcb99e1b98aefc46059` |
| `tools/learning_eval_lab/validate_intent_matrix.gd` | `1df67d09518453034dc2ae300c6ac567d4de0d48820b2ba32f9fa2eddceb1824` |
| `tools/learning_eval_lab/run_intent_matrix.sh` | `cd9b6866cf718ad7a6ffdd51979b86a525f6ea5d62511d6626c105eb07c2e42d` |
| `tools/learning_eval_lab/run_validation.sh` | `f34c6847da12cae6f4ab42271878fb287b142928194483e9feb44d8fd3897acd` |
| `tools/learning_pilot/test_curriculum.py` | `5c18e2d80375b0bfdfc87ff4c3773a6e0e85fd47895e9738f25b775a4cf6bae4` |
| `tools/learning_pilot/test_training_orchestration.py` | `3bc3c210e913203ca09099e3243ef6301510cf6128d28b2ef6d9cb2a0bc92bdc` |
| `tools/learning_pilot/m4b_validation_v2.json` | `592d05d92be03a71e60d9740e59b1ef6bfe7ba5c21fc736ce9a8e40a802324f4` |
| `tools/learning_pilot/artifacts/actor.json` | `131ecf06c37fe5d0c7707188b7b15bec250b5aeda3ec4310711d82f04b826278` |

## Limits

The real 27-row and 81-row matrices were not run. No learned actor was trained,
exported from a real checkpoint, selected, or evaluated on holdout. The matrix
runner's real-episode path and the production training path therefore remain
unverified by execution, while their no-optimization controls, staged Godot
parse/import, manifest selection, and schema integration passed. Independent
helper review was attempted but did not complete: LongCat returned a provider
usage limit and the free fallback timed out.
