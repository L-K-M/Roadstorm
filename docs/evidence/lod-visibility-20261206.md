# LOD and visibility ranges in CourseSceneInstance

Date: 2026-12-06

Scope: J12 remaining scope (PLAN M2.4/M3.4), LOD switching and visibility
ranges for generated course scenery and authored landmarks. Base: `bfe2ddd`
(Metro Sunset 0.2.0). Round 1 was measured on `c2207bd`; round 2 keeps bridge
piers unbanded and re-measures on `bfe2ddd`. This record is not M3.4 or M3.5
acceptance, uses no reference hardware and freezes no four-player budget. All
captures ran on one shared development host (Apple M4 Max, macOS, Godot
`4.7.2.stable.official.ed1daf0bf`, windowed GL Compatibility, OpenGL 4.1
Metal).

## Root cause

- `CourseSceneInstance` built one render group per LOD but set `visible` only
  on `LOD_0`. LOD 1 meshes were never drawn.
- The individual-instance path (`instantiate`, `instantiate_with_look` default,
  used by `tools/course_look_lab`) set no visibility range. Trees, barrier posts
  and bridge piers drew LOD 0 at any distance.
- The MultiMesh path (RaceWorld's path) set
  `visibility_range_end = max_draw_distance_m` on the LOD 0 cells only: trees
  and posts culled at 400 m with no margin and LOD 1 never drew.
- `CourseLandmarkBuilder` ignored the authored `lod_distances_m`. Landmarks drew
  at any distance.
- The J04 note on MultiMesh looks is not a defect. Each cell already carries
  the element `material_override` (`vertex_color_use_as_albedo`) and a mesh
  whose `ARRAY_COLOR` comes from the look binding. The new test now pins that
  for LOD 0 and LOD 1 cells.

## What changed

`src/course/course_scene_instance.gd`

- `lod_bands(distances_m)` is the single band rule. Band `i` is
  `[d(i-1), d(i))`, the first band starts at 0 m, and the bands meet without
  overlap or gap. Boundary `k` gets a hysteresis margin of
  `min(0.05 * d(k), 0.25 * (d(k) - d(k-1)), 0.25 * (d(k+1) - d(k)))`, so a
  margin never reaches a neighbouring boundary. It refuses empty lists,
  non-numbers, non-finite or non-positive values and non-increasing lists.
- Distances come from the `CourseGeneratorElement`. The baked description's
  recorded distances must match them; a mismatch or an invalid list is refused
  as `bad_mesh_reference`.
- Handover. Each level starts at its band's near limit. The last level also
  carries the cull distance (the element's last switch distance). Each nearer
  level has no far limit and names the same instance (or the same MultiMesh
  cell) at the next level as its Godot `visibility_parent`. Godot then draws
  the nearer level only while that parent is hidden for being too close. One
  node decides each handover, so two levels never draw together.
- Fade is disabled. Godot 4.7.2 documents both fade modes as Forward+ only;
  under Compatibility they act like `VISIBILITY_RANGE_FADE_DISABLED` with
  hysteresis disabled, so a fade mode would give neither a fade nor
  hysteresis here.
- Compact rule. Godot measures a range from the camera to the centre of the
  render node's AABB. An element is compact when its largest instance radius
  is at most half its first switch distance. Course-spanning single instances
  are not compact and keep only LOD 0 visible with no range, as before.
- Holds-up rule (round 2). `LOD_HOLDS_UP` lists elements that carry another
  element: bridge piers carry the deck. Such an element is banded only when the
  element it holds up is compact. Every committed deck is course-spanning, so
  piers stay unbanded and draw wherever the deck draws, exactly as before this
  change. Round 1 culled piers at 400 m and left distant decks floating.
- MultiMesh cells (64 m buckets) take the union of all LOD meshes as
  `custom_aabb`, so every level of a cell measures from the same centre.
- `summary["lod_visibility"]` records the schema, fade mode, handover, rule
  constants and, per element, `compact`, `holds_up` and `banded`. It sits
  beside the digest, not inside it. Scenery MultiMesh report groups gain
  `reference_radius_m` and `visibility_band`; their `aabb` is now the LOD
  union.

Elements on all six catalogued courses at `bfe2ddd`:

| Element | Switch distances (m) | Largest instance radius (m) | Banded |
| --- | --- | --- | --- |
| Scenery/Trees | 120, 400 | 5.7-6.4 | yes |
| Barriers/Posts | 400 | 0.6-0.7 | yes |
| Bridge/Piers | 400 | 1.2-23.8 | no: holds up the unbanded deck |
| Terrain, Shoulders, Barriers/Wall, Bridge/Deck, Scenery/Cliffs, Tunnel/Shell | 120, 400 or 400 | 236-922 | no: course-spanning |

Barrier posts keep their band. The wall stands on the ground by itself, and a
post (0.3 m wide, 1.05 m tall by default) sits inside the 0.4 m wide wall and
rises 0.15 m above it (0.35 m where a recipe lowers the wall to 0.7 m). At the
400 m cull that is at most about a third of a pixel in a 960x540 view with a
70 degree vertical field of view. In the
per-element masks below, post coverage changes by at most 1 pixel per view.
The MultiMesh path, which RaceWorld uses, already culled posts at 400 m before
this change.

`src/course/course_landmark_builder.gd`

- Recipes author three LOD distances per landmark, and the builder builds one
  level. It validates the three distances with `lod_bands()` and applies
  `[0, d3]` with the last boundary's margin to every `GeometryInstance3D` of the
  landmark, including the cable car and turbine parts. Invalid distances refuse
  the course's landmark build with an error naming the landmark and `LOD`.
- Each landmark record adds `lod_distances_m`, `lod_levels_built` and
  `visibility_range`.
- The recipes author 23 landmarks. The builder builds the 20 whose kinds its
  course profiles list; Riviera's beach and sea vista and Metro's sign gantry
  are not built by it, so no cull applies to them. The recipe parser already
  refuses invalid distance triples for all 23.

Tools

- `tools/course_scene_instance_lab`: checks follow `summary.lod_visibility`
  and verify the MultiMesh cell bands, cull and handover paths.
- `tools/course_look_lab/capture_course_look.gd`: records `shaded_render`
  (draw calls, triangles, objects of the shaded frame).
- `tools/four_view_budget_lab`: new `--course=<course_id>` mode that renders a
  catalogued course built as RaceWorld builds it (MultiMesh scenery, look,
  landmarks, collision removed), cameras chasing car pairs at lap fractions 0,
  1/4, 1/2 and 3/4. The shell runner does not pass this option.

## Digests

No pinned digest changed. A probe compared `bfe2ddd` with `bfe2ddd` plus this
patch on all six courses. These were identical:

- the description digests;
- the scenery MultiMesh grouping hash (without `aabb` and the two new keys);
- the landmark summary hash (without the three new keys);
- landmark triangle counts and MultiMesh counts.

The summary `digest` is not evidence here. It covers the description and node
records only, and the value recomputed for MultiMesh mode is never stored.
Expected, unpinned changes are report group `aabb` values, the new summary and
landmark keys, and any hash of the built node tree that includes visibility
properties or the `LOD_1` `visible` flag.

## Tests

`tests/course/test_lod_visibility.gd` (`## ci-timeout: 300`, auto-discovered
under `tests/`) prints
`COURSE_LOD_VISIBILITY {"checks":N,"failed":M,...}`. It covers:

- the band rule on `[120, 400]`, `[180, 600, 2400]` and `[100, 104, 110]`, and
  refusal of `[]`, `[0]`, `[120, 120]`, `[400, 120]`, `[NAN]`, `[INF, 500]`,
  `["120"]`, `[-5, 10]` and `[120, null]`;
- Riviera and Canyon in both scenery modes: banded versus unbanded by an
  independent compactness check plus the piers-carry-the-deck requirement,
  per-level near limits, last-level cull, same-name handover paths, margins and
  disabled fade;
- bridge piers: expected unbanded under the course-spanning deck, and their
  farthest draw distance must be at least the deck's (both unlimited);
- non-overlap and coverage: for up to 12 sampled groups per element, camera
  sweeps out and back plus a 49 by 49 grid of camera cuts through a model of
  Godot's range, hysteresis and `visibility_parent` rules, requiring never two
  levels, exactly one level nearer than the cull distance minus its margin, and
  none beyond the cull distance plus its margin;
- MultiMesh look carry for LOD 0 and LOD 1 cells;
- refusal of description distances that disagree with the element;
- the 20 built landmarks on all six courses: authored distances recorded and
  every mesh culled at the third distance with the expected margin; refusal of
  `[600, 180, 2400]`, `[180, 600]`, `[180, 600, INF]` and `[0, 600, 2400]`.

Results (headless, job-local runs):

| Run | Checks | Failed | Exit |
| --- | --- | --- | --- |
| `bfe2ddd` plus this patch | 1023 | 0 | 0 |
| `bfe2ddd` plus the test only | 695 | 147 | 1 |
| `bfe2ddd` plus round 1 code and this test | 1023 | 12 | 1 |
| `bfe2ddd` plus this patch, `inject-failure` | 1024 | 1 | 1 |

On unmodified `bfe2ddd` the failures cover the missing band rule (so the rule
and its refusal checks cannot run), hidden LOD 1 groups, missing culls and
handovers in both modes, unrefused description mismatches, the 20 built
landmarks' distances and the four landmark refusal cases. Against round 1 code
the 12 failures are all pier checks: piers banded, and piers reaching 420 m
while the deck has no limit, in both modes on both courses. A recipe with
decreasing distances was already refused by recipe validation and passes on
every tree. The count fell from 1311 in round 1 because unbanded piers no
longer get per-level band checks.

Other suites on `bfe2ddd` plus this patch: course scene instance lab 31854
checks, 0 failed; course look checks 1119, 0 failed; landmark labs Riviera 25,
Alpine 26, Canyon 33, Emerald 33, Metro 42, Stormpeak 52 and turbine animation
26 checks, 0 failed.

Canonical run: `tools/ci/ci.sh --source-sha bfe2ddd all` on `bfe2ddd` plus
this patch: `all: PASS`, exit 0 (import, validate, and 19 test checks including
`test_lod_visibility.gd` at 1023 checks, 0 failed). The only engine warning
was the existing `tools/tick_probe` one listed in `warnings.allow`. This
document's last edit came after that run; no code changed.

## Renderer checks

Windowed probes with the real renderer (job-local scripts, not in the patch),
run in round 1 on `c2207bd` plus the round 1 code. Round 2 changes only the
pier decision, which these probes do not exercise. They cover the committed
one- and two-level elements (one Riviera tree cell) and one landmark. The
three-level and hidden-parent cases are covered by the test's model only.

- One Riviera tree cell (5 trees, LOD 0 320 triangles, LOD 1 90 triangles) on a
  2 m camera sweep: LOD 0 to 112 m inbound and 124 m outbound, LOD 1 from 126 m
  outbound, culled by 422 m outbound and back from 380 m inbound. No frame drew
  both levels.
- Camera cuts from 1000 m, 50 m and 250 m to 13 distances between 100 m and
  425 m: no cut drew both levels. From a hidden state LOD 1 shows from 127 m to
  379 m; from 250 m (LOD 1 drawn) it stays from 115 m to 405 m.
- A Python replay of Godot 4.7.2's `_visibility_range_check` and
  `_visibility_parent_check` rules reproduced all 499 sweep and cut rows
  exactly.
- Per-frame sequences of seven cuts between 50 m and 2000 m showed the final
  level on the first frame after every cut.
- Riviera village landmark (cull 1200 m, margin 60 m): hidden from 1265 m
  outbound, shown again from 1140 m inbound.

The probe camera used engine physics interpolation, so the cut probes call
`reset_physics_interpolation()` after each cut. Without it, one earlier run
drew LOD 1 for one to four frames after cuts from 50 m to 450 m, 600 m and
1000 m, and nothing for one frame after cuts from 1000 m and 2000 m to 120 m:
the interpolated camera passed through intermediate distances. The game path
is different. `CameraRig` turns physics interpolation off on its camera
(`src/presentation/camera_rig.gd`, `_ensure_camera`) and follows car poses that
RaceWorld interpolates by hand each frame
(`src/presentation/race_world.gd`, `_update_presentation`). Whether a reset or
respawn snaps those poses, so the camera does not sweep through intermediate
distances, was not probed here.

An earlier design gave each level its own begin and end with paired margins.
Godot picks a margin's direction from each node's own previous state, so after
a cut from far away into `(d - m, d + m)` both levels stayed hidden. The
windowed captures showed missing trees at about 114-126 m on Stormpeak; the
`visibility_parent` handover removed that gap.

## Measurements (round 2, `bfe2ddd`)

"Before" is `bfe2ddd` with only the lab tools from this patch (so it can be
measured); "after" is `bfe2ddd` plus this patch.

### course_look_lab (individual instances, 960x540, no landmarks)

Shaded-frame draw calls and triangles per station, before then after:

| Course | Start | Third | Two thirds |
| --- | --- | --- | --- |
| Riviera | 755 to 412 (29584 to 18012) | 523 to 449 (24578 to 19674) | 1321 to 517 (45526 to 22654) |
| Alpine | 1590 to 603 (51612 to 21952) | 637 to 525 (25538 to 20350) | 808 to 509 (26816 to 19754) |
| Emerald | 855 to 393 (32770 to 17902) | 1135 to 513 (38812 to 19428) | 1154 to 595 (35350 to 18606) |
| Canyon | 792 to 410 (32896 to 20078) | 548 to 410 (26496 to 20370) | 1312 to 552 (43962 to 20904) |
| Metro | 1053 to 397 (33108 to 17232) | 1201 to 487 (39394 to 17882) | 1068 to 718 (29602 to 17760) |
| Stormpeak | 1064 to 523 (41540 to 24378) | 1515 to 821 (45760 to 24360) | 1110 to 522 (34208 to 19520) |

Look metrics moved by at most 42 pixels. The look gate result is identical on
both trees: it fails on Alpine two-thirds road luma and deuteranopia contrast,
a failure already present before this change.

### Near and far views (MultiMesh scenery, look, landmarks, 960x540)

Per view: draw calls and triangles before then after, shaded mean absolute
difference (0-255), fraction of pixels changed by more than 24, tree coverage
pixels, and all-geometry coverage pixels lost or gained.

| Course | View | Draws | Triangles | Mean diff | Changed | Tree px | Geometry px |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Riviera | near 0 | 111 to 110 | 22528 to 20532 | 0.015 | 0.0002 | 35360 to 35311 | -30 |
| Riviera | near 1 | 110 to 108 | 23956 to 20540 | 0.028 | 0.0004 | 51871 to 51725 | -31 |
| Riviera | near 2 | 170 to 166 | 27326 to 24406 | 0.000 | 0.0000 | 0 to 0 | 0 |
| Riviera | far 0 | 94 to 92 | 21544 to 19408 | 0.041 | 0.0005 | 4608 to 4419 | 0 |
| Riviera | far 1 | 105 to 103 | 23156 to 19740 | 0.072 | 0.0009 | 4816 to 4484 | -3 |
| Riviera | far 2 | 158 to 154 | 27278 to 24358 | 0.114 | 0.0019 | 4640 to 4356 | -2 |
| Canyon | near 0 | 100 to 98 | 24966 to 22794 | 0.014 | 0.0002 | 34657 to 34601 | -48 |
| Canyon | near 1 | 123 to 123 | 24658 to 22496 | 0.017 | 0.0002 | 21046 to 20978 | -68 |
| Canyon | near 2 | 210 to 204 | 25700 to 22724 | 0.030 | 0.0005 | 31171 to 31105 | -24 |
| Canyon | far 0 | 82 to 78 | 23926 to 21596 | 0.044 | 0.0006 | 4744 to 4493 | -18 |
| Canyon | far 1 | 135 to 133 | 24700 to 21678 | 0.031 | 0.0004 | 1665 to 1494 | -43 |
| Canyon | far 2 | 187 to 181 | 24718 to 21926 | 0.104 | 0.0016 | 6314 to 6035 | -5 |
| Stormpeak | near 0 | 197 to 195 | 27990 to 25808 | 0.011 | 0.0002 | 35098 to 35040 | -10 |
| Stormpeak | near 1 | 291 to 289 | 29794 to 27184 | 0.000 | 0.0000 | 0 to 0 | 0 |
| Stormpeak | near 2 | 100 to 92 | 22500 to 19764 | 0.017 | 0.0003 | 38896 to 38736 | -124 |
| Stormpeak | far 0 | 186 to 182 | 26980 to 24640 | 0.048 | 0.0007 | 4726 to 4475 | -8 |
| Stormpeak | far 1 | 258 to 256 | 28812 to 26202 | 0.038 | 0.0007 | 4929 to 4724 | -21, +21 |
| Stormpeak | far 2 | 89 to 81 | 22198 to 19462 | 0.054 | 0.0008 | 5979 to 5643 | -1 |

Round 1 lost 721 geometry pixels in Canyon near 1 and 286 in Riviera far 1, the
bridge piers beyond 400 m. Round 2 loses 68 and 3 there. In every view the
geometry pixels lost are no more than the tree pixels lost, consistent with
LOD 1 tree silhouettes being narrower than LOD 0 beyond 120 m. Riviera near 2
and Stormpeak near 1 place the camera inside geometry and are unchanged.

Per-element coverage masks for the same 18 views (pixels where the element is
the nearest surface), before then after: bridge pier pixels are identical in
every view (for example Canyon near 1 653, Riviera far 1 283, Stormpeak far 0
497), deck pixels are identical, and barrier post pixels differ by at most 1
pixel per view.

Dolly from 170 m to 70 m in 2 m steps toward one tree cluster per course: the
largest frame-to-frame change is the same before and after (Riviera changed
fraction 0.0355 to 0.0351, Canyon 0.0558 to 0.0554, Stormpeak 0.0348 to
0.0348); the largest after-minus-before increase at any step is 0.0014, at
168 m. Draw calls at 170/120/70 m: Riviera 183/160/130 to 185/160/130, Canyon
139/140/81 unchanged, Stormpeak 322/325/328 to 316/321/320.

### four_view_budget_lab course mode

1920x1080 requested (the OS window was 1920x928), four 960x540 views, 120
frames, vsync on, before and after interleaved, one repetition. Draw calls and
triangles are the lab's peak submissions; in round 1 they were identical
across two repetitions. Frame times are the lab's percentiles in ms. The host
also ran this job's headless suites during part of these captures.

| Course | Views | Tree | Draws | Triangles | p50 | p95 | p99 | max |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Riviera | 4 | before | 589 | 96188 | 5.39 | 12.36 | 12.55 | 12.84 |
| Riviera | 4 | after | 588 | 88074 | 5.81 | 12.70 | 13.67 | 14.05 |
| Riviera | 1 | before | 124 | 22576 | 8.19 | 13.12 | 13.31 | 13.43 |
| Riviera | 1 | after | 123 | 20580 | 7.89 | 13.14 | 13.40 | 13.40 |
| Canyon | 4 | before | 612 | 99320 | 8.14 | 13.02 | 13.21 | 13.23 |
| Canyon | 4 | after | 608 | 90058 | 8.27 | 13.37 | 13.53 | 13.55 |
| Canyon | 1 | before | 115 | 25014 | 7.54 | 13.03 | 13.25 | 13.26 |
| Canyon | 1 | after | 113 | 22842 | 8.07 | 12.98 | 13.13 | 13.14 |
| Stormpeak | 4 | before | 667 | 100972 | 5.75 | 12.74 | 13.02 | 13.06 |
| Stormpeak | 4 | after | 663 | 92838 | 5.32 | 12.82 | 13.24 | 13.36 |
| Stormpeak | 1 | before | 202 | 28038 | 8.00 | 13.11 | 13.15 | 13.30 |
| Stormpeak | 1 | after | 200 | 25856 | 8.01 | 13.18 | 13.31 | 13.31 |

In RaceWorld's path, triangles fall about 8-9% (LOD 1 trees) and draw calls fall by
only 1-4. Round 1's 12-17% four-view draw-call drop (for example Riviera 589
to 496) came almost entirely from culling the individually drawn bridge piers,
which round 2 restores. Frame times are vsync-paced and vary between runs on
both trees; they support no frame-time claim either way.

## Evidence files

Job-local, under `work/agents/lod-visibility/measure/` (not in the patch).
Round 2: `r2/before/` and `r2/after/` (`look/`, `views/` with near, far and
dolly PNGs and coverage masks, `masks/` with per-element masks),
`r2/compare/*_diff_x4.png`, `r2/views_summary.txt`, `r2/fourview/*.log`,
`r2/digests-before.txt` and `r2/digests-source.txt`. Round 1 (`c2207bd`):
`before/`, `after/`, `compare/`, `band_render_reset.json`,
`cut_frames_reset.log` (and the runs without the reset, `band_render.json` and
`cut_frames.log`), `fourview/*.log`.

## Limits

- Not M3.4 or M3.5 acceptance, no reference hardware, no four-player budget
  freeze. One shared host; frame times are vsync-paced and noisy.
- Course-spanning elements (terrain, shoulders, walls, decks, cliffs, tunnels)
  stay unbanded and draw LOD 0 at any distance until they are chunked.
- Bridge piers stay unbanded while every deck is course-spanning, so the game
  path keeps their per-pier draw calls (about 80-100 per four-view frame on
  these courses). Batching piers into MultiMesh cells without a cull, or
  chunking deck and piers into matched spans, is follow-up work.
- Landmarks build one level, so only the cull at the third authored distance
  applies; the first two distances are validated and recorded but unused.
- Element validation allows a first switch distance of 0 m, but `lod_bands()`
  refuses it, so such an element would be refused at instantiation. No
  committed generator authors one.
- The test's compactness check uses the same formula and threshold as the
  implementation, so it pins consistency, not the policy's fitness.
- A MultiMesh cell switches as one unit from its centre. The largest cell
  reference radius is 46.3 m (trees) and 45.1 m (posts), so a single instance
  can switch up to that much earlier or later than its own distance.
- Hysteresis depends on history: a cell that was hidden before a cut appears
  only nearer than the cull distance minus the margin (380 m for trees and
  posts), and inside 114-126 m the level shown depends on the previous state.
- A game reset or respawn cut was not probed: if RaceWorld does not snap its
  interpolated car poses, the camera can pass through intermediate distances
  for a frame and show their levels.
- LOD 1 trees have a narrower silhouette than LOD 0, so far tree coverage
  drops by up to about 10%.
- The band and handover checks in the test run against a model of Godot's
  rules; the real-renderer behaviour comes from the job-local probes above,
  not from CI.
- The four-view course mode is not wired into `run_four_view_budget_lab.sh`.
- The course look lab still fails on Alpine two-thirds, unchanged from the
  base.

## Integration and reviews

Round 1 (base `c2207bd`, applied on `ea6647a`): StepFun requested changes
because distant bridges kept their decks but lost their piers at the 400 m
cull (`review/implementation/lod-visibility-step-20261206.md`). GLM approved
and called the same mismatch a documented regression
(`review/implementation/lod-visibility-glm-20261206.md`). The coordinator
held integration until it was fixed. Round 2 keeps piers unbanded while
their deck is unbanded, and makes the evidence corrections listed above.

Round 2 recheck: StepFun approved with no important findings
(`review/implementation/lod-visibility-step-r2-20261206.md`). Its one minor
finding is deferred: `_element_compact()` checks the held element's
compactness, not its final banded state, and stops at the first described
node. That is correct for today's table (one edge, one deck node per
course). Before another pair is added to `LOD_HOLDS_UP`, add synthetic
compact-deck, missing-deck, multi-node and chain cases to the test.

Coordinator integration check: a fresh `git archive 21fb0f9` with the
round-2 diff applied and its own `config/name`. The LOD test passed 1023/0,
the scene instance lab 31854/0, and `ci.sh all` passed with 20 test checks.
The integrated files are byte-identical to that tree.

What this change buys now: about 8-9% fewer triangles per four-view frame
and correct handover for trees, posts and landmarks. Draw calls fall by only
1-4 per frame, because the round-1 saving came almost entirely from culling
individually drawn piers. Follow-ups: batch piers into MultiMesh cells, or
chunk deck and piers into matched spans (about 80-100 draws per four-view
frame); and a reset/respawn pose-snap probe for camera cuts.
