# Held-out learned-policy evaluation laboratory

Development-only M4B.7 runtime and full-episode evaluation. It compares the
committed PPO actor, committed BC actor and external Classic planner on the
committed held-out demonstration scenarios. It does not establish style
quality, gameplay readiness or M4B acceptance.

## Run

```sh
tools/learning_eval_lab/run_validation.sh --timeout 1200 \
  --log work/learning-eval-validation.log
```

The default evaluates every held-out episode for every policy. An explicit
representative subset is available when a full matrix is too slow:

```sh
tools/learning_eval_lab/run_validation.sh --seeds 6606 --timeout 1200
```

Use `--regressions-only` to skip full episode evaluation while retaining the
contract, arrangement/recovery regressions, safety-command execution regression
and deliberate failure probe.

The runner requires the pinned Godot `4.7.2.stable.official.ed1daf0bf`. It
creates a plain `git archive` of the current committed source, overlays
`src/learning/roadstormer_policy.gd`, `src/race/race_simulation.gd` and
`tools/learning_eval_lab/**`, extracts
to a private stage, and imports with private HOME/TMPDIR/XDG paths. It never
uses the checkout's shared `.godot` cache and never mutates Git. Normal
completion removes the stage; `KEEP_SCRATCH=1` preserves it. The runner prints
the frozen source commit and archive SHA-256.

## Runtime policy

`RoadstormerPolicy.load_from_file(path)` delegates complete actor schema,
tensor-shape, finite-float32 and tensor-checksum validation to
`RoadstormerInference`. `predict(observation)` independently validates the
committed `RaceTrainingBridge.observation()` v1 record, runs deterministic CPU
inference, decodes the bridge transport action and returns a normalized
`DriverCommand`.

The refusal contract is explicit:

- No loaded actor: returns `null`, `last_error` begins `actor_not_loaded:`.
- Malformed, inconsistent or fallback-active observation: returns `null`,
  `last_error` begins `invalid_observation:`.
- Inference or command failure: returns `null` with `inference_refused:` or
  `invalid_command:`.

There is no silent Classic or zero-command substitution. The actor cannot set
either reset flag. This is the runtime seam only; the bridge and product code
are unchanged.

## Held-out protocol

The loader verifies the evaluation file against its committed metadata digest
and validates all 8,100 records with the demonstration corpus contract. It uses
all 81 whole episodes: seeds 2202, 3303 and 6606, three families, three
difficulties and three personalities. Seed ownership is checked against the
other split manifests. Each generated initial observation must match the
corresponding committed record. The demonstrations contain 100 decisions per
episode; this is a corpus property, not an evaluation limit.

For every policy and episode, the lab reconstructs the exact committed traffic
setup and runs the real `RaceTrainingBridge` until the training participant
finishes, the bridge truncates at 36,000 ticks (600 seconds), or the simulation's
600-second safety cap terminates the race. Mechanical completion evaluation sets
`standard_deadline_seconds` to `1000000000.0`, matching the seeded mechanical
lab and effectively disabling the production 120-second finish deadline. The
safety cap remains enabled. A 3,001-decision internal invariant guard catches
nontermination without silently producing a bounded partial result. Production
finish-deadline DNF measurement is a separate protocol and is not reported by
this lab. No policy or seed is dropped when the full matrix fits the timeout.
Classic uses a fresh external planner with the scenario personality. PPO and BC
use `RoadstormerPolicy`. Opponents retain their integrated planners. One episode
per policy is repeated to check deterministic state digests.

Arrangement aligns ego and traffic station, distance, participant progress,
next-gate cursor and accepted-gate history before the first tick. Recovery
commits the recovered station through `RaceState.advance_tick()` in the same
atomic tick as the runtime reset. The lab checks coherent placement, zero
first-decision traffic recovery for seed 2202, one recovery for a genuine missed
gate, and participant/runtime progress equality after each committed tick.

A non-null Classic safety substitution (for example an emergency stop) is
executed and counted as `safety_interventions`, with its final label preserved.
It is not a refusal. Null commands and bridge step errors remain fatal. This
keeps executable planner safety behavior visible without treating it as a clean
accepted plan or discarding it.

