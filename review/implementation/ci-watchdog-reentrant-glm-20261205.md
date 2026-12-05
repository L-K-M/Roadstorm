# Independent review: reentrant watchdog signal fix

Reviewer: resume-ci-reentrant-review-glm (invoked as Vibe zai-glm-5-3-flash).
Date: 2026-12-05. Static review only: no tests executed, no signals sent, no
processes scanned, no source or Git changes, HOME/CODEX_HOME untouched, no /tmp
use, no agents spawned. The quarantined `watchdog_cleanup.sh` was not read,
run, or inspected.

## Scope reviewed

- Fix tree: `work/agents/resume-ci-watchdog-reentrant/source/tools/ci/`
  (`lib/common.sh`, `ci.sh`, `tests/watchdog_safe_test.sh`)
- Baseline tree: `work/agents/resume-ci-watchdog-safe/source/tools/ci/` and its
  `REPORT.md` (safe agent report, one level up)
- Evidence: `work/agents/resume-ci-watchdog-reentrant/evidence/`
  (`wait-interruption-model.log`, `before/`, `after/`, `source-before/`) and
  `WAIT_FINDING.md`

## SHA-256 hashes (computed from the on-disk files this review)

Fix tree (`resume-ci-watchdog-reentrant/source/tools/ci/`):

```text
cee7da8337920d546ea55c05a9d5414a20ad92f3ef95ec62aed58cf4b2bc820a  lib/common.sh
f51cfb39c97645cf15d441b135906955efd43d27660f435b150961523453a6f7  ci.sh
166584419e2b65592765b7ca266309da2ad59b6711613f253280c187c27f5be1  tests/watchdog_safe_test.sh
```

