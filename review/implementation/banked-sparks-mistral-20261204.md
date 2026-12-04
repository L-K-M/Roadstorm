All checks are complete. Here is the full review report.

---

# Independent review: Roadstorm banked-spark patch

## 1. Identity and integrity of the reviewed artifact

- Repo HEAD: `a7b555f665a3f43563ef3509a23ef6da9bd47d11` ("Merge remote-tracking branch 'origin/main'"); working tree has zero modified tracked files.
- `sha256sum work/agents/resume-banked-sparks/evidence/banked-sparks.patch` = `2246e6e0c143f04e8353cde0c39f1113b1ced19de450aeab0be1f47bb9209068` — matches the reviewed SHA exactly.
- `git apply --check` of the patch against the clean a7b555f tree: applies cleanly to exactly 4 files. The coordinator verify workspace (`work/agents/resume-banked-verify/evidence/apply.log`) shows the same 4 files patched.
- Candidate source `work/agents/resume-banked-verify/source` is byte-identical to `work/agents/resume-banked-sparks/source` in all 4 patched files, and a recursive diff against the a7b555f checkout shows differences in exactly those 4 files and nothing else:
  - `src/presentation/cosmetic_damage_controller.gd`
  - `src/presentation/sliding_spark_pool.gd`
  - `tools/cosmetic_terrain_lab/cosmetic_terrain_lab_checks.gd`
  - `tools/sliding_sparks_lab/sliding_sparks_lab_checks.gd`
- Engine used for evidence: `Godot Engine v4.7.2.stable.official.ed1daf0bf` (pinned build, per validator log).
- **Actual model of the patch author:** session records in `work/agents/resume-banked-sparks/events.jsonl` and `sessions/2026-12-04T23-21-15-091Z_*.jsonl` show a single `model_change` event to provider `stepfun`, `modelId: "step-5"`, and every message event (202/268 records) carries `"model":"step-5"`. So the work was produced by **StepFun Step 5 (`step-5` via the `stepfun` provider)**, not by any other model. This review was performed by **Mistral Vibe** (this CLI), read-only.

## 2. Area-by-area findings (line refs are in `work/agents/resume-banked-verify/source/...`)

### 2.1 Normal and tangent validation — sound
`src/presentation/sliding_spark_pool.gd`:
- Serial must be int >= 0 (283-285); origin finite Vector3 (286-288); direction finite Vector3 (289-291); speed finite and >= `SLIDE_MIN_SPEED_M_S` (311-316). All rejects `return null` and are skipped, never counted (264-266).
- Banked path (294-303): wrong-type/nonfinite normal rejected (296-297); `normalized()` then `length_squared() < 0.5` rejects zero/degenerate normals (298-300 — `Vector3.ZERO.normalized()` is ZERO in Godot 4, so the zero case is caught here; confirmed by the test); tangency enforced by `absf(direction.dot(support_normal)) > 0.00001` (301-302); residual normal component removed before normalize (303, 306-310).
- Flat path (304-305) keeps the exact historical X/Z flattening.
- Controller side (`cosmetic_damage_controller.gd`): `_spark_slide_velocity` (1090-1097) projects velocity onto the support plane and returns ZERO for invalid normals, so `_spark_source_eligible` (1084-1086) fails first and the terrain-branch guard at 1051-1054 is unreachable defense-in-depth — harmless. The normal supplied (1052-1058) is the accepted grounded hit normal, set only after validation in `_advance_terrain_record` (508-514, 535) — the "accepted support normal" claim holds. `slide / slide_speed` at 1048 cannot divide by zero: eligibility at 1037 uses the same pure function and requires speed >= 0.5.
- Coverage: `_case_banked_invalid_vectors_fail_safe` (sparks checks 648-679) — 16 checks: 4 invalid normals (zero/inf/nan/string) x 3 + non-tangent/zero/nonfinite directions x 3 + valid-survives-alongside-invalid. Before-fix run shows all 15 rejection checks failing (old code ignored the extra key and spawned 8 sparks), after-fix 0 fail.

