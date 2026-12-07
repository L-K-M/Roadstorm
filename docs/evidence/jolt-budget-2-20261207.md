# Jolt race tick budget, round 2: exact resolver and resubmission work (2026-12-07)

Status: integrated on main over `debfeaa` (2026-12-07), after two review
rounds; built and first measured on `6cdd07a`, then rebased onto `4c1fccf`
with the review round 1 fixes. J24 step 1 (close the eight-car Jolt tick budget
before Jolt becomes the default). This change keeps two bit-identical
backend reductions, profiler counters and budget-table tooling. Staggered
5 Hz planning was measured and declined (see "Declined experiment"). The
4 ms p99 budget is not met: no interleaved run of any tree reached it on any
course. The slowest 1% of ticks are contact ticks, and every tick carries
about 0.9 to 1.0 ms of `RaceWorld` work, 0.7 ms of it audio. Jolt is not the
default and nothing here flips `RaceWorld.backend_mode`.

## Scope and source identity

The diff applies to a plain `git archive` of `4c1fccf`. The work was done and
first measured on `6cdd07a`. Between the two, `src/` changed only in boot,
course scenery, the tree generator, Riviera spectacles and `race_world.gd`
(landmark resolution moved before the bake). Of the files this change
edits, only `tools/ci/labs.list` differs between `6cdd07a` and `4c1fccf`, in
rows this change does not touch, and the
`RaceWorld.advance_fixed_tick()` body is unchanged. Nothing was committed and
the main checkout was not touched; `race_world.gd` and `src/audio/` were not
edited.

Godot `4.7.2.stable.official.ed1daf0bf`, headless, `--fixed-fps 60`,
private `TMPDIR` and XDG paths, `HOME` unchanged. The host (14 cores) was
shared with other workers' Godot, CI and review processes throughout, at
1-minute load 6 to 44, recorded around every timed run. Absolute times are
indicative only, and trees are compared only within interleaved batches.

## Changes

| Change | Files |
| --- | --- |
| No-contact fast path and single-scan correction in the car-car resolver | `src/simulation/car_car_resolver.gd`, new fast lab `tools/car_car_resolver_lab/validate_no_contact_shortcut.gd`, `tools/ci/labs.list` (one row) |
| Resubmission reuse of final-phase slide legs | `src/race/race_motion_tick.gd`, new fast lab `tools/race_motion_tick_lab/final_reuse_lab.gd` (with entry script and `.uid` files, as in that directory), its `README.md`, `tools/ci/labs.list` (one row) |
| Profiler counters: planner calls and resubmissions per tick, resubmissions by refused status and kind | `src/race/race_tick_profiler.gd`, `src/race/race_jolt_backend.gd` (two null-guarded calls) |
| Budget lab: tick classes, resubmission and replan reports, `--attribute-world`; interleaved budget table | `tools/jolt_budget_lab/` (`jolt_budget_lab.gd`, `README.md`, new `run_budget_table.sh`, new `summarize_table.py`) |

No handling, physics parameter or motor code changed. The resolver lives in
`src/simulation/`, so its change is there.

### No-contact fast path in the car-car resolver

- `_emit_apart()`: before building work bodies, when every enabled pair is
  rejected by both of the full solve's own pair tests (the swept bounding
  circle test of `_sweep_pair()` and the end-pose height and bounding circle
  test of `_end_overlaps()`, same expressions on the same values), the
  resolver emits every proposal unchanged with no world query, exactly as the
  full solve does for that case. The pair test runs first in input order
  (both tests are symmetric in the two cars: negated differences, commutative
  sums), so a tick with a pair in reach costs only the per-car reach and a few
  pair tests; validation and the ID sort run only once every pair is apart.
  Any participant that would need validation or a refusal falls through to
  the unchanged full solve. Witness validation runs on both paths
  (`_accept()`).
- `_correct_positions()`: one `_end_overlaps(bodies, 0.0)` scan per pass,
  filtered by `depth > contact_slop_m`, replaces the pass scan and also serves
  the residual report when the pass finds nothing to correct. The filtered
  list is the same objects in the same order, and no body moves in between.

Exactness: `validate_no_contact_shortcut.gd` (fast lab
`car_car_resolver_no_contact_shortcut`, about 2 s) compares the resolver with
a verbatim copy of the old path. `ok`, reason, digest, serialized outcomes
and response trace digest must match bit for bit on:

- 1,200 random fields of 2, 4, 8 or 16 cars (spread, bunched and layered,
  input order different from ID order, some cars contact-disabled, half of
  them in an analytic two-wall world);
- 200 two-car fields at the swept-circle equality boundary, in both input
  orders;
- 400 vertical fields of 2, 3, 4 or 8 cars with hull heights of 0.5 to
  2.25 m, start heights of 0 to 2.5 m and vertical travel of up to 1.25 m
  per tick, stacked in plan, close or spread;
