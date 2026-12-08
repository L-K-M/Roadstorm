# Jolt wall slide, item 4 follow-up (2026-12-08)

Status: round 1 reviewed (both reviewers passed with minors), round-1
fixes applied and rechecked on `4a4e8f0`; not committed. This change fixes item 4 of the
Jolt race defects ([evidence](jolt-defects-20261207.md)): a car that starts a
tick touching a wall, with any into-wall component in its proposal, no longer
gets zero translation, and the velocity it publishes agrees with the motion
the tick accepts. The production backend stays kinematic and every kinematic
trace and digest measured here is unchanged.

## Scope and source identity

The work was done on `659240a` ("Add control remapping and device prompts").
`main` then moved to `36ff109` ("Render spectacles on the other five
courses"). That commit changes no file this diff touches and nothing under
`src/race/`, `src/simulation/`, `scenes/`, `tools/ci/`,
`tools/static_clip_lab/` or `tools/race_motion_tick_lab/`; its `src/course/`
changes are course spectacles. The diff is byte-identical against both
bases and applies with `patch -p1` to a plain `git archive 36ff109`. On both
trees, the four trace chains and the seed 1 race digests of `36ff109` equal
those of `659240a`. `36ff109` is the base for every final check below;
development runs on `659240a` are marked as such. Nothing was committed and
the main checkout was not touched.

After review round 1 the change was rebased onto `4a4e8f0` ("Prepare the
0.1.0-dev.2 development pre-release"). `424717d` and `4a4e8f0` change CI
timeouts and the tooling self-test, the version, release notes and
`docs/STATUS.md`; nothing under `src/`, `scenes/`,
`tools/static_clip_lab/` or `tools/race_motion_tick_lab/`. The diff now
applies to a plain `git archive 4a4e8f0`, and its `tools/ci/labs.list` hunk
keeps the new `grip_drift_full` timeout. The round-1 fixes and the checks
repeated on `4a4e8f0` are in "Review"; every other result below is from
`36ff109`.

Setup:

- Godot `4.7.2.stable.official.ed1daf0bf` (`/opt/homebrew/bin/godot`),
  headless.
- Races, probes and labs run with `--fixed-fps 60` unless stated.
- `TMPDIR` and `XDG_*` are private under `work/agents/jolt-wall/`, and
  `HOME` is unchanged.
- Every tree has its own `config/name`.
- Every log was searched for `SCRIPT ERROR`, `Parse Error` and `^ERROR:`.

Job-local scripts (`work/agents/jolt-wall/scripts/`, not part of the diff):

- `wall_watch.gd`: the `static_clip` lab's scripted Jolt race (the human
  steers right for loop ticks 240 to 359 at full throttle) with a per-tick
  trace of the human car. It extends the earlier `clip_watch.gd`.
- `diag_race.gd`: the earlier worker's AI-only race script plus read-only
  wall counters, a per-tick print of sustained speed gaps, and a
  static-clear and off-course check (see "Six-course races"). Race
  behaviour is unchanged: every rerun reproduces the results digests, and
  the base digests equal the earlier evidence.
- `seat_trace_wall_probe.gd`: `work/agents/cv6/seat_trace_probe.gd` plus a
  print of the first ticks with a wall-blocked initial plan.
- Runners: `final_all.sh`, `final_wall.sh`, `gap_races.sh`,
  `final_clip.sh`, `six.sh`, `traces.sh`, `ci_runs.sh`, `ci_reuse.sh`,
  `budget.sh`, and `table.py` for the race tables.

Staggered planning is not in `src/`. The staggered runs use the budget job's
staggering patch (`work/agents/jolt-defects/out/stagger.diff`, one hunk
merged by hand, identical to the earlier `stagS2` tree's
`src/race/race_simulation.gd`) on `659240a` trees.

## Summary

- Root cause: a static plan stops at its first contact. A car that starts a
  tick at a wall is blocked at fraction 0, the resolver and the final phase
  only replan that contact-limited motion, and nothing slides the
  remainder. The velocity loses only its into-wall component, so the motor
  raises the speed reading while the car stays put.
- Fix: `RaceMotionTick` slides a wall-blocked initial plan's remainder,
  without its into-wall component and 0.25 mm off the wall, from the contact
  endpoint, and gives the resolver the slid motion. The published velocity
  removes the into-surface component of every contact on that static path,
  and a car the walls hold still (blocked, no slide carried the remainder,
  at most 1 mm of motion) publishes zero velocity.
- Regression test: the new fast lab row `race_motion_wall_slide` fails 10
  of 19 checks on the base (glue, speed reading, a refused far-from-origin
  slide, corners) and passes with the change. The `static_clip` lab now
  checks the slide and the speed reading and pins the remaining recovery at
  tick 496 instead of 391, with the reason stated.
- Kinematic: every kinematic trace chain, race digest and lab digest
  measured is unchanged.
- Jolt AI races, 18 per tree: all 144 cars finish on both trees, no stuck
  recoveries on either, invalid-world recoveries fall from 273 to 196, and
  the first finisher trails kinematic by +4.63 s on average instead of
  +7.00 s. Four races have a slower first finisher and two have one more
  recovery than on the base.
- Behaviour change to review: a scripted car pinned nose-first against a
  wall now creeps along it at under 1.5 m/s, so its stuck recovery comes
  after 7.4 s instead of 3.1 s (see "The scripted human in the budget and
  runtime labs").
- No new failure: no car clips into a wall or goes beyond the road
  corridor's edge on any tick, and no race ends early.
- Tick cost, measured on a shared host: no change this host can resolve
  (`static_plan` +0.012 ms per tick on average). Neither tree meets the
  4 ms p99 eight-car budget here.

## Reproduction on base

`wall_watch.gd` on the base, synchronized planning (`runs/repro/`, `659240a`;
the same race code as `36ff109`):

| Loop tick | Distance (m) | Lateral (m) | Proposal (m) | Accepted travel (m) | Published speed (m/s) | Travel rate (m/s) |
| --- | --- | --- | --- | --- | --- | --- |
| 386 | 106.261 | 6.643 | (0.1151, 0, -0.3728) | the same | 23.43 | 23.41 |
| 387 | 106.470 | 6.710 | (0.1201, 0, -0.3721) | (0.0675, 0, -0.2091) | 22.30 | 13.18 |
| 388 | 106.573 | 6.711 | (0.0026, 0, -0.3720) | (0.0007, 0, -0.1035) | 22.33 | 6.21 |
| 389 | 106.574 | 6.711 | (0.0026, 0, -0.3724) | (0, 0, -0.0010) | 22.36 | 0.06 |
| 390 | 106.575 | 6.711 | (0.0026, 0, -0.3729) | (0, 0, -0.0010) | 22.39 | 0.06 |
| 391 | 106.575 | 0.000 | invalid-world recovery to the route centre | | 0 | 0 |

- At tick 387 the human meets the right-hand wall (normal
  (-1, 0.0011, 0)). From tick 388 its proposals run along the wall with a
  2.6 mm into-wall component, and the static plan is blocked in its first
  0.25 m substep at fraction 0.41, then 0.004: the car creeps 1 mm per tick
  while its published speed rises.
- At tick 391 the initial plan's endpoint overlaps the wall and the endpoint
  backoff has 0.004 mm of room ("no room" branch, a job-local instrumented
  copy), so the static plan is refused ("accepted endpoint hull overlaps
  static geometry") and the car takes the invalid-world recovery to the
  route centre. This is the `static_clip` lab's synchronized expectation
  (recovery at tick 391).

With staggered planning (base plus the staggering patch) the trajectory
differs and the glue is complete, as the earlier evidence reported:

| Loop tick | Distance (m) | Proposal (m) | Accepted travel (m) | Published speed (m/s) | Stuck timer (s) |
| --- | --- | --- | --- | --- | --- |
| 308 | 70.222 | (0.2665, 0, -0.3387) | (0.0332, 0, -0.0422) | 20.35 | 0 |
| 312 | 70.246 | (0.0024, 0, -0.3426) | 0 | 20.59 | 0.05 |
| 400 | 70.246 | (0.0024, 0, -0.4234) | 0 | 25.43 | 1.52 |
| 488 | 70.246 | (0.0023, 0, -0.4923) | 0 | 29.56 | 2.98 |
| 489 | 70.246 | stuck recovery | | 2.00 | 3.00 |

178 ticks accept no translation while the speed rises from 20.4 to 29.6 m/s;
the 3 s stuck recovery frees the car. At tick 320 the same proposal with its
into-wall component removed plans fully free (0.3505 m), as the earlier
`CLIP_EXP` probe showed.

The six-course AI races on the base have only three single car ticks in
this state (wall contact, at most 1 mm of travel of a longer proposal, more
than 1 m/s reported; 18 Jolt races) and no stuck recovery. The full glue
needs a car whose heading keeps pointing into the wall while it touches it;
the scripted human does that, the AI planner steers away. Partial glue is
common: see "Six-course races".

## Root cause in the current code

Line numbers are those of `36ff109`; the code paths are unchanged since
`c951beb`.

- `RaceWorldPhysics.Session.plan()` (`src/race/race_world_physics.gd:166`)
  sweeps the proposal in 0.25 m substeps and stops at the first contact
  (`if fraction < 1.0: break`, line 224). The remainder left by a contact
  is accepted, not refused.
- `RaceMotionTick.tick()` gives the resolver that contact-limited motion as
  the car's proposed displacement (`src/race/race_motion_tick.gd:278`), with
  `_wall_limited_velocity()` (line 687) as its velocity: the proposal
  velocity minus its component into the initial plan's contacts.
- Without car contact the resolver passes both through unchanged
  (`CarCarResolver._emit_apart()`, `src/simulation/car_car_resolver.gd:815`).
- `_plan_final_phases()` (line 430) replans the resolver's travel from the
  tick start. `_travel_legs()` (line 518) returns no leg when that travel is
  zero, and `_plan_slide_leg()` (line 569) slides only the remainder of the
  resolver's travel, which is already wall-limited.

So a car that starts a tick touching a wall, with any into-wall component,
is blocked at fraction 0 and nothing slides its remainder: zero translation.
Its velocity keeps the along-wall component, the motor builds the next
proposal from it and adds throttle, and the published speed rises with no
motion. `RaceJoltBackend._world_record()`
(`src/race/race_jolt_backend.gd:945`) feeds the rules the accepted travel
rate, so `RaceRules._evaluate_stuck()` (`src/race/race_rules.gd:821`, at
most 0.5 m/s for 3 s) runs its timer while the HUD speed rises.

## The fix

All behaviour changes are in `src/race/race_motion_tick.gd`; the impact
feed and its structure check follow the new published fields.

### 1. Slide the blocked remainder at the static stage

`_plan_initial_slide()`:

- When the initial plan stopped at a wall contact (`has_wall_contact`), the
  remainder of the proposal, with its into-wall component removed along the
  contact normal's road-plane projection, is planned once more from the
  contact endpoint, as `_plan_slide_leg()` and the resolver's `_slide_move()`
  do.
- The slide sweeps with the tick-start basis and installs the proposed basis
  at its endpoint, as the initial plan does, so an endpoint that the
  proposed yaw would push into the wall is checked here.
- The resolver receives the initial plan's motion plus the slide's.
- The final phase is unchanged: it replans a bounded static-safe path to the
  resolver's travel endpoint, and only those legs are committed. The slide
  is a proposal input, never committed itself.
- A slide that cannot be planned, for example because the proposed yaw
  overlaps the wall at the slid endpoint, is dropped and the car keeps the
  contact-limited plan. In the seed 1 development races this happened 3
  times in 6 races.
- The slide is cached with its initial plan (`_CachedPlan.slide_plan`), so a
  same-tick resubmission reuses both. It is published as
  `CarResult.initial_slide_plan`, and its wall contacts are static-stage
  wall witnesses (segment index -1) like the initial plan's.
- `_without_into_wall()` is the one into-wall removal used by the slide,
  `_plan_slide_leg()` and the velocity rule. For a wall normal it is the
  same arithmetic as the code it replaces in `_plan_slide_leg()`.

### 2. Slide clearance

A hull touching a wall is within single-precision resolution of it
(7.6e-6 m at 70 m from the origin, 1.5e-5 m at 150 m). In the first version,
a slide exactly parallel to the wall was refused on Riviera Run with
staggered planning at z = -71.2 m: the cast reported the whole slide free,
but the endpoint overlapped the wall by 1 to 10 micrometres (overlap tests
along the path flipped between true and false). The car stayed glued with a
zero speed from tick 311. The slide therefore also moves
`ENDPOINT_BACKOFF_CLEARANCE_M` (0.25 mm) away from the contact, the
clearance the existing endpoint backoff keeps. The same slide with 0.1 mm of
clearance planned fully free there. The next tick's proposal spends that
gap again, so a car riding a wall stays within 0.25 mm of it.

### 3. Published velocity

`RaceMotionTick.static_velocity()` replaces `_wall_limited_velocity()`:

- Every contact on the static path, the initial plan and then its slide,
  removes the velocity's component into that surface. Before, only the
  initial plan's contact did.
- A car is held by a wall when its static path was blocked by one, no slide
  carried the remainder (there is none, it was blocked too, or it could not
  be planned) and it moved at most the commit tolerance (1 mm) of a longer
  proposal. A held car publishes zero velocity.

Why this rule and not only "clear the along-wall velocity when no
translation is accepted":

- With the slide, the along-wall velocity of a car touching a wall is real:
  the car moves at it. In the reproduction its published speed and travel
  rate now agree within 0.2 m/s on every wall tick.
- A car is still held only when its slide is blocked or cannot be planned.
  Removing the slide contact's into-wall component handles a blocked slide
  in a square corner (velocity zero). In an acute corner one pass over two
  walls leaves velocity into the first wall again (1.2 m/s in the 60 degree
  lab case), so the held-car rule is needed for the speed reading to stay
  at zero.
- "No translation" is judged at the commit tolerance, the smallest move
  this tick treats as motion: on the synchronized base the glued car crept
  1 mm per tick (fraction 0.0039) while reporting 22 m/s.
- The rule also requires that no slide carried the remainder. A version
  that zeroed every move of at most 1 mm trapped the staggered Riviera car
  at the wall: from rest its first proposal is 1 mm, its slide 0.8 mm, so it
  was zeroed again every tick until the stuck recovery. A car whose slide is
  planned in full is now never held, however short its move.
- Clearing all of the velocity rather than only the along-wall part is the
  same thing for a held car: its into-wall part was already removed.

The resolver still receives this velocity as its input and, without car
contact, publishes it unchanged. With car contact, the resolver's own wall
constraints apply as before.

### 4. Impact feed

`RaceImpactFeed._wall_candidates()` checks that a wall event's response
sample reproduces the resolver input. It recomputed the old rule inline; it
now calls `RaceMotionTick.static_velocity()` with the published initial plan
and slide, so the two cannot drift apart. A car whose slide meets a wall
has a second wall witness, which the feed already refuses ("multiple wall
witnesses lack isolated committed samples"), so a wall event still comes
from the initial plan's one wall contact. Its impulse is the response
sample's velocity change: the into-wall component as before, or, on the
tick a held car is stopped, its whole remaining velocity. The feed's retry
fingerprint includes the slide plan, and
`RaceOrderedImpactAdapter.structure_error()` checks its segments like the
initial plan's.

## Regression test

`tools/race_motion_tick_lab/wall_slide_lab.gd` is a new fast lab row,
`race_motion_wall_slide` (about 0.4 s of engine time). It drives one Jolt
car through `RaceMotionTick` for 40 ticks:

- Its velocity points along its heading, with the previous tick's published
  planar speed plus 6 m/s^2, and the proposal is that velocity times the
  tick. That is the race motor at full grip.
- The heading is 0.007 rad into a wall, the Riviera Run proposal's
  2.4 mm per 0.35 m.

The four cases:

- `slide_near_origin` and `slide_far_from_origin` (120 m out, where a
  touching hull is within single-precision resolution of the wall) check
  that every tick commits, that the car reaches the wall and stays on it,
  that every contact tick after the first slides at least 90% of its
  along-wall proposal, that the published planar speed and the accepted
  travel rate agree within 0.5 m/s on contact ticks, and that the committed
  hull never overlaps the wall.
- `corner_90_held` and `corner_60_held` add a front wall at 90 and
  60 degrees. They check that the car slides into the front wall and is then
  held still, and that a held car reports at most 0.05 m/s (half of one
  tick's motor acceleration). The 90 degree case also checks that no
  velocity points into the front wall.

The lab has 19 checks. Direct runs on `659240a` trees, with the lab copied
into the base tree and each variant removing part of the change, give the
table below. The `36ff109` change tree also passes it as a `ci.sh labs` row
(see "Checks run").

| Tree | Failed | Failures |
| --- | --- | --- |
| Base | 10 of 19 | Near origin: 37 glued ticks, 38 speed-gap ticks (worst 23.98 m/s; the car moved 0.75 m in 40 ticks). Far case: refused at loop tick 6 (zero-based) after 3 glued ticks. Corners: the car never leaves the side wall, so it never reaches the front wall, and it reports 12.0 m/s while held for 34 ticks. |
| Change | 0 of 19 | Both slides 14.69 m, 0 glued ticks, worst speed gap 0.0004 m/s. Corners held 20 and 26 ticks at 0.0007 and 0 m/s. |
| Change without the slide clearance | 2 of 19 | Far case refused at loop tick 7 (zero-based; "accepted endpoint hull overlaps static geometry"), so it also has too few contact ticks. |
| Change without the held-car rule | 1 of 19 | 60 degree corner: 26 held ticks report up to 1.21 m/s. |
| Change with neither velocity rule (base velocity) | 2 of 19 | 90 degree corner: one tick with velocity into the front wall; 60 degree corner: held ticks report up to 4.81 m/s. |

So the lab fails on the base for both the glue and the speed reading, passes
with the change, and each part of the change is needed for some check.

## The static_clip lab

The lab's race part drives the scripted Jolt race (steer right for loop
ticks 240 to 359 at full throttle) and checked that the human car takes
exactly one automatic recovery, at tick 391, and that it is not trapped for
two seconds. Tick 391 is the base's glue followed by the "no room" backoff
refusal (see "Reproduction on base"): the pin recorded the defect this
change removes.

Results with the original lab (27 checks):

| Tree | Result | Failures |
| --- | --- | --- |
| Base, synchronized | pass | |
| Base, staggered (`659240a`) | 2 failed | "near-zero clearance retains the existing recovery" (no recovery in 520 ticks), "wall brush does not trap the human car for two seconds" (final distance 70.58 m, 0.33 m past the contact) |
| Change, synchronized | 1 failed | "near-zero clearance retains the existing recovery" (the recovery is now at tick 496) |

With the change the car meets the wall at tick 387 and slides along it for
108 ticks (to 149.55 m against 119.84 m on the base). At tick 496 a grazing
contact's initial plan has an endpoint the backoff cannot clear (instrumented
copy: the "witness overlap or path" branch; a 0.25 mm retreat along a motion
0.4 degrees off the wall moves about 2 micrometres away from it, below
single-precision resolution at z = -149.5), so the plan is refused and the
car takes the existing invalid-world recovery.

The updated lab (31 checks) keeps every existing check and replaces the
recovery pin:

- The human car meets the wall at tick 387 (new pin, synchronized).
- It stays on the wall for at least 100 ticks before any recovery (new).
- On each wall tick after the first and before any recovery, it slides at
  least 90% of its along-wall proposal (new).
- On those ticks its published planar speed and accepted travel rate agree
  within 1 m/s (new).
- It takes exactly one automatic recovery, at tick 496: "a wall endpoint the
  backoff cannot clear retains the existing recovery at tick 496" (was tick
  391, with a code comment giving the reason).
- "wall brush does not trap the human car for two seconds" keeps its 3 m
  margin. Its baseline was the distance at tick 391, where the glued car was
  still at its contact point; it is now the distance at the first wall
  contact (tick 387 synchronized), and the check also requires a wall
  contact (round-1 review fix).

The recovery is still pinned to an exact tick and car, so the check is as
strict as before; it moved because the car now reaches a different wall
state. The tick 496 recovery is a remaining limit (see "Limits"), not a
behaviour this change adds: the backoff refusal path is unchanged.

| Tree, `4a4e8f0` (round 2) | Updated lab (31 checks) | Contact distance, final distance (m) |
| --- | --- | --- |
| Base, synchronized | 4 failed: 3 wall ticks before the recovery, 3 short slides, 3 speed gaps, recovery at 391 | 106.47, 119.84 |
| Base, staggered | 5 failed: wall at 308, 180 short slides, 180 speed gaps, no recovery, trapped | 70.22, 70.58 |
| Change, synchronized | pass | 106.63, 149.55 |
| Change, staggered | 2 failed: the two synchronized pins (wall at 308, recovery at 484) | 70.52, 144.22 |

The same failures and counts were seen on `659240a` with the first version
of the updated lab (baseline at tick 391; `runs/lab/`). Round 2 logs:
`runs/lab2/`.

The staggered failures on the base are the two the earlier evidence reports
(2 of 27 checks): both are the glue. With the change, staggered planning passes
every behavioural check (175 wall ticks, 0 short slides, 0 speed gaps, not
trapped; final distance 144.22 m against 70.58 m) and fails only the two
tick pins, which name synchronized ticks. Staggered planning is not in
`src/`, so the pins stay synchronized; a staggering change will need to
restate them.

## Trace chains

`work/agents/cv6/seat_trace_probe.gd` copied into each imported tree root,
`godot --headless --fixed-fps 60 --path <tree> --script res://seat_trace_probe.gd -- <args>`
(`runs/final/traces-base`, `runs/final/traces-change`, on `36ff109`; the
`659240a` runs gave the same eight chains):

| Chain | Base `36ff109` | Change |
| --- | --- | --- |
| `solo 5400` (kinematic) | `fe43ed06e2a7a4dec059ebb14b2036391daf9266a56674ec3fcf25f62bc3c164` | `fe43ed06e2a7a4dec059ebb14b2036391daf9266a56674ec3fcf25f62bc3c164` |
| `local 3600` (kinematic) | `abb5aa62883797a7571a7841ece1caaa6ee9cd9099bbf90c258949f1229465fd` | `abb5aa62883797a7571a7841ece1caaa6ee9cd9099bbf90c258949f1229465fd` |
| `solo 3600 jolt` | `5942ca53ac5c66f055401714a0cd1912256d1763afad645666bc4e93ec4adf2c` | `9f0802e7fa9434875342bad39a170ac12d843da5e9fbd2a0142da4384afdfaac` |
| `local 1800 jolt` | `2f48b9cafa5731a2670da9cb149f3cc11409e91b37c36315ac5adcf562aeed13` | `26a6905846f0345d13005b87519495d661a8de99f9f7e673d3e07d6d81fe76dd` |

The base chains equal the expected `659240a` values. The kinematic chains
are unchanged: the kinematic backend does not call `RaceMotionTick`. All
eight runs exited 0 with no `SCRIPT ERROR`, `Parse Error` or `ERROR:` line.
Six of the eight runs, on both trees, print the engine's exit-time
"ObjectDB instances were leaked" warning (46 to 54 instances); it is not new.

The two Jolt chains move because their races contain wall-blocked initial
plans, which now slide. `seat_trace_wall_probe.gd` (the probe plus a print
of each car with a wall-blocked initial plan; `solo 1200 jolt` and
`local 600 jolt` on `659240a` trees) shows where:

- Solo: the first wall-blocked initial plan is the human at loop tick 856,
  0.521 of 0.659 m; the change adds a 0.138 m slide. The checkpoint digest
  is the same at tick 600 (`b4d925fe...`) and differs at tick 1200.
- Local: the first is `local.p3` at loop tick 344, 0.214 of 0.250 m, plus a
  0.032 m slide. The tick 600 checkpoint differs (`f4b3d35f...` against
  `ef54cd89...`). On the base the local human is glued at ticks 357 to 359
  (0.58, 0.36 and 0.04 mm accepted of 0.15 m proposals); with the change it
  slides 0.134 to 0.135 m on each of those ticks.

## Six-course races

`diag_race.gd` (AI-only, eight cars, one lap, rookie, synchronized planning),
six courses, grid seeds 1 to 3, both backends, on `36ff109` base and change
(`runs/final/`, `scripts/final_all.sh`, four races at a time). All 72 runs
exited 0 with no `SCRIPT ERROR`, `Parse Error` or `ERROR:` line, no race
stopped early, and every kinematic results digest is identical on both
trees. The base Jolt digests equal those of the earlier evidence's source
(`c951beb`). "Stuck" counts automatic stuck recoveries that are not
invalid-world recoveries.

| Course | Seed | Kinematic finished, first (s) | Jolt base finished | Jolt base first (s), vs kinematic | Jolt base invalid-world / stuck | Jolt change finished | Jolt change first (s), vs kinematic | Jolt change invalid-world / stuck |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Riviera Run | 1 | 8/8, 100.58 | 8/8 | 109.25 (+8.67) | 14 / 0 | 8/8 | 101.90 (+1.32) | 13 / 0 |
| Riviera Run | 2 | 8/8, 98.58 | 8/8 | 102.47 (+3.88) | 16 / 0 | 8/8 | 107.27 (+8.68) | 17 / 0 |
| Riviera Run | 3 | 8/8, 96.82 | 8/8 | 100.35 (+3.53) | 16 / 0 | 8/8 | 100.05 (+3.23) | 15 / 0 |
| Metro Sunset | 1 | 8/8, 107.25 | 8/8 | 108.60 (+1.35) | 11 / 0 | 8/8 | 105.07 (-2.18) | 4 / 0 |
| Metro Sunset | 2 | 8/8, 104.00 | 8/8 | 107.93 (+3.93) | 8 / 0 | 8/8 | 105.35 (+1.35) | 7 / 0 |
| Metro Sunset | 3 | 8/8, 102.47 | 8/8 | 106.32 (+3.85) | 9 / 0 | 8/8 | 105.15 (+2.68) | 6 / 0 |
| Alpine Switchback | 1 | 8/8, 106.87 | 8/8 | 119.13 (+12.27) | 28 / 0 | 8/8 | 118.58 (+11.72) | 19 / 0 |
| Alpine Switchback | 2 | 8/8, 107.05 | 8/8 | 119.25 (+12.20) | 25 / 0 | 8/8 | 117.05 (+10.00) | 18 / 0 |
| Alpine Switchback | 3 | 8/8, 105.62 | 8/8 | 121.20 (+15.58) | 25 / 0 | 8/8 | 118.58 (+12.97) | 19 / 0 |
| Canyon Voltage | 1 | 8/8, 113.67 | 8/8 | 114.52 (+0.85) | 11 / 0 | 8/8 | 110.63 (-3.03) | 10 / 0 |
| Canyon Voltage | 2 | 8/8, 110.55 | 8/8 | 114.73 (+4.18) | 12 / 0 | 8/8 | 112.92 (+2.37) | 8 / 0 |
| Canyon Voltage | 3 | 8/8, 109.25 | 8/8 | 115.72 (+6.47) | 11 / 0 | 8/8 | 116.58 (+7.33) | 8 / 0 |
| Emerald Rally | 1 | 8/8, 99.42 | 8/8 | 103.05 (+3.63) | 11 / 0 | 8/8 | 96.15 (-3.27) | 7 / 0 |
| Emerald Rally | 2 | 8/8, 96.22 | 8/8 | 100.98 (+4.77) | 8 / 0 | 8/8 | 101.27 (+5.05) | 9 / 0 |
| Emerald Rally | 3 | 8/8, 94.82 | 8/8 | 103.05 (+8.23) | 11 / 0 | 8/8 | 96.40 (+1.58) | 4 / 0 |
| Stormpeak Finale | 1 | 8/8, 110.72 | 8/8 | 127.85 (+17.13) | 21 / 0 | 8/8 | 121.52 (+10.80) | 9 / 0 |
| Stormpeak Finale | 2 | 8/8, 107.57 | 8/8 | 118.02 (+10.45) | 18 / 0 | 8/8 | 114.93 (+7.37) | 14 / 0 |
| Stormpeak Finale | 3 | 8/8, 106.20 | 8/8 | 111.17 (+4.97) | 18 / 0 | 8/8 | 111.62 (+5.42) | 9 / 0 |

Totals over the 18 Jolt races per tree:

| | Base | Change |
| --- | --- | --- |
| Finishers | 144 of 144 | 144 of 144 |
| First finisher behind kinematic | +0.85 to +17.13 s, mean +7.00 s | -3.27 to +12.97 s, mean +4.63 s |
| Invalid-world recoveries | 273 (8 to 28 per race) | 196 (4 to 19 per race) |
| Stuck recoveries | 0 | 0 |
| Car ticks with a wall witness | 6,554 | 8,790 |
| ... whose published planar speed and accepted travel rate differ by more than 1 m/s | 6,089 | 371 |
| Car ticks at a wall on the previous tick too | 320 | 497 |
| ... with such a speed gap | 294 (up to 36.6 m/s) | 18 (up to 29.8 m/s) |
| Held car ticks (wall witness, at most 1 mm of a longer proposal) | 3, all reporting more than 1 m/s | 0 |
| Wall-witness car ticks whose committed hull is not static-clear | 0 | 0 |
| Largest route lateral offset of any car, Metro Sunset / other courses | 9.86 m / 7.86 m | 9.86 m / 7.87 m |
| Lowest car body, per course | equal on both trees | equal on both trees |
| Car ticks beyond the local corridor half-width (`4a4e8f0`) | 0 of 1,007,583 | 0 of 995,695 |
| Smallest margin to the corridor edge, any car and tick (`4a4e8f0`) | 0.067 m | 0.018 m |
| Car ticks the rules mark off-corridor (`4a4e8f0`) | 0 | 0 |

The static-clear, lateral and height rows come from a third run of the 36
Jolt races (`runs/final-clip/`, identical digests) that also plans a
zero-motion static plan from every wall-witness car's committed pose (the
runtime lab's "static-clear" test) and records each car's route lateral
offset and body height.

The corridor rows answer a round-1 review finding: maximum lateral offset
alone does not show that a car stayed on the course. The same 36 races were
run again on `4a4e8f0` (`runs/r2/`, results digests identical to
`runs/final/`) with a per-tick comparison for every car that did not take
an invalid-world recovery that tick. It uses the rules' own corridor
test (`RaceRules._evaluate_shortcut()`): the route frame's road width at the
car's lap progress, halved, plus the corridor runoff, against the lateral offset the rules saw that tick. It also counts ticks
whose rules record says `on_corridor` is false. No car clips into a wall,
and no car is ever beyond the corridor edge on either tree, so none tunnels
through a wall or leaves the course.

Per race, the change is not better everywhere:

- The first finisher is slower than on the base in 4 of 18 races: Riviera
  Run seed 2 (+4.80 s), Canyon Voltage seed 3 (+0.86 s), Emerald Rally
  seed 2 (+0.29 s) and Stormpeak Finale seed 3 (+0.45 s).
- Invalid-world recoveries rise in 2 races: Riviera Run seed 2 (16 to 17)
  and Emerald Rally seed 2 (8 to 9).
- The Jolt races still trail kinematic by up to 13 s and make 4 to 19
  invalid-world recoveries each. Those come from motion-tick refusals this
  change does not address.

No car in these races stays glued long enough for a stuck recovery on the
base either: the scripted human's heading pins it to the wall, the AI
planner steers away. Most wall contact is a one-tick touch. On the base
such a touch keeps the car's along-wall speed while its travel stops at the
wall, hence 6,089 speed-gap ticks. With the change the car slides on, and
the gap remains mainly on impact ticks, whose travel still includes the
motion into the wall before the contact. Cars have more wall-witness ticks
with the change (8,790 against 6,554); the races take different paths from
the first slide on, and I did not attribute the rise further.

The 18 sustained gap ticks with the change (`runs/final-gap/`, the seven
races rerun with a per-tick print, identical digests):

- 12: the slide was itself stopped by a further contact (a bend in the wall
  or a second wall), so travel stopped short while the along-wall velocity
  stayed. One of them also had car contact. The next tick slides again.
- 4: the initial plan stopped at a contact whose normal is more than 30
  degrees above horizontal, which is not a wall contact, so no slide is
  planned and the velocity is unchanged (base behaviour); the wall witness
  came from the final phase.
- 1: car contact; the resolver moved the car.
- 1: the slide could not be planned and the car moved 3.6 mm of 0.50 m, more
  than the 1 mm held threshold, so it published 30.05 m/s for one tick
  (Stormpeak Finale seed 3, `slidewinder.ai2`, race tick 4901).

Refusals by class, seed 1, from an instrumented copy of each tree on
`659240a` (`runs/dev1/`, results digests identical to the final races):

| Refusal | Base | Change |
| --- | --- | --- |
| "accepted endpoint hull overlaps static geometry" | 531 | 604 |
| "final travel/correction differs from resolver" | 46 (1 above 5 cm) | 39 (5 above 5 cm) |
| "static-world resolver probe failed" | 11 | 9 |
| Invalid-world recoveries | 96 | 62 |
| Slides that could not be planned | not applicable | 3 |

More refusals are now resolved by the backend's yaw retry, fewer end in an
invalid-world recovery. The larger final-travel discrepancies come from the
final phase replanning a straight line from the tick start to the resolver's
endpoint, which can differ from the initial plan plus its slide at a bend;
such a tick is refused as before and the backend retries or recovers.

## The scripted human in the budget and runtime labs

`jolt_budget` and `race_backend_runtime` drive the same scripted human on
Riviera Run for 1,500 ticks: full throttle, steering right for ticks 240 to
359 and 720 to 959, left at 0.7 throttle for ticks 960 to 1019, then
straight on at 0.8 throttle. Its per-tick trace (`jolt_budget_lab.gd
--course=course.riviera_run --ticks=1500 --trace-out=...`,
`runs/budgettrace/`) shows the change in full:

| | Base | Change |
| --- | --- | --- |
| Trajectories part | trace tick 378, as the car reaches the wall | |
| First recovery (invalid-world) | 393: glued at the wall, then the "no room" backoff refusal | 498: after sliding along the wall from 379, the grazing endpoint refusal (as `static_clip` tick 496) |
| Second recovery (invalid-world) | 783 | 838 |
| Pinned nose-first at the wall (heading 82 degrees to it) | from tick 902: no travel after 60 ticks | from tick 957: creeping along the wall, 1.48 m/s falling to 0.48 m/s by tick 1227 |
| Third recovery (stuck) | 1086, 184 ticks after pinning | 1403, 446 ticks after pinning |
| Human distance at tick 1500 | 336.02 m | 248.21 m |
| Invalid-world recoveries, all cars | 6 | 2 |

The last part is a behaviour change to review. Pinned nose-first, the
car's thrust has a small along-wall share (about 14% at 82 degrees). On the
base the glue stops it outright, the stuck timer runs and the stuck
recovery comes after 3 s. With the change the car slides that share along
the wall, and its published speed now agrees with that travel. The travel
stays above the stuck threshold (0.5 m/s) until about tick 1227, so the car
stays pinned for 7.4 s instead of 3.1 s before its stuck recovery. Both
trees reach the wall with the same speed sequence (11.88 to 1.69 m/s in one
tick), 55 ticks apart. A player can steer or reverse out; the AI races made
no stuck recovery on either tree. The stuck rule itself is unchanged and
outside this change.

With `ROADSTORM_STATIC_CLIP_REGRESSION=1` the runtime lab's opt-in
clear-start wall witness fails the same one check on both trees ("clipped
contact retains its collider and shape witness", at tick 1408; 1 of 101
checks on the base, 1 of 93 with the change, `runs/clipwit/`). The witness
already fails on the base, so the change neither fixes nor breaks it.
The check count differs because the lab adds checks per yaw-retry witness.

## Tick cost

Shared-host measurement, not performance evidence. `run_budget_table.sh`
(the existing eight-car Jolt budget lab, 4 ms p99 budget) on `nb-base` and
`nb-change`, 1,500 running ticks per run, every course, one engine process
at a time, order base, change, change, base per course. First unprofiled
(`--repeats 1`, `budget/plain/`), then profiled (`-- --profile`,
`budget/profiled/`), 08:55 to 09:08 CET. No other engine process of
this job ran during the tables, but other jobs on the host did: the 1-minute
load was 4.1 to 7.7.

Unprofiled, whole-tick `RaceWorld.advance_fixed_tick()` p99 in ms:

| Course | Comparison | Base mean p99 | Change mean p99 | Difference | Paired differences |
| --- | --- | ---: | ---: | ---: | --- |
| alpine_switchback | change vs base | 4.196 | 4.325 | +0.130 | +0.496, -0.236 |
| canyon_voltage | change vs base | 4.497 | 4.461 | -0.035 | -0.281, +0.210 |
| emerald_rally | change vs base | 4.549 | 4.404 | -0.146 | -0.057, -0.234 |
| metro_sunset | change vs base | 4.279 | 4.291 | +0.012 | -0.140, +0.164 |
| riviera_run | change vs base | 4.510 | 4.623 | +0.113 | +0.274, -0.049 |
| stormpeak_finale | change vs base | 4.371 | 4.048 | -0.323 | -0.269, -0.377 |

base: 1 of 12 runs at or under 4.0 ms p99; worst run p99 4.673 ms.
change: 0 of 12 runs at or under 4.0 ms p99; worst run p99 4.883 ms.

Profiled, whole-tick p99 in ms:

| Course | Comparison | Base mean p99 | Change mean p99 | Difference | Paired differences |
| --- | --- | ---: | ---: | ---: | --- |
| alpine_switchback | change vs base | 4.311 | 4.395 | +0.084 | +0.163, +0.005 |
| canyon_voltage | change vs base | 4.345 | 4.502 | +0.157 | +0.076, +0.238 |
| emerald_rally | change vs base | 4.392 | 4.354 | -0.038 | -0.157, +0.081 |
| metro_sunset | change vs base | 4.402 | 4.351 | -0.051 | -0.151, +0.049 |
| riviera_run | change vs base | 4.376 | 4.578 | +0.202 | +0.148, +0.257 |
| stormpeak_finale | change vs base | 4.244 | 4.149 | -0.095 | -0.022, -0.168 |

base: 0 of 12 runs at or under 4.0 ms p99; worst run p99 4.633 ms.
change: 0 of 12 runs at or under 4.0 ms p99; worst run p99 4.657 ms.

Profiled backend phases, median over the 12 runs of each tree
(`summarize_budget.py`), ms per tick:

| Phase | Base mean (run range) | Change mean (run range) | Base p99 | Change p99 |
| --- | --- | --- | --- | --- |
| `static_plan` | 0.178 (0.156 to 0.197) | 0.190 (0.168 to 0.212) | 0.254 | 0.290 |
| `final_plan` | 0.229 (0.203 to 0.251) | 0.233 (0.208 to 0.259) | 0.313 | 0.321 |
| `retry` | 0.060 (0.022 to 0.164) | 0.074 (0.032 to 0.176) | 1.054 | 0.977 |
| backend total | 2.958 (2.869 to 3.214) | 3.060 (2.851 to 3.264) | 3.820 | 3.892 |

Reading:

- The slide is extra static planning on wall-blocked ticks. `static_plan`
  rises by about 0.012 ms per tick on average and 0.036 ms at p99, inside
  the run-to-run range of either tree.
- Whole-tick mean p99 moves by -0.32 to +0.20 ms per course. Of the 24
  paired comparisons, 12 are slower and 12 faster with the change, with a
  mean of +0.001 ms. Riviera Run, Canyon Voltage and Alpine Switchback are
  slower in 3 of 4 pairs, Stormpeak Finale is faster in all 4, and one
  tree's runs of one course differ by up to 0.84 ms. This host cannot
  resolve an effect of that size.
- Neither tree meets the 4 ms p99 eight-car budget on this host (1 of 24
  base runs and 0 of 24 change runs at or under 4 ms). The budget remains
  out of reach as before; this change does not move it measurably.
- All runs of one course and tree give one trace hash, and Riviera Run's
  equal the registry `jolt_budget` values (`3023eee99456` base,
  `6c67b8d140de` change).

## Changed traces and digests

### Kinematic

None:

- The two kinematic trace chains (`solo 5400`, `local 3600`) are
  identical.
- The 18 kinematic six-course races have identical results digests on base
  and change (table below).
- Every kinematic lab digest in the fast tier and the registry comparison is
  identical. The kinematic path does not use `RaceMotionTick`; it is reached
  only through `RaceJoltBackend`.

### Jolt races

| Course | Seed | Kinematic digest (base = change) | Jolt base digest | Jolt change digest | Jolt base wall ticks / speed-gap ticks | Jolt change wall ticks / speed-gap ticks / slides |
| --- | --- | --- | --- | --- | --- | --- |
| Riviera Run | 1 | `b5ea16f03314` | `44ceedb8e05a` | `88d1516730f0` | 394 / 366 | 286 / 33 / 285 |
| Riviera Run | 2 | `65b09f04acb3` | `bb903021b712` | `fb61fe13906d` | 263 / 239 | 340 / 36 / 337 |
| Riviera Run | 3 | `69b991531365` | `d44adf804180` | `ce1dd6e83fa0` | 299 / 275 | 330 / 37 / 328 |
| Metro Sunset | 1 | `2b80e0bfdfa3` | `66442cf721d7` | `ff050792230e` | 536 / 498 | 660 / 17 / 659 |
| Metro Sunset | 2 | `bd15da9705e0` | `add31a5c7a15` | `33b79d04eda0` | 520 / 491 | 559 / 6 / 559 |
| Metro Sunset | 3 | `197fc752548e` | `d734c05ad3d1` | `7060e0760436` | 458 / 428 | 620 / 14 / 620 |
| Alpine Switchback | 1 | `89eb656face8` | `b40ebbf32792` | `b2eb8b6ad7a7` | 552 / 508 | 891 / 28 / 888 |
| Alpine Switchback | 2 | `5f4681a8027d` | `63cdc2e2140d` | `b05234f48bf6` | 612 / 575 | 775 / 47 / 774 |
| Alpine Switchback | 3 | `63b6318f8983` | `c63c9529e9c3` | `c0257f68119c` | 496 / 462 | 749 / 30 / 745 |
| Canyon Voltage | 1 | `009a1d83895c` | `4eec4934f3d9` | `86d50440b5e6` | 193 / 179 | 241 / 6 / 241 |
| Canyon Voltage | 2 | `d45eb3f36c75` | `ec911c587b0b` | `7747b6337074` | 188 / 173 | 288 / 9 / 287 |
| Canyon Voltage | 3 | `4cdab1c92a9c` | `43904ed03e93` | `04f847031b02` | 208 / 195 | 289 / 11 / 288 |
| Emerald Rally | 1 | `1f13008f1ea5` | `0fd99472478d` | `d44df4ac80f6` | 167 / 153 | 380 / 3 / 380 |
| Emerald Rally | 2 | `1a2785b7bd23` | `49de3977c987` | `f2ed3f578df8` | 259 / 245 | 256 / 6 / 256 |
| Emerald Rally | 3 | `8bf02309eb64` | `835a3b50786d` | `abae9c7fb553` | 113 / 107 | 443 / 12 / 443 |
| Stormpeak Finale | 1 | `838dde291b9d` | `2b8cca41775f` | `bca865c7fae3` | 382 / 354 | 650 / 29 / 648 |
| Stormpeak Finale | 2 | `94d38a903e71` | `8e81634413ce` | `422fce935dfa` | 527 / 482 | 482 / 23 / 481 |
| Stormpeak Finale | 3 | `5be0c6bdaff5` | `efcde7448106` | `c93b6afcbf6c` | 387 / 359 | 551 / 24 / 546 |

The six-course table uses the first 12 hex digits of each results digest.
Every Jolt race digest changes: each race has wall-blocked initial plans,
which now slide.

### Lab digests

Runs (all on `36ff109` trees; see "Checks run"):

- Fast tier: `ci labs --tier fast`, 118 labs on the base and 119 with the
  change (the new `race_motion_wall_slide`).
- Registry: `ci labs --tier fast,extended --registry registry/ext.list` in
  two shards per tree, 40 extended rows: every row whose name contains
  `jolt`, `race_motion`, `static_clip`, `race_route`, `race_world`,
  `cosmetic_race_integration` or `local_cup`, plus `cosmetic_terrain_organic`,
  `observation_speed`, `cosmetic_envelope_e2e`,
  `impact_feed_race_simulation`, `race_backend_runtime` and `wall_impact`.
  `race_route` and the `race_motion` rows are fast rows and run in the fast
  tier.
- Each pair was compared with `work/agents/cv3/compare_hashes.py` (64-hex
  digests) and `work/agents/jolt-budget-2/scripts/compare_tokens.py` (every
  hex token and digest key) (`ci/fast-digest-compare.txt`,
  `ci/fast-token-compare.txt`, `ci/reg-digest-compare.txt`,
  `ci/reg-token-compare.txt`).

Every lab passes on both trees. Every digest and token is identical except
in these five labs:

- `race_motion_heading_reuse` (fast): 3 of 31 resolver digests, the
  `grazing_wall_gap` cases (wall gaps of 1e-6, 1e-4 and 1e-3 m). The car
  turns 90 degrees on a diagonal proposal that ends at a wall. On the base
  the plan stops at the contact (final origin z 0.99989 for the 1e-4 m gap);
  with the change the remainder slides along the wall to the proposed
  z = 1.0 and the car stays 0.25 mm off the wall (x 0.49964 against
  0.49989). These cases record their results and pass on both trees.
- `jolt_budget` and `jolt_budget_profiled`: `trace_sha256`
  `3023eee994568bbcc3d0322d74b4e2c7d4f62fd0e9ef65f1022deff39c5cc7d4` to
  `6c67b8d140ded28b4d60f4abe84c2fa417466559fce5f98ba7dc33effa1dc013`,
  `final_digest`
  `5e3cfc925f03ec1a23c576d8fb4cf1b984f6a495d082548efc38fb4231da5407` to
  `35e6bbe8e462523629295d1d69ef7938ac196057e4f0cc8b2f1ecf8e924d70f5`.
  Invalid-world recoveries 6 to 2, rules recoveries 7 to 3, the last car's
  distance 336.50 to 248.34 m. The base values equal the earlier evidence's
  source. Mechanism: "The scripted human in the budget and runtime labs".
- `jolt_contact_wall`: `state_digest`
  `c63e3b9f55ad0baa1af6416c8e9e57ce9059bcb29c726c0db3ac3efcc1124ed0` to
  `873771d4110e46d68e27f838a89149bbc4cf8a4c26bf71321c90ff6a5b762d23`. The
  head-on wall stop ends 0.27 mm further from the wall
  (`end_origin_plane_m` -2.15000 to -2.15027). A head-on contact's remainder
  keeps a tiny component that is not into the wall (any length above
  `MIN_SEGMENT_LENGTH_M`, 1e-9 m, counts), so a slide is planned and adds
  its 0.25 mm clearance. The ledger event (tick 144, same severity) is
  identical. The recorded sha256 of the two edited source files and of
  `project.godot` (each tree has its own `config/name`) and the
  run-dependent wall collider instance id also differ.
- `cosmetic_envelope_e2e`: the trace, state, result, car, body and telemetry
  digests of its three cases. The committed pose after the wall contact is
  0.25 mm further from the wall (`exact_front` +0.2501 mm, `rear`
  -0.2499 mm, `underbody` +0.2501 mm along z) and 2 to 4 micrometres
  different in height, for the same reason as `jolt_contact_wall`; collider
  instance ids differ run to run. All 117 checks pass on both trees.

Rows with identical digests include `jolt_full_race` (16), `jolt_eight_car`
(11), `jolt_scenario` (8), `jolt_tick_retry` (4), `jolt_bridge_reset` (4),
`jolt_training_host` (4), `impact_feed_race_simulation` (6),
`cosmetic_race_integration` (6), `race_world` (3),
`race_world_course_selection` (31) and `race_world_car_selection` (52): the
slide changed no hashed state in their scenarios. `static_clip` and
`race_backend_runtime` print no digests; their results are in "The
static_clip lab" and "The scripted human" (`race_backend_runtime`: human
distance 337.55 to 257.49 m, invalid-world recoveries 6 to 2, 98 and 90
checks, all passing).

## Checks run

Paths are relative to `work/agents/jolt-wall/`.

- `ci` stands for `bash <tree>/tools/ci/ci.sh --project <tree> --out <dir>
  --godot /opt/homebrew/bin/godot --source-sha <label> --no-color
  --timeout 900`.
- `nb-base` is a plain `git archive 36ff109`; `nb-change` is another one with
  the diff applied by `patch -p1`, without this document. The final diff
  differs from the checked one only by adding this file.
- The first fast-tier and registry runs, six at once, timed out in the
  headless import (exit 143 at 900 s) while another job's search saturated
  the shared disk. They were rerun with `--reuse-copy` on a private
  `cp -Rp` clone of the same tree's already imported scratch copy (the
  `ci all` copy of that tree, same tools fingerprint; `scripts/ci_reuse.sh`).
  No lab ran on a copy of the other tree.

