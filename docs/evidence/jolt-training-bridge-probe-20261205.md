# Jolt training bridge decision probe

An opt-in lab attaches the existing `RaceTrainingBridge` simulation to the
production Jolt backend and eight production hulls on the baked Riviera course.
After deferred placement, one nonterminal decision consumes twelve logical and
race ticks. The host is idle across physics frames before and after the decision:
the bridge state digest and all body transforms remain unchanged. This is a
lab-owned host, not a production training backend or a parity claim. The lab
was authored with StepFun 5 via Pi; the coordinator corrected its runner.

On a fresh `38ba22b` source archive, the coordinator ran the final lab with
pinned Godot 4.7.2. The positive validator passed 23 checks. Injecting an extra
decision tick and injecting a tick during post-decision idle each made the
same positive validator fail its intended assertions. The runner rejected a
near-matching engine version that the original regex accepted, and dedicated
fake-engine controls check exact version matching, selected-project scratch
paths, interruption, stage cleanup, and termination of an engine and child
that ignore TERM. The engine version check is not publisher digest verification.
The runner uses macOS `lockf` and GNU `timeout`.

The preceding version of the candidate passed the strict build, including all
seven engine checks and failure-exit proofs. The final differences were runner,
runner-test and README changes; the coordinator reran the affected fake-engine
controls and the complete bridge lab after those changes. Initial parse and
world-owner failures were rejected, not counted as passes.

A [Mistral static review](../../review/implementation/jolt-bridge-mistral-20261205.md)
covered the lab and earlier runner. A [StepFun scoped review](../../review/implementation/jolt-bridge-runner-stepfun-20261205.md)
found the runner could leave its engine alive on interruption; after a
failure-before/fix-after control, its [recheck](../../review/implementation/jolt-bridge-signal-stepfun-20261205.md)
found no blocking issue for the intended timeout/lockf/engine chain. It noted
that a second signal during the grace period can interrupt cleanup and that
immediate process checks in the test may occasionally see a zombie. Neither
reviewer reran the engine. Two Z.ai replacement-review routes returned server
errors, and the user waived the unavailable second full review. The waiver is
not a passing review.

This covers one decision, one course and one host. It does not establish Jolt
reset lifecycle in the production bridge, contact/reward correctness, training
throughput, full-race behavior, cross-process determinism or release readiness.