- 64 two-car cases that only height separates at the end pose: overlapping,
  touching or apart at the start, crossing during the tick, and exactly at
  |dy| equal to the half-height sum. Each is placed stacked in plan, inside,
  at and outside the planar cheap reject, in both input orders. Except at
  the equality placement, each must also take the expected path: the full
  solve unless the planar cheap reject holds;
- edge and refusal cases.

Result: 1,922 checks, 0 failed. 698 results came from the shortcut, 170 of
them in vertical cases, where the height test skipped 474 pairs. 427 fields
had contacts, including 12 of the two-car height cases.

Review round 1 asked whether a pair that overlaps in plan and is separated
only vertically at the end could take the shortcut. That is the stacked
`start_overlap_end_apart` case (1 m hulls at heights 0 and 0.5, the upper
car rising 1 m). The planar cheap reject fails, so `_emit_apart()` returns
false, and the full solve finds the contact at the tick start. The results
match.

Mutation check on the lab: without the swept test, 54 checks fail (53 in
the vertical cases, including the stacked case above), because the end-pose
tests alone take the shortcut where the full solve finds a contact. Without
the end-pose tests nothing changes: once the swept test holds, the end-pose
circles are apart by more than the speculative margin (validated to 0 to
0.5 m), so they decide nothing beyond rounding. Without both, 485 checks
fail.

Shortcut use on `4c1fccf`, synchronized planning, one budget run per course
with a counting copy of the source tree (static counters and one print;
traces equal to base; logs `work/agents/jolt-budget-2/runs/r4c/instr/`): of
1,501 to 1,515 resolver calls per run, the shortcut answered 529 on Riviera
Run, 409 on Stormpeak Finale and 85 on Alpine Switchback, and none on Metro
Sunset, Canyon Voltage or Emerald Rally, where some pair is always in reach.
On those three courses every call takes the full solve, and only the
single-scan correction applies. The round 1 counting copy gave the same
counts.

### Resubmission reuse

The profiler now counts resubmissions by refused status and kind
(`RaceTickProfiler.note_resubmission()`, read by the budget lab). An
invalid-world recovery counts only after its preparation succeeded, so a
refused preparation is not reported as a resubmission. A yaw retry
refused at the static plan stage already reuses every other car's initial
plan (2026-12-06), so the remaining cost there is the retried car's own
planning. Rerunning only the changed car's final plan applies to final-plan
refusals.

`src/race/race_motion_tick.gd`: when a submission is refused in its final
phase while plan reuse is enabled, its per-car records are kept (a reference,
no copy). Each car whose final legs were planned also gets a byte key of the
inputs they were planned from: body and hull identity, hull size, tick-start
transform and start heading, resolver travel, correction and final heading
(`_final_leg_key()`, `var_to_bytes`, so a signed-zero difference counts). The
key is taken before `tick()` returns, so the caller's in-place edits of the
same `CarInput` objects cannot reach it. On the resubmission a car whose
current key equals the kept key reuses its earlier travel and correction
plans instead of sweeping again. Slide legs query only static geometry,
which does not change within a tick. A first submission that commits builds
no key and compares nothing. An earlier version cached every slide leg on
every submission and cost 0.033 to 0.047 ms per tick in the final-plan
phase (profiled on `6cdd07a`, five courses) for savings on at most 4 ticks
per 1,500; it was replaced.

Review round 1 found that the first version of the match compared the kept
`CarInput` with itself (the backend edits inputs in place), so its body,
pose and heading checks always passed, and that `==` treats -0.0 as 0.0.
Race traces were not affected: the backend edits only the refused car, and a
refused car never has planned legs to reuse. The regression lab
`tools/race_motion_tick_lab/final_reuse_lab.gd` (fast lab
`race_motion_final_reuse`, about 2 s) fails on that version (10 of 48
checks) and passes on this one (6 cases, 50 checks). On one coordinator with
reuse enabled, a moving, yawing car is planned and a second car is refused
in the final phase. The refused car is then deactivated and the first car
edited in place:

- unchanged;
- pose shifted by 0.5 m;
- pose x changed from 0.0 to -0.0;
- start heading changed from 0 to 1e-9, and from 0.0 to -0.0;
- proposed travel changed.

The car must reuse its legs (the same Plan objects) only when unchanged.
Each pose or heading edit must leave the resolver outcome bit-identical, so
that only the pose and heading part of the key decides. Every resubmitted
result must equal, byte for byte, a fresh coordinator's result in an
identical new world. The lab also calls the match directly with outcomes
that differ only in travel x (-0.0), correction x (-0.0), travel z (one
step) and final heading (1e-12); none may match.

Resubmissions per 1,500 running ticks on `4c1fccf` (profiled source runs;
both runs per course gave the same counts, and base runs the same trace):

