# Refuse logical reset while Jolt is attached

`RaceTrainingBridge.reset()` rebuilt its logical simulation even if a Jolt
backend was still attached. That discarded the bridge's reference to the
attached simulation without coordinating its host-owned bodies. The method now
returns `jolt_backend_attached` before changing difficulty, simulation, state
or history; the host must detach the backend and bodies first. This does not
implement the production Jolt reset lifecycle.

A real-Jolt regression on the baked Riviera course failed against the old code:
the reset returned success and replaced the simulation. With the guard, the
same test requested a different difficulty, received the explicit refusal and
confirmed the simulation, backend, body transforms, state digest and options
were unchanged. The committed bridge lab runner includes this test; its full
positive run and both existing injected-failure controls passed on a fresh
`e0cc484` archive with the guard. Its engine-pin and interruption controls also
passed. Existing kinematic bridge suites passed 684 and 152 checks respectively.
The guard was developed by the coordinator after a free helper timed out
without a patch.

A [StepFun static review](../../review/implementation/jolt-attached-reset-stepfun-20261205.md)
found the guard sound. Its initial evidence gap was closed by the subsequent
complete runner pass. The report incorrectly says the test did not request a
changed difficulty; it requests `expert` and compares the unchanged options.
The optional post-decision refusal and detach-then-reset transition were not
separately tested. A [Mistral static review](../../review/implementation/jolt-attached-reset-mistral-20261205.md)
also passed. Neither reviewer ran the engine.

The coordinator also ran `scripts/build.sh -- --strict-warnings` on the fresh
combined candidate. Import, resource scan, tooling self-tests, all seven engine
checks and both failure-exit proofs passed locally.

A fresh archive of committed `06b6e07` subsequently passed the complete bridge
lab, including the attached-reset check and both injected-failure controls.
