# Bridge pier batching and recovery pose snap

Date: 2026-12-06

Scope: PLAN M3.5 / M8.3 follow-up to J12
([`lod-visibility-20261206.md`](lod-visibility-20261206.md)). Part A recovers
the four-view draw calls that J12 round 2 gave back when it kept bridge piers
unbanded. Part B checks whether a reset or respawn snaps RaceWorld's
interpolated car pose. Base: `fa16ebb`. This record is not M3.4 or M3.5
acceptance, uses no reference hardware and freezes no budget. Captures ran on
one shared development host (Apple M4 Max, macOS, Godot
`4.7.2.stable.official.ed1daf0bf`, windowed GL Compatibility, OpenGL 4.1
Metal).

## Part A: what changed

`src/course/course_scene_instance.gd`, MultiMesh path only
(`instantiate_with_scenery_multimeshes`, which RaceWorld uses):

- Bridge piers (`MERGED_ELEMENT_KEYS`) are grouped by the same deterministic
  spatial cells as trees, posts and signs (`_scenery_cells`, 64 m buckets of
  the instance origin, sorted keys, descriptor order inside a cell). Each cell
  is one `MeshInstance3D` named `SceneryCell_x_y_z` whose mesh holds every pier
  of the cell already transformed (`_merged_cell_mesh`), so a cell is one draw
  call.
- The `LOD_HOLDS_UP` rule is unchanged: piers stay unbanded while the deck is
  course-spanning, so pier cells carry no visibility range and no visibility
  parent. They are culled only against the camera frustum, by
  `custom_aabb` = the cell bounds, the union of every pier's transformed mesh
  box.
- Same mesh arrays, vertex colours and element material as the individual
  pier instances: the merged mesh is built from the level's own `ArrayMesh`
  arrays, and the cell gets the element `material_override`.
- `summary.scenery_multimeshes` gains `merged_groups`, `merged_mesh_count` and
  `merged_instance_count` (same group record as MultiMesh groups). Existing
  `groups` and counts are unchanged.
- The individual-instance path (`instantiate`, `instantiate_with_look`
  default) is unchanged: one `MeshInstance3D` per pier.

Pier counts and cells (64 m) per course: Riviera 92 piers in 19 cells, Alpine
176 in 40, Emerald 152 in 35, Canyon 136 in 31, Metro 3 in 1, Stormpeak 150 in
37. The deck is one instance on every course.

### Why merged meshes, not MultiMesh

The first implementation put piers in MultiMesh cells. It cut draw calls the
same way and its pier and deck coverage masks were byte-identical, but it
changed pier lighting. Every pier is a shared-corner unit box (averaged corner
normals) scaled only vertically, by its height (up to 47.6 m). A
`MeshInstance3D` lights it with the inverse transpose of that basis; in Godot
4.7.2 a MultiMesh instance basis is applied to normals directly, which tilts
the corner normals towards the vertical. Trees, posts and signs use
orthonormal bases on all six courses, so their MultiMesh cells are not
affected.

Measured with a one-box windowed probe (committed pier mesh, sun, 480x270,
shadows off and on): against the `MeshInstance3D`, a one-instance MultiMesh
changed 2131 to 2299 pixels by up to 137 to 190 levels for every vertically
scaled transform (0 pixels for a uniform scale); the merged mesh changed at
most 57 pixels by at most 1 level (4 levels in one far-origin case with
shadows). The course comparison below shows the same split.

Chunking deck and piers into matched spans was not chosen. The deck is one
instance (one draw call per view), so chunking adds deck draws unless the
chunks are culled, and culling distant spans removes geometry, which this job
must not do. The pier draw calls are the ones to remove.

## Part A: rendered geometry

