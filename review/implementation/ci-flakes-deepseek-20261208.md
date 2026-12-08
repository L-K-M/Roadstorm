# DeepSeek v4 pro review rounds, CI flake sources (2026-12-08)

## Round 1

### Findings

- **minor** `source/.github/workflows/ci.yml:319` — The comment "no shard's
  lab phase can outlast its sum of per-lab timeouts, 145 to 147 minutes" is
  now stale. With `grip_drift_full` at 3600 s the per-shard timeout sums are
  9120/9000/9000/9000/9060 s (150-152 min). Still far under the 300-min job
  limit, so no correctness impact; the comment just needs a refresh.
- **minor** `source/tools/ci/labs.list:358` — `local_cup_rounds` still carries
  a 2400 s timeout and previously timed out at that bound (ci.yml:310 notes it
  as one of three timeouts on run 47819258067). Deliberately out of scope of
  this change (which touches only the `grip_drift_full` row), but it remains a
  sibling flake risk worth watching.

### Verification (no findings)

- **Fix 1 times correct.** Hosted logs confirm every cited run/time exactly:
  47780925898=1386 s, 47819258067=1867 s, 47835183647=1441 s,
  47875688944=1396 s, 47931859364=2091 s, 47971110805=1874 s. Slowest is
  87% of the old 2400 s; 3600 s gives 1.7x headroom. Only the timeout field
  changed; entry, args, exit, marker unchanged. No other row retimed.
- **Fix 1 shards correct.** list-base-{1..5} and list-source-{1..5} match the
  evidence table exactly (rows/timeout totals). New split's largest timeout
  sum is 152 min, within the 300-min job limit (measured lab time 42.5/17.3/
  31.9/33.0/24.6 min). `run_tests.sh`'s "every row exactly once" check passed
  in `ci.sh all`.
- **Fix 2 root cause correct.** `_ci_start_watchdog` runs `_ci_prepare_watchdog`
  (whose `mktemp` runs in command substitution) before setting `_CI_WATCHDOG_BUSY`
  and forking (`tools/ci/lib/common.sh:220-244`). A slow `mktemp` means the old
  0.1 s TERM landed before the fork: no watchdog, trap sees BUSY=0, worker exits
  143 with no `watchdog-initialized` marker. Matches the hosted failure
  (ci659 tooling-selftest log, case 39, 241/242) and the `repro` tree.
- **Fix 2 fix targets the right window.** The new `watchdog-starting` marker is
  written by the child in `_ci_close_lock_fds` before its 0.6 s sleep and before
  "ready", so TERM lands while the owner is blocked in `_ci_wait_watchdog_ready`
  (BUSY=1), exercising the deferred-exit path. Marker can only appear after the
  fork and after the trap install, so no pre-fork/pre-trap race. If the child
  never starts, TERM is sent after 5 s and the missing `watchdog-initialized`
  still fails the case (no false pass).
- **Fix 2 owner-death wait sound.** The watchdog leaves via `_ci_wait_writer_go`
  (500 polls of `sleep 0.01`); with a slow poll (shim 0.03 s) that is ~15 s,
  beyond the old 10 s wait. The new 600x0.1 s (60 s) wait covers it while the
  `[ ! -e watchdog-exited ]` check still fails a watchdog that never leaves.
  Worst-case adds ~50 s on the failing path only.
- **Reproduction sound.** `repro`=base+0.3 s `mktemp` shim fails with the hosted
  message; `fixrepro` and `fix` (with slow gate shim) pass; 10x10 loop runs
  all pass. `ci.sh all` on the change: PASS, self-test 344/344, `all rc=0`.

VERDICT: PASS

## Round 2

### Findings

- (minor) `docs/evidence/ci-margins-20261208.md:146` — "With the final test, WDT_LOOP3." is a dangling fragment; `WDT_LOOP3` is defined nowhere in the document. Wording only.
- (minor) `docs/evidence/ci-margins-20261208.md:134` — "none other has failed" is awkward ("no other"); the claim itself is accurate.
- (minor) `tools/ci/tests/watchdog_safe_test.sh:419` — the new poll uses `command sleep 0.05` with no POSIX-only fallback. This matches the file's existing fractional-sleep convention (a pre-existing assumption), so it is not a regression, but the test as a whole relies on fractional `sleep`.
- (minor) `tools/ci/tests/watchdog_safe_test.sh:318` — `ready-write-failure-signal` still uses a fixed `sleep 0.1` signaller. Not the same shape: the case only asserts rc=143 and "no `timer-started`", and both hold whether TERM lands before the trap/`_ci_prepare_watchdog` or inside the readiness-write-failure window, so it cannot flake.