| Check | Command | Result | Logs |
| --- | --- | --- | --- |
| CI, change | `ci all` on `nb-change` | PASS: import, validate, test (47 checks); 3 engine warning lines (exit-time "ObjectDB instances were leaked"), not fatal | `ci/change-all.out` |
| CI, base | `ci all` on `nb-base` | PASS: 47 checks; 4 warning lines of the same kind, in the same checks plus one | `ci/base-all.out` |
| Fast labs, change | `ci labs --tier fast` on `nb-change` | PASS: 119 labs, runner proof passed | `ci/change-fast.out` |
| Fast labs, base | `ci labs --tier fast` on `nb-base` | PASS: 118 labs, runner proof passed | `ci/base-fast.out` |
| Registry, change | `ci labs --tier fast,extended --registry registry/ext.list --shard k/2`, k = 1, 2 | PASS: 19 + 21 labs | `ci/change-reg-1of2.out`, `ci/change-reg-2of2.out` |
| Registry, base | the same on `nb-base` | PASS: 19 + 21 labs | `ci/base-reg-1of2.out`, `ci/base-reg-2of2.out` |
| Digest comparison | `compare_hashes.py` and `compare_tokens.py`, base against change, fast tier and each shard | as in "Lab digests" | `ci/*-compare.txt` |
| Trace chains | `seat_trace_probe.gd`, four chains per tree | as in "Trace chains" | `runs/final/traces-base/`, `runs/final/traces-change/` |
| Six-course races | `diag_race.gd`, 6 courses x 3 seeds x 2 backends per tree (`scripts/final_all.sh`) | as in "Six-course races" | `runs/final/` |
| Wall counters | the 36 Jolt races again with sustained-contact counters, then 7 of them with a per-tick print, then all 36 with the static-clear and off-course counters (`scripts/final_wall.sh`, `scripts/gap_races.sh`, `scripts/final_clip.sh`) | identical results digests; as in "Six-course races" | `runs/final-wall/`, `runs/final-gap/`, `runs/final-clip/` |
| Scripted human | `jolt_budget_lab.gd --course=course.riviera_run --ticks=1500 --trace-out=...` per tree; `runtime_lab.gd` with `ROADSTORM_STATIC_CLIP_REGRESSION=1` per tree | as in "The scripted human" | `runs/budgettrace/`, `runs/clipwit/` |
| Regression lab, before and after | `wall_slide_lab_entry.gd` on `659240a` base, change and three variants | base 10 of 19 fail, change passes, variants as listed | `runs/lab/final-wall-slide-*.log` |
| `static_clip`, original and updated lab | `validate_static_clip.gd` on `659240a` base, base plus staggering, change, change plus staggering | as in "The static_clip lab" | `runs/lab/static-clip-*.log` |
| Reproduction | `wall_watch.gd` on `659240a` base, base plus staggering, change, change plus staggering, plain and instrumented | as in "Reproduction on base" | `runs/repro/` |
| Development races | seed 1, six Jolt races on instrumented `659240a` copies, refusal classes | as in "Six-course races" | `runs/dev1/` |
| Tick cost | `run_budget_table.sh`, see "Tick cost" | as there | `budget/` |
| Patch | `patch -p1` of the round-1 diff on a fresh `git archive 36ff109` | applies cleanly and equals `nb-change` plus this document; `project.godot` unchanged | `scripts/make_diff.v1.sh` |

