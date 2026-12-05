# Jolt publication-frame lookup

The Jolt backend now computes its initial route frame only when the fallback
projection branch uses it. The successful branch already computes a frame at
the newly projected station; the recovered branch does not use one. The
underlying route-frame lookup reads committed progress samples and does not
mutate simulation state.

On private instrumented snapshots based on `889900c`, 1,500-tick baseline
and candidate runs each passed 54 checks and produced the same behavior digest,
`ba1a11f0b1b3dc28a780e9ea4ee7b6483d1c7ed55391f423f8ef990510496ec8`.
They exercised 11,534 successful projections, 333 fallback records and 141
recovered records. Instrumented frame lookups fell from 23,542 to 11,867.
The digest covers final per-car state and the retained telemetry array, not a
complete per-tick trace. Initial runs with script errors and an incorrectly
placed baseline counter were discarded. The accepted instrumented baseline was
corrected directly, so the retained instrumentation generator alone does not
reproduce that counter placement. The two accepted snapshots and logs were
reviewed; this remains one controlled scenario.

The measurements were made while the shared host was busy and do not establish
speedup. Both runs failed the 4 ms eight-car p99 target. The change does not
close the performance gate, demonstrate a full race, or establish cross-platform
determinism.

An independent [Mistral static review](../../review/implementation/jolt-lazy-frame-mistral-20261205.md) found no important defect and identified
the instrumentation-generation limitation above. A second reviewer through the
free Command Code Beam route returned insufficient credits. Other free and GLM
routes recently timed out or failed to produce a report; the user waived the
unavailable second review. The waiver is not a passing review.

The coordinator also ran `scripts/build.sh -- --strict-warnings` on a fresh
`3aed9c7` archive with the reviewed patch. Import, resource scan, tooling
self-tests, all seven engine checks and both failure-exit proofs passed.
