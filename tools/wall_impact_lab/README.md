# M1.8 wall-impact publication laboratory

Pure contract laboratory for `src/simulation/wall_impact_producer.gd`, the
bounded seam that turns one committed `MotorBodyAdapter.Result` carrying the
authoritative wall-response witness into an `ImpactEvent` record.

## Scope

This proves the producer and its use of the existing `ImpactEvent` builder and
ledger:

- a committed wall witness produces a valid event with caller-assigned IDs;
- all four regions classify from the collision-time local point against
  normalized hull half-extents; a contact whose two-sided plane distance is
  within the measured 0.04 normalized corner band on both axes uses the
  response normal in that same frame when its dominant-axis sign borders the
  contacted quadrant, while diagonal or sign-inconsistent normals use the
  deterministic point rule;
- the normalized capture boundary is bracketed by inside/outside synthetic
  controls, including a control on a differently proportioned hull so the rule
  does not encode only the default hull's metre dimensions;
- severity is only the stable norm of the witness pre/post velocity difference,
  for head-on and oblique contacts, including a large finite value;
- a tilted raw normal publishes only its normalized road-plane projection, and
  the generic first-contact normal is never substituted;
- `imparted_motion_m` is exactly zero even when the sweep's accepted travel is
  nonzero;
- every refused, incomplete or nonfinite witness fails closed with a reason,
  no event and no ledger mutation; the post velocity must agree with the
  committed state's mapped planar velocity exactly, including one-bit and
  small finite disagreements;
- a collision-time frame distinct from the final yaw frame controls the
  published local point and region;
- publication, identical-retry coalescing, conflicting-payload refusal,
  duplicate-perspective refusal and capacity behave through the real ledger;
- producing twice mutates neither the synthetic result nor the config.

The physical cases drive a pinned-Jolt head-on hit, mirrored steering
contacts, two nonzero-heading corner contacts, two 0.6 m narrow wall-end
transition streams and three 1.2 m wall-end envelope streams through
`tools/body_lab/body_lab_world.gd`. In both steering directions, the old
point-only rule labels 28 continuing front-corner witnesses as a side; the
response-normal rule labels all 29 witnesses FRONT. The speed 20 m/s, heading
0.9 rad, zero-throttle continuing contact produces 34 witnesses, all LEFT with
a stable left-dominant local normal, one of them outside the old 0.01
normalized tie band. The speed 30 m/s, heading 1.1 rad, steer +1 first hit is
LEFT with severity 28.349 m/s while the old point rule names FRONT.

The narrow-wall and wall-end rows were re-measured on `0d73387`. The
independent reviewer's rows (20 m/s at 0.785 rad on the 0.6 m wall, 35 m/s at
0.9 rad and 8 m/s at 0.785 and 0.3 rad on the 1.2 m wall, and 35 m/s at
1.1 rad on the flat wall) were measured before the motor's lateral-grip model
(`e066ea2`). Since then the velocity lags the nose, so those runs either miss
the wall end or reach a different contact sequence. The replacement rows come
from sweeps of the same scenario family (speed, heading, steer and throttle
from the shared start) and keep every structural check;
[`docs/evidence/quarantine-handling-20261206.md`](../../docs/evidence/quarantine-handling-20261206.md)
records the sweep and the selection.

The 0.6 m cases use steer -1 at speed 26 m/s, heading 0.58 rad, throttle 0 and
speed 29 m/s, heading 0.56 rad, throttle 1. They produce 22 and 8 witnesses.
After 20 and 5 preceding LEFT contacts, the measured wall-end edge contacts at
ticks 25 and 9 sit (0.01727, 0.02613) m and (0.01534, 0.02971) m inside the
side/end planes, have clearly left-dominant normals (0.855, 0.519) and
(0.925, 0.380), and have severities 12.772 and 11.867 m/s. The point rule
names FRONT there, but the corner-normal rule correctly publishes LEFT; the
next tick in each stream is a genuine clearly front-normal FRONT contact at
16.911 and 20.188 m/s.

