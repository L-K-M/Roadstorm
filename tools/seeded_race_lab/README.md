# Seeded race laboratory (M4.5 worker slice)

Runs a bounded deterministic matrix on the committed Riviera Run frame table,
with the three committed starter recipes distributed across eight cars. It
uses `RaceSimulation`, `ClassicPlanner`, `RaceState`, `RaceRules`,
`ArcadeMotor` and `CalibrationDriver` through the planner follower seam.

```sh
tools/seeded_race_lab/run_validation.sh --seeds 10
```

The runner exports a private plain `git archive` of current `HEAD`, overlays
only the two owned paths, checks the pinned Godot build, imports privately,
runs the validator and requires the deliberate failure probe to exit 3 with
one failed check. No live `.godot` cache or Git state is changed.

M4 acceptance-size command (not claimed by this slice):

```sh
tools/seeded_race_lab/run_validation.sh --seeds 100
```

That runs 300 races / 2400 car starts, one lap each. Output reports completed
races, deadlocks (tick-cap exhaustion), races with DNFs, finishers and a
finish-rate of finishers divided by car starts. A deadlock is a bounded run
that did not reach `RaceState.FINISHED`; it is not proof of an infinite wait.

## Model and limitations

`ArcadeMotor` advances a route-local `CarState`; its displacement advances
station and lateral offset. This is a deterministic kinematic approximation,
not physical body integration. Proximity pairs are telemetry only: there are
no collision impulses, forces, Jolt contacts or paired-vehicle fidelity.
Recovery uses the previous accepted gate when `RaceRules` requests a reset or
reports stuck. Rules are evaluated against the pre-commit authoritative race
progress, so ordered gate acceptance remains `RaceState`'s responsibility.

The diagnostic capture contains recipe identities and the initial grid. Godot
objects are not JSON-serialized: replay retains the same committed `Progress`
and resolved `MotorTuning` objects beside the capture and verifies the capture
before rerunning. Production replay serialization is not implemented.

The lab does not claim M4.5 acceptance. The full 100-seed matrix, paired vehicle
contacts and production replay tooling remain separate work.
