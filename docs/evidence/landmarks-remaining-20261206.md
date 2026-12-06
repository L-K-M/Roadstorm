# Remaining authored landmarks: Riviera beach and sea vista, Metro sign gantry

Date: 2026-12-06

Scope: PLAN M5.1 / M7.4, roadmap J46 part 1. Base: `fa16ebb`. The recipes
author 23 landmarks; `CourseLandmarkBuilder` built 20 of them. This change
builds the other three with original procedural geometry. It is not M5.1 or
M7.4 acceptance. No human has reviewed the captures, and nothing here measures
performance.

## What was built

| Landmark | Kind | Placement (resolved) | Primitives | Surfaces | Triangles |
| --- | --- | --- | --- | --- | --- |
| `riviera.lm.beach` | `beach` | left of `riviera.01_start`, anchor 174 m, 16 m lateral, 220 x 50 m, 3 m | 196 | 10 | 2576 |
| `riviera.lm.sea_vista` | `sea_vista` | left of `riviera.16_sea_view_straight`, anchor 3098 m, 75 m lateral, 600 x 400 m, 1 m | 101 | 13 | 1534 |
| `metro_sunset.lm.sign_gantry` | `sign_gantry` | overhead on `metro_sunset.17_skyline_return`, anchor 3494 m, 7.5 m clearance, 3 x 30 m, 4 m | 71 | 6 | 844 |

Landmark triangles: Riviera 1584 to 5694, Metro 3372 to 4216 (the Metro lab
caps Metro at 9000). Like the other landmarks, each is one merged mesh batched
by colour, with no collision body, animation, audio or road ownership.

- Beach (`src/course/riviera_landmark_geometry.gd`). From the road side out: a
  6 m paved promenade with lamps and benches, a stone seawall step, dry sand
  with eight cabanas, three staggered rows of umbrellas and loungers, three
  boardwalks, a volleyball net, two stilted lifeguard huts with sea-facing
  windows, ramps and flags, wet sand, and 10 m of shallows with broken surf
  lines. Everything stays at or below 2.95 m.
- Sea vista (same file). Open water in 50 m strips, each split without overlap
  into shallows, a mid band and deep water, so no two water surfaces overlap. Boulders with surf rings line the shore edge, three rock islets with
  scrub and surf sit offshore, and a rubble breakwater runs out to a small
  coral and cream harbour light. No water simulation and no custom shader;
  plain `StandardMaterial3D` like every other landmark.
- Sign gantry (`src/course/metro_landmark_geometry.gd`). Two steel posts on
  concrete footings, a four-chord violet truss with zigzag diagonals and top
  ties, and three dark panels with cyan borders: an up arrow, a chequered flag
  on a staff, and an up-right arrow. There is no lettering, name or mark.

