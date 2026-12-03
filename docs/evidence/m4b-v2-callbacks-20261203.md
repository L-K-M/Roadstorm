# M4B v2 T4 callbacks and checkpoint selection

Date: 2026-12-03. Scope: `docs/evidence/m4b-experiment-plan-v2-20261203.md`
sections 9 and 12, task T4. This is a training-side implementation record, not
training, gameplay, holdout, or release evidence. No training, optimization,
holdout evaluation, or Git mutation was performed for T4.

## Implementation

`tools/learning_pilot/training_callbacks.py` owns the pure rules and callback.
`ppo_pilot.py` imports `CheckpointValidationCallback` for curriculum mode and
adds the callback source hash to run provenance. Its legacy raw mode, fixed
style mode, initialization probe, actor transfer, and export path remain in
place. The callback tests use a tiny in-memory policy and never call `learn`.

### Checkpoint writes

The production callback defaults to exactly 2,048, 4,096, 6,144, and 8,192
decisions. Each destination is `checkpoint-<decisions>.pt`. A visited boundary
is written once. If an integrator supplies a count beyond an unsaved boundary,
the callback refuses before writing instead of mislabeling a later policy state
as an earlier checkpoint. Production SB3 callbacks observe sequential counts,
so normal runs hit each boundary exactly.

Serialization completes in memory first. `atomic_write` creates a unique
same-directory temporary file, writes and flushes it, fsyncs it, and uses
`os.replace`. Any serialization/write/fsync/replace failure removes the
temporary file and preserves an existing destination. The returned SHA-256 is
computed from the complete destination bytes. There is no visible partial
destination file. This provides atomic replacement, not a claim of power-loss
durability of the containing directory.

Configurable ordered positive boundaries remain available for small existing
no-optimization tests. Only the default v2 boundaries enforce the validation
row schema and attach a validation-result SHA-256.

### Validation seams

At 4,096 the optional `validate(count, path)` supplier must return both styles
with exactly 27 rows each. At 8,192 it must return both styles with exactly 81
rows each. The callback copies supplied JSON, rejects nonfinite JSON values,
and records the result and its SHA-256. It never calls an evaluator or infers
missing validation. An absent supplier defers the seam; checkpoint selection
refuses incomplete validation. A malformed supplied seam is an error, not a
passing result.

Each row carries `family`, `difficulty`, `valid_finish`, and `recoveries`.
Final rows additionally carry `safety_cap`, `refusal`, `environment_error`, and
`over_300`. Rows with recoveries preserve `recovery_events`; midpoint rows
also carry `recovery_gates`, one gate identifier per recovery in that episode.
Events preserve `episode_id`, `participant_id`, `recovery_count`, `tick`,
`lap_index`, `station_m`, `route_bin`, `course_revision`, and `difficulty`.
The cluster key is `(course_revision, difficulty, floor(station_m / 100))`.

Final per-style records additionally carry `emergency_replacements`,
`material_proposals`, `material_corrections`, and
`matched_classic_finish_ratios` with `slower_lead`, `faster_pursuer`,
`off_line_recovery`, and `aggregate`. A zero proposal denominator is refused
as unmeasurable rather than treated as a zero correction rate. The record must
include every family/difficulty group with 27 valid finishes; extra or missing
groups cannot satisfy the gate.

### Stop rules

All comparisons are strict where section 9 says "more than" or "exceeds":

- `immediate_abort`: seed leakage, manifest mismatch, schema revision mismatch,
  reward revision mismatch, unknown reward component, nonfinite observation,
  nonfinite reward, worker failure, and export parity >1e-4. Parity exactly
  1e-4 does not fire; nonfinite parity is invalid input.
- `early_stop`: with at least 20 completed A/B episodes, strictly more than 50%
  over 300 decisions. Before 20, no fraction-only abort.
- `late_stop`: with at least 10 completed C/D episodes, strictly more than 10%
  over 300 decisions or strictly fewer than 90% valid participant finishes.
  Before 10, neither fraction-only rule fires.
- `recovery_stop`: any episode >10 recoveries; late mean >3.0 only with at least
  10 late episodes. A mean of exactly 3.0 does not fire.
- `episode_stop`: combines immediate and per-episode recovery rules. Batch
  callers combine it with `early_stop`/`late_stop` and `recovery_stop(late=True)`.
- `training_stop`: 8,192 decisions or 1,200 seconds by default. A wall-capped
  partial rollout remains unoptimized, not a completed learning sample.
- `midpoint_stop`: per style, mean >1.0, any episode >3, any three-event route
  bin cluster, any safety cap, or at least two recoveries at the same gate.
  It refuses rows that do not supply exactly 27 per style or recovery-gate
  counts inconsistent with recoveries.

These functions return reason lists without mutating records. The PPO run is
not started by this task, and no stop reason is claimed to have fired in a real
training run.

### Validation-only checkpoint selection

`select_checkpoint` accepts `{seed, validation}` records. It applies midpoint and
final hard gates first, including all final per-style finish, termination,
recovery, cluster, correction, emergency-replacement, and Classic pace gates.
Among passing seeds it orders by:

1. lower combined-style mean recoveries;
2. higher clean-pass success (valid finish, no safety/refusal/environment/300
   excess, zero recoveries);
3. lower mean per-style material correction rate;
4. lower training seed.

The returned receipt contains `selected_seed`, `selected_validation`,
`selection_basis: validation_only`, `validation_sha256`, per-seed hard-gate
results, and all supplied seed records in canonical seed order. The provenance
hash covers only seeds and validation records; training telemetry is excluded.
No candidate passing hard gates raises an explicit error. No holdout data is
accepted or opened.

## Verification

Commands run from the repository root with the committed learning virtualenv:

```sh
work/learning-venv/bin/python -m unittest discover -s tools/learning_pilot -p 'test_training_callbacks.py' -v
work/learning-venv/bin/python -m unittest discover -s tools/learning_pilot -p 'test_ppo.py' -v
work/learning-venv/bin/python -m unittest discover -s tools/learning_pilot -p 'test_curriculum.py' -v
work/learning-venv/bin/python -m unittest discover -s tools/learning_pilot -p 'test_styles.py' -v
work/learning-venv/bin/python -m unittest discover -s tools/learning_pilot -p 'test_pilot.py' -v
work/learning-venv/bin/python -m py_compile tools/learning_pilot/training_callbacks.py tools/learning_pilot/test_training_callbacks.py tools/learning_pilot/ppo_pilot.py
git diff --check -- tools/learning_pilot/ppo_pilot.py
```

Results: T4 14 tests passed; PPO 6 passed; curriculum 10 passed; styles 7 passed
with one pinned-engine overlay control skipped because `ROADSTORM_GODOT` was
unset; pilot 8 passed. The focused PPO suite includes the deliberate transfer
failure probe and a 10,000-observation NumPy parity check, without optimization.
The existing initialization-probe test confirms eight resets, 512 decisions,
and unchanged optimizer state.

Final SHA-256 values are recorded in the companion T4 report. The coordinator
also changed skipped-boundary handling to refuse rather than save a later state
under an earlier label; the regression and all 14 T4 tests pass. `git diff --check`
covers the tracked owned path; the new files were also checked for trailing
whitespace. CI, real validation suppliers, actual checkpoint loading through an
evaluator, and live stop-rule execution remain unverified because this task does
not train or open validation/holdout scenarios.
