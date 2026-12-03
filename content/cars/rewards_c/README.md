# Reward car recipes C (provisional)

Original version-1.1.0 handling source recipes for the final three reward cars
named in `docs/GAME_DESIGN.md` "Cars and garage":

| Stable ID | Display name | File | Character and score targets | Stock top speed |
| --- | --- | --- | --- | --- |
| `car.vortex` | Vortex | `vortex.json` | Rounded mid-engine coupe, precise transitions; 4 / 4 / 4 / 5 / 3; Storm Tour completion | 228 km/h |
| `car.arrowhead` | Arrowhead | `arrowhead.json` | Prototype-inspired closed coupe, high commitment; 3 / 5 / 5 / 3 / 2; Storm Tour podium | 233 km/h |
| `car.thunderbrick` | Thunderbrick | `thunderbrick.json` | Eccentric compact racing van, wide and surprisingly agile; 5 / 3 / 3 / 5 / 4; Storm Tour victory | 216 km/h |

## Status

Every recipe is `status: "provisional"`, `revision: "0.1.0"`. Mass, dimensions,
top speed, acceleration curves and handling coefficients are plausible authored
placeholders, not measured values, not frozen tuning, and not a production
freeze. The documented 1-5 scores are relative authoring targets within one
shared competitive class, not multipliers or verified performance; no balance,
5% mixed-course pace spread, handling freeze, gravel response or surface
behaviour is claimed or demonstrated. The stock top speeds sit inside the
documented 205-235 km/h target band; they are authored targets, not verified
performance.

Upgrade factors follow the exact GAME_DESIGN level formulas for L = 0, 1, 2:
engine acceleration `1 + 0.03L` and top speed `1 + 0.015L`; tires grip damping
and drift-exit divisor `1 + 0.05L`; chassis yaw gain `1 + 0.04L` and impact-loss
`1 - 0.05L`. Recorded maxima are 6% acceleration and 3% top speed. These factors
are transcribed, not empirically validated.

## Aerodynamic drag units

`handling.drag.aerodynamic` is the motor's quadratic coefficient k in 1/m:
`src/simulation/arcade_motor.gd` decelerates by `drag.rolling + k * |v|^2`.
These recipes first stored a dimensionless drag coefficient, which left every
car settling near 15-17 km/h. On 2026-12-03 (job J02) k was re-derived as
`(a_top - drag.rolling) / v_top^2` from the declared top speed and the clamped
final acceleration-curve point, the rule the starters already use
(`docs/evidence/m17-drag-reconciliation-20261128.md`). Only that literal, the
provenance note and `content_hash` changed.

| Stable ID | Declared top speed | Former value | k (1/m) |
| --- | --- | --- | --- |
| `car.vortex` | 228 km/h | 0.36 | 0.000619778 |
| `car.arrowhead` | 233 km/h | 0.3 | 0.000522325 |
| `car.thunderbrick` | 216 km/h | 0.44 | 0.000828889 |

`schemas/handling_config_v1_1.schema.json` now bounds k at 0.002 1/m, and
`tools/race_world_car_lab/` refuses out-of-bound or top-speed-inconsistent
values and drives every car on Riviera (`docs/evidence/wave1-j02-20261203.md`).
k inherits the authored, unmeasured status of the curve and top speed.

## Missing empirical gates

- M1 handling benchmarks and calibration for every coefficient; no hardware,
  platform, lap-time or handling-fixture evidence exists for these files.
- Surge candidate selection (`selected_delta_m_s`) is deliberately null; M1
  chooses among 0.5/1.0/1.5 m/s.
- Airborne gravity and adhesion bounds are null; contact-proxy roof and underside
  profiles are null; drift stability-assist slip limit is null.
- `handling.surfaces` is empty: no per-car surface-response modifier is authored.
- Detachable parts, paint schemes, production art and asset references are
  absent.
- No gameplay, balance, upgrade-effect or release-readiness acceptance is
  claimed. This is not M0.2, M1 or release acceptance.

## Baked artifacts

The committed baker emits a `HandlingDefinition` `.tres` and a bake manifest for
each recipe. Those generated artifacts are kept under the ignored job directory
`work/agents/coordinator/reward-car-recipes-c-longcat-20261128/bake/` and do not
enter tracked content. See that job's `REPORT.md` for the bake commands, exit
codes and verification results.

## Provenance and rights

Authored by job `reward-car-recipes-c-longcat-20261128` with model
`longcat/LongCat-2.5` (provider `longcat`) on 2026-11-28 UTC. Each file records
the committed canonical `content_hash` and the versioned source contract
`roadstorm.handling_config.1.1.0`. Standard public LongCat terms for this route
are known; Unlicense/CC0 release rights for the contributed text and data remain
unresolved and are not claimed.

Names and content are original fictional work for this project. No trademark
clearance, rights approval or production-asset claim is made; no third-party
art, audio or code is included.
