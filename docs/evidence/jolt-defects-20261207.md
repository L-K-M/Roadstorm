# Jolt race defects, J24 follow-up (2026-12-07)

Status: hand-back for review, not committed. This change fixes five of the seven
Jolt race defects in the follow-up brief (items 1, 2, 3, 5 and 6). It also fixes
a recovery placement loop that the item 1 fix exposed. For item 4 (the
Riviera wall glue) the root cause is found but not fixed. Item 7 (the
`cosmetic_race_integration` frame-pacing dependence) is lab-only and is
documented, not changed.

Kinematic results are unchanged: every kinematic race and kinematic
registry digest measured here is identical on base and source. Every
Jolt AI race now finishes with all eight cars, on all six courses and grid
seeds 1 to 3. On the base, no car finishes on Metro Sunset or Stormpeak
Finale. Jolt is still slower than kinematic, by 0.9 to 17.1 s for the first
finisher. `RaceWorld.backend_mode` stays kinematic, and nothing adds
staggered planning to `src/`.

## Scope and source identity

The work was done on `fe74ced`. `origin/main` then moved to `c951beb`
("Unify race controls and add a manual car reset"), and the diff was rebased
onto it. `c951beb` is the base for every final check here. The only
overlap is `src/race/race_jolt_backend.gd`. There the manual reset and the
new stuck reset share one zero-motion branch and one forced-recovery
condition (item 5). The 72 six-course races below have identical results
digests on the `fe74ced` and `c951beb` versions of both trees.

The diff applies with `patch -p1` to a plain `git archive c951beb`. Nothing was
committed and the main checkout was not touched.

Setup:

- Godot `4.7.2.stable.official.ed1daf0bf` (`/opt/homebrew/bin/godot`),
  headless.
- Races and labs run with `--fixed-fps 60` unless stated.
- `TMPDIR` and `XDG_*` are private under `work/agents/jolt-defects/`, and
  `HOME` is unchanged.
- Every tree has its own `config/name`.
- Every log was searched for `SCRIPT ERROR`, `Parse Error` and `^ERROR:`.

Race command (job-local script `scripts/diag_race.gd`, copied to
`tools/jd_diag/` in each tree and not part of the diff):

```sh
godot --headless --fixed-fps 60 --path <tree> \
  --script res://tools/jd_diag/diag_race.gd -- \
  --course=course.<course> --seed=<1|2|3> --backend=<jolt|kinematic>
```

These are AI-only eight-car races, one lap, rookie, with a seeded grid, synchronized
planning and a 12,000-tick cap. The script clears every human flag.

## Summary

| Item | Status | Fix | Regression check (fails on base, passes on source) |
| --- | --- | --- | --- |
| 1. No Jolt car finishes on Metro Sunset or Stormpeak Finale | fixed | gate planes at the gate's own station and a geometric station tolerance in `RaceRouteMotion.sweep()` | `race_route` lab: 2 new cases, 5 of 61 checks fail on base |
| 1a. Invalid-world recovery loop (found while verifying item 1) | fixed | a blocked recovery anchor is retried up to 2 m back along the route before the last committed pose | new test `tests/presentation/test_jolt_recovery_anchor_setback.gd`: 6 of 16 checks fail on base |
| 2. The Classic planner can emit a tiny negative target speed | fixed | the contact speed bound is floored at 0 | `classic_planner` lab: new case, 9 of 14 checks fail on base |
| 3. A prediction/commit discrepancy ends a race | fixed | a chained slide leg that starts inside static geometry and would stop short at commit is refused, so the car takes the existing invalid-world recovery | new lab `race_motion_inside_start`: 2 of 11 checks fail on base |
| 4. A car stays glued to a wall on Riviera | root cause found, not fixed | proposed below | none (not fixed) |
| 5. Stuck recovery runs after the tick's motion | fixed | the attempt is rolled back and repeated with the stuck car proposing no motion; it recovers from its committed pose | new test `tests/presentation/test_jolt_stuck_recovery.gd`: 3 of 19 checks fail on base |
| 6. The initial-plan cache compares transforms with `==` | fixed | bit-exact match with `var_to_bytes`, plus the hull size | `race_motion_final_reuse` lab: new case, 5 of 74 checks fail on base |
| 7. `cosmetic_race_integration` trace depends on frame pacing | lab-only cause found and documented | none; a one-line lab fix is measured below | n/a |

## Item 1: no Jolt car finishes on Metro Sunset or Stormpeak Finale

### Root cause

`RaceRouteMotion.sweep()` credits a gate when a committed travel segment
crosses the gate's plane forward, inside its cross-section, and its projected
stations bracket the gate's station within `STATION_EPSILON_M` (1e-6 m). The
plane came from `CourseProgress.Gate`, which poses a gate at its nearest
progress frame. RaceState, RaceRules and the kinematic backend place the gate
at its own `station_s`. Three cases of disagreement made the sweep refuse
legal crossings:

1. Off-frame gates. Metro Sunset gate 47 (station 3748.927 m) lies 3.073 m
   before its frame, and Stormpeak Finale gate 49 (3900.738 m) lies
   3.262 m before its frame. These are gates that evenly divide a long span
   between gate anchors. A car crossed the frame plane more than 3 m past the
   gate's station, more than one tick of travel. The station check refused
   every crossing, so no car ever earned the gate. RaceRules then saw progress
   beyond a missed gate and reset the car (warning at 10 m, reset at 30 m or
   2 s). The cars reset again and again, 143 to 204 times per race, and none
   finished. These are the only off-frame gates on the six courses
   (`scripts/gate_offsets.gd`, `runs/r0/gate_offsets.log`).
