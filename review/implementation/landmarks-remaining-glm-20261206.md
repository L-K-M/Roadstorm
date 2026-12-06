# Independent review: remaining authored landmarks (Riviera beach/sea vista, Metro sign gantry)

Independent read-only review. Base `fa16ebb`; change `work/agents/landmarks-remaining/fix.diff`; patched tree
`work/agents/lm-integrate/source/`. No Godot runs, builds or network; the recorded lab logs and captures were inspected rather than re-executed.

## Scope

The diff touches exactly the claimed files (evidence doc, builder, Metro/Riviera landmark geometry, new shared
`landmark_geometry_checks.gd`, `test_lod_visibility.gd`, the two lab validators, Metro README, +uids); no road, collision, gate, grid, progress, AI or race-simulation file, content JSON or schema is touched.

## 1. Driving-space safety — OK

- Resolver (unchanged): `course_scenery_source.gd:1412-1429` refuses any left/right footprint intersecting a
  corridor box anywhere on the course and any overhead geometry under 6 m (`MIN_OVERHEAD_CLEARANCE_M`); the
  recipes resolve on all six courses. Builder: `sign_gantry` goes through `_check_bridge_clearance`
  (`course_landmark_builder.gd:254-281`), measuring each piece AABB over road edge + 2.5 m verge within
  `along_m/2 + spacing` of the anchor, refusing below 7.5 m; measured 7.944 m (`runs/metro-lab-source.log:9`);
  `is_finite(INF)` is false, so a non-spanning gantry is refused (the resolver also requires it to span).
- Vertex level (new, real): `corridor_report()` tests every merged-mesh vertex against every 2 m frame's
  corridor box; its near-sample reach (vertex AABB half-diagonal + half width + margin + half length)
  upper-bounds any sample that could contain a vertex, so the sweep is complete. Side landmarks fail on any
  inside vertex at any height (`inside == 0`); the gantry requires `inside > 0` and every vertex over a box
  >= 7.5 m above that sample's road (lowest 7.946 m) — it cannot pass vacuously. Logs agree
  (`runs/riviera-lab-source.log:6-7`: beach min plan margin 5.0 m, sea 23.595 m). Static cross-checks: beach
  near edge 16 m vs corridor half 16/2+3 = 11 m; gantry posts at 13.5 m (footing inner edge 12.6 m) vs the
  anchor's corridor half 11.746 m — consistent. The -8 m sea is covered by the same plan-view check (vertices
  count at any height), plus the "sea below nearby road" check (-7.574 < -5) as belt and braces.

## 2. `_fit_side_footprint` — OK, digest-neutral for existing landmarks

One caller only (`course_landmark_builder.gd:153`); the Alpine path keeps its unchanged inline copy (`:169`).
For `bounds.end.y > 0` the new ternary is algebraically identical to the old `minf(1.0, height / bounds.end.y)`
(both give `height/end.y` when `end.y > height`, else 1.0). The only behaviour change is `end.y <= 0`, where the
old code scaled by zero or a negative (flip) — a real latent bug the sea vista would have hit; scale 1.0 is
correct below the datum. Empirically, `runs/digests-base.txt` vs `runs/digests-source.txt` show identical hashes,
triangles, scales and positions for all 20 pre-existing landmarks; the three new ones build at scale (1,1,1).

## 3. LOD/cull — the never-culled sea claim holds

The repo's convention is AABB-centre distance (`course_scene_instance.gd:23`, J12 evidence
`docs/evidence/lod-visibility-20261206.md`) and each landmark is one merged `MeshInstance3D`
(`mesh_instances: 1`), so the lab's `farthest_view()` measures what Godot measures. Margins match `lod_bands()`
(`course_scene_instance.gd:343-369`, 5% hysteresis): beach 2400+120, sea 6000+300, gantry 1500+75. Hysteresis math
is right: a drawn node hides beyond end+margin, a hidden one returns only below end-margin, so
`shown_within = 2*end - hidden_beyond` = 5700 (sea) / 2280 (beach); farthest AABB-centre distances 1347.7 m and
1170.7 m leave huge slack, and the check sweeps every road frame — stronger than the evidence claims. Even a
nearest-point-of-AABB reading would not change it. The gantry gets `cull_applied` but no `farthest_view` check;
its AABB centre sits on the road, so a hide at 1575 m subtends under a degree — no visible pop.