Probe: job-local windowed scripts (not in the patch) adapted from the J12
`lod_masks.gd`. Each course is built as RaceWorld builds it (MultiMesh
scenery, look, sun, landmarks, collision removed). 66 views per course on
Riviera, Canyon and Stormpeak, 960x540: the 6 J12 near and far views, the 4
`four_view_budget_lab` course-mode cameras, and for 8 pier cells the pier
farthest from its cell centre seen from 40, 250, 700 and 1500 m plus three
40 m views that put it near the left, right and bottom frustum edges. Per view:
shaded frame, bridge pier mask and bridge deck mask (pixels where the element
is the nearest surface). 3,550,999 pier mask pixels and 4,310,682 deck mask
pixels over the 198 views.

| Comparison with `fa16ebb` | Pier masks | Deck masks | Shaded pier pixels that differ |
| --- | --- | --- | --- |
| `fa16ebb` rerun (noise floor) | 198/198 identical | 198/198 identical | 0 |
| MultiMesh cells (not delivered) | 198/198 identical | 198/198 identical | 2,144,101 (60%), up to 152 levels |
| Merged cells (this patch) | 140/198 identical; 122 pixels differ | 191/198 identical; 8 pixels differ | 1,487 (0.04%) |

- Merged cells: every differing mask pixel lies on a silhouette edge of the
  `fa16ebb` mask (an 8-neighbour has the other state); at most 8 pixels in one
  view. The vertices are transformed on the CPU instead of by the GPU's model
  matrix, so a pixel centre within float rounding of an edge can flip. Of the
  differing shaded pier pixels, 1,345 differ by 1 level, 25 by 2, 36 by 3 to
  10 and 81 by more (the coverage flips).
- Outside the pier mask the shaded frames differ only by the pixels the piers
  gained (Riviera 13, Canyon 18) and, on Stormpeak, by animated landmarks
  (2,417 pixels; the `fa16ebb` rerun alone differs by 2,514 there).
- The MultiMesh variant without sun shadows still changed 2,301,278 of
  2,561,562 pier pixels on Canyon and Stormpeak: lighting, not shadows.
- No pier is lost to cell culling in any view, including the frustum-edge
  views.

## Part A: digests and invariants

A job-local probe compared `fa16ebb` with this patch on all six courses.
Identical: description digests; summary digests in individual, MultiMesh and
looked modes; the whole individual-mode summary; the MultiMesh summary without
`scenery_multimeshes`; `summary.lod_visibility`; the tree, post and sign
MultiMesh groups including `aabb`; the scenery report without the three new
keys; every collision body and shape (path, transform, faces) in both modes;
every non-pier render node (transform, mesh arrays, material, visibility,
shadow casting); per pier, its transform, material, visibility and shadow
casting; landmark summaries; look reports. Different only: pier render nodes
(merged cells instead of per-pier nodes) and the new merged report keys.
Nothing in the course description, collision, gates, grid, progress or AI
hints is touched; `ci.sh all` below covers the pinned description and race
digests.

## Part A: draw calls and triangles

`four_view_budget_lab` course mode, 1920x1080 requested, four 960x540 views,
120 frames, vsync on, `fa16ebb` and patched trees interleaved, two
repetitions. Draw calls and triangles are the lab's peak submissions; they
were the same in all 120 frames and in both repetitions.

| Course | Views | Draws before | Draws after | Per view after (before) | Triangles before | Triangles after |
| --- | --- | --- | --- | --- | --- | --- |
| Riviera | 4 | 588 | 449 (-139) | 123, 106, 110, 110 (123, 138, 203, 124) | 88074 | 88074 |
| Canyon | 4 | 608 | 440 (-168) | 113, 102, 117, 108 (113, 124, 221, 150) | 90058 | 90106 |
| Stormpeak | 4 | 663 | 506 (-157) | 141, 116, 125, 124 (200, 167, 172, 124) | 92838 | 92850 |
| Riviera | 1 | 123 | 123 | | 20580 | 20580 |
| Canyon | 1 | 113 | 113 | | 22842 | 22842 |
| Stormpeak | 1 | 200 | 141 | | 25856 | 25856 |

