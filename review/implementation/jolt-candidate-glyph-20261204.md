# Jolt candidate review

Reviewer route and model: stealth/glyph-cluster:free

Candidate patch SHA-256: 67c565cd11c6bd412cae616ff389f7d9c032008397e52ab84fa8b0994b95c9ab. The current patch resolves the earlier lab packaging defect.

## Scope

- Reviewed `work/agents/release-resume-jolt/patches/candidate-production.patch` and `work/agents/release-resume-jolt/F1_FOLLOWUP.md` against source revision `1265fc5`.
- Independent checks were run only in `work/agents/release-resume-jolt-second-review/` on a plain `git archive 1265fc5` plus the candidate patch. No Git/shared files mutated, no agents spawned, no worktrees created.
- Production 4 ms gate remains open (not evaluated/closed here).

## Focused independent checks

- `git apply --check -p1 --directory=work/agents/release-resume-jolt-second-review/candidate ...candidate-production.patch` -> `APPLY_OK`.
- Candidate `race_motion_tick.gd` is byte-identical to `1265fc5` (`diff` empty); patch does not touch it.
- Candidate motion lab, correct entrypoint: `--script res://tools/race_motion_tick_lab/race_motion_tick_lab_entry.gd -- --case=orientation_wall_refusal`
  -> `RACE_MOTION_TICK_SUMMARY {"cases":11,"checks":445,"failed":0,"pass":true,...}` including `orientation_wall_refusal`.
- Candidate heading-reuse lab added by patch: `--script res://tools/race_motion_tick_lab/heading_reuse_lab_entry.gd`
  -> parse/compile failure: `Cannot find member "release_initial_plan_reuse_calls" in base "RaceMotionTick"` at `heading_reuse_lab.gd:106,108`.

## Findings (material)

1. **High - Patch ships an uncompilable added lab; F1 followup verification is not reproducible from the candidate patch.**
   - Evidence: patch adds `tools/race_motion_tick_lab/heading_reuse_lab.gd` and it reads `RaceMotionTick.release_initial_plan_reuse_calls` (`candidate-production.patch` lines around the added lab: `reuse_before := RaceMotionTick.release_initial_plan_reuse_calls`, `reuse_delta := ...`).
   - Baseline/candidate `src/race/race_motion_tick.gd` contains no `release_initial_plan_reuse_calls` (`grep` returns none in plain/candidate). Patch does not modify `race_motion_tick.gd`.
   - Independent run on patched plain `1265fc5` archive fails before executing cases with the parse error above.
   - Impact: the patch cannot produce the targeted heading-reuse evidence it carries; `F1_FOLLOWUP.md` claims "Targeted heading-reuse lab: 38/38..." and related heading-reuse comparisons, but those claims are not reproducible from the reviewed candidate patch as-is. This is a material evidence/packaging defect.

## Examined areas - no material defect found in code changes

- **`race_jolt_backend.gd` drift proposal change:** caches `drift` and defers/defaults `motor`; computes motor once - drift branch uses `propose(..., blend, stability)`, else `propose(...)`. This removes the discarded default-arg proposal only on drift-active path; non-drift behavior remains the same call shape/inputs. No behavioral defect identified from code inspection.
- **`classic_planner.gd` follow() cache:** per-instance `_follow_path/_follow_tuning/_follow_offset/_follow_speed`, cleared by `reset()`. Rebuild keyed only by `target_offset`/`target_speed`; `CalibrationDriver.decide()` is called with same car state/path-progress/tuning shape as before. Since the generated path depends only on offset/speed (and constants/version) and tuning is default `Tuning.make()`, reuse is behavior-preserving for valid finite inputs. Emergency path returns before cache use; invalid finite/NaN inputs are rejected before cache population. Float `!=` keying means NaN would rebuild (safe) but NaN is already refused.
- **New collision/orientation test `orientation_wall_refusal`:** added to `race_motion_tick_lab.gd`; places hull overlapping a wall, proposes yaw-only endpoint overlap, asserts `REFUSED_STATIC_PLAN` before commit, bodies unchanged, no committed car. This is behaviorally correct for the restored guard and passes in the independent candidate run (445/445).