### 2.2 Flat parity — proven, not just claimed
- Pool default `support_normal := Vector3.UP` (line 71); flat branch leaves it UP (293, 304-305). Spawn tangent `slide.cross(source.support_normal)` (351) with UP equals the old `Vector3(-slide.z, 0.0, slide.x)` bit-exactly (cross terms are exact float ops). Origin line 349 is unchanged.
- `_case_flat_support_normal_parity` (sparks checks 682-701) compares full pool snapshots over 40 fixed steps, omitted-normal vs explicit `Vector3.UP`: identical, and emits sparks. Passed after fix (2/2); it also passed before the fix, which is expected because the old code ignored the key — the parity test guards the new path, the before/after diff guards the old one.

### 2.3 Spawn origin and trajectory — coordinator note resolved
- Controller terrain origin: `record.last_ground_position + normal * 0.02` (1056-1057). Pool origin: `source.origin + Vector3(0, SPARK_ORIGIN_HEIGHT_M, 0) - slide * SPARK_BACK_OFFSET_M` (pool 349) — back offset now follows the bank tangent including its vertical component; lateral is `slide.cross(support_normal)` (351), which is in-plane (zero normal component); velocity (356) keeps the world-up kick.
- Clearance along the support normal: `(0.02*n + 0.02*UP - slide*0.1) . n = 0.02 + 0.02*(UP.n)` — for the tested 20-degree bank (n = (-0.342, 0.940, 0)) that is ~0.0388 m above the surface, so the spark does not start in the surface; the launch normal component is `up_speed * (UP.n) > 0` for any support with `UP.n > 0` (all road banks < 90 deg), so it does not move into the surface. The world-up `SPARK_ORIGIN_HEIGHT_M` offset and up-kick retained at pool 349/356 are therefore safe for the in-scope cases; this answers `COORDINATOR_NOTES.md` (back offset and lateral were moved to the bank frame; origin height/kick kept world-up, proven non-penetrating analytically and by tests at sparks checks 636, 640, 643).
- Tests: `_case_banked_support_plane_emission` (618-645) asserts exact origin, in-plane lateral, and full expected velocity at 1e-6 tolerance; terrain lab `_case_banked_spark_sliding` (terrain checks 217-258) asserts the source carries the grounded normal, full tangent direction with upward component, full projected speed, tangency, and emission on a real Jolt 20-degree bank.

### 2.4 Pool bounds — unchanged and enforced
Constants untouched (pool 50-63: `MAX_SPARKS_GLOBAL=128`, `MAX_SLIDING_SOURCES=4`, lifetime 0.35 s, per-source per-advance cap 8). Global cap skip-without-evict at 329-330; dedup by serial 267-269; ascending sort 271-273; truncation to 4 at 274-275; burst clamp 222-223; stale accumulator drop 226-229. Cap cases passed before and after (`caps_global_sparks_128` 6 checks, `max_four_sliding_sources_across_cameras` 5 checks).

### 2.5 Pause — semantics preserved
Controller gates at 1017-1018 and 1034-1035; pool gates `feed_sources` (200-201), `advance` (235-236), `_spawn_spark` (327-328); settings re-synced every advance (1016, 1024-1029). `pause_freezes_and_resumes` (10 checks) passed before and after; terrain pause checks passed too.

### 2.6 Source ordering — preserved
Controller sorts ascending by `source_serial` after all appends (1060-1062); pool re-sorts (271-273). Unchanged by the patch; determinism/ordering cases (`deterministic_no_physics_no_rng` 18 checks, etc.) pass.