Every log under `runs/`, `ci/` and `budget/` was searched for
`SCRIPT ERROR`, `Parse Error` and `^ERROR:`. The only hits, the same on
both trees, are the CI runner's deliberate proof labs (`labsproof_error`,
`labsproof_allowed`), the tooling self-test, and the negative-control setup
errors that `race_world_course_selection`, `race_world_car_selection` and
`race_world_audio` declare in their registry `ERRORS:` allowances.

Not run:

- Extended rows outside the registry list that exercise only the kinematic
  `RaceWorld` (course landmarks and style, career, controller input, play
  check and similar). The change touches only the Jolt motion tick and its
  impact feed, and every kinematic digest measured here is unchanged.
- Staggered planning on `36ff109` trees. It was checked on `659240a` trees,
  and on `4a4e8f0` trees with the `static_clip` lab only.
- No Android build was needed or made.

## Limits

- One slide per static stage. A slide stopped by a further contact (a bend
  in the wall, a second wall) leaves the car short of its along-wall
  proposal for that tick with its along-wall velocity intact (12 sustained
  wall ticks in 18 races). In a corner the walls hold the car and its
  velocity is cleared.
- A slide that cannot be planned (3 in the six seed 1 races) leaves the
  contact-limited plan. If that plan moved the car more than 1 mm, its speed
  reading is not cleared for that tick (one tick in 18 races, 30.05 m/s at
  0.22 m/s of travel).
