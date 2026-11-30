# Classic demonstration laboratory

Offline, bounded capture of original Classic teacher transitions. The generator
uses `tools/learning_bridge_lab/learning_bridge_fixture.gd`, the committed
`RaceTrainingBridge`, and `src/race/classic_planner.gd`. It does not install or
import a learning framework, use a network, or call a paid service. It does not
modify product code or recipes.

## Run

```sh
tools/demonstration_lab/run_validation.sh
tools/demonstration_lab/run_validation.sh --timeout 120 --log /tmp/demonstration.log
```

The runner requires the pinned Godot `4.7.2.stable.official.ed1daf0bf`, POSIX
shell, tar, timeout, shasum and awk. It creates a private plain source tar,
extracts it to a private stage, excludes `.git`, `.godot`, `work` and `build`,
overlays the two owned tool directories, imports with private HOME/TMPDIR/XDG
paths, and never uses the checkout's shared Godot cache. The source archive hash
and exact engine version are printed. Normal completion deletes the stage;
`KEEP_SCRATCH=1` preserves it.

## Corpus

`classic_demonstrations.jsonl` is UTF-8 JSON Lines, one transition per line.
`schema.json` describes schema `roadstorm.demonstrations.classic.v1`;
`classic_demonstrations.jsonl.meta.json` records counts, SHA-256, byte length,
coverage, decisions and engine metadata. Every transition contains scenario
seed, difficulty, personality, pre-action tick, zero-based episode step, the
full committed 64-feature observation, four-value bridge action, scalar reward,
reward details, next observation, terminal flags, teacher decision/refusal and
teacher revision.

The action is the bridge's continuous Box encoding: steer is bipolar, while
throttle, brake and handbrake are bipolar transport values mapped by the bridge
to `[0,1]`. “Legal” here means a finite four-value action accepted by the
committed bridge. It does not certify contact legality, balanced coverage,
representative behavior, or training readiness. No rows are selected by reward
or outcome.

The teacher consumes the bridge observation through
`ClassicPlanner.ClassicObservation.from_record`, using raw road width and the
committed `road_width / 2` convention. Its command is stepped through the
bridge. The seven opponent cars and the trainable car's integrated planner still
run inside `RaceSimulation`; the external teacher planner has its own history.
This is not the integrated M4.3 demonstration path.

Committed capture: 27 scenarios, 120 decisions each, 3,240 transitions. Seeds
are 1101, 2202 and 3303. Every seed crosses rookie/racer/expert with
cautious/balanced/assertive: 120 transitions per scenario and 360 per
difficulty/personality pair. Actual decisions are 3,171 `follow_line` and 69
`recover`; no overtake, defend, or follow-leader decisions occur. No episode
finishes or truncates within the cap. This coverage is deliberately reported as
narrow, not balanced.

Each episode is one lap of the committed Riviera 1,000 m learning-bridge slice
with eight starter cars, zero countdown, a 36,000 logical-tick cap and 600 s
safety cap. The bridge decision consumes 12 logical 60 Hz ticks. The observation
inherits the bridge's unavailable yaw-rate, grade, bank and command-history
zeros. Its reward is the M4B.2 spike recipe, not a ratified M4B reward.

## Checks

The validator reports four cases and 13,064 checks for the committed corpus:
manifest/engine (9), every record contract (3,241 including nonempty),
coverage/temporal links (9,693), and byte-equivalent JSON replay of the first
scenario (121). The runner also regenerates the whole corpus and requires its
SHA-256 to equal the committed file. The deliberate failure probe incorrectly
expects 11 consumed ticks, prints `pass:false` against the actual 12, and must
exit 73; any other result fails the runner.

## Scaling toward 20,000

The generator's per-scenario cap is 1..1000 decisions:

```sh
# In a private scratch checkout, after reviewing the coverage plan:
godot --headless --fixed-fps 60 --path . \
  --script res://tools/demonstration_lab/generate_corpus.gd --steps 750
```

27 x 750 = 20,250 transitions if no episode ends early. This is a count-scaling
example, not a claim that the result is balanced or accepted. Before accepted
M4B slice data, expand the seed/scenario matrix, reserve separate validation and
evaluation scenarios, add narrow/wide/two-car/multi-car curriculum situations,
verify actual decision and outcome coverage, ratify observation/reward choices,
and split disjoint train/validation/evaluation manifests. Do not reuse the three
committed seeds as final holdouts after tuning. Any changed generator or source
requires regeneration and a new hash. The committed 3,240-row corpus remains
below the at-least-20,000 requirement.

## Scope

Behavioral cloning, PPO, export, GDScript inference parity, Surge/Switch learned
styles, Jolt collision fidelity and M4B acceptance are separate work. See
`docs/evidence/learning-toolchain-20261201.md` for OI-06 closure conditions and
the development-only toolchain inventory.
