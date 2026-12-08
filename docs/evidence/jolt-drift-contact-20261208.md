# Committed Jolt contacts in drift feedback

Jolt previously inferred drift contact from two racers' route positions.
That marked some separated cars and missed real touches. The committed
wall result and resolved car pairs now set the drift contact flag for the
next tick. Recovery clears the flag. A refused preparation restores it
with the prior car state. The kinematic proximity rule, Jolt proximity
telemetry and revision-zero drift behavior retain their existing roles.

With pinned Godot 4.7.2, the real Riviera regression on `a3b43b7` and the
candidate completes 1,500 ticks on each. It compares each racer against
committed motion witnesses and accounts for recovery. Mismatches fall
from 3,280 to zero. The candidate observes 1,347 pair contacts, one wall
contact and five recoveries against 1,260, one and four on the base.

The six-course 1,500-tick workbench completes on both trees. In a separate
six-course paired full-race matrix, one grid seed per course, all 48 cars
per tree finish. Recoveries fall from 63 to 55. Both trees record zero
beyond-corridor and unclear-wall car ticks, and nine sustained speed-gap
car ticks. Alpine contributes one fewer and Metro one more speed-gap
tick. Solo and two-seat kinematic chains match across 3,600 ticks each.
The Jolt traces change as expected. Production handling and the 4 ms p99
budget still require acceptance.

The two scoped reviewers passed. They noted that the regression witnesses
one committed wall contact, derives its oracle from committed motion
results and does not force a rollback or inactive racer. Those checks
remain available for a wider integration test. Static barriers still
apply during car-contact immunity. Raw runs and the controlled race script
are in `work/agents/jolt-drift-contact/`.
