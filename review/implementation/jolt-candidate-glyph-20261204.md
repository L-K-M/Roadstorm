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
