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

`wall_slide_lab_entry.gd` (registry row `race_motion_wall_slide`) drives one
car over many ticks with a full-grip motor stand-in: each tick's velocity
points along a heading turned slightly into a wall, with the previous tick's
published speed plus a constant acceleration. A car touching the wall must
slide at least 90% of each proposal's along-wall component, its published
speed must agree with its accepted travel, and its hull must never overlap
the wall, near the origin and 120 m from it. In a 90 and a 60 degree corner
the car must slide into the front wall, publish no velocity into it at 90
degrees, and report at most half of one tick's acceleration while the walls
hold it still.

Run from an isolated source snapshot containing the overlay:

```sh
GODOT_BIN=/absolute/path/to/Godot \
  tools/race_motion_tick_lab/run_validation.sh
```

The runner checks the exact engine version, uses private HOME/TMPDIR/XDG/cache
and lock paths, bounds every engine call, requires the passing summary, requires
the deliberate `--fail-case=simultaneous_two_car` control to exit nonzero with
`pass:false`, and runs the canonical project scan.
