# Solo drift scoring on opt-in Jolt

Quick Race and Career load their authored zones for either backend.
Jolt sends the accepted route sweep's credited forward travel, the
pre-advance lap and the final drift sample through the existing scorer
once the race state accepts the tick. Corrections earn zero forward
credit. Committed wall and car contacts, recovery and immunity use the
existing scoring eligibility. The scorer has no motor output.

The real Riviera Quick Race fixture fails at activation on `51924e4` and
passes all eight assertions with the change. The fixture primes an
already qualified drift on the coast sweeper. A real grounded Jolt tick
credits 0.268 m, reports about 17.45 degrees of slip and earns one point.
An invalid override leaves tick, state and point unchanged. A subsequent
manual recovery clears qualification and preserves the earlier point.

The kinematic Riviera lab passes 211 checks and earns 18 points from
four scripted drift attempts on a full lap. The pure policy lab passes
40 checks. The 1,500-tick Jolt wall and car contact regression still
reports zero mismatches. None of these checks enable Jolt by default.

Both scoped reviews passed. They identified coverage gaps for a complete
natural Jolt drift, lap rollover and refusal after rule preparation. The
fixture exercises the committed scorer and an early refusal. Whole-race
Jolt handling, acceptance and timing-mode integration remain open.
Raw checks are in `work/agents/jolt-style-score/`.