Each decision records proposed and corrected/final command stages. Classic logs
available safety correction categories and magnitudes. Learned policies currently
emit raw controls with no downstream safety/follower seam, so their records carry
`safety_layer_available: false` and count every decision in
`uninstrumented_safety_absence_decisions`. Zero learned interventions therefore
means unavailable instrumentation, not proven safety. The old assumption that
the seed-2202 Classic fixture always produces an emergency stop is not reused
as a positive control after the observation-semantic repair.

The validation requires every evaluated episode to finish or truncate, records
the exact seeds in the summary, and checks that unfinished episodes exceed the
former 1,200-tick decision cap. Safety-cap terminations are recorded explicitly
and fail completion validation rather than being relabelled as bridge
truncations. The deadline regression builds the real scenario, verifies the
configured deadline exceeds the 600-second episode cap, and runs a normalized
speed-governed policy that finishes after 210.67 simulated seconds. Omitting the
deadline option makes that policy DNF with `standard_deadline` after 139.88
seconds. A subset is explicitly labelled with its
reason, evaluated seed list and episode count; it never substitutes for the
default all-seed run.

## Metrics

- **Completion:** participant finishes, bridge truncations, safety-cap and other
  termination reasons, errors, mean decisions, consumed ticks and consumed
  seconds. Finished and truncated counts are separate; safety-cap terminations
  remain visible instead of being counted as finishes or bridge truncations.
- **Pace:** mean final course progress, peak distance fraction, distance gained,
  tick-sampled mean speed, mean top-speed fraction, peak speed and peak
  top-speed fraction. Final course progress is the participant's lap progress
  and resets to zero at the finish line, so peak progress and distance gained
  are reported alongside it.
- **Contacts:** route-local proximity ticks, seconds, tick fraction and
  affected-episode count. This is explicitly not a Jolt collision count. The
  committed route-local simulation has no physical contact impulse or severity
  channel. Zero proximity is a measured result, not proof of no physical
  contact in Jolt.

`LEARNING_EVAL_LAB_SUMMARY` and the optional structured summary contain the
policy aggregates, per-family aggregates and every per-episode row, including
seed, family, difficulty, personality, outcome and metrics.

## Measured result

After disabling the production finish deadline, the all-seed private
plain-source runs used pinned Godot `4.7.2.stable.official.ed1daf0bf` and frozen
source `a4edff7d75d3e22a0dd0c6fed4f7a2932837a9d5` (archive SHA-256
`ee4b4a7d3e9eaf353c25ee03c44be48c9185ca9ce1bafd00e31239ecaf472a15`). Each
run covered 81 episodes per policy, 243 policy-episodes plus three deterministic
repeats. The held-out corpus SHA-256 was
`9b87baafff6b074be33e87fd890cc452a0fc757c52c547d20a57381612caa4b1`.

| Run | Primary actor | Finished | Bridge truncations | Safety-cap terminations | Errors | Refusals | Validation |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| Committed actor | PPO | 81/81 | 0 | 0 | 0 | 0 | PASS, 12/12 cases, 10,641 checks |
| Surge style | Surge PPO | 81/81 | 0 | 0 | 0 | 0 | PASS, 12/12 cases, 10,641 checks |
| Switch style | Switch PPO | 63/81 | 0 | 18 | 0 | 0 | FAIL, 11/12 cases, 19 completion checks failed |

Classic and BC finished 81/81 with zero truncations, safety-cap terminations,
errors and refusals in all three runs. Switch's 18 non-finishes all terminate as
`safety_cap`, not `standard_deadline`. The runner correctly leaves those
episodes incomplete; this is not a policy acceptance result. The prior 63/81
Switch result with 18 `standard_deadline` terminations is retained in the
evidence document as the misconfigured baseline, not as final acceptance.

The committed and Surge runs took 324 and 312 wall seconds respectively;
Switch took 554 seconds. Every run passed the deliberate failure probe with
expected exit code 74. Exact actor/model-card hashes, per-episode outcomes and
commands are recorded in
[`docs/evidence/learning-eval-deadline-fix-20261202.md`](../../docs/evidence/learning-eval-deadline-fix-20261202.md).
These are closed-loop laboratory measurements, not M4B acceptance, production
deadline-DNF measurement or style-quality results.

