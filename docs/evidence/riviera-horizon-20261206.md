# Horizon ground and Riviera sea

Every course drew the clear colour below the horizon beyond its terrain
strip. On Riviera the strip ends about 31 m from the centreline, while
the sea vista water starts 75 m out and 8 m below the road, so a dark
channel showed between them and the vista's square ends stood against
nothing. `CourseHorizon` (`src/course/course_horizon.gd`) now adds one
presentation-only ground mesh per course, plus an open sea on Riviera.
RaceWorld and the four-view budget lab course mode attach it under the
course root after the scene digest is taken, as they do the landmarks,
and refuse setup if it cannot be built.

## Void measurement

A job-local probe built the real RaceWorld in solo Practice, froze it and
rendered racing-line views in the GL Compatibility renderer (Apple M4 Max,
OpenGL 4.1 Metal, 1920 by 928 px frames). Each view was rendered again
with a magenta clear colour, linear tonemap and no fog. Uncovered pixels
whose camera ray points below the horizon count as void. The sweeps take
a view every 100 m at yaws 90, 45, 0, -45 and -90 degrees, pitch -3
degrees, 3.3 m above the road, on a quarter-resolution mask.

| Course | Views | Base: views with void | Base: over 1% of frame | Base max | Source: views with void |
|---|---|---|---|---|---|
| Alpine Switchback | 200 | 166 | 55 | 0.040 | 0 |
| Canyon Voltage | 205 | 167 | 57 | 0.039 | 0 |
| Emerald Rally | 180 | 155 | 45 | 0.022 | 0 |
| Metro Sunset | 195 | 155 | 38 | 0.033 | 0 |
| Riviera Run | 185 | 110 | 42 | 0.060 | 0 |
| Stormpeak Finale | 200 | 141 | 33 | 0.029 | 0 |

Every course needed ground, so one shared builder covers all six. The
27 authored Riviera views had void in 17 on base (max 0.060) and in none
on source. The five worst base views per other course (max 0.022 to
0.040) have none on source.

## Approach

- A tensor grid of 24 m cells covers the ribbon bounds plus two cells,
  then cells grow by 1.6 out to 4,200 m, past the 4,000 m default camera
  far plane from every road sample.
- Each terrain ribbon (LOD 0) triangle, and each landmark face whose mean
  normal Y is at least 0.3, is binned by its plan bounds. A grid vertex
  takes the minimum over its adjacent cells minus 0.6 m. Land triangles
  are convex combinations of their corners, so land under any ribbon or
  upward landmark face is at least 0.6 m below it. The build refuses a
  ribbon edge longer than the cell. Piers and bases are not upward faces,
  so they stand in the ground.
- Unbound land is smoothed outward and settles over 150 m to the bridge
  generator's terrain reference plane (y 0). Land within 30 m of a bridge
  deck is capped at that plane so piers reach the ground. From 1,500 to
  2,800 m the land rises to the highest ribbon point plus 6 m, so its far
  edge is not below eye level.
- Riviera's sea is flat at the vista water level minus 0.3 m (y -7.874).
  The coast runs left of the road from the cliff tunnel's western half to
  the start return (shore 72 m out) and along the start and west coast
  sweeper (120 m out). Past the shore the land falls at a 0.3 slope to
  6 m below the sea; land wholly under water is not emitted. The sea runs
  around the vista ends to the horizon on the sea side.
- Colours come from the course look terrain colour, with sand near the
  waterline and wet sand below it. The sea uses shallows, sea and deep
  bands from the Riviera palette, so the coast keeps turquoise water and
  cream sand.
- Two meshes at most (land, sea), one surface each, no collision objects,
  no visibility range and no shadow casting. Like the terrain ribbon the
  meshes span the course, so there is no distance at which they pop.

Depth separation: with a 0.05 m near plane and an assumed 24-bit depth
buffer, a 0.6 m vertical gap seen from 3.3 m at grazing angles separates
along the ray by more than the depth step out to well beyond 4 km; the
0.3 m sea gap, seen from about 11 m above the water on the coast road,
likewise. No interleaving is visible in the captures. Views from far
above, such as the 2 km high top view, are outside this margin.

## Unchanged by construction and by measurement

Road, collision, gates, grid, progress, AI hints and pinned digests are
not edited. The RaceWorld course lab summary JSON is byte-identical
between base and source (272 checks each, same scene digest and source
SHA-256 for all six courses). Its one failure, `missing_selection`, is
present on base. The budget lab reports the Riviera scene digest
`11d55365fde897fb525afa123555d8811d6bc15561b36cb450b49ad444fc7b53` on
both trees. The LOD visibility test (1,075 checks) and the scene instance
lab (31,973 checks) print identical output on both trees. The landmark
labs print identical identity and digest lines. The Stormpeak lab's
turbine ridge bounds vary run to run on base as well (animated blades).

## Checks

- `tests/course/test_course_horizon.gd` (CI-discovered): base exit 1
  (builder missing), source exit 0 with 92 checks, and exit 1 with
  `-- inject-failure`. It builds each course as RaceWorld does and checks
  the description digest, visual-only root, mesh settings, triangle cap,
  rebuild digest, reach past the far plane, and ground clearance below
  ribbon, road strip, driving corridor plus 3 m and upward landmark
  faces. On Riviera it also checks the sea level, open water beyond the
  vista and the shore position.
- `tools/riviera_landmarks_lab`: 53 checks on base, 67 on source. The new
  checks read the live RaceWorld `CourseHorizon`: schema, no colliders,
  no cull range, corridor clearance 0.686 m over 16,218 samples, land at
  least 0.6 m under beach, marina and vista upward faces, the sea level,
  9 of 9 open-water probes, and a detached rebuild digest equal to the
  RaceWorld one (`a4a54a23...dbce38`).
