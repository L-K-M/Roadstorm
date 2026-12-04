Coordinator-recorded invocation: OpenCode `opencode/seaglass-alpha-free`.

# Scoped recheck: corrected Roadstorm cosmetic-envelope candidate

## Route and model
- **Route:** opencode CLI (this assistant; no subagents, no Git mutation, no HOME override, no writes outside the assigned directory).
- **Model:** not disclosed. The platform keeps which underlying model is used confidential; only the route above is stated.

## Candidate verified
- Frozen patch: `work/agents/resume-envelope-bound-fix/cosmetic-envelope-combined.patch`
- **SHA-256 (recomputed, match):** `b3fa2422bcc4d71891d58231a3b0c872bb29c6c3ed1e77b770ee0cdb245a724f`
- Base: `516ff655f563b1bc3996f08467b58bf32f838d70` (`516ff65`).
- `shasum -a 256 -c SHA256SUMS` (in `work/agents/resume-envelope-bound-fix/`): all entries OK.
- Candidate `source/`, `REPORT.md`, `evidence/`, `verify/`, `baseline/` read; frozen candidate not modified; no shared writes; scratch + outputs only in `work/agents/resume-envelope-final-review-seaglass/`.
- Source report's own claims (failure-before `run.PXo75y` checks=168 failed=9; `run.tGKIlY` checks=185 failed=2; final `run.Wjr6ce` 185+117; CI `all=pass`; race/impact passes) were read but **not independently regenerated**.

## Actual completed checks (independently run; bounded `timeout -k 5 240`, isolated scratch source + `TMPDIR`/`XDG_*` + run root inside assigned dir; Godot `4.7.2.stable.official.ed1daf0bf`)
1. `shasum -a 256` SHA match + `SHA256SUMS` verify.
2. Isolated scratch `src-patched` (candidate source, excluding `work/.godot/__pycache__`, + `--import`) and `src-baseline` (`git archive 516ff65` + copied new harness). **No shared edits.**
3. **My own focused GDScript recheck** (`scratch/src-patched/recheck.gd`, `godot --headless --script`, `timeout`, isolated cache). Result `RESULT failures=0`. See findings below.
4. **Candidate `tools/cosmetic_envelope_lab/run_validation.sh`** (non-baseline) on isolated patched scratch, bounded, isolated TMPDIR/XDG + `ROADSTORM_COSMETIC_ENVELOPE_RUN_ROOT` inside assigned scratch:
   - `COSMETIC_ENVELOPE_SYNTHETIC_EVENT_API_MATCHES 0`
   - `COSMETIC_ENVELOPE_VALIDATION_PASS checks=185 e2e_checks=117 modes=3`
   - `COSMETIC_ENVELOPE_TRACE_IDENTICAL 1484564cdd289f66af815b76ac5f7cbc08d374c6598567f95943406b3571d741`
   - `COSMETIC_ENVELOPE_RUN_PASS stage_cleanup=pass`; **EXIT=0**
   - Re-read `checks.json/enabled.json/disabled.json`: 8 cases incl. `malformed_bounds_fail_closed`(41,pass), `default_exact_before_envelope`(17,pass); checks=185 failed=0; enabled=117/0; disabled=88/0; per-mode `trace_sha256` identical enabled vs disabled (exact_front `1484564c...`, rear `cfee9351...`, underbody `710a8dd5...`).
5. **`--baseline` runner operation** (bounded, isolated TMPDIR/XDG, run root inside assigned scratch):
   - **(A) `--baseline` on a PATCHED checkout:** `COSMETIC_ENVELOPE_SYNTHETIC_EVENT_API_MATCHES 0`, `baseline unexpectedly passed`, **EXIT=1**.
   - **(B) `--baseline` on UNPATCHED baseline + copied `tools/cosmetic_envelope_lab/` harness:** `command failed rc=1 ... baseline-e2e.log` (printed by `run_godot`, non-fatal under `set +e`), `COSMETIC_ENVELOPE_BASELINE_FAILURE_PROVEN checks_failed=1 assertion=committed exact_front event detaches only the front bumper and creates one fragment`, `COSMETIC_ENVELOPE_BASELINE_PASS baseline_rc=1 stage_cleanup=pending`, `COSMETIC_ENVELOPE_BASELINE_PASS ... stage_cleanup=pass main_cache_unchanged=absent`, **EXIT=0**.

