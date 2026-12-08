# CI flake sources: a lab timeout and watchdog self-test races

Date: 2026-12-08. Base: main `659240a`.

Two checks could fail on the hosted runner with no defect behind them:
a lab's timeout and the watchdog self-test's timing.
The only code changes are under `tools/ci/`, plus one comment in
`.github/workflows/ci.yml`; no game, lab or engine code.

1. `tools/ci/labs.list` raises the `grip_drift_full` row's timeout from
   2400 s to 3600 s and records why in its comment. Its entry, arguments,
   expected exit and summary marker are unchanged, and no other row
   changes.
2. `tools/ci/tests/watchdog_safe_test.sh`: the start-interrupted case now
   signals once the watchdog child has started, instead of after a fixed
   0.1 s, with a longer simulated child initialization (1.5 s instead of
   0.6 s), the owner-death case waits up to 60 s instead of 10 s for
   the watchdog to leave, the wait-interrupted case stops its fake
   watchdog only once that watchdog ignores TERM, and the
   ready-write-failure-signal case signals once the delayed readiness
   write has started, with that write lasting 1.5 s instead of 0.3 s.
   No `ci.sh` or `lib/common.sh` code changes.

## 1. grip_drift_full timeout

### Why

The extended lab `grip_drift_full` (J39) took 1108 s locally on `1a547df`.
On the hosted x86-64 runner it passed in every extended run that reached
it, but close to its limit:

| Run | Commit | Time |
| --- | --- | --- |
| 47780925898 | `0d73387` | 1386 s |
| 47819258067 | `4c1fccf` | 1867 s |
| 47835183647 | `4c1fccf` | 1441 s |
| 47875688944 | `a0fef05` | 1396 s |
| 47931859364 | `80afa9f` | 2091 s |
| 47971110805 | `5abeeb2` | 1874 s |

The slowest run used 87% of the 2400 s limit, with no code change behind
the spread, so a slower runner would fail the lab by timeout alone.
3600 s leaves 1.7 times the slowest run. Logs:
`work/agents/gdt/hosted/<run>.log` (`gh run view <run> --log`).

### Shards

The hosted extended tier runs as five shards balanced on registry
timeouts, so retiming a row moves other rows between shards. `ci.sh labs
--tier extended --shard k/5 --list` on base and change
(`work/agents/gdt/list-{base,source}-k.txt`):

| Shard | Base rows, timeout total | Change rows, timeout total |
| --- | --- | --- |
| 1 | 18, 8820 s | 17, 9120 s |
| 2 | 18, 8820 s | 18, 9000 s |
| 3 | 19, 8820 s | 19, 9000 s |
| 4 | 20, 8820 s | 20, 9000 s |
| 5 | 20, 8700 s | 21, 9060 s |

With each lab's time from run 47971110805, the shards' lab time would be
46.2, 16.2, 30.9, 31.7 and 24.3 minutes on base and 42.5, 17.3, 31.9, 33.0
and 24.6 minutes with the change, far under the job's 300 minute limit.

## 2. Watchdog self-test race

Push CI on `659240a` (run 47993771335, attempt 1) failed one of 242
tooling self-test cases: case 39, the hermetic watchdog lifecycle test,
with "signal during watchdog startup did not wait for safe
initialization". The commit did not touch `tools/ci/`, and the same case
passed on `f619a05` (run 47977727493).

The case's start-interrupted mode checks that a signal arriving while the
owner waits for the watchdog child to become ready is deferred until the
child is initialized. It sent TERM 0.1 s after starting, assuming the
watchdog child had forked by then. `_ci_start_watchdog` first runs
`_ci_prepare_watchdog`, whose `mktemp` runs in a command substitution, and
only then marks the owner busy and forks. If that takes more than 0.1 s,
TERM arrives before the fork: there is no watchdog yet, the trap stops
nothing and the worker exits 143 before the child's initialization marker
exists, which the case reports as the failure above. That is correct
behaviour of `ci.sh` (nothing to wait for), not a defect.