2. Bends. On a bend the gate plane and the station's projection isoline
   disagree across the road. At the road edge the gap reached 0.60 m on
   Riviera, 0.78 m on Metro, 0.90 m on Alpine, 0.76 m on Canyon, 0.76 m on
   Emerald and 0.95 m on Stormpeak (`runs/r1/gate_isoline.log`). A wide
   crossing could project onto the far side of the gate's station and be
   refused. The car was later reset for the missed gate.
3. Wedges. Outside a bend, every point between the normals of two adjacent
   chords projects onto their shared sample. A forward segment there keeps
   the same station, and the old check refused any segment whose station did
   not advance (`to <= from + EPSILON`).

### Fix

All changes are in `src/race/race_route_motion.gd`:

- **Gate planes.** Each gate gets a `GatePlane`, built once in `_init`. A
  gate that sits on a progress sample keeps its pose. A gate between samples
  is posed at its own station by interpolating position, forward, right and
  up between the two samples around it, as `project()` interpolates. On the
  six courses only Metro gate 47 and Stormpeak gate 49 move. Every other
  plane is bit-identical to the gate pose.
- **Station tolerance.** The station check allows
  `(half-width + vertical reach) * chord_sine + 1 mm`. This is the furthest a
  point of the cross-section on the plane can project from the gate's
  station. `chord_sine` is the largest sine of the angle between the plane
  normal and the adjacent chords.
- **Rounding allowance.** The 1 mm covers single-precision rounding. On the
  six courses, measured projections exceeded the geometric bound by at most
  9.2e-5 m.
- **Station direction.** A segment whose station does not advance is
  accepted. Only a falling station is refused.
- **Unchanged.** The forward-crossing, plane, lateral and height tests are
  unchanged apart from using the plane.

Regression cases in `tools/race_route_lab/race_route_checks.gd`:

- `off_frame_gate_station_plane`: Riviera built at 8 m spacing with an
  authored gate at 205 m. Crossings at lateral 0 and ±3 m earn the gate, and
  the frame pose earns nothing.
- `bend_gate_wedge_and_tilted_plane`: a synthetic bend. Covers a wedge
  segment, a tilted plane crossed inside the cross-section, and short and
  reverse negatives.

On base, the lab fails 5 of 61 checks (`runs/r1/route-lab-on-base.log`). On
source it passes 67 checks.

### Results, six courses, grid seeds 1 to 3, base `c951beb` and source

Finish times are the first and last finisher. Recoveries are all recoveries,
with invalid-world recoveries in brackets. Kinematic results are identical on
base and source, with no recoveries.

| Course | Seed | Kinematic finished | Kinematic times (s) | Jolt base finished | Jolt base times (s) | Jolt base recoveries (invalid-world) | Jolt source finished | Jolt source times (s) | Jolt source recoveries (invalid-world) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Riviera Run | 1 | 8/8 | 100.58-102.35 | 7/8 | 114.30-128.20 | 44 (3) | 8/8 | 109.25-119.22 | 14 (14) |
| Riviera Run | 2 | 8/8 | 98.58-102.35 | 8/8 | 114.30-143.12 | 43 (7) | 8/8 | 102.47-115.00 | 16 (16) |
| Riviera Run | 3 | 8/8 | 96.82-101.62 | 7/8 | 117.97-130.83 | 52 (11) | 8/8 | 100.35-114.15 | 16 (16) |
| Metro Sunset | 1 | 8/8 | 107.25-108.75 | 0/8 | - | 143 (10) | 8/8 | 108.60-120.85 | 11 (11) |
| Metro Sunset | 2 | 8/8 | 104.00-108.07 | 0/8 | - | 143 (6) | 8/8 | 107.93-119.72 | 8 (8) |
| Metro Sunset | 3 | 8/8 | 102.47-108.47 | 0/8 | - | 145 (9) | 8/8 | 106.32-115.98 | 9 (9) |
| Alpine Switchback | 1 | 8/8 | 106.87-111.52 | 6/8 | 128.42-172.73 | 108 (17) | 8/8 | 119.13-130.67 | 28 (28) |
| Alpine Switchback | 2 | 8/8 | 107.05-110.52 | 6/8 | 135.83-179.75 | 93 (20) | 8/8 | 119.25-130.23 | 25 (25) |
| Alpine Switchback | 3 | 8/8 | 105.62-109.85 | 5/8 | 132.42-144.00 | 95 (14) | 8/8 | 121.20-127.20 | 25 (25) |
| Canyon Voltage | 1 | 8/8 | 113.67-115.65 | 4/8 | 123.37-130.77 | 113 (13) | 8/8 | 114.52-125.00 | 11 (11) |
| Canyon Voltage | 2 | 8/8 | 110.55-114.57 | 3/8 | 122.77-137.17 | 135 (10) | 8/8 | 114.73-126.57 | 12 (12) |
| Canyon Voltage | 3 | 8/8 | 109.25-113.78 | 1/8 | 136.50-136.50 | 194 (7) | 8/8 | 115.72-121.85 | 11 (11) |
| Emerald Rally | 1 | 8/8 | 99.42-100.62 | 8/8 | 105.37-116.27 | 19 (8) | 8/8 | 103.05-109.50 | 11 (11) |
| Emerald Rally | 2 | 8/8 | 96.22-100.43 | 8/8 | 103.58-121.62 | 18 (7) | 8/8 | 100.98-112.28 | 8 (8) |
| Emerald Rally | 3 | 8/8 | 94.82-98.77 | 7/8 | 106.45-113.18 | 30 (6) | 8/8 | 103.05-110.42 | 11 (11) |
| Stormpeak Finale | 1 | 8/8 | 110.72-111.97 | 0/8 | - | 184 (13) | 8/8 | 127.85-132.60 | 21 (21) |
| Stormpeak Finale | 2 | 8/8 | 107.57-112.70 | 0/8 | - | 197 (21) | 8/8 | 118.02-126.77 | 18 (18) |
| Stormpeak Finale | 3 | 8/8 | 106.20-112.18 | 0/8 | - | 204 (19) | 8/8 | 111.17-128.48 | 18 (18) |

