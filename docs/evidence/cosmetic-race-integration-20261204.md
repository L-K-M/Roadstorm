# Development cosmetic race integration

An opt-in RaceWorld path routes retained committed Jolt impact events to one
race-owned cosmetic controller. It synchronizes presentation transforms and
visibility across cameras, preserves prior debris during recovery, and tears
down its controller on exit. The default remains disabled.

Patch SHA-256: `fa469ffad5c10cdab11b4d4ad67f9aedfeb975b282ffc2d5a78fc484a1d2a5b0`.
The private staged lab passed 17 enabled cases and 141 checks, five disabled
cases and 18 checks, matching physics traces, clean exit diagnostics and an
expected failing control. The controller and reducer labs passed 808 and 120
checks. Two independent reviews checked the repaired tick, conservative
frustum, missing-camera aging and isolated runner.

A real Jolt wall event is now consumed at the correct tick, but its contact
point lies outside the prepared Sparrow bumper box and does not change a part.
Live cosmetic damage, final mapping, four-view readability, audio, asset
release and the 4 ms physics budget remain open. This is not milestone or
release acceptance.
