# DeepSeek v4 pro review rounds, CI reliability: R7, export lock, self-test logs and lab shards (2026-12-07)

## Round 1

Reviewed `work/agents/cv4/ci.diff` (13 files) applied to `source/` (base c951beb),
against `base/`, the evidence doc, and `ci-reliability/logs/` (check3 + es-tests
before-watchdog-fix). No files edited; no Godot/builds/network/agents run.

## Findings

No important findings.

- minor — `tools/ci/lib/common.sh:1281` `CI_EXPORT_ENGINE_LOCK_WAIT` is not
  validated as a non-negative integer before `flock -w`/`lockf -t` (the
  destination `CI_EXPORT_LOCK_WAIT` is, `ci.sh:3056-3057`). A non-numeric value
  fails closed as `reason=lock-timeout`, but with a misleading "timed out after
  abcs" message. No caller uses a non-numeric value.
- minor — `tools/ci/ci.sh:1616` `--shard=` (and `--shard ""`) sets `_labs_shard=""`,
  which `ci.sh:1640` treats as "no shard" instead of rejecting. Inconsistent with
  the other invalid forms (`0/5`, `2`, `a/b`, ...) which exit 2. Harmless: the
  workflow and self-test never emit it.
- minor — `tools/ci/ci.sh:1739` the `ci_labs_select` header comment still lists
  three args and omits the new `<shard>`. Cosmetic; the sole call site passes four.

## Verification (checked, not re-run)

- Lock fd handling: fd 6 opens only after the symlink/non-regular refusal and an
  append-probe; every failure branch either never opens it or `exec 6>&-` before
  returning 1. Export is reached only after a successful take (`ci.sh:3327`),
  released unconditionally at `ci.sh:3329` before the exit check, and fd 6 is in
  `_CI_LOCK_HELD` so the watchdog child (`common.sh:247`) and the EXIT/`_ci_handle_signal`
  traps close it. `lockf -s -t N fd` is valid on macOS (man-confirmed); `flock -x -w N 6`
  on Linux. No path runs the engine without the lock; no held-lock success.
- R7 narrowness: `ci_is_jolt_physics_warning` (all five shapes) is unchanged; the
  allow entry is a `^...$`-anchored exact copy of the observed message (`logs/`
  grep matches byte-for-byte, incl. `Waiting for jobs to become available...`).
  The other four shapes, and a job-system line missing that text, stay fatal
  (self-test 143/144; warning_watch classifies over UNEXPECTED only). `jolt_job_waits=`
  is a separate substring count, reporting-only.
- Sharding: `ci_labs_shard_valid` rejects `0/5 6/5 2 /5 2/ a/b 1/0 01/5 1/5/2`
  (self-test 130-138). LPT assign over `LC_ALL=C sort -k2,2nr -k1,1` is
  deterministic and filter-independent (tier rows recorded before `--filter`).
  check3 `shard/partition.txt`=PARTITION-OK, union==all (95 rows, no dupes). An
  empty unfiltered shard cannot silently pass (`ci.sh` fails "no registered lab
  matches ... an empty selection is not a pass"). Workflow `shell: bash` array
  expansion under `set -u` is safe (bash>=4.4); quarantine leg passes no `--shard`.
- Self-test retention: output kept in `$CI_LOG_DIR/tooling-selftest/` (subdirectory,
  so `ci_prune_logs`'s top-level `rm -f` never reaches it); fresh-path check plus
  fail-closed `reason=log-unavailable` if unwritable. Pass/fail semantics otherwise
  unchanged.
- Tests vs old code: `es-tests-before-watchdog-fix.log` shows "the engine export
  lock is still held after the runner returned" FAIL before the `exec 6>&-`
  watchdog fix, i.e. the stated reason. Suites pass on the new tree (344/344;
  330/330 under sh and dash), matching the evidence.

## Evidence accuracy

Check3 logs match the doc: `run_tests.sh` 344/344, three `ci.sh all` PASS,
export-smoke 330/330 (sh and dash), labs-fast 117/117, runtime-error-gate 7/7.
The R7 message text in the logs equals the allow entry.

VERDICT: PASS
