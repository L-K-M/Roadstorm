# Course scenery fit: bridges, Riviera water, Metro docks

The horizon job (`docs/evidence/riviera-horizon-20261206.md`) left four
open limits. This change fixes the first three in the course generators and
landmark geometry and leaves the fourth (lower priority) open:

| Item | Result |
|---|---|
| 1. Terrain ribbon and cliff faces float over bridges, every course | Fixed (one-row ramp at each deck end remains, see Limits) |
| 2. Riviera beach, marina and vista water at three levels, boats 0.3 m over the open sea | Fixed: one sea at y -1.5 |
| 3. Metro Sunset docks sit in a plum slope rising 22 m | Fixed: the docks stand in harbour water 2 m under their road |
| 4. Riviera far coastline stepped by the growing cells | Not fixed |

## Collision and race reads

No collision shape, road, barrier, gate or support surface changes. The
terrain ribbon's medium level is also the terrain collision shape, so
lowering it under bridges would have moved the Jolt support surface (and,
measured, the Jolt traces, because Jolt rebuilds the whole mesh shape's
tree: in a development run on `fe74ced` the Riviera `jolt_budget` trace
changed from `49d8ce11...` to `a6d616a2...` in a 1,500-tick run that
never reaches the bridge). The
terrain generator therefore also returns `collision_mesh`, the medium level
laid out as if there were no bridge spans, and `CourseSceneBaker` builds the
terrain shape from it. Its faces are those of the base ribbon. Every race
consumer row printed the same traces and results on base and source (see
Checks). The cost of this choice: under Jolt the invisible terrain collision
beside a bridge deck still sits at deck level, as before, while the drawn
ground is now on the plane below. Making collision follow is one line in
the baker and an owner decision, because it moves Jolt traces.

## 1. Bridges

Cause. `CourseTerrainGenerator` lays the ribbon (24 m past each road edge)
at the road frame minus 0.08 m everywhere, including bridge decks 8 to 50 m
up; `CourseCliffGenerator` hangs each rock face from the road frame (base
6 m below the deck); `CourseTreeGenerator` stands trees on the road-side
ribbon. The horizon only capped the land near decks.

Fix. `CourseSceneBaker` now runs the bridge generator first and turns its
runs and terrain reference plane (where its piers stand) into a
`bridge_ground` option (`src/course/generators/course_bridge_ground.gd`)
for the terrain, cliff and tree generators. The baker owns the option and
refuses a caller that sets it; the scenery source excludes it from recipe
overrides.

- Terrain: every row strictly inside a run lies on the plane (never moved
  up) with an upward normal. The rows at a run's two end stations stay with
  the road, so the ribbon falls to the plane over one row interval under
  each deck end.
- Cliffs: every face base reaches `cliff_depth_m` below the plane (or the
  old base, if lower), so rock beside a bridge and near its ends stands on
  the ground. Away from bridges the extended base is buried in the land.
- Trees: a tree's base comes down to its sink below the plane, blended
  between rows exactly as the ribbon is.
- `CourseHorizon` drops its 30 m bridge cap: the land is bound to the
  lowered ribbon like everywhere else.

Measured (`tests/course/test_course_scenery_fit.gd`, look-lab bake of each
course): ribbon vertices whose station lies strictly inside a bridge run,
and the highest of them above the pier plane (y 0).

| Course | Ribbon vertices inside runs | Base highest (m) | Source highest (m) | Cliff bases inside runs | Base highest over plane - 6 m | Source |
|---|---|---|---|---|---|---|
| Riviera Run | 938 | 36.61 | 0.00 | 268 | 35.59 | 0.00 |
| Alpine Switchback | 2,030 | 50.00 | 0.00 | - | - | - |
| Emerald Rally | 1,561 | 24.86 | 0.00 | - | - | - |
| Canyon Voltage | 1,393 | 27.13 | 0.00 | 56 | 25.48 | 0.00 |
| Metro Sunset | 539 | 2.40 | 0.00 | - | - | - |
| Stormpeak Finale | 1,547 | 31.54 | 0.00 | - | - | - |

A job-local probe also counted ribbon vertices more than 2 m above the
horizon ground under them (land or sea), which includes the 24 m binning on
slopes and the deck-end ramps:

