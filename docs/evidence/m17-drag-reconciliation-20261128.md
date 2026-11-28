# M1.7 starter drag reconciliation (scoped)

Date: 2026-11-28. Checkout:
`/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm`. Scope: the three
stock starter recipes' `handling.drag.aerodynamic` coefficients, reconciled with
the real motor model in `src/simulation/arcade_motor.gd`.

The first M1.7 handling comparison (commit `be825d6`, recorded in `3aa24da`)
found the three stock starters drag-limited to about 4.0-4.7 m/s, with a stock
spread of 17.99% on the sweeper and 18.19% on the hairpin against the documented
5% aim. That comparison was sound. The defect was in the recipe coefficients:
the authored `handling.drag.aerodynamic` values (0.30-0.40) are inconsistent
with the real motor's quadratic drag model, with the authored
`engine.top_speed_kmh` (212/222/230 km/h), and with the 30/18 m/s fixture entry
speeds. `src/simulation/arcade_motor.gd` was not changed; the motor is the
contract.

This record documents the derivation, the coefficient change, and the re-run
comparison. It is a scoped reconciliation, not M1.7 acceptance.

## The motor's drag model

`ArcadeMotor.propose` applies, after the engine/reverse drive and before the
grip yaw and lateral damping:

```
drag(v) = drag_rolling + drag_aerodynamic * |v|^2
```

where `v` is the full road-plane speed magnitude, and the opposing delta is
applied without crossing zero. The only forward drive is the authored
piecewise-linear `handling.acceleration_curve`, evaluated at the pre-drag
ground-speed magnitude and **clamped** outside its declared speed range. The
motor has no top-speed field: a car's top speed is the fixed point where the
curve's acceleration equals the drag.

## Derivation

Let `v_top = engine.top_speed_kmh / 3.6` and `a_top = acceleration_curve(v_top)`
under `evaluate_acceleration`'s clamping. At the fixed point:

```
a_top = drag_rolling + drag_aerodynamic * v_top^2
=> drag_aerodynamic = (a_top - drag_rolling) / v_top^2
```

Every starter declares its last curve point at 50 m/s, so `a_top` is the clamped
final-point acceleration for all three cars. `drag_rolling` is left as authored.
The result is written to six significant figures; each literal is the shortest
decimal of its binary64 value, as `tools/car_recipe_schema/validate_car_recipe.py`
requires.

| Car | Declared top speed | `a_top` (m/s^2) | `drag_rolling` | Before `drag_aerodynamic` | Derived `drag.aerodynamic` |
| --- | --- | --- | --- | --- | --- |
| Sparrow (`car.sparrow`) | 212 km/h (58.888889 m/s) | 1.5 | 0.012 | 0.30 | 0.000429078 |
| Comet (`car.balanced_starter`) | 222 km/h (61.666667 m/s) | 2.0 | 0.013 | 0.35 | 0.000522513 |
| Slidewinder (`car.slidewinder`) | 230 km/h (63.888889 m/s) | 2.5 | 0.015 | 0.40 | 0.000608802 |

Exact unrounded values: Sparrow `1.488 / 58.888889^2 = 4.2907796369e-4`,
Comet `1.987 / 61.666667^2 = 5.2251278305e-4`,
Slidewinder `2.485 / 63.888889^2 = 6.0880151229e-4`.

For scale, `k = 0.5 * rho * Cd * A / m`; at `rho = 1.2 kg/m^3`, `Cd*A = 0.7 m^2`
and the authored masses (1060/1180/1290 kg) this is `3.5e-4`-`4.0e-4`, so the
derived values sit in the physically ordinary range for a road car. The previous
values were roughly 700-1000x larger.

## Verified top speed on the real motor

A private scratch probe (not part of the repository) ran the real
`ArcadeMotor.propose` at `MotorTuning` built through the committed
`HandlingRecipeMapper`, full throttle, grounded, for 18,000 ticks (300 s) per
car. Both coefficient sets were measured:

