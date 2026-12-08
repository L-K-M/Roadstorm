# StepFun step-5 review rounds, spectacles on the other five courses (2026-12-08)

## Round 1

- **important** `src/course/metro_spectacles.gd:35`, `tests/presentation/test_course_spectacles_world.gd:227`: the moving ship's inner lane intersects the quay. In docks-local space the quay occupies X `[-20, 6]` (`src/course/metro_landmark_geometry.gd:86`), while the inner leg starts at X `-34` with a diagonal heading; the 13 m beam and 69.6 m hull put the stern corner about 1 m inside the quay for part of the leg. The water test samples only horizon land/sea, not the dock geometry, so its 4.98 m result does not establish the claimed dock clearance.
- **minor** `tests/presentation/test_course_spectacles_world.gd:231`: the Metro hull footprint is also under-sampled. `SHIP_HALF_LENGTH_M` is 35 m, but the rotated bow in `src/course/metro_landmark_geometry.gd:116` reaches about 46 m from the ship origin, so the test does not check the whole hull's water coverage as claimed.
- **minor** `tests/presentation/test_course_spectacles_world.gd:388`: the pause check compares only Node3D transforms/visibility and explicitly cannot read MultiMesh instance transforms headlessly. It therefore does not verify the claimed freeze for the new water flows, Canyon wagons, or Riviera flags/spectators.
- **minor** `docs/evidence/spectacles-courses-20261208.md:118`: the enlarged Riviera boats are said to be checked by `test_riviera_spectacles_world`, but that test contains no sailboat/regatta/water-containment assertion. The builder's four-corner loop check remains, but no test covers the larger hulls.
- **minor** `src/course/metro_spectacles.gd:99`, `src/course/canyon_spectacles.gd:130`: presentation allocates a fresh Dictionary for every ship frame and an Array for every train present. These are bounded temporary allocations rather than leaks, but they add avoidable per-frame GC churn.

Scope: reviewed the full 30-file diff, all six view implementations, shared state/RaceWorld hookup, landmark and collision boundaries, the new test, both ported labs, evidence, and supplied worker logs. No important simulation-isolation or interpolation defect found; the warning logs support the interpolation fix. Canyon trigger/clearance/reset logic and the ported labs were statically checked, not executed. Captures were not visually reviewed. No Godot, build, network, or agent commands were run.

VERDICT: CHANGES REQUIRED: Metro ship intersects the quay and its clearance test does not cover dock geometry.

## Round 2

- **minor** `tests/presentation/test_course_spectacles_world.gd:263-267`, `src/course/course_horizon.gd:92-93,549-551`, `docs/evidence/spectacles-courses-20261208.md:242-243`: the Metro depth check treats an absent Land triangle (`-INF`) as proof of 1.3 m depth, but CourseHorizon culls triangles more than 0.5 m below the sea. A 0.5-1.3 m shallow-water regression would pass. The current loop is far enough offshore for the profile's 6 m seabed band, so this is a test/evidence gap, not a present hull/seabed intersection.

No important findings.

Verified:
- The round-1 quay finding is closed. Independent static sampling of the merged hull at 100,000 phases, including the production roll and pitch, kept at least 18.60 m from the quay AABB and reached 1.38 m maximum keel depth. The quay/concrete material box is the nearest docks box by construction. The test correctly handles the docks group's 0.968 Z scale in metres, samples the full raked-bow outline, checks all seven material-surface AABBs and box-corner containment, and rejects round 1's constants at -9.04.
- The Riviera check uses the view's actual 3.0-scale, heeled boat poses and mesh outline. The Canyon guard now transforms real track points through the bridge basis across the road width; its comment, wind-farm triangle accounting, and saved landmark digests are correct.
- The RaceWorld spectacle hunks coexist with the 659240a remap change. No stale scenic-pause consumers remain. The views remain visual-only, and the four 659240a seat traces match base.
- Supplied logs support the 100/0 world test, the one-failure round-1 control, 44 CI checks, 37 identical lab digests, and the focused 659240a control-remap tests and traces. Captures were not visually reviewed.

Scope: full round-2 delta, key round-1 view/state/hookup code, and supplied logs. Static Python geometry checks only; no Godot, build, network, or agent commands.

VERDICT: PASS
