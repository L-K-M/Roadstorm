# Race physics backend decision (J16)

Status: **proposed, pending two independent checkpoint reviews**.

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
and Classic planning but without collision. These measurements exercise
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
interactive/headless parity are measured. Reproduce and classify the
reported Jolt scheduling stall before frame pacing sign-off. The M4B final
pilot remains gated on the production backend, frozen starter handling,
the real no-optimization dry run and the required independent reviews.
