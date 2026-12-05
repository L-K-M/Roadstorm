# Serialized Jolt spool experiment

A development-only regular-file spool exercises `JoltTrainingHost` with real
Riviera collision and eight bodies. The lab adapter allows one request in
flight across deferred setup and reset, then emits its response before reading
another. It is a small experimental protocol, not the learning pilot protocol.

The real pinned-engine lab passed queued reset, query, twelve-tick decision,
query, reset and shutdown, preserving response order and idle logical state. A
control with the busy guard removed exposed overtaking and `not_ready`
responses. A separate injected bridge-configuration failure reproduced a
nil-host error on the earlier candidate's second reset. The corrected candidate
refuses two such resets cleanly and remains able to shut down. Its probe source
SHA-256 is `280e0afa5acc30ccd8cab51dc247012c3fdcadb2a053fa2214179439423b6a52`;
the tested Python harness is `f19065c846984e80ff68da97cb5121a97021a51da95e0d1cfe6267fb305c2ea2`.

An earlier Nemotron review covered a pre-fix probe and incorrectly described
the intentionally failing overtaking control as a harness defect; it also
said setup never retries, though a later reset can retry a failed host. A final
GLM review covered the hashes above and found no blocking issue. A Mistral
final review timed out without a verdict; the user authorized waiving an
unavailable second review after alternate routes. The harness uses direct-child
handles but cannot contain engine descendants or guarantee cleanup after its
own uncatchable termination. The test's narrow reader-thread startup failure
window is also documented in its README.

This does not connect the training client to Jolt, implement curriculum
placement or establish reward/contact parity, throughput or release readiness.
