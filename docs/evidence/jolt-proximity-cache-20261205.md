# Per-call proximity distance reuse

The race simulation now reads each ranked car's physical traffic distance once
per proximity pass. The array belongs to that call, so later calls observe new
positions. Zero or one racer returns without reading a distance, as before.
Pair order, proximity counters and drift-contact side effects are unchanged.
Kinematic simulations retain their existing distance source.

A focused lab passes 20 checks for ordering, inclusive boundaries, counters,
drift behavior, empty/single fields, kinematic fallback, missing Jolt bodies
and changed values between calls. Its first fixture mistakenly excluded a pair
exactly at the inclusive 3.8 m boundary; the coordinator corrected the
expectation before accepting the result. The cache initially performed an
unnecessary read for one racer; a failure-before/passing-after control covers
the corrected early return.

The final source produced byte-identical 120-tick six-car Jolt traces against
the committed baseline, including the invalid-world recovery witness. Both
trace files have SHA-256
`9e00cfa1592bc55206c4b6f73c9316639096ecc9fb9d2e7a066fcabaee419071`.
In a separate isolated eight-car call-cost probe, the final source measured
36.31 µs median per proximity call versus 54.73 µs for the baseline. An earlier
A/B/B/A sample of the preceding candidate measured baseline 54.57/54.48 µs and
candidate 36.25/36.00 µs. These are local microbenchmarks, not full-race budget
measurements.

Two initial full-race samples of the preceding candidate passed 54 checks and
had identical non-timing summaries, but host load rose from 20 to 29 and p99
was 7.63 ms for baseline and 15.56 ms for candidate. The remaining samples
were stopped because contention made the comparison uninformative. No
whole-race speedup or 4 ms budget pass is claimed. The clean integration
snapshot also passed the correction/recovery runner and zero-warning scan.

The initial code and focused lab were drafted with Pi's direct `stepfun`
provider, model `step-5`; the coordinator corrected the boundary expectation,
added the empty/single control and early return, and ran the comparisons.
Independent StepFun, Mistral Large 4 and alternative DeepSeek review attempts
all timed out without a verdict. The user authorized waiving unavailable
reviews after alternative attempts; this is a review gap, not approval.

Final `src/race/race_simulation.gd` SHA-256:
`7811e487320c9834814e7ab0c7cfd1caba5725eef39919ea1140e3a223de59f7`.
