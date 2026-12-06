# Roadstorm Racer CI Recheck

Read-only recheck of `work/agents/ci-integrate2/source/` against round 1 and `fix-r2.diff`. No Godot, `ci.sh`, network, agents, `HOME` changes, or writes outside this report/scratch.

## Round-1 findings

- **I1 resolved for normal scratch-copy runs.** Per-lab `override.cfg` is written under `CI_PROJECT_COPY` (`tools/ci/ci.sh:1969-1976`), removed after the engine exits (`:2071-2076`), and a pre-run probe requires two distinct isolated directories different from the default (`:2087-2125`; `tools/ci/scripts/labs_judge_probe.gd:25-27`). Worker evidence records distinct macOS paths and cleanup (`work/agents/ci-registry/logs/r2-fast.log:18`).
- **I2 resolved.** Registry validation rejects 124 and exits above 128 (`tools/ci/ci.sh:1779-1787`); the judge rejects those actual statuses before comparing expectations (`:2186-2194`). The summary-then-hang proof checks both expected 0 and the observed kill status (`:2280-2286`), and the worker observed exit 143 judged `signal-or-timeout` (`work/agents/ci-registry/logs/r2-deliberate.log:53-54`).
- **I3 resolved.** Every Python invocation in the release suite now uses `-I -B` (`tools/release_package/run_tests.sh:29-30,38,49,54`), so isolated mode cannot re-enable checkout bytecode writes.
- **M1/M3/M4/M5 resolved.** Empty selections fail before `--list` returns (`tools/ci/ci.sh:1664-1674`); per-run `labs-run-XXXXXX` directories replace shared selection/output paths (`:1654-1655,1756-1759,2012`); the final combined extended run passed 83/83 (`work/agents/ci-registry/logs/r2-extended.log:377,462-464`); workflow/help comments now match the schedule and nonzero-exit exception (`.github/workflows/ci.yml:328-341`; `tools/ci/ci.sh:106-113`).

## Important findings

### I4. `labs --in-place` writes `override.cfg` into the real checkout and can leave it there

- Global `--in-place` sets `CI_PROJECT_COPY="$CI_PROJECT"` (`tools/ci/ci.sh:568-572`), and `cmd_labs` does not reject that mode (`:1677`).
- `ci_labs_override_write` then creates `<checkout>/override.cfg` (`:1969-1976`); `ci_labs_override_remove` deletes that same path after each lab (`:1979-1980`).
- The signal/EXIT traps only stop watchdogs and clean the version probe (`tools/ci/ci.sh:47-50`; `tools/ci/lib/common.sh:125-149`), so interruption between write and remove leaves a real checkout file behind. This violates the scratch-only guarantee at `tools/ci/ci.sh:4-6` and the requested interrupted-run safety. Reject `--in-place` for `labs`, or make isolation unconditional.

## Minor findings

- **M6. Linux user-dir behavior is plausible but not disclosed as unverified.** The non-Darwin path assumes `XDG_DATA_HOME + custom_user_dir_name` (`tools/ci/ci.sh:1938-1945,2032-2035`), and the pre-run probe will fail closed if wrong. However, the README states the Linux result as fact (`tools/ci/README.md:361-365`) while supplied worker logs only demonstrate macOS (`work/agents/ci-registry/logs/r2-fast.log:18`). Label Linux unverified until a hosted run.
- **M7. The proof still does not exercise strict-warning or Jolt-warning judgment.** It covers missing marker, exit mismatch, timeout/signal, engine errors, and positive controls (`tools/ci/ci.sh:2264-2297`), but not the two warning branches at `:2200-2206`.
- **M8. The environment save evaluates inherited values.** `ci_labs_env_push` interpolates old `TMPDIR`/`XDG_*` values into `eval` (`tools/ci/ci.sh:1914`), so a value containing `$(...)` is command-substituted while being saved and restored altered (`:1924-1928`). Impact is low because it requires control of the invoking environment, but the safety comment at `:1902-1905` is too strong.

## Other requested checks

- **Interruption/data safety:** default runs do not modify the source checkout or the developer's existing profile; a killed run can leave the scratch `override.cfg` and a namespaced `roadstorm-ci-labs/<run>/` directory, as disclosed at `tools/ci/README.md:370-373`. A foreign `override.cfg` in the scratch copy is refused (`tools/ci/ci.sh:1986-1995`). The `--in-place` exception is I4.
- **Self-checks can fail:** `ci_labs_proof_case` fails on an unexpected PASS or wrong reason (`tools/ci/ci.sh:2219-2233`); the deliberate registry exits 1 after correctly failing two bad labs (`work/agents/ci-registry/logs/r2-deliberate.log:58-66`).
- **Workflow parity:** push/PR still run `checks`, `content-contracts`, `export-preparation`, dependent `native-headless`, and `contract-suites`; only the new extended matrix is skipped (`.github/workflows/ci.yml:52-56,301-304,339-343,602-615,704-713`). The new fast step is additive (`:148-149`).
- **Runtime-gate interaction:** the integrated `runtime_error_gate.sh` is byte-identical to current main and retains the scoped `test --filter tools/smoke/boot_smoke.gd --require-tests` cases (`tools/ci/scripts/runtime_error_gate.sh:74-82,388-391`); labs run as a separate earlier step, so no conflict was found.
- **Static validation:** `bash -n`/`sh -n` passed; `actionlint .github/workflows/ci.yml` passed. ShellCheck reported existing/info noise and eval-related warnings in the new environment helpers (see M8), with no additional important static defect. Python parsed 218 unique entries with no missing scripts or invalid regexes: fast 111, extended 83, quarantine 11, desktop 13.

Verdict: CHANGES REQUESTED. One important finding remains: I4 (`labs --in-place` can leave `override.cfg` in the real checkout after interruption). Round-1 I1-I3 are resolved for default scratch-copy runs; no failing-lab false PASS or workflow skip was found.
