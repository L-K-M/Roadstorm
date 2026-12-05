# Experimental Jolt learning transport

This development-only local JSONL entry point uses the existing async request
poller and a real eight-car Jolt training host. It is not selected by the
training client and does not train a policy. It supports explicit intent/raw
mode selection and three bounded curriculum families; empty raw requests use
the ordinary starting grid and racer difficulty. The prototype intentionally
rejects recipes that wrap its inherited 1,000 m placement helper. It accepts
an optional diagnostic query for the host's physical transforms and identity,
without changing the ordinary query. The underlying host refuses unavailable
Jolt and never falls back to kinematic simulation.

An initial candidate accepted malformed recipe values, accepted a realized
station/gap mismatch, reused an intent episode ID after switching modes, and
rejected the raw client's null style inputs. Separate controls reproduced each
issue before fixes. The initial review also found that default raw requests
were refused, raw style arrays lacked boundary checks, and physical body state
was unavailable through queries. The corrected code rejects malformed inputs
before changing a ready host, verifies realized identity and placement before
readiness, assigns a new bridge namespace on reconstruction, accepts raw null
style inputs and default raw requests, and makes the physical snapshot opt-in.
A raw boundary control failed on the original candidate and passed after the
fix. A snapshot control failed before implementation and passed after: idle
body transforms stayed equal, and changed after a 12-tick decision.

A 30-case matrix across five stations, three families and both sides passed
one decision per case on the preceding candidate, before the raw and snapshot
changes. On the final source, an imported clean export passed the 27-request
protocol lab, with both source hashes unchanged during the run, and the
resource/script scan reported zero failures and warnings. The existing Python
Gym wrapper, using a private process adapter to point at this lab, accepted five
cases including both recovery sides and default raw, with one 12-tick decision
per case. This is compatibility evidence, not a policy-training run or proof
of complete physics/reward parity.

The first independent [StepFun review](../../review/implementation/jolt-transport-step-20261205.md)
identified the raw and physical-query gaps. Its [scoped recheck](../../review/implementation/jolt-transport-step-recheck-20261205.md)
found the raw fixes and opt-in snapshot acceptable by static inspection; it did
not run the labs. A second independent route (GLM via Pi/Mistral) timed out;
earlier OpenCode and Mistral routes also failed or timed out. The user waived
unavailable reviews after alternate attempts; this remains a review gap, not an
approval. No milestone or release gate is accepted here.

Final SHA-256 values: `jolt_transport.gd`:
`c953e9973d917dfbc36900a3d2c793fde214dc4cb1de13dce316387e7c19484f`;
`validate_protocol.py`:
`99d3d9b46cd871caf7ec1d74580873ce2f0401fbb206ca8040a7ec1f166df32c`.
Full-route placement, contact and reward parity, long episodes, authoritative
throughput, race performance and the trained opponents remain open.

A separate bounded wrapper probe completed 16 decisions (192 ticks) in each
of three families and then reset each bridge to a distinct episode ID. The
observed decision rates were 20.4, 22.5 and 20.6 decisions/s while other local
work was active. None of these short episodes ended. This is not the
preregistered 512-decision launch estimate, a full-episode distribution or an
eight-car race performance gate.
