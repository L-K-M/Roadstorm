Coordinator route attribution: Vibe invocation: `zai-glm-5-3-flash`.

# Independent final review: CI watchdog candidate (resume-ci-watchdog-safe)

Reviewer: GLM 5.3 Flash via Vibe, as instructed. Review date: 2026-12-05.

## Scope and method

Static review only, per task constraints: reading, hashing and diffing. No
tests were executed, no signals were sent, no process scans were run, no
ShellCheck was invoked, no Git writes or checkouts were made, no HOME or
CODEX_HOME changes, no /tmp use, no agents or training. The quarantined file
`work/agents/resume-ci-watchdog/source/tools/ci/tests/watchdog_cleanup.sh`
was never read, listed, copied, executed or searched; no command in this
review touched that path.

Compared:

- candidate: `work/agents/resume-ci-watchdog-safe/source/tools/ci/{lib/common.sh, ci.sh, tests/watchdog_safe_test.sh, tests/run_tests.sh}`
- tracked originals: `tools/ci/lib/common.sh`, `tools/ci/ci.sh`, `tools/ci/tests/run_tests.sh`
  (verified clean working tree via `git status --porcelain -- tools/ci`,
  so the working-tree files equal the committed originals)
- `work/agents/resume-ci-watchdog-followup/REPORT.md`, read in full and
  checked claim by claim against the source.

## Exact hashes (SHA-256)

Candidate (after):

| File | SHA-256 | Lines |
|---|---|---|
| `lib/common.sh` | `5505decbd7d3eb03c571162817c673ea02a3a4436cee5a3fc0017c2beef79b3a` | 1764 |
| `ci.sh` | `34587ed17b2d762dbcd1c82108af599e7076dbfe007ce119a172cb8f8b025e0a` | 2647 |
| `tests/watchdog_safe_test.sh` | `cdde8efc98b4dfd7216f440fdc22d06403c8676bb709bf4b6d389b08713926b3` | 317 |
| `tests/run_tests.sh` | `de59a150884e5ee62293d7f33cf527df128e00af5effeda6c490ebf7fbc9fa99` | 4785 |

Tracked originals (before), tree clean at commit `d356c8c`:

| File | SHA-256 | Git blob |
|---|---|---|
| `tools/ci/lib/common.sh` | `2a485b957a0da7f747f8d1ec917319d11efe3f853c6d02caabdb29c3f3d93ea5` | `4f2d58b6` |
| `tools/ci/ci.sh` | `61199de8a19125bac1da35cfe9092e483432a8ef49c15a1bb600ee2e2787911c` | `1dbc8f21` |
| `tools/ci/tests/run_tests.sh` | `4f1b61f41db75e70b4c906f268b2756f3e41cbdb2875365454e5349f89325d40` | `d7c93d24` |

Reviewed report: `work/agents/resume-ci-watchdog-followup/REPORT.md`,
SHA-256 `e1c3a07732cbd293185507eecdd325ac069d1e60c4a460dce33f627ebf6236d0`.

## What the candidate changes

### `lib/common.sh` (diff: 172 lines)

- New watchdog lifecycle: `_ci_start_watchdog`, `_ci_stop_watchdog`,
  `_ci_watchdog_state_running`, globals `_CI_WATCHDOG_PID`,
  `_CI_WATCHDOG_STOP`, `_CI_WATCHDOG_BUSY`. The watchdog is a direct child
  running a subshell that closes lock descriptors first (`_ci_close_lock_fds`),
  traps HUP/INT/TERM to kill and reap its current sleep child, rechecks the
  state file after every sleep and immediately before each target signal,
  sends TERM, waits a grace period, rechecks, then KILL.
- `ci_run_bounded` and `ci_run_godot` now use this lifecycle instead of an
  anonymous `( sleep; kill; sleep; kill ) &` watcher. Grace periods (2 s and
  3 s) and the signal schedule are unchanged from the tracked originals.
- `_ci_stop_watchdog`: guarded by `_CI_WATCHDOG_BUSY`, writes `stop` to the
  state file before signalling, TERMs and reaps the watchdog, then removes
  the state file.
