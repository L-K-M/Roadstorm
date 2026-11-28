# Independent review: PR #4 audit fixes

- Reviewer model/provider: LongCat-2.5 via Pi (`PI_MODEL=LongCat-2.5`, `PI_PROVIDER=longcat`).
- Date: 2026-11-28 (UTC).
- Candidate commit: `606b7d9f3c5187191bbfe6e9d7b274fb88f7c6d5` (PR #4 head, branch `audit-roadstorm-release-readiness`).
- Base commit: `f66b99e72c5bba1b0b2c524b30d7c616b515f0e1` (`f66b99e`).
- Immutable source archive reviewed: `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/pr4-audit-longcat-20261128/source`.
- Repository used for `git show`/history only: `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm`.
- Verdict: **pass**.

## Files inspected

All 16 files changed by `git diff f66b99e..606b7d9`, plus surrounding code and docs:

- `.github/workflows/ci.yml`
- `AGENTS.md`, `PLAN.md`, `docs/SETUP.md`, `docs/STATUS.md`, `plan/IMPLEMENTATION.md`
- `tools/smoke/boot_smoke.gd`, `tools/smoke/fault_injection.sh`, `tools/smoke/run_boot_smoke.sh`, `tools/smoke/README.md` (unchanged, checked for drift)
- `tools/drive_lab/run_validation.sh`, `tools/drive_lab/README.md`
- `tools/practice_flow_lab/run_practice_flow_lab.sh`, `tools/practice_flow_lab/README.md`
- `tools/road_strip_lab/validate_road_strip_lab.gd`, `tools/road_strip_lab/README.md`
- `tools/road_strip_seam_lab/README.md`
- Supporting code read for behavior: `tools/ci/ci.sh`, `tools/ci/lib/common.sh`, `src/course/road_strip_baker.gd`, `src/course/road_transport_frame.gd`.

The base wrapper was also extracted from `git archive f66b99e` into a cold scratch directory to reproduce the reported failure before the fix.

## Commands actually run and outcomes

All engine-backed commands below ran from the source archive root with `GODOT_BIN`/`ROADSTORM_GODOT` set to `command -v godot`, unless noted. The local editor is `/opt/homebrew/bin/godot`; `--version` reports `4.7.2.stable.official.ed1daf0bf`, and its SHA-256 `c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf` equals `editor_sha256` recorded in `tools/toolchain/pin/checksums.txt` (the pin records that installed binary as matching the publisher-verified macOS editor archive member).

1. `git rev-parse 606b7d9f...` and `git rev-parse f66b99e`: both resolved. `git diff --stat f66b99e..606b7d9`: 16 files, 200 insertions, 149 deletions. Matches the stated scope.
2. `sh -n tools/smoke/run_boot_smoke.sh tools/smoke/fault_injection.sh tools/drive_lab/run_validation.sh tools/practice_flow_lab/run_practice_flow_lab.sh`: all parsed OK.
3. `actionlint .github/workflows/ci.yml`: exit 0, no findings.
4. `GODOT_BIN="$(command -v godot)" sh tools/smoke/fault_injection.sh`: exit 0. Output: cases 1-8 all `observed exit` equal to expected with the expected diagnostic found; case 4 showed the in-script `PASS` verdict but failed through the wrapper's engine-error gate on `Node not found: "NoSuchNode"`; isolation verified (live `src/boot/` and `scenes/` unchanged, no `.godot` leaked). A second timed run finished in 39 s.
5. `GODOT_BIN="$(command -v godot)" sh tools/smoke/run_boot_smoke.sh`: exit 0. Output ended with `[boot-smoke] PASS: M0 shell boots, hands off and loads the DriveLab-backed practice scene` and `[run-boot-smoke] PASS`. This was a cold archive with no `.godot/`.
6. `GODOT_BIN="$(command -v godot)" sh tools/smoke/run_boot_smoke.sh --expect-failure`: exit 1, with the intentional `--expect-failure requested` marker, matching the README.
7. Base reproduction: extracted `git archive f66b99e` into a fresh directory with no `.godot/`, then ran its `tools/smoke/run_boot_smoke.sh`: exit 1 with `SCRIPT ERROR: Parse Error: Could not find type "DriveLab"` and `Failed to load script "res://tools/smoke/boot_smoke.gd"`. This reproduces the reported cold-cache failure and confirms the candidate's import fix addresses it.
8. Relative `--project` runs:
   - `cd tools/practice_flow_lab && ROADSTORM_GODOT=... sh run_practice_flow_lab.sh --project ../..`: exit 0, `CHECKS_TOTAL=36 CHECKS_FAILED=0` plus the control's `CHECKS_FAILED=1`.
   - `cd tools/drive_lab && ROADSTORM_GODOT=... sh run_validation.sh --project ../..`: exit 0, `DRIVE_LAB_SUMMARY {"cases":17,"checks":5440,...,"pass":true}`.
   - `cd tools/smoke && GODOT_BIN=... sh run_boot_smoke.sh --project ../..`: exit 0, `PASS`.
9. `ROADSTORM_GODOT=... sh tools/drive_lab/run_validation.sh`: exit 0. `DRIVE_LAB_SUMMARY` 17 cases/5440 checks, 0 failed; bad-config fixture 99/99 pass; deliberate failure probe rc 3 with `pass:false`.
10. `ROADSTORM_GODOT=... sh tools/practice_flow_lab/run_practice_flow_lab.sh`: exit 0. Pass case `PRACTICE_RESULT` 36 checks/0 failed; deliberate failure proof exited nonzero with `CHECKS_FAILED=1`.
11. Road strip lab, private copy of the candidate under the archive's ignored `work/`: `godot --headless --path <copy> --import` exit 0; `validate_road_strip_lab.gd` exit 0 with `ROAD_STRIP_LAB_SUMMARY {"cases":5,"checks":158,"failed":0,"pass":true}`; `failure_probe.gd` exit 3. These match the README claims exactly.
12. Road strip seam lab, same private copy: `validate_road_strip_seam_lab.gd` exit 0 (22/22 checks); `failure_probe.gd` exit 3. Confirms the README's removal of `--quit-after 1` did not break the documented commands.
13. Locking micro-tests against the exact new pattern:
    - Raw `sh -c '/usr/bin/lockf 9 && exec sleep' 9>>file` held the lock: a second acquisition blocked until its 2 s bound (exit 124).
    - `env ... gtimeout ... sh -c '"$1" 9; shift; exec "$@"' ... 9>>lock` preserved fd 9 and held the lock; second acquisition blocked (exit 124).
    - `lockf 9` itself returned immediately after acquiring, as the implementation assumes.
    This confirms timeout covers lock acquisition and engine execution, and the advisory lock is held across the exec into Godot.
14. Cancellation tests:
    - Started `tools/drive_lab/run_validation.sh --timeout 90` directly, sent `TERM` to the script during import: runner exit 143, log printed `cancelled after reaping engine children`, no stray `Godot`/`timeout` process remained, staging directory removed.
    - Same for `tools/practice_flow_lab/run_practice_flow_lab.sh`: runner exit 143, cancellation message, no leftover scratch or engine process.
15. Watchdog test: `tools/practice_flow_lab/run_practice_flow_lab.sh --timeout 1`: import was killed, status 124, script exited 1 (`headless import failed (status 124)`), no stray process. Confirms the per-call watchdog bounds an engine call and releases cleanly.
16. `shellcheck -s sh` on the four changed shell scripts: only informational/pre-existing findings (SC1007 `CDPATH=` idiom, SC2016 single-quoted inner script, SC2086 `$SHA_CMD` word splitting, SC2329 trap functions). No new error-class findings.

No command was run that mutates Git state. All scratch directories created by these runs were removed afterwards. The live repository had one pre-existing unrelated modification (`.github/workflows/zai-code-review.yml`) that this review did not touch.

## Capability limits

- Text-only review: audio output, visual rendering, display/GPU behavior and physical input were not verified. Headless runs use dummy display/audio drivers by design.
- Hosted GitHub Actions was not executed or observed. The new fault-injection step was validated locally with the same command shape (`timeout -k 10 300 sh tools/smoke/fault_injection.sh`), but CI runner timing and the downloaded Linux editor binary were not exercised.
- Publisher archive digests were not re-downloaded. Engine identity evidence is the version string plus a local SHA-256 equal to the repository-recorded `editor_sha256`, which the pin file records as a publisher-verified archive member.
- Windows/Linux export targets, signing/notarization and platform launches are outside this review.
- The full `ci.sh all` matrix and export suite were not rerun; this review targeted the changed files and their direct entry points.

## Findings

### Implementation defects

None confirmed. Every specified behavior was reproduced successfully on the pinned engine: cold-checkout boot smoke, per-case expected exit plus diagnostic for all eight fault cases, relative `--project` resolution, lock acquisition under one watchdog, descendant/process-group cancellation with exit 143 and cleanup, and the independent 1 mm/shorter-chord/floor validator checks.

### Minor findings and optional improvements

1. **Minor, documentation drift.** `tools/smoke/README.md` still describes the pre-fix wrapper. Line 21 says it "runs the check headless and captures stdout and stderr", omitting the new private-copy import and the required completion marker; lines 52-80 describe the fault harness as verifying only that the check exits nonzero, omitting the new expected-diagnostic requirement. `docs/SETUP.md` was updated for the new behavior, but this tool-level README was not. Runtime impact: none; documentation impact: a reader of the supported entry point gets an incomplete description. Recommend updating the numbered steps and the fault-injection paragraph.
2. **Minor, stale comment.** `tools/drive_lab/run_validation.sh:17` still says the shared lock uses `` `/usr/bin/lockf -k` ``, while the implementation at lines 150-158 acquires an inherited file-descriptor lock with `"$lockf_bin" 9` and no `-k` (`-k` is implied for the fd form per the macOS `lockf(1)` man page). The README was corrected; this header comment was not. No runtime impact.
3. **Minor robustness, touched file.** `tools/smoke/fault_injection.sh` invokes `python3` inside `inject_setting_change()` (line 112) and `inject_runtime_error()` (line 150) without checking interpreter availability or the helper's exit status. If `python3` is missing, the snapshot is left unmodified and the affected case is reported as a misbehavior instead of the documented exit 2 ("harness could not run"). Suggest a `command -v python3` setup check and `|| die 2` on injection failure. This pattern predates the PR; low priority.
4. **Optional, scratch location.** `tools/smoke/run_boot_smoke.sh:108` creates its scratch parent under `$DEFAULT_PROJECT_DIR/work` (the checkout containing the wrapper), not under `$PROJECT_DIR/work`. Running the wrapper from a read-only checkout with `--project <writable-snapshot>` fails at `mkdir -p` even though the target project is writable. Using the tested project's `work/` tree, or documenting the constraint, would make `--project` more robust. This preserves the intended no-`/tmp` scratch behavior.
5. **Optional, redundant import cost.** `tools/smoke/run_boot_smoke.sh:117-122` calls `ci.sh ... import`; `ci_prepare_copy` already imports a freshly copied project, and `cmd_import` imports it again. Each fault case therefore pays two imports. The local eight-case run still completed in 39 s against the CI's 300 s bound, so this is performance only. The wrapper could reuse the prepared copy or skip the second import.
6. **Optional, test strength.** `tools/road_strip_lab/validate_road_strip_lab.gd:315-335` bounds each main-fixture sliver displacement by `min(OVERLAP_MAX_M, 25% chord)` and the floor, but never asserts the documented 1 mm maximum is actually reached when the chord is long (there `cap == OVERLAP_MAX_M`). The 2 mm asymmetric fixture does assert 0.5 mm exactly, so the 25% cap is independently exercised; the 1 mm value itself remains an upper-bound-only assertion. If the intent is to prove the policy reaches 1 mm, add a near-equality assertion in the long-chord fixture.

### Missing evidence (not verified)

1. **Hosted CI execution.** `docs/STATUS.md` states "Hosted CI runs the eight-case fault suite and checks each expected diagnostic." This review could not observe a GitHub Actions run. The workflow step exists and actionlint passes; local execution passed in 39 s versus the 300 s outer bound. CI runner timing and the digest-verified Linux editor path remain unexercised here.
2. **Audio/visual claims.** `docs/STATUS.md`'s note that "the known headless audio shutdown warning was still reproducible" was not reproduced in this review's logs (only the accepted nested-`project.godot` import warning and engine `ObjectDB` leak warnings appeared). Text-only review cannot settle audio behavior.
3. **Publisher digest re-verification.** Local engine identity was checked against the repository-recorded `editor_sha256` only; the publisher's release archive was not downloaded or re-hashed in this review.
4. **Full release matrix.** `ci.sh all`, exports, capture readiness and platform launches were not rerun; they are outside the changed-file scope.

## Verified behavior summary

| Scope item | Result |
| --- | --- |
| Private-copy import on a cold checkout | Reproduced base failure (parse error, exit 1); candidate wrapper exits 0 with the completion marker |
| Private `HOME`/`TMPDIR`/`XDG` in the wrapper and labs | Implemented and exercised; no ambient cache writes observed |
| Required `[boot-smoke] PASS:` completion marker | Enforced after the engine-error gate and zero-exit checks; missing marker is a failure |
| Engine-error gate | Case 4 demonstrated an in-script PASS overridden by an `ERROR:` line; gate fired |
| Fault scratch under repository `work/` | Both smoke scripts now create scratch there; isolation fingerprint and `.godot` leak checks pass |
| Per-case expected exit + expected diagnostic | All eight cases matched on both axes |
| Relative `--project` resolution | Practice flow, DriveLab and boot wrapper all pass with relative paths |
| Lock acquisition and one watchdog | Micro-tests confirm fd lock is held across exec and bounded by `timeout` |
| Descendant signalling and cancellation | TERM during import produced exit 143, group reaped, no stray processes, scratch removed |
| Independent 1 mm, shorter-chord and floor checks | Validator reports 5 cases/158 checks passing; 2 mm fixture requires 0.5 mm on both sides; 0.2 mm fixture requires no sliver |
| CI fault-injection step | Workflow step present, actionlint clean, local equivalent passes |

## Verdict

**pass**. No confirmed implementation defect was found in the audited changes. The findings above are minor documentation/robustness items and optional improvements; the hosted-CI and audio/visual items are missing evidence rather than negative results. The PR's stated fixes were reproduced independently on the pinned engine, including the original cold-checkout failure and its resolution.

## Scoped recheck of 7931f50

- Candidate commit: `7931f507f62a6d35d257eb0b35a1ebdbb3db077c` (PR #4 head).
- Base: `606b7d9f3c5187191bbfe6e9d7b274fb88f7c6d5`.
- Immutable source archive: `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/pr4-recheck-longcat-20261128/source`.
- Repository used for `git show`/`git diff` only: `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm`.
- Environment: `/opt/homebrew/bin/godot` reports `4.7.2.stable.official.ed1daf0bf`; `python3` is Python 3.15.2.
- Verdict: **pass**.

### Correction scope check

`git diff --stat 606b7d9..7931f50` reported 5 files, 20 insertions, 11 deletions, matching the stated correction scope. Each of the five changed files in the archive (`tools/smoke/run_boot_smoke.sh`, `tools/smoke/fault_injection.sh`, `tools/smoke/README.md`, `docs/SETUP.md`, `tools/drive_lab/run_validation.sh`) was byte-identical to `git show 7931f507...:<path>`.

### Commands run and outcomes

1. `sh -n tools/smoke/run_boot_smoke.sh tools/smoke/fault_injection.sh tools/drive_lab/run_validation.sh` from the archive root: all three parsed without error.
2. Missing-`ci.sh` preflight, staged under the archive's ignored `work/` tree (the parent did not exist, so `mkdir -p work` preceded the requested `mktemp`): a tar snapshot excluding `./.git`, `./.godot`, `./work` was extracted to the stage, `tools/ci/ci.sh` was renamed to `ci.sh.hidden`, and `GODOT_BIN="$(command -v godot)" sh tools/smoke/run_boot_smoke.sh` was run inside the stage. Observed: `[run-boot-smoke] FAIL: '<stage>' has no tools/ci/ci.sh`, `exit=2`. The stage directory was removed afterwards.
3. `timeout -k 10 300 env GODOT_BIN="$(command -v godot)" sh tools/smoke/fault_injection.sh`: `exit=0`. Output: `summary: 8/8 cases behaved as expected` and `PASS: fault-injection verification`. All eight observed exits matched their expectations with the expected diagnostics; case 4 kept its in-script `[boot-smoke] PASS` verdict and failed through the wrapper's engine-error gate on `ERROR: Node not found: "NoSuchNode"`; the harness reported `isolation verified: live src/boot/ and scenes/ are unchanged and no cache leaked into the checkout`. Afterwards `work/` was empty and the archive had no `.godot` directory.

### Observations

- `tools/smoke/run_boot_smoke.sh` checks `$DEFAULT_PROJECT_DIR/tools/ci/ci.sh`, which matches the import invocation at its step 2 (`sh "$DEFAULT_PROJECT_DIR/tools/ci/ci.sh" --project "$PROJECT_DIR" ... import`), so `--project` still selects the checked project while the entry-point requirement applies to the wrapper's own checkout. A missing entry point yields exit 2 rather than exit 1, as intended.
- `tools/smoke/fault_injection.sh` gains an early `command -v python3` guard and `|| die 2` on both injection helpers, so a missing interpreter or failed injection is reported as the harness being unable to run (exit 2). Its snapshot-level `ci.sh` check also fires before any case, so a snapshot lacking the entry point cannot be reported as a misbehaving case.
- `tools/drive_lab/run_validation.sh`'s header now describes the shared lock as `/usr/bin/lockf` on an inherited descriptor, matching the implementation.
- Residual minor documentation wording, pre-existing and not introduced by this correction: `tools/smoke/README.md` still introduces the fault harness as verifying that the check exits nonzero, without naming the per-case expected diagnostic; `docs/SETUP.md` does state that the harness verifies the expected exit status and diagnostic. No runtime impact.

No file other than this report was modified, no scratch directory was left behind, and no Git state was mutated. The untracked `tools/road_strip_seam_lab/fixtures/` that appeared in the shared checkout during this window came from another concurrent agent and was not touched.
