# Pending-result comparison development slice

An unused, in-memory comparison component now freezes validated v2 baseline and
candidate profiles and compares the complete canonical recovered profile with
those values. Invalid integrity, mismatched identities, unclear recovery and
conflicting or stale content hold; every HOLD has `ok=false`. A matching
baseline or candidate yields an advisory decision, but `authorized` is always
false. Returned dictionaries are detached from the frozen copies.

The pinned-engine lab passed 25 cases and 440 checks in a fresh source snapshot;
its intentional-failure control exited nonzero. The same checks are registered
for canonical CI. Cases include corrupt checksums, candidate substitution,
profile-container changes, array and nested-key ordering, schema and generation
boundaries, and mutation of returned copies. No engine errors or warnings were
logged in the positive run.

Independent StepFun and GLM reviews accepted this only as an unused advisory
core. Earlier review findings led to fail-closed HOLD semantics and broader
coverage; the source header now records its single-threaded and proof
assumptions. The decision consumes a caller assertion of recovery status; it
does not hold or verify a lease, prove candidate derivation from an event,
persist a pending record, retry a write or acknowledge a result. No game path
uses this component. Pending-result retry/export, cross-instance exclusion,
restart recovery and platform durability remain open.
