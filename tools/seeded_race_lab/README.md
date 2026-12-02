# Seeded race laboratory (M4.5 worker slice)

Runs a bounded deterministic matrix on the committed Riviera Run frame table,
with the three committed starter recipes distributed across eight cars. It
uses `RaceSimulation`, `ClassicPlanner`, `RaceState`, `RaceRules` and
`ArcadeMotor` through the planner follower seam. Each seed deterministically
permutates the eight participant grid assignments, so different seeds change
the initial scenario as well as the replay digest. Curvature is interpolated
from neighbouring progress headings and observed 50 m ahead of each car.

```sh
tools/seeded_race_lab/run_validation.sh --seeds 10
```

The runner exports a private plain `git archive` of current `HEAD`, overlays
only the two owned paths, checks the pinned Godot build, imports privately,
runs the validator and requires the deliberate failure probe to exit 3 with
one failed check. No live `.godot` cache or Git state is changed.

`--timeout SECONDS` sets a positive integer wall-clock bound for every engine
stage: version, import, validator and deliberate failure probe. It defaults to
600. The outer `timeout -k 5` uses that value and retains its five-second kill
grace; `/usr/bin/lockf -k -w -t` uses the same value while waiting for the
standard shared engine lock. Stages remain serialized and each releases the
lock before the next begins. A nonzero timeout exit is a failed/incomplete run,
not evidence of deadlock, a pass, or an M4 acceptance result. The timeout does
not change the simulation's 6000-tick, 100-second safety, or 1e9-second standard
finish deadlines.

Focused runner regression test (fake engine, isolated lock, no real Godot run):

```sh
python3 tools/seeded_race_lab/test_runner.py -v
```

The test records the fake engine's argv and timeout/lock ancestors for all four
stages, checks the default 600-second and explicit 37-second values, rejects
invalid values before staging, and kills a bounded sleeping validator to prove
timeout failure without running the probe. It checks the default ten-seed
argument and probe gate; it does not replace the real ten-seed simulation run.

M4 acceptance-size command (not claimed by this slice):

```sh
tools/seeded_race_lab/run_validation.sh --seeds 100 --timeout 1800
```

Use `--stage-root`, `--log` and `--keep-scratch` to preserve private evidence.
The original ten-minute default had already expired before a 100-seed validator
summary could be emitted; a longer wall-clock bound is not a lowered acceptance
threshold. See `docs/evidence/m45-post-recovery-matrix-20261202.md` for the
post-recovery run and its limits.

That runs 300 races / 2400 car starts, one lap each. Output reports completed
races, deadlocks (bounded runs that did not reach `RaceState.FINISHED`), races
with DNFs, finishers and a finish-rate of finishers divided by car starts. A
deadlock is not proof of an infinite wait. The matrix fails unless every
difficulty has all races completed, zero deadlocks, at least one finisher and
at least 99% of AI entries finishing. Standard finish deadlines are pushed to
1e9 seconds for this mechanical batch; the 6000-tick cap and 100-second safety
cap still bound it. These thresholds are mechanical checks, not M4.5
acceptance.

The validator covers exact and interpolated curvature, 20/50/100 m lookahead,
seeded initial scenarios and real output differences, and atomic refusal of a
malformed override after several valid logical ticks. Synthetic zero-completion,
zero-finisher, empty-batch and sub-99% rows prove the mechanical gate cannot pass
those cases. Deliberate-failure and boundary controls are part of the lab.

## Model and limitations

`ArcadeMotor` advances a route-local `CarState`; its displacement advances
station and lateral offset. This is a deterministic kinematic approximation,
not physical body integration. Proximity pairs are telemetry only: there are
no collision impulses, forces, Jolt contacts or paired-vehicle fidelity.
Recovery uses the previous accepted gate when `RaceRules` requests a reset or
reports stuck. Rules are evaluated against the pre-commit authoritative race
progress, so ordered gate acceptance remains `RaceState`'s responsibility.

`RaceSimulation.run()` validates every supplied override before beginning the
countdown. Invalid tick keys, participant IDs, shapes, fields or nonfinite
command values leave the race state, car state and telemetry untouched.

The diagnostic capture contains recipe identities and the initial grid. Godot
objects are not JSON-serialized: replay retains the same committed `Progress`
and resolved `MotorTuning` objects beside the capture and verifies the capture
before rerunning. Production replay serialization is not implemented.

The lab does not claim M4.5 acceptance. The post-recovery 100-seed mechanical
result is recorded in `docs/evidence/m45-post-recovery-matrix-20261202.md`;
paired vehicle contacts and production replay tooling remain separate work.
