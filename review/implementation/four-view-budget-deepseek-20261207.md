# DeepSeek review, four-view RaceWorld budget (J53, 2026-12-07)

## Round 1


Reviewer: j53-review-ds. Change: `work/agents/four-view-budget/fix.diff` against
`0d73387`, applied at `work/agents/j53-verify/source/`. Read diff, evidence, and
the lab source; spot-checked every number against the worker's run data with
`python3 -I`. Did not run Godot.

## Item 1: shadow proxy (src/presentation/car_shadow_proxy.gd)

- Transforms: proxy is a child added with identity transform, so it inherits the
  visual's transform/rotation/scale and visibility (`car_shadow_proxy.gd:585-590`). Correct.
- LOD switch: `merged_mesh` builds a level at the union of source thresholds and
  per-surface level = largest edge <= threshold, which matches Godot's "last level
  reached" selection (`car_shadow_proxy.gd:642-652`). Empirically verified: base-vs-after
  per-tick shadow-triangle delta is symmetric (min/max -5280/+3840, <1% of ~470k), not a
  systematic bias, so the merge (and the 16/32-bit `_decode_indices` at :678-685) is
  functionally correct.
- Materials/cull: attach bails to null on non-opaque `BaseMaterial3D`, cull-mode
  disagreement, or `material_override` (`:567-577`); visual then keeps casting. Correct.
- Shadow-only casting: proxy `SHADOWS_ONLY`, visual `OFF` set only after a successful
  build (`:588-591`), so no frame can cast neither or double. Paint (`car_livery.gd:94`,
  duplicates the mesh pre-attach, geometry intact) and cosmetic damage
  (`race_world.gd:1087` guard) are handled. Teardown: proxy freed with the visual.
- Minor: no regression test pins the merge (triangle-count equality, index decode,
  cast-shadow flags); correctness rests on capture/pose comparisons, and "no human
  compared the captures". Minor: `_merged_by_key` static cache is process-global and
  never cleared (bounded to the few car models; undocumented lifetime).

## Item 2: budget definition

- TECHNICAL_DESIGN.md:181 sets 350k/250 (one view) and 900k/650 (four views); the
  trailing paragraph and BENCHMARKS.md:78 say shadow work/overdraw are "recorded
  separately". Reading 650/250 as main-pass draws is defensible and consistent; the
  evidence quotes both sources and freezes with-shadow draws as their own ceilings so
  nothing is unmeasured. The draw-cap exclusion rests on "recorded separately" (not on
  the word "visible", which only modifies triangles); the evidence's wording at
  "Which draws the caps count" is accurate. No finding.

## Item 3: ceilings and checks

- Ceilings = ceil(1.10 x max), verified for every course/metric (`budget_ceilings.json`),
  never above a design cap. `budget_ceilings_lowered.json` = halved ceilings, identical
  design caps, halved inventory (verified).
- Negative controls are real: lowered4 (windowed) = 12 checks, 8 violations, exit 1;
  inventory lowered = 19 checks, 5 failed (the 5 growth keys), exit 1 (logs confirm).
- Extended rows are headless-valid: inventory check builds all six RaceWorlds, 109 checks
  pass; check counts reconcile exactly (109=1+6*3+6*15; 72=6*12; 60=6*10).
- Unmeasured metrics refused: -1 (unpaired) and missing course/metric violate;
  renderer/panel-size mismatch violates (`race_world_budget_ceilings.gd:1787-1829`).
- Minor: inventory check leaks 25 ObjectDB instances at exit (harmless headless warning).

## Item 4: lab

- Measures the real `scenes/race.tscn` driven through `LocalRaceControls`/autopilot; reads
  `Viewport.get_render_info` per panel. Compatibility counting caveat (shadow draw calls
  under VISIBLE) is handled via paired shadow/shadowless frames and reads main draws from
  the shadowless frame (`race_world_budget_lab.gd:2317-2322`, `_sample` :2825-2846).
- Memory fix is correct: `_fold` (`:2785-2811`) keeps only worst samples + running arrays
  (~0.5 MB/lap) instead of ~17 KB/frame records; the residual 2.6 KB/tick is in
  `src/race` telemetry, not touched here. Correct.

## Item 5: evidence accuracy

- "Alpine worst frame 1,237 -> 949" = base/after `sum_draws_with_shadows` max (tick 3 vs
  1374), disclosed in the doc; verified against result JSONs.
- Main-pass maxima identical base/after (489/172054/133/47365), verified.
- Camera poses match (pair_compare `cameras_equal` 100% on all six courses).
- Shadow-triangle noise claim "within 5,600" matches measured max abs 5,280 (Stormpeak).
- Check counts (72/60/109), cosmetic trace SHA, and the "indicative / not reference
  hardware" framing all match the run data; renderer comparison and two-split figures are
  correctly labeled "not applied". No overclaim found.

## Verdict

No important findings remain. The shadow proxy is correct and visually neutral, the budget
definition matches the design text, the ceilings are real and fail on real negative
controls, the lab measures the claimed quantities, and the evidence is accurate. Remaining
findings are minor (missing proxy regression test; unbounded-lifetime static mesh cache;
harmless headless leak). APPROVE.