## Earlier scratch probe errors and successful rerun
My first standalone `recheck.gd` attempts in `scratch/src-patched` failed at parse time (not candidate defects); after corrections a clean run produced `failures=0`:
- `Standalone lambdas cannot be accessed` (local `func` inside `_initialize`) -> moved `_check` to a member.
- `Cannot infer type` / `"X" is a constant but does not contain a type` on `Reducer`-const preloads + `:=`; `Array[Reducer.PartRegion]` element-type errors; `Array` vs `Array[CosmeticDamageState.PartRegion]`, `Trying to assign Array to Array[PartRegion]` -> use global `CosmeticDamageState.PartRegion`, `Array[...]`, `.assign()`.
- Wrong preload paths `res://src/cosmetic_damage_state.gd` / `res://src/impact_event.gd` -> actual `res://src/presentation/cosmetic_damage_state.gd` / `res://src/simulation/impact_event.gd`.
- Duplicate `point` name in scope -> `tt_point`.
- `godot --headless --import` then `--script` for class registration.
Earlier `clampf`/NaN semantics confirmed in my original review on this engine build.

## Fix findings (verified on corrected patch `b3fa2422...`, Godot 4.7.2 + candidate verbatim)
### Fix 1 — malformed bounds fail closed (my original reproduced issue: resolved)
- `PartRegion.distance_to_point` (source `src/presentation/cosmetic_damage_state.gd`, patch hunk @@ -155,25 +163,46 @@): returns `INF` unless `_finite_vector(point)` AND `_finite_vector(local_min)` AND `_finite_vector(local_max)` AND no per-axis `local_min > local_max`, **before** `clampf`; `contains_point` therefore `false`. `clampf`'s silent-NaN-ignore no longer applies.
- Independently reproduced **fixed**: standalone `NaN` `local_min` (was `distance=0.0 contains=true`, baseline `false`) now nonfinite + refuse; `+INF local_max` (was `true` baseline AND original candidate) now refuse; `+INF/-INF` `local_min`/`local_max`; `NaN`/`±INF` point; inverted x/y/z; **late mutation `red._cars["car"].regions[0].local_min = NAN` after successful `configure_car`, `consume(valid)` now NOT accepted + front intact**; valid degenerate box `local_min==local_max` keeps distance 0 + exact + 0.05 boundary + 0.050001 just-outside.
- Candidate `_case_malformed_bounds_fail_closed` (new; `PatchRegion.validate` reasons `nonfinite local bounds`/`inverted local bounds` retained; `configure_car` still rejects). Independently re-ran `run_validation.sh`: passes. **No finding.**
### Fix 2 — exact containment precedes envelope-only; ordered per tier (my original reproduced issue: resolved)
- `_select_part` (patch hunk @@ -693,6 +722,12 @@): **two ordered scans.** Pass 1: first `allowed_regions`-eligible region with `contains_point(point)` exact (max=0). Pass 2 (only if no exact): first eligible region with `contains_point(point, MAX_CONTACT_TO_PART_DISTANCE_M=0.05)`. Else `-1` -> `NO_PART_AT_CONTACT`. Configured array order preserved **within each tier**; **eligible exact (even later) beats envelope-only (even earlier)**. `allowed_regions` still gates both tiers.
- **My original repro fixed:** default regions wing-first, **REAR contact inside rear box AND 4cm below wing `local_min.y`** (`Vector3(0,0.31,1.5)`, region REAR): original single-tier candidate `wing=detached rear=intact`; **corrected `accepted=true wing=0 rear=2 front=0` (rear detached, wing intact)**; baseline `rear=detached wing=intact`.
- **exact/exact overlap both orders** -> first-in-configured-order wins. **tolerance/tolerance overlap both orders** (no exact; both within `0.05`, e.g. ±0.04) -> first-in-configured-order wins. **later-exact vs earlier-envelope-only** -> exact wins. Candidate `_case_default_exact_before_envelope` asserts same + `not wing.contains_point(rear_point)` + `wing.contains_point(...,0.05)` + `rear.contains_point(rear_point)`. Independently re-ran. **No finding.**
### exact-before-tolerance ordering notes
- exact tier uses `distance==0.0` inclusive (no epsilon); tolerance tier uses `distance <= 0.05 + DISTANCE_COMPARISON_EPSILON_M(1e-7)`. A region counted "exact" in pass 1 is also within tolerance in pass 2, but pass 1 returns first. Within a tier, stable array order. Deterministic; no NaN-driven reordering (malformed -> INF -> not in either tier).
- `MAX_CONTACT_TO_PART_DISTANCE_M=0.05` and `DISTANCE_COMPARISON_EPSILON_M=1e-7` unchanged; `contains_point` signature/epsilon unchanged; `PartRegion.validate` unchanged; `_apply_accepted`, `consume`, duplicate/contact/cooldown, effects, `EFFECT_COOLDOWN_TICKS=30`, `_clone_regions`, `ImpactEvent`, controller unchanged. **Side/rear/underbody region eligibility unchanged; no new region; no fallback.**