The 1.2 m cases pin three corner witnesses where the point rule names the end
but a clearly left normal names the side. The material speed 25 m/s, heading
0.7 rad, steer -1, throttle 0 stream must keep ticks 9-11 LEFT and reach the
genuine front-normal FRONT at tick 12; tick 11 has severity 9.822 m/s and
measured plane insets of 0.02757 m in X and 0.01809 m in Z. The speed 20 m/s,
heading 0.7 rad row pins the deepest front-end side-plane inset found in the
sweep, 0.02770 m (0.0308 normalized), at 8.196 m/s. No 40-tick run from the
shared start reaches the rear corner any more, so the rear row starts beside
the wall end (offset (1.475, 3.0) m), steers +1 away from it at 10 m/s and
swings the rear-left corner into the end: 0.02985 m (0.0332 normalized) X
inset, 0.03921 m Z inset, zero severity. It is envelope evidence, not an
independent material-impact verdict. No stream may publish LEFT, FRONT, LEFT
on three consecutive witnesses, whether or not their ticks are adjacent.

The former synthetic 40 mm absolute end-inset guard conflicted with this real
physical evidence. It is retained in inverted form as an explicit contract
change: 40 mm is inside the normalized capture on the default hull, so a
clearly compatible end normal wins there. Separate controls just inside and
outside the normalized boundary prove that the capture remains bounded and
that the point rule still wins outside it.

## Authority label

The Result fixtures are synthetic. They prove the producer's publication
contract; they are not proof that a witness came from a real committed physics
response. The pinned-Jolt cases add real witness paths but still do not
establish general physical authority, full M1.8 or M1 acceptance. The 0.04
normalized corner band is calibrated to this laboratory's box hulls, flat
straight and narrow box walls, and the pinned Jolt build. It is a local
corner-classification capture width, not a solver tolerance. The independent
38,034-witness flat-wall sweep measured at most 0.0160 m inset in X and
0.0139 m in Z, independent of `orientation_contact_tolerance_m` across its
validated 0-0.1 m range. In the 0.3-2.4 m wall-end sweep, the deepest
sign-compatible disagreement reached normalized plane distances of 0.0374 in
X and 0.0259 in Z. A repeat sweep after the lateral-grip motor change
(18,944 scenarios, 102,138 witnesses on 0.6 m, 1.2 m and 60 m walls, three
initial-velocity conventions, `0d73387`; `scenario_sweep.gd` reproduces each
convention) found no witness whose clearly dominant, sign-compatible normal
disagreed with the published region, and its deepest point-rule disagreement
reached 0.0370 in X and 0.0284 in Z, inside the 0.04 band. Other hulls, wall shapes or tolerances need fresh pinned
measurements before reusing it. Car-car production, sustained-contact policy,
presentation wiring and cosmetic damage remain later work.

## Files

| Path | Role |
| --- | --- |
| `validate_wall_impact_lab.gd` | headless `SceneTree` entry point |
| `wall_impact_lab_driver.gd` | cases, assertions, JSON result lines |
| `wall_impact_lab_checks.gd` | assertion collectors and synthetic fixtures |
| `failure_probe.gd` | deliberate failing-check proof (exit 3) |
| `scenario_sweep.gd` | real-Jolt scenario sweep used to re-measure the pinned rows (data, not a check) |
| `run_wall_impact_lab.sh` | isolated staging, pinned engine, lock, timeouts |

## Running

```sh
tools/wall_impact_lab/run_wall_impact_lab.sh --help
tools/wall_impact_lab/run_wall_impact_lab.sh
tools/wall_impact_lab/run_wall_impact_lab.sh --log /path/to/validator.log
```

Use `--project`, `--godot`, `--lock`, `--timeout` and `--outer-timeout` to
point at a staged source snapshot, the pinned engine binary and the shared
test lock. Defaults resolve against the live checkout and the coordinator
`work/agents/coordinator/godot-test.lock`.

The runner stages a private copy outside the live checkout, verifies the
pinned engine version, runs a headless import, then runs the validator and the
deliberate failure probe. Every engine call is serialized on the shared lock
and wrapped in an outer timeout. Exit 0 means the validator reported
`"pass":true` with zero failed checks and the failure probe exited nonzero
with `"pass":false`.

## Result surface

One `WALL_IMPACT_LAB_RESULT <json>` line per case and one
`WALL_IMPACT_LAB_SUMMARY <json>` line, plus `CHECKS_TOTAL`/`CHECKS_FAILED`.
The summary records `witness_sources`, always sets
`physical_authority_verified: false`, and makes no full M1.8 or M1 acceptance
claim.
