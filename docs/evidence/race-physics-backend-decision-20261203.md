# Race physics backend decision (J16)

Status: **accepted for implementation** after two independent checkpoint reviews.

Use Jolt for production race-world queries, with the existing custom
`ArcadeMotor` and a phased `MotorBodyAdapter` around `CharacterBody3D`.
Keep `RaceSimulation` responsible for a single 60 Hz tick, input, race rules,
committed progress and events. The current route-locked motion remains a
regression fixture during migration. J24 replaces that motion in the
playable race and connects the same physics path to headless evaluation.
This follows the movement contract in [TECHNICAL_DESIGN](../TECHNICAL_DESIGN.md).
The simulation backend revision and affected evidence must change when J24
adopts it.

## Measurement basis

[J06](jolt-riviera-profile-20261203.md) reproduced the earlier throughput
problem with about five deep copies of a 1,802-frame course table per car
per tick. The per-query path ran at roughly 65–69 ms median in the first
two passes. With one frame-table copy at world setup, the real-track
committed adapter path stayed at or below 2.20 ms p99 for eight cars in
those passes. The final repeat also has loaded-host tails above the 4 ms
budget. The kinematic simulation measured 2.32–2.38 ms p99 with race rules
and Classic planning in three runs, and 7.09 ms p99 under host load. The
kinematic measurement excludes collision. The adapter lab's 0.90 m support
clearance also bypasses five-point support. These measurements exercise
different parts of a race tick. J24 must measure the complete integrated
path with eight cars against the 4 ms p99 gate, including support, Classic
planning, pair contacts and post-commit progress.

Cache course geometry and route lookup data when building the world.
Use the authored collision chunk sizes for geometry and visibility.
Profile planner scheduling separately, including ticks when several
planners are due. A stagger changes observations and decisions and
therefore requires replay and fairness checks.

## Integration boundaries

| Job | Responsibility |
| --- | --- |
| J15 / J25 / J26 | Carry the common motor, steerable drift, stability, qualified capped surge and versioned handling through the race command path. Keep input normalization with J29. |
| J27 | Wire five-point ground probing, support plane and surface state into the body adapter. Validate slopes, banking, crests, air and landing recovery. |
| J23 | Provide the pure coordinated swept car-pair solver, mass weighting, correction caps, world recheck contract and paired impact witnesses. |
| J24 | Own one shared snapshot and tick. Apply support, surfaces, drafting, world sweeps, custom pair response, wall impact and committed progress in order. Query the static world with explicit speculative transforms and commit accepted path segments once. Make the existing monolithic adapter step a compatibility entry point for its labs if needed. |
| J18 / J24 | Re-run seeded races, collision cases, gates, reset, replay and timing on the new backend. Check alternate rendered frame rates and eight-car performance under representative load. |
| J38 | Bind the training bridge to the production tick and freeze simulator, handling, routes and contracts with separate validation and holdout. Prove twelve logical physics ticks per nonterminal decision, including clock, RNG, support, contacts and progress parity. Re-baseline against the frozen candidate and obtain both pre-training reviews. |

Engine collision masks must exclude ordinary racer-to-racer response. The
pair resolver consumes all proposed trajectories from the same snapshot.
World movement is committed before progress consumes the accepted segments.
A position correction or reset earns no gate or lap. Both supported human
and AI drivers route through the same motor and recovery policy.

## Open gates

J06 measured an isolated adapter and an isolated race loop. Production
feasibility remains open until the combined budget, fresh-world replay and
interactive/headless parity are measured. Classify and bound the
reported Jolt scheduling stall before frame pacing sign-off. The M4B final
pilot remains gated on the production backend, frozen starter handling,
the real no-optimization dry run and the required independent reviews.

## Checkpoint disposition

StepFun 5 Preview and GLM 5.3 independently reviewed exact commit
`845cc440b66fded6b469d20a446bd8b2e936321b` and approved starting backend
implementation. StepFun also ran the 6,047-check pure-motor suite. The actual
StepFun invocation was `pi --model stepfun/step-5-preview`, despite the
report's OpenCode label. GLM ran through Pi's direct Z.ai route.

- Both reviewers found the profiler's earlier hash table ambiguous.
  [The reconciled record](jolt-riviera-profile-20261203.md#runner-revisions-across-passes)
  gives exact identities for the canonical run, final repeat and quick run.
  The final timed GDScript matches the integrated file. The shell difference
  only resolves the scratch location before assigning private cache paths.
- The loaded-tail and clearance limits are explicit above. The isolated
  lab's 2.20 ms p99 value is rounded. J24 owns a separate production
  measurement and should measure per-tick allocation from surface tuning.
- The two approvals cover this architectural choice. Starter recipe values,
  all integrated measurements, and M4B readiness remain open.

Reports: [StepFun 5 Preview](../../review/implementation/j16-j07-stepfun-845cc44.md)
and [GLM 5.3](../../review/implementation/j16-j07-glm-5-3-845cc44.md).