Reproduction: the same test with a `mktemp` wrapper that sleeps 0.3 s in
that mode (`work/agents/wdt/repro`) fails with exactly that message on
`659240a`; the unchanged test passes on an idle host.

Fix: the case's `_ci_close_lock_fds` override, which the watchdog child
runs first after the fork, now writes a `watchdog-starting` marker, and
the signalling subshell waits for it (polling every 0.05 s, at most 5 s)
before sending TERM, and the child's initialization now lasts 1.5 s
instead of 0.6 s. TERM therefore lands during that initialization, the
window the case means to test, unless the signaller is held up for more
than about 1.4 s, in which case the case fails rather than passes. 1.5 s
stays well inside the owner's readiness wait (500 polls of `sleep 0.01`,
at least 5 s). If the child never
starts, TERM is sent after 5 s and the missing initialization marker
still fails the case. The waiting also removes a smaller race: the
signaller was forked before the worker installed its TERM trap.

A second timing assumption in the same test showed up while checking the
fix. In 20 back-to-back runs of the fixed test on a busy host (two
`ci.sh` runs and two reviewers active), 2 failed in the owner-death case:
"owner death before release started a timer or left the watchdog
running". That case kills the owner after watchdog readiness and expects
the watchdog to leave through its writer gate, which polls up to 500
times with `sleep 0.01`. The harness waited 100 times 0.1 s for it, about
10 s, while the gate's own bound stretches past that when each poll's
`sleep` takes longer than 20 ms. With a `sleep` shim that turns
`sleep 0.01` into 0.03 s (`work/agents/wdt/shim/sleep`), the unchanged
test fails with exactly that message. The harness now waits up to 600
times 0.1 s; the watchdog always leaves within its gate's bound, so a
watchdog that never leaves still fails the case.

A third one showed up while checking the review changes: 1 of 10 runs
of the fixed test failed in the wait-interrupted case, with "worker did
not receive two TERM deliveries" and "worker unexpectedly returned
normally". That case forks a fake watchdog that ignores TERM, so that
two signals sent to the worker each interrupt its wait for the
watchdog, and then calls `_ci_stop_watchdog` straight away, which sends
the watchdog TERM. If the fake watchdog has not yet run its `trap ''
TERM`, that TERM kills it, the stop's single wait returns 143 with no
trap run in between, and the worker returns normally before its
signaller fires twice. `ci.sh` behaves correctly there: the child it
stopped exited. Reproduction: the unchanged test with the fake
watchdog delayed 0.3 s before its trap (`work/agents/wdt/wirepro`)
fails with exactly those messages. Fix: the fake watchdog writes a
`fake-watchdog-ready` marker after its trap, and the worker waits for
it (polling every 0.05 s, at most 5 s) before stopping it; if it never
appears, the stop kills the watchdog and the wait checks fail the case.
The same delay with the fix (`work/agents/wdt/wifixrepro`) passes.

Both round-2 reviewers pointed at a fourth fixed delay of the same kind:
the ready-write-failure-signal case sent TERM 0.1 s after forking its
signaller and expects exit 143, because the signal arrives while the
owner waits for a readiness write that fails after 0.3 s. A signal
before the watchdog's fork also gives 143 without testing that window,
and a signaller held up past the failed handshake finds the worker
already gone with exit 2. Reproduction: the unchanged test with the
signaller held up another 0.4 s (`work/agents/wdt/rwrepro`) fails with
"ready-write-failure-signal left a timer or lost the failure/signal
status". Fix: the delayed readiness write first writes a
`ready-write-started` marker and now lasts 1.5 s, inside the owner's
readiness wait (500 polls of `sleep 0.01`, at least 5 s); the signaller
waits for the marker (polling every 0.05 s, at most 5 s), and both
ready-write cases now fail if the marker is missing. The fixed test
with the same 0.4 s hold-up (`work/agents/wdt/rwfixrepro`) passes.

Other waits in this test also count fixed steps, such as the
cancel-after-armed case's 0.6 s window after its marker. They are not
changed: no other has failed on the hosted runner or in these runs.

## Checks