| Course | Yaw retries after a static-plan refusal | Recovery resubmissions by refused stage | Ticks with 8, 6 or 7, 1 and 0 planner calls |
| --- | ---: | --- | --- |
| Riviera Run | 87 | static 3 | 116, 9, 10, 1,365 |
| Metro Sunset | 42 | static 2 | 122, 3, 2, 1,373 |
| Alpine Switchback | 65 | static 2, final 14 | 109, 16, 16, 1,359 |
| Canyon Voltage | 66 | static 3 | 121, 4, 4, 1,371 |
| Emerald Rally | 247 | static 2, probe 1 | 121, 4, 4, 1,371 |
| Stormpeak Finale | 108 | static 1, final 2 | 120, 5, 5, 1,370 |

Reuse applies only after a final-plan refusal: 14 resubmissions on Alpine
Switchback, 2 on Stormpeak Finale, none elsewhere. The yaw retries are
static-plan refusals that the 2026-12-06 initial-plan reuse already covers.
Under synchronized planning about 8% of ticks run all eight planners.

With the bit-exact match, the counting copy still reused the final legs of
13 cars on Alpine Switchback (of 10,931 final-phase car plans in the run)
and 2 on Stormpeak Finale (of 11,251), and none elsewhere, with traces equal
to base (logs `work/agents/jolt-budget-2/runs/r1/instr/`). The saving is
exact but too small to show in a timing table.

## Trace identity against 4c1fccf

Every race trace and digest checked is unchanged against `4c1fccf`, so no
re-baseline is needed. This holds for the tree before review round 1 and
for the final tree.

Budget lab, all six courses, eight runs per course before round 1 (base and
source, two unprofiled and two profiled runs each), one run of the final
source tree and one run of each counting copy, all with the same values per
course:

| Course | `trace_sha256` | `final_digest` |
| --- | --- | --- |
| Riviera Run | `49d8ce11908cda27af1314cd89e15c4800c1ba9adae2a32a029751277a1a8bfc` | `0dd7877ebb82...` |
| Metro Sunset | `ee3909be0f4c9a606e71f382646a496bc64e76aab7fac8b63fa09d93eb05d734` | `d451d01f5b03...` |
| Alpine Switchback | `50c24a0f68f88de26c84d206714041b1a42c0290caf9e44dc32fb8787186827c` | `29d5d0f9a401...` |
| Canyon Voltage | `59327db299747bf13065698fc75683a33c0da6bbebaae9817ca2a2f8ad528e09` | `336d277d12c7...` |
| Emerald Rally | `89caae0447c0fe5a4b455c219bdee14428ec29dea2a96885a643b2974b3233e2` | `7a1ce51d29c1...` |
| Stormpeak Finale | `ac1e2fc156376112514397667354c9afdad0fd39de6d35bccf58636f70bcf65c` | `6c4336567b44...` |

Registry labs (Jolt, AI and race consumers; 43 rows on base, the same 43
plus the two new rows on the final source tree; command under "Checks")
passed on both trees under `--fixed-fps 60`. All 172 64-hex digests that 19
of these labs print match in order, among them:

| Lab | Digests (base = source) |
| --- | --- |
| `cosmetic_race_integration` | trace `7b75e0fd271edea40fef56aa5ff4e4c9caf679400069434b4aa354c9185f3392`, as on `4c1fccf` |
| `impact_feed_race_simulation` | trace `8eb09534...55165`, result `9fc90784...4b6bc` |
| `jolt_bridge` | state `0d81e6c2...b2e49` |
| `jolt_host_preparation` | after decision `c2f09d19...a48e5` |
| `jolt_training_host` | course `b2813e60...909f7`, state `3f1da6d0...843db`, initial `d6f7aa37...154b3` |
| `jolt_scenario` | eight state digests, `23764777...71bac` to `2d5cec7f...aa388` |
| `jolt_tick_retry` | control and retry `94562697...3decd`, `ae4c848e...7df0c` |
| `jolt_full_race` | completion `4126b9e5...f832d`, `fd186557...a6ebb` |
| `jolt_eight_car` | pose `8fad648a...d3b36`, `23a988b1...d0c55`, `bc15df9c...c1ee3` |

A wider comparison of every hex token of 8 or more characters and every
digest, hash, trace or sha field in the 51 lab logs of both runs (746 tokens)
differs only in `jolt_contact_wall`: its source identity map hashes the
changed `race_jolt_backend.gd` and `race_motion_tick.gd` and the scratch
copies' `project.godot` (different `config/name`), and `wall_collider_id` is
an engine object ID. Its contact metrics match.

## Budget measurement

Method: `tools/jolt_budget_lab/jolt_budget_lab.gd` on the real race scene,
181 countdown ticks, then 1,500 running ticks with the scripted human command;
every `RaceWorld.advance_fixed_tick()` is timed. p99 is the value at sorted
index `ceil(0.99 n) - 1`, the 16th slowest of 1,500 ticks. Batches run
through `run_budget_table.sh`, interleaved per course.