On source, every Jolt race finishes with eight cars and makes no rules
recovery. All remaining recoveries are invalid-world recoveries. These are
motion-tick refusals such as "final travel/correction differs from resolver",
"accepted endpoint hull overlaps static geometry" and static-world probe
failures. They are a general Jolt gap, not the gate defect, and they account
for most of the remaining time gap to kinematic. On the first finisher, Jolt
is 0.9 to 6.5 s slower on Canyon, 1.3 to 3.9 s on Metro, 3.5 to 8.7 s on
Riviera, 3.6 to 8.2 s on Emerald, 12.2 to 15.6 s on Alpine and 5.0 to 17.1 s
on Stormpeak.

Logs: `runs/final3/<tree>-s<seed>/<course>-<backend>-s<seed>.log`, with
`<tree>` `base2` or `source2`. The same 72 races on the `fe74ced` trees,
run before the item 1a fix, are in `runs/final/`, and the 18 source Jolt
races rerun on `fe74ced` after the item 1a fix are in `runs/final2/`. The
`runs/final2/` digests equal `runs/final3/`. The `runs/final/` digests equal
`runs/final3/` except for the three source Jolt races that item 1a changed
(listed under item 1a).

### Item 1a: invalid-world recovery loop at blocked route anchors

With item 1 fixed, the first source runs had one car each on Alpine
Switchback seed 2 and Canyon Voltage seed 3 that never finished, with 645
and 558 invalid-world recoveries.

Cause:

- `_recover_invalid_world()` places the car on the route centre at its
  credited station.
- The road collision mesh creases at progress samples. In some places, a
  hull placed at the centre just before a sample touches the next face.
- A full-lap probe at 0.25 m steps (`scripts/anchor_probe.gd`,
  `runs/loops/bands_*.log`) finds these blocked bands. Alpine Switchback has
  7 bands between 631.75 and 704.0 m, and Canyon Voltage has 5 between
  1152.0 and 1183.75 m. Each is at most 0.75 m long and ends at a sample.
  The other four courses have none.
- A recovery inside a band fell back to the car's last committed pose. Here
  that pose was beside a wall (lateral -4.8 m and -5.24 m).
- From that pose the car's next move was refused ("accepted endpoint hull
  overlaps static geometry"). The next recovery returned it to the same
  pose, and the loop repeated until the race ended
  (`runs/loops/alpine2.log`, `runs/loops/canyon3.log`, with the refusal
  reasons printed by a job-local copy).

The base has the same bands and the same fallback. Its cars were reset by
the missed-gate ladder before they reached these spots.

Fix (`src/race/race_jolt_backend.gd`, `_place_initial_or_recovery()` and
`_route_anchor()`):

- When the route anchor is blocked and the car has a committed pose, the same
  anchor is tried 0.5, 1.0, 1.5 and 2.0 m further back along the route.
  Only then is the last committed pose used.
- Placing the car behind the requested station never gains progress.
  `place_on_route()` already credits the accepted pose
  (`distance = min(distance, projected station)`).
- Initial grid placement is unchanged: a car without a committed pose still
  gets the old error.
- Regression test: `tests/presentation/test_jolt_recovery_anchor_setback.gd`
  places a car at Alpine 655.8 m and Canyon 1183.6 m. It first checks that
  the centre anchor there is blocked. On base the car returns to its grid
  slot (6 of 16 checks fail). On source it is placed at most 2 m behind, at
  the centre.
- Effect on the 18 source Jolt races: three race digests changed, Alpine
  seed 1 (`0856ddf472b4` to `b40ebbf32792`), Alpine seed 2 and Canyon
  seed 3. In those three races the fallback had happened. Both stuck cars
  now finish.

## Item 2: negative target speed from the Classic planner

