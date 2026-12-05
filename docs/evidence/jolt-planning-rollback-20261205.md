# Pre-commit planning rollback

Base `0b1acb5`. A real-Jolt fault injection makes coordinated motion refuse
without any recovery. On the base, the car's heading and grounded state,
planner history, commands, intent and support cache can change despite the
refusal. A second case changes a follower target on a non-replan tick; the
follower cache remains changed after refusal. A third plans a car, forces its
recovery, then refuses the next motion attempt, exposing interactions between
the two rollback journals.

The Jolt backend now saves the fields changed by ordinary sensing and planning
in per-car reusable checkpoints. ClassicPlanner saves its follower references
and, when planning will run, all current planner-state fields. A pre-commit
refusal restores recovery preparation first, then ordinary planning and support
state. Successful ticks retain their existing behavior. This is not a complete
transaction for failures after coordinated motion has committed.

The retained real-Jolt lab passed 44 checks; the committed base failed ten of
the same checks. It covers non-default planner fields, object identity, support
cache and collision mask, the non-replan follower path, held and recovered
cars, and planning followed by recovery. Deliberately reversing journal order,
omitting planner state, omitting a collision-mask restore, or omitting a
non-default reset-generation field each failed its intended assertion without
engine script errors. See `tools/jolt_recovery_rollback_lab/README.md`.

Pinned Godot 4.7.2 on macOS ARM64 passed the 522-check Classic planner lab,
19 recovery-hold checks, 410 heading checks, 445 motion checks, 132 impact-feed
checks, and 65 flat / 67 banked open-course Jolt checks. A 120-tick race trace
matched the base byte for byte (SHA-256
`9e00cfa1592bc55206c4b6f73c9316639096ecc9fb9d2e7a066fcabaee419071`). A clean
archive passed strict-warning import, seven discovered engine checks and the
44-check retained lab. The full tooling self-test was not rerun.

Four sequential 1,500-tick eight-car runs in baseline/candidate/candidate/
baseline order passed 98 checks each and had identical non-timing metrics.
Their p99 values were 5.897, 5.530, 5.690 and 5.629 ms respectively on a
shared host. They show no clear overhead in this small noisy sample; all exceed
the 4 ms target and none is release performance acceptance. The Classic
calibration lab separately failed three stale recipe expectations on both
base and candidate; that independent lab repair remains separate.

StepFun Step 5 reviewed the candidate and two scoped test revisions, finding
no consequential production defect after the test improvements. Reports:
[initial](../../review/implementation/planning-rollback-step-20261205.md),
[recheck](../../review/implementation/planning-rollback-step-recheck-20261205.md),
and [final test recheck](../../review/implementation/planning-rollback-step-test-final-20261205.md).
A second independent Z.ai route timed out; under the user's explicit instruction,
that review is waived, not counted as passed.

An earlier Vibe review attempt changed three ignored private candidate files
despite read-only instructions and returned no verdict. The tested source
snapshot and shared tracked checkout were not changed. The coordinator restored
the private files byte-for-byte from that snapshot and verified their hashes;
subsequent reviewer tools were restricted to reading. Local logs, tests and
negative controls are under ignored `work/agents/resume-recovery-rollback/`.