## Deliberate failure probe

`failure_probe.gd` first proves the valid PPO actor can load and predict. It
then changes the actor checksum to zeros and requires `actor tensor checksum
mismatch`, then changes a valid observation's feature count and requires an
`invalid_observation` refusal. It prints `pass:true` and exits 74 only when all
expected refusals occur. Any other result fails the runner.

## M4B v2 intent validation matrix

`run_intent_matrix.sh` stages `git archive <--source-commit>`, overlays this
directory plus the listed policy, intent, planner, simulation and bridge files,
and records every overlay path whose bytes differ from that commit in
`source_overlay_dirty` (`source_tree_clean` is true only when none differ).
`learning_eval_lab.gd` is the production episode runner; no patched copy is
generated. Real matrices require `--source-commit SHA`.

```sh
tools/learning_eval_lab/run_intent_matrix.sh --intent-actor ACTOR.json \
  --source-commit SHA --matrix midpoint --output midpoint.json
tools/learning_eval_lab/run_intent_matrix.sh --intent-actor ACTOR.json \
  --source-commit SHA --matrix final --output final.json --classic-out classic.json
tools/learning_eval_lab/run_intent_matrix.sh --intent-actor ACTOR.json \
  --source-commit SHA --matrix final --output final.json \
  --classic-reference classic.json --classic-reference-sha256 HEX
```

- A midpoint matrix runs no Classic rows and refuses Classic flags. A final
  matrix needs exactly one of `--classic-out` (run the 81 Classic rows once and
  write them) or `--classic-reference` plus its SHA-256. A reference is reused
  only when its bytes, schema, validation manifest/source/metadata hashes,
  engine version, code identity (`CLASSIC_IDENTITY_PATHS`) and exact 81-row
  order all match, and every row applied its scenario personality.
- Every matrix row applies the scenario personality to all simulation
  opponents (`PersonalityMode.APPLY_SCENARIO`). The realized value is the
  integer `ClassicPlanner.Personality`; the gate compares it, type-checked,
  with the manifest name's index.
- `style_inputs` per row is read back from the observation features 60/61 the
  actor received, not copied from the request.
- Clean passes come from the bridge's v2 detector: each newly paid pass key is
  one success, cross-checked against the per-decision `clean_pass` reward
  (0.5 per pass). Opportunities are distinct `(opponent, ego lap)` encounters
  with the opponent 0-25 m ahead on any simulated tick, plus every paid pass.
  Per style: `clean_pass_successes`, `clean_pass_opportunities`,
  `clean_pass_rate` (0.0 with no opportunities) and `clean_pass_success`
  (equal to the rate). The former zero-recovery-finish proxy is now named
  `zero_recovery_finish` / `zero_recovery_finishes`.
- Top-level accounting: `wall_seconds` (measured inside Godot),
  `rows_executed`, `classic_rows_executed`, `learned_rows_executed`, `matrix`,
  `actor_sha256`, `source_commit`, `classic_source`.
- Runner exit codes: 0 passing matrix, 1 completed failing matrix, 2 usage or
  setup refusal before Godot, 3 refused, timed-out or otherwise incomplete run.

`--self-test` runs no episode. `--personality-probe --intent-actor ACTOR` runs
three real validation episodes (one per personality) through the same
`run_episode`, `_matrix_row` and row gates and requires only the identity and
counter gates; outcome gates are reported for a fixture actor, not required.

## Prerequisite-2 re-baseline

`run_rebaseline.sh --output-dir DIR` evaluates the committed v1 Surge and
Switch actors over the 81 held-out episodes (162 rows, raw-control v1 path,
historical default opponent personality, no optimization) and recomputes every
recorded actor output with `pilot.numpy_inference`. It writes
`rebaseline-summary.json`, `parity-samples.jsonl`, `parity.json` and
`provenance.txt`. The default 600-second timeout is the plan's 10-minute cap.
