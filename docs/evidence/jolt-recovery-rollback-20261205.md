# Pre-commit recovery rollback

Base `128f286`. A real-Jolt fault injection placed two racers outside the
route and forced the second recovery to fail. The common tick was refused,
but the first racer had already been relocated and its safe anchor, route,
commands, planner, rules immunity and recovery counter had changed. A second
control forced coordinated motion to refuse after a prepared recovery and
observed the same leak. A third showed that a refused motion step consumed an
existing recovery-hold tick.

The backend now journals fields changed by recovery preparation and held-tick
decrements until the coordinated motion succeeds. A refusal before that
boundary restores those fields and the recovery telemetry. Planner reset and
rules respawn immunity are deferred until the motion transaction succeeds;
recovered proposals remain collision-immune during the solve. This fixes the
observed recovery and hold mutations. It does not make the entire tick atomic:
other planning/motor state changes before motion, and failures after motion
commits, are not covered by this journal.

On the committed base, the first two controls failed 15 of 21 checks. The
initial candidate passed those but failed the two new held-timer and telemetry
checks. The revised candidate passed all 24 checks across all three controls.
The lab checks both bodies, the first car object and velocity, route and
projection state, commands, planner history, rules state, intent, hold timer,
air velocity and recovery counters. The retained lab can be run from an imported
private project copy; see `tools/jolt_recovery_rollback_lab/README.md`.

On pinned Godot 4.7.2 macOS ARM64, the revised source passed 19 existing
recovery-hold checks, 410 heading checks, 445 coordinated-motion checks, 132
impact-feed checks and the 98-check 1,500-tick eight-car race. A closed-course
120-tick trace was byte-identical to the base (SHA-256
`9e00cfa1592bc55206c4b6f73c9316639096ecc9fb9d2e7a066fcabaee419071`), and
the full race's non-timing metrics matched. The clean source archive passed
strict-warning import, seven discovered engine checks and both failure-exit
proofs; its retained rollback lab also passed all 24 checks. The complete
tooling self-test was not rerun for this candidate.

The sampled race p99 was 6.676 ms on a shared host and exceeded the 4 ms
target. The sample is not a release performance measurement or a comparison
of this change's cost. Other static/probe collision refusals and release gates
remain open. Logs, source snapshots and negative controls are in ignored
`work/agents/resume-recovery-rollback/`.

StepFun Step 5 independently reviewed the exact candidate and found no
concrete defect in the stated pre-commit recovery scope; it noted untested
combinations, recorded in the [review](../../review/implementation/recovery-rollback-step-20261205.md).
A Z.ai coding-plan route timed out; an earlier StepFun design attempt and a
Vibe GLM review attempt also timed out. Under the user's explicit instruction,
the second independent review is waived, not counted as passed.