`src/course/course_landmark_builder.gd` adds the three kinds to the Riviera and
Metro profiles, dispatches them, and puts `sign_gantry` through the same
per-piece clearance check as the bridges and the Stormpeak portal: any piece
whose x-range overlaps the road plus 2.5 m verge must sit at least the
authored `clearance_m` above the highest road edge point in the span, or the
course's landmark build is refused with `sign gantry geometry enters the road
clearance envelope`. `_fit_side_footprint` now squashes Y only when geometry
rises above the authored height. Before, a landmark whose top lay at or below
the road datum would have been flipped or divided by zero. None of the three
new landmarks needs this: the sea's highest point is 0.95 m, below its
`height_m` of 1, so the old and new scales are both 1. It fixes a latent case
for future geometry wholly below the datum. For every existing landmark the
result is identical (see Digests).

## Design decisions (owner-reversible)

1. Sea level. The sea surface sits 8 m below the anchor's road elevation
   (`RivieraLandmarkGeometry.SEA_LEVEL_Y_M`). The terrain ribbon ends 24 m past
   the road edge (about 31 m from the centreline here), while the recipe puts
   the sea's near edge at 75 m. With water at road level a chase camera
   (about 3.3 m up) sees the sky's ground colour in that 44 m strip. At 8 m
   below, the ray past the ribbon edge (about 5.7 degrees down) lands on the
   water, so from the sea-view straight the grass edge meets the sea directly
   (`sea_side.png`). The lab checks that the sea surface is more than 5 m below
   every road sample within about 560 m of the sea's centre.
2. Sea vista height. `height_m` = 1 is read as the highest point above the
   anchor road datum, as the builder's footprint fit does. Islets, boulders and
   the breakwater rise from the sea; the harbour light cap is the highest point
   at 0.95 m.
3. Gantry height. `height_m` = 4 cannot be ground-to-crown with a 7.5 m
   clearance, so it bounds the overhead structure above the clearance plane
   (local Y from 0 to 4 m). The posts reach the ground outside the road
   envelope (11.5 m ground to crown, plus 0.6 m buried).
4. Gantry pictograms. The gantry stands about 60 m before the start-approach
   section and about 324 m before the start/finish line, so the centre panel
   shows a chequered flag (finish ahead), with lane arrows either side.
5. No static boats in the sea vista. The recipe's `riviera.sp.offshore_sailboats`
   continuous spectacle is a separate later job.
6. Albedos. The Riviera look (sun, ambient, AgX at exposure 1.1) renders flat
   surfaces about 2.5 to 3 times brighter in linear terms. The first captures
   showed sand and shallows clipped to white, so the ground and water albedos
   are darker than the colours they read as (in `beach_side.png` sand
   `#9c8558` renders about `#fde0a0`; in `sea_side.png` the near water renders
   about `#88d1dc` to `#9ad2da`).

## LOD and visibility

The builder applies the third authored distance with the `lod_bands()` margin
to every mesh (J12 convention): beach 2400 m (margin 120 m), sea vista 6000 m
(margin 300 m), gantry 1500 m (margin 75 m). Godot measures the range to the
centre of the merged mesh's AABB. The sea's centre is 275 m off the road. The
lab computes the farthest that centre gets from a camera 3.3 m above any road
sample: 1347.7 m, well inside the 5700 m a hidden node needs to reappear. So
the sea is never culled, and never pops, anywhere on the racing line. The
beach's figure is 1170.7 m against 2280 m. No reduced LOD levels are built;
the first two distances stay recorded but unused, as for every landmark.

## Digests and hashes

No pinned digest changed, and nothing in the repository pins a landmark
summary or a landmark triangle count other than the Metro lab's 9000 cap.

