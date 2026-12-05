# Jolt recovery-hold anchor guard

A held racer previously submitted a zero-motion proposal from its current body
transform without checking that the body still occupied its validated safe
anchor. If the body was moved into static geometry while held, the held car was
already marked recovered and the generic invalid-world retry would not recover
it again; the tick could refuse. A private staggered-planning experiment exposed
this at tick 750 of the existing eight-car runtime lab.

The backend now re-anchors a held body whose transform differs from its last
validated static-safe anchor before making the zero-motion proposal. It records
that recovery through the existing per-tick and total counters. If re-anchoring
refuses after moving the body provisionally, the held path restores the exact
pre-attempt body pose and returns an error without advancing the race or the
car's recovery count. This is a scoped body-pose restoration, not a claim that
all earlier proposal-loop work is globally transactional. The guard relies on
the existing fixed course geometry and immune hold semantics.

The focused real-Jolt test failed five of 11 checks on a private source export
whose backend matched committed `7c8ddf6` byte-for-byte (SHA-256
`b070084e6e688506b5a81152a41adcac8f24cc021f4b2546db19ac5d00943629`). It
includes an unmoved hold, a small displacement and a static overlap. A separate
injected failing-anchor control failed one of 19 checks before the restoration
and passes all 19 afterward. The final test checks per-car recovery attribution,
anchor and hold restoration, progress/lap/gate preservation, and continued
advancement. Its backend and lab hashes are respectively
`729358700e1a4a4cdd1af7072d303f7aed8a66b0b00e0deb19dd5bbc71a4c8d7` and
`647e9d04190f2e0863c13d060aa37a799f640c148c8f8a44671f395abe5d565b`.

On the final source, the 1,500-tick eight-car RaceWorld lab passed 54 checks,
the 120-tick six-car trace including recovery matched the baseline byte-for-byte
(SHA-256 `723ebc5ae1fd3334c048371046d954ed271efe654358991e8d4a8a13b459b09a`),
and the imported project scan had zero failures and warnings. The motion-tick
lab passed 445 checks, including the immune-pair case. Its code excludes immune
cars from pair detection and overlap correction; this does not by itself prove
every sustained-contact situation. The local runtime p99 was 4.8 ms while
other checks were active, above the 4 ms target and not a performance claim.

Two independent initial reviews and their scoped rechecks are preserved:
[StepFun initial](../../review/implementation/jolt-hold-step-20261205.md),
[Mistral initial](../../review/implementation/jolt-hold-mistral-20261205.md),
[StepFun recheck](../../review/implementation/jolt-hold-step-recheck-20261205.md)
and [Mistral recheck](../../review/implementation/jolt-hold-mistral-recheck-20261205.md).
They did not run the tests. The first StepFun review's assertion that the
existing overlap case would pass is contradicted by the reproduced baseline
failure; both rechecks note that correction. They also prompted the refusal
rollback and per-car test assertions. The staggered-planning experiment remains
private, and whole-race, performance and release acceptance remain open.