Two interleaved batches on `4c1fccf`, base (plain archive) and source (this
diff), at 1-minute load 6 to 15: unprofiled (`--repeats 1`, order base
source source base per course) and then profiled (`-- --profile`, same
order). Logs: `work/agents/jolt-budget-2/runs/r4c/table/runs/` and
`runs/r4c/profiled/runs/`.

| Course | Tree | Whole-tick p99 per run, ms (2 unprofiled, 2 profiled) | Median p50 of the 4 runs | Backend p99, profiled | Pair resolver mean, profiled | Final plan mean, profiled |
| --- | --- | --- | ---: | --- | --- | --- |
| Riviera Run | base | 5.07, 5.33, 7.57, 5.04 | 4.05 | 6.17, 4.10 | 0.268, 0.262 | 0.250, 0.244 |
| Riviera Run | source | 5.22, 5.43, 5.27, 5.21 | 4.16 | 4.23, 4.25 | 0.249, 0.248 | 0.256, 0.257 |
| Metro Sunset | base | 6.38, 5.36, 4.64, 4.56 | 4.03 | 3.76, 3.72 | 0.351, 0.347 | 0.242, 0.239 |
| Metro Sunset | source | 5.19, 5.51, 4.64, 4.56 | 4.17 | 3.80, 3.72 | 0.348, 0.346 | 0.244, 0.243 |
| Alpine Switchback | base | 5.40, 5.38, 5.21, 5.05 | 4.25 | 4.22, 4.15 | 0.302, 0.302 | 0.252, 0.249 |
| Alpine Switchback | source | 5.54, 5.41, 4.48, 8.13 | 4.15 | 3.66, 6.51 | 0.269, 0.294 | 0.231, 0.245 |
| Canyon Voltage | base | 5.05, 4.79, 5.04, 4.64 | 4.05 | 4.14, 3.74 | 0.368, 0.333 | 0.244, 0.222 |
| Canyon Voltage | source | 5.01, 4.74, 4.54, 4.46 | 3.86 | 3.70, 3.65 | 0.334, 0.334 | 0.224, 0.224 |
| Emerald Rally | base | 4.96, 4.93, 5.21, 5.42 | 4.12 | 4.25, 4.47 | 0.297, 0.313 | 0.217, 0.229 |
| Emerald Rally | source | 4.87, 4.76, 5.58, 5.32 | 4.13 | 4.34, 4.29 | 0.299, 0.300 | 0.223, 0.225 |
| Stormpeak Finale | base | 4.89, 13.66, 5.28, 5.36 | 4.11 | 4.31, 4.33 | 0.264, 0.264 | 0.261, 0.259 |
| Stormpeak Finale | source | 5.09, 5.46, 5.29, 5.27 | 4.19 | 4.34, 4.32 | 0.246, 0.246 | 0.261, 0.262 |

- No run of either tree reached 4 ms whole-tick p99 on any course. The
  lowest were 4.46 ms (source, Canyon Voltage) and 4.56 ms (base, Metro
  Sunset). Three runs stalled (base Riviera Run 7.57 ms, base Stormpeak
  Finale 13.66 ms, source Alpine Switchback 8.13 ms) and need reruns in a
  quiet window.
- Without the stalls the trees differ by less than the run-to-run spread.
  Median p50 differs by -0.19 to +0.14 ms per course with no consistent sign.
- The pair resolver mean fell where ticks have no candidate pair: Riviera Run
  (529 such ticks of 1,500) by 0.016 ms, Stormpeak Finale (409) by 0.018 ms,
  about 0.05 ms per such tick. It is unchanged on Metro Sunset and Emerald
  Rally, which have none; Canyon Voltage and Alpine Switchback vary between
  base runs by as much as the difference. The final-plan mean is within
  noise.
- The slowest 16 ticks of every profiled run hold 13 to 16 contact ticks.

On `6cdd07a`, two earlier batches of eight runs per tree per course, at load 6
to 34, gave the same picture: lowest whole-tick p99 per course 4.50 to 5.28
ms, medians about 5 to 6 ms, backend p99 alone mostly 4.0 to 4.6 ms, and no
difference between the trees beyond the run-to-run noise. On a tick with no
candidate pair the pair resolver phase fell from 0.10 to 0.13 ms to 0.047 to
0.058 ms (profiled means), and the final-plan phase mean of the reuse version
was within noise of the tree without it. Contact ticks, which make up 10 to
16 of the 16 slowest ticks in every profiled run, are not affected by either
change.

## Declined experiment: staggered 5 Hz planning

