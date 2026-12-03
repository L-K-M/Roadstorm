# M1 handling-model decision record (J07), 2026-12-03

Status: **provisional, pending independent review.** This record defines the
handling equations, units and provisional values that job J15 implements in
`src/simulation/arcade_motor.gd`, and the recipe, policy and surface contracts
that later jobs (J25 recipes and mapper, J26 SurgePolicy and DriveLab, J24 race
backend, J39 comparison) consume. Two independent permitted-model reviews of
this record happen at the coordinator checkpoint. They are not part of this
job, and nothing here is final until those reviews are dispositioned.

Source state: shared `main` at `3e3061f`. Inputs: `docs/GAME_DESIGN.md`
"Handling and drift", "Speed and surfaces" and "Upgrades";
`docs/TECHNICAL_DESIGN.md` "Vehicle motor"; `docs/BENCHMARKS.md` "Handling
fixtures"; the 2026-12-03 state review (`docs/evidence/state-review-20261203.md`,
M1 row) and the committed `ArcadeMotor`, `DriftPhaseModel` and starter recipes.

## Problems this record resolves

From the state review and the committed code at `3e3061f`:

1. **Grip has no speed limit.** The motor yaw is `steer * yaw_gain * u`, clamped
   by `max_yaw_rate_rad_s`, and the tires rotate the velocity toward the nose
   by up to `lateral_damping_grip_per_s` (4-7 rad/s). Nothing bounds lateral
   acceleration, so at 60 m/s a full lock turns at 2.8 rad/s (168 m/s^2).
2. **`yaw_gain` units are inconsistent.** The motor formula makes `yaw_gain`
   a curvature per unit steer (rad/m), but every recipe stores 2.0-2.8, a
   0.36-0.5 m full-lock radius. The yaw cap saturates above about 1.2 m/s.
3. **Drift curvature is fixed.** In drift the travel direction rotates at
   exactly `lateral_damping_drift_per_s` (tuned to 0.28 rad/s for all
   starters), independent of steering and throttle. Steering only changes the
   slip angle.
4. **`stability_factor` is never applied.** `DriftPhaseModel` computes it, but
   the motor validates and ignores it.
5. **The surge has no top-speed cap and no qualification.**
6. **Surfaces have no semantics** in the motor.

## Notation and units

All quantities are per car, per fixed 60 Hz tick, `dt = 1/60 s`, in the road
plane. Angles are radians in equations; fields that end in `_deg` are degrees.

| Symbol | Meaning | Unit |
| --- | --- | --- |
| `s`, `T` | normalized steer in [-1, 1] (positive right), throttle in [0, 1] | - |
| `b` | drift blend (influence) from `DriftPhaseModel`, in [0, 1] | - |
| `f` | stability factor from `DriftPhaseModel`, in [0, 1] | - |
| `u` | signed longitudinal speed after this tick's longitudinal forces and surge | m/s |
| `v` | road-plane speed of that momentum velocity | m/s |
| `beta` | slip: `atan2(v . right, v . forward)`, positive when the velocity is right of the nose | rad |
| `beta0` | slip of the momentum velocity relative to the pre-yaw nose | rad |
| `beta1` | slip relative to the post-yaw nose, before tire correction | rad |
| `lerp(a, c, b)` | `a + (c - a) * b`, exact at `b = 0` and `b = 1` | - |

`lateral_damping_*_per_s` are **angular rates in rad/s** (the maximum rate at
which the tires rotate the velocity toward the nose), not exponential decay
constants. `docs/GAME_DESIGN.md` "Upgrades" writes this unit as 1/s; the
quantity is the same rad/s rate.

## 1. `yaw_gain` units and the recipe-to-`MotorTuning` mapping

### 1.1 Definition

`yaw_gain` is **path curvature per unit steer at sub-limit grip, in rad/m**.
At full lock and sub-limit speed the kinematic path radius is
`R_kin = 1 / yaw_gain`. The commanded yaw rate is unchanged from `3e3061f`:

```
k_yaw = lerp(yaw_gain_grip, yaw_gain_drift, b)                    [rad/m]
r_cmd = clamp(s * k_yaw * u, -max_yaw_rate_rad_s, +max_yaw_rate_rad_s)   [rad/s]
```

