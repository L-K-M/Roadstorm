# Scoped recheck: optional Jolt road elevation at b2a9caa

- Reviewer/model/provider: Mistral Vibe CLI 3.1.0 running `mistral-large-4`
  (Mistral Large 4, provider Mistral; `VIBE_ACTIVE_MODEL=mistral-large-4`,
  catalog id `mistral/mistral-large-4`). No subagents, no other reviews of
  b2a9caa were read.
- Date: 2026-12-03 (UTC).
- Reviewed commit: `b2a9caac6d0551b0ed646ea4d5162ece95149bc5`
  ("Place Jolt racers at the actual road height"), diffed from `a535d72`.
- Archive: plain source archive at
  `work/agents/continuation-20261203/review-b2a9caa-mistral/source`
  (no `.git` of its own; root Git at
  `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm` used read-only).
- Archive integrity: all 2410 files in the archive have Git blob hashes
  identical to `git ls-tree -r b2a9caa` (file lists and per-file
  `git hash-object` compared; `ALL_BLOBS_MATCH_B2A9CAA`). The archive is
  exactly b2a9caa.
- Pinned engine: `godot --headless --version` ->
  `4.7.2.stable.official.ed1daf0bf`
  (`/opt/homebrew/bin/godot` -> `/Applications/Godot.app/Contents/MacOS/Godot`).

## Scope (R1)

R1, as recorded inside the archive at b2a9caa
(`review/implementation/j24-runtime-7159a49-glm-5-4.md`, finding R1):
`_route_transform` built the racer position at `y = 0` and then set
`position.y = projection.height_m`, but `RouteProjection.height_m`
(`src/race/race_route_motion.gd:229`) is the queried point's height
*relative to the route sample*, `(p - best_point).dot(up)`, not an
absolute world height. `place_on_route` then cast a static ray from
`y + 3.0` down 5.0 m, which only reaches the road while route elevation
is at most ~1.5 m, so placement failed on every elevated section
(151/360 centreline anchors; at station 2120 m the road is 35.28 m above
the zero height used for the query). Recheck scope: does b2a9caa fix this
without harming terrain, lateral sign, fallback, kinematic semantics or
replays. The 4 ms budget and general backend readiness are explicitly out
of scope (separate and open).

## Diff a535d72..b2a9caa (code)

- `src/race/race_simulation.gd` `_route_pose_at`: still returns
  `forward` and horizontal `position` (`Vector2(x, -z)`) unchanged for
  existing consumers; additionally returns `height_m` = interpolated
  `point.y` (absolute world height of the committed progress samples) and
  `banked_right_y` = interpolated `right.y` of the samples.
- `src/race/race_jolt_backend.gd` `_route_transform`: no longer projects a
  ground-level point through `route.project`; position is now
  `Vector3(x, height_m + banked_right_y * lateral, -z) + right * lateral`.
  The `right` vector and the `+ right * lateral` sign are unchanged; the
  hull basis stays horizontal (bank affects side-offset height only).
- `tools/race_backend_runtime_lab/runtime_lab.gd`: adds
  `_check_elevated_anchors`, which places the human hull at station
  2120 m, lateral -3/0/+3 m via `place_on_route` and requires both an
  empty error and an installed `global_position.y` in (34.0, 38.0), so a
  fallback to `last_safe_transform` cannot count as placement.
- Docs: `docs/evidence/j24-elevated-placement-20261203.md` plus updates to
  the two 7159a49 review files.

`place_on_route` itself is unchanged: it still raises the pose by 3.0 m,
casts the 5.0 m static ray, installs at hit + half hull + clearance +
planar footprint rise, and only then falls back to the last committed
static-safe pose.

## Commands run and results

1. Read-only diff (root Git):
   `git -C /Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm diff a535d72..b2a9caa -- src/ tools/`
   -> the three code files above only.
2. Archive equality:
   `find . -type f` vs `git ls-tree -r --name-only b2a9caa` (identical,
   2410 files) and per-file `git hash-object` vs `ls-tree` blob SHAs
   (all match).
3. Engine pin: `godot --headless --version` ->
   `4.7.2.stable.official.ed1daf0bf`.
