# J24 elevated-road repair: independent scoped recheck of b2a9caa

Reviewer: pi coding agent, model `glm-5.4` via provider `zai`
(`PI_MODEL=glm-5.4`, `PI_PROVIDER=zai`, reasoning level high, session
`01a23e06-3403-775a-bae3-6348be6f5897`). Performed 2026-12-03 23:28 to
23:36 CET inside the 13 minute cap. No other b2a9caa reviewer report was read, nothing was written
to the shared root, Git was used read-only, and no agents, clones, GUI or
training were used.

## Verdict

No important finding in the scoped change. The repair places the Jolt hull
on the elevated road at 2120 m for centre and side offsets, the safe
fallback still restores the last static-safe pose without touching
progress, and the ground-level race behaves exactly as on the base. The
4 ms p99 gate remains open (5.472 ms). One minor weakness in the new
regression probe is recorded below; it does not affect the repair.

## Immutable inputs

- Candidate: plain archive `review-b2a9caa-glm54/source`. All 2,410 blob
  entries of `git ls-tree -r b2a9caa` (commit
  `b2a9caac6d0551b0ed646ea4d5162ece95149bc5`, tree
  `f5b38063aa1c9c86276252b51fb3691e71a2ce02`) are present and byte
  identical, checked by independent SHA-1 blob hashing in Python
  (0 missing, 0 mismatched). `git diff --stat a535d72 b2a9caa`: 6 files,
  +291/-7; code changes only in `src/race/race_jolt_backend.gd` (+10/-2),
  `src/race/race_simulation.gd` (+9/-2) and
  `tools/race_backend_runtime_lab/runtime_lab.gd` (+13).
- Base: `a535d725657d9cdfe0305899d250628610623e91`, extracted read-only
  with `git archive a535d72` into `scratch/base-source`, with only
  `runtime_lab.gd` overlaid from b2a9caa (blob `143859f5`, verified).
- Engine: `/opt/homebrew/bin/godot` = `4.7.2.stable.official.ed1daf0bf`.
- Scope of the diff as reviewed: `_route_pose_at` now also returns
  `height_m` (interpolated absolute centreline `position.y`) and
  `banked_right_y` (interpolated `right.y`); `_route_transform` uses
  `height_m + banked_right_y * lateral` instead of `projection.height_m`.

## R1 confirmation by code reading

`RouteMotion.project` sets `height_m = (p_world_position -
best_point).dot(frame["up"])`, a height relative to the route centreline
point. The base `_route_transform` built the query at `y = 0`, projected
it, and assigned that relative value, so the placement ray (`+3 m` to
`-2 m` around the origin) could never reach a road 35 m up.

## Commands and results

### 1. Pinned validation (candidate archive)

```
cd source
J24_PRIVATE_DIR=/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/continuation-20261203/review-b2a9caa-glm54/private \
  /usr/bin/time -p tools/race_backend_runtime_lab/run_validation.sh --private-source
```

Start 23:29:53, end 23:30:45 CET, real 51.53 s, exit 0. Private dir
`private/roadstorm-j24-runtime.1cvC5Q` (import.log, lab.log,
failure-control.log, scan.log).

- Lab: `J24_RUNTIME_SUMMARY` checks 48, failed 0, pass true,
  performance_claim false.
- Timing: `eight_car_tick_p99_ms` 5.472 against budget 4.0,
  `eight_car_tick_budget_pass` false. The budget is reported as a metric,
  not a `_check`, so the run passes functionally and the 4 ms gate stays
  open.
- Other metrics: 1500 sequential ticks, grounded 1500, airborne 0, human
  205.087 m, slowest rival 549.519 m, recoveries 4 (max gain 0.0 m),
  invalid-world recoveries 8, max tick forward gain 0.436 m, 27 physics
  objects, correction and wall witnesses true.
- Failure control: `J24_RUNTIME_FAIL deliberate failure control`, rc=1,
  pass false.
- Scan: files 2366, scripts 444, scenes 16, fails 0, warns 0, PASS.
- Zero `ERROR|SCRIPT ERROR|FATAL|USER ERROR` lines in the three logs.
- Final line: `J24_RUNTIME_VALIDATION_PASS private=.../private/roadstorm-j24-runtime.1cvC5Q`.