Coordinator decision of 2026-12-07, after measurement: staggered planning is
declined for now and no cadence mechanism is kept in `src/`. It was measured
on `6cdd07a` so a later quiet-window run can revisit it.

What was tried: each car kept exactly its 12-tick (5 Hz) planning cadence,
with a fixed phase `floor(12 k / N)` for slot k of the cars sorted by ID
(eight cars on ticks 0, 1, 3, 4, 6, 7, 9 and 10 of each period), selected by
the Jolt backend only; the kinematic backend stayed synchronized. The patch
against `4c1fccf` is kept in the job area as
`work/agents/jolt-budget-2/repro/staggered-planning-4c1fccf.diff`
(`src/race/race_simulation.gd` only), with the race script
`work/agents/jolt-budget-2/repro/planning_cadence_race.gd` and the fairness
summarizer `work/agents/jolt-budget-2/source/tools/planning_cadence_lab/`.

Reasons for the decline, with the measured numbers:

1. No measurable whole-tick p99 gain on any course. The planner phase p99 fell
   from 0.77 to 1.03 ms to 0.13 to 0.46 ms, and the backend total p99 by about
   0.1 to 0.4 ms on four courses (Alpine 4.71 to 4.50, Emerald 4.26 to 3.98,
   Metro 4.75 to 4.38, Stormpeak 4.35 to 4.21 ms by median; Canyon rose from
   4.26 to 4.43 ms), but whole-tick p99 stayed within run-to-run noise
   because the slowest 1% are contact ticks. The median tick changed by -0.01
   to +0.31 ms per course, since eight ticks in twelve now carry a plan of
   about 0.1 ms.
2. It changes every Jolt race trace. Six-course budget traces, the cosmetic
   race trace (`7b75e0fd...f3392` to `c098db61...ea086`), the impact feed
   race trace and the bridge, training host, host preparation, scenario and
   tick retry digests would need re-baselines, and two scenario labs
   (`static_clip`, `race_backend_runtime`) would need synchronized planning
   pinned.
3. Pace. Fairness by phase slot was fine: over 14 course and seed groups
   (96 AI-only Jolt races, one lap, rookie, seeded grid; every course with
   seed 1 and seed 3, Riviera Run and Metro Sunset also with seed 2; groups
   ran the synchronized race and all eight phase rotations, or `sync`, `r1`,
   `r4` and `r7`), no slot effect on place change (F 0.94, permutation p
   0.57), finish time change (p 0.97) or distance at running tick 5,400 (p
   0.81). But staggered races as a whole covered less distance: at 90 s cars
   were on average 26 to 183 m (by slot) behind the same car in the
   synchronized race, and the synchronized race's rank sum within its group
   was 37.0 against 54.0 expected (one-sided p 0.015, 0.045 corrected for
   three measures; recoveries p 0.11, finishers p 0.58). Finish times of cars
   that finished both races did not change clearly (+0.6 s, interval -1.0 to
   +2.2 s, n 256). No mechanism was found: the planner, observation and
   safety layer read no absolute tick, observations hold no other car's
   intent, and contact ticks were not consistently more frequent.

To revisit: apply the patch to a scratch copy, run the budget table in a
quiet window with three trees (base, base plus patch, candidate), and run
more synchronized seeds per course to settle the pace question.

## Existing defects for the follow-up job

Not fixed here. Commands run from a scratch copy of the named tree, headless:
`godot --headless --fixed-fps 60 --path <tree> --script <script> -- <args>`.
"4c1fccf" is a plain archive; "4c1fccf plus staggering" adds
`repro/staggered-planning-4c1fccf.diff`; both get
`repro/planning_cadence_race.gd` copied to
`tools/planning_cadence_lab/planning_cadence_race.gd` for the race commands.
The race script clears every human flag, so all eight cars are Classic AI.

Every result below was reproduced on both `6cdd07a` and `4c1fccf` with
identical race digests. Logs: `work/agents/jolt-budget-2/runs/r4c/repro/`.

1. A car stays glued to a wall at speed. Course Riviera Run, the
   `static_clip` lab's scripted human (full throttle, steering right for
   running ticks 240 to 360) with AI opponents.
   Command: script `res://tools/static_clip_lab/validate_static_clip.gd`,
   no arguments.
   On 4c1fccf plus staggering: 2 of 27 checks fail. From running tick about
   305 to 490 the human car does not move (distance 70.25 m, lateral 6.93 m)
   while its committed velocity reads 20 to 29.6 m/s along the wall (wall
   normal (-1, 0, 0), velocity (0, 0, -20.5) to (0, 0, -29.2)), with a wall
   witness every tick and no invalid-world recovery; only the stuck-car
   recovery at tick 490 frees it (about 3 s). The base motion and resolver
   code reproduce it, so the defect is in the Jolt wall path.
   On 4c1fccf without staggering: does not reproduce; the lab passes (the car
   reaches the wall at 106.58 m and is recovered at tick 391). It has only
   been reached with staggering.
