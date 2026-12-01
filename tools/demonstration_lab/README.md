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
range to exercise occupied-slot features. The bridge's 100 m road-sample/neighbor
overlap was fixed in commit `e0d0095`; absent slots now carry zero features
under the shared contract. No observation is rewritten to hide layout errors.

## Current committed artifact

The generated corpus has 24,300 transitions in 243 scenarios and 27 whole
`seed/family` groups, with 100 decisions per scenario. The nine-seed matrix
keeps the file below GitHub's 100 MB per-file limit while exceeding the
20,000-transition minimum. Its SHA-256 is recorded in the adjacent metadata.
Each difficulty/personality pair has 2,700 transitions.

The train, validation and evaluation files each contain 8,100 transitions and
nine whole `seed/family` groups, covering three distinct seeds and all three
families. Seeds are ranked by SHA-256 and assigned round-robin to one split
only; no seed or seed/family group is divided. Each split has 1,000 transitions
per difficulty/personality pair and 900 per family. The metadata records group
ranks, assignments, counts, byte lengths and file hashes. The validator requires
exact partitioning, seed-set disjointness and no group overlap.
See `docs/evidence/learning-corpus-20261201.md` for provenance, split hashes and
coverage limitations.

## Checks

The validator covers manifest/engine identity, every record's schema and feature
legality, minimum count, exact balanced coverage, temporal links, scenario-family
opportunities, seed-disjoint whole-group split manifests and deterministic replay
of the first scenario. Negative mutations cover schema, feature range, action
range, neighbor masks, absent-neighbor features, temporal linkage, planner
decision, scenario identity and omission of either required scenario identity
field.

The runner regenerates the corpus in its private stage and validates the fresh
artifact against its fresh metadata digest. It deliberately does not compare
against the tracked historical JSONL, which may be the older 3,240-row corpus in
a clean candidate. The validator also rejects any generated corpus at or above
100,000,000 bytes and any seed matrix that cannot divide evenly across splits. This is the clean-candidate regression: generation and
validation must succeed without a pre-existing scaled artifact. Replay
comparison uses a tight binary64 round-trip tolerance because JSON parsing
changes integers to floats and serialization can change the last digit. Its
separate deliberate failure probe incorrectly expects 11 consumed ticks, prints
`pass:false` against the actual 12, and must exit 73; any other result fails the
runner. An empty corpus is a validation failure, not a zero-check pass.

## Scope

Behavioral cloning, PPO, export, GDScript inference parity, Surge/Switch learned
styles, Jolt collision fidelity and M4B acceptance are separate work. The corpus
passes this mechanical laboratory validation but does not establish learning
quality, gameplay readiness or release readiness.