| Car | Declared | Before: settled speed | After: settled speed | After in km/h | Error vs declared |
| --- | --- | --- | --- | --- | --- |
| Sparrow | 212 km/h | 4.681556 m/s | 58.864700 m/s | 211.9129 km/h | -0.04% |
| Comet | 222 km/h | 4.482419 m/s | 61.631481 m/s | 221.8733 km/h | -0.06% |
| Slidewinder | 230 km/h | 3.976918 m/s | 63.846210 m/s | 229.8464 km/h | -0.07% |

The residual shortfall is the six-significant-figure rounding of `k` plus the
discrete fixed point; it is well inside the 205-235 km/h authored target band
and inside the GAME_DESIGN stock band. The "before" column reproduces the
4.0-4.7 m/s drag limitation the first comparison reported.

## Recipe changes

Only `handling.drag.aerodynamic` and the `provenance.note` / `date_utc` members
changed in `content/cars/starter/{sparrow,comet,slidewinder}.json`. Acceleration,
braking, yaw, lateral damping, drift, surge, drafting, reverse and upgrade
coefficients are byte-identical. Each recipe's canonical `content_hash` was
recomputed with the committed checker's `content_hash_of`:

| Car | Before hash | After hash |
| --- | --- | --- |
| Sparrow | `sha256:9912f5de174d5edb9db9487caea1e139012f1eaefe85b305c11a54fc681b8a92` | `sha256:3500af731614e28078192f158fdccb2fa5ab53ad7c0dbf9392b370b588dd22f3` |
| Comet | `sha256:c7333d11198243464d3539ba6b0a8043ed944e3ee5e01bb73e9adbb329fa0644` | `sha256:657584228b9b5e6debd34385e0b21c3ca34897bd881cfc190119f1ed17dd8892` |
| Slidewinder | `sha256:c8884fb42e0b232b60bcc9fdeb2612a95ebf7701262e4aa3da8849c2c898bc53` | `sha256:a6efb8f5a408ca6b1d9a4d85a78c1f6d789ba7d01fb347263b71e0ae463f2d82` |

`revision` stays `0.1.0` and `status` stays `provisional`; the coefficients are
still authored, not measured.

## Validation

Committed schema tooling, run from this checkout:

- `python3 tools/car_recipe_schema/validate_car_recipe.py --mode schema` on each
  of the three recipes: 0 errors, 0 warnings, exit 0.
- `python3 tools/car_recipe_schema/validate_car_recipe.py --mode motor-ready`
  on each of the three recipes: 0 errors, 0 warnings, exit 0.
- `sh tools/car_recipe_schema/run_tests.sh`: 98 tests, OK.
- `python3 tools/car_recipe_bake/bake_handling_recipe.py` on each of the three
  recipes: each baked a `handling.tres` plus a manifest, with
  `round_trip.ok = true`, `round_trip.validated = true` and 18 identity/handling
  fields compared, under pinned `4.7.2.stable.official.ed1daf0bf` and a private
  lock file.
- `python3 tools/car_recipe_bake/run_tests.py` with the pinned editor: 22 cases
  passed, 0 failed.

The baked `.tres` files carry `drag_aerodynamic = 0.000429078`,
`0.000522513` and `0.000608802` respectively, matching the source literals
through the numeric-conversion gate.

## Re-run handling comparison

Run from a private plain source copy (no Git metadata) of the checkout with the
edited recipes, staged by `tools/handling_comparison/run_validation.sh` into a
fresh temporary directory with private `HOME`/`TMPDIR`/XDG, imported, and run
under pinned Godot `4.7.2.stable.official.ed1daf0bf` (`/opt/homebrew/bin/godot`)
with the real Jolt backend. Every engine call was serialized on a private lock
file under `work/agents/m17-drag-reconciliation-glm54-20261128/locks/` with
`/usr/bin/lockf -k` and bounded by `timeout -k 5`.

Command:

```sh
sh tools/handling_comparison/run_validation.sh \
  --project <private plain copy> \
  --godot /opt/homebrew/bin/godot \
  --lock <private lock> \
  --timeout 900 --outer-timeout 1500 --runs 10 \
  --log <job>/handling_comparison.log \
  --summary-out <job>/handling_comparison_summary.json
```

