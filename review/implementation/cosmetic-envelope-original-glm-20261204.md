# Original cosmetic envelope review

Route: OpenCode `zai-coding-plan/glm-5.3-flash`; candidate patch SHA-256 `6ae970ebee5596dae009fe13e42947340738c9f43c7cb2a045eb02ace314178f`. The reviewer examined retained evidence but did not run Godot.

Review complete. All claims verified against retained evidence; read-only throughout.

## Verification performed

- **Integrity**: patch SHA-256 matches `6ae970eb…78f`; patch is 1374 lines as reported. `baseline/` reducer blob == `git show 516ff65` blob (`fa7b78a…`). Full `diff -qr` of `verify/` (base+patch) vs `source/`: zero differences. `SHA256SUMS`: 45/45 OK. Shared checkout HEAD is still 516ff65, untouched.
- **5 cm boundary**: `contains_point` default path (`distance == 0.0`) preserves exact inclusive containment — `stable_norm` returns exactly 0.0 for zero input (impact_event.gd:399-406) and `clampf` is bit-exact inside the range. `DISTANCE_COMPARISON_EPSILON_M` (1e-7) is what makes exact-0.05-boundary points pass in f32 (e.g. `f32(-0.55) - f32(-0.5)` = 0.050000012); just-outside control 0.050001 passes with 10x margin.
- **Region/priority**: eligibility (`allows_region`) still gates before the envelope; scan order untouched; sole production call site is cosmetic_damage_state.gd:712, no other callers in `src/`.
- **Unrelated-part damage**: `REGIONS_BY_SLOT` (cosmetic_damage_controller.gd:21-33) means FRONT events can only ever select the front bumper; side negative control holds in real-Jolt evidence (side contact 0.39 m from front box → refused); underbody control has 0.6176 m margin; rear control 3.78 m.
- **Nonfinite/idempotency/cooldown**: NaN/±inf points → INF distance → refusal, atomic per digest; NaN/INF/negative tolerance → false; nonfinite configured bounds refused by pre-existing validation (baseline line 194-201). Replay coalescing, 29-tick suppression (detach still occurs), exact 30-tick emission, effects-toggle digest equality: all pass (checks.json 127/0).
- **Three starters**: comet/slidewinder/sparrow configure from real assets; gap accept, outside refuse, rear/wing intact (checks.json case present, pass).
- **Genuine real-Jolt fixture**: e2e static scan has zero synthetic-API matches (I re-ran the patterns myself); evidence shows witness collider == wall instance id, matching PathSegment (fraction 0.742), ledger payload match, committed tick identity 102/103.
- **Enabled/disabled**: 117/117 checks pass, per-mode traces identical, SHA `1484564c…` matches REPORT.
- **Baseline proof**: run.vRa42K exit 1, sole failure is the exact expected string, rear/underbody pass.
- **Altered old controls**: flips are necessary consequences (old 1 mm-outside controls would fail under any envelope); impact-feed `front_lowered` correctly flips refusal→detach, `side_right` refusal retained and strengthened, unrelated-intact check generalized; `wrong_point` control still refuses (0.175 m from box). Runner rename consistent; no leftover `mapping_gap` references.
- **Compatibility + CI**: visual lab, integration (150/18, traces identical `fd9a91bf…`), impact-feed 115/445/410 pass with race trace `9d88eded…` identical; failure controls return 1; final CI report `all-20261204T184648Z-NcRmHY` all-pass; the two failed/unusable earlier CI runs are retained and disclosed.

## Findings (all minor, none important)

1. **Envelope cross-capture is data-dependent and unguarded** — a point within 5 cm of two eligible boxes is decided by array order (wing sorts first, controller.gd:813-817). A REAR contact near the wing box would now detach the wing where old code refused. Current manifests keep boxes ≥ 0.255 m apart (slidewinder wing z-max 1.87 vs rear z-min 2.125), so nothing changes today, but no schema/validator enforces the ≥5 cm separation invariant for future car manifests. REPORT.md:139 discloses corner expansion, not this adjacency invariant.
2. **Untested priority combination** — no control for "point exactly inside a later box while envelope-only match on an earlier box" (`_case_priority_overlap_and_exact_tie` uses identical-position and exact-tie boxes only). Unreachable with current data; ties into finding 1.
3. **"Reproduces" is approximate** — `RECORDED_LOCAL.y` constant 0.174883 (e2e line 13) vs measured 0.17487645: 6.6e-6 drift absorbed by the 1e-5 tolerance (line 333). REPORT quotes measured values, so reporting is accurate; the check label slightly overstates exactness.
4. **CI report `source-sha` label** — `all-…NcRmHY.txt` prints `source-sha 516ff65…` but `source/` has no `.git`; the sha reflects the shared checkout HEAD, not a hash of the archive. My own `diff -qr` and SHA256SUMS independently establish archive provenance; do not cite the CI report's source-sha line alone as proof.
5. **Epsilon scope** — 1e-7 is adequate for current box magnitudes (|coords| ≤ ~0.82 m); a hand-constructed exact-gap point against boxes with coordinates above roughly 2-4 m could accumulate first-rounding error exceeding 1e-7 and be rejected. Not reachable with shipped assets and not applicable to physics-derived contact points.

## Limits

I did not execute Godot, the labs, or CI; engine-run results are attested by retained logs/JSONs and hashes, verified for internal consistency only. The 5 cm threshold remains provisional calibration per REPORT.md:5,138 — nothing here constitutes release approval.
