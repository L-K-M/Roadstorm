# Jolt training host reconstruction probe

An opt-in lab reconstructs a training host, rather than invoking production
`RaceTrainingBridge.reset()` on an attached Jolt backend. It releases the old
backend and scene owners, rebuilds the same seeded bridge and eight production
Jolt hulls on the baked Riviera course, then repeats one twelve-tick decision.
For this one same-process scenario, initial logical state, initial body
transforms, decision response, final state and final body transforms match.
The positive validator passed 54 checks, including weak-reference and scene-tree
checks that the old backend, simulation, host, viewport, world, course and
all eight hulls were released.

Two controls inject a real changed body transform or retain the old backend;
the same validator fails the intended comparison or cleanup assertions. The
coordinator reran both controls and the positive case on the final runner using
pinned Godot 4.7.2, with no engine errors. Fake-engine checks also validate the
literal engine version, selected-project scratch path and interrupted-process
cleanup, including an engine and child that ignore TERM. The runner requires
macOS `lockf` and GNU `timeout`; its version check does not verify publisher
archive digests. The local strict build passed all seven engine checks and
both failure-exit proofs on a fresh `8e00ddb` archive with the lab. The
experimental lab was authored with StepFun 5 via Pi; the coordinator corrected
the runner scratch and signal handling.

Early experiments had test-owned references that prevented cleanup; clearing
those references made the positive check pass, while deliberately retaining
the old backend still fails. This result covers one seed, one action and one
same-process reconstruction. It does not implement the production bridge reset
lifecycle or establish multi-decision, cross-process, contact/reward, timing,
training or release parity.

The independent Mistral review timed out after producing a partial analysis;
it did not issue a verdict. A replacement `opencode/deepseek-v4.1-flash-free`
review also timed out without a verdict. The user waived the unavailable
independent reviews after alternate routes failed; neither attempt is counted
as a passing review. The coordinator inspected the implementation and controls
and reproduced the runs above.
