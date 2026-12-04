# Wall contact-frame correction

Wall impact events now express their contact point relative to the accepted
collision endpoint of the contacted sweep segment, using the tick-start sweep
basis. The previous code used the segment start origin, contrary to the event
contract. The world contact point and physics response do not change.

Patch SHA-256: `c90583bcf398aa55aed7d44faff8a2903b08d9550b12f7a56093ff6d2bd226ad`.
Real-Jolt front, rear, side and low-front controls produced eight focused
failures before the fix and passed 40 checks afterward. The impact, motion,
heading, reducer and visual labs passed with matching enabled/disabled traces.
Two independent reviews checked the contract; Mistral reproduced the tests.
The controls do not exercise a yaw-changing wall contact. An early failed
setup overrode HOME and is excluded from evidence; corrected runs inherited it.

The recorded low Sparrow wall contact remains below the prepared bumper region
even after the frame correction. The appropriate contact envelope is not yet
established; real cosmetic damage, full attribution, race performance and
release acceptance remain open.
