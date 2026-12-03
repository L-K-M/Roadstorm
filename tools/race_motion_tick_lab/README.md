# J24 shared-world pair tick lab

This headless laboratory exercises `RaceMotionTick` with the pinned Jolt
backend. It is a component acceptance slice, not race integration or a
performance/gameplay claim.

Cases cover a simultaneous two-car sweep, wall closure, respawn immunity and
inactive exclusion, input permutation, correction-only overlap recovery, the
explicit final-yaw phase, transactional refusal through a failing typed world
probe, bounded static-path refusal, an eight-car wall chain and an eight-car
cross pile.

Run from an isolated source snapshot containing the overlay:

```sh
GODOT_BIN=/absolute/path/to/Godot \
  tools/race_motion_tick_lab/run_validation.sh
```

The runner checks the exact engine version, uses private HOME/TMPDIR/XDG/cache
and lock paths, bounds every engine call, requires the passing summary, requires
the deliberate `--fail-case=simultaneous_two_car` control to exit nonzero with
`pass:false`, and runs the canonical project scan.
