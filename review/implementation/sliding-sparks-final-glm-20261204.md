Coordinator-recorded invocation: OpenCode `zai-coding-plan/glm-5.3-flash`.

# Independent recheck: corrected sliding-sparks candidate (tests-only follow-up)

Reviewer: main-thread recheck in opencode on model `zai-coding-plan/glm-5.3-flash`
(GLM-5.3-Flash, Z.ai coding plan). No subagents, no helper jobs, no delegation.
All work confined to
`work/agents/resume-sliding-sparks-final-glm-clean/`. No `/tmp`, no `HOME`
overrides, no shared-checkout edits, no Git mutations, no commits. Other
reviewers' reports were not read; only the task REPORT
(`work/agents/resume-sliding-sparks-test-fix/REPORT.md`) and repository
sources.

- Date: 2026-12-04
- Original frozen patch (prior review subject, untouched):
  `be3df393184101c45deca54fa08ebab200e72922e6a97b3b94b199f28337f52e`
- Corrected combined patch:
  `work/agents/resume-sliding-sparks-test-fix/sliding-sparks-test-fix.patch`
- SHA256 (recomputed this session):
  `77063fd32df685c369887e44edf3342e8affe8f467294e002a4dc732bfd588ba`
  (matches `.sha256` sidecar)
- Patch base: `516ff65`; current shared main at recheck time: `42b6832`
  (`Cover wall impacts with changed final yaw`; child of `3e5f971`)

## Verdict

**PASS.** The combined patch is exactly the scoped tests-only fix it claims:
production files and every unchanged test byte-match the original `be3df393`
candidate; the two prior weak assertions are replaced with falsifiable ones;
both strengthened tests are proven to fail on independent fault injections
with clean engine logs and pass on correct source; the whole patch applies
cleanly to fresh archives of the declared base and of current main `42b6832`,
and the focused plus affected labs pass there. No changes required.
Open items are unchanged and listed at the end; no live RaceWorld organic
emission proof and no release claim is made.

## Confirming the delta is scoped

`diff` of the original patch vs the combined patch: 33 changed lines, all
inside `tools/sliding_sparks_lab/sliding_sparks_lab_checks.gd` (blob
`d52a9fc` -> `416d7c8`, 727 -> 740 lines). Git blob `index` headers for all
nine other changed paths are identical between the two patches:

- `src/presentation/cosmetic_damage_controller.gd` (`663421c..d93b11e`)
- `src/presentation/sliding_spark_pool.gd` (`0000000..68b89a8`)
- `tools/cosmetic_damage_visual_lab/run_validation.sh`
  (`172f6ce..56877e6`, mode 100755 preserved)
- `tools/cosmetic_race_integration_lab/validate_cosmetic_race_integration.gd`
  (`64bd658..7c7078b`)
- five `tools/sliding_sparks_lab/` files (unchanged blobs)

The checks-file delta is precisely:

1. Stale-visibility case: vacuous `spark_count() <= before + MAX_SPARKS_GLOBAL`
   replaced by `case.equal(_spark_serial_total(controller),
   emitted_before_stale, "no new sparks spawned across stale advance; ...")`.
   `spark_serial_total` is monotonic (increments only on spawn; expiry does
   not lower it), so this asserts genuine spawn suppression while allowing
   existing sparks to age out.
2. Invalid-visibility case: vacuous `spark_count() <= MAX_SPARKS_GLOBAL`
   replaced by the same frozen-serial assertion across the invalid advance.
3. Effects-disabled case: tautological `debris_count()==before or ==before-1
   or >=0` replaced by `case.equal(controller.debris_count(), debris_before,
   "effects-disabled advance does not spawn or remove debris; ...")`.
4. New `_spark_serial_total()` helper. Check count stays 131 (strengthened in
   place; no new vacuous checks added).

Prior findings 1 and 2 from this reviewer's previous session are thereby
addressed as scoped. No production scope expansion.

## Independent reconstruction

Private read-only `git archive` extractions inside the review directory:

- `base/` = `516ff65` + `patch -p1 --no-backup-if-mismatch` (`rc=0`)
- `candidate_main/` = current main `42b6832` + same (`rc=0`), per instruction

Files and mode after application (verified with `ls -l`, not assumed):