## Verdict

**Not ready as a reviewed candidate patch.** The production behavior changes inspected (drift proposal refactor, ClassicPlanner follow cache, orientation wall-refusal test) look reasonable, but the patch has a material packaging/evidence defect: the added heading-reuse lab is uncompilable against the included `RaceMotionTick` API, so the F1 heading-reuse verification claims are not reproducible from the candidate patch. Fix by including the required `RaceMotionTick` reuse-counter/API (or adjusting the lab to the shipped API) and re-running the cited heading-reuse evidence.

## Scope

- Rechecked `work/agents/release-resume-jolt/patches/candidate-production.patch` in `work/agents/release-resume-jolt-second-review/` only.
- Fresh plain archive: `git archive 1265fc5` extracted to `work/agents/release-resume-jolt-second-review/fresh`.
- No shared files modified, no Git mutations, no worktrees, no agents.

## Patch identity

- Patch: `work/agents/release-resume-jolt/patches/candidate-production.patch`
- SHA-256: `67c565cd11c6bd412cae616ff389f7d9c032008397e52ab84fa8b0994b95c9ab`

Command/result:

```sh
$ sha256sum work/agents/release-resume-jolt/patches/candidate-production.patch
67c565cd11c6bd412cae616ff389f7d9c032008397e52ab84fa8b0994b95c9ab  work/agents/release-resume-jolt/patches/candidate-production.patch
```

## Patch search for private counter

```sh
$ grep -n "release_initial_plan_reuse_calls" work/agents/release-resume-jolt/patches/candidate-production.patch; echo "GREP_EXIT=$?"
GREP_EXIT=1
```

The candidate production patch contains no `release_initial_plan_reuse_calls` reference.

## Fresh archive extraction and apply

```sh
$ mkdir -p work/agents/release-resume-jolt-second-review/fresh
$ git archive 1265fc5 | tar -x -C work/agents/release-resume-jolt-second-review/fresh
EXTRACT_OK

$ git apply --check -p1 --directory=work/agents/release-resume-jolt-second-review/fresh work/agents/release-resume-jolt/patches/candidate-production.patch && echo "APPLY_CHECK_OK"
APPLY_CHECK_OK

$ git apply -p1 --directory=work/agents/release-resume-jolt-second-review/fresh work/agents/release-resume-jolt/patches/candidate-production.patch && echo "APPLY_OK"
APPLY_OK
```

## Heading-reuse lab run (fresh patched archive)

Import was required for the fresh archive before running the script:

```sh
$ HOME="$PWD/work/agents/release-resume-jolt-second-review/home" godot --headless --path work/agents/release-resume-jolt-second-review/fresh --import
... [DONE] reimport / loading_editor_layout ...

$ HOME="$PWD/work/agents/release-resume-jolt-second-review/home" godot --headless --path work/agents/release-resume-jolt-second-review/fresh --script res://tools/race_motion_tick_lab/heading_reuse_lab_entry.gd 2>&1 | tee work/agents/release-resume-jolt-second-review/logs/heading_reuse_fresh_postimport.log | tail -60
```

Result (from `work/agents/release-resume-jolt-second-review/logs/heading_reuse_fresh_postimport.log`):

```text
HEADING_REUSE_SUMMARY {"cases":38,"checks":410,"engine":"4.7.2-stable (official)","failed":0,"pass":true,"performance_claim":false,"physics":"Jolt Physics","schema":"roadstorm.heading_reuse.summary.v1"}
```

## Stale-copy explanation

The earlier recheck failure in `work/agents/release-resume-jolt-second-review/candidate/` was caused by stale copied files, not the current patch. The stale candidate lab still contains the private counter:

```sh
$ grep -rn "release_initial_plan_reuse_calls" work/agents/release-resume-jolt-second-review/candidate/tools/race_motion_tick_lab/
work/agents/release-resume-jolt-second-review/candidate/tools/race_motion_tick_lab/heading_reuse_lab.gd:106:	var reuse_before := RaceMotionTick.release_initial_plan_reuse_calls
work/agents/release-resume-jolt-second-review/candidate/tools/race_motion_tick_lab/heading_reuse_lab.gd:108:	var reuse_delta := RaceMotionTick.release_initial_plan_reuse_calls - reuse_before
```

The fresh patched archive has no such reference:

```sh
$ grep -rn "release_initial_plan_reuse_calls" work/agents/release-resume-jolt-second-review/fresh; echo "---SEPARATOR---"; echo $?
---SEPARATOR---
0
```

(`grep` found no matches; `0` here is from the echoed separator command chain in the captured run — the grep itself produced no output.)

## Verdict

The current corrected patch (`67c565cd11c6bd412cae616ff389f7d9c032008397e52ab84fa8b0994b95c9ab`) applies cleanly to a fresh plain `1265fc5` archive, contains no `release_initial_plan_reuse_calls` reference, and the heading-reuse lab passes in that fresh patched archive: **38 cases, 410 checks, failed 0, pass true**. The earlier counter-reference failure was from stale files in `release-resume-jolt-second-review/candidate/`, not from this patch.

## Committed-source recheck

# Scoped final recheck: 186ac92 vs b2b3156

## Scope and constraints

- Inspected committed changes only: `git show`/`git diff b2b3156..186ac92` in the assigned repo.
- Read prior review artifacts: `work/agents/release-resume-jolt-second-review/fresh-recheck.log` and candidate patch `work/agents/release-resume-jolt/patches/candidate-production.patch`.
- No shared files modified outside `work/agents/release-resume-jolt-second-review/final.md` (and a temporary archive `fresh-186ac92/` created inside that assigned directory for checks). No Git mutations, no worktrees, no agents.

## Candidate identity

- Prior reviewed patch SHA-256: `67c565cd11c6bd412cae616ff389f7d9c032008397e52ab84fa8b0994b95c9ab` (`sha256sum work/agents/release-resume-jolt/patches/candidate-production.patch`).
- Patch file list (from patch headers): `src/race/race_jolt_backend.gd`, `src/race/classic_planner.gd`, `tools/race_motion_tick_lab/race_motion_tick_lab.gd`, `tools/race_motion_tick_lab/heading_reuse_lab.gd`, `tools/race_motion_tick_lab/heading_reuse_lab.gd.uid`, `tools/race_motion_tick_lab/heading_reuse_lab_entry.gd`, `tools/race_motion_tick_lab/heading_reuse_lab_entry.gd.uid`.
- Committed `186ac92` (`Reduce repeated Jolt follower work`) contains those same scoped code/lab files and additionally includes evidence/review/docs files: `docs/STATUS.md`, `docs/evidence/jolt-heading-reuse-20261204.md`, `review/implementation/jolt-candidate-glyph-20261204.md`, `review/implementation/jolt-candidate-mistral-20261204.md`. The earlier patch-under-review covered the production/lab code; the committed candidate includes the documented evidence/review artifacts.

## Scoped code findings

### `src/race/race_jolt_backend.gd` (motor proposal)

- Change is narrowly scoped: moves `var motor := Motor.propose(...)` so it is not executed before the drift-revision branch, and only proposes once in the drift branch with drift args, or once in the else branch with default args.
- No behavior change when `drift_phase_revision == 0`: same `Motor.propose(runtime.car, command, tuning, tick_duration_s)` call.
- No behavior change when drift revision active: same drift proposal call; removes discarded default-arg proposal. Refusal behavior preserved (`motor == null` still refuses).

### `src/race/classic_planner.gd` (follower cache)

- Adds `_follow_path`, `_follow_tuning`, `_follow_offset`, `_follow_speed`; clears them in `reset()`.
- `follow()` caches the straight calibration path/tuning keyed by exact decoded `target_offset` and `target_speed` equality; rebuilds on cache miss. `CalibrationDriverScript.decide(...)` still called every tick with current `car_state`.
- Emergency path still returns immediately before cache population/use; no emergency behavior change.
- Cache is instance-local and reset-cleared; no global state. Potential semantic assumption: path depends only on offset/speed and constants (`step_m=10`, `count=12`, `SEAM_PATH_VERSION`) — matches current code.