## Regressions assessed
- Strict-inside parity vs baseline (independently rechecked logic; original review's 20k fuzz on the original candidate; corrected patch only tightens `distance_to_point` + adds second pass; strict controls `inclusive_min/max`, `not contains_point(to_local)`, `wrong_point`, `not front...`, inside/0.05/0.050001, degenerate retained).
- Normal `_case_inside_boundary_just_outside`, `_case_region_eligibility_and_no_fallback`, `_case_priority_overlap_and_exact_tie`, `_case_nonfinite_input_atomic`, starter-asset, idempotence/cooldown all pass in independent `run_validation.sh` (185).
- Real-Jolt E2E unchanged + passes (117; 3 modes; enabled==disabled; no synthetic injection; scan 0).
- `narrowed=0` picture preserved: tolerance tier only adds matches where pass 1 found none; exact tier evaluated first cannot lose an exact match.
- Candidate's own evidence reports race-integration `150/18`, impact-feed `115/445/410`, canonical CI `all=pass`, trace `1484564c...`, `fd9a91bf...`, `9d88eded...`; **not re-run by me in this scoped recheck** (see auto-rejected run below + limitations).

## Auto-rejected integration run (not performed)
An additional command `tools/cosmetic_race_integration_lab/run_validation.sh` with `TMPDIR`/`XDG_*`/outputs under `../run` (outside the assigned scratch `work/agents/resume-envelope-final-review-seaglass/scratch`) was **automatically rejected by the harness for a path outside the permitted scratch**; no effect; **no race-integration re-run was performed**. Per instruction, no further commands were run. **Not asserting that check passed.**

## `--baseline` runner operation (explicit)
- `run_validation.sh --baseline` stages `$PROJECT` (`tar -C "$PROJECT"` ...) and runs E2E `--cosmetic-enabled=1`. It **does NOT construct a pristine baseline itself.**
- **Only works** if staged tree has **UNPATCHED** production `src/presentation/cosmetic_damage_state.gd` (no two-tier/envelope fix; original strict `_select_part`) **AND** the **NEW** `tools/cosmetic_envelope_lab/` harness present.
- **On patched checkout -> EXIT 1 `baseline unexpectedly passed`.** On unpatched+harness -> **EXIT 0** with proof; inner `command failed rc=1` line is informational under `set +e`.
- Requires pinned Godot `4.7.2.stable.official.ed1daf0bf`, `timeout`, `python3`, `project.godot`; private TMPDIR/XDG; `mktemp`; `trap` cleanup; `main_cache_unchanged`; `check_engine_log`.
- **Unchanged from original candidate** (my original finding); corrected patch did not alter baseline staging. **Honest control:** it asserts specific baseline failure + rear/underbody pass + no engine/leak errors; not a bug, but operator must stage correctly. Candidate REPORT's own baseline recipe is the `git archive` pristine + new harness path; my scenario B reproduces it.
- Honest test controls otherwise retained: `--baseline`, `COSMETIC_ENVELOPE_BASELINE_FAILURE_PROVEN`, deliberate race/impact failure controls, `expect_failure_probe`, `check_engine_log`, `unknown arg exit 2`, version pin, `release_inclusion=false`, `source_sha256`, **plus** new `malformed_bounds_fail_closed` + `default_exact_before_envelope`, and **failure-before evidence** (`run.PXo75y`, `run.tGKIlY`) for both fixes; negatives shifted to `-0.051/-0.050001`; nothing weakened to hide bugs.

## Remaining findings (not blockers for the two fixes)
- **LOW, unchanged:** `1e-7` inclusive-boundary tolerance not robust at large coordinate magnitudes (original review; production ~±2m).
- **LOW, inherent + still untested in patch:** 5cm Euclidean incl. corners creates side (LEFT/RIGHT) and **underbody ≤5cm** mappings among `allowed_regions`-eligible parts; original wing issue now handled by exact-first, but underbody/side expansion itself remains (region gating still applies; no new region; deterministic). No test pins underbody ≤5cm vs >5cm.
- **LOW, unchanged:** `_point_box_distance` (E2E measurement) uses `Vector3.length()` vs production `ImpactEvent.stable_norm`.
- **LOW, unchanged:** `--baseline` staging requirement above.
- **INFO:** 5cm remains provisional; see below.
- **No new important/correctness finding** introduced by the two fixes; no regression observed in independently run checks.

## Fixed-5cm calibration skepticism (still applies)
`MAX_CONTACT_TO_PART_DISTANCE_M=0.05`, `not release acceptance`, `release_inclusion=false`. Basis remains a single measured ~42.624mm Sparrow/Jolt gap + `+1e-7`. Not validated per-car/per-region, no gameplay/four-view/perf/export proof. Provisional.

## Limitations / not verified here
- Independently ran **focused `cosmetic_envelope_lab/run_validation.sh`** + my own recheck + `--baseline` A/B + SHA + patch-repro reads on **isolated scratch**. **Did NOT** re-run canonical CI, race-integration, impact-feed, visual, or export in this scoped recheck (one race-integration attempt auto-rejected for path outside scratch; nothing claimed). Candidate's own `evidence/` + REPORT verified by SHA/content only.
- Nonfinite finding now closed for standalone + late-mutated regions; no in-tree producer shown to poison stored `_cars`.
- No release readiness, no gameplay/four-view/performance/export/signing claims. No shared edits, no Git mutation, no subagent, no HOME/temp outside assigned dir.

## Verdict
**PASS (scoped).** Patch `b3fa2422bcc4d71891d58231a3b0c872bb29c6c3ed1e77b770ee0cdb245a724f` on base `516ff65`. Both issues I independently reproduced on the original candidate are **fixed and verified**: (1) `PartRegion.contains_point`/`distance_to_point` **fail closed** on nonfinite or inverted `local_min`/`local_max` (and nonfinite point/tolerance), including late mutation + standalone use; (2) `_select_part` is **deterministic two-tier**: eligible **exact containment first**, then **5cm envelope-only**, **configured order within each tier**, **no fallback**, region eligibility preserved; original rear-wing remap resolved. **No regressions** observed; my independent `run_validation.sh` passed `185 + 117`, trace `1484564c...`, `EXIT=0`. **`--baseline`** correctly proves baseline failure **only on unpatched production + new harness**; patched `--baseline` -> `baseline unexpectedly passed` `EXIT=1`. Remaining items are LOW hardening/doc + untested edges + `--baseline` operation, not correctness blockers. **Not fully verified:** full canonical CI / race-integration / impact-feed / release in this scoped run (candidate evidence + REPORT cited; one integration attempt auto-rejected); **5cm provisional, not accepted**.
**Not "changes required" for the scoped fixes; not "fully verified" for the whole candidate/release.**
