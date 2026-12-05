# Opt-in Jolt off-line preparation

The development Jolt host now has an explicit `OFF_LINE_RECOVERY` preparation
policy. It accepts only the trainable car at exactly 0.8 m beyond either side
of the conservative corridor; all other cars must remain inside. Setup requires
a preparation callback, and reset can explicitly switch between this policy
and the default in-corridor policy. Omitting the reset policy retains the
current one. Invalid policies and missing callbacks are refused before a ready
generation is torn down.

The Jolt backend preserves the validated lateral values only during the opt-in
initial installation. Normal grid placement and the public relocation/recovery
method retain their historical clamp. The policy is not enabled in the existing
training transport or normal race.

The pinned-engine lab passed 58 checks at Riviera stations 180, 420 and 650 m,
on both sides, with one twelve-tick decision per case. It also checks repeat
reset, policy switches, invalid and foreign-car positions, refusal before
teardown, and clamped public recovery. Reinstating the old initial clamp made
all six off-line anchors and the switch-to-off-line check fail. An earlier
four-argument public recovery interface failed the new interface check. The
previously committed host lifecycle lab passed 96 checks, the host difficulty
lab passed 21, and the legacy preparation lab passed its positive case and
three controls. The imported project scan passed with zero failures and
warnings. The default-placement ranking lab's 120-tick trace remained identical
at SHA-256 `723ebc5ae1fd3334c048371046d954ed271efe654358991e8d4a8a13b459b09a`.
The eight-car RaceWorld lab passed 54 functional checks; its contended p99 was
5.963 ms, above the 4 ms budget and not a performance acceptance result.

The tested host and backend SHA-256 values are
`4e5d47ff853372c3ab63d1631c2198e7d45302a4e9455e0c2948783758eee376` and
`b070084e6e688506b5a81152a41adcac8f24cc021f4b2546db19ac5d00943629`.
The lab uses one traffic arrangement and seed. Its 0.01 m check is a planar
world-anchor check, not route-coordinate parity; projection writes slightly
different route coordinates after motion. Other courses, full episodes,
contact and reward semantics, training throughput and release gates remain
unverified.

Independent review attempts did not produce a verdict: Nemotron and Mistral
timed out, GLM returned without a report, Command Code reported insufficient
credits, and the alternate ERNIE route returned a rate limit. The user
authorized waiving unavailable reviews after trying alternate models; none of
these is recorded as a pass. The coordinator inspected the candidate diff and
ran the checks above. This is a development slice, not milestone approval.