- The final phase still replans a straight line from the tick start to the
  resolver's endpoint and does not replay the initial plan plus slide. Where
  they part by more than 1 mm the tick is refused, as before, and the
  backend retries or recovers. Seed 1 had 5 such refusals above 5 cm
  against 1 on the base.
- Endpoint backoff refusals remain: a grazing contact whose endpoint the
  backoff cannot clear at single-precision resolution still takes an
  invalid-world recovery (`static_clip` tick 496). The Jolt AI races still
  make 4 to 19 invalid-world recoveries each and trail kinematic by up to
  13 s.
- A car pinned nose-first against a wall with the throttle held now creeps
  along it instead of stopping, so its automatic stuck recovery can come
  several seconds later (7.4 s against 3.1 s for the scripted human). The
  stuck rule was not changed; whether it should treat such a creep as
  stuck is a gameplay decision.
- The slide clearance keeps a car riding a wall about 0.25 mm off it, and a
  head-on stop now ends 0.25 mm further from the wall, since any remainder
  that is not into the wall above 1e-9 m is slid. The clearance is chosen to
  match the endpoint backoff, not measured as a minimum; 0.1 mm also worked
  in the one case tried.
- The slide adds one static plan (casts and an endpoint overlap test) per
  wall-blocked car tick; see "Tick cost" for the measured effect.