- `tools/ci/ci.sh ... all` on the source tree: exit 0, `all: PASS` with
  24 discovered checks, including the new test. This evidence file was
  completed after that run; no check reads it.

| Course | Triangles | Ribbon min (m) | Road min (m) | Corridor min (m) | Landmark min (m) |
|---|---|---|---|---|---|
| Alpine Switchback | 9,360 | 0.600 | 0.714 | 0.712 | 1.256 |
| Canyon Voltage | 11,076 | 0.600 | 0.689 | 0.688 | 0.600 |
| Emerald Rally | 9,660 | 0.600 | 0.683 | 0.683 | 16.694 |
| Metro Sunset | 10,168 | 0.600 | 0.683 | 0.683 | 0.600 |
| Riviera Run (land and sea) | 9,162 | 0.600 | 0.686 | 0.686 | 0.600 |
| Stormpeak Finale | 11,826 | 0.600 | 0.692 | 0.691 | 0.600 |

## Cost

Four-view budget lab, course mode, Riviera, 120 measured frames each:

| Run | Peak draw calls | Peak triangles |
|---|---|---|
| Base, four views | 541 | 96,294 |
| Source, four views | 549 | 132,942 |
| Base, one view | 153 | 23,156 |
| Source, one view | 155 | 32,318 |

The horizon adds two draws and 9,162 triangles per view. All four runs
exited 0. Frame intervals were recorded but are not offered as
performance evidence.

## Captures

Under `work/agents/riviera-horizon/captures/`: `base/` and `source/`
hold the 27 Riviera views and five views per other course, each with a
void mask; `source-top/top.png` is an orthographic Riviera view 4 km
across; `*/sweep/*.log` hold the sweeps.

Visual read: the dark channel by the cliffs is now a sand bank meeting
the water, and the sea runs past both vista ends to the horizon on the
left. Inland and the infield read as flat olive ground. Riviera bridge
piers now stand on the ground. The far land is pale under the haze,
which gives a bright band at the horizon on Alpine and Emerald. Canyon
reads as a bright ochre plain. Stormpeak's turbine ridge base merges
with the ground.

## Open limits

- The terrain ribbon and cliff faces over bridges still float, as before.
- Beach and marina water stay at road level while the open sea is at
  about y -7.9.
- Boats placed at the vista water level would float 0.3 m above the open
  sea outside the vista.
- Metro's docks sit in a plum slope rising about 22 m to the reference
  plane.
- From above, Riviera's far coastline is stepped by the growing cells and
  follows the nearest-road split between coastal and inland sections.
- Nothing draws past the 4,000 m far plane. A camera higher than the far
  rise would see that edge.
- Tunnel exits that showed slivers of sky under 0.2% of the frame on
  Stormpeak (1,300 to 1,600 m) and Riviera (2,700 m) now show ground.
- Headless runs with the Dummy audio driver sometimes report retained WAV
  playbacks at exit, on base too.
- No human review, gameplay or performance claim is made.

## Integration and reviews

The worker diff was made against `dd29a99`. Spectacles (`effa910`) changed
the same block of `RaceWorld._initialize`, so the coordinator merged
`race_world.gd` by hand: the horizon is built after the spectacle view is
attached, and on refusal it clears the spectacle references before it frees
the course root.

Coordinator checks on a fresh `git archive effa910` with the merged diff,
each with its own `config/name`:
- the horizon test passed 92/0, and its failure control exited 1;
- the Riviera landmarks lab passed 67/0;
- the spectacle world test passed 33/0 and the spectacle rules 144/0;
- the LOD visibility test passed 1,075 checks and the course scene test
  31,973;
- the cosmetic race trace SHA-256 is `7b75e0fd...f3392`, unchanged;
- `ci.sh all` passed with 26 test checks, and the fast lab tier 111/111;
- the RaceWorld course lab failed only its known `missing_selection`
  negative control (1 of 272), as on main.

StepFun (`review/implementation/riviera-horizon-step-20261206.md`) requested
one change, and GLM (`review/implementation/riviera-horizon-glm-20261206.md`)
recorded the same issue as a minor. When the horizon build fails,
`RaceWorld` freed the course root but kept `_scenic_animation_owner`, which
then pointed at a freed node. Only the `paused` setter reads it, and setup
runs once, so no current flow reaches it. The refusal path now clears it
with the spectacle references. The requested refusal-path regression test
was not added: nothing in `RaceWorld` setup can force the horizon build to
fail without adding a test-only hook to production code. The fix was
verified by reading the code, and both reviewers checked the path the same
way.

GLM also found that the four-view budget lab passed an unchecked course look
to the builder, so a failed look load would end in a script error rather
than a clean refusal. The lab now refuses like `RaceWorld`.

Recorded minors, not changed:
- The landmark upward-face clearance check passes trivially when the land
  covers none of the sampled faces; only 37 of 3,976 sea vista samples are
  covered today.
- On Riviera, the ribbon, road and corridor clearances use the higher of
  land and sea, so the flat sea could hide a hole in the land under the
  coast road. The other five courses are not affected this way, and the
  84-sample shore check partly covers Riviera.
- The budget lab builds landmarks and the horizon but not Riviera's
  spectacles, so its figures show the horizon's added cost, not the total
  cost of the current scene.

Final check on a fresh `git archive 9240960` (which moved the spectacle world
test to the extended lab tier) with the reviewed fixes:
- the horizon test passed 92/0, and its failure control (`-- inject-failure`)
  failed 1 of 93 and exited 1;
- the Riviera landmarks lab passed 67/0;
- `ci.sh all` passed with 25 test checks, and the fast lab tier 111/111.
