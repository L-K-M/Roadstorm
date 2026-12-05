# Jolt correction credit and blocked-car recovery

This development slice separates the unwrapped physical route cursor from
credited race distance. Ordered travel contributes signed progress. A forward
positional correction never adds credit; a backward correction offsets credit,
so repeated travel cancelled by correction cannot manufacture progress. The
latter rule can penalize a car pushed backward and requires further handling
and fairness review. Gate detection still uses the ordered world-space sweep.
Classic and learning traffic gaps and proximity use physical positions; race
progress and the learning rewards use credited distance.

The existing coordinator credited a controlled 0.2 m forward correction with
no travel: distance and participant progress moved from 5.0 m to about 5.2 m,
and both learning reward revisions awarded about 0.02. A real Jolt-backed race
scene with a synthetic committed motion result reproduced this. The corrected
probe keeps progress at 5.0 through a stationary tick, awards zero in both reward
revisions, and credits only a subsequent 0.15 m travel. This is not a real
collision attribution test. A second controlled probe found that the first
candidate could credit 0.8 m across four net-zero travel/correction cycles;
the final accounting leaves progress unchanged. Backward relocation now
reconciles against the actual placed pose and cannot replay previously credited
route. Rejected placement restores the previous body pose and safe anchor;
a forced fallback checks that the physical cursor matches the accepted anchor.

The first revised race failed its ordered-gate check. Inspection showed a car
blocked against a wall while motor velocity increased, preventing the stuck
rule from triggering. Rules now receive accepted travel divided by the tick
duration, rather than the blocked motor proposal. A synthetic blocked-motion
regression failed before this change and passes after it. The complete scripted
1,500-tick eight-car Jolt runtime then passed 54 checks, including ordered gate
progress and recovery, with p99 5.489 ms. This is not a performance pass: the
4 ms target remains unmet. Actual fixed-step race behavior changes, including
traffic and recovery decisions, and needs broader course and fairness checks.

The clean imported source snapshot passed its resource/script scan with zero
warnings and the new runner: 65 route checks, 24 coordinator/learning checks,
11 cancellation/relocation checks, 11 placement checks and 3 blocked-motion
checks. The runner refused a fake engine that emitted no test summary and
returned usage error for an invalid argument. The race-rules lab passed 3,176
checks, recovery-hold lab 19, and the Jolt learning protocol 27 requests on the
final production source. The existing learning bridge suites passed 684 and
152 checks before the final rules-only and proximity edits. No policy training
was run. Open-course negative-grid handling, actual blocked-anchor behavior
across lap seams, contact attribution, reward fairness, long races and the
release performance and platform gates remain open.

Independent initial reviews from [StepFun via Pi](../../review/implementation/correction-progress-step-20261205.md)
and [Mistral Large 4 via Pi](../../review/implementation/correction-progress-mistral-20261205.md)
covered earlier source hashes, not this final revision. They identified the
relocation and correction-cancellation hazards, which were reproduced and
addressed. The StepFun review also claimed an exact gate-plane endpoint would
not cross; a 65-check route lab verifies the existing endpoint crossing and
its non-repetition. A later [Mistral recheck](../../review/implementation/correction-progress-mistral-recheck-20261205.md)
covered the intermediate anti-farming version and flagged physical proximity,
which was fixed with a failure-before/passing-after test. It did not review the
later accepted-motion rule change. Final-source StepFun and Mistral attempts,
and a different DeepSeek model through Pi/Mistral, timed out without verdicts.
The user authorized waiving unavailable reviews after alternative attempts;
these timeouts are a review gap, not approvals.

Final SHA-256 source identities:

- `src/race/race_jolt_backend.gd`: `cae01f960b4b644d8351fc9b3076b087c1c4361a70b622a70f7bc572a41ac0ee`
- `src/race/race_route_motion.gd`: `3fc11f9426775f9e41ca1413b890d728d25848de8e9307a3609431cf3bbc1255`
- `src/race/race_simulation.gd`: `12059def824ddddf79988091a82e77bebeaeca1a221f87eaec080652a5cde099`
- `src/learning/race_training_bridge.gd`: `8149428867d813aad72e74c513b41879b378f1aab19336487a4c681194b0555c`

The initial travel-delta field and synthetic route lab were drafted through
Pi's direct `stepfun` provider with `step-5`. The coordinator corrected three
fixture expectations, added signed correction accounting and endpoint tests,
implemented the backend, bridge and rules changes, and built the coordinator
probes and runner. Review routes and their revision limits are recorded above.
