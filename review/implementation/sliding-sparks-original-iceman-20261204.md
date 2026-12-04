Coordinator-recorded invocation: OpenCode `opencode/iceman-free`.

# Independent review: bounded cosmetic sliding sparks

- Route/model: `opencode/iceman-free` (session model `opencode/iceman-free`).
- Frozen patch: `work/agents/resume-sliding-sparks/resume-sliding-sparks.patch`
- Patch SHA256 (verified): `be3df393184101c45deca54fa08ebab200e72922e6a97b3b94b199f28337f52e` (matches expected).
- Patch base (per report/patch): `516ff655f563b1bc3996f08467b58bf32f838d70` (`516ff65`).
- Current `main` at review: `3e5f9718133250c9a9e941b0b5a221dd34cbae30`.
- Review workspace (private, only): `work/agents/resume-sliding-sparks-review-iceman/`.
- No `/tmp`, no `HOME`/`CODEX_HOME` override, no shared checkout edits, no Git mutation, no agents.

## Inputs read

- `work/agents/resume-sliding-sparks/REPORT.md`, `COORDINATOR_NOTES.md`, patch, patch sha256.
- Patched source under `work/agents/resume-sliding-sparks/source/` (worker private source) and evidence logs (`logs_applied/summary.json`, `logs_applied/engine-errors.txt`, `output.log` tail/context).
- `docs/GAME_DESIGN.md` cosmetic section (lines ~53-67: cosmetic impact damage, caps/fade/reduced sparks/cosmetic-effects toggle/pause/cleanup rules).
- `docs/BENCHMARKS.md` T17 (lines ~45-47: cosmetic-damage fixtures/perf/parity expectations).
- Actual patched code: `src/presentation/sliding_spark_pool.gd`, `src/presentation/cosmetic_damage_controller.gd`, race integration lab delta, sliding sparks lab.

## Independent reconstruction (bounded)

Commands/results (all in private review dir; private TMPDIR/XDG caches):

1. `sha256sum work/agents/resume-sliding-sparks/resume-sliding-sparks.patch` -> `be3df39...` (match).
2. `git -C <repo> archive --format=tar 3e5f971 | tar -x -C work/agents/resume-sliding-sparks-review-iceman/source_main` (read-only archive; no git mutation).
3. `cd source_main && patch -p1 --dry-run < ../resume-sliding-sparks.patch` -> RC=0 (applies cleanly to current main). Applied with `patch -p1` -> RC=0.
4. `git archive --format=tar 516ff65 | tar -x -C .../source_base` + `patch -p1 --dry-run` -> RC=0 (applies cleanly to base).
5. Byte-compare patched-main files against worker `source/` files: all patched files MATCH except `tools/cosmetic_race_integration_lab/validate_cosmetic_race_integration.gd` differs only because main already renamed/changed `live_jolt_wall_contact_mapping_*` case vs 516ff65; the patch's actual added spark-pause hunk applies cleanly to main (diff shows only added `SparkPool` preload + `_spark_pause_case` + helpers). Not a patch-application failure.
6. Ran bounded tests on reconstructed patched-main copy (private TMPDIR/XDG, no HOME override):

- `tools/sliding_sparks_lab/run_validation.sh --godot /opt/homebrew/bin/godot` (after `chmod +x` in private copy): RC=0, `SLIDING_SPARKS_ACCEPTANCE_PASS`, `validator_rc=0`, `CHECKS_TOTAL=131 CHECKS_FAILED=0`, 14/14 cases passed, engine-errors.txt empty, failure probe present. Log: `.../source_patched/work/sliding_sparks_lab/run.YIsK8s/logs/`.
- `tools/cosmetic_damage_visual_lab/run_validation.sh --godot /opt/homebrew/bin/godot`: RC=0, `COSMETIC_VISUAL_ACCEPTANCE_PASS`, summary `22 cases / 808 checks / 0 failed`, no SCRIPT/ERROR/FATAL/leak lines in logs. Log: `.../source_patched/work/cosmetic_damage_visual_lab/run.Kz2cHZ/`.
- `tools/cosmetic_race_integration_lab/run_validation.sh`: RC=0, `COSMETIC_RACE_INTEGRATION_VALIDATION_PASS`, `COSMETIC_RACE_ENABLED_CHECKS 156`, `COSMETIC_RACE_DISABLED_CHECKS 18`, `COSMETIC_RACE_TRACE_IDENTICAL fd9a91bfb5063b855c9d944ffd2b973d4709c293ddeab39d060744b03729844e`, failure_control_rc=1 (expected), no SCRIPT/ERROR/FATAL/leak grep hits. `pause_freezes_synthetic_spark_and_resumes` case present and passing; also existing pause/teardown/visibility/recovery/trace cases passing.

Not run by me: full `tools/ci/ci.sh test` (worker reported PASS); no four-view render/perf capture; no live organic-impact RaceWorld spark emission capture.

## Audit

### Caps / source limits
- `MAX_SPARKS_GLOBAL := 128`, `MAX_SLIDING_SOURCES := 4` are hard constants (`sliding_spark_pool.gd`, exposed by controller). Spawn refuses at cap (`_sparks.size() >= MAX_SPARKS_GLOBAL`); feed also bounds per-source-per-advance (`MAX_SPARKS_PER_SOURCE_PER_ADVANCE=8`) and no eviction/banked burst. Source validation sorts/dedupes by serial and truncates to 4. Controller selects sliding sources globally (not per camera) from debris records. Tests cover saturation-at-128, no exceed, 4-lowest-serial selection, no per-camera duplication.

