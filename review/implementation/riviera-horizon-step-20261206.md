# Roadstorm horizon review

Read-only review of `work/agents/riviera-horizon/fix.diff` as hand-merged into
`work/agents/hz-integrate/source/` at `effa910`. Citations below are relative to
that source tree unless stated otherwise. No Godot, build, export, network,
agent, HOME, or out-of-repository checks were run; PNGs and logs were inspected
and read-only `python3 -I` checks were used.

## Important

- **Horizon refusal leaves `_scenic_animation_owner` dangling.** Landmark setup
  stores it at `src/presentation/race_world.gd:454`. The horizon failure path
  clears `_spectacle_view` and `_spectacle_state`, then frees the course root at
  `src/presentation/race_world.gd:464-468`, but never clears the scenic owner.
  On Alpine or Stormpeak this is the cable-car or turbine node, so the reference
  is freed. A later pause-state assignment can call through the non-null freed
  reference at `src/presentation/race_world.gd:110-116` and raise a freed-instance
  error. Clear it before freeing the root and add a refusal-path regression.

## Geometry and z-fighting

- The ribbon/landmark height proof is sound, including cell-size transitions.
  `bin_minimum` records the lowest source Y in every plan-overlapped cell
  (`src/course/course_horizon.gd:235-252`), every corner of such a cell receives
  that limit (`src/course/course_horizon.gd:283-293,350-358`), and landmark/coast
  limits only lower heights (`src/course/course_horizon.gd:169-185`). Therefore
  each horizon triangle in a touched cell is a convex combination of capped
  corners and stays at least 0.6 m below the ribbon or upward landmark face.
  The bridge cap only lowers it further. The edge-length guard is conservative,
  not required for this argument.
- Current road furniture is inside that protected envelope: the terrain margin
  is 24 m (`src/course/generators/course_terrain_generator.gd:62-68`), barriers
  sit about 1.2 m beyond the road edge (`src/course/generators/course_barrier_generator.gd:60-65,415-427`),
  tunnel shells stay above the road plane and within about 1.8 m laterally
  (`src/course/generators/course_tunnel_generator.gd:271-290`), and bridge decks
  overhang about 1.2 m with piers based on the reference plane
  (`src/course/generators/course_bridge_generator.gd:73-81,244-250`). The supplied
  checks report 0.600 m ribbon, 0.683-0.714 m road, and 0.683-0.712 m corridor
  minima (`work/agents/riviera-horizon/runs/test-horizon-source.log:2`).
- Landmark side/bottom faces are deliberately not bound, so bases can embed in
  the ground; upward top faces cannot be crossed. That matches the intended
  “bases stand in the ground” behavior and does not enter the driving corridor.
- No z-fighting was visible in the inspected Riviera, Alpine, Metro, or Stormpeak
  captures. Land is 0.6 m below the ribbon and sea is 0.3 m below vista water
  (`src/course/course_horizon.gd:161,232-250`); the depth argument in
  `docs/evidence/riviera-horizon-20261206.md:68-73` is plausible. There is no
  automated coplanarity/depth test, and the evidence correctly excludes far-above
  views from that margin.

## Hand merge, determinism, and digests

- Attachment order is correct: the scene digest comes from `instantiate_with_look`
  before landmarks, spectacles, and horizon are attached
  (`src/presentation/race_world.gd:421-425,434-478`). The spectacle view is made a
  child of the course root before the horizon refusal cleanup, so clearing the
  two spectacle references before `free()` avoids dangling spectacle references.
  The scenic-owner exception above is the only dangling reference found.
- The builder has no clock or RNG and does not mutate the scene tree; it only
  reads the supplied landmark root. Iteration order is fixed, and
  `_shore_distances` pops the duplicate seam from the deep-copied frame array
  (`src/course/course_horizon.gd:411-415`;
  `src/course/road_transport_frame.gd:166-167,270-271`). Rebuild digests are
  checked at `tests/course/test_course_horizon.gd:91-96`.
- The claimed unchanged digests are supported: the base/source RaceWorld summaries
  are byte-identical, as are the LOD and scene-instance logs. The Riviera budget
  logs both report scene digest
  `11d55365fde897fb525afa123555d8811d6bc15561b36cb450b49ad444fc7b53`
  (`work/agents/riviera-horizon/runs/budget/base-four_view.log:13`;
  `work/agents/riviera-horizon/runs/budget/source-four_view.log:13`).

## Cost, tests, and evidence

- Incremental render cost is supported: Riviera adds exactly 2 draws and 9,162
  triangles in every measured view; four-view totals move 541→549 draws and
  96,294→132,942 triangles (`docs/evidence/riviera-horizon-20261206.md:117-130`;
  budget logs line 13). No performance conclusion is claimed.
- The tests can fail: the source run passes 92 checks and the deliberate failure
  run exits nonzero with `pass:false`
  (`work/agents/riviera-horizon/runs/test-horizon-source.log:2`;
  `work/agents/riviera-horizon/runs/test-horizon-source-inject.log:2`). Coverage is
  sampling-based: ribbon, road, corridor, and upward landmark faces are checked,
  but barrier/tunnel/bridge clearance and complete landmark coverage are not
  directly asserted (`tests/course/test_course_horizon.gd:111-131`).
- Sweep counts and maxima match the evidence table for all six courses; the 27
  Riviera shots match 17 base void views versus zero source views. PNG headers are
  1920×928, and the top-view log reports zero void
  (`work/agents/riviera-horizon/captures/source-top/riviera.log:4-5`). The stated
  open limits at `docs/evidence/riviera-horizon-20261206.md:147-164` are consistent
  with the inspected captures.

## Minor

- The budget lab builds landmarks and horizon but not `RivieraSpectacles`
  (`tools/four_view_budget_lab/four_view_budget_lab.gd:131-173`), whereas current
  RaceWorld does (`src/presentation/race_world.gd:440,457-458`). The supplied
  pre-merge logs prove the horizon delta, not absolute post-merge `effa910` cost.

Verdict: Request changes for the dangling scenic-animation owner on horizon refusal; no other important geometry, z-fighting, determinism, digest, or incremental-cost defect was found.