2. A planner refusal ends a Jolt race. Course Emerald Rally, grid seed 1.
   Command: script `res://tools/planning_cadence_lab/planning_cadence_race.gd`,
   arguments `--course=course.emerald_rally --seed=1 --configs=sync,r6`.
   On 4c1fccf plus staggering: `r6` stops at running tick 3204 with
   `planner failed for comet.ai3` (results digest `623e4a7e8d28`). On
   `6cdd07a` plus staggering, with the refusal detail printed (one extra
   print of `plan.refusal_label`, `plan.refusal_detail` and `plan.telemetry`
   in the `plan.command == null` branch of `race_jolt_backend.gd`):
   `invalid_output intent decoded offset or target speed is not finite`.
   The contact rule's `minf(applied_speed, float(contact["safe_speed"]))` in
   `classic_planner.gd` produced -1.6e-8 m/s and the follower refuses a
   negative target speed.
   On 4c1fccf without staggering: the `sync` race finishes normally (6,977
   ticks, 8 finishers). The state has only been reached with staggering, but
   the code path is the same in both cadences and in the kinematic backend.
3. A prediction/commit discrepancy ends a Jolt race. Course Canyon Voltage,
   grid seed 3.
   Command: the race script with
   `--course=course.canyon_voltage --seed=3 --configs=sync,r1`.
   On 4c1fccf plus staggering: `r1` stops at running tick 2055 with
   `Jolt tick refused: comet.ai1: prediction/commit discrepancy 0.037442 m
   exceeds 0.001000 m` (results digest `d89b395fea8a`). The base motion and
   resolver code reproduce it.
   On 4c1fccf without staggering: the `sync` race finishes (10,891 ticks).
   Only reached with staggering so far.
4. No AI car finishes a lap on Metro Sunset or Stormpeak Finale. Grid seed 1
   (seeds 2 and 3 on Metro and seed 3 on Stormpeak behaved the same).
   Commands: the race script with `--course=course.metro_sunset --seed=1
   --configs=sync` and with `--course=course.stormpeak_finale --seed=1
   --configs=sync`.
   On 4c1fccf without staggering: reproduces. Both races reach the
   12,000-tick cap (200 s) with no finisher, 143 and 184 recoveries. Over 35
   races of either cadence on these two courses no car finished; the other
   courses' synchronized races ended after 6,977 to 10,891 running ticks.

## RaceWorld per-tick work (measured, not edited)

For the separate audio job. `--attribute-world` drives the running ticks
through a step-by-step replica of `RaceWorld.advance_fixed_tick()` (single
view, command override); it reproduced the production trace on all six
courses. Mean ms per tick (p99 in parentheses), one run per course on
`6cdd07a` with staggered planning (the `RaceWorld` parts do not depend on
it):

| Part | Riviera Run | Metro Sunset | Alpine Switchback | Canyon Voltage | Emerald Rally | Stormpeak Finale |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Backend step | 3.835 (4.924) | 3.697 (4.481) | 3.192 (3.945) | 3.242 (3.937) | 3.659 (4.508) | 3.208 (4.417) |
| Audio | 0.781 (1.325) | 0.749 (1.144) | 0.708 (0.793) | 0.694 (0.776) | 0.764 (1.188) | 0.726 (0.917) |
| Status text | 0.096 (0.288) | 0.094 (0.267) | 0.076 (0.131) | 0.077 (0.138) | 0.089 (0.254) | 0.080 (0.105) |
| Spectacles | 0.054 (0.166) | 0.027 (0.087) | 0.024 (0.031) | 0.025 (0.033) | 0.030 (0.082) | 0.026 (0.033) |
| Minimap (every 4th tick) | 0.028 (0.191) | 0.026 (0.157) | 0.023 (0.100) | 0.022 (0.098) | 0.025 (0.163) | 0.024 (0.106) |
| Speed HUD | 0.016 (0.056) | 0.016 (0.054) | 0.013 (0.020) | 0.012 (0.021) | 0.015 (0.060) | 0.014 (0.022) |
| Pose snapshot | 0.009 (0.027) | 0.009 (0.047) | 0.008 (0.011) | 0.008 (0.011) | 0.009 (0.035) | 0.008 (0.011) |
| Camera | 0.010 (0.023) | 0.009 (0.021) | 0.008 (0.011) | 0.007 (0.011) | 0.009 (0.046) | 0.008 (0.013) |
| Car nodes | 0.009 (0.025) | 0.009 (0.040) | 0.007 (0.012) | 0.007 (0.012) | 0.009 (0.045) | 0.008 (0.012) |
| Six other parts, sum of means | 0.016 | 0.015 | 0.012 | 0.012 | 0.015 | 0.013 |
| Whole tick | 4.857 (6.069) | 4.655 (5.537) | 4.074 (4.843) | 4.109 (4.822) | 4.628 (5.589) | 4.117 (5.837) |
| Load, 1 min | 12-15 | 8-11 | 8-8 | 10-10 | 16-17 | 12-12 |