- The `static_clip` lab's two tick pins are synchronized-planning values.
  Under the staggering patch they are 308 and 484 and fail (on `659240a`
  and `4a4e8f0` trees).
- The six-course runs use one lap, rookie difficulty, synchronized planning
  and seeds 1 to 3, with AI cars only.
- No Android build was needed or made.

## Review

Round 1: StepFun and DeepSeek reviewed the diff
(`review/implementation/jolt-wall-slide-step-20261208.md`,
`review/implementation/jolt-wall-slide-deepseek-20261208.md`). Both passed with minor
findings only. The coordinator's triage:

Applied (StepFun):

1. The `static_clip` trap check measured from the distance at tick 391,
   four ticks into the slide now that the first contact is pinned at 387.
   The baseline is now the distance at the first wall contact, the 3 m
   margin is unchanged, and the check also requires a wall contact. On
   `4a4e8f0`, synchronized and staggered, the lab gives the same pass and
   fail pattern as before (see "The static_clip lab"); the change passes
   with 42.9 m past the contact (synchronized) and 73.7 m (staggered).
2. The claim that no car leaves the course rested on the largest lateral
   offset and the lowest body height only. A per-tick comparison with the
   local corridor half-width was added to the diagnostic and the 36 Jolt
   races were rerun on `4a4e8f0`: no car is beyond the corridor edge on
   any tick on either tree (see "Six-course races").
