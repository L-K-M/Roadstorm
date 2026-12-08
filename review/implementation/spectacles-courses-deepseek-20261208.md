# DeepSeek v4 pro review rounds, spectacles on the other five courses (2026-12-08)

## Round 1

Scope reviewed in full: the 30-file diff and the applied source under
`work/agents/rv11/source`; `race_world.gd`, `course_spectacle_state.gd`,
`course_landmark_builder.gd`, all six `*_spectacles.gd` views, the two
reworked landmark animations, and the new world test. Logs: final2 rc.txt,
newtest-btest2/newtest-src2, trace pairs, digest-compare, probe-*.

No important (correctness / simulation-isolation / data-loss) findings.

### Minor

- `src/course/canyon_spectacles.gd:156` — the build-time clearance guard
  `track_above_road := _bridge.origin.y + _deck_top_y - p_road_y` adds the
  local deck height (5.5) to the world origin instead of transforming the
  track point, so on a sloped road it overestimates true clearance by
  `5.5 * (1 - up.y)` (~0.5 m here). The test measures the real value
  (24.77 m >= 24 m) so nothing slips through today, but the guard can
  under-protect on a steeper grade.
- `src/course/canyon_spectacles.gd:188,192` — car visibility is tested
  against `_track_half` (full bridge), not `_open_half` (deck between the
  sheds), so "only a car wholly on the open deck is drawn" in the header
  comment is inaccurate: cars are drawn while partly under a shed roof.
  Cosmetic/doc only; the off-track test still passes.
- `src/course/metro_spectacles.gd:99` and
  `src/course/canyon_spectacles.gd:130` — `loop_pose` returns a new
  Dictionary and `car_centres` a new Array each `present()` (per rendered
  frame), against the "presenting only moves cached instances" phrasing.
  Bounded and negligible.
- `tests/presentation/test_course_spectacles_world.gd:_check_ship` — proves
  the hull stays over horizon sea with >=1.3 m of water, but does not check
  clearance from the berthed ship or docks landmark meshes (not part of the
  horizon Land/Sea). Geometric separation (~40 m) makes overlap unlikely;
  a coverage gap against the "clear of docks / berthed ship" claim.
- `src/course/course_landmark_builder.gd:174-180` — the wind_farm
  per-landmark `record["triangles"]` now excludes the 10 rotors (they are
  counted only in the total), a small accounting drift vs base; labs and
  inventory still pass.
- Evidence: "21 of 23 landmark geometry groups identical" rests on a
  job-local probe whose digest output is not in the provided logs
  (probe-*.log carry layout/view summaries, not the 23-group comparison),
  so that specific claim is unverified from the supplied evidence.

### Verified

- Correctness: every view poses only from `CourseSpectacleState`
  (`phase_at`, `run_elapsed_s`/`run_duration_s`, tick/sample for the
  helicopter follow). Pause freezes everything because `advance_fixed_tick`
  early-returns when paused and `_spectacle_render_offset()` returns 0.
  Removing the `paused` setter and `_scenic_animation_owner` is safe: the
  only consumer was the scenic owner, which no longer exists.
- Hookup preserved: `_advance_spectacles` (once per committed tick) and
  `_process` -> `present(_spectacle_render_offset())` (once per frame) are
  unchanged; Riviera behaviour is intact (`bind` now lives in the base).
- Interpolation fix correct: OFF on the view in `_init` and on driven
  landmark nodes in `_drive`, matching the camera rigs' precedent; the new
  test's `is_physics_interpolated_and_enabled()` check is a faithful
  headless proxy and the warning repro drops 3 -> 0.
- Simulation isolation: landmark builder emits only MeshInstance3D
  (`collision_bodies: 0`); no collision/road/AI/physics path reads landmark
  geometry. Four seat-trace chains byte-identical, all 37 lab digests
  identical (different=0), budget ceilings pass.