- `patch -p1` (BSD/macOS) creates all new files mode 644 and does NOT apply
  the git `new file mode 100755` header; `tools/sliding_sparks_lab/
  run_validation.sh` needed one `chmod +x`. `git apply` would have set it.
  The patch metadata itself is correct; behavior matches the REPORT's note.
- All patch-declared files exist in both trees; new lab files present;
  `sliding_spark_pool.gd` present in `src/presentation/`.

Byte comparisons against the original candidate source
(`work/agents/resume-sliding-sparks/source/`, the tree tested under
`be3df393`):

- Production `cosmetic_damage_controller.gd` and `sliding_spark_pool.gd`,
  visual-lab runner, race-integration validator, and all five
  `sliding_sparks_lab` files except the checks file: `cmp`-identical.
- `sliding_sparks_lab_checks.gd`: differs exactly by the strengthening above.
- `tools/cosmetic_race_integration_lab/validate_cosmetic_race_integration.gd`
  in `candidate_main` differs from the base-based original source only by the
  known main drift (wall-mapping envelope case, lines 265-410, present in
  main since `3e5f971`); it is byte-identical to the file I verified in the
  previous recheck round. `42b6832` itself changes nothing under `src/`
  (`git diff --stat 3e5f971 42b6832 -- src/` is empty; it only adds a yaw
  wall-contact lab and docs), so production drift since the last round is
  zero.

## Commands and results (this session)

Pinned Godot `4.7.2.stable.official.ed1daf0bf` (`/opt/homebrew/bin/godot`),
private `TMPDIR`/`XDG_*` under the review dir, guarded `timeout`, logs in
`work/agents/resume-sliding-sparks-final-glm-clean/logs/`.

| # | Command (abbreviated) | Tree | Result |
|---|-----------------------|------|--------|
| 1 | `shasum -a 256` combined patch | task dir | `77063fd3...88ba`, matches |
| 2 | patch blob-`index` comparison vs original | patches | only checks-file blob differs |
| 3 | `patch -p1` | base and main archives | both `rc=0`; files/mode verified (644; runner chmod +x) |
| 4 | `cmp` 9 files vs original tested source | candidate_main | 8 MATCH + checks-file delta = strengthening only |
| 5 | focused lab `tools/sliding_sparks_lab/run_validation.sh` (`ROADSTORM_PROJECT=candidate_main`) | main `42b6832`+patch | `SLIDING_SPARKS_ACCEPTANCE_PASS`, `validator_rc=0`, 14 cases, `CHECKS_TOTAL=131 CHECKS_FAILED=0`, `engine-errors.txt` empty |
| 6 | same lab | base `516ff65`+patch | `SLIDING_SPARKS_ACCEPTANCE_PASS`, `validator_rc=0` |
| 7 | Fault A reproduction (private copy; removed the three visibility gates from `_spark_source_eligible`) | fault copy | `SLIDING_SPARKS_ACCEPTANCE_FAIL`, rc=1; ONLY `visibility_conservative_invalid_stale` fails, exactly: stale `(got 33 expected 32)` and invalid `(got 34 expected 33)` spawn-serial messages; 13/14 cases still pass; engine log clean |
| 8 | Fault B reproduction (private copy; `set_effects_enabled(false)` additionally calls existing `_clear_all_debris()`, controller line 789) | fault copy | `SLIDING_SPARKS_ACCEPTANCE_FAIL`, rc=1; `settings_effects_disabled` fails exactly: `debris unaffected by effects toggle (got 0 expected 1)` and the new invariant `(got 0 expected 1)`; engine log clean |
| 9 | `tools/cosmetic_race_integration_lab/run_validation.sh` (`GODOT_BIN` pinned) | candidate_main | `COSMETIC_RACE_INTEGRATION_VALIDATION_PASS`; enabled 18/18 cases, 156 checks, 0 failed incl. `pause_freezes_synthetic_spark_and_resumes` 6/6 and real `pause_freezes_debris_and_race` 8/8; `COSMETIC_RACE_TRACE_IDENTICAL fd9a91bfb5063b855c9d944ffd2b973d4709c293ddeab39d060744b03729844e` (same hash as prior round); failure-control rc=1; `stage_cleanup=pass`; main cache unchanged |
| 10 | `tools/cosmetic_damage_visual_lab/run_validation.sh` | candidate_main | `COSMETIC_VISUAL_ACCEPTANCE_PASS` |
| 11 | `tools/ci/ci.sh --project candidate_main validate` | candidate_main | `validate: PASS` |
| 12 | `tools/ci/ci.sh --project candidate_main test` | candidate_main | `test: PASS (6 check(s))` incl. exit-proof |
| 13 | `git status --porcelain` shared repo, rechecked | shared | no `src/`/`tools/` modifications; only pre-existing untracked files |

