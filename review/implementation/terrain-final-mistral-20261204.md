# Bounded read-only recheck: terrain-final.patch on e28932f

**Reviewer model:** Mistral Vibe (Mistral AI CLI agent) — this session. Read-only throughout: no files created/changed/deleted, no tests or imports run, no git state modified (only `git apply --check`, `git rev-parse`/`hash-object`/`show` reads), no network, no /tmp or /var/folders access.

**Artifact:** `work/agents/resume-terrain-verify/evidence/terrain-final.patch` — SHA-256 recomputed as `12354ef89d35f88a267c72f8830dc9718df899599a09dd4b6ce879cc1ecccd58`, matches the stated hash. 1218 lines, 14 files (4 modified, 10 new).

## 1. Artifact and base integrity

- Repo HEAD is `e28932fb86796d6f5ab42f70de34d7debfe043e1` ("Prepare surface sampling and scrape synthesis"); the four touched tracked files are clean at e28932f in the main checkout.
- `git apply --check` of the patch against e28932f: **passes, rc=0**, all 14 files.
- `work/agents/resume-terrain-verify/source` is byte-identical to e28932f+patch: all four pre-image blob hashes equal the patch's left-side index hashes (`d93b11e…`, `2d2f22a…`, `56877e6…`, `3288bd6…` = `git rev-parse e28932f:<path>`), and all 14 post-image `git hash-object` values match the patch's right-side index prefixes (`f3d9e44…`, `e6d4f2c…`, `4ec79dd…`, `a04b02f…`, `46aa267…`, `984dc94…`, `55211a8…`, `4aec611…`, `0d352bc…`, `28999e9…`, `43e93a9…`, `6a18196…`, `8114a5d…`, `166a56d…`).
- The two sampler files (`cosmetic_surface_sampler.gd`, `jolt_cosmetic_surface_sampler.gd`) are **unchanged from e28932f** in the source tree (hashes equal the base blobs), as the patch intends.

## 2. Review of the coordinator's fixes to the earlier Mistral review of patch 250423f5

Earlier review: `work/agents/resume-terrain-review-mistral/output.log` (model `mistral-large-4-0-3`), artifact SHA-256 `250423f5…ceb1c7` (`evidence/terrain.patch`). Its key findings and their disposition in the final patch:

### 2a. "Focused stage used DEFAULT physics instead of Jolt" (earlier finding 1) — FIXED, verified in code and logs

- Old patch staged `../cosmetic_damage_visual_lab/lab_project.godot` (old `terrain.patch` line 939), which sets only `common/physics_ticks_per_second=60` — no `3d/physics_engine`. That lab project file still has no engine setting today (confirmed in `source/tools/cosmetic_damage_visual_lab/lab_project.godot`).
- New dedicated template `tools/cosmetic_terrain_lab/project.godot.template:9` sets `3d/physics_engine="Jolt Physics"` (matching the real `project.godot:31`).
- New runner `tools/cosmetic_terrain_lab/run_terrain_lab.sh:29` stages that template as `$stage/project.godot` instead of the visual lab's file.
- New runtime assertion `tools/cosmetic_terrain_lab/cosmetic_terrain_lab_checks.gd:16`: `_check(ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics", …)` is the first check in `run_all()`.
- Evidence: `evidence/backend-before/run.AirAyL` (old template + new assertion) logged `ERROR: TERRAIN CHECK FAILED: terrain lab explicitly selects Jolt Physics`, summary `{"cases":13,"checks":43,"checks_failed":1,"pass":false}` — the assertion demonstrably detects the old DEFAULT-physics stage. `evidence/backend-jolt/run.pzlu8z` (dedicated template) staged `project.godot` containing `3d/physics_engine="Jolt Physics"` and passed the assertion, 13/43 pass. `evidence/final-jolt/run.6MLIeJ` staged the same Jolt template, terrain.log line 3 is `TERRAIN_CHECK_PASS terrain lab explicitly selects Jolt Physics`, summary `{"cases":14,"checks":45,"checks_failed":0,"pass":true}`, engine header `Godot Engine v4.7.2.stable.official.ed1daf0bf` matching `tools/toolchain/pin/engine.txt` `version_string`. `logs/engine-errors.txt` is 0 bytes (no SCRIPT ERROR/Parse Error/ERROR/FATAL).
- The earlier finding was real for 250423f5: `evidence/real-terrain/run.js2MfK` (old patch) shows 13/42 pass on the unpinned stage.

### 2b. Inverted landing coverage (earlier finding 5) — ADDED, passed