### 2.7 Failure-before / fix-after evidence — matches REPORT.md exactly
- Before (final test files over preserved pre-fix stage, `evidence/before/final-regression-*.log`): terrain `{"cases":15,"checks":57,"checks_failed":5,"pass":false}` with exactly the five named failures ("carries the grounded support normal", "preserves the full slope-tangent direction", "retains the upward slope component", "full projected slope speed", "tangent to the support plane"); sparks `CHECKS_TOTAL=154 CHECKS_FAILED=18` (3 in `banked_support_plane_emission` + 15 in `banked_invalid_vectors_fail_safe`), runner `SLIDING_SPARKS_ACCEPTANCE_FAIL`, validator_rc=1.
- After: terrain `{"cases":15,"checks":57,"checks_failed":0,"pass":true}`, sparks `CHECKS_TOTAL=154 CHECKS_FAILED=0`, both runners `ACCEPTANCE_PASS` rc=0, all `engine-errors.txt` files 0 bytes, deliberate failure-probe correctly reports `pass:false`. Cosmetic-damage lab after: `CHECKS_TOTAL=120 CHECKS_FAILED=0`. `BANKED_SPARK_MEASUREMENT` after = normal (-0.342020153999329, 0.939692676067352, 0), velocity (6.47744750976562, 2.35759782791138, 0), `spark_serial_total: 2` — identical to REPORT.md's numbers.
- Coordinator reproduction in `work/agents/resume-banked-verify`: patch applied (apply.log), terrain summary `{"cases":15,"checks":57,"checks_failed":0,"pass":true}`, sparks `CHECKS_TOTAL=154 CHECKS_FAILED=0`, `COSMETIC_TERRAIN_ACCEPTANCE_PASS` and `SLIDING_SPARKS_ACCEPTANCE_PASS`. This matches the stated "57 terrain and 154 spark checks on exact patch".

## 3. Real bugs vs dev-only limitations

**Real bugs found: none.** The patch is minimal (4 files, ~40/41/50/84 changed lines), keeps flat mode bit-identical, validates all new inputs fail-safe, and does not touch physics, collision, RNG, caps, ordering, pause, or visibility.

Dev-only limitations / minor notes (none are defects in scope):
1. World-up `SPARK_ORIGIN_HEIGHT_M` offset and up-kick (pool 349, 356) are safe only for support planes with `UP.n > 0`. For ceiling-like support (`UP.n <= 0`, e.g. overhang) the 0.02 m offset/kick would point at/into the surface — pre-existing behavior, out of the task's road-bank scope, and unchanged by this patch.
2. The 1e-5 tangency threshold (pool 301) is absolute on the un-normalized direction; the only in-repo producer passes a normalized direction (controller 1048), so it is exact there. Over-strict only for hypothetical huge-magnitude external callers.
3. No explicit numeric "origin is above the surface along the normal" assertion was added (the coordinator asked for a banked normal/clearance check "if you change it"; the change was covered by the back-offset/lateral/kick checks at sparks checks 636-643 plus the terrain emission case). Clearance holds analytically for `UP.n > 0`; adding a direct clearance assertion would be nice-to-have coverage, not a fix.
4. Test coverage is one 20-degree Z bank with one velocity direction — disclosed in REPORT.md limits.
5. Headless structural/numerical evidence only: no render, audio, 4-player, performance, export, or release claims — correctly disclosed, not overstated.
6. Cosmetic nit: the sparks lab limitations list still contains the old "no road/terrain handling is claimed" string next to the new terrain line (checks file ~line 100); harmless wording, not a code issue.

## 4. Verdict

**PASS — no real bugs.** Patch `2246e6e0...9068` on `a7b555f` is correctly scoped, fail-safe at the pool boundary, bit-identical in default flat mode, preserves pool bounds/ordering/pause/visibility semantics, and its before-fix failure (57/5 terrain, 154/18 sparks) and after-fix pass (57/0, 154/0, plus 120/0 cosmetic-damage) are genuine and independently reproduced by the coordinator on the exact patch. The coordinator's spawn-origin/trajectory observation is resolved: back offset and lateral now live in the bank frame and the retained world-up height/kick provably does not penetrate supports with `UP.n > 0`. Remaining items above are disclosed dev-only limitations, not defects.

- Patch author's actual model: **step-5** (provider `stepfun`, per session `model_change` and all event records in `work/agents/resume-banked-sparks/`).
- This review was performed by **Mistral Vibe** (this CLI), strictly read-only: no files written or deleted, no tests run, no imports, no network, no git mutation, no /tmp or /var/folders access.