### Heading lab / race_motion_tick guard

- `git diff --name-only b2b3156..186ac92` shows **no** `src/race/race_motion_tick.gd` change. The original heading guard remains in place as described by evidence.
- `heading_reuse_lab.gd` added with counterexample `start_overlap_tangent_yaw` expecting `REFUSED_FINAL_PLAN`, and contact cases asserting correction plans; it does not reference private reuse counters.
- `grep -rn "release_initial_plan_reuse_calls" fresh-186ac92/src fresh-186ac92/tools` returned no matches (only historical mentions in docs/review markdown in the committed archive). The earlier packaging defect is not present in committed code/lab.
- `race_motion_tick_lab.gd` adds `orientation_wall_refusal` case; case expects `REFUSED_STATIC_PLAN` for yaw-only endpoint overlap and unchanged body.

## Checks run

1. Identity/scope:
   - `git log --oneline --decorate -5`
   - `git show --stat --oneline 186ac92`
   - `git show --stat --oneline b2b3156`
   - `sha256sum work/agents/release-resume-jolt/patches/candidate-production.patch`
   - `git diff --unified=3 b2b3156..186ac92 -- <scoped files>` (saved as `work/agents/release-resume-jolt-second-review/commit.diff`)
   - `git diff --name-only b2b3156..186ac92 | grep race_motion_tick.gd || echo NO_RACE_MOTION_TICK_CHANGE`

2. Fresh exact committed archive check (isolated under assigned dir):
   - `mkdir -p work/agents/release-resume-jolt-second-review/fresh-186ac92`
   - `git archive 186ac92 | tar -x -C work/agents/release-resume-jolt-second-review/fresh-186ac92`
   - `HOME="$PWD/work/agents/release-resume-jolt-second-review/home" godot --headless --path work/agents/release-resume-jolt-second-review/fresh-186ac92 --import` (completed)
   - `HOME="$PWD/work/agents/release-resume-jolt-second-review/home" godot --headless --path work/agents/release-resume-jolt-second-review/fresh-186ac92 --script res://tools/race_motion_tick_lab/heading_reuse_lab_entry.gd`

3. Packaging-defect regression:
   - `grep -rn "release_initial_plan_reuse_calls" work/agents/release-resume-jolt-second-review/fresh-186ac92/src work/agents/release-resume-jolt-second-review/fresh-186ac92/tools`

## Check results

- Heading reuse lab on fresh `git archive 186ac92`: **PASS** — `HEADING_REUSE_SUMMARY {"cases":38,"checks":410,"engine":"4.7.2-stable (official)","failed":0,"pass":true,"performance_claim":false,"physics":"Jolt Physics","schema":"roadstorm.heading_reuse.summary.v1"}`.
- No `release_initial_plan_reuse_calls` in committed `src/` or `tools/`.
- No `race_motion_tick.gd` change in `186ac92`.

## Not run / caveats

- I did not run the full `scripts/build.sh`/CI suite; this was a scoped final recheck of the named Jolt/planner/heading-lab changes against the earlier review.
- I attempted an ad hoc planner-cache script (`check_planner_cache.gd`) in the fresh archive, but Godot runs did not complete cleanly in this environment before timeout; I removed the temporary script from the fresh archive. Planner cache behavior was verified by code inspection against the committed diff.
- Existing unrelated dirty/untracked files in the main worktree (`assets/audio/themes`, `tools/music_lab/*`) were not touched.

## Verdict

The committed `186ac92` scoped changes match the reviewed safe candidate intent: Jolt avoids a discarded default motor proposal when drift revision is active, ClassicPlanner caches follower path/tuning by offset+speed with reset clearing, and the heading-reuse lab covers the `start_overlap_tangent_yaw` counterexample without private counter dependencies. Fresh-archive heading lab passes (38 cases, 410 checks). No extra scoped behavior or `race_motion_tick.gd` changes were found.