- New `_case_inverted_first_landing()` at `cosmetic_terrain_lab_checks.gd:105`: spawns debris, sets `Basis.from_euler(Vector3(PI, 0, 0))` (line 118), runs 120 ticks, checks grounded + finite basis aligned to UP > 0.999.
- final-jolt log lines 16-17: `TERRAIN_CHECK_PASS inverted fragment reaches static support`, `… aligns to support without a non-finite basis`. 14 cases total (13 old + this one); 45 checks executed, 0 failed — matches the coordinator's "14-case 45-check" claim exactly.

### 2c. Lab rerun — CONFIRMED

- `evidence/final-jolt.log`: `COSMETIC_TERRAIN_ACCEPTANCE_PASS run_dir=…/final-jolt/run.6MLIeJ`. Summary `{"cases":14,"checks":45,"checks_failed":0,"pass":true}`; 45 `TERRAIN_CHECK_PASS` lines, 0 `TERRAIN CHECK FAILED`; `FIRST_LANDING_MEASUREMENT {"first_hit_tick":40,"lowest_corner_gap_m":0.000000141561031341553}` with the gap check passing.
- Pin control: old runner accepted a fake engine (`terrain-pin-test.I2P5HC/runner.log` ends in ACCEPTANCE_PASS → `pin-regression-before.log` FAIL); new runner rejects it (`pin-control.log` and `terrain-pin-test.ocZnx3/runner.log`: `engine version mismatch: expected 4.7.2.stable.official.ed1daf0bf, got 4.0.0.stable.official.fake` → `pin-regression-after.log` TERRAIN_RUNNER_PIN_TEST_PASS). `test_runner_pin.sh` automates this control.
- Supporting labs: `cosmetic_damage_visual_lab.log` COSMETIC_VISUAL_ACCEPTANCE_PASS, `sliding_sparks_lab.log` SLIDING_SPARKS_ACCEPTANCE_PASS (their runners gained only the sampler `cp` lines: `run_validation.sh:85` and `:62`). `race-world.log`: 8/8 RACE_WORLD_TERRAIN_CHECK_PASS, `{"checks":8,"checks_failed":0,"pass":true}` on engine 4.7.2.stable.official.ed1daf0bf.

## 3. Earlier finding "spark pool advance occurs inside loop" — checked against actual indentation: NOT SUPPORTED

- Final source `src/presentation/cosmetic_damage_controller.gd`: `advance_physics_visuals` at line 434; loop header `\tfor index in range(_debris.size() - 1, -1, -1):` at **line 442 (one tab)**; loop body lines 443-453 at **two tabs** (`\t\t_advance_terrain_record(record, step)` line 452, `\t\t_apply_debris_alpha(record)` line 453); **`_update_sliding_sparks(step)` at line 454 with a single tab — function scope, after the loop**. Verified with `sed -n '434,456l'`.
- Same in the legacy path: `advance_visuals` line 555, loop 564, `_update_sliding_sparks(delta_seconds)` line 595 at one tab — outside the loop.
- Same in the base and the old patch: e28932f `advance_visuals` line 438 `\t_update_sliding_sparks(delta_seconds)` (one tab, loop at 407); old `terrain.patch` line 104 `+\t_update_sliding_sparks(step)` (one tab; loop body at two tabs).
- Conclusion: in base, old patch, and final patch alike, the shared spark pool advances **exactly once per advance call** with the full step — not N×step inside the per-debris loop. The earlier review's "inside the loop (controller:454)" was a misread of the tab depth; there is no defect to fix and none was introduced.

## 4. Ray-only and world-horizontal spark limitations (disclosed, distinct from passed behavior)

- **Ray-only sampler:** `src/presentation/jolt_cosmetic_surface_sampler.gd:75-81` — a single `PhysicsRayQueryParameters3D.create(...)` + `direct_space_state.intersect_ray(query)`, `hit_from_inside = false` (line 78). Controller fires at most one bounded segment per piece per tick: `cosmetic_damage_controller.gd:473-475` (`from` = origin − up·(rest_offset − 0.1), `to` = predicted − up·(rest_offset + 0.05), `sample_segment(from, to, velocity)` at 475). Limitations: no shape cast; a surface behind a first hit or thinner than the swept gap is not found (also stated in `evidence/integration-draft.md`: "The ray-only sampler still cannot find a static surface behind a rejected hit"). Budget/refusals: physics-frame refusal 53-54, segment length 63-66, shared budget `query_budget_exhausted` 73-74, payload/collider validation 84-105, `unsupported_normal` when `normal.y < 0.35` (line 116), animatable/non-static as no-hit refusals 97-100. These bounds are what the 45 passed checks exercised — the passes are valid **within the ray model**, not proof of shape-cast-level coverage.
- **World-horizontal sparks:** `cosmetic_damage_controller.gd:1037` `var slide := Vector3(record.velocity.x, 0.0, record.velocity.z)` — slide speed/direction discard world-Y in both flat and terrain mode; on banked/steep support the downhill component is misrepresented (cosmetic only). In terrain mode the spark **origin** is the last accepted support point (`last_ground_position + support_normal * 0.02`, line 1042) — a recorded hit point, not a new query. Eligibility (`_spark_source_eligible`, lines 1056-1075) requires grounded + fresh valid visibility sample (`_visibility_frame_current`, `visibility_input == "valid"`, `visible_in_any_view`) + XZ speed ≥ `SLIDE_MIN_SPEED_M_S`. So passed spark behavior = "sparks spawn only from grounded, freshly-visible pieces at the last support point with world-horizontal slide"; correct slope-following spark direction is **not** a passed behavior.

