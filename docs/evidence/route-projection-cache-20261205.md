# Route projection segment cache

Candidate base: `6459ed9`. The route-motion instance computes each segment's
chord and squared length once from the read-only course progress samples. Its
projection loop uses those values with unchanged search and selection logic.
CourseProgress's supported sample API is read-only; GDScript's reflective access
to private implementation fields is outside that contract.

On pinned Godot 4.7.2 macOS ARM64, a private seeded comparison against the
unaltered implementation passed 15,000 exact output comparisons over closed,
open and banked/graded courses. Route, travel-delta and open-grid labs passed
40, 65 and 157 checks; real-Jolt flat and banked start-grid labs passed 65 and
67. A 120-tick Jolt trace matched the prechange trace byte for byte (SHA-256
`9e00cfa1592bc55206c4b6f73c9316639096ecc9fb9d2e7a066fcabaee419071`).

An isolated 361-query Riviera projection microbenchmark, in A/B/B/A order,
produced identical result digests. Its per-call medians in microseconds were
11.017, 9.650, 10.904 and 12.310, respectively. Sequential uninstrumented
1,500-tick eight-car runs, in A/B/B/A order, each passed all 54 functional
checks and reported identical non-timing outcomes. Their respective tick p99s
were 8.396, 4.894, 4.835 and 10.951 ms, with host load varying throughout.
Those single shared-host samples do not establish the magnitude of the
race-level speedup. Both candidate runs exceed the 4 ms target; this is not
performance acceptance. The comparison scripts and logs are under ignored
`work/agents/resume-route-cache/`; they are local evidence, not release assets.

A fresh archive containing only the candidate runtime change passed the canonical
strict-warning import and all seven discovered engine checks, including both
intentional failure-exit proofs. The full tooling self-test was not rerun for
this candidate. Hosted CI on its base `6459ed9` passed all six jobs.

StepFun Step 5 and GLM 5.3 Flash independently reviewed the exact diff and
found no supported-contract blocking defect. The GLM review's assertion that
the cache cannot become stale is limited to the supported read-only API:
reflective mutation of the private sample fields can bypass it. Its suggested
removal of the null guard was not adopted because eager dereferencing would
change malformed-input construction behavior; the guard does not make invalid
samples supported. The differing generated `.uid` sidecar in private imports
is not part of the change. Mistral's review timed out and produced no verdict.
Review reports: [StepFun](../../review/implementation/route-cache-step-20261205.md)
and [GLM](../../review/implementation/route-cache-glm-20261205.md).
