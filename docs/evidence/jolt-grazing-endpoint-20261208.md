# Jolt wall brush at Riviera tick 496

On `60c5033`, the scripted Jolt car meets the wall at running tick 387
and recovers at loop tick 496. Instrumentation of the initial translation
identified a 42 mm cast prefix with an overlapping endpoint. After the
usual 0.25 mm retreat the commit-style sweep is clear, but the explicit
hull overlap query still reports contact. A shorter 39 mm prefix is both
overlap-clear and sweep-clear and still identifies the same opposing
wall collider and shape.

The backoff tries up to four shorter prefixes only when the first
endpoint still overlaps. It keeps the minimum progress, complete path
sweep and matching opposing witness checks. It refuses a plan unless
all checks succeed. Existing clear endpoint plans follow the same
calculations.

The revised `static_clip` check fails on the base because the tick-496
recovery occurs. It passes 31/31 on the change, with 132 wall-slide
ticks, zero short slides, zero speed gaps and zero recoveries in the
521-tick trace. Distance grows from 149.55 to 159.64 m. The fixture still
checks refusals for ambiguous contacts, blocked sweeps and overlapping
starts. All five race-motion labs passed, and both solo and local
kinematic trace chains matched their base.

In 18 Jolt races per tree, covering six courses and three seeds, all
144 cars finish on each tree. The diagnostic flagged zero ticks beyond
the corridor or with an overlapping wall-contact pose. Invalid-world
recoveries drop from 196 to 185 overall. Riviera seeds 2 and 3 improve
by seven and five. Alpine seed 3 improves by one, and Alpine seed 1 and
Stormpeak seed 3 each add one recovery. Raw logs are in the ignored
`work/agents/jolt-prefix-fix/` job directory.

StepFun and GLM 5.3 Flash passed the scoped checkpoint. GLM's suggested
synthetic retry fixture is deferred. The real Riviera trace covers the
acceptance path and the existing fixture covers the unrelated refusal
guards. This change leaves the production Jolt performance and
handling gates open.
[StepFun review](../../review/implementation/jolt-grazing-stepfun-step-5-20261208.md)
and [GLM review](../../review/implementation/jolt-grazing-glm-5.3-flash-20261208.md).