Root cause: in `ClassicPlanner._analyze_contact()`, a leader closer than the
follow gap that rolls backward along the route makes the contact bound
`safe = maxf(gap term, leader_speed - closing_speed * 0.5)` negative. A Jolt
rebound left -1.6e-8 m/s (brief item 2, Emerald Rally seed 1, staggering `r6`,
tick 3204). `minf(safe_speed, safe)` passed it on. The follower refuses a
negative target speed ("intent decoded offset or target speed is not
finite"), the planner fails, and the Jolt race ends.

Fix (`src/race/classic_planner.gd`): `safe_speed = minf(safe_speed,
maxf(0.0, safe))`. Following such a leader means stopping. This rule is
shared by both backends, but no kinematic digest moved (below).

Regression: new case `safety_contact_backward_leader_speed_floor` in
`tools/classic_planner_lab/classic_planner_lab_checks.gd`. It uses leader
speeds -1.6e-8 and -0.2 m/s, ego speed 0.6 m/s and a route gap of 2.5 m. On
base 9 of its 14 checks fail (lab total 536 checks, 9 failed,
`runs/item2/planner-lab-before-fix.log`). On source all 536 pass.

## Item 3: prediction/commit discrepancy ends a race

Reproduction: Canyon Voltage, grid seed 3, staggering `r1` (base plus the
staggering patch). The race stopped at running tick 2055 with
`comet.ai1: prediction/commit discrepancy 0.037442 m exceeds 0.001000 m`.

Root cause:

- After a grazing wall contact, the backed-off endpoint of a travel leg lies
  inside the wall by single-precision rounding. The planned start differs
  from the actual pose by 6.1e-5 m, and the resolution near 750 m from the
  origin is about 6e-5 m.
- The correction leg chained from that endpoint starts inside the wall.
  Jolt's `cast_motion` ignores a body the hull starts inside, so the leg's
  cast returned `[1, 1]` and the leg planned as free travel. A cast from
  0.5 mm further back returns `[0.0039, ...]`.
- The commit's `move_and_collide` motion test does see the wall. From the
  same start, `test_move` travels 4.9e-5 m.
- The commit therefore stopped 0.037 m short, and `FAILED_COMMIT` ended the
  race.
- The 1 mm tolerance is correct. Raising it would hide a real disagreement.
- In six synchronized races, committed tick-start poses never overlap static
  geometry. Chained starts overlapped 1 to 4 times per race, nearly all on
  zero-length or 1 mm legs (`runs/item3/six-chain`, `runs/item3/six-init`).

Fix:

- `RaceMotionTick._plan_slide_leg()` checks a chained leg that starts
  somewhere other than the session's start pose and moves more than the
  commit tolerance.
- It asks the new `RaceWorldPhysics.Session.inside_start_shortfall_m()` how
  far short the commit's own body motion test would stop (static mask,
  margin 0, the commit's contact count).
- When the shortfall exceeds `MAX_COMMIT_DISCREPANCY_M`, the leg is refused
  with "chained leg starts inside static geometry; the commit would stop ...
  m short". The car then takes the existing final-plan invalid-world
  recovery instead of failing the whole tick.
- Legs from the session's start pose and legs within the tolerance skip the
  check. Other legs pay one overlap test, and the motion test runs only when
  the hull overlaps at the chained start.

Regression: new fast lab `tools/race_motion_tick_lab/inside_start_lab.gd`
(entry `inside_start_lab_entry.gd`, registry row `race_motion_inside_start`).

- Geometry: a committed pose 0.5 mm clear of a wall end, and a chained start
  0.05 mm inside it.
- The lab checks its own preconditions: the cast from inside ignores the
  wall, and the commit's motion test stops at it.
- A leg into the wall is refused. A leg away from the wall and a leg from the
  committed pose are planned as before.
- Results: base fails 2 of 11 checks (`runs/item3/inside-start-on-base.log`).
  Source passes 4 cases and 11 checks.

## Item 4: a car stays glued to a wall on Riviera (not fixed)

Reproduction: the `static_clip` lab on base plus staggering fails 2 of 27
checks. `scripts/clip_watch.gd` traces the human car (`runs/item4/`):

- Tick 308: the car meets the wall at lateral 6.93 m, normal
  (-1, 0.0006, 0). The initial static plan stops at fraction 0.2148 and
  accepts (0.033, 0, -0.042) of the proposed (0.267, 0, -0.339).
- Ticks 309 to 489: the car now touches the wall. Its heading points
  slightly into it, so every proposal has a small into-wall component,
  (0.0024, 0, -0.35) at tick 320 and (0.0023, 0, -0.49) at tick 488.
  `RaceWorldPhysics.Session.plan()` casts the whole proposal once, and the
  cast is blocked at fraction 0. The accepted motion is zero.
- The resolver's travel equals that zero motion, so
  `RaceMotionTick._travel_legs()` is empty and no slide leg is planned. The
  car does not move.
- The resolver removes only the into-wall velocity component, so the motor
  keeps accelerating along the wall. The published velocity rises from
  20.4 to 29.6 m/s while the distance stays at 70.246 m.
- Tick 489: the stuck timer, which counts accepted travel, reaches 3 s, and
  the stuck recovery frees the car.
- A probe at tick 320 (`CLIP_EXP`) shows the cause. The same proposal with
  its into-wall component removed plans fully free, 0.3505 m, and so do
  motions 0.1 mm and 1 mm away from the wall. The pose itself does not
  overlap.

Root cause: the Jolt path never slides a blocked remainder along a wall at
the static stage. Final-phase legs slide only the resolver's travel, which is
already wall-limited. A car that starts a tick touching a wall, with any
into-wall component, therefore gets no translation for as long as its heading
points into the wall. The mechanism is general. Staggering only changed the
geometry that brings the scripted car there.

Proposed fix (not implemented):

- When the initial plan stops at a wall contact, plan the remainder with its
  into-wall component removed from the contact endpoint, as
  `_plan_slide_leg()` does. The resolver then receives the slid
  displacement.
- Also consider clearing the along-wall velocity when no translation is
  accepted.
- Either change moves every Jolt trace with a wall contact. The
  `static_clip` lab's synchronized expectation (an invalid-world recovery at
  tick 391) also needs review, so it was left for its own change and trace
  review.

## Item 5: automatic stuck recovery after the tick's motion

