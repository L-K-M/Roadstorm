# J24 shared-world pair tick lab

This headless laboratory exercises `RaceMotionTick` with the pinned Jolt
backend. It is a component acceptance slice, not race integration or a
performance/gameplay claim.

Cases cover a simultaneous two-car sweep, wall closure, respawn immunity and
inactive exclusion, input permutation, correction-only overlap recovery, the
explicit final-yaw phase, transactional refusal through a failing typed world
probe, bounded static-path refusal, an eight-car wall chain and an eight-car
cross pile.

`final_reuse_lab_entry.gd` (registry row `race_motion_final_reuse`) checks
final-phase slide-leg reuse after `REFUSED_FINAL_PLAN` on one coordinator
with plan reuse enabled: after the refused car is deactivated and another
car is edited in place, that car reuses its earlier legs only when every
input they were planned from is bit-identical, and each resubmitted result
equals, byte for byte, a fresh coordinator's result in an identical world.
Its `initial_plan_exact_match` case checks the initial-plan cache: a cached
plan is returned only while the body pose, proposed transform and hull size
are bit-identical, so a signed-zero or one-step edit is planned again.

`inside_start_lab_entry.gd` (registry row `race_motion_inside_start`) checks
that a final-phase leg chained from a planned endpoint lying inside a wall is
refused when the commit's body motion test would stop it short, while legs
leaving the wall and legs from the committed pose are still planned.

Run from an isolated source snapshot containing the overlay:

```sh
GODOT_BIN=/absolute/path/to/Godot \
  tools/race_motion_tick_lab/run_validation.sh
```

The runner checks the exact engine version, uses private HOME/TMPDIR/XDG/cache
and lock paths, bounds every engine call, requires the passing summary, requires
the deliberate `--fail-case=simultaneous_two_car` control to exit nonzero with
`pass:false`, and runs the canonical project scan.