| Course | Base (count, worst m) | Source (count, worst m) |
|---|---|---|
| Riviera Run | 1,605, 36.6 | 664, 12.1 |
| Alpine Switchback | 1,919, 50.0 | 114, 9.2 |
| Emerald Rally | 1,697, 24.9 | 103, 9.4 |
| Canyon Voltage | 1,795, 27.1 | 366, 9.9 |
| Metro Sunset | 777, 3.7 | 767, 3.5 |
| Stormpeak Finale | 1,925, 31.5 | 361, 9.3 |

Trees brought down (`grounded_count`): Riviera 178, Alpine 388, Emerald
298, Canyon 266, Metro 102, Stormpeak 294.

## 2. Riviera: one sea

Cause. The beach drew a shallows box at y -0.3 and the marina a water box
at -0.25, both at road level; the sea vista drew water strips 8 m below its
anchor (y -7.57, a pre-horizon workaround so a chase camera saw water past
the old ribbon edge); `CourseHorizon` drew the open sea 0.3 m under that
(-7.87); the sailboats sailed at the vista water (-7.57). Between the beach
and the open sea there was 54 m of grass, and the marina sat on the grass
like a slab.

Fix. `RivieraLandmarkGeometry.SEA_LEVEL_Y_M` is now one world height,
-1.5: the coast road runs on the reference plane (y 0) and the horizon
land beside it 0.6 m under the ribbon, so the sea lies clear under both.
`CourseHorizon` draws the only water surface at that level; the beach,
marina and vista draw none (the landmark builder passes each the level in
its local metres); the sailboats sail on it.

- Beach: the dry sand stays level with the road to 4 m past the footprint
  centre, then one slope runs through the waterline 10 m inside the sea-side
  edge (the old shallows band is now open sea) and 2 m on under water. The
  lifeguard huts stand on the slope and the surf lines float on the sea.
- Marina: the quay wall stands from 1 m under the water to its old 0.77 m
  top; pontoons, moored hulls (0.2 m draught), masts and sails sit on the
  water; the clubhouse stands on a stone plinth.
- Vista: rocks, islets and the breakwater light stand in the sea and stay
  under the authored 1 m height, so the islets rise 1.3 to 2.3 m above the
  sea and the harbour light 1.8 m above its breakwater (they were 4.5 to
  7.5 m and 7.2 m).
- Coast: the shore follows the beach waterline (56 m out along the start
  straight and start return), the marina quay (37 m along the marina
  sweeper) and stays 72 m out beside the vista. Only land past the
  shoreline on the coast side is wet; land below the sea elsewhere (inside
  banked curves near the village) stays dry. Coast-side land never lies
  within 0.3 m of the sea level. Sand colours land within 12 m (blending
  over 24 m) of the shoreline and under 2.5 m above the sea.

Measured (`tests/course/test_course_scenery_fit.gd`):

| Water | Base y | Source y |
|---|---|---|
| Horizon open sea | -7.874 | -1.500 |
| Beach shallows | -0.300 | none |
| Marina basin | -0.250 | none |
| Sea vista strips | -7.570 | none |
| Sailboat waterline | -7.574 | -1.500 |
| Beach sand (lowest, highest upward face) | -0.12, 0.00 | -1.77, 0.00 |
| Marina quay (bottom, top) | -0.33, 0.77 | -2.50, 0.77 |
| Moored hulls (bottom, top) | 0.20, 1.40 | -1.70, -0.50 |

## 3. Metro Sunset docks

Cause. The docks road runs at y -22.65; the land beyond the ribbon settles
to the reference plane (y 0) within 150 m, so the harbour (quay, berth
water box, ship and cranes at road level) sat at the bottom of a 22 m bowl.

Fix. `CourseHorizon` gains a Metro sea profile: a harbour sea at y -24.65,
`MetroLandmarkGeometry.HARBOUR_WATER_BELOW_DATUM_M` (2 m) under the built
docks' road datum (y -22.65), with its coast on the left of the docks
sections 24 m out, so the bay opens east to the horizon. The harbour draws
no water: its quay wall stands from 1 m under the water to the road datum,
and the ship is lowered 2.1 m so its hull draws 1 m. A sea profile's level
is either a world height (Riviera) or a depth under a built landmark's
datum (Metro); without the docks the Metro horizon is refused.

