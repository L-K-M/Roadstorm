Coordinator attribution: invoked Vibe with `--model zai-glm-5-3-flash`; local session metadata 22a87704-a8b8-4f70-0a6d-3bbfa7a248af records that active model. The report below incorrectly identifies the model as Mistral; its verdict is a static, evidence-reading recheck, not a test rerun.

# Bounded read-only recheck: terrain-final.patch

**Reviewer:** Mistral Vibe (Mistral model), main thread, performed directly, not delegated to a helper. The earlier review of patch `250423f5` was likewise Mistral.

**Mode:** Strictly read-only. I ran no tests, no imports, no engine, no network, and wrote nothing; I touched no files, no git state, and never accessed /tmp or /var/folders. Only read commands were used (`git rev-parse`, `git cat-file -e`, `git show`, `git apply --check`, `shasum`, `grep`, `sed`, `cat`, in-memory python parsing of files already on disk). Everything below is therefore a recheck of retained evidence plus static reading, not an independent rerun.

## 1. Artifact identity and integrity

| Item | Result |
|---|---|
| HEAD | `e28932fb86796d6f5ab42f70de34d7debfe043e1` (e28932f, matches request) |
| Patch SHA-256 | `12354ef89d35f88a267c72f8830dc9718df899599a09dd4b6ce879cc1ecccd58` — exact match |
| Patch applies to e28932f | `git apply --check` passes cleanly (verification only; nothing written) |
| Files in patch | 14 (2 modified src files, 2 modified lab runners, 10 new terrain-lab files) |
| Source snapshot | All 14 final files under `work/agents/resume-terrain-verify/source` are byte-identical to the patch b-side (verified by in-memory reconstruction + comparison; the four modified files match exactly, the ten new files match modulo my reconstruction's trailing newline) |
| Sampler prerequisites | `cosmetic_surface_sampler.gd` and `jolt_cosmetic_surface_sampler.gd` exist at HEAD e28932f (not part of the patch, correctly so); the snapshot copies are byte-identical to HEAD |

## 2. Review of the four coordinator fixes

### 2a. Physics setting assertion — verified, and the regression is demonstrated

- `tools/cosmetic_terrain_lab/cosmetic_terrain_lab_checks.gd:16` is the first check in `run_all()`: `ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics"`.
- The before/after evidence chain shows the assertion actually catches the bug: `evidence/backend-before/run.AirAyL/logs/terrain.log` ends `COSMETIC_TERRAIN_SUMMARY {"cases":13,"checks":43,"checks_failed":1,"pass":false}` with `TERRAIN CHECK FAILED: terrain lab explicitly selects Jolt Physics`; `evidence/backend-jolt` reruns 13/43 pass; `evidence/final-jolt` reruns 14/45 pass. This is a genuine observed-fail-then-pass regression sequence, not just a green rerun.

### 2b. Dedicated Jolt project template — verified

- `tools/cosmetic_terrain_lab/project.godot.template:9` sets `3d/physics_engine="Jolt Physics"` (plus GL Compatibility and 60 Hz tick); `run_terrain_lab.sh` stages this template as the scratch project's `project.godot`. The final-jolt log header confirms it executed on the pinned `4.7.2.stable.official.ed1daf0bf`.
- The runner also pins the engine version against `tools/toolchain/pin/engine.txt` before scratch allocation, and `test_runner_pin.sh` proves a fake engine is refused: `pin-regression-before.log` records the prior runner accepting the fake (`rc=0`), `pin-control.log` shows the mismatch message, `pin-regression-after.log` shows `TERRAIN_RUNNER_PIN_TEST_PASS`. Correct fail-then-pass discipline.
- Note for context, not a defect: `tools/cosmetic_damage_visual_lab/lab_project.godot` still runs DEFAULT physics. That lab's scope is the flat approximation with terrain awareness off, so this is acceptable, but it means the visual lab is not Jolt evidence.

### 2c. 14-case 45-check lab rerun — verified against retained logs

- The patch's checks file contains exactly 14 `_case_*` functions and 46 static `_check(` sites. 45 execute on a passing run; the 46th (`"inverted landing fixture spawned debris"`, checks file line ~110) is on a failure-only early-return path. The retained `evidence/final-jolt/run.6MLIeJ/logs/terrain.log` ends `COSMETIC_TERRAIN_SUMMARY {"cases":14,"checks":45,"checks_failed":0,"pass":true}` — internally consistent with the code.
- I have not rerun the lab (read-only constraint); the pass claim rests on these retained logs plus my static read that each check's condition matches the implementation.

### 2d. Inverted landing coverage — verified

- `cosmetic_terrain_lab_checks.gd:105`, `_case_inverted_first_landing()`: spawns debris, forces upside-down orientation (`Basis.from_euler(Vector3(PI, 0, 0))`, zeroed angular velocity so first contact is tested, not a later tumble), and checks it reaches grounded support and that the final basis is finite with `basis.y` aligned to up (`dot(Vector3.UP) > 0.999`). Both checks pass in the final-jolt log. This is real coverage of the alignment path from a flipped start, complementing the tilted-asymmetric case that measures the lowest transformed AABB corner gap (logged: 0.000000142 m).

## 3. Spark pool advance indentation — earlier finding not reproduced

The earlier finding that spark pool advance occurs inside the debris loop does not match the actual final code. Verified with tab-exact output (`cat -t -e`) in `src/presentation/cosmetic_damage_controller.gd`:

- Line 442: `for index in range(_debris.size() - 1, -1, -1):` (one tab)
- Lines 452-453: `_advance_terrain_record(record, step)` and `_apply_debris_alpha(record)` (two tabs, inside the loop)
- **Line 454: `_update_sliding_sparks(step)` at one tab — outside the loop, executed once per advance**
- Inside `_update_sliding_sparks`, `_spark_pool.feed_sources(...)` (line 1017) and `_spark_pool.advance(...)` (line 1018) are at one tab with no enclosing per-debris loop.
- The flat path is the same shape: loop at line 564, `_update_sliding_sparks(delta_seconds)` at line 595, outside the loop.

Sparks are therefore fed and advanced once per advance call, after all debris records are processed, in both the terrain and flat paths. I find no indentation or control-flow path under which pool advance runs per-debris.

## 4. Remaining limitations (supported, disclosed, not blockers)

These are real scope limits the evidence does not cover; they are documented in the patch README and code comments and are distinct from passed behavior.

**Ray-only sampling** (not covered, by design):
- `jolt_cosmetic_surface_sampler.gd` supports exactly one `PhysicsRayQueryParameters3D` / `intersect_ray` per piece per tick, `hit_from_inside=false`, static mask 1 only. No shape sweep, no multi-contact resting, no torque; support is a single point plus an AABB-corner offset.
- A static surface not intersected by that one downward segment cannot be found; the integration draft says this outright: "The ray-only sampler still cannot find a static surface behind a rejected hit."
- Normals with `y < 0.35` (slopes steeper than about 69.5 degrees from horizontal) return `unsupported_normal`, which the controller converts to a frozen refusal (`cosmetic_damage_controller.gd`, `_advance_terrain_record`). Walls and near-vertical faces are unsupported, never guessed floors.
- Per the README, the lab does not measure worst-case frame cost with 24 pieces, all six courses, animated scenery, or release packaging.

**World-horizontal spark behavior** (not covered, by design):
- `cosmetic_damage_controller.gd:1037` still flattens spark slide direction to the world-horizontal velocity projection (`Vector3(record.velocity.x, 0.0, record.velocity.z)`), and `sliding_spark_pool.gd:230-252` (`advance`) moves sparks linearly with world -y gravity. In terrain mode only the emission origin adapts: line 1042 uses `record.last_ground_position + record.support_normal * 0.02`. Sparks do not follow banked support planes, and no lab case asserts banked spark direction. The banked-surface passes in section 5 are debris behavior, not spark behavior.

## 5. What actually passed (retained evidence)

- Terrain lab (pinned Jolt engine): 14 cases, 45 checks, 0 failed, including flat-mode compatibility with zero terrain queries, elevated and 20-degree banked static support with correct collider normals, tilted-asymmetric first landing with measured corner gap ~1.4e-7 m, inverted first landing, repeated same-slope contacts without compounding tilt, support-plane friction against an independent per-tick velocity model, 20 consecutive grounded ticks with the ray starting exactly on the surface, upper-to-lower overpass transfer, missing-ground airborne (no flat-floor fallback), animated-collider refusal, budget exhaustion without accumulated-gravity jump, pause freeze with zero queries, lifetime expiry, and non-finite input safety.
- RaceWorld integration (`evidence/race-world.log`, pinned engine header): 8/8 checks — both opt-ins install the sampler, a synthetic injected committed event creates debris, render-frame advance performs no terrain query, fixed ticks query and contact the real baked static road, and no physics bodies are created.
- No-regression reruns on the modified controller: sliding sparks lab 14/14 cases, 131 checks pass; cosmetic visual lab 22/22 cases, 808 checks pass (both from retained summaries under `source/work/`).

## 6. Residual unverified items and remaining blockers

**Remaining supported blockers: none.** Every earlier finding is either fixed with observed fail-then-pass evidence (DEFAULT physics, engine pin) or does not reproduce against the actual code (spark pool advance indentation).

**Unverified here (stated, not implied):**
- I did not rerun any lab, engine, or test suite; the passing counts come from retained logs and summaries whose consistency with the patch I verified statically.
- The RaceWorld integration uses a synthetic injected committed event, not an organically published Jolt contact. The code comment, README, and integration draft all disclose this; organic contact-feed coverage remains open.
- The engine pin check verifies the version string only; it does not verify the binary's publisher digest (README states this itself).

## 7. Verdict

**PASS, with documented limitations.** Patch `terrain-final.patch` (SHA-256 `12354ef8...cd58`) is intact, applies cleanly to e28932f, and the final source snapshot matches it byte for byte. All four coordinator fixes are present and effective: the runtime Jolt assertion is first in the lab and demonstrably failed before the dedicated Jolt template existed and passed after; the 14-case 45-check lab rerun is retained and green; inverted landing is genuinely covered; the earlier spark-pool-advance indentation finding does not reproduce (`_update_sliding_sparks` at controller line 454 and pool advance at line 1018 are outside every per-debris loop). The ray-only sampling ceiling and the world-horizontal spark slide direction remain real, disclosed, non-blocking limitations of a development-only opt-in feature, clearly separated from the behavior the evidence supports.
