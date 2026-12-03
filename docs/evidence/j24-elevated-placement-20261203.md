# Optional Jolt placement on elevated road

The two independent rechecks verified the six repairs at `7159a49`.
The GLM recheck also verified that placement treated relative projection
height as world elevation. In its 360-station Riviera sweep, 151
elevated anchors failed. At 2120 m the road is 35.28 m above the zero
height used for the initial query. The fix passes the committed
centreline height and transported side rise into placement. The
existing static ray and safe-anchor acceptance still determine the
installed hull pose.

- [Mistral Large 4 recheck](../../review/implementation/j24-runtime-7159a49-mistral-large-4.md)
- [GLM 5.4 recheck](../../review/implementation/j24-runtime-7159a49-glm-5-4.md)

Real RaceWorld regression on the pinned engine places a car in the
centre and 3 m to either side at 2120 m. Source `a535d72` with only
the new probe had six expected failures including all three road
queries. The candidate passed 48 checks with the new probe, its
deliberate failure returned 1, and the scan passed. The preceding
1,500-tick run preserved 549.52 m slowest rival distance and eight
invalid-world recoveries. Its p99 of 5.301 ms exceeded the 4 ms budget.

An independent development probe on a private archive with the
placement repair exercised 5,421 placements from the baked Riviera
route, with no failed placement. A coordinator RaceWorld witness with
the optional backend, fixed controls and eight cars finished one full
Riviera circuit. All eight finished without a step refusal, including
the scripted human at 118.500 s and final rival at 133.817 s. The
human hull reached 35.97 m. This run had 18 invalid-world recoveries
and a 4.641 ms p99 of simulation-only samples. Logs under
`work/agents/continuation-20261203/j24-elevation/` and
`work/agents/continuation-20261203/j24-full-runtime-witness/`.

This is one headless course, grid and input schedule. Edge recovery
and cost still need work before production adoption. The default
kinematic backend, other-course Jolt pace and cross-platform behavior
require their own evidence. Both reviewers still need to recheck the
final affected candidate.

## Final scoped rechecks

Mistral Large 4 and GLM 5.4 both verified the exact `b2a9caa` repair.
Each repeated the 48-check runtime lab and reported the p99 budget
miss separately. GLM additionally placed and obstructed the three
elevated side anchors. It found that a previous elevated anchor could
satisfy the lab's height-only check when the new placement fell back.
The regression now checks the requested horizontal anchor as well as
height. This follow-up changes the verifier only.

- [Mistral Large 4](../../review/implementation/j24-runtime-b2a9caa-mistral-large-4.md)
- [GLM 5.4](../../review/implementation/j24-runtime-b2a9caa-glm-5-4.md)
