# DeepSeek v4 pro review rounds, course scenery fit: bridges, Riviera water, Metro docks (2026-12-08)

## Round 1

## Findings

### Important

None. The no-collision / no-race-read claim holds; the fix is correct.

### Minor

1. Cliff base lowering applies to every cliff row, not just bridge spans
   (src/course/generators/course_cliff_generator.gd:380-381).
   `ground.lower(base.y, 1.0, p_depth)` forces `min(base.y, ground_y - depth)`
   on all cliff rows. On a course with cliffs but no bridges this extends each
   base down to `ground_y - depth`; today only Riviera and Canyon have cliffs
   (both with bridges) and the extension is buried in the horizon land, so it
   is harmless but broader than the fix needs and moves cliff digests
   globally. It is documented in the evidence, so no action is required.

2. Evidence mislabels the Metro water level as the road datum
   (docs/evidence/scenery-fit-20261207.md: "docks' road datum (y -24.65)").
   The docks road datum is -22.65; -24.65 is the water (datum - 2 m). Code and
   tests are consistent (both read the landmark's transform.origin.y).

3. Lowering the ribbon reduces the horizon's `_max_y(ribbon)`, so
   `horizon = max(ribbon_top, reference) + RISE_ABOVE_M` falls where a course's
   highest point is a bridge deck (Alpine ~50 m). Presentation-only far-ground
   height change; negligible.

## Verification (race reads, first)

- Collision: `terrain.collision_mesh` is the medium level rebuilt with an empty
  ground, so vertex positions, normals, index order and LOD 0 are identical to
  base (course_terrain_generator.gd:227-240). The baker fills
  `shapes["terrain"]` from `collision_mesh` (course_scene_baker.gd:699), and
  course_scene_instance builds the physics body from `shapes`, not the element
  (course_scene_instance.gd:1022-1025). No race-side code reads the lowered
  visual ribbon/cliff/tree geometry; the horizon read
  (course_horizon.gd:175-178) is `visual_only`.
- Traces: jolt_budget trace `3023eee9...` identical in base and source logs;
  jolt_full_race trace digits identical.
- Bridges/pier plane: seam merge is correct (course_scene_baker.gd:774-777);
  merging a wrap bridge and two distinct seam-adjacent bridges lower the same
  row set, so no over-lowering.
- Option plumbing: baker refuses caller-set bridge_ground
  (course_scene_baker.gd:829-836); recipe overrides exclude it
  (course_scenery_source.gd:204-210); baker injects the derived value.
- Tests: test_course_scenery_fit.gd asserts ribbon-on-plane, cliff base depth,
  one Riviera water level, sailboat waterline, and Metro docks within 3 m of
  datum (behavioral, not API-existence). course_scene_baker_checks.gd asserts
  collision faces == road-following ribbon and caller-set refusal.
- Cost within a few percent per view; no race_world.gd, race, audio or
  handling edits.

Stated cost acknowledged: under Jolt, terrain collision beside bridge decks
stays at deck level while the drawn ground is lower (unchanged from base).

VERDICT: PASS