Everything outside the backend step costs 0.87 to 1.02 ms per tick, and
audio is 0.69 to 0.78 ms of it. A split of the audio part on Riviera Run (mean
µs per tick): mix records 26, `AudioDirector.update()` 174,
`AudioMixPlayer.apply()` 119, `_sync_audio_state()` 404. Inside
`_sync_audio_state()`: `set_paused()` plus `set_muted()` 288, a second
`apply()` 108, everything else about 8.

Proposals, in order of expected yield, for the owners of `race_world.gd` and
`src/audio/`:

1. `AudioDirector.set_paused()` and `set_muted()` call `_rebuild_targets()`
   unconditionally, so every tick rebuilds the voice targets three times.
   Return early when the value is unchanged. As far as I read it,
   `_rebuild_targets()` resets and recomputes every target from the stored
   state, so skipping a rebuild with unchanged state should be exact; an
   audio-state comparison should confirm it. About 0.29 ms per tick.
2. `RaceWorld._sync_audio_state()` re-applies the mix that
   `update_audio_mix()` applied a moment earlier. Apply only when the pause or
   mute state changed. About 0.11 ms per tick.
3. Status text, `_update_status()` with `_update_local_status()` (0.08 to
   0.10 ms, p99 up to 0.29 ms): `_update_status()` builds a full
   `simulation.state.snapshot()` per tick to read the countdown, plus the
   flow snapshot, the ranking and `deadline_status()`. Read the countdown
   field directly and only during the countdown, and rebuild the status text
   only when one of its inputs changes.
4. Minimap (every 4th tick, p99 0.10 to 0.19 ms) and Riviera spectacles
   (0.05 ms) are small; leave them.

Proposals 1 and 2 alone would take about 0.4 ms off every tick (measured on
Riviera Run), more than any backend change measured in this round.

## Quiet-window budget table

`tools/jolt_budget_lab/run_budget_table.sh` copies the trees, gives each a
private `config/name`, overlays one budget lab, imports them, runs every
course with interleaved repeats (A B B A per repeat, or A B C C B A for three
trees) and prints the table with `summarize_table.py`, logging the load
average around every run. It refuses an `--out` directory that already
holds files, so a table never mixes in runs of an earlier invocation; tree
directories are resolved and looked up without `eval`, and arguments after
`--` reach the lab unchanged:

```sh
TMPDIR=<tmp> tools/jolt_budget_lab/run_budget_table.sh \
  --tree base=<4c1fccf checkout> --tree source=<candidate checkout> \
  --out <dir> --godot <godot> --repeats 2
```

Runtime here: about 27 s per run. Two trees with two repeats (48 runs) take
about 22 minutes, three trees 32 to 33 minutes, and a profiled pass
(`-- --profile`, `--repeats 1`) about 11 minutes for two trees.

What the quiet-window run must confirm:

1. The 1-minute load logged before each run stays near idle; runs with a
   stall (a p99 several times the others) are rerun, not averaged.
2. Whether every course reaches 4 ms p99 with margin for either tree. This
   round predicts it will not: the best run per course was about 4.5 to 5.3
   ms, and the backend step alone was mostly 3.7 to 4.6 ms. How much a quiet
   host lowers these numbers is unknown.
3. That source is not slower than base on any course at p50 and p99.
4. The trace hashes of the identity table above, on every run.

## Checks

Paths are relative to `work/agents/jolt-budget-2/`. Godot
`/opt/homebrew/bin/godot` (`4.7.2.stable.official.ed1daf0bf`), `TMPDIR` and
XDG paths under the job directory. `ci` stands for
`bash r4c/source4c/tools/ci/ci.sh --project <tree> --out <dir> --godot
/opt/homebrew/bin/godot --no-color --timeout 900`; `base` is a plain
`4c1fccf` archive and `source` is `4c1fccf` plus this diff.

Final tree (after review round 1):

