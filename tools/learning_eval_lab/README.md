# Held-out learned-policy evaluation laboratory

Development-only M4B.5 runtime and evaluation work. It compares the committed
PPO actor, committed BC actor and external Classic planner on the committed
held-out demonstration scenarios. It does not establish style quality, gameplay
readiness or M4B acceptance.

## Run

```sh
tools/learning_eval_lab/run_validation.sh --timeout 1200 \
  --log work/learning-eval-validation.log
```

The runner requires the pinned Godot
`4.7.2.stable.official.ed1daf0bf`. It creates a plain `git archive` of the
current committed source, overlays only `src/learning/roadstormer_policy.gd` and
`tools/learning_eval_lab/**`, extracts to a private stage, and imports with
private HOME/TMPDIR/XDG paths. It never uses the checkout's shared `.godot`
cache and never mutates Git. Normal completion removes the stage;
`KEEP_SCRATCH=1` preserves it. The runner prints the frozen source commit and
archive SHA-256.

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
difficulties and three personalities, with 100 decisions per episode. Seed
ownership is checked against the other split manifests. Each generated initial
observation must match the corresponding committed record.

For every policy and episode, the lab reconstructs the exact committed traffic
setup and runs the real `RaceTrainingBridge` for up to 100 twelve-tick decisions.
Classic uses a fresh external planner with the scenario personality. PPO and BC
use `RoadstormerPolicy`. Opponents retain their integrated planners. One episode
per policy is repeated to check deterministic state digests.

Metrics are participant completion, final course-progress fraction, distance
gained, mean speed and top-speed fraction, recovery count, and route-local
proximity ticks/seconds/fraction. The committed route-local simulation has no
physical contact impulse or severity channel, so proximity is not reported as a
collision count. Zero proximity is a measured result, not proof of no physical
contact in Jolt.

## Measured result

The validated run completed 8/8 cases and 1,446/1,446 checks with zero failed
checks. The deliberate probe passed with the expected exit code 74: a corrupt
actor checksum and an invalid observation were both refused.

| Policy | Participant finishes | Mean final course progress | Mean distance gained (m) | Mean speed (m/s) | Mean top-speed fraction | Proximity ticks |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Classic | 0/81 | 0.918531 | 738.531 | 39.2534 | 0.785068 | 0 |
| PPO | 0/81 | 0.741029 | 561.029 | 30.7913 | 0.615826 | 0 |
| BC | 0/81 | 0.907306 | 727.306 | 38.6569 | 0.773138 | 0 |

All policies used 100 decisions and 1,200 ticks in every episode. None finished
within this bounded 20-second episode, so completion rates do not rank the
policies. PPO had 54 total recoveries across 81 episodes; Classic and BC had
zero. Full aggregate, per-family and per-episode measurements are emitted in
`LEARNING_EVAL_LAB_SUMMARY` and the optional structured summary.

The PPO artifact is the committed historical pilot actor and predates the
scaled corpus and bridge observation fix. BC excludes the held-out seeds by its
training split, but both actors remain development artifacts with narrow
teacher-decision coverage. This comparison is a bounded closed-loop laboratory
measurement, not an M4B acceptance or style-quality result.

## Deliberate failure probe

`failure_probe.gd` first proves the valid PPO actor can load and predict. It then
changes the actor checksum to zeros and requires `actor tensor checksum
mismatch`, then changes a valid observation's feature count and requires an
`invalid_observation` refusal. It prints `pass:true` and exits 74 only when all
expected refusals occur. Any other result fails the runner.
