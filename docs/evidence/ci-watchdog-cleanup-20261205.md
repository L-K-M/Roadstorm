# CI watchdog cleanup: 2026-12-05

A signalled export self-test on `1a3e914` left its own timeout watchdog and
sleep running after the export shell exited. The coordinator stopped those two
identified processes. The watchdog held a numeric writer PID, so a later
signal could in principle reach a reused PID; no such signal was observed.

The CI shell now tracks and stops its watchdog on ordinary completion and
catchable exit signals. It closes the watchdog's inherited export-lock file
descriptors, while the actual writer retains them as before. Discovery now
runs its bounded version probe in the shell that owns the watchdog instead of
inside a command substitution. A nested signal during cleanup is deferred;
if a nested signal interrupts `wait`, a signal-sequence counter causes another
wait for the same direct child before cleanup completes. The state file narrows
cooperative shutdown races but is not an atomic PID-reuse guarantee. SIGKILL,
power loss, process-ID reuse and signals between a sleep's launch and PID
assignment remain limits of this shell-level mechanism.

The safe regression uses private fake children. It mocks signals to the fake
writer, delivers test signals only to owned workers, and observes actual
watchdog/sleep `wait` calls. The discovery ownership regression and the nested
cleanup regression failed before their respective fixes. The final
interrupted-wait control observes two 143 returns followed by its fake child's
actual exit status 23. Final runs passed using both `sh` workers and Dash
workers; the test is included in the canonical CI self-test suite. Its
signal test does not prove all possible process scheduling or PID-reuse cases.
The full local CI self-test was not rerun in this session because existing cases
change `HOME`; hosted CI is the outstanding full-suite check.

The earlier isolated test at `work/agents/resume-ci-watchdog/source/tools/ci/tests/watchdog_cleanup.sh`
was quarantined: its process-tree enumeration could include unrelated PIDs.
The restart interrupted the prior session, and the saved log does not establish
whether its cleanup loop ran; any effect on other processes is unknown. That
unsafe test was not rerun or included in the repository.

Independent reviews of the earlier lifecycle and reentrant revisions are
retained under `review/implementation/`. Corrections: the export writer does
inherit the lock descriptor; `kill -0` cannot establish PID identity; and the
reentrant regression injected its signal before the real wait, not reliably
during it. The GLM lifecycle review also named the wrong checkout revision;
its compared source hashes match the tracked files. Subsequent `sh` and Dash
runs cover the real blocked-wait case, including repeated signals. The final
wait-retry revision has no independent verdict: the ERNIE route was rate-limited,
GLM returned without a verdict, and Flint and Mistral timed out. After those
alternatives, the user-authorized waiver applies; this is a review gap, not an
approval.

## Hosted discovery correction

Hosted run `47507237068` for `bdc8e0d` failed export preparation: its
verified-template tooling self-test reported 29 failures. Several cases use a
`TMPDIR` path that has not been created. Engine discovery runs after `CI_OUT`
is created but before `CI_LOG_DIR` is set; the new watchdog previously tried
to create its state file under the missing `TMPDIR`. A focused reproduction
exited 2 before the correction and 0 afterward. Watchdog state now uses
`CI_OUT` at that stage, falling back to `TMPDIR` only when neither CI directory
is available. The new missing-directory regression failed before the change
and the expanded suite passed with both `sh` and Dash. A fresh hosted run is
needed to establish whether this also resolves the complete export suite.

An independent Nemotron review covered the corrected file hashes and found no
blocking issue. Its report misdates the review as 2025 and attributes the
missing directory to the CI provider; the failing self-tests intentionally set
that path. It did not independently execute the tests. A GLM review ended
without a written verdict; an alternate Mistral review was requested.

The follow-up hosted run `47508333083` reduced the export self-test failures
from 29 to two, but still failed. Both remaining assertions counted every
`mktemp` invocation to detect repeated report reservations. The watchdog now
creates its own temporary state file, so the total became two despite one
reservation attempt. The two shims now count only `.ci-report-body.XXXXXX`
requests. A focused reproduction of both no-link and broken-link paths returned
exit 2 with the expected error: the old all-file count was two and the
reservation-only count was one. This preserves the intended retry check; a
new hosted run must verify the entire export suite.

A focused Nemotron review timed out without a verdict; a Mistral review was
also requested. The coordinator inspected the two shell shims and reproduced
both old and corrected counts. The user authorized waiving unavailable
reviews after alternate routes; no missing review is counted as a pass.