Provisional reference: `yaw_gain = 0.12 rad/m` (full-lock `R_kin = 8.3 m`,
a 2.6 m wheelbase at about 18 degrees of road-wheel angle). Recipe bound:
`0.06 <= yaw_gain <= 0.20 rad/m`. With the grip limit of section 2, the
friction limit takes over above `v* = sqrt(A_grip / yaw_gain)` (10.8 m/s for
the reference values), so steering is kinematic and immediate at low speed
and friction-limited and stable at high speed.

The committed recipe values (2.0-2.8) are a unit error and must be re-derived
by J25. `max_yaw_rate_rad_s` (rad/s) stays a low-speed and drift-mode cap; with
the reference values it does not bind in grip above 5 m/s.

### 1.2 Mapping table

`L_e`, `L_t`, `L_c` are the Engine, Tires and Chassis levels (0, 1, 2). New
source paths are additions J25 makes to the 1.1.x source contract; the
mapper must refuse a recipe that supplies some but not all of the friction
fields.

| Source recipe path (unit) | `MotorTuning` field | Upgrade factor | Provisional reference (Comet) |
| --- | --- | --- | --- |
| `handling.yaw_gain.grip` (rad/m) | `yaw_gain_grip` | `1 + 0.04 L_c` | 0.12 |
| `handling.yaw_gain.drift` (rad/m) | `yaw_gain_drift` | `1 + 0.04 L_c` | 0.12 |
| `handling.max_yaw_rate_rad_s` (rad/s) | `max_yaw_rate_rad_s` | none | 2.8 (keep) |
| `handling.lateral_damping.grip_per_s` (rad/s) | `lateral_damping_grip_per_s` | `1 + 0.05 L_t` | 6.0 (keep) |
| `handling.lateral_damping.drift_per_s` (rad/s) | `lateral_damping_drift_per_s` | none | 3.0 (replaces 0.28) |
| new `handling.lateral_grip.grip_m_s2` (m/s^2) | `lateral_accel_grip_m_s2` | `1 + 0.05 L_t` | 14.0 |
| new `handling.lateral_grip.drift_m_s2` (m/s^2) | `lateral_accel_drift_m_s2` | none | 12.0 |
| new `handling.lateral_grip.understeer_scrub_m_s2` (m/s^2) | `understeer_scrub_m_s2` | none | 4.0 |
| new `handling.drift.rotation.base` (-) | `drift_rotation_base` | none | 0.55 |
| new `handling.drift.rotation.steer_gain` (-) | `drift_rotation_steer_gain` | none | 0.35 |
| new `handling.drift.rotation.throttle_gain` (-) | `drift_rotation_throttle_gain` | none | 0.10 |
| new `handling.drift.rotation.min` (-) | `drift_rotation_min` | none | 0.15 |
| `handling.drift.stability_assist_max_slip_deg` (deg, now null) | `stability_slip_ceiling_deg` | none | 65.0 |
| `engine.top_speed_kmh` (km/h) | `surge_speed_cap_m_s` = `top_speed_kmh / 3.6` | `1 + 0.015 L_e` | 61.67 m/s |
| `handling.surge.selected_delta_m_s` etc. | `surge_delta_m_s`, `surge_duration_s`, `surge_cooldown_s` | none | M1.7 selects |

Decisions inside the table:

- **Chassis** multiplies both grip and drift yaw gain ("steering yaw-response
  gain" in the design covers both steering states).
- **Tires** multiply `lateral_damping_grip_per_s` exactly as the design states,
  and also `lateral_accel_grip_m_s2`. Under this model the grip lateral
  acceleration limit is what makes grip cornering faster; scaling only the
  alignment rate would make the Tires upgrade nearly invisible. Drift-state
  values are not scaled, as the design requires. This is a design
  interpretation for the checkpoint reviewers to confirm (+10% grip limit at
  L2 is about +4.9% grip cornering speed).
- Provisional per-starter starting points for J25 (it decides the final
  numbers): Sparrow `A_grip 14.5, A_drift 11.5, yaw_gain 0.13/0.11, ceiling 60`;
  Comet as tabled; Slidewinder `A_grip 13.5, A_drift 12.5, yaw_gain 0.11/0.13,
  ceiling 65`. Recipe bounds: `10 <= A_grip <= 18`, `8 <= A_drift <= A_grip`,
  `0 <= scrub <= 8`, `drift_per_s >= 1.5` (so the friction term governs drift
  above the 12 m/s entry speed), ceiling 55-75 degrees.
- Every new `MotorTuning` field defaults to an inert value (limits `INF`,
  scrub 0, modulation 1, ceiling 180 degrees, surge cap `INF`). Existing
  callers keep the `3e3061f` behavior until J25/J26/J24 supply recipe values.
  The two lateral limits are activated together: both `INF` or both finite.

## 2. Speed-dependent lateral grip limit with understeer and scrub

```
r_lim(v)  = A_grip / v                       (no limit when v = 0)       [rad/s]
e         = clamp((|r_cmd| - r_lim) / r_lim, 0, 1)     excess lateral demand fraction
r_under   = sign(r_cmd) * min(|r_cmd|, r_lim)
r         = sign(r_cmd) * lerp(|r_under|, |r_cmd|, b)  yaw before stability
a_scrub   = (1 - b) * S * e                  added to drag along the velocity [m/s^2]
```

- `A_grip = lateral_accel_grip_m_s2`, `S = understeer_scrub_m_s2`.
- **Understeer**: in grip the nose cannot rotate faster than `A_grip / v`;
  extra steer adds no rotation. The cap blends out with drift influence, since
  a drift is the state in which the nose may rotate past the velocity.
- **Scrub**: an over-demanding steer input costs speed in proportion to the
  excess, saturating at `S` when the demand is twice the limit. Scrub is
  applied with drag after the grip rebuild and can never reverse the car.
- The tire rotation that turns the velocity toward the nose is capped by the
  same friction budget (section 3): `omega_cap = min(Gamma(b), A(b) / v)`.
  In steady grip with `lateral_damping_grip_per_s >= A_grip / v` the slip
  stays zero and the path radius is `R >= v^2 / A_grip`.

Speed dependence: the maximum grip yaw rate is `A_grip / v`, the minimum grip
radius is `v^2 / A_grip`. With `A_grip = 14 m/s^2`: 18 m/s gives 23.1 m,
30 m/s gives 64 m, 60 m/s gives 257 m. The 120 m sweeper is grip-feasible up
to 41 m/s, the 30 m hairpin up to 20.5 m/s.

Predicates (J15 pure-motor cases):

- **G1 `grip_limit_full_lock_60`**: from 60 m/s, `b = 0`, `s = 1`, `T = 0`,
  for 120 ticks, every tick satisfies `v_post * |d(theta_v)| / dt <= A_grip *
  (1 + 1e-3)`, that is path radius `>= v^2 / A_grip`; and the final speed is
  at least `0.75 * S * 2 s = 6 m/s` below a zero-steer control.
- **G2 `grip_corner_30m_at_18`**: at 18 m/s with no longitudinal force,
  `s = 1 / (30 m * yaw_gain_grip)` turns 180 degrees at a mean path radius
  `<= 30.3 m`, loses `<= 1e-3 m/s`, never exceeds `A_grip`, and is
  bit-identical to the `3e3061f` motor (sub-limit turning is unchanged).
  Control: the same steer at 24 m/s (demand 19.2 m/s^2) runs wider than
  `1.2 * 30 m` over its first 0.5 s and loses speed.

## 3. Drift travel-rotation rate: steering and throttle modulation within a drift lateral limit

```
sigma   = -sign(beta1)                      turn direction (+1 right), velocity rotates toward the nose
s_in    = s * sigma                         steer into the turn (> 0) or countersteer (< 0)
m       = clamp(m0 + k_s * s_in + k_T * T, m_min, 1)
A(b)    = lerp(A_grip, A_drift * m, b)                                    [m/s^2]
Gamma(b)= lerp(lateral_damping_grip_per_s, lateral_damping_drift_per_s, b)  [rad/s]
c       = min(Gamma(b) * dt, A(b) / v * dt, |beta1|)   per-tick tire correction (forward hemisphere only)
```

- `A_drift = lateral_accel_drift_m_s2` is the **drift lateral limit**: the
  tire-generated lateral acceleration of a sustained slide never exceeds
  `A_drift`, and the drift travel-rotation rate is `omega = A_drift * m / v`
  (when `Gamma_d` does not bind).
- Steering into the turn tightens the line and countersteer widens it;
  throttle tightens it slightly. Throttle also keeps its existing physical
  effect: drive along the nose adds momentum toward the nose and sustains speed.
- Provisional `m0 = 0.55, k_s = 0.35, k_T = 0.10, m_min = 0.15`,
  `A_drift = 12 m/s^2`, `lateral_damping_drift_per_s = 3.0 rad/s`.
- Worked values at 20 m/s (`A_drift / v = 0.6 rad/s`): full countersteer and
  no throttle `m = 0.20`, 0.12 rad/s, radius 167 m; neutral steer, half
  throttle `m = 0.60`, 0.36 rad/s, 56 m; full steer-in and full throttle
  `m = 1.0`, 0.60 rad/s, 33 m.
- Fixture feasibility: the 120 m sweeper at 30 m/s needs `A_drift * m = 7.5`
  (`m = 0.625`); the 30 m hairpin at 18 m/s needs 10.8 (`m = 0.9`, full
  steer-in). Both are inside the limit, so drift no longer forces the
  0.28 rad/s operating speeds (33.6 and 8.4 m/s).

Predicates:

- **D1 `drift_rotation_steer_monotonic`**: from one drift state (20 m/s, slip
  -20 degrees, `b = 1`, `f = 1`, no longitudinal force or drag), the one-tick
  travel-rotation rate for `s` in {-1, -0.5, 0, 0.5, 1} strictly increases at
  `T` in {0, 0.5, 1}, and **each 0.5 steer step adds at least
  `0.15 * A_drift / v`** (recorded minimum; the provisional values give
  0.175). Throttle 0 to 1 at fixed steer adds at least `0.05 * A_drift / v`.
- Every sampled rate satisfies `v * omega <= A_drift * (1 + 1e-3)`, and full
  steer-in with full throttle reaches the limit within 1%.

## 4. Stability assist above 50 degrees of slip

`DriftPhaseModel` (unchanged) supplies `f = 1` for `|slip| <= 50` degrees and
a linear fall to 0.2 at 90 degrees under Standard assist while grounded, and
`f = 1` with assist off. The motor now applies it, only when `f < 1` and
`u >= 0` (forward hemisphere, the same domain as the tire correction):

```
S1  growing = (r * beta0 < 0)
    if growing:  r = f * r                  rotation that grows |slip| is reduced; countersteer never is
S2  only if growing, after the tire correction (beta2 = slip of the new velocity to the new nose):
    beta_lim = max(stability_slip_ceiling_deg, |beta0|)
    if |beta2| > beta_lim:  heading_new += beta2 - sign(beta2) * beta_lim
```

- S2 rotates only the nose back to the ceiling; the velocity is untouched. The
  reported yaw delta is the net heading change. A slip already above the
  ceiling (after an impact, say) is not snapped down; it just cannot grow.
- Forward hemisphere only (revision made during J15): `DriftPhaseModel`
  reports its floor factor (0.2) for any reversing car, because a reversing
  car's slip is near 180 degrees. Without the `u >= 0` guard the motor would
  damp ordinary reverse steering by 80%, and float noise between the two slip
  evaluations nudged the reversing nose. Restricting S2 to slip-growing ticks
  means a tick without such yaw is never adjusted.
- Provisional `stability_slip_ceiling_deg = 65`, between the 50 degree onset
  and a spin. Default 180 (inert).
- Cross-tuning constraint (mapper/J25, not checkable by the motor):
  `ceiling >= stability_start_deg + rad_to_deg(max_yaw_rate_rad_s * dt)`, so
  the one-tick lag of `f` (computed from the committed slip) cannot overshoot.
  2.8 rad/s gives 52.7 degrees.
- Applying S1 changes motion only where a caller passes `f < 1`, which
  `DriftPhaseModel` does only above 50 degrees with Standard assist.

Predicate:

- **S `stability_full_lock_ceiling`**: the real `DriftPhaseModel` (Standard
  assist) drives `b` and `f` from a handbrake tap at 25 m/s; `s = 1`, `T = 1`
  are then held. For 300 ticks (5 s) of `SUSTAINED`, every tick has
  `|slip| <= ceiling + 1e-3` degrees, the factor falls below 1, and the car
  stays grounded and sustained. Negative control: the same run with assist
  off exceeds `ceiling + 5` degrees. Steered reverse with `f = 0.2` is
  bit-identical to the `3e3061f` motor.

## 5. Surge top-speed cap and minimum qualification

### 5.1 Cap (motor, J15)

```
v_cap      = (engine.top_speed_kmh / 3.6) * (1 + 0.015 L_e)      ordinary upgraded top speed [m/s]
g_applied  = min(g, max(0, v_cap - u))     u = forward speed after this tick's ordinary forces
```

The grant never lifts forward speed above `v_cap` and never reduces a speed
already above it (drafting, downhill). Default `surge_speed_cap_m_s = INF`.

Predicates (**U `surge_speed_cap`**): below the cap the full grant applies,
bit-identical to an `INF` cap; at `u = v_cap - 0.3` a 0.5 m/s grant lands
exactly on the cap before drag; at or above the cap the grant is zero and
speed is not reduced.

### 5.2 Minimum qualification (SurgePolicy, J26)

A drift attempt arms when `DriftPhaseModel` enters `SUSTAINED` inside a tagged
signed turn zone whose sign matches the drift sign. A **qualifying tick** is
grounded, `SUSTAINED`, road-plane speed `>= 12 m/s`, slip in the matching
direction with `12 <= |slip| <= 40` degrees, and not contact-suppressed.

A clean exit (`STEERING_UNWIND_RECOVERY` with no wall or car contact during
the attempt) grants one surge only if all of these hold:

| Quantity | Minimum | Unit |
| --- | --- | --- |
| Accumulated qualifying time in the attempt (slip-band time, need not be continuous) | 0.5 (30 ticks) | s |
| Continuous grounded time ending at the exit | 0.6 (36 ticks) | s |
| Signed course-heading change (route tangent at exit minus at first qualifying tick, in the zone's direction) | 8 | deg |
| Valid forward progress during the attempt | 10 | m |

Plus: at most one grant per turn ID per lap; 2 s cooldown from the previous
trigger; no stacking (a trigger during an active ramp is refused); recovery or
contact immunity suppresses new grants until 10 m of valid travel and 0.5 s
contact-free. Straight-road weaving (no tagged zone or heading change below
8 degrees), donuts (progress below 10 m), reversing and wall grinding yield
zero grants. J26 predicates: weave gives 0 grants, a qualifying drift gives
exactly 1, no applied grant exceeds `v_cap`.

## 6. Surface multiplier semantics

A surface response has two values, both defined per surface ID in
route-local metadata or explicit surface collision bodies (never triangle
face indices):

| Field | Meaning | Range |
| --- | --- | --- |
| `lateral_grip_multiplier` `mu` | multiplies `lateral_accel_grip_m_s2` **and** `lateral_accel_drift_m_s2` | (0, 2] |
| `rolling_drag_add_m_s2` `a_add` | added to `drag_rolling` | >= 0 |

- Application is a pure per-tick tuning transform,
  `tuning_eff = tuning.for_surface(mu_eff, a_add_eff)`, done by the
  coordinator before `propose`. Every other field (yaw gains, alignment rates,
  yaw cap, acceleration curve, braking, drift entry and slip band) is
  unchanged. `for_surface(1, 0)` is field-identical to the input.
- Scaling grip and drift limits by the same `mu` keeps the drift/grip limit
  ratio, so gravel makes slides broader without secretly punishing drift.
- `mu_eff = mu_surface * car_modifier(surface)`; per-car modifiers (gravel
  identity) are explicit in the handling resource and identical for human and
  AI drivers. `a_add_eff = a_add_surface`, with dirt shoulders scaled by
  penetration depth (0 at the road edge to 1 at the shoulder's outer edge) so
  the slowdown is progressive.
- Transitions blend linearly over the authored transition zone (provisional
  2 m) from the support probe's surface pair.
- Provisional table: asphalt `(1.00, 0.0)`, gravel `(0.85, 0.4)`, dirt
  shoulder `(0.80, 2.0)` at full depth, sand/grass `(0.70, 5.0)`. Spray, rain
  decoration and road paint are asphalt (no hidden friction change).

Predicates (**F `surface_tuning_transform`**): identity transform gives a
field-equal copy and identical traces; `mu = 0.85` caps full-lock grip
lateral acceleration at `0.85 * A_grip` and keeps the drift/grip limit ratio;
`a_add > 0` lowers straight-line speed; invalid `mu` (<= 0, > 2, nonfinite)
or `a_add` (< 0, nonfinite) is refused with `null`.

## 7. Zero-steer invariance

**Z `zero_steer_bit_identical`**: with zero steer and zero lateral velocity,
every tick (position, velocity, heading, reverse flag and hold, displacement,
yaw delta) of the new motor equals the `3e3061f` motor exactly, with the
friction model active at the provisional values. Coverage: full throttle from
rest, partial throttle at a rotated heading, coast, braking into reverse and
reverse drive, surge grants below the cap, and drift blend 1 with stability
factor 0.5. The comparison oracle is a frozen copy of the `3e3061f` motor,
so the check is host-independent.

Consequence: every zero-steer measurement stays valid, including the M1.7
drag reconciliation (top speeds 211.91/221.87/229.85 km/h), the classic
calibration speed profiles (the calibration driver commands steer 0) and
straight-line acceleration and braking records.

## 8. Measurements this decision invalidates

These stay as history but must not be cited as evidence for the new model:

| Measurement | Where | Why invalid |
| --- | --- | --- |
| Handling comparison runs 2-6 (run 1 was already invalid through the drag units) | `tools/handling_comparison/README.md` "Measured results" | Grip was unlimited (no `A_grip`), so grip times are controller-limited only and every drift/grip ratio (run 6: 0.896-0.900 sweeper, 2.044-2.049 hairpin) compares against an unbounded grip line. Runs 3-6 drift legs ran on fixed-curvature drift; run 6 depended on `drift_per_s = 0.28` and the derived 33.6/8.4 m/s operating speeds, which this model supersedes. |
| Surge tables (run 4 and run 6) | same README, "Surge measurement" | No top-speed cap, no qualification, drift exit speeds set by the 0.28 rad/s operating point, and controller-suppressed post-exit speed. The 0.5/1.0/1.5 m/s choice must be re-measured (J39). |
| Hairpin drift | `tools/calibration_hairpin_physical_lab/` sustained drift line | Its 8.4 m/s cornering setpoint is `0.28 rad/s * 30 m`, valid only under fixed drift curvature. |
| Pure-motor slip probe numbers (mean 75.44, max 89.23 degrees) | `tools/handling_comparison/failure_probe.gd`, README run 6 | Recorded with unlimited grip and stability ignored; the probe passes `f = 1`, so its numbers are unchanged by the motor but no longer describe product handling. |
| M1.3 tuning pass (`lateral_damping.drift_per_s = 0.28` for all starters) | `tools/handling_comparison/README.md`, starter recipes | Superseded by section 3; J25 re-derives. |

Not invalidated by this decision: zero-steer straight-line evidence (section 7);
DriveLab and RaceSimulation steering traces while their tuning leaves the new
fields at their inert defaults, except where `f < 1` reached the motor in the
forward hemisphere (DriveLab runs above 50 degrees of slip under Standard
assist). The J15 evidence note (`docs/evidence/wave1-j07-j15-20261203.md`)
records that the current DriveLab suite and the handling comparison reproduce
unchanged on the J15 motor. Those traces change when J25/J26/J24 adopt recipe
values, and their digests must then be re-recorded.

## 9. What remains open

- Final per-car values, schema fields and mapper changes (J25).
- SurgePolicy implementation and DriveLab wiring of the cap and surfaces (J26).
- Race-backend adoption of blend, stability, surfaces and the per-tick
  surface transform (J16/J24).
- Limit-seeking grip and bounded drift comparison, surge candidate choice and
  the 5%/3% parity aims (J39).
- Human feel review of understeer, scrub and the hard stability ceiling (M1
  gate f); the ceiling is a guard, and a softer approach may follow feel
  review.
- Independent review of this record at the coordinator checkpoint.