Root cause: the Jolt backend evaluated the rules after committing every car's
motion. A car the rules found stuck was recovered by `sim._recover()` from
`runtime.distance_m`, which already held the tick's credited route delta. The
car could therefore be placed ahead of where it was found stuck. Its gate
crossings for the tick were dropped, but the distance was kept. The kinematic
backend evaluates the rules on the proposal and recovers from the committed
pre-tick state.

Fix (`src/race/race_jolt_backend.gd`), following the manual-reset rule from
`c951beb`:

- `step()` runs the tick as transactional attempts (`_attempt_running()`).
- When the rules find a car stuck that proposed motion, `_step_running()`
  returns `stuck_after_motion` before any rule decision is applied. The
  attempt is then rolled back with the existing refusal restore, which the
  `jolt_tick_retry` lab shows matches a clean run.
- The attempt is repeated with that car taking the manual-reset path: it
  proposes no motion, gains no distance or crossing, and is recovered by the
  rules from its committed pre-tick progress and pose.
- Each repeat adds at least one car, so a tick makes at most one attempt more
  than it has active cars.
- Cars that already proposed no motion (held, invalid-world, manual reset) are
  recovered as before.
- Shortcut-penalty resets are unchanged. They are outside the item.

Regression: new test `tests/presentation/test_jolt_stuck_recovery.gd`, run by
`ci.sh test`.

- It drives the human car at speed on both backends, sets its rule stuck
  timer to the threshold and restarts its clear timer.
- The decision is the production one.
- It checks that the stuck tick never places the car ahead, that progress,
  lap and gate are kept, and that no other car recovers.
- On Jolt it also checks that the car proposes and commits no motion in the
  recovery tick.
- On base, the Jolt part fails 3 of 19 checks: the car lands 0.39 m ahead,
  at 46.5453 m after 46.1519 m. The kinematic part passes on both trees.
- The race-controls test `tests/presentation/test_jolt_manual_reset.gd`
  passes on both trees (`runs/rebase/`).

No six-course race had a stuck recovery, so item 5 moved no race digest
there.

## Item 6: initial-plan cache match

Root cause: `RaceMotionTick._initial_plan()` reused a cached plan when the
start and proposed transforms were equal under `==`. `==` treats -0.0 as 0.0.
The match also ignored a hull resized in place.

Fix (`src/race/race_motion_tick.gd`): the cached entry stores the hull size.
After the cheap `==` test, a match is confirmed byte for byte with
`var_to_bytes([hull size, start, proposed])`, as `_final_leg_key()` does. Cars
that moved fail the `==` test, so only a resubmission or a parked car pays for
the bytes.

Regression: new case `initial_plan_exact_match` in
`tools/race_motion_tick_lab/final_reuse_lab.gd`. On one coordinator with reuse
enabled, it edits the same `CarInput` in place:

- proposed x from 0.0 to -0.0 and back;
- a proposed basis entry to -0.0;
- the body pose x to -0.0, on a top-level body so that the sign survives;
- proposed z by one float32 step;
- the hull width by one float32 step.

`-0.0` is built at run time. On base 5 of the 74 lab checks fail: every
signed-zero edit and the hull width. The one-step z edit is a passing control.
Source passes 7 cases and 74 checks (`runs/item6/`).

## Item 7: `cosmetic_race_integration` frame-pacing dependence

Measured on `fe74ced` with `--cosmetic-enabled=0` (`runs/item7/`). With
`--fixed-fps 60` the trace is `7b75e0fd271e...` with 124 race ticks. Without
it the trace is `b4060ea8c84e...` with 131 race ticks.

Cause (lab-only):

- `_new_world()` calls `set_physics_process(false)` before
  `root.add_child()`. On `NOTIFICATION_READY`, Godot enables physics
  processing for every script that overrides `_physics_process`, so the call
  has no effect.
- During the lab's settle frames (`process_frame` and two `physics_frame`s
  in `_settle_world()`), `RaceWorld._physics_process()` therefore runs
  `advance_fixed_tick()`. That advances the countdown before the lab's 181
  manual countdown ticks.
- How many engine physics iterations fall into those frames depends on wall
  time unless `--fixed-fps` pins one per frame. It was 2 with
  `--fixed-fps 60` (countdown 178 remaining after settle) and 9 without
  (171).
- The race therefore went running 2 or 9 ticks early, and the lab committed
  that many extra running ticks. Its trace check accepts `>= RUN_TICKS`.
- With `set_physics_process(false)` moved after `add_child()`, in a job-local
  copy `tools/jd_diag/cosmetic_lab_fixed.gd`, the settle frames run no tick
  (180 remaining). The trace is `5e3a244f052b...` with 122 race ticks under
  both pacings.
- The Jolt space stepped 10 or 27 times before the first manual tick in
  those runs, so extra space steps do not move the trace.

Production RaceWorld races are not affected:

- `RaceWorld` advances the race only from `_physics_process()`, one
  `advance_fixed_tick()` per fixed physics iteration. Render-frame pacing
  only changes how many iterations run per frame.
- `_process()` only presents.
- Time Attack and Arcade Rush require the kinematic path. Ghost samples are
  taken inside `advance_fixed_tick()` from committed poses.
- Replay capture refuses a Jolt simulation and re-simulates with
  `RaceSimulation.run()`, which uses no engine frames.

Measured with job-local `scripts/pacing_probe.gd` (`runs/item7/pacing_*`,
and `runs/rebase/pacing_source2/` on the rebased source):