- `ci_find_godot` no longer calls `ci_run_bounded` inside command
  substitution; it redirects to a private `mktemp` file under `CI_OUT`,
  preserves the bounded exit status, reads the first line, and removes the
  file on every path. New `_CI_GODOT_VERSION_TMP` and
  `_ci_cleanup_godot_version` support trap-time cleanup.

### `ci.sh` (diff: 2 hunks)

- New global traps right after sourcing `lib/common.sh`: EXIT calls
  `_ci_stop_watchdog; _ci_cleanup_godot_version`; HUP/INT/TERM do the same
  and exit 129/130/143 respectively.
- Export-worker traps (after locks are held, `ci.sh:2359-2360`) prepend
  `_ci_stop_watchdog; _ci_cleanup_godot_version` to the existing
  `_ci_close_report_fd; _ci_close_lock_fds` ordering and keep exit 130.
  Ordering is correct: watchdog stop happens before lock/report teardown.

### `tests/watchdog_safe_test.sh` (new file)

Hermetic regression with three worker modes (interrupted discovery, normal
discovery, lock/status). Signals only its own direct child captured as `$!`;
mocks signals aimed at the fake writer or its supervising subshell; wraps
`sleep` (capped at 3 s) and `wait` (delegates to the real builtin and logs
the reaped status). Requires a private absolute `TMPDIR`, never defaults to
/tmp, redirects XDG dirs, and cleans its private directory on exit.

### `tests/run_tests.sh` (diff: one hunk)

Single hook added immediately before the existing bounded-execution case:
`expect_case ... env TMPDIR="$WORK_DIR" sh "$TESTS_DIR/watchdog_safe_test.sh"`.
`expect_case` semantics checked; `TESTS_DIR` and `WORK_DIR` are defined in
the suite; no other changes; no reference to the quarantined legacy test
anywhere in the candidate tree or tracked `tools/ci` (verified by grep over
both roots, which excluded the quarantine path).

## Findings

### F1 (minor, latent): install-templates trap shadows the new global traps

`ci.sh:861` sets `trap 'rm -rf "$_stage"' EXIT INT TERM` inside
`cmd_install_templates` and never restores the global traps. For the rest of
that invocation, EXIT/INT/TERM no longer call `_ci_stop_watchdog` or
`_ci_cleanup_godot_version`.

Currently benign: `install-templates` sets `CI_NEEDS_GODOT=0`
(`ci.sh:542`), so no engine discovery or version capture file exists in that
invocation, and the function performs no bounded calls after the trap is
set. The shadow dies with the process (one command per ci.sh invocation).
It is a latent hazard: any future bounded call added to that subcommand
would silently lose the watchdog-stop safety net. Recommend restoring the
global traps when `cmd_install_templates` returns.

### F2 (residual, documented): stale-PID window in normal completion

Between the parent's `wait "$_pid"` return and the `stop` write in
`_ci_stop_watchdog`, the watchdog can pass its state check and signal a
target that has just been reaped, whose PID may in principle be recycled.
The state file narrows this window to the gap between the check and the
kill, and all kill errors are suppressed. The source comment
(`lib/common.sh:91-95`) and the follow-up report both state explicitly that
this is not an absolute PID-reuse guard. I judge this acceptable: the
window is milliseconds, the signal set is TERM/KILL to a PID the parent
itself forked milliseconds earlier, and the alternative (no state file)
is strictly worse.

### F3 (minor): watchdog state file can land in the system temp directory during discovery

`ci_find_godot` runs at `ci.sh:545`, before `ci_init_logs` at `ci.sh:548`,
so `CI_LOG_DIR` is empty during engine discovery and
`_ci_start_watchdog` falls back to `${TMPDIR:-/tmp}` for the state file.
A SIGKILLed run can leak one small file there, and the location differs
from later runs. Cosmetic; the file is removed on every cooperative path.

### F4 (pre-existing, not introduced): HUP status inconsistency

Global HUP exits 129; the export traps map HUP to 130 (`ci.sh:2360`,
unchanged from the tracked original). Not a regression of this candidate.

### F5 (test quality, minor): interrupted-discovery assertions are indirect

