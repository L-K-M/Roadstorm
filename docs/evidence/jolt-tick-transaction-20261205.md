# Compensating rollback after Jolt motion

Base: `7735f7a`. A returned rules failure or a failed rules-driven recovery
placement could occur after coordinated Jolt motion had moved the cars but
before the race clock advanced. Previously those failures left car poses,
progress, planner and rules state advanced for a tick the race had refused.

The backend now retains reusable car, body, planner and rules checkpoints until
`RaceState.advance_tick` succeeds. A returned failure before that point restores
the original car and rules-state objects and their values, body poses and safe
anchors, route and support state, drift, recovery counters, and the previous
published motion result. The normal running `RaceState` implementation
validates inputs before mutating participants; an overriding implementation that
mutates and then refuses is outside this guarantee. No telemetry or impact
report is published for the tested refused ticks.

This is compensating restoration of race-visible state after Jolt motion, not
an atomic physics transaction: Jolt or other observers may already have seen
movement, continuous rotational sweep is not established, and script errors or
failures after the logical commit are not rolled back. Those limitations remain
open. Capture is performed for all active cars, so its cost matters for the
unmet eight-car budget.

The retained real-Jolt failure lab passed 56 checks; the base failed 43 of the
same checks. It covers rules and race-state refusals, a failed recovery placement,
a prepared invalid-world recovery followed by refusal, and a failure after a
first rules-driven recovery has succeeded. It checks all eight cars, prior
object identities, rules membership, telemetry and impact publication. Thirty
ticks after an injected refusal match clean-control digests both with and
without a prepared recovery. A separate field inventory passed 44 assertions
covering the 15 current car-state and 25 rules-state fields. Negative controls
omitting a field failed their intended assertions without engine script errors.

Pinned Godot 4.7.2 on macOS ARM64 passed the existing 44-check recovery
rollback, 19-check recovery hold, 645-check race state, 3,176-check rules,
522-check planner, 410-check heading, 445-check coordinated motion, 132-check
impact, 65/67 flat/banked open-track, and 6,047-check pure motor suites. A
120-tick race trace matched the base byte-for-byte, SHA-256
`9e00cfa1592bc55206c4b6f73c9316639096ecc9fb9d2e7a066fcabaee419071`.
A fresh archive passed strict-warning import, seven discovered engine checks
and their deliberate-failure controls, plus all three retained transaction
labs. The full tooling self-test was not rerun.

StepFun provided design analysis before implementation, but no independent
review of the final candidate completed. Read-only StepFun Step 5, Mistral
Large 4, and Z.ai GLM 5.4 review attempts timed out; free DeepSeek and Particle
routes returned usage-limit errors. The user explicitly authorized waiving
reviews when alternatives fail, so the two candidate reviews are waived, not
reported as passed. The coordinator inspected the implementation and tests.
Local logs and fault controls are under ignored
`work/agents/resume-postcommit-rollback/`.

Six 1,500-tick eight-car runs passed 98 checks each and had identical
non-timing metrics. Baseline/candidate/candidate/baseline p99 values were
5.078, 4.980, 7.132 and 4.873 ms; a further baseline/candidate pair measured
5.329 and 4.981 ms. Shared-host load and the high outlier prevent a reliable
overhead estimate from this small sample. Every result exceeded the 4 ms
budget, which remains open. These runs do not establish release performance.