- `watchdog_safe_test.sh` on `659240a` trees (`work/agents/wdt/`):
  unchanged test PASS; unchanged test with the 0.3 s `mktemp` delay FAIL
  (the hosted message); unchanged test with the slow gate poll FAIL (the
  owner-death message); unchanged test with the late fake watchdog FAIL
  (the wait-interrupted messages); unchanged test with the late
  ready-write signaller FAIL; final test PASS, and PASS with each of the
  four delays. Loops while other checks loaded the host: ten runs each
  of the test as is, with the `mktemp` delay and with the slow poll
  passed 10 of 10 in each set with round 1's test; with the 1.5 s
  initialization the plain set passed 9 of 10, the wait-interrupted
  failure above, and the other two 10 of 10; with the wait-interrupted
  fix, 15 plain runs passed before the loop was stopped for the
  ready-write fix. With the final test, all 60 runs passed: 20 of the
  test as is and 10 with each of the four delays
  (`work/agents/wdt/loop.txt`).
- `ci.sh all` on a fresh `git archive 659240a` with the changes, private
  `TMPDIR` and XDG paths: PASS, with the tooling self-test at 344 of
  344 cases, in round 1 and again with the final tree. The tooling
  self-test runs the watchdog test and checks on the real registry that
  the shards together run every row exactly once. An earlier run with
  the timeout change only also passed.
- `grip_drift_full` itself was not rerun: only its timeout changed.
- The new shard split and the fixed test have not run on the hosted
  runner yet.

## Review

StepFun step-5 and DeepSeek v4 pro reviewed three rounds
(`review/implementation/ci-flakes-step-20261208.md`,
`review/implementation/ci-flakes-deepseek-20261208.md`). Both passed
round 1 with minors only. The wait-interrupted race, found while
checking round 1's changes, was a new code change, so both reviewed
round 2, and both passed it with minors only. Round 3 covered the
ready-write fix, and both passed it with minors only. Both confirmed
every cited hosted time, the shard listings, each root cause and that
a watchdog that never exits still fails the owner-death case.

Round 1:

- Applied (StepFun): the signaller could still be held up past the
  child's 0.6 s initialization on a loaded host, which fails the case
  (not a false pass); the initialization now lasts 1.5 s. Applied
  (StepFun): this document said only `tools/ci/` changes, though it adds
  itself. Applied (DeepSeek): the `ci.yml` comment gave the old shard
  timeout sums, 145 to 147 minutes.
- Declined (DeepSeek): `local_cup_rounds` keeps its 2400 s limit although
  it timed out at that limit in hosted run 47819258067. That was before
  the race labs were paced (`5abeeb2`); since then it took 164 s in hosted
  run 47971110805.

Round 2:

- Applied (StepFun and DeepSeek): the ready-write-failure-signal case's
  fixed 0.1 s signal, fixed as described above. Applied (DeepSeek): one
  wording fix in this document. Its other wording finding, a dangling
  fragment in Checks, was the placeholder for the final loop result,
  filled once that loop finished.
- Declined (StepFun): the fake watchdog's 4 s lifetime starts when it
  writes its marker, so a worker held up for over 4 s after seeing it
  would find the watchdog already exited; that fails the case rather
  than passing it, and no stall of that length has been seen. Refuted
  (StepFun): the review record paths above did not exist in the review
  tree; they are written when this change is integrated. Declined
  (DeepSeek): the new poll uses a fractional `sleep`, as the rest of the
  test already does on both runners.

Round 3:

- Declined (StepFun): a signaller held up more than 1.5 s after the
  `ready-write-started` marker could send TERM after the failed handshake
  but before the worker exits 2, which also gives 143 with no timer and
  so passes without testing the window. Refusing a late signal would turn
  that hold-up into a failure instead, the shape this change removes; no
  hold-up of that length has been seen, and the two reviewers have now
  passed three rounds with minors only, so this is left as a known limit.
- Applied (StepFun and DeepSeek): the round-2 triage said both DeepSeek
  wording findings were applied while the loop result placeholder was
  still in Checks; it now says what was done with each.