The saving is 23-28% of four-view draw calls, more than the 80-100 estimated
in J12. A cell whose box meets the frustum submits all its piers, so a few
off-screen pier triangles are added (up to 48 per four-view frame). Frame-time
percentiles were recorded (p50 4.5-8.2 ms, p99 12.7-14.3 ms on both trees) but
are vsync-paced on this Mac and vary between repetitions; they support no
performance claim. Over the 198 probe views, draw calls fell from 9025 to 5656
(Riviera), 10855 to 6456 (Canyon) and 13533 to 8443 (Stormpeak).

## Part B: reset and respawn pose snap

Code path at `fa16ebb`:

- `CameraRig` turns engine physics interpolation off on its camera
  (`src/presentation/camera_rig.gd:367`) and its smoothing is off by default
  (`camera_rig.gd:24-26`, `:307`); nothing in `src/` enables it. The chase
  camera therefore follows the car node's pose exactly each frame.
- RaceWorld draws each car at
  `_previous_poses[id].interpolate_with(_current_poses[id], alpha)`
  (`src/presentation/race_world.gd:1468`), and each fixed tick shifts the
  buffers (`race_world.gd:1362-1363`).
- A practice restart re-snapshots both buffers
  (`race_world.gd:1299-1300`), so it snaps.
- A recovery (`RaceSimulation._recover`, `src/race/race_simulation.gd:673`;
  Jolt `_recover_invalid_world`, `src/race/race_jolt_backend.gd:1023`) moves
  the car inside the tick, and the buffers then hold the pre- and
  post-recovery poses, so until the next tick the car and the camera are drawn
  part-way along the jump.

Headless probe (job-local, through the real menu into Practice): after 600
throttle ticks the simulation's own shortcut-reset recovery moved the car from
244.5 m to 5.0 m of race distance. The pose buffers then differed by 239.5 m,
and at alpha 0.5 the car and the chase camera sat 119.7 m from the recovered
pose. A practice restart left 0.0 m between the buffers.

Fix (`race_world.gd`, 17 added lines): `_snap_recovered_poses()` runs after each
tick's pose shift; when a car's `recovery_count` changed it sets that car's
previous pose to its current pose. The counts are cleared wherever both
buffers are re-snapshotted. Regression test
`tests/presentation/test_recovery_pose_snap.gd` (auto-discovered,
`## ci-timeout: 180`): 5 checks, 1 failed (gap 239.467 m) and exit 1 on
`fa16ebb` plus the test; 5 checks, 0 failed, exit 0 with the fix. It also
checks that the car interpolates while driving and again on the tick after
the recovery. There is no Time Attack ghost side effect: a recovery emits a
reset crossing that invalidates the Time Attack session
(`src/modes/time_attack_race.gd`, `src/modes/time_attack_session.gd`), and
`_capture_ghost_tick` records only running or completed sessions. The
committed test covers a kinematic shortcut reset; Jolt invalid-world and
stuck recoveries, and restart, rest on code inspection and job probes. No windowed RaceWorld recovery capture was
made, so the LOD behaviour on the first frame after a recovery rests on the
J12 cut probes.

## Tests

`tests/course/test_lod_visibility.gd` adds, for Riviera and Canyon:
individual mode keeps one `MeshInstance3D` per pier; in the MultiMesh path the
piers are merged into cells (no per-pier node, no MultiMesh), every pier is in
exactly one cell, cells follow the floor(origin / 64 m) rule in sorted order
with piers in descriptor order, cells have no range or visibility parent, each
cell mesh is its piers' mesh placed by their transforms with winding kept,
normals follow each pier's inverse transpose, every cell's bounds contain
every pier vertex, and the summary reports every pier once in an unbanded
merged cell; the looked build carries the pier colours and one shared pier
material; a synthetic check that merged triangles face their normals under a
vertically scaled and a mirroring transform. Banded-group checks now key any
spatial cell by its cell.

| Run | Checks | Failed | Exit |
| --- | --- | --- | --- |
| `test_lod_visibility.gd`, `fa16ebb` plus the test only | 1052 | 19 | 1 |
| `test_lod_visibility.gd`, `fa16ebb` plus this patch | 1053 | 0 | 0 |