- A self-driving `race.tscn` race, with physics processing as the engine
  enables it and the lab driver on, was captured after exactly 600 running
  ticks, for both backends.
- Each was run with `--fixed-fps 60`, without it (up to 8 iterations per
  frame), and without it with a seeded 0 to 40 ms sleep in every process
  frame.
- All three runs give the same digests: Jolt trace `4752b5033c9e1761`,
  kinematic `7d68d85f18a4498c`, on base and source alike.

Same pattern elsewhere: `set_physics_process(false)` before `add_child()` also
appears in the `riviera_landmarks`, `cosmetic_terrain`, `guest_result`,
`controller_input`, `race_world` (three places) and `cosmetic_envelope` labs.
They were not changed or measured here. The one-line fix above would make
the `cosmetic_race_integration` trace independent of pacing, but it moves
that lab's known digest, so it is left to the coordinator.

## Changed traces and digests

### Kinematic

None.

- The 18 kinematic six-course races have identical results digests on
  base and source (table below).
- Every kinematic lab digest in the registry comparison is identical.
- The item 2 planner floor is shared by both backends, but it acts only when
  a leader rolls backward inside the follow gap, which these runs never hit
  on the kinematic backend.

### Jolt

| Course | Seed | Kinematic results digest (base = source) | Jolt base results digest | Jolt source results digest |
| --- | --- | --- | --- | --- |
| Riviera Run | 1 | `b5ea16f03314f563` | `7ad1064eedeb511f` | `44ceedb8e05affa2` |
| Riviera Run | 2 | `65b09f04acb3ed40` | `347d2edcfb5db49f` | `bb903021b712cf81` |
| Riviera Run | 3 | `69b991531365ee3a` | `e50189ae7094c161` | `d44adf8041806c3f` |
| Metro Sunset | 1 | `2b80e0bfdfa3569c` | `ab3d0666fb2b5a13` | `66442cf721d7e951` |
| Metro Sunset | 2 | `bd15da9705e097d2` | `36e0b34b4bb004de` | `add31a5c7a157f91` |
| Metro Sunset | 3 | `197fc752548e448b` | `34945da2aef07d25` | `d734c05ad3d184fe` |
| Alpine Switchback | 1 | `89eb656face8a63a` | `b6b39dff65c1a964` | `b40ebbf327929516` |
| Alpine Switchback | 2 | `5f4681a8027d5cab` | `80be470f97e33f89` | `63cdc2e2140d51a0` |
| Alpine Switchback | 3 | `63b6318f8983a44c` | `5248dc969b5dc9e6` | `c63c9529e9c3ded3` |
| Canyon Voltage | 1 | `009a1d83895c537e` | `35fb07163f89c1e2` | `4eec4934f3d9682b` |
| Canyon Voltage | 2 | `d45eb3f36c75e394` | `c73dc7f6d326205a` | `ec911c587b0b1477` |
| Canyon Voltage | 3 | `4cdab1c92a9cf18d` | `949ddd936b5fb299` | `43904ed03e932f4d` |
| Emerald Rally | 1 | `1f13008f1ea589a7` | `c2160aba40cee2f3` | `0fd99472478df7cd` |
| Emerald Rally | 2 | `1a2785b7bd233598` | `0da3f56d8d3d352e` | `49de3977c987854f` |
| Emerald Rally | 3 | `8bf02309eb64cd64` | `d7ceb2e7271d2da4` | `835a3b50786d02e7` |
| Stormpeak Finale | 1 | `838dde291b9db0f6` | `3a22cdf6ea3f3b4a` | `2b8cca41775f0078` |
| Stormpeak Finale | 2 | `94d38a903e71ff5d` | `556bae0e6f7fc061` | `8e81634413ced26a` |
| Stormpeak Finale | 3 | `5be0c6bdaff59139` | `90675975ea6a5abd` | `efcde7448106753a` |

Every Jolt race digest changes. The gate fix (item 1) removes the rules
recoveries, mostly missed-gate resets, that every base race had: 11 to 185
per race. Item 1a
changes the three races noted above. The registry comparison follows.

Registry rows:

- The 45 rows of the budget job's `registry/r1-source.list`, plus
  `race_route`, `route_travel_delta`, `wall_witness_identity`,
  `wall_witness_impact_shapes` and the new `race_motion_inside_start`
  (source only).
- Each row is taken from its own tree's `labs.list` (`registry2/base2.list`,
  `registry2/final2.list`).
- All rows pass: 49 labs on base and 50 on source.
- The budget job's `compare_hashes.py` and `compare_tokens.py` compared the
  two runs (771 tokens; `runs/ci/digest-compare.txt`,
  `runs/ci/token-compare.txt`).

Results:

- `jolt_budget` and `jolt_budget_profiled` changed. These are Riviera Run,
  1,500 ticks, with the scripted human. `trace_sha256` moved from
  `49d8ce11908cda27af1314cd89e15c4800c1ba9adae2a32a029751277a1a8bfc` to
  `3023eee994568bbcc3d0322d74b4e2c7d4f62fd0e9ef65f1022deff39c5cc7d4`, and
  `final_digest` from
  `0dd7877ebb82368194ccf983838fb0f593a876cabdd2c7bcb306f393de074ca9` to
  `5e3cfc925f03ec1a23c576d8fb4cf1b984f6a495d082548efc38fb4231da5407`.
  Recoveries went from 10 (3 invalid-world) to 7 (6 invalid-world).