Disclosure: my archive-integrity hashing ran from 23:30:01 to 23:30:35
and overlapped the timed 1,500 ticks. It was a short single-threaded
burst, but it may have nudged p99 upward. The gate outcome does not
change (author's unperturbed value 5.301 ms, base 5.357 ms below).

### 2. Placement, fallback and kinematic probe (candidate copy)

Script `scratch/elevated_probe.gd`, run from a scratch copy of the
archive (`scratch/probe-source`, log `scratch/probe-run3/probe.out`):

```
godot --headless --fixed-fps 60 --path scratch/probe-source --script res://elevated_probe.gd
```

23:34:10 to 23:34:22 CET, 87 checks, 0 failed, pass true, exit 0, no
error lines. It reviews the actual `CharacterBody3D` hull, not the return
string, and compares it with `_route_transform` and an independent static
ray. `d` is placed minus expected route column, hull height 1.0 m.

| station | lateral | legal | error | base query y / base ray | placed y | d (x, y, z) | road hit y | banked_right_y |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2120 | -3 | -3 | "" | 0.000 / miss | 36.013 | 0, 0.597, 0 | 35.416 | -0.0439 |
| 2120 | 0 | 0 | "" | 0.000 / miss | 35.881 | 0, 0.597, 0 | 35.284 | -0.0439 |
| 2120 | +3 | +3 | "" | 0.000 / miss | 35.766 | 0, 0.614, 0 | 35.152 | -0.0439 |
| 2120 | +6 | 5.1 | "" | 0.000 / miss | 35.674 | 0, 0.614, 0 | 35.060 | -0.0439 |
| 2110 | 0 | 0 | "" | 0.000 / miss | 35.863 | 0, 0.618, 0 | 35.240 | -0.0482 |
| 2130 | 0 | 0 | "" | 0.000 / miss | 35.784 | 0, 0.629, 0 | 35.149 | -0.0396 |
| 100 | 0 | 0 | "" | 0.000 / hit | 0.551 | 0, 0.551, 0 | 0.000 | -0.0006 |

- Every elevated hull sits exactly on the route column (dx = dz = 0),
  0.55 m to 0.63 m above the static road: 0.5 m hull half height plus
  0.05 m clearance, plus the planar footprint rise on the 2.5 degree bank.
  The bank term is right-signed: the +3 m side is 0.246 m lower over 6 m.
- The base query origin at these stations is y = 0 and its ray misses,
  which is the R1 mechanism. At the ground-level station 100 the base ray
  hits and the placement is unchanged, so the fix does not move the grid.
- The -3 m and +3 m hulls are 6.000 m apart along route right, so the
  side offsets are real distinct placements, not one repeated safe pose.
- `place_on_route` leaves `station_m`, `lateral_m` and `distance_m`
  untouched in all 16 placements.
- Fallback: after a successful 2120 m / -3 m placement, a 3 x 8 x 8 m
  layer-1 static box was placed over the 2120 m centre anchor (the ray
  still reaches the road, the anchor plan fails). `place_on_route(2120,
  0)` returned "", reinstated the hull at the last safe pose (3.087 m
  from the target), kept `last_safe_transform` and progress unchanged.
  After removing the box the centre placement succeeded again at the
  expected pose. An 8 m wide box also blocked the previous safe pose and
  produced the correct refusal `no static-safe anchor for racer
  sparrow.human`.
- `_route_pose_at` keeps `forward` and `position` and adds finite
  `height_m` and `banked_right_y` at 0, 50, 950 and 2120 m. Its consumers
  (`_car_record`, `_route_heading`, `_frame_at_station`, the off-corridor
  lateral in `race_jolt_backend.gd`) read only `forward` and `position`.
- Kinematic scene: default backend attaches no Jolt, 480 fixed ticks with
  no step error, `_route_pose_at(950)` returns a unit forward and a finite
  position. The pinned lab additionally passed "kinematic replay capture
  refuses attached Jolt" (BAD_SCHEMA), "grid lateral follows route right"
  at five stations and "seven-metre lateral position projects on the
  actual road".

### 3. Base reproduction (a535d72 plus the new probe)

```
git -C <root> archive a535d72 | tar -x -C scratch/base-source
cp source/tools/race_backend_runtime_lab/runtime_lab.gd scratch/base-source/tools/race_backend_runtime_lab/
godot --headless --path scratch/base-source --import
godot --headless --fixed-fps 60 --path scratch/base-source --script res://tools/race_backend_runtime_lab/runtime_lab.gd
```

23:34:09 to 23:34:49 CET, log `scratch/base-run/base.out`. 48 checks, 6
failed, pass false: all three 2120 m anchors return `no static road
beneath racer sparrow.human` and fail the high-road window. The other 42
checks pass, and every 1,500-tick metric equals the candidate's (human
205.087 m, slowest rival 549.519 m, 8 invalid-world recoveries, p99
5.357 ms, this run overlapped the probe re-run). The repair therefore
changes only elevated placement, not the staged ground-level race.

## Findings

1. Minor, probe only: `_check_elevated_anchors` accepts an empty error
   plus `34 < y < 38`. From the second lateral onward the previous safe
   pose is itself a 2120 m anchor, so a fallback there passes both checks.
   Demonstrated by the blocker case above (fallback at y 36.013,
   error ""). The fix is not implicated; the regression probe would be
   stronger if it compared the hull with the `_route_transform` origin in
   x and z, or required the three laterals to be distinct.
2. Observation, not from this change: in this engine build the lab and my
   probe exited 0 after `quit(1)` when failures were recorded after
   awaited frames, while the deliberate failure control (quits before any
   await) exited 1. The runner greps for `"pass":true` as well, so its
   result stands. Not investigated further within the time cap.

## Not verified

Full `tools/ci/ci.sh` suites, other courses, cross-platform builds,
rendered frames, a full-course Jolt race, and a kinematic replay capture
through the real CLI beyond the refusal and ticking checks above. The
p99 value is a single headless run with possible light interference from
my own hashing; the 4 ms gate is open regardless.

## Cleanup

`scratch/probe-source` and `scratch/base-source` (about 460 MB of scratch
copies) were deleted after the runs. Kept as evidence: `validation.out`,
`private/`, `scratch/elevated_probe.gd`, `scratch/probe-run*/`,
`scratch/base-run/`. The archive `source/` now holds the `.godot/` cache
and generated `.uid` and `.import` files from the `--private-source`
import; tracked content is untouched.