- Tests: `test_course_spectacles_world.gd` fails on base for exactly the
  stated reasons (declared type, Riviera's 12 interpolated pieces, no view
  on the other five) and passes 94/0 on the change; the two ported labs
  keep their proofs (phase-from-clock, pause freeze, swept clearance).

VERDICT: PASS

## Round 2

### Findings

No important findings.

#### Minor

- `src/course/metro_spectacles.gd:141`, `src/course/metro_landmark_geometry.gd:93` — the moving
  ship is built at world scale (hull 69.6 m) while its berthed "sister" sits inside the docks
  group scaled ~0.968 along Z (~67.4 m). The sisters differ ~3% in world size. Cosmetic only.
- `tests/presentation/test_course_spectacles_world.gd:_dock_clearance` — plan-view (Y ignored)
  against per-material merged AABBs, both err-safe. A box corner inside the hull is flagged as
  -0.01 rather than true depth, and a pure edge-crossing overlap with no corner containment is
  not detected. At the 15 m margin with 1 m sampling this cannot let a regression through.
- `src/course/canyon_spectacles.gd:1136-1141` — the guard compares deck height to road centre
  height (`road.y`) for all three across offsets, not each edge's own height; on a banked road
  it can still slightly mis-estimate. The runtime test measures the real value (24.77 m).

### Item 1 (Metro ship vs docks) — closed

- New loop: inner leg X -60, Z 0..-140, lanes 100 m (radius 50). Quay water side is X -20, so
  the inner leg is 40 m clear; berthed ship (X +6.7..19.7) and cranes (X >= -15.8) are toward
  the road, never near the loop. Re-running `cv11/metro_quay_check_r2.py`: 0 corners in the
  quay, least corner distance 19.09 m; the test's 1 m outline sampling gives least 18.64 m
  (bow, last turn) — above DOCK_CLEARANCE_M 15. Matches evidence and logs.
- Non-uniform scale handled: `loop_pose` maps local through `_docks` (basis includes scale);
  `_dock_clearance` uses `affine_inverse()` for points and `basis * Vector3(dx,0,dz).length()`
  for metres. `_check_ship` asserts `loop_pose` == `_docks_pose`, so drift fails loudly.
- Waterline/draught consistent: hull bottom at waterline - 1.0 m (`SHIP_DRAUGHT_M`), waterline
  `_docks.origin.y - 2.0`, asserted equal to CourseHorizon sea level.

### Test soundness

- Outline is the convex hull of the ship's actual mesh; the raked bow (46.2 m) is captured and
  `reach > 45` is asserted. The round-1 control measures -9.04 m and fails (ctrl3 rc=1); round
  1's water check still passes on its loop (shallowest 3.38 m), so only the docks check catches
  the bug. Moving the loop or lengthening the bow lowers `least` and fails.

### Minors / regressions

- Riviera sailboats: `_check_sailboats` is sound (keel from mesh AABB, scale in world transform;
  `sailboat_nodes`/`_present_sailboats` exist). src3 log: `riviera_boat_scale:3.0`, no land.
- Canyon guard now transforms actual track points (DeepSeek fix); comment matches code.
- wind_farm record re-counts the 360 rotor triangles; `compare` different=0, wind farm 1680 on
  base and change; digest probe output saved (21/23 groups identical).
- Scenic freeze-at-finish disclosed as a behaviour change + owner decision.
- race_world.gd: remap change (659240a) preserved (`_ensure_input_actions` on both sides); the
  spectacles hunks apply cleanly on top; per-tick/frame `present` calls unchanged.

### Evidence accuracy

`final3/rc.txt` matches the document: src3 100/0 (`metro_dock_clearance_m:18.64`,
`metro_round1_dock_clearance_m:-9.04`, no land under hull, `riviera_boat_scale:3.0`); ctrl3
100/1 (docks check); btest3 (base+test) 29/12; four seat traces identical; budget and 37-lab
registry PASS.

Spot-checked not fully traced: Emerald helicopter and Canyon train test logic were read but not
re-derived; digest probe source not re-run. No Godot/build/network/agent commands executed.
VERDICT: PASS
