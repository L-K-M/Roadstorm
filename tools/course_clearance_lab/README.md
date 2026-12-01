# Course clearance lab

Pure M2.7 car/grid envelope checks over `CourseSceneBaker` output. No scene,
renderer, physics body or collision query is created.

Run:

```sh
tools/course_clearance_lab/run_validation.sh
```

The runner exports committed HEAD as a private plain source archive, overlays
only `src/course/course_clearance.gd` and `tools/course_clearance_lab/**`, imports
with a private cache, checks the pinned Godot version, and removes its scratch
directory. `--godot`, `--project`, `--work-root`, `--log`, `--summary-out` and
`--keep-scratch` are supported. Engine calls are bounded and serialized on the
coordinator lock.

The six cases cover Riviera with all three committed starter recipes,
determinism/copy safety, an over-wide car, an injected scenery triangle bound,
an illegal anchor recovery direction, and invalid inputs. The primary report
contains 584 checks: 24 grid, 222 anchor-fit, 222 recovery and 114 gate checks
across three cars, plus two scenery-element checks. The separate deliberate
failure probe has three checks, one intentional failure, and exits 3.

`CourseClearance.validate(scene, cars, options)` returns a complete deterministic
report even when envelope findings fail. Bad scene/car/options inputs return a
stable refusal and a null report. Options are `runoff_m` (default 2),
`clearance_margin_m` (default 1, gates), and the static negative-control seam
`anchor_recovery_overrides`.

Grid and anchor footprints use the documented 0.5 m minimum edge clearance.
Scenery uses road width, a vertical driving volume from -0.5 m to +3 m, and
triangle-level refinement of tree/cliff/sign LOD0 geometry. These are static
sampled envelopes, not swept-curvature, dynamic handling, live occupancy, or
full M2.1/M2.7 acceptance evidence.