The `scenery_multimeshes` case of `tools/course_scene_instance_lab` now checks
each cell's band against `summary.lod_visibility` and the merged pier cells
(counts, vertex and triangle totals, no range, bounds enclose the mesh):
31854 checks on `fa16ebb`, 31973 with this patch, 0 failed on both.

Other runs on `fa16ebb` plus this patch: `test_recovery_pose_snap.gd` 5 checks,
0 failed; `tools/cosmetic_race_integration_lab` 156 checks (cosmetic on) and
18 (off), 0 failed, with the same race trace SHA-256 (`7b75e0fd...f3392`) as
on `fa16ebb`.

Canonical run: `tools/ci/ci.sh --source-sha fa16ebb-piers --timeout 900 all`
on `fa16ebb` plus this patch: `all: PASS`, exit 0 (import, tooling self-test,
contracts, validate, 21 test checks including `test_lod_visibility.gd` at 1053
checks and `test_recovery_pose_snap.gd`; the checks printed no engine
warning, and the import printed the one accepted `tools/tick_probe` warning). The
measurements above ran before the last edits, which renamed one local
variable and changed comments and the test's cell grouping key; after them
the digest probe gave the same values, and a fresh capture of all 594 probe
images matched the earlier one byte for byte except for 25 Stormpeak shaded
frames that differ only outside the pier pixels (animated landmarks). This
document's last edit came after these runs.

## Evidence files

Job-local, under `work/agents/pier-batching/` (not in the patch):
`measure/masks/{before,before2,after,after_multimesh}` with `compare*.json`,
`measure/masks_noshadow/`, `measure/mm_probe/`, `measure/fourview/*.log`,
`measure/digests-{base,source}.log`, `logs/` and `probe/`.

## Limits

- Pier masks are not byte-identical: 122 silhouette-edge pixels over 198 views
  differ. Byte-identical coverage with MultiMesh would need a pier material
  that corrects the normals, which changes the material; not done.
- The cell size is the shared 64 m. Larger pier cells (128 m: 10 to 19 cells
  per course) would save a few more draws and were not measured.
- A merged cell keeps its own copy of its piers' vertices (at most 1408 per
  course). Pier triangles in an on-screen cell are submitted even when off
  screen.
- If a future deck were compact, piers would be banded and their merged cells
  would take the same band and handover path as MultiMesh cells. No committed
  course exercises that, and today's pier checks require unbanded piers, so
  those checks would need updating first.
- `_merged_cell_mesh` copies positions, normals, UVs, colours and indices
  only. An element added to `MERGED_ELEMENT_KEYS` with tangents or custom
  arrays would lose them, and one with non-identity described transforms
  falls back to individual nodes.
- The four-view course mode is still not wired into
  `run_four_view_budget_lab.sh`. Frame times support no claim.

## Integration and reviews

Coordinator integration check: a fresh `git archive 1a547df` (main, with the
remaining landmarks) with the diff applied and its own `config/name`. The LOD
test passed 1075/0, `test_recovery_pose_snap.gd` 5/0, the scene instance lab
31973/0, the Riviera, Metro and Canyon landmark labs 53/0, 59/0 and 33/0,
and the cosmetic race lab 156/0 (cosmetic on) and 18/0 (off). The RaceWorld
course selection lab failed 1 of 272, the same pre-existing negative control
as on main. `ci.sh all` passed with 21 test checks.

GLM approved with no important findings
(`review/implementation/pier-batching-glm-20261206.md`). StepFun's first run
stalled looking for engine source outside the repository and wrote no
report; the second run (`review/implementation/pier-batching-step-20261206.md`)
found no code defect in either part. Its one important finding was this
document's Time Attack ghost side effect, which cannot occur; the Part B text
above is corrected. Its minors are applied above: the compact-deck test
caveat, the warning count, and the narrow recovery test coverage. GLM's two
minors (dropped tangents, transform fallback) are recorded under Limits.
