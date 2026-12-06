# J12 LOD visibility — independent code review

Reviewed: work/agents/lod-visibility/fix.diff (base c2207bd) as applied in
work/agents/lod-integrate/source/ (none of the patched files differ on main).
Method: read all patched sources, the test, the evidence doc, both J12
background notes, the digest probe outputs and the baker/element contracts.
No Godot run (prohibited); band arithmetic and engine-model checks by hand
(python execution was denied this session; scratch/bands.py is a leftover).

## Verified correct

- Band math (course_scene_instance.gd:333-368). Boundary k margin =
  min(0.05*d_k, 0.25*(d_k-d_{k-1}), 0.25*(d_{k+1}-d_k)). Hand-checked:
  [120,400] -> 6/20; [180,600,2400] -> 9/30/120; [100,104,110] -> 1/1/1.5 —
  every interior nonempty, shared boundaries carry equal margins, so bands
  never overlap or reach a neighbouring boundary.
- Handover (apply_lod_band :373-385, _next_level_path :387-392). A nearer
  level has no far limit and draws exactly while its same-named next-level
  instance/cell is hidden for being too close; one node decides each
  boundary, so two levels cannot both draw, and after any cut into the
  margin window the nearer level draws (hidden-close on a fresh state), so
  no gap. Instances and MultiMesh cells are named alike per level, so
  `../../LOD_<n>/<name>` resolves in both paths (:730, :845).
- Godot semantics. The test model (test_lod_visibility.gd:371-413) matches
  the documented engine rules: inverted margins on a previously-hidden
  instance, parent hidden-close required, parent-check failure leaves own
  state stale. Windowed probes (499 replayed rows, cut matrices) support
  this on 4.7.2 GL Compatibility; CI checks the model only.
- Upstream invariants: element validation requires distances.size() ==
  lod_count (course_generator_element.gd:85) and max_draw_distance_m == last
  distance (:100), so bands[level] cannot go out of range and the cull is
  the authored value.
- Refusals. _described_distances_match (:738-753) plus lod_bands (:664)
  refuse mismatched or invalid distances as bad_mesh_reference with the
  root freed. All six committed courses and all 23 authored landmarks pass
  (test :482); no committed course is refused.
- MultiMesh. custom_aabb is the union over all LOD meshes, shared per cell
  across levels (:771-808, :838), so every level measures from the same
  centre; per-level duplicates avoid shared mutation; sorted cell keys keep
  ordering deterministic. Look carry: per-level ARRAY_COLOR from
  binding.vertex_colors(key, level), material_override with
  vertex_color_use_as_albedo, use_colors false — pinned for LOD 0 and 1
  (test :415-450), closing the J04 follow-up.
- Unbanded elements unchanged: course-spanning pieces keep LOD 0 only, no
  range (:711). Barrier wall has exactly one instance
  (course_barrier_generator.gd:210-218), so it never enters the MultiMesh
  path; its old per-cell 400 m cull is not lost.
- Digests. lod_visibility sits beside the digest (:250-262). Grouping hash
  without aabb and the two new keys, landmark summary hash without the
  three new keys, and description digests are byte-identical between the
  probe runs (digests-before.txt vs digests-final.txt); no pinned digest
  covers any changed bytes.

## Findings

Important

1. Bridge piers cull at 400 m while decks are unbanded, so committed courses
   show distant bridges as decks without piers — missing geometry at
   distances racing cameras use; the evidence's own captures show it (Alpine
   start bright_fraction 0.0406 -> 0.0392; Canyon near 1 loses 721 geometry
   px). Documented in Limits with a named follow-up (raise the authored pier
   distance — a description-digest change — or chunk decks). Judgment:
   non-blocking: visual-only background scenery; deck collision unaffected;
   piers never culled is what the draw-call work fixes. Track, don't hold.

Minor

2. Evidence wording overstates digest coverage: "plain, MultiMesh and looked
   summary digests ... identical" is vacuous — summary["digest"] is built
   before the MultiMesh recomputation and the recomputed value
   (course_scene_instance.gd:267-272) is never stored, a dead assignment
   pre-existing at c2207bd. The claim that matters (no pinned digest
   changed) holds via grouping_sha and the landmark hash.
3. Latent refusal tightening: element validation allows a first switch
   distance of 0.0 (course_generator_element.gd:94-97, "non-negative") but
   lod_bands requires positive (course_scene_instance.gd:344-346); a
   baker-valid future element with distance 0 would be refused. No
   committed generator does this; align eventually.
4. The test's "independent" compactness check (test :196-211) reproduces
   the implementation's exact formula and threshold (0.5 * first switch,
   merged LOD AABBs, course_scene_instance.gd:755-762): it pins
   consistency, not fitness; a wrong-but-consistent policy passes both.
5. Fresh-hidden hysteresis: after a cut a hidden cell appears only inside
   cull - margin (380 m for trees/posts/signs); a cut landing in 380-420 m
   draws nothing until the camera closes ~40 m (in Limits; transient).
6. Engine-side behaviour (visibility_parent, margins, cut frames) is
   validated only by job-local windowed probes plus a Python replay; CI
   runs the model only (declared in Limits). I could not confirm the
   Godot-docs claim about Compatibility fade offline; using
   VISIBILITY_RANGE_FADE_DISABLED is safe either way.
7. No src/ code calls reset_physics_interpolation(), so a game camera cut
   interpolates through intermediate distances and can flash wrong LOD
   levels for a few frames (evidence measured 1-4). Scoped out, but
   RaceWorld (race_world.gd:410) is the consumer and should own that.

## Evidence honesty

Frame times are declared vsync-paced and non-supportive of any frame-time
claim — no overstatement; draw-call claims match the tables (Riviera
four-view 589 -> 496). Test counts (1311/0 final, 743/203 base, inject
probe 1) fit the design but were not re-run; finding 2 could mislead.

## Verdict

Approve. One important issue remains — the bridge pier/deck mismatch — but it
is a documented, non-blocking visual regression with a named follow-up, not
a correctness defect; band math, handover, refusals, MultiMesh handling and
determinism all check out. Nothing else important remains.