| Check | Command | Result | Logs |
| --- | --- | --- | --- |
| CI | `ci all` | PASS: import, validate, test (26 checks) | `ci-r1-all/`, `runs/r1/ci-all.out` |
| CI tests | `ci test` | PASS: 26 checks | `ci-r1-test/`, `runs/r1/ci-test.out` |
| Fast labs | `ci labs --tier fast` | PASS: 117 labs, runner proof passed; shortcut lab 1,922 checks, final reuse lab 6 cases and 50 checks, heading reuse lab 38 cases and 410 checks, 0 failed | `ci-r1-fast/`, `runs/r1/ci-fast.out` |
| Jolt, AI and consumer registry rows plus the two new rows, source | `ci labs --tier fast,extended --registry registry/r1-source.list` | PASS: 45 labs | `ci-r1-reg-source/`, `runs/r1/reg-source.out` |
| Digest comparison with the base registry run below | `scripts/compare_hashes.py` and `scripts/compare_tokens.py` | as in "Trace identity" | `runs/r1/digest-compare.txt`, `runs/r1/token-compare.txt` |
| Budget lab traces | `godot --headless --fixed-fps 60 --path r4c/source4c --script res://tools/jolt_budget_lab/jolt_budget_lab.gd -- --course=<course> --label=source-r1`, six courses | 6 runs pass, traces as in "Trace identity" | `runs/r1/budget/` |
| Counting copy | the same on `r4c/instr4c-r1` | 6 runs pass | `runs/r1/instr/` |
| Final reuse lab on the version before round 1 | the lab against the earlier `race_motion_tick.gd` | fails as intended: 10 of 48 checks | `runs/r1/final-reuse-on-unfixed.log` |
| Shortcut lab mutations | the lab against `car_car_resolver.gd` without the swept test, without the end-pose tests, without the height test, with a strict height test, without both | 54, 0, 0, 0 and 485 failed checks | `runs/r1/mut-*.log` |
| Budget table runner | the validation errors, then a one-course `--ticks 60` run with `-- --profile` into an output path with a space, then a rerun into the same `--out` | errors reported, run passes with the profile flag reaching the lab, rerun refused | `runs/r1/rbt-errors.out`, `runs/r1/rbt-smoke.out` |
| Patch | `patch -p1` of the diff on a second fresh `git archive 4c1fccf` | equals the source tree; the 148 tracked `.uid` files and `project.godot` unchanged | `scripts/make_diff4c.sh` |

Before review round 1 (`base` has not changed since):

| Check | Command | Result | Logs |
| --- | --- | --- | --- |
| CI | `ci all` | PASS: import, validate, test (26 checks) | `ci-r4c-final-all/`, `runs/r4c/final-ci-all.out` |
| Fast labs | `ci labs --tier fast` | PASS: 116 labs | `ci-r4c-final-fast/`, `runs/r4c/final-ci-fast.out` |
| Jolt, AI and consumer registry rows, base | `ci labs --tier fast,extended --registry registry/r4c-base.list` | PASS: 43 labs | `ci-r4c-reg-base/`, `runs/r4c/reg-base.out` |
| The same rows plus the shortcut row, source | `ci labs --tier fast,extended --registry registry/r4c-source.list` | PASS: 44 labs | `ci-r4c-reg-source/`, `runs/r4c/reg-source.out` |
| Budget table, unprofiled and profiled | `run_budget_table.sh --tree base=<base> --tree source=<source> --repeats 1`, then the same with `-- --profile` | 48 runs pass | `runs/r4c/table/`, `runs/r4c/profiled/` |
| Counting copy | as above on `r4c/instr4c` | 6 runs pass | `runs/r4c/instr/` |
| Defect reproductions | as listed in "Existing defects" | as listed | `runs/r4c/repro/` |

In the timed path, round 1 changed only `race_motion_tick.gd` and
`race_jolt_backend.gd`, and those changes act only on resubmissions after a
final-plan refusal and on a refused recovery preparation. The timings were
not repeated. The final checks used the tree
before the last edits to this document. Every log was searched for
`SCRIPT ERROR`, `Parse Error` and `^ERROR:`. The only hits are in the CI
runner's deliberate proof labs (`labsproof_error`, `labsproof_allowed`),
which expect them.

## Coordinator verification on debfeaa

The coordinator applied this diff (sha256 `9e5800a9...`) to a fresh
`git archive debfeaa` and ran, with private `TMPDIR` and XDG paths: `ci.sh
all` (PASS), `labs --tier fast` (PASS), `run_budget_table.sh --help` (exit
0), and the registry rows on plain `debfeaa` (43 labs) and on the patched
tree (45 labs, the same 43 plus `car_car_resolver_no_contact_shortcut` and
`race_motion_final_reuse`), both PASS. The digest comparison found every
shared lab identical and no difference (`work/agents/jb-verify2/`). None of
the edited files except `tools/ci/labs.list` differ between `4c1fccf` and
`debfeaa`. The timing tables above were not repeated on `debfeaa`. The
three new lab scripts are committed with their `.uid` files.

## What remains before the flip

1. The 4 ms p99 budget. In order of measured size: `RaceWorld` audio
   (proposals 1 and 2, about 0.4 ms per tick, separate audio job), the
   contact-tick resolver path (0.42 to 0.61 ms mean on contact ticks, which
   hold the slowest 1%), and the static, final and commit sweeps and support
   probes per car. Then the quiet-window table above.
2. The existing defects above (separate follow-up job).
3. Whether to revisit staggered planning after a quiet-window run.
