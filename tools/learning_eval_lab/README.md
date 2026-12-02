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
finishes or the bridge truncates at 36,000 ticks (600 seconds). The simulation's
600-second safety cap remains enabled. A 3,001-decision internal invariant
guard catches nontermination without silently producing a bounded partial
result. No policy or seed is dropped when the full matrix fits the timeout.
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

The validation requires every evaluated episode to finish or truncate, records
the exact seeds in the summary, and checks that unfinished episodes exceed the
former 1,200-tick decision cap. A subset is explicitly labelled with its
reason, evaluated seed list and episode count; it never substitutes for the
default all-seed run.

## Metrics

- **Completion:** participant finishes, bridge truncations, errors, termination
  reasons, mean decisions, consumed ticks and consumed seconds. Finished and
  truncated counts are separate and must account for every episode.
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

After the arrangement and recovery repairs, the all-seed private plain-source
run on pinned Godot `4.7.2.stable.official.ed1daf0bf` completed 11/11 cases and
10,142/10,142 checks with zero failed checks. Evaluation took 355 wall seconds
and covered 81 episodes per policy, 243 policy-episodes plus three deterministic
repeats. The deliberate probe passed with expected exit code 74. The prior
all-zero proximity table came from corrupt traffic placement and is superseded.

| Policy | Finished | Truncated | Mean decisions | Mean ticks | Mean final course progress | Mean peak distance fraction | Mean distance gained (m) | Mean speed (m/s) | Mean top-speed fraction | Proximity ticks |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Classic | 81/81 | 0 | 116.321 | 1,394.975 | 0.000338 | 1.000338 | 820.338 | 38.1215 | 0.762430 | 18,561 |
| PPO | 81/81 | 0 | 165.889 | 1,986.444 | 0.000309 | 1.000309 | 820.309 | 28.0376 | 0.560752 | 13,827 |
| BC | 81/81 | 0 | 162.333 | 1,942.370 | 0.000360 | 1.000360 | 820.360 | 29.7133 | 0.594266 | 5,916 |

Each family contributed 27 episodes per policy and all finished. Peak distance
fraction slightly exceeds one because distance includes the finish-crossing
overshoot; distance gained starts at each scenario's arranged station. Final
progress is near zero because crossing the finish resets the participant's lap
progress.
All episodes had zero errors and zero refusals. Classic used explicit safety
substitutions in 19 episodes (0.271605 mean substitutions per episode); PPO and BC
had none. Route-local proximity affected 81 Classic, 81 PPO and 63 BC episodes.
PPO took longer and had lower mean speed/top-speed fraction than Classic and BC.
The validation log contains exact floating-point values and the complete
per-family and per-episode breakdown.

The PPO artifact is the committed historical pilot actor and predates the
scaled corpus and bridge observation fix. BC excludes the held-out seeds by
its training split, but both actors remain development artifacts with narrow
teacher-decision coverage. This comparison is a closed-loop laboratory
measurement, not an M4B acceptance or style-quality result.

## Deliberate failure probe

`failure_probe.gd` first proves the valid PPO actor can load and predict. It
then changes the actor checksum to zeros and requires `actor tensor checksum
mismatch`, then changes a valid observation's feature count and requires an
`invalid_observation` refusal. It prints `pass:true` and exits 74 only when all
expected refusals occur. Any other result fails the runner.
