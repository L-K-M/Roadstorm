# Preparatory sliding sparks

The opt-in cosmetic controller owns one visual spark pool shared by all
cameras. It caps the pool at 128 sparks and considers at most four eligible
visible sliding fragments. Invalid or stale visibility suppresses new sparks.
The controller exposes reduced-spark and effects controls, and clearing or
tearing down the controller clears active sparks. The implementation creates
no collision bodies, race RNG use or simulation mutation.

The development slice uses the existing flat-ground debris approximation.
It does not yet demonstrate organic RaceWorld impact-to-spark emission,
road/terrain contact, in-game comfort-setting wiring, audio, visual approval,
four-view readability or performance. The RaceWorld pause case injects a
synthetic spark record to exercise pause, resume and teardown; it is not an
end-to-end impact test. Prepared car assets and the live damage path remain
release-excluded or opt-in. T17 and release acceptance remain open.

The original patch `be3df393184101c45deca54fa08ebab200e72922e6a97b3b94b199f28337f52e`
was independently reviewed. One review identified two assertions that could
not fail. They were replaced with a spawn-serial invariant for stale/invalid
visibility and a debris invariant for effects-disabled behavior. Targeted
faults caused each strengthened check to fail with clean engine logs. The
combined patch was
`77063fd32df685c369887e44edf3342e8affe8f467294e002a4dc732bfd588ba`, based on
`516ff65`; its production files match the original reviewed patch. It was
applied and independently checked against `42b6832` as well. Both scoped
rechecks passed; reports are in `review/implementation/sliding-sparks-*-20261204.md`.
The authoring route was OpenCode `opencode/seaglass-alpha-free`.

The strengthened focused lab passed 14 cases and 131 checks, and the visual
and race-integration labs passed. The latter reported 156 enabled and 18
disabled checks with matching authoritative traces and an intentional
failure-control exit. A reviewer reproduced the affected labs and the CI
validate/test stages on an isolated current-main archive. These are structural
and numeric checks, not visual, performance or release approval. Hosted CI
run `47416067607` passed all six jobs for the preceding `42b6832` yaw-test
commit; it does not cover this later spark addition.