4. Pinned headless RaceWorld runner on the plain archive (existing runner,
   absolute `J24_PRIVATE_DIR`, `--private-source`):

   ```sh
   cd /Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/continuation-20261203/review-b2a9caa-mistral/source \
     && J24_PRIVATE_DIR=/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/continuation-20261203/review-b2a9caa-mistral/private \
        GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot \
        tools/race_backend_runtime_lab/run_validation.sh --private-source
   ```

   Result: exit code 0, final line
   `J24_RUNTIME_VALIDATION_PASS private=.../private/roadstorm-j24-runtime.74OJJ5`.
   - `import.log`: clean (no ERROR/SCRIPT ERROR/Parse Error).
   - `lab.log`: `J24_RUNTIME_SUMMARY {"checks":48,"failed":0,...,"pass":true,"performance_claim":false}`
     with metrics `sequential_ticks:1500`,
     `minimum_rival_distance_m:549.518648532045` (~549.52 m),
     `invalid_world_recoveries:8`, `max_recovery_gain_m:0.0`,
     `max_tick_forward_gain_m:0.436`, `grounded_ticks:1500`,
     `wall_seen:true`, `correction_seen:true`, `physics_objects:27`.
     Zero `J24_RUNTIME_FAIL` lines, so all 48 checks passed, including the
     six new elevated-anchor checks at 2120 m (three laterals x
     error-empty + y-in-(34,38)); at a535d72 with only the probe added,
     those same six were the expected failures.
   - `failure-control.log`: `pass:false`, runner reported
     `J24_RUNTIME_FAILURE_CONTROL rc=1 (expected nonzero)`.
   - `scan.log`: `[ci-scan] summary files=2366 scripts=444 scenes=16 ... fails=0`
     and `[ci-scan] RESULT: PASS (0 warning(s))`.
   - Reported `eight_car_tick_p99_ms:5.49` with `budget_pass:false`;
     reported separately, out of scope here.

## Verdict

**R1 is fixed at b2a9caa, and terrain, lateral sign, fallback, kinematic
semantics and replays are not harmed.** The optional Jolt backend now
places racers at the actual road height on the pinned headless RaceWorld
(48/48 checks, including the 2120 m elevated anchors at -3/0/+3 m), and
the earlier 1500-tick behavior is preserved exactly
(slowest rival 549.5186 m, eight invalid-world recoveries, 1500
sequential ticks, no recovery forward gain).

Per-axis reasoning:

- Terrain: the diff touches no course generation, baking, mesh or
  collision code; `RouteProjection.project` and its relative `height_m`
  are untouched and still drive motion projection. Placement now seeds
  from the committed absolute sample height instead of misusing the
  relative projection, which only makes the downward static ray start
  above the actual road; the installed pose is still ray-hit-based.
- Lateral sign: `right` and `+ right * lateral` are byte-identical to
  a535d72; the lab's grid-lateral checks (1.5 m offset follows route
  right at five stations) and the rematch 7 m lateral projection check
  pass. The new bank term `banked_right_y * lateral` uses the same
  right-vector sign, so the right side rises exactly when `right.y > 0`.
- Fallback: `place_on_route`'s last-safe-pose fallback and
  `_install_safe_anchor` are unchanged; the new anchor probe asserts the
  installed y is on the high road surface (34-38 m), so a fallback can
  never masquerade as an elevated placement. On flat road
  (`right.y = 0`, `height_m = 0`) the new transform equals the old one,
  which is why the flat 1500-tick metrics are bit-for-bit the earlier
  549.52 m / 8 recoveries.
- Kinematic semantics: the default kinematic graybox removes collision
  proxies and never calls `_route_transform`; every other
  `_route_pose_at` consumer (`race_simulation.gd:517` `_car_record`,
  backend lines 385/533/548) uses only the unchanged `forward`/`position`
  keys. The added dictionary keys are consumed only by
  `_route_transform` inside the optional Jolt backend.
- Replays: `race_replay.gd` is untouched; `Replay.capture` still refuses
  an attached Jolt backend with `BAD_SCHEMA`, and the lab check
  "kinematic replay capture refuses attached Jolt" passed. Kinematic
  replays are unaffected because the kinematic route pose is unchanged.

## Limitations

- One headless course (Riviera), one grid, the committed 1500-tick
  scripted window; no car was driven past ~550 m in this run, so full-
  course Jolt behavior past the hill remains covered only by the
  placement probes, not by a driven lap.
- The anchor check verifies the installed height only within the lab's
  (34.0, 38.0) m window at 2120 m; individual per-lateral y values were
  not printed by the runner.
- The 4 ms tick budget (p99 5.49 ms, `budget_pass:false`) and general
  backend readiness are separate, open items, as instructed.
