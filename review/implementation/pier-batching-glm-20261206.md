# Independent review — pier batching + recovery pose snap (fix.diff vs fa16ebb)

## Verdict

**No important findings.** All claims I could re-derive from the code and evidence hold up.
2 minor findings.

## Part A — merged pier cells (`course_scene_instance.gd`)

1. **Normals.** `_merged_cell_mesh` (course_scene_instance.gd:961) transforms each
   normal by the basis cofactor matrix and normalises. For a basis `B`,
   `cofactor(B)·n` is `det(B)·(B⁻¹)ᵀ·n` — same direction as the inverse
   transpose, and the code normalises, so lighting matches an individual
   `MeshInstance3D` (which also lights with the inverse transpose). Mirroring
   bases are handled by the `mirrored` sign flip plus the 1↔2 index swap, which
   together reproduce Godot's negative-determinant behaviour (winding reversal
   with matching cull flip). Correct.
2. **Index offsets.** `offset := vertices.size()` is taken before appending each
   transform's copy, and every index is offset by it, so copies do not alias.
   Correct.
3. **Culling.** `custom_aabb = bounds` where `bounds` is the union of
   `transforms[index] * reference` over the cell's instances
   (course_scene_instance.gd:860-865), and `reference` itself is the union of
   every LOD mesh's AABB (course_scene_instance.gd:713). Since the cell node's
   transform is identity (batching is gated on a identity
   `p_described.transform`, :735-737), the custom AABB in local space encloses
   every merged vertex. No frustum-cullable vertex lies outside it.
4. **LOD_HOLDS_UP preserved.** Piers keep an empty `visibility_band`, so pier
   cells get no `apply_lod_band` and no range — they draw wherever the deck
   draws, exactly like the individual instances they replace (:742, :750-752).
   A future compact deck would band the pier cells and hand them over through
   the same `apply_lod_band` path as MultiMesh cells; the synthetic and
   cell-band tests in `test_lod_visibility.gd` would catch a regression there
   (1052→1053 checks, 19→0 failed per the evidence run).
5. **Material/attributes.** The merged surface carries vertex colours and UVs
   from the level's own arrays, and the cell gets the element
   `material_override` (:905-907), so per-pier look colours survive. The pier
   mesh has no tangents or second surface, so dropping `ARRAY_TANGENT` is a
   no-op here — worth noting only if a future element in `MERGED_ELEMENT_KEYS`
   ever uses tangent-space normal maps; `_merged_cell_mesh` would silently
   drop them.
6. **MultiMesh-mode summary keys.** `merged_groups`, `merged_mesh_count`,
   `merged_instance_count` are additive; existing `groups`/counts are untouched,
   consistent with the unchanged-digest claim (the digest probe compared the
   scenery report minus the three new keys).

## Part B — `_snap_recovered_poses` (race_world.gd:1821-1832)

7. The snap runs after each tick's buffer shift and sets only the recovered
   car's `_previous_poses` entry to its `_current_poses` entry, so the next
   draw interpolates from the post-recovery pose with no part-way frame.
8. **Coverage.** Both backends increment `recovery_count` inside
   `RaceSimulation._recover` (Jolt via `_recover_invalid_world`), and every
   buffer reset path (`setup`, practice restart at :1298-1301) re-snapshots
   both pose buffers and clears `_pose_recovery_counts`, so no stale count can
   trigger a spurious snap. Respawn, shortcut reset and restart all funnel
   through the same count change, so the single count-driven check covers all
   recovery paths.
9. **Ghost side effect** (a sample on a recovery tick now records the
   post-recovery pose instead of a point 119.7 m back along the jump) is
   real, disclosed in the evidence, and strictly more correct: the ghost
   previously showed a pose the simulation never committed.
10. **Simulation untouched.** The snap mutates only presentation pose buffers;
    the race trace SHA is unchanged (`7b75e0fd…f3392`), and description,
    summary, collision and look reports are probe-verified identical.

## Tests

- `test_recovery_pose_snap.gd` can fail: on `fa16ebb` the pre-fix gap is
  239.467 m and it reports 1 failure; with the fix it asserts a moving car
  interpolates, that the recovered car's gap is ≤ 1e-4 m, and that the next
  tick interpolates again — the last check prevents a degenerate
  always-snapped pass.
- `test_lod_visibility.gd` merged-cell checks bind cell vertex/triangle
  counts to `element.instance_count` and to the summary, so dropping or
  double-adding a pier fails them.
- Evidence numbers are internally consistent (draw-call deltas match the
  per-view tables; pier-mask 122-pixel delta is explained and disclosed as
  silhouette float rounding; frame-time claims are explicitly disclaimed as
  vsync-paced).

## Minor findings

- M1: `_merged_cell_mesh` drops `ARRAY_TANGENT`/`ARRAY_CUSTOM_*` if a future
  merged element ever has them (silent shading change). Not reachable for
  today's box piers; a `push_warning` or doc note in `MERGED_ELEMENT_KEYS`
  would make the limitation explicit.
- M2: `_scenery_batch` keys merged batching on `mesh_ref.element_key`, so any
  future element added to `MERGED_ELEMENT_KEYS` with per-instance
  non-identity described transforms silently falls back to individual nodes
  (the `individual_fallback_count` path) — correct but easy to miss when
  extending the list.

## Conclusion

Geometry, lighting, culling, determinism and digest claims check out; both
parts are correct and well-evidenced. Nothing important remains.