### Verification

- Wait-interrupted root cause is correct. The fake watchdog's `trap '' TERM` runs in a forked subshell; before round 2, `_ci_stop_watchdog`'s TERM could land before the trap, so the fake watchdog died (143), the stop's single `wait` returned 143 with no trap run in between (`_CI_WATCHDOG_SIGNAL_SEQ` unchanged), and the worker returned normally. `ci.sh` behaved correctly there: the child it stopped did exit. Confirmed by `loop-fix-2.log` and `run-wirepro.log` ("did not receive two TERM deliveries" + "unexpectedly returned normally").
- Fix is correct: the marker is written after `trap '' TERM` in the same subshell, so observing it proves the trap is installed; the poll (0.05 s x 100) bounds the wait at 5 s, and if the marker never appears the stop still runs and the wait checks fail the case (no hang, no false pass).
- The case still tests its intent: with the trap installed, both signaller TERMs interrupt the blocked stop wait (two `waited … 143`) and the stop retries to the fake watchdog's real exit 23 (`waited … 23`, three `wait` lines). If production's retry loop were removed, `waits.log` would show one `wait` and no `waited … 23`, so the case cannot pass against broken production.
- Round-1 minors applied correctly with no regression: start-interrupted initialization is now 1.5 s (line 342), within the owner's 500-poll readiness wait; `ci.yml:319` now says 150–152 minutes (shard sums 9120/9000/9060 s = 152/150/151 min); evidence wording updated.
- No `ci.sh` or `lib/common.sh` code change, as claimed. `grip_drift_full` timeout is 3600 s in `labs.list:316`.

Final loop (`wdt/loop.txt`) and the fresh `ci.sh all` (`gdt/ci-all.log`, `gdt/rc.txt`) were still running at review time; neither showed DONE.

VERDICT: PASS

## Round 3

### Findings

- (minor) `docs/evidence/ci-margins-20261208.md:205` — the round-2 triage says
  "Applied (DeepSeek): two wording fixes in this document", but one of the two
  round-2 DeepSeek wording findings is still unfixed: "With the final test,
  WDT_LOOP3." remains a dangling fragment at line 167 (`WDT_LOOP3` is defined
  nowhere). Only the "none other" -> "no other" fix is visible. The rest of the
  triage is accurate and fair.

### Verification

- The signal case tests its intent. The marker is written inside the readiness
  `printf` override (`watchdog_safe_test.sh:310`), so TERM lands while the owner
  waits for a readiness write that then fails. The trap defers exit 143 while
  BUSY is set, the deferred exit is honoured on `ci_run_bounded`'s start-failure
  path, and the watchdog never forks a timer, so no `timer-started`: exit 143,
  no timer, as intended.
- No new race. The marker cannot precede the worker's TERM trap (trap at
  `watchdog_safe_test.sh:335` runs before `ci_run_bounded` at `:337`) nor the
  owner's busy state (`_CI_WATCHDOG_BUSY=1` is set in `ci_run_bounded` before
  `_ci_start_watchdog` forks the child that writes the marker). TERM always
  lands while BUSY=1, so the deferred-exit path is deterministic.
- No hang. The signaller is bounded (100 x `sleep 0.05`) and backgrounded; the
  owner's readiness wait returns as soon as the watchdog child exits (~1.5 s)
  through the `kill -0` check in `_ci_wait_watchdog_ready`.
- No false pass. rc, `timer-started` and `ready-write-started` are each checked
  (`watchdog_safe_test.sh:716-719`). A signaller delayed past the handshake makes
  the worker exit 2, which fails the case rather than passing it. The marker
  lives under a fresh per-run `_TEST_DIR`, so no stale-marker false pass.
- The 1.5 s delay fits the owner's 500-poll (>=5 s) readiness wait, and the
  non-signal case still exits 2 (watchdog child exits, readiness wait returns 1,
  `ci_die`). Confirmed by rwrepro FAIL / rwfixrepro PASS and run-final PASS.
- `loop.txt` and `ci.sh all` (`ci-all.log`/`rc.txt`) were still running at
  review time; neither showed DONE.

VERDICT: PASS