3. The far-origin refusal ticks were wrong: they are zero-based loop tick 6
   on the base and 7 without the clearance, not tick 5.

Declined, no change (DeepSeek), each already disclosed or harmless:

- The held-car rule subtracts the summed initial and slide motion from the
  proposal. The 1 mm gate on the accepted motion applies first, so the
  slide's share is negligible whenever the subtraction decides.
- A slide that meets a second wall adds a second wall witness, and the
  impact feed then drops that tick's wall event under its existing
  "multiple wall witnesses" rule. It fails closed: no crash, no wrong event.
- The final phase replans a straight line and can part from the initial
  plan plus its slide at a bend; such a tick is refused and the backend
  retries or recovers ("Limits").
- A head-on stop ends 0.25 mm further from the wall ("Lab digests",
  "Limits").

Accepted as correct and kept disclosed: the scripted car pinned
nose-first at 82 degrees creeps along the wall, so its stuck recovery comes
after 7.4 s instead of 3.1 s. The car does move along the wall, and the
stuck rule is unchanged.

Round-2 checks on `4a4e8f0` (`r2-base` is a plain archive, `r2-change`
the same with the code part of the diff; paths relative to
`work/agents/jolt-wall/`):

| Check | Result | Logs |
| --- | --- | --- |
| `ci labs --tier fast` on both trees | PASS: 118 labs on the base and 119 with the change, runner proof passed. The digest and token comparison equals the `36ff109` one (only `race_motion_heading_reuse` differs, as in "Lab digests"), and every fast-tier digest of each tree equals its `36ff109` value. | `ci2/base-fast.out`, `ci2/change-fast.out`, `ci2/fast-*-compare.txt` |
| `race_motion_wall_slide` row | PASS, 19 of 19 checks (change) | `ci2/change-fast/` |
| `static_clip` row, `ci labs --tier fast,extended --filter static_clip` | PASS on both: the base's 27-check lab (recovery at 391), the change's 31-check lab (contact 106.63 m at tick 387, final 149.55 m, recovery at 496) | `ci2/base-clip.out`, `ci2/change-clip.out` |
| `static_clip` lab directly, synchronized and staggered | as in "The static_clip lab" | `runs/lab2/` |
| Trace chains | solo kinematic `fe43ed06...` and local kinematic `abb5aa62...` on both trees; Jolt `5942ca53...` and `2f48b9ca...` on the base, `9f0802e7...` and `26a69058...` with the change, all as on `36ff109` | `runs/r2/traces-base/`, `runs/r2/traces-change/` |
| 36 Jolt races with the corridor comparison | identical results digests to `36ff109`; 144 of 144 finishers, 273 and 196 invalid-world recoveries, no stuck recovery, no car beyond the corridor edge | `runs/r2/` |
| Patch | `patch -p1` of the round-2 diff on a fresh `git archive 4a4e8f0` | applies cleanly and equals the edited tree; its code part is byte-identical to the one in `r2-change` | `scripts/make_diff.sh` |

`ci all` was not repeated: since the round-1 diff only the `static_clip`
lab, this document and `docs/STATUS.md` changed, and the rebase moved only
the context of the `tools/ci/labs.list` hunk. Every round-2 log was searched
for `SCRIPT ERROR`, `Parse Error` and `^ERROR:`; the only hits are the CI
runner's proof labs.
