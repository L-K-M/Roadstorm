# StepFun step-5 review rounds, CI flake sources (2026-12-08)

## Round 1

- minor: `tools/ci/tests/watchdog_safe_test.sh:338` and `docs/evidence/ci-margins-20261208.md:84`: the starting marker removes the pre-fork race, but `watchdog-initialized` still follows a fixed 0.6 s sleep. A descheduled signaller can therefore miss the intended startup window, so "TERM therefore lands" is not guaranteed. The existing status/marker/state assertions still catch the original failure, making this non-blocking.
- minor: `docs/evidence/ci-margins-20261208.md:9`: "Only `tools/ci/` changes" is literally inaccurate because the diff adds this evidence document. "Only executable changes are under `tools/ci/`" would be precise.

Verification:
- All six cited hosted `grip_drift_full` durations match the logs. 2091 s is 87% of 2400 s; 3600 s gives 1.72x the slowest observed run.
- The before/after shard listings match the evidence table. The largest new timeout sum is 9120 s (152 minutes), leaving ample room in the 300-minute job including setup and proofs. No executable code pins the old split; the remaining 2400 s row is the unrelated `local_cup_rounds`.
- The root-cause analysis is correct: `_ci_prepare_watchdog` runs before `_CI_WATCHDOG_BUSY=1` and the fork, so TERM before the fork correctly exits 143 with no watchdog to await. The supplied reproduction fails with the hosted message.
- The revised start case signals after the child has forked when the marker appears; its five-second fallback still fails through the missing initialization marker. The owner's busy state defers TERM until readiness, then cleanup stops and reaps the child.
- The owner-death wait is sound: 600 harness polls exceed the watchdog gate's 500 slow polls, while a missing exit marker or any `timer-started` marker still fails. A watchdog that never exits cannot pass.
- The reproduction and loop evidence are consistent with the final tree, and `ci-all.log` plus `rc.txt` show PASS with 344/344 tooling self-test cases.

VERDICT: PASS

## Round 2

- minor: `tools/ci/tests/watchdog_safe_test.sh:318`: `ready-write-failure-signal` still sends TERM after a fixed 0.1 s with no child-started marker. Slow `_ci_prepare_watchdog` can put TERM before the fork; rc 143 and no timer then satisfy the harness without exercising failed readiness. A delayed signaller can instead miss the worker and fail. Synchronize on a marker from the delayed readiness write and fail explicitly if it never appears.
- minor: `tools/ci/tests/watchdog_safe_test.sh:406-419`: the new marker closes the pre-trap race, but the fake watchdog starts its 4 s lifetime immediately afterward, before the parent acknowledges that it will stop it. If the parent is descheduled for more than 4 s after seeing the marker, the watchdog can exit 23 before `_ci_stop_watchdog`, retaining the old false-failure shape. This cannot false-pass; starting the lifetime after a parent acknowledgement would remove it.
- minor: `docs/evidence/ci-margins-20261208.md:159-161`: the cited round-1 report paths are absent from the supplied tree. The available reports are `work/agents/gdt-review1-step/REVIEW.md` and `work/agents/gdt-review1-deepseek/REVIEW.md`.

Verification:
- The reported root cause is correct. `loop-fix-2.log` and `run-wirepro.log` show one wait status 143 plus the normal-return marker; the fake watchdog died before installing its TERM disposition. `_ci_stop_watchdog` correctly returns normally when the child it stopped has exited, rather than inventing a deferred signal.
- The fixed case still proves the intended behavior: both TERMs interrupt blocked waits, `_CI_WATCHDOG_SIGNAL_SEQ` forces retries, and the final wait reaps real status 23 before deferred exit 143. The exact three-wait and `143,143,23` assertions prevent the relevant broken stop/defer implementations from passing. `run-wifixrepro.log` confirms that sequence.
- Round-1 minors are applied: initialization is 1.5 s, the evidence now names the workflow comment, and the 150 to 152 minute sums match shard totals 9120/9000/9000/9000/9060 s. No regression found in those edits.
- The new evidence matches the inspected code and reproduction logs, apart from the stale review paths above.
- Final loop and `ci.sh all` evidence was still running at the last check: `loop.txt` had no `DONE`, and `ci-all.log`/`rc.txt` were absent. WDT_LOOP3 and GDT_ALL2 therefore remain unverified here.

VERDICT: PASS

## Round 3

- minor: `tools/ci/tests/watchdog_safe_test.sh:327-335,715-720`: the signaller sends TERM unconditionally after seeing the started marker. If descheduled past the 1.5 s write failure, TERM can land after `_ci_start_watchdog` clears BUSY (`tools/ci/lib/common.sh:327-330`) but before exit 2; rc 143, no timer, and the started marker still pass although TERM did not occur during the readiness wait. Recording write completion and refusing a late signal would close this residual false-pass window.
- minor: `docs/evidence/ci-margins-20261208.md:167,204-206`: round-2 triage says both DeepSeek wording fixes were applied, but `WDT_LOOP3` remains undefined, so the dangling-fragment finding was only partially addressed. The remaining round-2 triage is accurate and fair.

Verification:
- The marker cannot precede owner BUSY or either TERM trap: BUSY is set before the fork (`tools/ci/lib/common.sh:244`), the child trap precedes the readiness write (`common.sh:268,273`), and the owner trap is installed before `ci_run_bounded` (`watchdog_safe_test.sh:335-337`).
- The 1.5 s delay fits the owner's at-least-5 s readiness wait (`common.sh:168-185`). The non-signal path still reaches exit 2 through failed startup cleanup (`common.sh:315-330,407-413`). The supplied unchanged reproduction fails and the fixed reproduction passes as reported.
- Final loop and `ci.sh all` are not finished: `work/agents/wdt/loop.txt` has no `DONE`, and `work/agents/gdt/ci-all.log` plus `rc.txt` are absent. Their final results remain unverified locally.

VERDICT: PASS