## 4. Determinism and test strength — OK

No randomness or time dependence in the new geometry (only `sin/cos` of constants). `geometry_digest()` matches
between the RaceWorld build and a detached rebuild for all three (`runs/riviera-lab-source.log:8-9`; metro digest
identical in both Metro logs). The LOD test genuinely fails on base: `runs/lod-test-base-fa16ebb.log` shows
exactly the three claimed failures (Riviera 3-of-5, Metro 3-of-4, "23 authored, 20 built") and passes 1045/0 on
the change. The per-course `built_ids == authored.keys()` order check plus the authored>0 guard cannot pass
vacuously; the narrowed-`across_m` check pins the exact refusal string, exercising the refusal path without
breaking the valid course. The one RaceWorld six-course failure is identical on both trees (`missing_selection`
negative control, pre-existing).

## 5. Design choices vs schema and GAME_DESIGN — consistent, one convention note

The schema pins only ranges (`schemas/course/README.md:16-17`); per-kind conventions already differ (portal and
suspension towers read `height_m` ground-to-crown). Sea_vista `height_m=1` as max Y above the road datum matches the
builder's fit rule for side landmarks; gantry `height_m=4` as structure above the clearance plane matches the
suspension bridge's local-Y=0-at-clearance-plane convention (`metro_landmark_geometry.gd:114`). `lateral_offset_m`
as near-edge offset is exactly the resolver's rule (`course_scenery_source.gd:1400-1405`). GAME_DESIGN supports the
content (lines 133, 137) and the occlusion/visual-only points (lines 148, 41, 150) hold; the per-kind `height_m`
conventions live only in the evidence, not the schema README.

## 6. Evidence accuracy — matches what I could check

Doc numbers match the recorded logs exactly (clearances, margins, cull bands, digest hashes, recipe/resolution
hashes `f515c45b...4d4a` / `7844dabf...b881`, run counts 25/53, 42/59, 1030/3 vs 1045/0, 272/1 both trees; the
timing quote is marked a single sample). Captures support the descriptions: `beach_side.png` shows promenade,
sand, umbrellas, cabanas, lifeguard hut and water behind; `sea_side.png` (source) shows water meeting the grass
edge with islets and breakwater where `base/sea_side.png` shows only the sky-coloured ground band;
`gantry_near.png`/`gantry_under.png` show legible panels, posts behind the barriers, shadow across the road. The
stated limits (44 m grey-teal strip from the section 14 bend, rectangular sea ends, beach hidden from far) are
honest. One inconsistency in the runs, not the doc: the two Metro lab logs differ only in the diagnostic
`vertices_over_corridor` (2030 vs 1360 with 1696 vertices), which the current helper cannot produce (bounded by
the vertex count) — at least one run used an earlier helper iteration. All checked values agree and both runs
pass: log noise, not an evidence problem.

## 7. Brands and text — clean

The gantry panels carry only an up arrow, a chequered flag and an up-right arrow built from primitives; no
lettering, logos or place names in the new geometry or captures; the course names are the existing fictional ones.

## Minor findings

- `runs/metro-lab-source.log:9` vs `runs/validate_metro_landmarks_lab-source.log:9`: contradictory
  `vertices_over_corridor` diagnostics (2030 vs 1360 with 1696 vertices) from two runs on the same tree (section 6);
  log hygiene only, the evidence doc does not cite the number.
- The Metro lab has no `farthest_view` check for the gantry, unlike the Riviera landmarks; harmless today
  (section 3) but asymmetric.
- `pose_bounds()` in `landmark_geometry_checks.gd` drops the group scale, so a squashed landmark's footprint check
  compares shrunken vertices against the authored footprint — slightly weaker than it looks. All three new
  landmarks build at scale (1,1,1), so it is exact here; latent for future squashed landmarks.

## Important findings

None. No vertex of the three landmarks can enter the road corridor or the gantry clearance envelope (checked at
resolver, builder and per-vertex level over all frames); no existing landmark digest changed (proven analytically
and by the recorded digest files); the sea and beach cannot pop at racing distances under the repo's AABB-centre
convention with large slack; the new checks are deterministic and demonstrably able to fail; the design choices
match the schema and GAME_DESIGN; the evidence matches the recorded logs and captures.

Verdict: Approve — no important findings; three minor notes, none blocking.