- Attribution of that change, with one change at a time in copies of the
  trees (`runs/attr/`):
  - Base plus item 1 alone gives `41f097a20251` with the source counts, so
    item 1 removes the missed-gate resets.
  - Base plus item 5 alone gives `5d338b323590` with the base counts: the
    scripted human's stuck recovery now starts from its committed pose.
  - Source without item 1 also gives `5d338b323590`. Items 1a, 2, 3 and 6 do
    not move this lab.
- `jolt_contact_wall` differs only in its recorded sha256 of the three edited
  source files and in the run-dependent wall collider instance id. Its
  `state_digest` (`c63e3b9f55ad0baa...`) is identical.
- Every other lab's digests and hex tokens are identical. This includes the
  kinematic consumers (`race_start` 14 digests, `seeded_race_full_loop` 12,
  `quick_race`, `race_replay`, `seeded_race`, `arcade_rush_race`,
  `time_attack_race`, `riviera_reference_lap` and the learning rows) and the
  Jolt rows `jolt_full_race` (16), `jolt_eight_car` (11), `jolt_scenario`
  (8), `jolt_tick_retry` (4), `race_motion_heading_reuse` (31) and
  `cosmetic_race_integration`.
- The paced `cosmetic_race_integration` trace is
  `7b75e0fd271edea40fef56aa5ff4e4c9caf679400069434b4aa354c9185f3392` with
  124 race ticks, on both trees.

## Staggered reproductions on source

Trees:

- Base plus staggering is `fe74ced` with the budget job's staggering patch
  to `src/race/race_simulation.gd` (`out/stagger.diff`) and
  `tools/planning_cadence_lab/planning_cadence_race.gd`.
- Source plus staggering is the final tree with the same patch, merged by
  hand into `c951beb`'s manual-reset changes, and the same script.

Commands, run as `godot --headless --fixed-fps 60 --path <tree> --script ...`:

- Script `res://tools/planning_cadence_lab/planning_cadence_race.gd` with
  `--course=course.emerald_rally --seed=1 --configs=sync,r6`.
- The same script with `--course=course.canyon_voltage --seed=3 --configs=sync,r1`.
- Script `res://tools/static_clip_lab/validate_static_clip.gd`, no arguments.

| Reproduction | Base plus staggering | Source plus staggering |
| --- | --- | --- |
| Emerald Rally seed 1, `r6` (item 2) | stops at running tick 3204: `planner failed for comet.ai3` | finishes: 7,104 ticks, 8/8, 97.67 to 118.38 s, 11 recoveries, digest `7e22de52fd48` |
| Canyon Voltage seed 3, `r1` (item 3) | stops at running tick 2055: `comet.ai1: prediction/commit discrepancy 0.037442 m exceeds 0.001000 m` | finishes: 7,257 ticks, 8/8, 111.67 to 120.93 s, 7 recoveries, digest `dc0d9c814058` |
| `static_clip` (item 4) | 2 of 27 checks fail | 2 of 27 checks fail, as before (item 4 is not fixed) |

The synchronized races in the same runs give digests `0fd99472478d` (Emerald
seed 1) and `43904ed03e93` (Canyon seed 3). These equal the corresponding
six-course races. Logs: `runs/item3/` (base) and `runs/stagS2/` (source).

## Checks

Paths are relative to `work/agents/jolt-defects/`.

- `ci` stands for `bash <tree>/tools/ci/ci.sh --project <tree> --out <dir>
  --godot /opt/homebrew/bin/godot --no-color --timeout 900`.
- `base2` is a plain `git archive c951beb`.
- `final2` is a fresh `git archive c951beb` with the diff applied by
  `patch -p1`.
- The diff was checked without this document. The final diff differs from
  the checked one only by adding this file (below).

| Check | Command | Result | Logs |
| --- | --- | --- | --- |
| CI | `ci all` on `final2` | PASS: import, validate, test (42 checks, including `test_jolt_stuck_recovery.gd`, `test_jolt_recovery_anchor_setback.gd` and `test_jolt_manual_reset.gd`) | `ci-final2-all/`, `runs/ci/final2-all.out` |
| Fast labs | `ci labs --tier fast` on `final2` | PASS: 118 labs, runner proof passed | `ci-final2-fast/`, `runs/ci/final2-fast.out` |
| Registry, base | `ci labs --tier fast,extended --registry registry2/base2.list` on `base2` | PASS: 49 labs | `ci-base2-reg/`, `runs/ci/base2-reg.out` |
| Registry, source | `ci labs --tier fast,extended --registry registry2/final2.list` on `final2` | PASS: 50 labs | `ci-final2-reg/`, `runs/ci/final2-reg.out` |
| Digest comparison | `python3 ../jolt-budget-2/scripts/compare_hashes.py ci-base2-reg ci-final2-reg`, and the same with `compare_tokens.py` | as in "Changed traces and digests" | `runs/ci/digest-compare.txt`, `runs/ci/token-compare.txt` |
| Six-course races | `diag_race.gd`, 6 courses x 3 seeds x 2 backends on `base2` and `source2` (both `c951beb`) | as in item 1; identical digests to the `fe74ced` runs | `runs/final3/`, `runs/final/`, `runs/final2/` |
| Regression checks before the fix | the new lab cases on `fe74ced` code (`prefix` tree); the two new tests on `fe74ced` and on `c951beb` | fail as listed in "Summary" | `runs/r1/route-lab-on-base.log`, `runs/item2/planner-lab-before-fix.log`, `runs/item3/inside-start-on-base.log`, `runs/item6/prefix.log`, `runs/item5/prefix.log`, `runs/anchor/prefix.log`, `runs/rebase/base2-test_*.log` |
| Regression checks after the fix | the same on source | pass | `runs/r1/route-lab-source.log`, `runs/item2/planner-lab-after-fix.log`, `runs/item3/inside-start-source.log`, `runs/item6/source.log`, `runs/item5/source.log`, `runs/anchor/source.log`, `runs/rebase/source2-test_*.log` |
| Staggered reproductions | as above | as above | `runs/item3/`, `runs/stagS2/` |
| Budget lab attribution | `jolt_budget_lab.gd` on four single-change copies | as above | `runs/attr/` |
| Pacing | `scripts/pacing.sh` (pacing probe, 2 backends x 3 pacings) on `fe74ced` base and source and on `source2`; `cosmetic_race_integration` and its job-local variants with and without `--fixed-fps 60` | as in item 7 | `runs/item7/`, `runs/rebase/pacing_source2/` |
| Anchor bands | `scripts/anchor_probe.gd --from=0 --to=0 --step=0.25 --quiet=1`, six courses | as in item 1a | `runs/loops/bands_*.log` |
| Patch | `patch -p1` of the final diff on another fresh `git archive c951beb` | applies cleanly and equals `final2` plus this document; `project.godot` unchanged | `scripts/make_diff2.sh` |

