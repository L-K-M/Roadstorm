# J39 grip versus drift comparison (M1.7), 2026-12-06

Status: **bounded laboratory measurement, not M1 acceptance.** Scripted
controllers drove every run. No human play, game controller or physical pad was
used, and nothing here certifies feel or fun. No motor, car recipe or fixture
file was changed. The only `src/` change is the DriveLab surge-sample slip
sign fix in [Findings](#findings), made at the coordinator's request with a
regression test. The coefficient candidates in
[Scratch coefficient candidates](#scratch-coefficient-candidates) were measured
on in-memory copies only; the tuning decision belongs to the coordinator.

Revision 2, after the two independent checkpoint reviews: conclusions are
limited to this bounded controller and search, the mixed chain is an
exploratory proxy whose ten-clean-pair requirement is not met, the Tires item
is reclassified as a proposed design change, the scratch invariance check is a
per-tick trace identity check, and the DriveLab slip sign is fixed. Every measured comparison number is unchanged from round 1: a
recursive comparison of the two full summaries finds no value difference in
the 30 cells, the 45 scratch-candidate rows, the aims or the kinematic probe;
the only changed value is DriveLab's own surge grant in the qualification
probe (0 before the fix, 1 after).

Source state: a frozen `git archive` of shared `main` at `fa16ebb` plus the
J39 lab `tools/grip_drift_comparison/` (lab 1.1.0, controllers 1.0.0, summary
schema `roadstorm.grip_drift_comparison.summary.v2`). No production path the
lab uses changed between `4d02a9a` (round 1) and `fa16ebb`. Engine Godot
`4.7.2.stable.official.ed1daf0bf`, Jolt physics, fixed 60 Hz, headless, one
macOS host. Inputs: `docs/BENCHMARKS.md` "Handling fixtures",
`docs/GAME_DESIGN.md` "Handling and drift" and "Upgrades", the J07 decision
record [`m1-handling-model-decision-20261203.md`](m1-handling-model-decision-20261203.md)
and the committed `ArcadeMotor`, `DriftPhaseModel`, `CalibrationDriver`,
`SurgePolicy`, `GarageLoadout`, `DriveLab` and starter recipes.

## Result in brief

- **No candidate in this bounded controller and search met the 5% sweeper
  aim**, for any starter at stock or at the maximum representable loadout.
  The drift run is 11.56% to 17.33% slower than the grip run (median of ten
  clean equal-entry pairs per car and loadout). The cause is not isolated: the
  controller design, the search space, the hull-margin rule and the drift
  coefficients all bound the result, and no ablation separates them.
- **The M1.7 mixed-loop requirement is not met.** The lab's only mixed course
  is an open chain, not a lap, and it does not reach ten clean pairs for four
  of six car and loadout cells (the first full run failed 29 chain checks on
  clean pairs, clean surge legs and Jolt clean status; that result stands). As an exploratory proxy only, the clean chain
  pairs that exist are 21.72% to 28.03% slower for drift, far outside the 3%
  aim.
- Other corner classes, all with ten clean pairs: hairpin 16.61% to 25.02%,
  esses 16.29% to 20.54%, gravel 11.12% to 14.22%.
- **The exact gaps depend on the hull-margin rule.** The search prefers
  candidates with at least 0.3 m of whole-hull road margin. For example,
  on the Slidewinder stock hairpin the search selects an 8.384 s drift over a clean 8.049 s candidate whose margin is 0.165 m; at nominal entry that moves the delta from 24.84% to 19.86%. The nominal-entry effect of the rule on every cell is in
  [Hull-margin sensitivity](#hull-margin-sensitivity).
- **Slip band.** In every corner of every clean drift run the per-corner
  median sustained slip is inside 12-40 degrees (medians 17.1-26.7 degrees).
  Instantaneous sustained slip ranges from 9.4 to 30.7
  degrees; it dips below 12 degrees only on the hairpin, where the lowest
  in-band fraction of sustained ticks is 99.29% on the fixture and
  98.93% on the chain.
- **Surge has a measured, roughly linear effect and closes none of the gap.**
  On the stock sweeper the delta falls by 0.21-0.31 points at 0.5 m/s,
  0.41-0.60 at 1.0 m/s and 0.61-0.88 at 1.5 m/s; the two-exit esses gain
  about twice as much. The surge legs use DriveLab's controlled clean-exit
  grant, so they bound the benefit of a granted surge and do not test
  production qualification.
- Findings for the coordinator: the DriveLab surge-sample slip sign (fixed in
  this revision with a regression test), the route-local kinematic backend,
  the Chassis refusal, the absence of surface handling in production
  backends, and a proposed (not required) Tires design change
  ([Findings](#findings)).

## Method

### Fixtures

Each corner fixture is sampled at 1 m from the authored segment list of its
committed contract under `fixtures/handling/`, with that contract's rolling
entry speed. Every track carries a 150 m lab-owned straight runoff after the
authored finish for the exit and next-100 m records; elapsed time stops at the
authored finish.

| Fixture | Authored length | Corners | Entry speed | Surface | Body path |
| --- | --- | --- | --- | --- | --- |
| sweeper | 288.50 m | 90 degrees left, R 120 m | 30 m/s | asphalt | DriveLab sweeper bay |
| hairpin | 154.25 m | 180 degrees left, R 30 m | 18 m/s | asphalt | DriveLab hairpin bay |
| esses | 256.14 m | 60 degrees left then 60 degrees right, R 65 m, 20 m apart | 25 m/s | asphalt | open flat ground |
| gravel | 288.50 m | 90 degrees left, R 120 m, gravel from 80 to 160 m | 30 m/s | asphalt and gravel | DriveLab gravel bay |
| mixed chain (exploratory) | 987.37 m | the four fixtures in the order sweeper, esses, gravel, hairpin | 30 m/s | as authored | open flat ground |

All widths are 12 m. The gravel sector uses the J07 section 6 provisional pair
(`lateral_grip_multiplier` 0.85, `rolling_drag_add_m_s2` 0.4) through the
committed `MotorTuning.for_surface`, blended linearly over a 2 m transition.
The starter recipes declare no per-car surface modifier. The mixed chain is
not a committed fixture and not a lap: concatenated in any order, the four
authored segment lists end away from their start (checked for every cyclic
order in a scratch geometry script), so no closed loop exists with exactly
these segments. Sweeper-first, this is the only order whose path does not
cross itself (closest approach of non-adjacent parts 58.6 m).

### Cars and loadouts

The three starters (Comet `car.balanced_starter`, Sparrow, Slidewinder, recipe
revision 0.2.0) at stock through the Practice/DriveLab mapping
(`HandlingRecipeMapper`, then `RaceRecipeTuning.from_handling`, surge cap at the
declared top speed), and at the maximum loadout the committed rules can
represent, Engine 2 / Tires 2 / Chassis 0, through `GarageLoadout.apply_to_motor`.
Chassis is refused (see [Findings](#findings)), so the matrix does not cover
full maximum upgrades. The drift phase tuning is the DriveLab laboratory
tuning with the recovery blend taken from `drift_exit_blend_time_s`, as
`RaceSimulation` does.

### Line family and controllers

Both styles share one line family, one speed law and the committed
`CalibrationDriver` pursuit. The line is a lateral offset from the centerline
inside `usage * (half width - 1.2 m)`, relaxed toward minimum curvature; usage
0 is the centerline. The speed profile is `v = sqrt(a / |kappa_line|)` with a
fixed 7.5 m/s^2 braking envelope, below every starter's authored braking. Each
style has one searched speed-profile parameter `a` and one searched line
usage. `a` sets the controller's target speeds; it is not a measurement of the
car's lateral capability. Neither controller reads a car coefficient.

- **Grip:** pursuit steering on the line; throttle and brake track the profile.
- **Drift:** grip driving between corners. A one-tick handbrake tap with full
  steer into the turn fires 0.2 s before the authored corner entry. While the
  drift model is in ENTRY or SUSTAINED, steering holds the nose 25 degrees
  inside the travel direction plus a pursuit correction bounded to 0.09 rad,
  and never drops below |steer| 0.22, so a held drift is never read as an
  unwind. Throttle steers the line around the profile: more when the car is
  wide, less when it is tight. When the nose reaches the corner's exit heading
  the controller unwinds below the 0.2 unwind threshold and drives the rest of
  the corner in grip without the drift profile cap. These fixed choices are
  part of the result: the search varies only `a` and line usage.

### Search budget

One search per style, car, loadout and track with an identical schedule: line
usage in {0, 0.5, 0.9}; for each usage a coarse grid of `a` in
{5, 6, 7, 8, 9, 10, 11, 12, 14, 16, 18, 21, 25} m/s^2, then refinement at
plus and minus 0.5 and then 0.25 around the best acceptable candidate. That is
51 runs per style, checked equal for every cell. A candidate is acceptable
when it is clean with at least 0.3 m of whole-hull road margin; the fastest
acceptable candidate is selected, and the fastest clean candidate without the
margin is used only when none is acceptable. The rule is the same for both
styles but not neutral in effect (see
[Hull-margin sensitivity](#hull-margin-sensitivity)). If the selected
candidate is not clean on all ten paired entries, that style falls back to its
next ranked candidate, at most four times, under the same rule for both
styles. Five of the 24 fixture cells used a drift fallback (sweeper Sparrow stock, hairpin Slidewinder max, esses Comet max, esses Sparrow stock, esses Sparrow max); no grip fallbacks were needed.

### Paired runs and clean runs

Ten pairs per cell. Pair `k` gives both styles the same entry perturbation:
pair 0 is the nominal fixture entry, the others offset the lateral position by
up to 0.25 m, the heading by up to 0.5 degrees and the speed by up to 0.3 m/s.
A run is clean when it finishes with a finite state, no controller or motor
refusal, no wall or car contact, no spin (|slip| above 65 degrees while
drifting) and the whole rotated hull (1.8 m by 3.8 m) on the road surface at
every tick up to 50 m past the finish. A drift run must also enter, sustain at
least 30 ticks and recover in every corner. No run uses a reset or respawn.

### Measured backends

- **Motor path** (every reported number): a lab-owned world-frame integration
  of the committed pure kernels `DriftPhaseModel.propose`,
  `MotorTuning.for_surface`, `ArcadeMotor.propose` and the surge curve.
- **Jolt/DriveLab cross-check:** every paired run is repeated on the committed
  `DriveLab` scene (Jolt `CharacterBody3D` through `MotorBodyAdapter`).
- **`RaceSimulation` kinematic default:** probed only, because its route-local
  frame does not represent world-frame cornering against course curvature
  ([Findings](#findings)).

## Results

### Grip versus drift elapsed time

Delta is `(drift - grip) / grip` per pair, median over the clean pairs with the
range in brackets. Corner exit speed is taken at the last corner's exit gate.
Next 100 m is the time over the 100 m after the last corner exit. "Grip usage,
a" and "Drift usage, a" are the selected search parameters. The mixed-chain
rows are the exploratory proxy, over clean pairs only.

| Fixture | Car | Loadout | Clean pairs | Grip s | Drift s | Delta % median (range) | Corner exit m/s, grip / drift | Next 100 m s, grip / drift | Grip usage, a | Drift usage, a | Fallbacks grip / drift |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| sweeper | Comet | stock | 10/10 | 7.252 | 8.202 | 13.06 (12.90 to 13.24) | 43.4 / 39.4 | 2.217 / 2.391 | 0.5, 14.25 | 0, 9 | 0 / 0 |
| sweeper | Comet | max | 10/10 | 7.215 | 8.268 | 14.61 (14.30 to 14.84) | 43.6 / 39.5 | 2.203 / 2.373 | 0.5, 14.25 | 0, 8.75 | 0 / 0 |
| sweeper | Sparrow | stock | 10/10 | 7.271 | 8.110 | 11.56 (11.50 to 11.67) | 43.9 / 39.4 | 2.212 / 2.410 | 0.5, 15.5 | 0, 9.75 | 0 / 1 |
| sweeper | Sparrow | max | 10/10 | 7.209 | 8.105 | 12.44 (12.39 to 12.62) | 44.3 / 39.7 | 2.192 / 2.386 | 0.5, 15.5 | 0, 9.5 | 0 / 0 |
| sweeper | Slidewinder | stock | 10/10 | 7.227 | 8.437 | 16.69 (16.53 to 17.19) | 43.1 / 38.9 | 2.225 / 2.398 | 0.5, 16.5 | 0, 8.25 | 0 / 0 |
| sweeper | Slidewinder | max | 10/10 | 7.171 | 8.411 | 17.33 (16.83 to 17.52) | 43.6 / 39.2 | 2.208 / 2.373 | 0.5, 21 | 0, 8.25 | 0 / 0 |
| hairpin | Comet | stock | 10/10 | 6.622 | 7.882 | 19.01 (18.82 to 19.12) | 24.6 / 23.4 | 3.233 / 3.326 | 0.5, 13.5 | 0, 8.25 | 0 / 0 |
| hairpin | Comet | max | 10/10 | 6.592 | 7.840 | 18.93 (18.84 to 19.17) | 24.8 / 23.7 | 3.186 / 3.267 | 0.5, 13.5 | 0, 8.25 | 0 / 0 |
| hairpin | Sparrow | stock | 10/10 | 6.582 | 7.676 | 16.61 (16.52 to 16.75) | 24.4 / 23.4 | 3.298 / 3.383 | 0.5, 14 | 0, 9 | 0 / 0 |
| hairpin | Sparrow | max | 10/10 | 6.551 | 7.644 | 16.68 (16.50 to 16.79) | 24.7 / 23.7 | 3.246 / 3.329 | 0.5, 13.75 | 0, 9 | 0 / 0 |
| hairpin | Slidewinder | stock | 10/10 | 6.716 | 8.385 | 24.85 (24.72 to 24.93) | 24.3 / 20.5 | 3.239 / 3.527 | 0.5, 13.25 | 0, 7.5 | 0 / 0 |
| hairpin | Slidewinder | max | 10/10 | 6.685 | 8.358 | 25.02 (24.65 to 25.09) | 24.6 / 20.7 | 3.189 / 3.469 | 0.5, 13.25 | 0, 7.5 | 0 / 1 |
| esses | Comet | stock | 10/10 | 7.416 | 8.712 | 17.42 (17.20 to 18.01) | 36.0 / 30.4 | 2.638 / 2.849 | 0.5, 24.75 | 0.5, 7.75 | 0 / 0 |
| esses | Comet | max | 10/10 | 7.365 | 8.705 | 18.20 (17.77 to 19.00) | 36.4 / 30.4 | 2.624 / 2.831 | 0.5, 24.75 | 0.5, 7.75 | 0 / 1 |
| esses | Sparrow | stock | 10/10 | 7.260 | 8.443 | 16.29 (15.29 to 16.84) | 38.5 / 31.6 | 2.507 / 2.813 | 0.5, 25.25 | 0.5, 8.75 | 0 / 1 |
| esses | Sparrow | max | 10/10 | 7.202 | 8.472 | 17.93 (17.50 to 18.50) | 38.9 / 31.3 | 2.485 / 2.817 | 0.5, 25.25 | 0.5, 8.5 | 0 / 1 |
| esses | Slidewinder | stock | 10/10 | 7.369 | 8.851 | 20.10 (19.48 to 20.58) | 36.6 / 30.1 | 2.552 / 2.861 | 0.5, 18.75 | 0.5, 7.25 | 0 / 0 |
| esses | Slidewinder | max | 10/10 | 7.330 | 8.834 | 20.54 (20.17 to 20.79) | 36.9 / 30.2 | 2.532 / 2.833 | 0.5, 18.75 | 0.5, 7.25 | 0 / 0 |
| gravel | Comet | stock | 10/10 | 7.494 | 8.356 | 11.49 (11.36 to 11.68) | 41.6 / 39.3 | 2.292 / 2.392 | 0.5, 12.5 | 0, 8.5 | 0 / 0 |
| gravel | Comet | max | 10/10 | 7.459 | 8.321 | 11.55 (11.32 to 11.60) | 41.8 / 39.7 | 2.274 / 2.367 | 0.5, 12.5 | 0, 8.5 | 0 / 0 |
| gravel | Sparrow | stock | 10/10 | 7.460 | 8.298 | 11.24 (11.21 to 11.34) | 41.8 / 38.9 | 2.299 / 2.429 | 0.5, 14.25 | 0, 9 | 0 / 0 |
| gravel | Sparrow | max | 10/10 | 7.431 | 8.258 | 11.12 (11.02 to 11.22) | 41.7 / 39.4 | 2.295 / 2.402 | 0.5, 14.25 | 0, 9 | 0 / 0 |
| gravel | Slidewinder | stock | 10/10 | 7.433 | 8.490 | 14.22 (14.10 to 14.41) | 41.7 / 39.2 | 2.300 / 2.387 | 0.5, 14 | 0, 8 | 0 / 0 |
| gravel | Slidewinder | max | 10/10 | 7.486 | 8.393 | 12.16 (11.96 to 12.46) | 41.1 / 39.3 | 2.290 / 2.366 | 0.5, 12.75 | 0.5, 6.75 | 0 / 0 |
| mixed_chain (exploratory) | Comet | stock | 10/10 | 27.929 | 34.585 | 23.83 (23.82 to 23.89) | 22.2 / 23.3 | 3.397 / 3.327 | 0.5, 14.75 | 0, 8.25 | 0 / 0 |
| mixed_chain (exploratory) | Comet | max | 10/10 | 27.821 | 34.471 | 23.90 (23.84 to 23.95) | 22.4 / 23.7 | 3.349 / 3.269 | 0.5, 14.75 | 0, 8.25 | 0 / 0 |
| mixed_chain (exploratory) | Sparrow | stock | 7/10 | 27.589 | 33.589 | 21.72 (21.66 to 21.75) | 23.6 / 23.4 | 3.356 / 3.389 | 0.5, 14.75 | 0, 9 | 0 / 0 |
| mixed_chain (exploratory) | Sparrow | max | 4/10 | 27.461 | 33.462 | 21.86 (21.85 to 21.90) | 23.8 / 23.6 | 3.308 / 3.333 | 0.5, 14.75 | 0, 9 | 0 / 0 |
| mixed_chain (exploratory) | Slidewinder | stock | 6/10 | 28.369 | 36.302 | 27.96 (27.94 to 27.97) | 24.3 / 20.5 | 3.240 / 3.525 | 0.5, 12.75 | 0, 7.5 | 0 / 1 |
| mixed_chain (exploratory) | Slidewinder | max | 8/10 | 28.256 | 36.169 | 28.03 (27.92 to 28.08) | 24.6 / 20.9 | 3.190 / 3.456 | 0.5, 12.75 | 0, 7.5 | 0 / 0 |

On the sweeper the grip run accelerates through the corner (Comet stock:
35.3 m/s at the entry gate, 43.4 m/s at the exit gate), while the stock drift
runs enter at 32.7-34.3 m/s and leave at 38.9-39.4 m/s. On the hairpin the
stock drift runs reach the corner 6.6-8.0 m/s slower than grip (16.9-18.0
against 24.6-25.0 m/s): their selected profile allows only about 15-16 m/s on
the 30 m radius, and their minimum speed is 14.8-16.4 m/s.

### Hull-margin sensitivity

Nominal entry only (pair 0, one run per style): the delta with each style's
selected candidate, against the delta with each style's fastest clean search
candidate regardless of margin. These alternatives were not run through the
ten pairs, so they are indicative only. Where the fastest clean candidate has
at least 0.3 m of margin and still differs from the selection, the paired
stage rejected it because it was unclean on a perturbed entry (the fallback
rule), not the margin rule.

| Fixture | Car | Loadout | Selected: grip s / drift s / delta % | Fastest clean any margin: grip s (margin m) / drift s (margin m) / delta % |
| --- | --- | --- | --- | --- |
| sweeper | Comet | stock | 7.252 / 8.200 / 13.06 | 7.252 (1.42) / 8.200 (0.66) / 13.06 |
| sweeper | Comet | max | 7.215 / 8.268 / 14.60 | 7.215 (1.41) / 8.174 (0.24) / 13.30 |
| sweeper | Sparrow | stock | 7.271 / 8.110 / 11.54 | 7.271 (1.33) / 8.086 (0.40) / 11.22 |
| sweeper | Sparrow | max | 7.209 / 8.105 / 12.43 | 7.209 (1.33) / 8.105 (1.49) / 12.43 |
| sweeper | Slidewinder | stock | 7.227 / 8.433 / 16.70 | 7.227 (1.56) / 8.306 (0.01) / 14.94 |
| sweeper | Slidewinder | max | 7.171 / 8.414 / 17.34 | 7.171 (1.56) / 8.414 (2.09) / 17.34 |
| hairpin | Comet | stock | 6.622 / 7.881 / 19.02 | 6.622 (1.39) / 7.881 (1.08) / 19.02 |
| hairpin | Comet | max | 6.592 / 7.839 / 18.93 | 6.592 (1.38) / 7.839 (1.11) / 18.93 |
| hairpin | Sparrow | stock | 6.582 / 7.676 / 16.61 | 6.582 (1.26) / 7.676 (0.95) / 16.61 |
| hairpin | Sparrow | max | 6.551 / 7.644 / 16.69 | 6.551 (1.27) / 7.644 (0.87) / 16.69 |
| hairpin | Slidewinder | stock | 6.716 / 8.384 / 24.84 | 6.716 (1.51) / 8.049 (0.16) / 19.86 |
| hairpin | Slidewinder | max | 6.685 / 8.361 / 25.06 | 6.685 (1.51) / 7.827 (0.56) / 17.08 |
| esses | Comet | stock | 7.416 / 8.693 / 17.21 | 7.416 (1.40) / 8.693 (0.86) / 17.21 |
| esses | Comet | max | 7.365 / 8.705 / 18.19 | 7.365 (1.38) / 8.428 (0.53) / 14.44 |
| esses | Sparrow | stock | 7.260 / 8.447 / 16.36 | 7.260 (1.29) / 8.327 (0.72) / 14.69 |
| esses | Sparrow | max | 7.202 / 8.471 / 17.62 | 7.202 (0.81) / 8.328 (0.83) / 15.64 |
| esses | Slidewinder | stock | 7.369 / 8.851 / 20.11 | 7.369 (0.99) / 8.851 (0.91) / 20.11 |
| esses | Slidewinder | max | 7.330 / 8.839 / 20.58 | 7.330 (0.42) / 8.839 (0.89) / 20.58 |
| gravel | Comet | stock | 7.494 / 8.354 / 11.49 | 7.494 (1.59) / 8.354 (0.35) / 11.49 |
| gravel | Comet | max | 7.459 / 8.321 / 11.56 | 7.459 (1.58) / 8.321 (0.47) / 11.56 |
| gravel | Sparrow | stock | 7.460 / 8.298 / 11.24 | 7.460 (1.53) / 8.298 (0.60) / 11.24 |
| gravel | Sparrow | max | 7.431 / 8.258 / 11.12 | 7.431 (1.53) / 8.258 (0.40) / 11.12 |
| gravel | Slidewinder | stock | 7.433 / 8.489 / 14.22 | 7.418 (0.11) / 8.359 (0.24) / 12.69 |
| gravel | Slidewinder | max | 7.486 / 8.394 / 12.13 | 7.486 (1.71) / 8.394 (0.40) / 12.13 |
| mixed_chain (exploratory) | Comet | stock | 27.929 / 34.584 / 23.83 | 27.929 (1.25) / 34.584 (0.09) / 23.83 |
| mixed_chain (exploratory) | Comet | max | 27.821 / 34.472 / 23.90 | 27.821 (1.25) / 34.472 (0.02) / 23.90 |
| mixed_chain (exploratory) | Sparrow | stock | 27.589 / 33.582 / 21.72 | 27.589 (1.12) / 33.582 (0.04) / 21.72 |
| mixed_chain (exploratory) | Sparrow | max | 27.461 / 33.462 / 21.85 | 27.461 (0.78) / 33.462 (0.00) / 21.85 |
| mixed_chain (exploratory) | Slidewinder | stock | 28.369 / 36.301 / 27.96 | 28.369 (1.48) / 35.400 (0.07) / 24.78 |
| mixed_chain (exploratory) | Slidewinder | max | 28.256 / 36.190 / 28.08 | 28.256 (1.48) / 36.190 (0.06) / 28.08 |

### Slip band

Over the SUSTAINED ticks of every clean drift run, per corner: the median of the
per-run median |slip|, the lowest and highest instantaneous |slip|, the lowest
fraction of ticks inside 12-40 degrees and the fewest sustained ticks.

| Fixture | Car | Loadout | Median slip per corner, deg | Sustained slip range, deg | Min in-band fraction | Min sustained ticks | Held |
| --- | --- | --- | --- | --- | --- | --- | --- |
| sweeper | Comet | stock | 24.3 | 15.5 to 30.7 | 1.00 | 244 | yes |
| sweeper | Comet | max | 23.6 | 15.6 to 30.0 | 1.00 | 247 | yes |
| sweeper | Sparrow | stock | 23.1 | 16.5 to 30.4 | 1.00 | 238 | yes |
| sweeper | Sparrow | max | 23.5 | 16.5 to 30.6 | 1.00 | 239 | yes |
| sweeper | Slidewinder | stock | 23.7 | 13.8 to 30.4 | 1.00 | 254 | yes |
| sweeper | Slidewinder | max | 23.7 | 13.8 to 30.5 | 1.00 | 254 | yes |
| hairpin | Comet | stock | 17.4 | 9.5 to 27.9 | 0.99 | 291 | yes |
| hairpin | Comet | max | 17.4 | 9.5 to 27.9 | 0.99 | 291 | yes |
| hairpin | Sparrow | stock | 17.1 | 9.5 to 27.7 | 0.99 | 281 | yes |
| hairpin | Sparrow | max | 17.1 | 9.5 to 27.8 | 0.99 | 280 | yes |
| hairpin | Slidewinder | stock | 17.5 | 9.7 to 25.8 | 0.99 | 308 | yes |
| hairpin | Slidewinder | max | 17.5 | 9.8 to 26.0 | 0.99 | 308 | yes |
| esses | Comet | stock | 24.8 / 25.5 | 15.2 to 30.0 | 1.00 | 96 | yes |
| esses | Comet | max | 24.8 / 25.3 | 15.2 to 29.8 | 1.00 | 97 | yes |
| esses | Sparrow | stock | 24.8 / 26.0 | 16.3 to 30.3 | 1.00 | 90 | yes |
| esses | Sparrow | max | 24.8 / 25.7 | 16.3 to 29.7 | 1.00 | 93 | yes |
| esses | Slidewinder | stock | 24.8 / 25.5 | 13.5 to 29.9 | 1.00 | 96 | yes |
| esses | Slidewinder | max | 24.8 / 25.4 | 13.5 to 29.9 | 1.00 | 98 | yes |
| gravel | Comet | stock | 24.2 | 15.5 to 30.6 | 1.00 | 253 | yes |
| gravel | Comet | max | 24.1 | 15.5 to 30.6 | 1.00 | 250 | yes |
| gravel | Sparrow | stock | 23.7 | 16.6 to 30.6 | 1.00 | 248 | yes |
| gravel | Sparrow | max | 23.7 | 16.6 to 30.6 | 1.00 | 248 | yes |
| gravel | Slidewinder | stock | 24.1 | 13.7 to 30.7 | 1.00 | 259 | yes |
| gravel | Slidewinder | max | 26.7 | 13.6 to 30.7 | 1.00 | 254 | yes |
| mixed_chain (exploratory) | Comet | stock | 22.0 / 19.8 / 19.6 / 23.1 / 17.4 | 9.5 to 30.1 | 0.99 | 116 | yes |
| mixed_chain (exploratory) | Comet | max | 22.0 / 19.8 / 19.6 / 23.1 / 17.4 | 9.5 to 30.2 | 0.99 | 116 | yes |
| mixed_chain (exploratory) | Sparrow | stock | 22.2 / 20.0 / 19.6 / 24.0 / 17.1 | 9.4 to 30.6 | 0.99 | 112 | yes |
| mixed_chain (exploratory) | Sparrow | max | 22.3 / 20.0 / 19.6 / 24.0 / 17.1 | 9.4 to 30.6 | 0.99 | 111 | yes |
| mixed_chain (exploratory) | Slidewinder | stock | 20.5 / 19.7 / 19.6 / 22.2 / 17.5 | 9.9 to 27.5 | 0.99 | 119 | yes |
| mixed_chain (exploratory) | Slidewinder | max | 20.5 / 19.8 / 19.6 / 22.4 / 17.5 | 9.9 to 28.0 | 0.99 | 119 | yes |

### Surge candidates

The drift style repeats its ten runs with the DriveLab surge episode at each
candidate (0.5 s ramp, 2 s cooldown, top-speed cap), granted on each clean
steering-unwind exit as in DriveLab's controlled test mode. Delta here is the
median drift time against the median grip time, so the 0 m/s column can
differ from the paired median above by a few hundredths of a point. Speed is
the median 1 s after the last drift exit; next 100 m is measured from that
exit.

| Fixture | Car | Loadout | Delta %, 0 / 0.5 / 1.0 / 1.5 m/s | Speed 1 s after drift exit, m/s | Next 100 m after drift exit, s | Clean runs |
| --- | --- | --- | --- | --- | --- | --- |
| sweeper | Comet | stock | 13.09 / 12.88 / 12.68 / 12.49 | 38.53 / 38.80 / 39.06 / 39.31 | 2.543 / 2.528 / 2.514 / 2.500 | 10 / 10 / 10 / 10 |
| sweeper | Comet | max | 14.60 / 14.30 / 14.05 / 13.82 | 38.53 / 38.95 / 39.31 / 39.62 | 2.554 / 2.532 / 2.513 / 2.496 | 10 / 10 / 10 / 10 |
| sweeper | Sparrow | stock | 11.54 / 11.28 / 11.03 / 10.79 | 38.67 / 39.02 / 39.36 / 39.69 | 2.548 / 2.529 / 2.511 / 2.493 | 10 / 10 / 10 / 10 |
| sweeper | Sparrow | max | 12.44 / 12.17 / 11.91 / 11.66 | 38.92 / 39.29 / 39.63 / 39.97 | 2.533 / 2.514 / 2.496 / 2.478 | 10 / 10 / 10 / 10 |
| sweeper | Slidewinder | stock | 16.75 / 16.44 / 16.15 / 15.87 | 37.87 / 38.30 / 38.70 / 39.09 | 2.592 / 2.569 / 2.548 / 2.528 | 10 / 10 / 10 / 10 |
| sweeper | Slidewinder | max | 17.29 / 16.99 / 16.71 / 16.43 | 38.12 / 38.54 / 38.94 / 39.33 | 2.574 / 2.552 / 2.531 / 2.511 | 10 / 10 / 10 / 10 |
| hairpin | Comet | stock | 19.03 / 18.74 / 18.45 / 18.17 | 26.27 / 26.70 / 27.13 / 27.56 | 3.446 / 3.412 / 3.378 / 3.345 | 10 / 10 / 10 / 10 |
| hairpin | Comet | max | 18.93 / 18.65 / 18.37 / 18.10 | 26.80 / 27.22 / 27.65 / 28.08 | 3.385 / 3.353 / 3.320 / 3.288 | 10 / 10 / 10 / 10 |
| hairpin | Sparrow | stock | 16.62 / 16.32 / 16.04 / 15.76 | 26.14 / 26.56 / 26.99 / 27.42 | 3.484 / 3.449 / 3.414 / 3.379 | 10 / 10 / 10 / 10 |
| hairpin | Sparrow | max | 16.69 / 16.40 / 16.12 / 15.85 | 26.62 / 27.05 / 27.47 / 27.90 | 3.426 / 3.392 / 3.358 / 3.325 | 10 / 10 / 10 / 10 |
| hairpin | Slidewinder | stock | 24.85 / 24.48 / 24.13 / 23.78 | 23.27 / 23.72 / 24.17 / 24.61 | 3.721 / 3.681 / 3.642 / 3.603 | 10 / 10 / 10 / 10 |
| hairpin | Slidewinder | max | 25.03 / 24.68 / 24.33 / 24.00 | 23.63 / 24.08 / 24.53 / 24.97 | 3.665 / 3.627 / 3.589 / 3.552 | 10 / 10 / 10 / 10 |
| esses | Comet | stock | 17.46 / 16.93 / 16.39 / 15.89 | 31.30 / 31.71 / 32.21 / 32.63 | 3.037 / 3.009 / 2.976 / 2.949 | 10 / 10 / 10 / 10 |
| esses | Comet | max | 18.20 / 17.70 / 17.26 / 16.62 | 31.25 / 31.74 / 32.12 / 32.69 | 3.032 / 3.000 / 2.976 / 2.938 | 10 / 10 / 10 / 10 |
| esses | Sparrow | stock | 16.29 / 15.65 / 15.17 / 14.62 | 32.42 / 32.95 / 33.41 / 33.90 | 2.966 / 2.930 / 2.901 / 2.870 | 10 / 10 / 10 / 10 |
| esses | Sparrow | max | 17.64 / 17.08 / 16.54 / 16.12 | 32.17 / 32.61 / 33.16 / 33.55 | 2.979 / 2.950 / 2.913 / 2.889 | 10 / 10 / 10 / 10 |
| esses | Slidewinder | stock | 20.11 / 19.49 / 18.78 / 18.27 | 30.83 / 31.33 / 31.92 / 32.35 | 3.067 / 3.032 / 2.992 / 2.964 | 10 / 10 / 10 / 10 |
| esses | Slidewinder | max | 20.52 / 19.78 / 19.19 / 18.70 | 30.94 / 31.55 / 32.10 / 32.53 | 3.050 / 3.008 / 2.972 / 2.944 | 10 / 10 / 10 / 10 |
| gravel | Comet | stock | 11.52 / 11.27 / 11.03 / 10.81 | 38.49 / 38.83 / 39.15 / 39.45 | 2.557 / 2.538 / 2.520 / 2.504 | 10 / 10 / 10 / 10 |
| gravel | Comet | max | 11.56 / 11.33 / 11.10 / 10.89 | 38.80 / 39.12 / 39.41 / 39.70 | 2.534 / 2.517 / 2.500 / 2.485 | 10 / 10 / 10 / 10 |
| gravel | Sparrow | stock | 11.24 / 10.95 / 10.66 / 10.39 | 38.20 / 38.62 / 39.02 / 39.41 | 2.580 / 2.558 / 2.537 / 2.517 | 10 / 10 / 10 / 10 |
| gravel | Sparrow | max | 11.12 / 10.84 / 10.58 / 10.32 | 38.62 / 39.02 / 39.40 / 39.77 | 2.553 / 2.532 / 2.512 / 2.493 | 10 / 10 / 10 / 10 |
| gravel | Slidewinder | stock | 14.22 / 13.94 / 13.67 / 13.40 | 38.19 / 38.58 / 38.96 / 39.34 | 2.572 / 2.551 / 2.531 / 2.511 | 10 / 10 / 10 / 10 |
| gravel | Slidewinder | max | 12.12 / 11.82 / 11.53 / 11.24 | 38.17 / 38.60 / 39.03 / 39.46 | 2.571 / 2.549 / 2.527 / 2.505 | 10 / 10 / 10 / 10 |
| mixed_chain (exploratory) | Comet | stock | 23.83 / 23.46 / 23.11 / 22.74 | 26.25 / 26.68 / 27.11 / 27.56 | 3.448 / 3.414 / 3.380 / 3.345 | 10 / 9 / 5 / 3 |
| mixed_chain (exploratory) | Comet | max | 23.90 / 23.58 / 23.22 / 22.92 | 26.79 / 27.20 / 27.63 / 28.05 | 3.386 / 3.355 / 3.322 / 3.291 | 10 / 7 / 9 / 3 |
| mixed_chain (exploratory) | Sparrow | stock | 21.75 / 21.36 / 20.96 / 20.64 | 26.06 / 26.52 / 26.95 / 27.29 | 3.491 / 3.453 / 3.418 / 3.391 | 7 / 2 / 4 / 4 |
| mixed_chain (exploratory) | Sparrow | max | 21.86 / 21.48 / 21.11 / n/a | 26.53 / 26.95 / 27.38 / n/a | 3.434 / 3.401 / 3.366 / n/a | 4 / 9 / 3 / 0 |
| mixed_chain (exploratory) | Slidewinder | stock | 27.96 / 27.58 / 27.13 / 26.78 | 23.25 / 23.77 / 24.24 / 24.60 | 3.723 / 3.677 / 3.635 / 3.605 | 6 / 7 / 7 / 6 |
| mixed_chain (exploratory) | Slidewinder | max | 28.00 / 27.62 / 27.27 / 26.88 | 23.77 / 24.23 / 24.67 / 25.13 | 3.651 / 3.612 / 3.576 / 3.538 | 8 / 7 / 5 / 4 |

Every positive surge candidate triggered exactly once per drift corner in every run (once on the single-corner fixtures, twice on the esses, five times on the chain). One second after the last drift exit the stock sweeper drift is
0.27-0.43 m/s (0.5 m/s candidate), 0.53-0.83 m/s (1.0 m/s candidate) and 0.79-1.22 m/s (1.5 m/s candidate) faster than without surge. The effect on the fixture delta is
close to linear in the candidate and grows with the number of exits. No
candidate brings drift near grip. On the mixed chain a surge changes the entry
speed into the next corner, and the drift's clean count changes with it.

### Mixed chain (exploratory proxy)

The M1.7 mixed-loop requirement (`docs/BENCHMARKS.md` "Handling fixtures":
ten clean paired runs and a mixed-loop target) is **not met**. The first full
run applied the fixture requirements to the chain and failed 29 chain checks
(clean pairs, clean surge legs and Jolt clean status); that result is the
canonical one. The lab now reports the chain leg as an exploratory case,
`mixed_chain_exploratory`, that applies the same criteria but is excluded from
pass/fail: 96 observations, 29 unmet, plus
18 observations and 0 unmet in the exploratory scratch-candidate case. The chain is also an
open chain, not a lap, so even ten clean pairs would not be a lap result.

What the proxy shows: one line usage and one `a` per style must serve five
different corners. Grip is clean on every chain pair. The fastest clean drift
candidates have only 0.00-0.09 m of hull margin, all at line usage 0. In the
failing Sparrow stock pair examined in round 1 (lateral entry offset
-0.25 m) the hull crosses the inside edge by 0.06 m at the unwind point of the
second esses corner. A scratch attempt to compose the chain from each
fixture's own selected parameters (Sparrow stock, nominal entry) was not clean
either, for grip or drift. The clean chain pairs that exist (4 to 10 of 10
per cell) are all more than 20 points slower for drift; they exclude the
failed drift pairs and establish neither mixed-lap parity nor robustness.

### Jolt/DriveLab cross-check

Every paired run (20 per cell) was repeated on DriveLab.

| Fixture | Runs per cell | Max elapsed difference, s (over cells) | Clean-status mismatches (cells) |
| --- | --- | --- | --- |
| sweeper | 20 | 0.000134 | none |
| hairpin | 20 | 0.000050 | none |
| esses | 20 | 0.008272 | none |
| gravel | 20 | 0.001261 | none |
| mixed_chain (exploratory) | 20 | 0.004712 | Sparrow stock: 1; Sparrow max: 1; Slidewinder stock: 1 |

On the four fixtures every run has the same clean status on both paths and
every elapsed difference is within the one-tick tolerance (16.7 ms). The esses
and the chain run on open flat ground, where the DriveLab flat-ground contract
carries `grounded` without a support query, so they exercise the body sweep
and commit only. On the chain some drift runs that pass within a few
centimetres of the road edge change clean status between the two paths.

### Aims

| Aim | Measured | Verdict |
| --- | --- | --- |
| Sweeper within 5%, stock | 11.56% to 16.69% | not met by any candidate in this controller and search |
| Sweeper within 5%, maximum representable loadout | 12.44% to 17.33% | not met by any candidate in this controller and search |
| Mixed loop: ten clean pairs | 4 to 10 of 10 on the open chain (run 1: 29 chain checks failed) | not met |
| Mixed loop within 3% | exploratory proxy only: 21.72% to 27.96% stock, 21.86% to 28.03% max, over clean pairs | not established; the proxy is far outside 3% |
| Drift slip band 12-40 degrees | per-corner medians 17.1-26.7 degrees; instantaneous 9.4-30.7 degrees | medians held in every clean run |
| Ten clean paired runs per fixture and car | 10/10 in all 24 fixture cells | met |

## What the data does and does not show

It shows that, with this drift controller, this line family, this search and
this hull-margin rule, the selected drift runs are 11.12% to 25.02%
slower than the selected grip runs on the four fixtures, consistently
across ten entry perturbations and on both the motor and the Jolt/DriveLab
paths.

It does not show why. The selected drift `a` (6.75-9.75 m/s^2 against
grip selections of 12.5-25.25 m/s^2) is a speed-profile parameter: the
fastest target speed this controller follows cleanly, not a measured
lateral-capability ceiling of the car. Candidate causes that this study does
not separate include the controller's fixed 25-degree nose target, 0.2 s
handbrake lead, 0.22 steer floor, 0.09 rad bound on the path correction and
throttle-dominant line control; the drift coefficients (`A_drift` 11.5-12.5
m/s^2 and the rotation modulation `m` in J07 section 3); and the hull-margin
rule. The scratch candidates below change coefficients only, and their
results are bounded by the same controller.

## Scratch coefficient candidates

Drift-only candidates on in-memory `MotorTuning` copies of the stock cars. Each
gets a fresh drift search with the same 51-run budget and ten pairs against
the unchanged stock grip runs. A check requires each candidate's grip runs on all ten paired entries to have the same SHA-256 per-tick trace digest (position, heading, speed, station, drift phase and slip) as the stock grip runs: 36 of 36 fixture comparisons and 9 of 9 exploratory chain comparisons were identical on all ten entries. None of these is a
recommendation to apply as is.

- **P1** `drift_rotation_base` from 0.55 (Comet), 0.62 (Sparrow) and 0.5
  (Slidewinder) to 0.9.
- **P2** `lateral_accel_drift_m_s2` set equal to `lateral_accel_grip_m_s2`
  (Comet 12 to 14, Sparrow 11.5 to 14.5, Slidewinder 12.5 to 13.5).
- **P3** both.

Cell: median delta in percent (stock delta; clean pairs; selected drift usage
and `a`). Mixed-chain rows are exploratory.

| Candidate | Fixture | Comet | Sparrow | Slidewinder |
| --- | --- | --- | --- | --- |
| P1_rotation_base_0p9 | sweeper | no clean drift candidate | no clean drift candidate | no clean drift candidate |
| P1_rotation_base_0p9 | hairpin | 4.25 (stock 19.01; 10/10 clean; drift 0, 12.25) | 6.97 (stock 16.61; 10/10 clean; drift 0, 11.75) | 2.43 (stock 24.85; 10/10 clean; drift 0, 12.5) |
| P1_rotation_base_0p9 | esses | 6.01 (stock 17.42; 10/10 clean; drift 0, 14.75) | 9.95 (stock 16.29; 10/10 clean; drift 0, 14.25) | 6.21 (stock 20.10; 10/10 clean; drift 0, 14.75) |
| P1_rotation_base_0p9 | gravel | no clean drift candidate | no clean drift candidate | no clean drift candidate |
| P1_rotation_base_0p9 | mixed_chain (exploratory) | no clean drift candidate | no clean drift candidate | no clean drift candidate |
| P2_drift_limit_eq_grip | sweeper | 8.49 (stock 13.06; 10/10 clean; drift 0, 12) | no clean drift candidate | 13.54 (stock 16.69; 10/10 clean; drift 0, 9) |
| P2_drift_limit_eq_grip | hairpin | 14.03 (stock 19.01; 10/10 clean; drift 0, 9.5) | 7.94 (stock 16.61; 10/10 clean; drift 0, 11.25) | 18.39 (stock 24.85; 10/10 clean; drift 0, 8.25) |
| P2_drift_limit_eq_grip | esses | 9.42 (stock 17.42; 10/10 clean; drift 0.5, 10.25) | 15.40 (stock 16.29; 10/10 clean; drift 0, 12.75) | 17.56 (stock 20.10; 10/10 clean; drift 0.5, 7.75) |
| P2_drift_limit_eq_grip | gravel | 6.91 (stock 11.49; 10/10 clean; drift 0, 10.5) | no clean drift candidate | 12.36 (stock 14.22; 10/10 clean; drift 0, 8.5) |
| P2_drift_limit_eq_grip | mixed_chain (exploratory) | no clean drift candidate | no clean drift candidate | 22.43 (stock 27.96; 7/10 clean; drift 0, 8.25) |
| P3_both | sweeper | no clean drift candidate | no clean drift candidate | no clean drift candidate |
| P3_both | hairpin | -1.27 (stock 19.01; 10/10 clean; drift 0, 14.25) | -1.42 (stock 16.61; 10/10 clean; drift 0, 14.75) | no clean drift candidate |
| P3_both | esses | -2.09 (stock 17.42; 10/10 clean; drift 0, 21.75) | 5.17 (stock 16.29; 7/10 clean; drift 0, 17.75) | 1.59 (stock 20.10; 10/10 clean; drift 0, 17.75) |
| P3_both | gravel | no clean drift candidate | no clean drift candidate | no clean drift candidate |
| P3_both | mixed_chain (exploratory) | no clean drift candidate | no clean drift candidate | no clean drift candidate |

Reading: P2 is the only candidate that keeps a clean drift on the sweeper,
for two of three cars, and it reaches 8.49% (Comet), not 5%. P1 narrows the
hairpin and esses gaps but drift stays 2.43-9.95% slower than grip there; P3
makes drift as fast as grip or faster on the hairpin and esses for some cars.
With P1 or P3 the same bounded controller finds no clean drift on the 120 m
corners. In the recorded P1 searches (three cars, 51 candidates each, in the summary file) on the sweeper corner 153 of 153 candidates fail (off_corridor), 153 of them with the worst hull margin past the inside (left) edge 22-62 m after the corner entry; on the gravel corner 153 of 153 candidates fail (off_corridor), 153 of them with the worst hull margin past the inside (left) edge 20-72 m after the corner entry. This is consistent with the stronger rotation turning
the car tighter than this controller's line control can open, but no
controller variant was tested to confirm it. A candidate between P1 and stock
combined with P2, and a drift controller that countersteers on large radii,
are possible next measurements; both are coordinator decisions.

## Findings

1. **DriveLab surge qualification used the wrong slip sign (fixed in this
   revision).** `src/laboratory/drive_lab.gd` `_surge_sample` passed
   `drift_slip_deg` in the `CarState` convention (positive when the velocity
   is right of the nose). `SurgePolicy.evaluate` requires
   `slip * zone_sign >= MIN_SLIP` with the zone sign equal to the drift sign,
   that is nose-rotation-positive slip, the convention the race style sample
   (`src/race/race_simulation.gd:842`) also uses. `RaceSimulation` uses
   `SurgePolicy` only for style scoring (through `DriftStylePolicy`), never to
   grant surge, so only DriveLab was affected: outside the controlled test
   mode a clean, in-band DriveLab drift into the turn could not qualify. The
   sample now negates the slip. `drift_slip_deg`, the drift log, the
   telemetry and the HUD cue's slip keep the `CarState` convention they
   already used; the HUD cue's qualifying flag comes from the same
   `SurgePolicy` decision and is corrected with it. Regression:
   `tests/handling/drive_lab_surge_qualification.gd` drives a clean in-band
   DriveLab drift on the sweeper with `controlled_surge_test` off. On
   unmodified `fa16ebb` it fails (DriveLab grants 0 while the
   nose-rotation-positive shadow grants 1; 5 checks, 1 failed, exit 1); with
   the fix it passes (DriveLab grants 1; 5 checks, 0 failed, exit 0). The
   lab's `drivelab_surge_qualification_probe` now asserts the fixed
   behaviour: DriveLab grants 1, the corrected shadow
   1, the pre-fix-sign shadow 0.
2. **The `RaceSimulation` kinematic default is route-local.** It keeps the car
   in the route tangent frame, so course curvature never reaches the motor. On
   the committed Riviera slice a zero-steer, full-throttle car follows the
   route while its heading turns up to 133.4 degrees from the start,
   with zero lateral offset and zero heading relative to the route, while
   405 of 1236 ticks would demand more than the 14 m/s^2 grip limit
   (up to 29.0 m/s^2) in a world frame. The backend does feed
   steering and drift blend into the motor and commits lateral and heading
   changes (`src/race/race_simulation.gd`, lines 477-492), so the styles can
   differ on it. The probe shows the narrower limitation: cornering against
   course curvature is not represented, so these corner fixtures were not
   compared on it.
3. **Chassis is refused.** `GarageLoadout.apply_to_motor` refuses any Chassis
   level with `unrepresentable-effects` ("MotorTuning cannot represent:
   motor.steering_yaw_response_gain, motor.impact_speed_loss_factor"), so the
   maximum representable loadout is Engine 2 / Tires 2 / Chassis 0 and this
   matrix does not cover full maximum upgrades. `MotorTuning` already has
   `yaw_gain_grip` and `yaw_gain_drift` fields, so the message overstates what
   is unrepresentable for the yaw-response part.
4. **No production backend applies surfaces.** `MotorTuning.for_surface` has
   no caller under `src/`, and the starters declare no surface modifiers. The
   gravel results use the J07 provisional table applied by this lab.
5. **Proposed design change, not a defect: Tires and the grip limit.**
   `docs/GAME_DESIGN.md:183` specifies that Tires multiplies grip-state
   lateral damping by `1 + 0.05L` and divides drift-exit blend seconds by the
   same factor, and `src/progression/loadout.gd` does exactly that. J07
   section 1.2 proposed also scaling `lateral_accel_grip_m_s2`, pending
   checkpoint confirmation. Adopting it would be a design change. This study
   ran no per-upgrade ablation and does not attribute the maximum loadout's
   effect to any single upgrade.

## Lab and checks

`tools/grip_drift_comparison/` with a README. Commands (private project copy,
private `TMPDIR` and XDG directories):

```sh
godot --headless --fixed-fps 60 --path <copy> \
  --script res://tools/grip_drift_comparison/validate_grip_drift.gd -- --mode=quick
godot --headless --fixed-fps 60 --path <copy> \
  --script res://tools/grip_drift_comparison/validate_grip_drift.gd \
  -- --mode=full --proposals --summary-out=<scratch>/grip_drift_full.json
godot --headless --fixed-fps 60 --path <copy> \
  --script res://tools/grip_drift_comparison/validate_grip_drift.gd -- --intentional-failure
```

Results on `fa16ebb` plus this patch, one Godot process at a time:

| Run | Checks | Failed | Exploratory observations / unmet | Exit |
| --- | --- | --- | --- | --- |
| `--mode=full --proposals` (1108 s wall time) | 544 | 0 | 114 / 29 | 0 |
| `--mode=quick` | 68 | 0 | 0 / 0 | 0 |
| `--intentional-failure` | 54 | 1 | 0 / 0 | 1 |
| `tests/handling/grip_drift_quick.gd` (quick mode, then the intentional-failure path as a standalone child process that must exit 1) | 14 | 0 | | 0 |
| `tests/handling/drive_lab_surge_qualification.gd`, unmodified `fa16ebb` DriveLab | 5 | 1 | | 1 |
| `tests/handling/drive_lab_surge_qualification.gd`, with the fix | 5 | 0 | | 0 |

Round 1's first full run (on `4d02a9a`), which still counted the chain
criteria toward pass/fail, reported 662 checks and 29 failed, all on the
chain; that is the canonical chain result. In round 2 the same 29 criteria are
unmet as exploratory observations. Round 1's later 632/0 runs depended on a
retrospective relaxation of the chain criteria and are not acceptance
evidence for the chain.

Other DriveLab surge users, run directly with the fix (no wrapper that sets
`HOME`): `tools/drive_lab/validate_drive_lab.gd` 10977 checks, 0 failed, exit
0; `bad_config_fixture.gd` 99/0, exit 0; `failure_probe.gd` 2/1, exit 3 as
designed; `tools/surge_policy_lab/validate_surge_policy.gd` 22/0, exit 0, and
with `--deliberate-failure` 1/1, exit 3 as designed;
`tools/drift_style_policy_lab/validate_drift_style_policy.gd` 40/0, exit 0;
`tools/handling_comparison/validate_handling_comparison.gd` 557 checks, 107
failed, exit 1, and its `failure_probe.gd` exit 3. The handling-comparison
failures are pre-existing: the same lab on unmodified `fa16ebb` DriveLab
reports the same 557/107 with identical case results and an identical log
apart from one transient Jolt job-system warning in the unmodified run.

`tools/ci/ci.sh --source-sha fa16ebb all` on `fa16ebb` plus this patch, with
the tooling self-test unmodified: PASS (import, contracts, validate with 279 of
279 tooling self-test cases, 22 of 22 headless checks including both J39
tests with 0 warnings, and the exit-code proof). An earlier pass of the same
command surfaced one non-fatal ObjectDB leak warning (DriveLab audio
playbacks) from the new regression test; its teardown now waits for the audio
thread, and the final run reports no warnings.

## Limits

- One pinned engine and one host; determinism is same-host only.
- The controllers are laboratory scaffolding and the search is bounded. A
  different line family, drift controller or margin rule could change either
  style's time; the gaps reported here hold only for these controllers.
- The gravel numbers depend on the J07 provisional surface pair, which no
  production backend applies yet.
- No mixed lap exists; the open chain is an exploratory proxy whose
  ten-clean-pair requirement is not met.
- The surge legs use DriveLab's controlled clean-exit grant, not production
  `SurgePolicy` qualification.
- The Jolt cross-check on the esses and chain runs on flat open ground without
  road colliders.
- No human play, game controller or physical pad was used. This is not M1
  acceptance, not a feel review and not a surge selection.

## Integration and reviews

Round 1: StepFun requested changes
(`review/implementation/grip-drift-step-20261206.md`). Its findings: the
conclusions were stronger than the bounded search supports; the mixed-chain
requirement was relaxed after a failing run, which `docs/BENCHMARKS.md`
forbids; the Tires report contradicted `docs/GAME_DESIGN.md:183`; and the
scratch-invariance claim compared elapsed times only. GLM approved
(`review/implementation/grip-drift-glm-20261206.md`). The coordinator did
not accept the retrospective relaxation: run 1 stays canonical and the
M1.7 mixed-loop requirement is recorded as not met. Round 2 made every
correction above and fixed the DriveLab surge slip sign with a regression
test that fails on the old code.

Round 2 recheck: StepFun found no important issues
(`review/implementation/grip-drift-step-r2-20261206.md`). Its three wording
minors are applied: RaceSimulation uses `SurgePolicy` for style scoring but
never grants surge; the surge trigger statement covers only positive
candidates; and the lab README and controller comment now bound the search
result to this controller and margin rule.

Coordinator integration check: a fresh `git archive 1a547df` with the round-2
diff applied. The surge regression test passed 5/0, the CI quick test 14/0,
quick mode 68/0, `--intentional-failure` exited 1 (54 checks, 1 failed),
DriveLab 10977/0, the bad-config fixture, the surge policy and drift style
policy labs passed, and full mode passed 544/0 with 114 exploratory
observations (29 unmet). The full summary matched the worker's
round-2 summary in every field except wall time. `ci.sh all` passed on that
tree, and again on main with pier batching and the wording edits (23 test
checks).

This is bounded laboratory evidence, not M1.7 acceptance and not a surge
selection. Whether to retune drift, using the scratch candidates as a
starting point, is a handling decision for M8.1.
