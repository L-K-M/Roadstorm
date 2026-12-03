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

## Full closed-loop mode

`--route full` dispatches to `run_full_loop.sh`. The default slice fixture and
its validator are unchanged. Full mode constructs Riviera through the same
RoadSource -> 8 m RoadSampler -> closed RoadFrames -> CourseProgress path as
RaceWorld, with gates at 0, 80, 160 ... and the explicit closing seam gate. It
never slices the route or fabricates a results row. Each field has eight AI
entries using the three starters. `cautious`, `balanced`, `assertive` rotate
by requested seat and seed before RaceSimulation's seeded grid permutation.

Small six-race smoke (one seed, three difficulties, two passes):

```sh
tools/seeded_race_lab/run_validation.sh --route full \
  --source-sha a191371 \
  --simulation work/agents/continuation-20261203/j10-final/project/src/race/race_simulation.gd \
  --seeds 1 --seed-start 1000 --mode both --timeout 600 \
  --output work/agents/continuation-20261203/j18/run1/matrix.json \
  --log work/agents/continuation-20261203/j18/run1/matrix.log
```

Coordinator acceptance command on the integrated revision (600 races total):

```sh
tools/seeded_race_lab/run_validation.sh --route full \
  --source-sha INTEGRATED_SHA --simulation src/race/race_simulation.gd \
  --seeds 100 --seed-start 1000 --mode both --timeout 7200 \
  --output work/agents/j18-full/matrix.json \
  --log work/agents/j18-full/matrix.log
```

`--seeds N --seed-start S` selects exactly N independent, nonoverlapping seed
values S through S+N-1 for every difficulty. Split a large batch into adjacent
ranges and combine their JSON records; never overlap ranges when aggregating.
`--mode mechanical` runs only deadline-disabled races. `--mode deadline` first
runs an unrecorded reference field, then the 45-second pass. `both` records the
reference field and the deadline field, so its six races per seed are all
reproducible. Every seed emits `FULL_LOOP_SEED` and remains in the final JSON;
per-race digests, entries, grids, personalities, gate histograms, resets by
car, proximity counts and wrong-way counts are retained.

The mechanical gate requires 100 or more seeds in `both` mode, zero bounded
non-completions, at least one finisher per difficulty, at least 99% finishes,
mean resets below 0.1 per entry, and no gate above 2% of entries. A bounded
non-completion is reported as a deadlock for the gate, not proof of an
infinite wait. Hotspots are attributed from pre-commit RaceRules progress,
not the post-commit next-gate index.

The deadline pass uses RaceState's standard policy: 45 seconds starts at the
first finisher. The safety cap is a distinct `max(600, 3 x reference)` limit,
where reference is the fastest full-loop lab-driver winner across the three
difficulties for that seed. `cap_pass` requires no safety-cap DNF or bounded
non-completion. `standard_pass` additionally requires zero 45-second deadline
DNFs. The overall `acceptance_pass` requires the mechanical and cap gates;
standard deadline DNFs are reported separately as required by PLAN M4. A
sub-100-seed run can only emit `smoke_pass`, never acceptance.

The runner requires the pinned Godot version, uses a private plain
`git archive --source-sha` with only the named RaceSimulation overlay and this
lab, isolates HOME/TMP/XDG and `.godot`, bounds every engine stage with both
`timeout` and `lockf`, writes an input-hash receipt, and requires the deliberate
full-loop probe to exit 3. It performs no Git mutations, clones or worktrees.

See `docs/evidence/m45-full-loop-matrix-20261203.md` for the measured smoke and
its failing design gate. This remains a route-local kinematic matrix:
proximity pairs are telemetry only, with no collision impulses, Jolt contacts,
paired-vehicle fidelity, driving-experience approval or release-readiness claim.