Baseline tree (`resume-ci-watchdog-safe/source/tools/ci/`, current on-disk
state; identical to the fix's `evidence/source-before/` snapshot):

```text
5505decbd7d3eb03c571162817c673ea02a3a4436cee5a3fc0017c2beef79b3a  lib/common.sh
34587ed17b2d762dbcd1c82108af599e7076dbfe007ce119a172cb8f8b025e0a  ci.sh
cdde8efc98b4dfd7216f440fdc22d06403c8676bb709bf4b6d389b08713926b3  tests/watchdog_safe_test.sh
```

Evidence:

```text
9afcb92a59f729d17bb4e88cb903f4bbdd62ae7a6456e3c52176f6a906e0430f  resume-ci-watchdog-reentrant/evidence/wait-interruption-model.log
34587ed17b2d762dbcd1c82108af599e7076dbfe007ce119a172cb8f8b025e0a  evidence/source-before/ci.sh
5505decbd7d3eb03c571162817c673ea02a3a4436cee5a3fc0017c2beef79b3a  evidence/source-before/common.sh
cdde8efc98b4dfd7216f440fdc22d06403c8676bb709bf4b6d389b08713926b3  evidence/source-before/watchdog_safe_test.sh
```

Provenance checks that passed:

- The fix's "after" hashes in its REPORT.md match the on-disk fix tree exactly.
- The fix's "before" hashes match both `evidence/source-before/` and the safe
  tree's current on-disk state, so the fix's baseline is precisely the safe
  tree as it now stands.
- `evidence/before/watchdog_safe_test.log` (rc 1: "watchdog state remained
  after reentrant cleanup") and `evidence/after/watchdog_safe_test.log` (rc 0:
  "PASS (reentrant rc=143; discovery rc=143; normal discovery rc=0; engine
  rc=23; bounded rc=37; pinned children reaped; locks preserved)") match the
  REPORT's quoted output; the same PASS line is recorded for `/bin/sh`, bash,
  and dash (`watchdog_safe_test.{bash,dash}.{log,rc}`, all rc 0).
- A full recursive diff of the two `tools/ci` trees shows only the three named
  files differ; the diffs are surgical (36/24/102 diff lines) and match the
  REPORT's description. No other source was touched.

Provenance inconsistency found (in the safe agent's report, not the fix):

- The safe REPORT's "after" hashes (`d2968835...`, `52bdc17d...`,
  `d774c7c0...`) do NOT match the safe tree's current on-disk files, and its
  quoted PASS line ("signal rc=130; normal rc=23; no fake-writer signals") does
  not match the on-disk test's output format, which expects 143 for the
  signaled discovery worker. The safe tree was revised after its REPORT was
  written. The reentrant fix correctly used the newer revision as its baseline;
  the safe REPORT is stale relative to its own tree.

## The evidence model

`evidence/wait-interruption-model.log` (34 bytes, from a coordinator
direct-child shell experiment):

```text
trap
first_wait=143
second_wait=0
```

Meaning: when a trapped signal arrives while the shell is blocked in the actual
`wait` builtin, the trap runs, the interrupted first `wait` returns 143, and a
SECOND `wait` issued afterwards returns 0 once the child exits. So a signal
does not reap the child by itself; reaping needs a second wait, and the status
of an interrupted wait (128+signal) is indistinguishable from a child that
itself died of that signal.

## The fix, precisely

Compared to the safe baseline, three changes (common.sh lines from the fix
tree):

1. `common.sh:101,108-116` new `_ci_exit_on_signal <status>`: when
   `_CI_WATCHDOG_BUSY` is set it records `_CI_WATCHDOG_DEFERRED_EXIT` and
   returns; otherwise it exits with the fixed status immediately.
2. `common.sh:185-191` `_ci_stop_watchdog` now resets `_CI_WATCHDOG_BUSY=0`
   and then performs any deferred exit after the watchdog has been waited for
   and the state file removed.
3. `ci.sh:47-49` and `ci.sh:2360` route the top-level and export-worker signal
   traps through `_ci_exit_on_signal` (129/130/143 and 130 respectively). The
   EXIT traps (`ci.sh:46`, `ci.sh:2359`) are unchanged, and the export worker
   EXIT trap also closes the report and lock descriptors.

Test additions (`watchdog_safe_test.sh`): a `reentrant` worker mode installing
ci.sh's canonical traps, and a hook in the mocked `wait` wrapper that, when
`_CI_WATCHDOG_BUSY=1` and the argument is the pinned `_csw_watch_pid`, sends
`kill -TERM $$` to the worker itself, once. Assertions: worker rc 143, state
file absent, version capture absent, no normal return, at least 3 logged waits
including one that returned 143.

## Does the fix handle the evidence model?

### Defect it claims to fix: handled

The pre-fix failure mode: TERM arrives while `_ci_stop_watchdog` is running;
the nested trap calls stop (returns immediately on the busy guard) and then
`exit 143`, abandoning the outer stop before state removal. The fix's
deferred-exit design closes exactly this: the nested trap only records the
status, the outer stop completes reaping and state removal, then exits with
the recorded status; the resulting EXIT trap re-enters stop, which is now a
safe no-op (PID cleared at `common.sh:174`, state cleared at `common.sh:182`,
both helpers idempotent). The before/after evidence demonstrates the state file
leak on the baseline and its absence after the fix. I traced the deferred path
for all three entry contexts (normal flow after `wait` returns, inside the
top-level signal trap, inside the export-worker trap) and the ordering holds,
including the export-worker case where the deferred exit from inside stop skips
that trap invocation's `_ci_close_report_fd; _ci_close_lock_fds` but the EXIT
trap triggered by that exit runs the same closures (`ci.sh:2359`).

### Signal during the actual blocked wait inside stop: partially handled, no wait retry

Under the evidence model, a second signal arriving while stop is blocked in
`wait "$_csw_watch_pid"` (`common.sh:179`) makes that wait return 143, possibly
before the watchdog has exited; a second wait would return 0 after the child
exits. The fix does not issue a second wait. Consequences traced:

- Not a lingering-watchdog defect: the watchdog was TERMed at stop entry
  (`common.sh:177`) and its own `HUP INT TERM` trap (`common.sh:147`) kills its
  current sleep and exits 0; it dies on its own and is reaped by init.
- No stray target kill after parent exit: the state file is removed
  (`common.sh:180-182`) before the deferred exit, so any later
  `_ci_watchdog_state_running` recheck in the surviving watchdog fails to read
  the file and exits without signalling the target. The failure direction of a
  missing state file is "do nothing", which is safe.
- However, the comment at `common.sh:104-107` ("the outer stop performs that
  exit only after its watchdog has been reaped and state removed") is not
  strictly true in this case: the wait can be interrupted before reaping, and
  the code proceeds without retrying. Cosmetic in outcome, but the invariant as
  written is overstated.
- This is precisely what `WAIT_FINDING.md` demanded ("the production stop
  helper must retry the specific wait when a nested signal interrupts it...
  a counter/generation updated by the signal trap may distinguish an
  interrupted wait from a genuine child status"). The fix does not implement
  the retry or a generation counter, and its REPORT does not analyze the
  interrupted-inner-wait case; its limitations section covers only status
  overwriting. The requirement remains open.

The status-overwriting point is real but minor: repeated busy-period signals
overwrite the deferred status (last signal wins), and there is a micro-window
between `_CI_WATCHDOG_BUSY=0` (`common.sh:185`) and the deferred `exit`
where a new signal's trap re-enters stop, finds the still-set deferred status,
and exits with the STALE status (a TERM-deferred 143 would win over a later
INT 130). Both directions are cosmetic; conventional statuses are preserved in
all single-signal cases.

### The test vs the evidence model

The reentrant case does exercise the model on the shells tested, but not
deterministically by construction:

- The injection fires inside the mocked `wait` wrapper BEFORE
  `command wait "$@"` executes. Whether the pending self-signal is dispatched
  before entering the builtin (yielding wait rc 0, since the watchdog was
  already TERMed) or during the blocked builtin (yielding 143, the evidence
  model) depends on shell trap scheduling. The recorded PASS lines require a
  `waited <pid> 143` entry, so on `/bin/sh`, bash and dash the trap was in
  fact delivered during the blocked wait — the model was exercised there. But
  on a shell that dispatches the pending trap before entering the builtin, the
  same test would fail its `'^waited [0-9]* 143$'` assertion even with correct
  production behavior. "Deterministically interrupt cleanup" (test comment)
  holds only for shells with the observed deferral behavior.
- No assertion covers the evidence model's distinguishing consequence: there
  is no requirement of a SECOND wait returning 0 after an interrupted wait, so
  the test cannot detect the missing retry. It would pass with production code
  that never re-waits after an interruption, which is what the fix ships.
- The signal is injected at the busy point inside stop, not during an arbitrary
  outer wait. The signal-during-outer-wait model is covered by the pre-existing
  discovery case (harness TERMs the blocked worker; asserts a 143-status wait
  and subsequent reaping), which passed on all three shells.
- Repeated-signal behavior (two signals during busy, stale-status window) is
  not tested at all.

### Lock and EXIT ordering

Unchanged by the fix and verified consistent:

- Top-level traps: EXIT runs stop plus version cleanup; signal traps run the
  same plus `_ci_exit_on_signal` with the conventional status
  (`ci.sh:46-49`).
- Export worker traps (`ci.sh:2359-2360`): stop the watchdog BEFORE closing
  report/lock descriptors, exit 130; under the fix a nested signal still
  reaches the descriptor closures because they precede `_ci_exit_on_signal`
  in the trap body, and both close helpers are guarded and idempotent on the
  re-run from the EXIT trap.
- Lock ownership semantics are untouched: the writer child intentionally keeps
  the lock fds, only the watchdog closes its inherited copies
  (`_ci_close_lock_fds` in the watchdog subshell, `common.sh:126`), and the
  lock-status test case asserts writer fd9 open, parent held=9, watchdog
  fd9=closed, engine rc 23 and bounded rc 37 preserved; it passed after the
  fix on all three shells.

## Findings summary

| # | Severity | Finding |
| --- | --- | --- |
| 1 | Confirmed fixed | Premature nested-trap exit abandoning stop: deferred-exit design is correct; before/after evidence and hash chain are consistent across /bin/sh, bash, dash. |
| 2 | Residual gap (per WAIT_FINDING) | No wait retry in `_ci_stop_watchdog` when a nested signal interrupts `wait "$_csw_watch_pid"`; watchdog may be unreaped at parent exit. Outcome is fail-safe (watchdog self-terminates; removed state file suppresses any later target signal), but the `common.sh:104-107` reaping invariant is overstated and the coordinator's retry/generation-counter requirement is unimplemented. |
| 3 | Test gap | The reentrant injection precedes `command wait`, so trap-during-blocked-wait depends on shell scheduling (observed on the three tested shells, not guaranteed); no assertion of a post-interruption second wait returning 0, so the test cannot catch finding 2. |
| 4 | Minor | Repeated busy-period signals overwrite the deferred status; a signal in the window between the busy reset and the deferred exit yields the stale status. Cosmetic. |
| 5 | Documentation | The safe variant's REPORT.md after-hashes and quoted PASS line do not match the safe tree's current on-disk state; that report is stale relative to its own tree (the fix's baseline provenance is unaffected). |

## Verdict

The fix correctly and minimally resolves the reentrant premature-exit defect it
claims, with hash-consistent before/after evidence on three shells, and it
preserves lock/EXIT ordering and conventional signal statuses. It does NOT
satisfy the wait-retry requirement recorded in `WAIT_FINDING.md`: under the
coordinator's demonstrated model (signal during the actual blocked builtin
wait), a nested signal leaves stop's wait interrupted at 143 with no second
wait, so the watchdog may be unreaped at parent exit. The failure direction is
safe (no lingering killer, no state file left, no stray target signal), so this
is a residual hardening gap rather than a regression, but per WAIT_FINDING the
fix must not be accepted as final: either implement the retried wait with a
signal-generation counter (needed because 128+signal statuses are
indistinguishable from genuine child statuses) or explicitly document the
residual as accepted with the fail-safe rationale, and extend the regression to
assert a post-interruption second wait. Finding 5 should be relayed to the safe
slice's owner. No final acceptance is claimed.
