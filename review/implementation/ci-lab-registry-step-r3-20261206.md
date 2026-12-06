# J14 round-3 CI recheck

Read-only review of `work/agents/ci-integrate3/source/` (fix against `1a547df`, integrated on `bfe2ee8`). Citations below are relative to that source tree unless prefixed `work/`. No Godot, `ci.sh`, network, agents, or HOME changes.

## Requested checks

- **(a) I4 resolved.** Global `--in-place` is refused with `ci_die` (exit 2) before engine discovery (`tools/ci/ci.sh:549-554`), and a second equality check refuses a project-copy that is the checkout before any override write (`:1689-1694`). Override creation remains confined to `CI_PROJECT_COPY` (`:1987-1994`). Regression cases check exit 2/message and absence of `override.cfg` (`tools/ci/tests/run_tests.sh:723-736`).
- **(b) Case-173 workaround is honest.** The sole job-level condition is on `labs-extended`, explicitly documented as sitting above export-preparation because the self-test scans later jobs (`.github/workflows/ci.yml:297-310`). No test was disabled: the no-`hashFiles` and no-job-condition assertions remain (`tools/ci/tests/run_tests.sh:2187-2209`), as do export source-SA/self-test checks (`:2325-2358`). Supplied `r3-all.log:717,736` records self-test and validate PASS.
- **(c) M8 rebuttal is correct.** The eval text contains only dynamically constructed variable names; inherited values enter through `${NAME+set}`/`${NAME-}` and `${_lep_old_NAME}`, not as eval source (`tools/ci/ci.sh:1917-1951`). A scratch-only extraction round-tripped literal `$(...)` under sh, bash and dash without executing it or altering the value; unset restoration also passed.
- **(d) Schedule coverage is complete.** Nightly trigger is present (`.github/workflows/ci.yml:27-40`); no job carries a schedule exclusion. Push/PR run checks, content-contracts, export-preparation, dependent native-headless and contract-suites; only the documented optional extended matrix is skipped (`.github/workflows/ci.yml:52,308-310,371,405,667-680`). Content-contracts and quarantine remain intentionally non-blocking, not silently skipped (`:375,313`).
- **(e) grip_drift_full is well formed.** `tools/ci/labs.list:279` has seven fields, a valid id/tier/timeout/exit, an existing script and a compilable ERE. The summary printer emits checks, failed, pass and full mode in exactly the marker's order (`tools/grip_drift_comparison/grip_drift_lab.gd:203-242`); failed/pass=false, zero-check and quick-mode samples do not match, while a passing full summary does. Exit 1 independently rejects a failing run.
- **Linux caveat and control probe are disclosed.** `tools/ci/README.md:361-373` labels Linux unverified, and `tools/ci/ci.sh:2069` sends the control engine log to the private run directory; supplied logs show that argument (`work/agents/ci-registry/logs/r3-fast.log:12`).
- **Static validation:** `bash -n`, `sh -n` and actionlint passed. Python parsed all 219 rows with unique ids, valid fields, existing scripts and valid regexes (fast 111, extended 84, quarantine 11, desktop 13). ShellCheck warnings were limited to existing unused-variable noise and eval-related false positives (`scratch/shellcheck.txt`).

## Important findings

None.

## Minor findings

- **N1. “Before any write” is overstated.** `CI_OUT` is created at `tools/ci/ci.sh:528` before the refusal at `:552`, so a nonexistent custom `--out` directory can still be created. The real checkout's `override.cfg` remains protected; narrow the comment/claim or move the guard earlier.
- **N2. The checkout-equality guard has no direct regression case.** The new cases exercise `--in-place` (`tools/ci/tests/run_tests.sh:723-736`), not the independent `CI_PROJECT_COPY = CI_PROJECT` branch (`tools/ci/ci.sh:1690`). The guard is correct by inspection, but the “two new cases” do not cover both refusal paths.
- **N3. Case 173 encodes job ordering rather than job scope.** Its awk never stops at the next job (`tools/ci/tests/run_tests.sh:2203`), making source order a permanent requirement. The workaround is disclosed and currently effective, but bounding the assertion to export-preparation would remove this coupling.

Verdict: APPROVED WITH MINOR FINDINGS. I4 is resolved, the M8 rebuttal is correct, the case-173 guard remains effective, nightly coverage is complete, and the new grip-drift row cannot marker-pass a failing run.
