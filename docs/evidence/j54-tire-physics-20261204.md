# Tire upgrade physics

The loadout resolver now scales stock grip damping by 1.05 or 1.10 and
divides drift recovery time by the same factor. The drift-state damping
and entry behavior keep their stock values. Each upgraded car receives
its own drift tuning at race setup. Both authoritative motion paths
consume that tuning through the existing phase proposal.

StepFun 5 Preview via Pi implemented the slice. Eight checks failed in
the original loadout control. The integrated overlay passed 86 loadout
checks, the expected failure probe and five mutation probes. The drift
lab verified the real shorter recovery, unchanged stock arithmetic and
a serialized Tires replay matching its original digest. The worker also
verified the pure motor tests and all 57 replay lab checks, with the
deliberate replay failure rejected.

Garage equipment is still pending. Chassis remains refused because
the default kinematic authority lacks the committed impact-speed-loss
response that the upgrade requires. Skyline and Storm Tour still
require authentic Chassis handling before their configured fields
become playable.