Every log under `runs/` and the CI output directories was searched for
`SCRIPT ERROR`, `Parse Error` and `^ERROR:`. The only hits are the CI
runner's deliberate proof labs (`labsproof_error`, `labsproof_allowed`),
which expect them.

Not run:

- Extended rows that exercise only the kinematic `RaceWorld` (course
  landmarks and style, career, local cup, controller input, play check and
  similar). Their code is unchanged except the shared planner floor of
  item 2, and every kinematic digest measured here is unchanged.
- The tick budget tables and any timing.
- No Android build was needed or made.

## Limits

- Item 4 is not fixed. A Jolt car that starts a tick touching a wall with any
  into-wall component still gets no translation, and its speed reading keeps
  rising, until it steers away or the 3 s stuck recovery frees it.
- Jolt AI races finish, but slower than kinematic, by up to 17 s for the
  first finisher on Stormpeak. They also make 8 to 28 invalid-world
  recoveries per race, from motion-tick refusals not addressed here.
- Shortcut-penalty resets on Jolt still recover after the tick's motion
  (outside item 5).
- The six-course runs use one lap, rookie difficulty, synchronized planning
  and seeds 1 to 3. Staggered planning was checked only on the three
  reproductions above.
- Timing was not measured. The new per-leg overlap test in
  `_plan_slide_leg()` and a repeated attempt on a stuck tick add work on the
  Jolt path. The 4 ms p99 budget is out of scope.
- The other labs with the item 7 ordering pattern were not measured.

## Coordinator verification and review

The coordinator applied the worker's diff (sha256 `b1b3b96c...`) to a fresh
`git archive c951beb` and ran, with private `TMPDIR` and XDG paths
(`work/agents/cv3/`):

- the three Jolt recovery tests on `c951beb` and with the change:
  `test_jolt_recovery_anchor_setback` and `test_jolt_stuck_recovery` fail on
  `c951beb` and pass with the change; `test_jolt_manual_reset` passes on
  both;
- the four new or changed lab checks (`race_route`, `classic_planner`,
  `race_motion_final_reuse`, `race_motion_inside_start`) from the change
  against the `c951beb` race sources: 4 of 4 fail; with the change: PASS;
- the seat-assists trace probe on both trees: the kinematic chains are
  identical (solo 5400 ticks `fe43ed06...`, local 3600 ticks `abb5aa62...`);
  the Jolt chains move as expected from the Jolt-only fixes (solo 3600
  ticks `8e7b3279...` to `5942ca53...`, local 1800 ticks `e47cbd64...` to
  `2f48b9ca...`);
- `ci.sh all` and `labs --tier fast` (118 labs) with the change: PASS;
- the worker's registry rows plus seven race consumer rows (`race_world`,
  `race_world_car_selection`, `race_world_course_selection`,
  `local_exhibition`, `career_race`, `quick_race_progress`,
  `course_practice`): 56 rows on `c951beb` and 57 with the change, PASS;
  every digest is identical except `jolt_budget` and
  `jolt_budget_profiled`, which moved to exactly the values above;
- the 72 six-course races: finishers, times, recoveries and results
  digests equal the two tables above for every race, with no script errors.

Both reviews (StepFun step-5 and DeepSeek v4 pro) passed round 1 with
minor findings only. Applied: StepFun's note that "All have identical
digests" conflicted with item 1a; the run list under the results table now
says which runs are before and after item 1a. Declined, open: the station
tolerance is measured on the six courses, not derived as a general bound,
so a tighter bend could refuse a legal crossing and would need
re-measurement (StepFun); `test_jolt_stuck_recovery` checks the stuck
car's progress and pose, not full rollback parity of telemetry, impacts,
rules snapshots and the other cars (StepFun); an on-sample gate is
detected by exact float equality, an exact `Transform3D` comparison
classes a nearly equal first leg as chained (one extra overlap query, no
false refusal), and the new lab row's marker depends on JSON key order,
as the existing `race_motion_final_reuse` row does (DeepSeek).