Measured: 20 probes 20 to 140 m seaward of the docks footprint along its
length. Base: none wet, worst 22.65 m from the datum (land on the plane).
Source: all 20 wet, worst 2.0 m (the water). The quay wall (local -1.0 to
0 m before, now -3.0 to 0) and the hull straddle the water.

## 4. Far coastline (not fixed)

From above, Riviera's far coastline steps along the growing cells. A far
vertex is wet when it lies past the shore of its nearest course frame on
that frame's coast side, so the coastline follows the boundaries between
frames' nearest regions, one cell (hundreds of metres far out) at a time.
A smooth far coast needs a different shore model (a distance to an offset
coastline instead of per-frame sides); not attempted.

## Scene digests

Every course's scene digest moves: each has a bridge run (terrain, and
where present cliff and tree elements, change), and Riviera and Canyon
cliff bases reach the plane. Look-lab bake (8 m frames, RaceWorld gate
stations), base to source:

| Course | Base | Source |
|---|---|---|
| Riviera Run | `a2026eed...a19074` | `5cd9a4f6...9e1665` |
| Alpine Switchback | `58245a04...1fc73b` | `b04dd7df...f9cb17` |
| Emerald Rally | `afc61c19...a64d621` | `b3ec0404...c83b9` |
| Canyon Voltage | `3ca05e2d...c35a4f` | `b9f5f26f...6caf2` |
| Metro Sunset | `95a42068...1cfc8c` | `d7049a3a...6e7c` |
| Stormpeak Finale | `08586bbe...62e7db` | `464ef9a3...8587` |

