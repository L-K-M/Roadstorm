# Classic demonstration laboratory

Offline, bounded capture of original Classic teacher transitions. The generator
uses `tools/learning_bridge_lab/learning_bridge_fixture.gd`, the committed
`RaceTrainingBridge`, and `src/race/classic_planner.gd`. It does not install or
import a learning framework, use a network, or call a paid service. It does not
modify product code or recipes.

## Run

```sh
tools/demonstration_lab/run_validation.sh
tools/demonstration_lab/run_validation.sh --timeout 900 --log /tmp/demonstration.log
```

The runner requires the pinned Godot `4.7.2.stable.official.ed1daf0bf`, POSIX
shell, tar, timeout, shasum and awk. It creates a private plain source tar,
extracts it to a private stage, excludes `.git`, `.godot`, `work` and `build`,
overlays the owned tool directory, imports with private HOME/TMPDIR/XDG paths,
and never uses the checkout's shared Godot cache. The source archive hash and
exact engine version are printed. Normal completion deletes the stage;
`KEEP_SCRATCH=1` preserves it.

## Corpus and schema

`classic_demonstrations.jsonl` is UTF-8 JSON Lines, one transition per line.
`schema.json` describes schema `roadstorm.demonstrations.classic.v1`;
`classic_demonstrations.jsonl.meta.json` records counts, SHA-256, byte length,
coverage, decisions, split assignments and engine metadata. The schema remains
v1 so the committed BC/PPO pilots can load it.

Every transition contains scenario seed, whole-scenario group ID, family,
difficulty, personality, pre-action tick, zero-based episode step, the full
committed 64-feature observation, four-value bridge action, scalar reward,
reward details, next observation, terminal flags, teacher decision/refusal and
teacher revision. The action is the bridge's continuous Box encoding: steer is
bipolar, while throttle, brake and handbrake are bipolar transport values mapped
by the bridge to `[0,1]`.

The teacher consumes a fresh `bridge.observation()` through
`ClassicPlanner.ClassicObservation.from_record`, using raw road width and the
committed `road_width / 2` convention. Its command is stepped through the
bridge. The seven opponent cars and the trainable car's integrated planner still
run inside `RaceSimulation`; the external teacher planner has its own history.
This is not the integrated M4.3 demonstration path.

The generator arranges deterministic traffic after `reset()`, refreshes the
tick-zero traffic snapshot once, and then reads `observation()` afresh. It never
uses the observation cached by `reset()` before those placements. `step()` records
traffic on every subsequent committed tick. At least two neighbors are kept in
range to avoid exposing the bridge's known 100 m road-sample/neighbor overlap in
absent slots; no observation is rewritten to hide it.

## Current committed artifact

The generated corpus has 32,400 transitions in 324 scenarios and 36 whole
`seed/family` groups, with 100 decisions per scenario. Its SHA-256 is
`c9356826a043b870a10cbbd5dd07e31ef3204027ec4b8cd448bea160afb63dfc`.
Each difficulty/personality pair has 3,600 transitions.

The train, validation and evaluation files each contain 10,800 transitions and
12 whole groups. Every group belongs to exactly one split. Seeds are ranked by
SHA-256 and assigned round-robin; families rotate across splits to retain family
coverage. The metadata records group ranks, assignments, counts, byte lengths
and file hashes. The validator requires exact partitioning and no group overlap.
See `docs/evidence/learning-corpus-20261201.md` for provenance, split hashes and
coverage limitations.

## Checks

The validator covers manifest/engine identity, every record's schema and feature
legality, minimum count, exact balanced coverage, temporal links, scenario-family
opportunities, disjoint whole-group split manifests and deterministic replay of
the first scenario. Negative mutations cover schema, feature range, action
range, neighbor masks, absent-neighbor features, temporal linkage, planner
decision and scenario identity.

The runner regenerates the corpus and requires byte-identical output before
validation. Replay comparison uses a tight binary64 round-trip tolerance because
JSON parsing changes integers to floats and serialization can change the last
digit; the whole-file regeneration hash independently requires exact bytes. Its
separate deliberate failure probe incorrectly expects 11 consumed ticks, prints
`pass:false` against the actual 12, and must exit 73; any other result fails the
runner. An empty corpus is a validation failure, not a zero-check pass.

## Scope

Behavioral cloning, PPO, export, GDScript inference parity, Surge/Switch learned
styles, Jolt collision fidelity and M4B acceptance are separate work. The corpus
passes this mechanical laboratory validation but does not establish learning
quality, gameplay readiness or release readiness.
