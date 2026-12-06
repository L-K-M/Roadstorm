# Independent review: Riviera Horizon (fix.diff applied on effa910, hand-merged race_world.gd)

Scope: new src/course/course_horizon.gd (767 lines), RaceWorld + four-view budget lab attachment after
the scene digest, tests/course/test_course_horizon.gd (92 checks), horizon_checks.gd, the extended Riviera
landmarks lab (67 checks), the evidence doc. Read-only review of captures and run logs.

## 1. Can horizon geometry rise above the road, ribbon, tunnels or landmark bases?

No, and the argument is structural, not just sampled. Every ribbon triangle is binned by plan
bounds into every cell it touches, valued at its lowest corner y (course_horizon.gd:235-263),
and the build refuses a ribbon edge above the 24 m cell (course_horizon.gd:153, 729-738).
Any ribbon point p lies in a near (24 m) cell whose four grid corners are all ribbon-bound,
each at most min-corner(T) - 0.6 <= y(p) - 0.6 for the ribbon triangle T containing p
(course_horizon.gd:353, vertex_minimum 285-299); the apron at p interpolates only those bound
corners. Bound vertices are never raised: smoothing skips them (373, 382), the landmark (175)
and shore (185) binds are minf applied after smoothing, the bridge cap (355) lowers, and the
far rise (389) touches only unbound vertices >= 1500 m outside the bounds. Landmark upward
faces bind by the same post-smoothing minf (175), so the same convexity argument covers them,
including at cell-size transitions (a ribbon or landmark point is always inside a near cell;
transition cells hold no ribbon). Shoulder, tunnel, barrier, cliff, tree and sign baked
elements sit on the terrain ribbon or the reference plane (course_scene_baker.gd:115-124,
669-678); piers stand on the reference plane and ground within 30 m of a deck is capped to it
(355). Non-upward faces do not bind, so posts and bases are buried, not bridged. All landmark
meshes are MeshInstance3D under Node3D (course_landmark_builder.gd:301-321), so the scan at
course_horizon.gd:660 misses nothing; MultiMesh scenery is unbinned but sits where the ribbon binds.
The measured min clearances (0.600 ribbon, 0.683-0.714 road, 0.683-0.712 corridor) corroborate.

## 2. Z-fighting

- Land is >= 0.6 m below the ribbon by construction; the sea is 0.3 m below the vista water and
  above landmark-bound land under the vista. The evidence's depth-step argument assumes Godot
  defaults (near 0.05, far 4000, 24-bit depth); I found no near/far override in camera_rig.gd
  or four_view_rig.gd, so the assumption holds. No interleaving in any capture I read, including
  grazing coastal views; the 2 km top view is outside the margin, as the evidence says.

## 3. The hand merge in race_world.gd

Correct. Verified by diffing the fix tree against the integrated tree: course_horizon.gd and all
four tool/test files are identical; race_world.gd differs only by the spectacle code plus the
described merge. Order is right: landmark_root captured (454), spectacle view attached (457-458),
horizon built after (461-463) and attached (475) before the digest is read from the bake summary
(476); on failure the spectacle refs are cleared before the course root (with the attached
landmark tree and spectacle view) is freed (465-468), then the detached environment/sun (469-472)
- detached, caller-owned nodes (course_scene_instance.gd:323-326, 428-435), so no double free.
- MINOR: `_scenic_animation_owner` (set at 454 when landmarks built) is not cleared on the horizon
  failure path and dangles after the course root is freed at 468. Only the `paused` setter
  (115-116) dereferences it, and setup is one-shot from _ready (250-263), so it is unreachable
  today.

## 4. Determinism and digests

The builder is pure (no RNG, clock or files; dictionary use is key-reads and insertion-ordered
buckets). `frames.pop_back()` at course_horizon.gd:414 operates on `FrameTable.frames`'
duplicate-every-call getter (road_transport_frame.gd:270-271), so the shared table is not
mutated. Measured: scene description digest unchanged by the horizon, two independent builds
byte-identical, RaceWorld vs detached rebuild digest equal a4a54a23...dbce38 (source-riviera.log),
budget-lab scene digest 11d55365... on both trees, and the RaceWorld course-lab summary.json
byte-identical between rwlab-base and rwlab-source (diff -q silent), 272 checks, one failure
(missing_selection) as documented.

## 5. Cost

Reproduced exactly from runs/budget/*.log: four-view 541 -> 549 draws, 96,294 -> 132,942
triangles (+8 and +36,648 = 4 x 9,162); one-view 153 -> 155, 23,156 -> 32,318 (+2, +9,162).
Matches the claimed +2 draws / ~+9,200 triangles per view. One-time build cost (grid smoothing,
flattening all landmark meshes) is unmeasured but bounded, load-time only.

## 6. Can the tests fail?

Yes overall: the base run fails (test-horizon-base.log), the 92-check source run asserts
covered == points for ribbon/road/corridor, and -- inject-failure exits 1
(test-horizon-source-inject.log). MIN_CHECKS 90 < 92 guards check erosion. Three weak spots:
- MINOR: the landmark-upward-face check (test_course_horizon.gd:124-125) passes vacuously when
  the land covers none of the faces (clearance_below skips uncovered points, min INF); today
  only 37 of 3,976 sea-vista upward samples are covered (source-riviera.log), so a land hole
  under a landmark would not fail it, though covered is recorded. Same pattern without a covered
  assertion in the Riviera lab check.
- MINOR: on Riviera the ribbon/road/corridor clearances take the max over [land, sea]
  (test_course_horizon.gd:101), so the flat sea at -7.874 masks a land hole under the coast road;
  the other five courses are unmasked and the 84-sample shore check partly compensates.
- MINOR: four_view_budget_lab.gd:160-166 passes look.get("look") without checking look.ok and
  frees environment/sun without null checks on the horizon failure path; a failed look load
  would turn the clean refusal into a null-instance script error. RaceWorld handles both
  (461-463, 469-472). Lab tool only.

## 7. Evidence accuracy

Everything I could re-derive locally matches the evidence doc: sweep view counts per course
(200/205/180/195/185/200), all six SWEEP_WORST values (0.0401, 0.03854, 0.02233, 0.03326,
0.06003, 0.0292) with all-zero source sweeps; the 27 Riviera shots, 17 non-zero void fractions
on base (max 0.06003, climb_right) and 0 on source; the clearance table; sea level -7.874; 9/9
open-water probes; 84 shore samples; lab checks 53 -> 67; ci-all exit 0 with 24 checks. The
open-limits list is honest: the top view shows the stepped far coastline and the nearest-road
coastal/inland split, and base vs source captures (climb_right, sea_west_end) show exactly the
described change; ObjectDB exit warnings appear on base runs too (base-alpine.log). The
RaceWorld horizon-failure path is not exercised end-to-end by any run (the test calls
CourseHorizon.build directly); reviewed structurally only.

## Summary of findings

Important: none found.
Minor: (1) dangling _scenic_animation_owner on the new RaceWorld horizon failure path, unreachable
today; (2) vacuous landmark-clearance check when land covers no sampled faces (sea vista 37/3,976
covered); (3) Riviera clearance checks masked by the sea field; (4) budget-lab horizon failure
path can crash on a failed look instead of refusing cleanly.

Verdict: No important findings; the below-ribbon/landmark guarantee holds by construction, the hand
merge is correct and complete, digests, determinism and cost claims reproduce from the captures, and
the evidence is accurate including its open limits. Ship as is; minor items can be folded in later.
