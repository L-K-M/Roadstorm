# Profiles, solo Garage and local race checkpoint

Step 5 Preview through Pi and Reflection Beam Contributor through
Command Code independently reviewed frozen `adc399b`. Both ran the
76-check solo Garage lab and returned pass for their exercised scope.
Step 5 Preview also ran the 34-check withdrawal scenario and the
1,117-check live telemetry comparison.

- [Step 5 Preview report](../../review/implementation/playable-adc399b-step-5-preview.md)
- [Reflection Beam Contributor report](../../review/implementation/playable-adc399b-reflection-beam.md)

The coordinator confirmed two defensive cases raised by Step 5 Preview.
A short live history had been accepted for a replay that requires the
standalone trace. A pending withdrawal still allowed the direct cup
service to swap the fixed entrant's car. Both regression checks failed
on the review base and passed with the new guards. The pinned replay,
stock Local Cup and live history suites passed 60, 914 and 1,117
checks respectively. The profile slot lab already covers corrupt slot
selection and independent Guest state. The actual local scenario
covers host succession and last-human termination.

The checkpoint covers the named source and tested gameplay. Later
scenery work, full release verification, and hardware input remain
separate gates.
