# RaceWorld human-car selection lab

Pinned Godot 4.7.2 evidence for the twelve-car human selection seam. The runner
copies the checkout into a disposable stage, verifies input hashes, imports with
private TMPDIR/XDG directories and runs bounded headless commands under the shared
Godot lock. It does not change HOME. On macOS a unique custom `user://` name is
symlinked into the stage so profile I/O is private; the link and stage are removed
on exit.

```sh
python3 tools/race_world_car_lab/run_validation.py \
  --output-dir work/race_world_car_lab

# Also rerun an affected existing regression in the same private stage:
python3 tools/race_world_car_lab/run_validation.py \
  --regression race-entry
python3 tools/race_world_car_lab/run_validation.py \
  --regression race-world-course
python3 tools/race_world_car_lab/run_validation.py \
  --regression menu-save

# Static drag-unit and top-speed gate alone (standard library, no engine):
python3 tools/race_world_car_lab/check_drag_units.py --self-test
python3 tools/race_world_car_lab/check_drag_units.py --recipe path/to/recipe.json
```

Options: `--project`, `--godot`, `--output-dir`, `--timeout` (1..300 seconds),
`--lock`, `--keep-scratch`. `ROADSTORM_GODOT` overrides the default pinned engine
path. Logs, `summary.json`, and `input-sha256.json` are retained in the output
directory even when the scratch stage is removed.

The lab enters through the real main menu for all twelve declared IDs, advances
180 ticks through RaceWorld's shared fixed-step path, and returns to the real
menu. It checks catalog identity and source hashes, mapped motor coefficients,
starter LOD0 or dimension-matched BoxMesh visuals, the unchanged human ID and AI
starter recipes, roster, course, simulation, camera, HUD, ownership and teardown.
Since `0bb37a7` (J49) Quick Race only races cars the profile owns, so before
each entry the lab gives the menu a synthesized in-memory profile: four legacy
cup completion rows and the nine reward car IDs are written directly, and
`ProfileSchemaV2.seal` must accept them as earned. The menu runs it as Guest so
nothing is saved. This tests car selection, not award application. A race
entry that never loads reports the menu's visible status. Eight negative
controls cover unknown ID, missing selection, stale hash, missing source,
provisional release inclusion, a reward car refused by the default profile's
garage, invalid menu catalog and a drag-unit regression. Mutations occur only in
the disposable stage.

## Top-speed sanity gate

`ArcadeMotor` decelerates by `drag.rolling + drag.aerodynamic * |v|^2`, so
`drag.aerodynamic` is k in 1/m. A dimensionless drag coefficient (about 0.3) in
that field settles a car near 15 km/h, and the 180 countdown ticks above never
exposed it. Two gates now do:

- `check_drag_units.py` runs first in the runner. It reads the `maximum` that
  `schemas/handling_config_v1_1.schema.json` declares for
  `handling.drag.aerodynamic` (0.002 1/m) and refuses a value outside the
  schema's `type`/`minimum`/`maximum`, or a schema with no maximum. It also
  integrates the motor's straight-line, full-throttle 60 Hz step and refuses a
  recipe that settles more than 0.5% from its `engine.top_speed_kmh`. Seven
  in-memory negative controls (`--self-test`) include the former 0.42 value, a
  value one ulp above the maximum, a doubled k inside the bound and a schema
  without the maximum. Its summary is `drag-units.json`.
- After the shared 180 ticks, the Godot lab drives each of the twelve cars with
  the lab driver (Classic steering, full throttle). The first 600 running
  ticks use RaceWorld's entry point. The remainder sends the same driver's
  commands directly to that world's simulation tick to keep the test within
  its timeout. Each car must run at least 600 running ticks, exceed 150 km/h on
  Riviera's opening straight (section `riviera.01_start`, ending at station
  350 m, resolved from the course source), and finish the one-lap race with a
  finish before the active standard deadline. The 45-second countdown starts
  at the first finisher. The drive stops when the human finishes, retires or
  reaches the event safety cap. Every car's measurements are
  under `sanity_drive` in `summary.json`. The `drag-unit-regression` control
  restores Longshot's former 0.42 in the stage, re-pins only its staged catalog
  hash, and requires both the schema maximum and the driven gate to refuse it.

The gate is a unit-error tripwire on one course with an automated driver. It is
not pace, balance, handling or lap-time acceptance.

## Reward recipe handling audit (2026-12-03, J02)

All handling fields of the nine `rewards_a/b/c` recipes were compared with the
motor's units (`src/simulation/arcade_motor.gd`) and the three starters.

| Field | Motor unit | Starters | Rewards | Result |
| --- | --- | --- | --- | --- |
| `drag.aerodynamic` | 1/m (k) | 4.29e-4 to 6.09e-4 | 0.30 to 0.45 | Unit error: a dimensionless Cd. Re-derived as k = 5.22e-4 to 8.29e-4. |
| `drag.rolling` | m/s^2 | 0.012 to 0.015 | 0.012 to 0.017 | Same convention as the starters. Suspected, not changed: see below. |
| `acceleration_curve` | m/s^2 at m/s | 7.0-8.0 falling to 1.5-2.5 at 50 m/s | 7.0-9.0 falling to 2.1-3.0 | Consistent. |
| `braking_acceleration_m_s2` | m/s^2 | 8.0 to 9.0 | 7.8 to 9.4 | Consistent. |
| `yaw_gain.grip` / `.drift` | rad/s per steer per m/s | 2.0-2.6 / 1.2-1.8 | 1.9-2.8 / 1.3-1.8 | Consistent. |
| `max_yaw_rate_rad_s` | rad/s | 2.5 to 3.0 | 2.4 to 3.0 | Consistent. |
| `lateral_damping.grip_per_s` | rad/s | 5.0 to 7.0 | 4.6 to 6.9 | Consistent. |
| `lateral_damping.drift_per_s` | rad/s | 0.28 | 2.2 to 2.9 | Same unit. Tuning divergence, not changed: see below. |
| `drift.*`, `surge.*`, `drafting.*`, `contact_caps.*`, reverse fields | m/s, s, deg, m, fraction | as authored | identical to the starters | Consistent. |
| `engine.top_speed_kmh`, `mass_kg`, `dimensions` | km/h, kg, m | 212-230, 1060-1290 | 216-233, 1145-1720 | Consistent; inside the schema bounds. |

Only `drag.aerodynamic` was a unit error. Three observations are recorded and
left unchanged because they are shared tuning conventions, not reward-only defects:

- `drag.rolling` (0.012-0.017) matches a dimensionless rolling-resistance
  coefficient. As a deceleration, Crr times g would be 0.12-0.17 m/s^2. All
  twelve cars share the convention, and the starter reconciliation kept it as
  authored. It changes top speed by under 1% but makes low-speed coasting very
  weak. Any change belongs to the starter/mapper units job (J25).
- `lateral_damping.drift_per_s` is 2.2-2.9 rad/s in the rewards. The starters
  were retuned to 0.28 rad/s on 2026-11-30 so a held 20 degree slip follows the
  fixture radii. RaceSimulation does not pass a drift blend to the motor yet, so
  this value has no RaceWorld effect today. Distinct drift tuning is J25 scope.
- At full steer, `yaw_gain * speed` exceeds `max_yaw_rate_rad_s` above 1.0-1.4
  m/s for every car, so the cap governs yaw. This is a shared design
  property for J25 to document, not a reward unit error.

This is headless kinematic graybox evidence. Synthetic signals and the lab driver
are not human input. There is no handling, final-art, M5/M7, platform or release
acceptance claim.
