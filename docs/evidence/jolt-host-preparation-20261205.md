# Opt-in host preparation: integration evidence draft

A caller may supply a trusted synchronous preparation callback after a bridge
reset and before the Jolt host is built. The host checks captured identity,
episode generation and phase, finite car state and consistency of logical
and car positions. It then refreshes tick-zero traffic and the cached
observation. A callback remains trusted project code; arbitrary mutation of
unlisted bridge fields is not sandboxed. No preparation retains the existing
path.

The exact host source SHA-256 is
`afe1d7575072ff5361fc91d3c78070cb52b480b7cdb8d141f27c68e4d8d2e494`;
the validator is `c029aed5903948d7631cca0db2a0de1a6d44027d1fcfa4730ab1dc3f4db7dcae`.
Before/fix-after checks demonstrated stale-history and stale-observation
failures, plus eight episode and state guards. The final eight-body Jolt lab
passed 95 positive checks; changed-body and accepted-off-line controls each
failed exactly once as intended; the pending-body refusal case passed 72
checks. Independent reruns and the combined snapshot passed the same cases.

The tolerance is a 0.01 m planar world-anchor check against the placement
frame, not route-coordinate parity or a general 3D placement claim. At the
sampled station 420, projection differed by 0.0217927 m laterally; the largest
observed lateral difference was about 0.04345 m. The backend writes projected
coordinates back after stepping. The conservative preparation corridor is
0.5 m narrower than the backend clamp on each side, and the off-line recovery
curriculum remains refused. The pending-body test depends on placement frame
timing. This development seam is not a training transport or evidence of
reward/contact parity, throughput, learned opponents, or release readiness.

The prior runner used saved process-group IDs for delayed signals. The final
runner uses FIFO-controlled Popen direct-child supervision and does not
signal descendants, which may outlive their parent. Its 12 fake cases cover
normal operation, gates, timeout versus signal, and HUP/INT/TERM launch-window
fixtures. The original prior fixture and blocking FIFO defects were identified
by Mistral and repaired; an independent GLM scoped review and coordinator
rerun passed the revised tests. The Nemotron runner review incorrectly accepted
the earlier defective fixture and is retained only with that correction.

The GLM final source review inspected the exact host and validator bytes. An
earlier Nemotron review examined an older staged candidate and quoted final
hashes from evidence; it incorrectly interpreted the pending-body test as
Jolt correcting the mutation. The test asserts that the host rejects it, as
the final GLM review and logs confirm. A second final source review was
requested from Mistral and then Nemotron; both timed out without a new verdict.
The user authorized waiving unavailable reviews after alternate routes, so
that gap is waived rather than recorded as a pass.
