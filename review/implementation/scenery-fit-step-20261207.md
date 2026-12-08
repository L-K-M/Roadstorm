# StepFun step-5 review rounds, course scenery fit: bridges, Riviera water, Metro docks (2026-12-08)

## Round 1

## Findings

- minor: `tests/course/test_course_scenery_fit.gd:147` stores all water levels for a landmark under one dictionary key, so only the last level survives; a second leftover water surface at another height would not fail the one-sea check. It also does not require landmark water-face lists to be empty, so coplanar duplicate water could pass.
- minor: `tests/course/test_course_scenery_fit.gd:74` exercises only six catalogued courses, each with one bridge run. There is no direct regression for seam wrapping, consecutive spans, no bridges, or invalid span ordering, nor an assertion that lowered tree bases meet the ribbon.

## Verification

- No important race-read or collision defect found. `course_terrain_generator.gd:227` rebuilds collision through the same row selection, cross-section, vertex order and quad winding with an empty ground object. `course_scene_baker.gd:699` alone consumes it; the terrain node still references that scene shape. No road, barrier, shoulder, spawn, reset or support-query code changed.
- `course_horizon.gd:178` reads the visual ribbon, but it already did so before this change and the horizon is visual-only. It does not feed physics, AI or camera queries.
- Bridge span ordering and closed-seam merging in `course_scene_baker.gd:767` and `course_bridge_ground.gd:107` are statically consistent for the requested edge cases. Lowering never raises geometry; end rows retain road height for the documented one-row ramp.
- Cliff bases and tree positions use the same derived plane. Existing clearance logs report no findings on base or source. The intentional Jolt visual/collision mismatch is prominently disclosed.
- Riviera landmark construction, marina and sailboats all use the single world level. Metro derives its harbour level from the built docks datum; quay and hull straddle it. No old water-level constants remain in course code.
- The baker rejects caller-set `bridge_ground`; recipe overrides exclude it through `OVERRIDE_SELECTION_KEYS`.
- The new regression fails on base for the actual defects: 14/29 checks, including floating ribbon/cliffs, mismatched water and Metro's 22.65 m bowl. Source passes 30/30; the injected-failure run fails. Updated landmark checks retain their bounds, corridor, clearance and footprint assertions with justified datum changes.
- Existing base/source log comparison confirms identical seeded-race, full-loop, Jolt budget/full/eight-car and other race-consumer traces; only documented scene digests and scenery measurements differ. The evidence digest tables and not-run list match the inspected logs.
- Reported per-view draw and triangle changes remain within the brief's few-percent limit. No race, audio, handling or `race_world.gd` edits are present.

## Limits

Read-only static review of the complete diff, key base/source implementations and existing logs. Per instruction, I ran no Godot, builds, network or other agents. Capture images were not visually re-reviewed; synthetic seam/consecutive/no-bridge cases were reasoned from code rather than executed.

VERDICT: PASS
