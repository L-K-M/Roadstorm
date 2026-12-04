# Riviera's authored drift turns

Four Riviera sweepers have explicit style zones. They start at 350,
1,383.039, 2,136.935 and 3,182.541 m in the canonical course table.
Measured heading changes over the four spans range from 89.57 to 89.96
degrees. Right turns have positive sign in the same convention as
the motor steering command. The policy resolves existing section IDs and
leaves road, progress and replay source identities intact.

StepFun 5 Preview via Pi authored the lookup and tags. The coordinator
aligned the heading convention and reproduced an ambiguous overlapping
zone before adding the refusal. Pinned Godot 4.7.2 passed 49 checks of
the final policy, including boundaries, closed-lap wraps, untagged sections,
invalid inputs, overlap refusal and the steering sign. The tagged turns
are ready for committed race sampling. No race currently awards style
credits from this catalog.