Fault-injection note: in step 8's first log parse I accidentally read a
stale copied-over run directory from the `cp -R` (glob matched two run dirs);
the runner's rc=1 and the correct run's `validator.log` immediately confirmed
the true result. Reported values above are from the correct fault run
directory.

## Assessment

- **Strengthened test 1 (stale/invalid spawn suppression):** now falsifiable
  and correctly calibrated. On correct source it passes because stale frames
  cannot pass `_spark_source_eligible` (freshness + `visibility_input=="valid"`
  + any-view gates, lines 889-894 in the applied controller); on the gate
  removal fault it fails on both assertions while sibling assertions
  (`stale_visibility_frame`, freshness flag) still hold, matching the REPORT's
  claimed fault behavior exactly. The monotonic-serial design correctly
  tolerates existing sparks aging out.
- **Strengthened test 2 (effects-disabled debris invariant):** now a real
  invariant (`debris_count` unchanged across a disabled advance) instead of a
  tautology. It fails on the debris-clearing fault exactly as reported and
  leaves reducer truth (`_condition == "detached"`) untouched. Scope is
  honest: it covers a disabled advance without a new detach; effects-disabled
  detachment itself remains covered by the existing visual lab.
- **Fault controls are genuine:** both strengthened tests fail with rc!=0,
  `pass=false`, only-on-target case failures, and empty engine-error scans on
  my independently reconstructed faults (not merely the agent's private fault
  copies).
- **Production unchanged:** controller and pool are byte-identical to the
  `be3df393` candidate whose caps (<=128 sparks, <=4 sources), isolation,
  lifecycle, pause, determinism, and no-RNG properties I verified in the
  prior round; nothing in this follow-up can regress them, and the labs
  re-confirm on current main.
- **Logs:** every run this session had an empty engine-error scan
  (`SCRIPT ERROR`/`Parse Error`/`ERROR`/leak patterns), validator
  `CHECKS_FAILED` gates and summary-JSON gates enforced by the runner, and
  the race lab's deliberate failure control exiting 1 as required.

## Limits and remaining open items

- No live RaceWorld organic impact-to-spark emission proof exists or is
  claimed; `pause_freezes_synthetic_spark_and_resumes` remains a synthetic
  `SparkRecord` injection proving pause/resume/teardown lifecycle only.
  Real-impact-to-sparks is proven at controller level (real committed
  `ImpactEvent.Builder` events), 10/10 checks in the focused lab.
- No release claim: release assets, release inclusion, and M9 distribution
  work are out of scope and untouched.
- Still open from the prior round (unchanged by this tests-only fix):
  road/terrain interaction (flat-ground approximation only), rendered
  four-view visual capture at the cap, sound (no synthesized scrape; no
  audio), performance measurement (no frame timing/GPU evidence; per-spark
  materials remain a future optimization), visual approval/accessibility,
  and full T17 milestone evidence (`docs/BENCHMARKS.md:46` remains planned,
  not completed).
- `patch -p1` reconstruction requires one `chmod +x` on
  `tools/sliding_sparks_lab/run_validation.sh` (BSD patch mode behavior);
  documented in the REPORT and re-verified here.

## Evidence locations

`work/agents/resume-sliding-sparks-final-glm-clean/`: `base/` and
`candidate_main/` applied trees, `sliding-sparks-test-fix.patch`
(hash-matched copy), `logs/` (patch, lab, race, visual, ci logs), and lab run
directories under each tree's `work/` folder (focused lab main+base runs,
race-lab enabled/disabled summaries with trace hash, visual-lab run). Fault
trees were deleted after their runs; their logs remain under `logs/` and the
quoted failure messages above. The shared checkout was not modified
(re-verified after all runs).