Result: validator exit 0, `CHECKS_TOTAL=111 CHECKS_FAILED=0`, 6/6 cases passed,
and the deliberate failure probe exited 3 with `"pass":false`. Per case:
`authored_car_mapping` 41 checks, `sweeper_grip_comparison` 20,
`hairpin_grip_comparison` 20, `stock_spread_report` 9, `drift_controller_gap` 3,
`mapping_refusal_control` 3. Ten clean runs per car per fixture, all
`stop_reason = finish_reached`, zero contact ticks, zero wall-contact ticks, and
worst repeat difference 0.0 s for every car on both fixtures.

### Per-car elapsed times (station 0 to the authored finish station)

| Fixture | Car | Median (s) | Ticks | Min speed (m/s) | Max speed (m/s) | Max abs lateral error (m) |
| --- | --- | --- | --- | --- | --- | --- |
| Sweeper (30 m/s entry, 288.496 m) | Sparrow | 9.6167 | 577 | 29.746 | 29.993 | 1.7613 |
| Sweeper | Comet | 9.6333 | 578 | 29.728 | 29.992 | 1.7554 |
| Sweeper | Slidewinder | 9.6333 | 578 | 29.695 | 29.991 | 1.7428 |
| Hairpin (18 m/s entry, 154.248 m) | Sparrow | 8.2500 | 495 | 17.748 | 17.997 | 2.9202 |
| Hairpin | Comet | 8.2500 | 495 | 17.747 | 17.997 | 2.9118 |
| Hairpin | Slidewinder | 8.2500 | 495 | 17.747 | 17.996 | 2.8886 |

### Stock spread

| Measure | Before (commit `3aa24da`) | After |
| --- | --- | --- |
| Sweeper spread | 17.99% | 0.1733% |
| Hairpin spread | 18.19% | 0.0000% |
| Combined equal-weight mean-of-medians | not recorded as within target | 0.0933% |

All three are within the documented 5% aim, and the lab's
`within_documented_5_percent` flag is `true` for the sweeper, the hairpin and
the combined measure.

## Limits and what this does not establish

- **The elapsed times are now controller-limited, not car-limited.** The
  `CalibrationDriver` holds a constant target speed (the fixture entry speed,
  30 m/s sweeper and 18 m/s hairpin). Every car now sustains that target with
  its minimum in-run speed above 29.6 m/s and 17.7 m/s respectively, so the
  residual spread measures tick-level controller and geometry differences, not
  the cars' performance envelopes. A 0.17% sweeper spread is therefore evidence
  that the drag defect is gone, not evidence that the three cars are pace-matched
  at their limits.
- This is not the BENCHMARKS mixed-course benchmark. The stock spread here is a
  two-fixture equal-weight mean of medians over station 0 to the authored finish
  station. No lap, race or flying-lap reference exists for these cars.
- The drift leg is still unavailable: no `scripted_drift` controller exists in
  this repository and `ArcadeMotor.MotorTuning` has no drift yaw or
  lateral-damping fields. `paired_runs_completed` is 0 with the reason recorded;
  the ten grip runs per car are repeat evidence, not grip/drift pairs.
- One pinned local engine and backend on one host. No cross-host or
  cross-version claim. The runs are same-host deterministic (worst repeat
  difference 0.0 s), so the medians are single-valued rather than sampled.
- `grounded_ticks` is the committed `CarState.grounded` flag carried unchanged
  by the M1.1 motor slice; the lab probes the terrain collider at the start and
  after the finish but does not re-evaluate contact every tick.
- The derived coefficients are derived from authored targets, not measured. The
  acceleration curve, mass, top speed and `drag_rolling` remain authored
  provisional placeholders, so the derived `drag_aerodynamic` inherits that
  status. No gameplay, balance, upgrade-effect or release-readiness acceptance is
  claimed.
- No `src/` file was modified. No file outside the owned paths was changed.

## Follow-ups for the coordinator

- `tools/handling_comparison/README.md` still carries the Limits bullet stating
  that the authored provisional drag coefficients limit these cars to roughly
  4-5 m/s. That bullet is now stale. It sits outside this job's owned
  measured-result section and was left unchanged.
- `docs/STATUS.md` records the first comparison's 17.99%/18.19% spread; the
  coordinator may want to record this re-run.
