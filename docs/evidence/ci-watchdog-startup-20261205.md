# CI watchdog startup and command ownership

An open-grid strict build failed two export-lock self-tests after a stopped
watchdog waited for its full 300-second timeout. A separate 80-command probe
reproduced six full two-second waits. An instrumented slow run showed the
watchdog entered cleanup and sent TERM to its timeout sleep, but that sleep
still completed normally. The previous state-file guard suppressed the later
writer signal but did not make cleanup prompt.

The candidate reserves private watchdog state before a writer starts. The
writer waits for `go` and an `armed` acknowledgement; the watchdog publishes
readiness before its timer fork, waits for the same release and reports when
its timer is in place. Signal traps defer startup exits until the watchdog can
clean up. Timer children reset inherited signal handlers and execute the real
sleep directly; the watchdog retries interrupted waits. A failed readiness
handshake cooperatively stops and reaps the watchdog and any timer before the
writer can begin. If the owner is killed before release, the watchdog and
writer gates expire without starting a target-signalling timer.

External bounded commands and Godot replace their wrappers so timeout signals
reach the writer. Two bounded Python probes now invoke `python3 -I` directly;
the shared `ci_python3` function retains its normal behavior for other uses.
Shell functions used with the bounded helper must not spawn unsupervised
subprocesses.

Before/fix controls showed the old code returning before watchdog startup was
ready, and the earlier candidate losing an exit status on a signal during a
failed readiness write. They also showed a readiness-deadline race leaving its
self-expiring timer running, a timeout killing a wrapper instead of its test
command, and the Python function wrapper letting a fake interpreter survive.
The corrected candidate passes those controls. The owner-death test signals
only its own worker and mocks watchdog signals to that worker; its previous
candidate started a timer after owner death, while the corrected one did not.
A separate gate control verifies that a writer cannot run before `armed`.

The complete safe watchdog harness passed with both `sh` and Dash on the
candidate, including startup, interruption, allocation failure, readiness
failure, timeout, writer signal, function status and export-lock controls.
One thousand rapid commands had no waits over 0.4 seconds in the local probe;
this is a stress sample, not proof against every scheduler interleaving. The
latest strict build and scoped reviews are recorded below when complete.

Existing limits remain: the cooperative state file is not an atomic PID
identity or PID-reuse guarantee at the completion-versus-timeout boundary;
SIGKILL of the owner can leave its private state file behind; and an
uninterruptible or externally stopped watchdog can delay cooperative cleanup.
The shell-function path is intended for in-process shell work, not an arbitrary
subprocess tree. These checks do not establish platform or release acceptance.

The initial armed-gate revision still allowed a released writer to execute
after a parent signal stopped the watchdog. A controlled delayed-gate test
reproduced that behavior. The revised signal handler keeps the watchdog active
while a released writer finishes, then reaps it and exits with the signal
status; if release has not occurred it closes the gate first. This changes
cancellation latency: a released writer may continue until it exits or reaches
its configured timeout and grace period. The earlier and revised controls
respectively observed an unsupervised and a supervised writer.

The gate-only and Python-probe candidates each passed a strict project build.
An intermediate owner-gate strict run failed two cases concerning a macOS
export and its inventory report; its seven engine checks passed. The final
candidate's strict result is recorded separately below. These are distinct
runs and the earlier pass does not prove the later source passed.

The cancellation candidate's strict build passed all 279 tooling cases and
seven discovered engine checks. Its runtime scripts are byte-identical to the
final candidate; the only later change synchronizes the armed-gate regression
rather than relying on a scheduling delay. The revised test failed against
the earlier three-line gate and passed against the final gate, and the entire
safe harness passed under both `sh` and Dash after that test change.

The already-pushed open-grid commit `7a6f0d0` passed hosted CI run
`47532746207`, and its exact committed archive passed the open-grid runner.
The final watchdog source has not yet been through hosted CI.

The [initial StepFun review](../../review/implementation/ci-watchdog-initial-step-20261205.md)
identified startup, cleanup and state-file hazards. Subsequent
[StepFun](../../review/implementation/ci-watchdog-full-step-20261205.md) and
[Mistral](../../review/implementation/ci-watchdog-full-mistral-20261205.md)
reviews identified the failed-readiness timer gap. Later reviews identified
the [Python-wrapper](../../review/implementation/ci-watchdog-python-step-20261205.md),
[owner-stall](../../review/implementation/ci-watchdog-owner-mistral-20261205.md)
and [cancellation](../../review/implementation/ci-watchdog-armed-step-20261205.md)
cases; each was reproduced and corrected. The final runtime scripts received
one [scoped StepFun recheck](../../review/implementation/ci-watchdog-cancel-step-20261205.md)
with no important finding. Mistral and alternate GLM routes timed out without a
final verdict, so the second final recheck is waived under the user's
instruction, not counted as an approval. The synchronized test-only change
was made after that recheck and passed the full focused shell suite.

Final runtime SHA-256: `tools/ci/lib/common.sh`
`bf48f31c4a89c8088ffcef5e59a0a41c379758501e4e20e65896c723a0d55237`;
`tools/ci/ci.sh`
`a7af0cc44025929574664289ad0ff81a3d085528beebbee1c77841939c6d0bbc`.
Final test SHA-256: `tools/ci/tests/watchdog_safe_test.sh`
`76f9313c3f9fe4d47f6fefc781c82eef9bd5ca34388e79ebd3174f44278a0c11`.
