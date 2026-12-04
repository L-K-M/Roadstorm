# Provisional cosmetic contact envelope

The opt-in cosmetic reducer accepts a contact up to 5 cm from an eligible
part box when no eligible box contains it exactly. Exact matches take priority;
configured order resolves ties within the exact and tolerance tiers. Invalid
or inverted bounds fail closed. This is presentation-only and does not alter
collision response or car physics.

The initial motivation is one real committed Sparrow wall hit at local point
approximately `(-0.200001, 0.174876, -1.900357)`, 42.6 mm from the prepared
front bumper box. It now detaches that bumper. The tolerance is provisional,
not a validated universal calibration. Euclidean expansion also covers box
corners and can admit nearby side or underbody points; the asset schema does
not enforce separation between tolerance regions. A clean RaceWorld side
fixture, multiple cars and real four-view readability are still required.

The original candidate patch was SHA-256
`6ae970ebee5596dae009fe13e42947340738c9f43c7cb2a045eb02ace314178f`.
Independent reviews reproduced two regressions: invalid bounds could match,
and a tolerance-only wing could beat an exact rear-bumper match in the default
regions. Both had explicit failing-before and passing-after checks. The final
combined patch was SHA-256
`b3fa2422bcc4d71891d58231a3b0c872bb29c6c3ed1e77b770ee0cdb245a724f`
on base `516ff655f563b1bc3996f08467b58bf32f838d70`. Both independent scoped
rechecks passed. The original and final reviews are retained under
`review/implementation/cosmetic-envelope-*-20261204.md`. The coordinator
recorded the actual OpenCode model invocations in those files. One reviewer
could not run an additional integration command because its automatic path
permission check rejected it; the other reviewer ran that suite successfully.

The final private source passed 185 focused contract checks, 117 real-Jolt
checks, the visual/reducer lab, race-integration lab (150 enabled and 18
disabled checks), impact-feed/motion/heading labs and their failure controls,
and the canonical strict build with six engine checks. Enabled and disabled
race traces matched. A reviewer independently reconstructed the base plus
patch byte-for-byte and reran the focused, visual, race-integration and impact
labs. The strict-build report labels its source SHA as the base; the tested
source was that base plus the final patch, not an unmodified base archive.

`--baseline` in the focused runner requires an unpatched source archive with
the lab copied into it, as described in the lab README. The real race consumer
and ordered witness capture remain opt-in. The 4 ms eight-car physics budget,
complete attribution, road-aware debris, effects, visual and hardware checks,
assets and release gates remain open. Hosted CI run `47396430504` passed all
six jobs on the preceding `516ff65` wall-frame commit.