The test proves watchdog ownership (non-empty `trap pid=`/`stop=` log),
state-file absence, no writer signal, and reaped pinned children, but it
cannot observe an actual orphan process, and it has timing windows (5 s
readiness, 3 s sleep cap, 6 s settle). This matches the follow-up report's
own limitation statement; the design avoids the prohibited alternatives
(process scans, process-group kills).

### F6 (test fidelity, note): kill mock covers only two-argument kills

The worker's `kill()` mock intercepts only `$# -eq 2` calls. Production
code only ever sends one PID per kill, so fidelity holds today; a future
multi-PID kill would bypass the mock.

## Verification of specific review points requested

- **Signal races**: `stop` is written before the watchdog is signalled; the
  watchdog rechecks after every sleep and before each kill; the busy guard
  prevents reentry. Remaining window documented under F2.
- **Stale PID limits**: no stale-PID bookkeeping exists; the design relies
  on the parent's exact `wait` plus the cooperative state file, and says so.
  See F2.
- **Normal and interrupted discovery**: normal discovery keeps the bounded
  call in the main shell (fixed), preserves first-line parsing, and now
  preserves the bounded exit status, which the old `... | head -n 1`
  pipeline masked (an improvement). Interruption during discovery is
  covered by the global traps and by the new test's discovery mode.
  I confirmed by grep that no `$(ci_run_bounded ...)` or
  `` `ci_run_bounded ...` `` command substitution remains in any of the
  four candidate files.
- **Export writer lock inheritance**: verified in source. `ci_run_godot`'s
  engine child intentionally keeps the export lock descriptors
  (`lib/common.sh`, comment above the run), `ci_run_bounded`'s child and
  the watchdog close them via `_ci_close_lock_fds`, and the parent retains
  fd 9 and `_CI_LOCK_HELD`. The new test asserts both opposing invariants
  plus exact statuses (engine 23, bounded 37) and `fd9=closed` in the
  watchdog sleep.
- **All trap overrides**: exactly three trap sites exist in the candidate
  `ci.sh` (global 46-49, install-templates 861, export 2359-2360) plus the
  watchdog's own trap in `lib/common.sh:133`. All were examined; only 861
  shadows the new globals (F1).
- **Canonical test hook**: verified as described above; placed inside
  section 7 before the existing bounded case, with a hermetic `TMPDIR`.

## Critical review of the follow-up report

- The four "after" hashes in the report match the files I hashed exactly.
  The `run_tests.sh` "before" hash equals the tracked original, consistent
  with that file receiving only the hook. The other three "before" hashes
  are earlier candidate states I could not independently verify; that is an
  evidence limit, not a discrepancy.
- The export-lock claim is correct and the prior reviewer's claim was
  wrong: the engine/writer child does inherit the lock descriptors by
  design, the exporting parent retains them, and the watchdog closes them.
  I verified this in the source independent of the report's probes.
- The report honestly discloses that the orphan was not directly reproduced
  under the single-PID signalling model (only the ownership gap was), that
  the full canonical suite was not run, that reaping evidence is delegated
  `wait` rather than process-table inspection, and that signals to the fake
  writer are mocked. These disclosures are accurate as far as I could
  verify statically.
- Omissions: the report does not mention the install-templates trap shadow
  (F1) or the discovery-time state-file location fallback (F3). Both are
  minor but belong on record.
- Claims I could not verify without running checks: ShellCheck cleanliness
  of the new test, and the Bash 3.2 / Dash PASS results. I did not run
  them (checks prohibited); treat them as unverified by this review.

## Evidence limits of this review

Everything above is static: file reads, unified diffs, SHA-256 hashing,
grep, and read-only Git queries (`git status`, `git ls-files`,
`git log`). No candidate or suite was executed; behaviour claims about the
candidate rest on source reading plus the follow-up evidence, which I did
not re-run. The tracked originals were confirmed clean in the working tree,
so the diffs are against the committed state.

## Verdict

**PASS.** No blocking defect found. The command-substitution ownership gap
is closed at its only call site, the trap coverage is complete and correctly
ordered, the export lock inheritance semantics are preserved and now
regression-guarded, the new test is hermetic and hooked into the canonical
suite, and the follow-up report's claims check out against the source.
Recommended follow-ups, none blocking: restore the global traps after
`cmd_install_templates` (F1), and consider pinning the discovery-time
watchdog state file location (F3).
