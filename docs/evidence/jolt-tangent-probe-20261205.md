# Near-zero wall tangent experiment

Base: `cc4b2b1`. This is diagnostic evidence only; no production physics
change was accepted. The existing race still recovers at the near-zero human
contact and the separate unwitnessed AI contact.

A private instrumented 1,500-tick race retained the existing refusal and
matched the prior baseline race digest
`e814d8aa1bce4c393c1587eb2d8af41b56281c5ba9506e4ccee0af617c24561c`;
all 98 runtime checks passed. At the human contact, the existing query found
approximately 0.0038 mm of clear travel, one overlapping collider and shape,
and a matching opposing wall witness. Removing inward normal motion from the
final 0.25 m segment gave a tangent whose endpoint and full-body sweep were
clear. The later prototype run also reported a clear shape cast before it
accepted that tangent. The AI contact had no matching witness and its tangent
query was not clear. These nonmutating queries did not establish a safe slide.

A private prototype accepted a single-segment tangent only when those same
witness, endpoint, shape-cast and full-body-sweep checks passed. In the
1,500-tick scenario it accepted the first human tangent, but a subsequent
endpoint overlapped. The total invalid-world recoveries remained three,
including the deliberate injection; human distance was 334.94 m against
337.55 m in the unchanged-refusal baseline. A separate 520-tick wall fixture
confirmed the human recovery moved only from local tick 391 to 392. Its explicit
no-recovery assertion failed with both baseline and prototype; the other 26
checks passed. The car traveled 12.71 m after the measured contact in the
prototype, versus 13.27 m in the matched baseline, so this particular test did
not show a stationary car, but the prototype did not meet its objective and
was rejected. Those distances are for this local scripted case only.

An independent private fixture search using real Jolt found no faithful
clear-start reproduction in 792 simple box/wall geometries. Its eight
checks passed while explicitly reporting no positive fixture; this is not
acceptance of the prototype. Negative controls for an accepted tangent,
rollback, contact attribution and broader race cases were not completed. The
query, experimental source and logs are retained in ignored
`work/agents/resume-wall-tangent-probe/`; the search is in
`work/agents/resume-wall-slide-experiment/`. No cross-platform or release
claim follows from these tests.

A follow-up tried shortening an overlapping tangent. A bisection-derived
candidate still overlapped and was refused by the endpoint guard. A separate
bounded search sampled up to 16 shorter tangents and accepted only candidates
with clear endpoints, casts and body sweeps. In the same 520-tick fixture it
accepted four tangent plans, but the human still recovered at local tick 490
and traveled only 0.95 m after the measured contact. Both the no-recovery and
non-gluing assertions failed (2 of 27 checks). This variant was also rejected;
no production code changed. The earlier prototype and sampled-search logs are
retained alongside the other private evidence.