### Visibility freshness / conservatism
- Source eligibility requires `_visibility_frame_current`, `visibility_input == "valid"`, `visible_in_any_view`, grounded, finite, not near expiry, horizontal speed >= min. Stale/invalid visibility path in `advance_visuals` marks debris conservatively visible but sets `_visibility_frame_current=false` / stale input, so spark spawning is suppressed (fail-safe) while debris remains conservatively visible. `advance_visuals` consumes freshness (`_visibility_frame_current=false`, resample required) at end. Spark update runs after debris movement and before freshness clear.

### Pause / teardown / reconfigure
- Controller pause: `set_paused` syncs pool; `advance_visuals` returns early when paused (no debris move, no spark feed/advance, no visibility freshness consumed); `_process` also skips. Pool `feed_sources`/`advance` no-op when paused.
- RaceWorld: `_advance_cosmetic_damage` returns when `world.paused` (real pause gate). Controller is `set_process(false)` in RaceWorld wiring. Teardown path clears controller and frees it.
- Teardown: clears debris, restores bindings, removes debris root, clears spark pool but retains/reuses pool node (no orphan second pool), resets reducer to defaults, re-syncs pool settings. Repeated teardown/reconfigure covered.
- Reconfigure/settings consistency: `_sync_spark_pool_settings()` runs every spark update and on teardown; reduced/paused retained across teardown, effects follow fresh reducer default. The reported "failing-before" was only a transient snapshot mismatch (not an emission regression) per worker report; I did not reproduce pre-fix myself.

### Effects / reduced sparks
- `set_effects_enabled(false)` clears pool and prevents spawn/advance; debris/parts continue. `reduced_sparks` halves rate (0.5) but remains capped; no rule/part/race mutation.
- No in-game settings UI wiring (controller API only) - acknowledged by report.

### Cleanup
- `clear()`, `clear_debris()`, `clear_sparks()`, `_remove_debris()` (forgets source but keeps in-flight sparks' own lifetime), `_exit_tree()` cleanup present. No physics/collision nodes created. Labs and race integration teardown pass with no leak/error lines.

### Collision / RNG / simulation isolation
- No `PhysicsBody3D`/`CollisionShape3D`/`RigidBody3D`/Jolt usage in spark pool; no race RNG (`RandomNumberGenerator/randf/randi/seed` absent). Deterministic variation uses `String.hash()` of stable source/spark serial. No simulation/race-state mutation; reads debris visual state only. `snapshot()` unchanged (no spark keys) preserving existing equality expectations; spark data exposed separately via `spark_snapshot()`.

### Race trace / runner
- Cosmetic race integration lab passed with identical trace hash (`fd9a91b...`) on enabled/disabled comparison and expected failure-control rc=1. Sliding sparks lab includes guarded timeout, private TMPDIR/XDG, engine-error scan, summary gate, and deliberate failure probe.

## Ranked findings

### 1. Medium - No live organic RaceWorld impact->spark emission proof (synthetic injection only)
`pause_freezes_synthetic_spark_and_resumes` manually appends a `SparkRecord` to `pool._sparks` and drives `world._process()`; it proves pause-freeze/resume/teardown lifecycle for an injected spark, not that real committed RaceWorld impacts produce visible sliding sparks under real camera/visibility wiring. The report states this, but acceptance evidence remains controller/lab-level for emission and synthetic for RaceWorld pause. Real RaceWorld organic spark emission + pause is still unverified.

### 2. Medium - Flat-ground visual approximation only (not road/terrain)
Sliding source origin/grounding uses `_ground_y_m + rest_height_m` and horizontal velocity only (`cosmetic_damage_controller.gd`); no road/terrain query, no bank/tunnel/overpass/jump-landing surface handling. This can misplace/miss sparks on non-flat terrain and does not satisfy GAME_DESIGN/BENCHMARKS terrain-aware debris/sliding expectations (T17 mentions bank/tunnel/overpass/jump landing). Report acknowledges.

### 3. Low - Live settings/pause wiring is incomplete
RaceWorld gates cosmetic advance by `world.paused` but never calls controller `set_paused`/`set_reduced_sparks`/settings toggles; reduced-sparks and cosmetic-effects toggles are controller APIs without in-game wiring. Behavior is safe (defaults) but the "comfort/effects toggles" requirement is only source-control proven, not end-to-end UI/race-settings proven.

### 4. Low - Performance/allocation risk unmeasured
Per spark uses a `MeshInstance3D` + unique `StandardMaterial3D` and per-frame source dicts; capped (128 sparks, 4 sources, 24 debris) but churn/allocation and four-view render cost are unmeasured. No 4-view perf capture, no GPU/frame timing, no screenshot/readability review.

### 5. Low - Patch/context drift note (non-blocking)
Frozen patch is base-516ff65 authored; it applies cleanly to current main (`3e5f971`) but touches a cosmetic race integration lab file whose unrelated case name/content differs between 516ff65 and main. Applied result on main is correct (only spark-pause case added), but this is a small integration-drift signal for future cherry-picks.

## Gaps / not claimed

- No road/terrain handling (flat-ground approximation only).
- No release assets added; no audio/scrape sound.
- No four-view rendered spark screenshots / no performance/readability/comfort measurement.
- No live RaceWorld organic-impact spark emission evidence; RaceWorld pause proof is synthetic injected record.
- No in-game reduced-sparks/cosmetic-effects settings wiring proven.
- No full `ci.sh test` rerun by this reviewer (bounded labs above were run).

## Verdict

**Conditionally acceptable as a bounded, presentational, source-controlled slice** (caps/visibility/pause/cleanup/isolation/test-runner evidence looks good for what is exercised). **Not acceptable as proof of live RaceWorld organic spark emission, terrain-correct sliding, settings wiring, or performance/readability readiness.** Main residual risk is evidence scope (synthetic pause/emission-path gap) plus flat-ground-only placement.