- Unchanged, checked on both trees: Riviera recipe
  `f515c45b...4d4a` and resolution `7844dabf...b881`, and the Metro recipe and
  resolution (the landmark labs' identity lines are byte-identical). All 31
  digest and SHA-256 fields in the RaceWorld six-course lab summary
  (`course_scene_digest` per course, source hashes) are identical. That
  digest is computed before landmarks are attached.
- Unchanged: the geometry digest (SHA-256 over pose, merged surface arrays and
  material) of each of the 20 existing landmarks and the cable car, on
  `fa16ebb` and on this change (job-local probe).
- Changed, not pinned: the `course_landmark_summary` metadata of the Riviera
  and Metro landmark roots (two and one new records, triangle totals), and any
  hash of the RaceWorld course node tree that includes landmark children.
- New, printed by the labs (not pinned): beach
  `52807a84a91eee5f4f0012e7c5f97d9de710a8f219bed6f94292d922cc0c2137`, sea
  vista `110fd2ef85b69b28e5e9524ac82d948f832870e1c40e40f5e58e11963d46ab0a`,
  gantry `380a4ba6ed6faab8300d9f45feed47c8e2e01328edbe7ec207b6c0d748879b8d`.

Road, collision, gates, grid, progress, AI hints and race simulation code are
untouched. The labs' detached rebuilds also confirm that existing bodies,
shapes, masks, gate counts and the grid station are unchanged.

## Checks

New shared helper `tools/course_landmarks_common/landmark_geometry_checks.gd`
reads the merged meshes and tests every vertex against the canonical 2 m
frames, independently of the builder's own fit and clearance measurement.

- `tests/course/test_lod_visibility.gd` (in CI) now requires every authored
  landmark to be built, in recipe order, on every course, plus the total.
  With the existing cull checks this covers the three new landmarks' cull
  bands.
- `tools/riviera_landmarks_lab`: five landmarks. For the beach and sea vista:
  anchor inside the authored range, centre at the expected left offset,
  every vertex inside the resolved footprint and height, no vertex inside any
  corridor box of the whole course (road half width plus 3 m; nearest margin
  beach 5.0 m, sea 23.6 m), cull applied, the sea never culled from the racing
  line, sea surface below nearby road, and two independent builds identical.
- `tools/metro_landmarks_lab`: four landmarks. For the gantry: overhead in
  range, clearance plane centred 7.5 m above the anchor road, builder
  clearance 7.944 m, every vertex over the driving corridor at least 7.5 m
  above that sample's road (lowest 7.946 m), posts outside the corridor on both
  sides, footprint and height bounds, cull applied, two builds identical, and
  a hand-edited resolution with `across_m` = 20 (posts inside the envelope)
  refused with the clearance error. The framing check uses 60 to 180 m for the
  gantry because it follows a corner.

| Run | Tree | Checks | Failed | Exit |
| --- | --- | --- | --- | --- |
| `test_lod_visibility.gd` | `fa16ebb` + new test only | 1030 | 3 | 1 |
| `test_lod_visibility.gd` | this change | 1045 | 0 | 0 |
| Riviera landmarks lab | `fa16ebb` (old lab) | 25 | 0 | 0 |
| Riviera landmarks lab | this change | 53 | 0 | 0 |
| Metro landmarks lab | `fa16ebb` (old lab) | 42 | 0 | 0 |
| Metro landmarks lab | this change | 59 | 0 | 0 |
| Alpine / cable car / Canyon / Emerald / Stormpeak / turbine labs | this change | 26 / 184 / 33 / 33 / 52 / 26 | 0 | 0 |
| RaceWorld six-course lab | `fa16ebb` and this change | 272 | 1 | 1 |
| `course_reshape_lab/resolve_scenery.gd`, six courses | this change | all `landmarks_built: true` | | 0 |

On `fa16ebb` the three LOD-test failures are exactly the missing landmarks:
Riviera built `[marina, village_terraces, cliff_tunnel_portal]` of five, Metro
built three of four, and "23 authored, 20 built". The extended landmark labs
cannot load on `fa16ebb` (they read constants from the new geometry), so
there the failure is a parse error, and the LOD test is the regression check.
The one RaceWorld six-course failure is the same on both trees: the
`missing_selection` negative control expects an `unknown-id` message and gets
`EventConfig: course_id must be a course.* catalog id`. It was not touched here.

All Godot runs were grepped for `SCRIPT ERROR`, `Parse Error` and `ERROR:`;
the passing runs above have none. The canonical `tools/ci/ci.sh all` result is
recorded in the hand-back, not here.

## Captures

Windowed GL Compatibility (OpenGL 4.1 Metal, Apple M4 Max), the real RaceWorld
in solo Practice, frozen, HUD hidden, a 70 degree camera 3.3 m above the road
centreline. The window came up 1920x928. Same views on `fa16ebb` for
comparison. Job-local, not in the patch:
`work/agents/landmarks-remaining/captures/final/{source,base}/`.

| File | Station | View |
| --- | --- | --- |
| `beach_grid.png` | 0 m | straight ahead from the grid |
| `beach_far.png` | 3450 m | 216 to 432 m before the beach, 16 degrees left |
| `beach_near.png` | 60 m | beach starts 6 m ahead, 25 degrees left |
| `beach_side.png` | 174 m | at the anchor, 70 degrees left |
| `sea_tunnel_exit.png` | 2850 m | just past the cliff tunnel portal |
| `sea_cliffside.png` | 2930 m | section 14 bend, 25 degrees left |
| `sea_forward.png` | 3030 m | sea-view straight, straight ahead |
| `sea_near.png` | 3040 m | 35 degrees left |
| `sea_side.png` | 3098 m | at the anchor, 80 degrees left |
| `sea_end.png` | 3170 m | breakwater and light ahead-left |
| `gantry_far.png` | 3360 m | about 130 m, from the corner |
| `gantry_mid.png` | 3425 m | about 70 m |
| `gantry_near.png` | 3455 m | about 40 m, straight ahead |
| `gantry_under.png` | 3480 m | about 15 m, looking up |

My read (not a human review):

- Beach: from the grid and along the start straight it reads as a beach
  behind the roadside trees: yellow sand, a cream promenade, teal and coral
  cabanas, coral, turquoise and cream umbrellas, a lifeguard hut, and a thin
  turquoise shoreline before the sky's sea-coloured ground. The promenade's
  shaded side face reads as a grey kerb. The sand slab ends square at both
  ends. From more than about 200 m back (`beach_far.png`) the beach is hidden
  by the tree row and its 3 m height; only the grid and near views show it.
- Sea vista: from the sea-view straight the turquoise water starts right
  behind the grass edge and runs to the horizon, with grey islets, surf rings,
  and the breakwater and harbour light ahead-left. The band edges show as
  faint 50 m steps. From the section 14 bend (`sea_cliffside.png`) the 44 m
  strip between the terrain ribbon and the water shows as a darker grey-teal
  channel, and the water's straight near edge is visible. Ahead and on the
  right of the straight, where no landmark is authored, the sky's ground
  colour is duller than the built sea.
- Gantry: clearly legible from about 130 m in sunset light. The truss, posts
  and three panels read as an overhead sign; the arrows and chequered flag are
  readable from 40 m. The posts stand behind the barriers, and the gantry
  shadow falls across the road. Near trees partly hide it in the far view.

## Limits

- The strip between the terrain ribbon (24 m margin) and the sea's 75 m
  authored offset is still visible from the section 14 bend. Closing it needs
  a recipe or terrain-margin change, which is the owner's call.
- The sea is a 600 x 400 m rectangle; its ends meet the sky's ground colour.
- The beach is not visible from far along the start straight.
- One LOD level per landmark, as before. No four-view or frame-time
  measurement was made; the Riviera triangle total rose by 4110.
- The Riviera race setup took 6011 ms in the lab here against 5775 ms on
  `fa16ebb`: single samples on a shared host, not a measurement.
- The captures cover one renderer on one host, no human review, and no
  physical play.

## Integration and reviews

Coordinator integration check: a fresh `git archive fa16ebb` with the diff
applied and its own `config/name`. The LOD test passed 1045/0. The Riviera
and Metro landmark labs passed 53/0 and 59/0. The Alpine, cable car, Canyon,
Emerald, Stormpeak and turbine labs passed 26, 184, 33, 33, 52 and 26 checks.
The scene instance lab passed 31854/0. The RaceWorld course selection lab
failed 1 of 272, the same pre-existing `missing_selection` negative control
as on `fa16ebb`. `ci.sh all` passed with 20 test checks. Run with
`--fixed-fps 60`, the Riviera lab reports 28 objects leaked at exit; the
check results are unaffected.

GLM approved with no important findings
(`review/implementation/landmarks-remaining-glm-20261206.md`). StepFun found
driving space, digests, culling, determinism and test strength sound, and
raised one important finding
(`review/implementation/landmarks-remaining-step-20261206.md`): the 44 m
strip between the terrain edge and the sea, seen from the section 14 bend,
and the sea's square ends meeting the plain ground colour. Decision: not a
blocker for this change. The base capture of the same view
(`captures/final/base/sea_cliffside.png` in the job directory) shows that
area as the same plain ground void before this change, because the terrain
strip ends about 31 m from the road all round the course. This change
narrows the void and adds water behind it, so it is no regression. Closing it
is queued as a follow-up: a distant ground and sea treatment for Riviera,
and a decision on whether every course needs ground beyond the terrain
strip. Until then the "cliff tunnel opening onto the sea" set piece is not
complete.

Applied minors: the fit-change rationale above, and "no two water surfaces
overlap". Noted, no change: `height_m` has no documented datum in the schema,
and per-kind conventions differ (follow-up for the schema README); the Metro
lab has no farthest-view check for the gantry (its centre is on the road, so
a 1575 m hide subtends under a degree); `pose_bounds()` ignores group scale,
which is exact today because all three landmarks build at scale 1. The
job's stale Metro lab log with 2030 vertices over the corridor is not cited
here; the current run reports 1360.