## 5. Remaining supported blockers / open items (with exact lines)

None are failing checks; all are evidence-scope limitations, each supported by a specific line:

1. **No organic-impact terrain evidence.** `tools/cosmetic_terrain_lab/validate_race_world_terrain.gd:59-60` uses a synthetic injected event (label "synthetic injected committed cosmetic event…"); the README (lines 71-75) states it "is not part of the minimal terrain runner's stage" and is a manual full-source run. `evidence/race-world.log` (8/8) proves wiring + fixed-tick sampling against the baked static road, not an organically published Jolt contact.
2. **No worst-case frame-cost measurement** with 24 pieces / six courses / animated scenery — README line 66. No render/audio/four-view acceptance.
3. **Runner engine pin is version-string only** — `run_terrain_lab.sh:13-21` compares `GODOT_BIN --version` to `version_string` in `tools/toolchain/pin/engine.txt`; README lines 38-40 disclose it does not verify the publisher digest (that is `tools/toolchain/verify.sh`'s job). Proven controls: fake engine rejected (`test_runner_pin.sh`, pin-control/pin-regression-after).
4. **Ray-only** and **world-horizontal spark** limitations as in section 4 (sampler 75-81; controller 1037, 1042, 1056-1075).
5. **`min_support_normal_y = 0.35`** (sampler:116) admits slopes up to ~69.5° as "ground" — tuning limitation, conservative beyond that (freeze).
6. **`has_ground_sample` still write-only** — declared `cosmetic_damage_controller.gd:72`, set at :539, never read.
7. **Sampler API quirks persist** (base file, patch depends on it): `configure()` signals success via `make_no_hit("configured", …)` (sampler:36); physics-frame refusal at sampler:53-54 is unconditional, making `require_physics_frame` (sampler:18) a formality.
8. **Legacy labs still run on the DEFAULT engine** — their `lab_project.godot` files set no `physics_engine`; they needed only the sampler `cp` lines because they make no physics queries. The Jolt pin applies to the terrain lab and the real project, not those two visual-only labs.
9. **Test-strength notes persist**: three-way OR assertion at `cosmetic_terrain_lab_checks.gd:402`; the bank-friction "independent model" transcribes the controller's own constants (`pow(0.28, 1.0/60.0)`, line 208); tests poke `controller._debris[0]` (lines 84, 117).

## 6. Verdict

**PASS for the dev-only, opt-in scope — accept.** The final patch is exactly e28932f + `terrain-final.patch` (SHA-256 verified), the earlier DEFAULT-physics lab-stage finding is fixed by the dedicated Jolt template (`project.godot.template:9`), staging (`run_terrain_lab.sh:29`), and a runtime assertion (`checks.gd:16`) whose failure mode on the old stage is demonstrated (`backend-before` log), the lab was rerun at 14 cases / 45 checks / 0 failures under engine 4.7.2.stable.official.ed1daf0bf with inverted-landing coverage passing (`final-jolt`), pin rejection of a fake engine is proven, and the legacy flat/visual/sparks paths remain green. The earlier "spark pool advance inside the loop" finding is **not confirmed by actual indentation**: `_update_sliding_sparks(step)` sits at function scope, one tab, after the loop (controller:454; loop 442-453), so the pool advances once per tick. Remaining supported blockers are scope limitations only (items 1-9 above): do not cite the lab as proof of organic Jolt-contact landings, worst-case performance, digest-level engine verification, shape-cast coverage, or slope-accurate spark direction. No code or git changes were made.

**What was not independently run by me:** no engine execution, no lab/test/CI run, no import, no `git apply` (only `--check`), no digest verification of the engine binary, and the evidence logs (`final-jolt`, `backend-jolt`, `backend-before`, `real-terrain`, pin-test dirs, `race-world.log`, visual/sparks lab logs) were read as artifacts, not regenerated; byte-identity of `source/` to base+patch was established via hash comparison, not by applying the patch to a scratch copy.