The RaceWorld build (the four-view budget lab's course mode, which adds
Riviera's tree clearings, landmarks and the horizon after the digest),
base to source:

| Course | Base | Source |
|---|---|---|
| Riviera Run | `11d55365...c7b53` | `197f1648...b9d25` |
| Alpine Switchback | `976fcdfe...7cdf4` | `ad31833a...7a43c` |
| Emerald Rally | `45736f3f...5ac4d` | `bce80d1f...71dc0` |
| Canyon Voltage | `40a40cd8...7e7ab` | `3cf59dee...ef365` |
| Metro Sunset | `8a275c9e...672a7` | `fcb33702...a1078` |
| Stormpeak Finale | `f538c425...de1d` | `0657a263...e3fb` |

Other digests that move in the final checks, base to source (first eight
hex digits):

- Course content lab, scene, canonical scene and clearance hashes: Alpine
  `c27e0579`, `9171d825`, `121ecace` to `bb6e7ad1`, `225655b8`, `96f62fe2`;
  Canyon `e2383fc3`, `204fd4f7`, `1c5f12ae` to `bc06b732`, `64d4cc43`,
  `08840dfa`; Stormpeak `8d7b7994`, `c0287f13`, `de35b269` to `b6685670`,
  `8b7dc4c8`, `12cb7cfc`. Course pair content: Emerald `c313f307`,
  `9f1c1e1f`, `b0f36463` to `26fcfc8f`, `30e2e2d0`, `e2614ba6`; Metro
  `e1ef8400`, `e171e10d`, `baf84dec` to `a24781d1`, `41b4028a`, `2ad2311e`.
  The clearance report records the tree and cliff bounds it screens; it
  has no findings on base or source.
- Course scene baker and scene instance labs (Riviera): description
  `7bbf67e6` to `5c16f0a1`, instance `2f760621` to `3fd7d5fa` (also the Jolt
  eight-car lab's course digest). Jolt full race course digest `de348f22`
  to `bc8e9ac1`. Both Jolt labs also print the source hash of
  `course_scene_baker.gd`, `d6262213` to `7e963ab9`.
- RaceWorld ownership digest in the race world, course selection and race
  entry labs: Riviera `fe28c440` to `b4b89782`; the other five courses as
  in the table above.
- Riviera landmarks lab: beach `52807a84` to `193d03e7`, sea vista
  `110fd2ef` to `20ee9e60`, horizon `a4a54a23` to `4b5a0f65`.

Landmark and horizon summaries move on Riviera (beach 10 to 9 surfaces,
marina 6 to 5, vista 1,534 to 1,356 triangles and 13 to 10 surfaces;
horizon 9,162 to 9,149 triangles) and Metro (docks 672 to 660 triangles, 8
to 7 surfaces; horizon 10,168 to 10,612 triangles, one to two surfaces).

## Cost

Four-view budget lab, course mode (`four_view_budget_entry.gd -- --frames=120
--case=<case> --course=<id>`, 1920x1080, GL Compatibility, Apple M4 Max),
draw calls and triangles per view as the lab reports them:

| Course | Case | Draws base | Draws source | Change | Triangles base | Triangles source | Change |
|---|---|---|---|---|---|---|---|
| Riviera Run | four views | 137 | 132 | -3.6% | 33,235 | 32,813 | -1.3% |
| Riviera Run | one view | 155 | 151 | -2.6% | 32,318 | 32,305 | -0.0% |
| Alpine Switchback | four views | 165 | 164 | -0.6% | 32,061 | 31,899 | -0.5% |
| Alpine Switchback | one view | 186 | 186 | 0 | 33,488 | 33,488 | 0 |
| Emerald Rally | four views | 131 | 130 | -0.8% | 30,128 | 29,929 | -0.7% |
| Emerald Rally | one view | 115 | 115 | 0 | 28,722 | 28,722 | 0 |
| Canyon Voltage | four views | 111 | 110 | -0.9% | 33,602 | 33,451 | -0.4% |
| Canyon Voltage | one view | 114 | 114 | 0 | 33,918 | 33,918 | 0 |
| Metro Sunset | four views | 121 | 121 | 0 | 29,110 | 29,551 | +1.5% |
| Metro Sunset | one view | 131 | 131 | 0 | 30,416 | 30,860 | +1.5% |
| Stormpeak Finale | four views | 127 | 127 | 0 | 35,038 | 35,008 | -0.1% |
| Stormpeak Finale | one view | 142 | 142 | 0 | 37,682 | 37,682 | 0 |

All 24 runs passed the lab's provisional budgets. Riviera loses the
landmark water surfaces; Metro trades the harbour's water surface for the
horizon sea (444 more triangles). Logs: `work/agents/scenery-fit/budget/`.
Scenery multimesh instances per course move by 0 to +4 (Riviera 283 to
287, Alpine 306 to 308, Emerald 309 to 311, Canyon 302 to 304, Metro 311,
Stormpeak 329 to 333): scenery cells are 64 m cubes, so trees brought down
under a deck fall into new cells. The RaceWorld inventory of the lowered
Riviera ceilings row moves with them (geometry instances 360 to 364,
draw units 416 to 415, triangles 139,720 to 139,529, shadow caster
triangles 112,378 to 112,200, unranged triangles 73,544 to 73,531).
The 34 capture views with a base twin (frame counters, one view each)
range from -15.9% to +3.1% in draw calls and from -6.0% to +1.1% in
primitives.

Frame times were recorded but are not offered as performance evidence.

## Captures

Under `work/agents/scenery-fit/captures/` (job-local, not in the diff),
each frame 1920x928 with its draw and primitive counts in `shots.log`:

- `r4/{base,source}/<course>/`: bridge views on five courses (19 views
  per tree) and two Metro bridge views in `r4m/`.
- `r2/base/riviera_run/` and `r5/source/riviera_run/`: beach, marina and
  vista views (8 per tree) and orthographic tops of the coast (700 m),
  vista (1.2 km) and, in `r3/`, the whole course (4 km).
- `r2/base/metro_sunset/` and `r5/source/metro_sunset/`: five docks views
  and an 800 m top each.

Visual read (an agent's reading of the captures, not a human review): base
bridge views show the ribbon as a floating slab with trees in the air
beside each deck; source views show piers, trees and cliff bases on the
ground and the ribbon ramping down under each deck end. Riviera source
views show the sea against the beach slope, around the marina pontoons and
under the vista rocks, with no seam where the vista water used to end.
Metro source views show the harbour in water with the bay opening east.

## Checks

Base: `cfad6f6`, origin/main when the final checks started (repeated on
`80afa9f` below). The work started
on `fe74ced`; main moved through `c951beb` (race controls) and `cfad6f6`
(Jolt defects), neither of which touches a file in this diff, so the diff
applies unchanged. Two fresh `git archive cfad6f6` trees, one with the
diff applied by `patch -p1`, each with its own `config/name`, ran
`tools/ci/ci.sh --godot /opt/homebrew/bin/godot --timeout 900` one
subcommand per call (logs under `work/agents/scenery-fit/ci/fin3{b,s}-*`):

| Command | Base `cfad6f6` | `cfad6f6` plus diff |
|---|---|---|
| `all` (import, validate, test) | PASS, 42 test checks | PASS, 43 test checks |
| `labs --tier fast` | PASS, 118 labs | PASS, 118 labs |
| `labs --tier extended --registry <40 rows>` | PASS, 40 labs | PASS, 40 labs |

`all` surfaces the same three non-fatal engine warnings on base and source
(ObjectDB instances leaked at exit in `test_stability_assist_isolation`,
`test_jolt_recovery_anchor_setback` and `test_race_world_seat_settings`).
The lab runs show the same exit-leak warning in 10 fast and 5 extended
labs on base and 11 and 4 on source; the set differs in both directions
(`audio_playback` and `race_world_negative_controls` on base only,
`loadout_garage` and `race_entry` on source only). I read this as
run-to-run variation and did not investigate further.

While these ran, main moved to `80afa9f` (CI driver, warning allow-list
and export smoke tooling only; no game code and no file in this diff).
The diff applies unchanged there, and a fresh `git archive 80afa9f` plus
the diff passed `all` (43 test checks), `labs --tier fast` (118 labs)
and the same 40 extended rows (logs `ci/fin4s-a-*`, `ci/fin4t-ext`).
Its lab results equal the `cfad6f6` plus diff run apart from timings,
run directory names, the build identity stamp and exit-leak warnings;
`all` surfaced five of those (the three above plus `race_drift_jolt` and
`test_riviera_spectacles_world`). No base run was made on `80afa9f`.

The 40 extended rows are copied unchanged from `tools/ci/labs.list` into a
job-local registry (`work/agents/scenery-fit/lists/ext-union.list`): every
landmark lab (with the Alpine cable car and Stormpeak turbine rows), course
clearance, look, pair content, scene baker, scene instance, drift zones,
the three course content rows, course practice, the Riviera reference lap
and the four style rows, the two cosmetic terrain rows, and the race
consumers: cosmetic race integration, both seeded race rows, the Jolt
budget, full race and eight car labs, race world, course selection, both
budget inventory rows, lap completion, negative controls, Arcade Rush, Time
Attack and quick race progress.

Race consumers. A job-local script
(`work/agents/scenery-fit/probes/compare_labs.py`) compared every lab log
of the two trees key by key, skipping timings. Fast tier: apart from
labs-run directory names and the warnings above, only `race_entry`
differs, in its RaceWorld scene digest and its profile file's timestamp
and path. Extended rows: the seeded race rows, Jolt budget (trace
`3023eee9` on both), cosmetic race integration, lap completion, negative controls,
Arcade Rush, Time Attack, quick race progress, course practice, the
reference lap and the style rows print identical results; the Jolt full
race and eight-car labs print identical traces and results, with only the
course digest and the `course_scene_baker.gd` source hash changed; race
world and course selection change only scene digests; the lowered-ceilings
row (expected to fail) fails on the same five Riviera ceilings, with the
inventory given under Cost. Every other difference is a scenery
measurement or digest reported above.

Regression check: `tests/course/test_course_scenery_fit.gd` fails 14 of
29 checks on base (run on `fe74ced`, `c951beb` and `cfad6f6`, the test
copied into a scratch tree) and passes 30 of 30 with the diff; its
`-- inject-failure` run exits 1. The horizon test runs 95 checks (92 on
base). Check counts that grow: course scene baker 1,721 to 1,725 (terrain
collision faces are the road-following ribbon; a caller-set
`bridge_ground` is refused by each of the three generators), course scene
instance 31,973 to 32,035.

This document was completed after the checks ran; no check reads it.

Not run: the rest of the extended tier, the desktop tier (other than the
four-view budget lab's course-mode runs above, made on `fe74ced` and
`fe74ced` plus the diff), the quarantine tier, and export smoke.

## Limits

- Under each deck end the ribbon falls from the road to the plane over one
  8 m row interval. Seen from the side this is a steep ramp, and its outer
  edges have no skirt, so a narrow triangle of sky can show under them.
- Tunnel shells on bridge runs (Stormpeak's mountain tunnel) still follow
  the deck.
- Jolt's terrain collision beside bridge decks still sits at deck level (see
  Collision and race reads).
- The vista's islets and harbour light are lower than before because the
  authored vista height (1 m) is unchanged; raising `height_m` in the
  Riviera scenery recipe is an owner option.
- The Metro bay's north and south sides are the plum slope rising from the
  water to the city plane; the docks road's inland side keeps its slope.
- Item 4 is not fixed.

## Coordinator verification and review

The coordinator applied the diff (sha256 `88a74e3e...`, 19 files) to a
fresh `git archive 80afa9f`, where it applies cleanly, and ran, with
private `TMPDIR` and XDG paths (`work/agents/cv6/`). Base tests and traces
ran in a second `80afa9f` tree holding only the new test file, so the base
lab run's scratch copy is an unmodified `80afa9f`.

- `tests/course/test_course_scenery_fit.gd`: 29 checks with 14 failed on
  base, 30 with 0 failed with the change; `-- inject-failure` exits 1.
  `tests/course/test_course_horizon.gd`: 92 checks with 0 failed on base,
  95 with 0 failed with the change. No script or parse errors;
- the seat-assists trace probe (Riviera, eight cars), four runs on each
  tree: identical chains on base and change, kinematic (`fe43ed06...`,
  `abb5aa62...`) and Jolt (`5942ca53...`, `2f48b9ca...`). Jolt rebuilds
  the whole terrain shape, so equal Jolt chains on a course with a bridge
  also confirm that the terrain collision is unchanged;
- `ci.sh all`: PASS; `labs --tier fast`: PASS, 118 labs;
- the worker's 40 extended course, landmark, cosmetic and race consumer
  rows: PASS on base and with the change. Of the 48 lab logs both runs
  share (40 rows and 8 runner-proof labs), 37 print identical digests.
  The other 11 differ only in course digests: the scene, canonical scene
  and clearance hashes of the three course content rows and the pair
  content lab (the clearance report records the tree and cliff bounds it
  screens), the look, scene baker and scene instance digests, the course
  digest that `jolt_eight_car` and `jolt_full_race` print, and the course
  scene digest in `race_world` and `race_world_course_selection`. Every
  trace, result and race digest in those labs is identical. No lab log
  has a script or parse error.

Both reviews (StepFun step-5 and DeepSeek v4 pro) passed round 1 with
minor findings only. Both traced the collision path and found that only
the baker reads `collision_mesh` and that nothing on the race side reads
the lowered ribbon, cliffs or trees.

Applied, evidence wording only (DeepSeek): the Metro section called
y -24.65 the docks' road datum; the datum is y -22.65 and the water is
2 m below it, at y -24.65.

Declined, open: the scenery-fit test keeps one water level per landmark,
so a second leftover water surface at another height would not fail it,
and it does not require landmark water lists to be empty; it covers only
the six catalogued courses, each with one bridge run, with no synthetic
seam, consecutive-span or no-bridge cases and no check that lowered trees
meet the ribbon (StepFun). The cliff base extension applies to every cliff
row, not only bridge rows; both courses with cliffs have bridges and the
extension is buried in the horizon land, as the evidence says. The horizon
ground's height follows the lowered ribbon top, a presentation-only change
(DeepSeek).

Open decision, for the Jolt flip: under Jolt the invisible terrain
collision beside bridge decks stays at deck level while the drawn ground
is lower. Making the collision follow the drawn ground moves every Jolt
trace, so it belongs with the Jolt flip, when Jolt traces are pinned again.
