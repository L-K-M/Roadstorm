# Career token and record-mode entry checks

A Career attempt now validates the bound token against the saved cup, next
event and pending round before advancing GameFlow or replacing its simulation.
A foreign cup with the correct event number previously started; an isolated
real-menu Career probe reproduced that failure. The corrected source refused
wrong cup, event, round, missing cup and changed saved token without advancing
the flow or replacing the simulation. The same probe accepted a matching start
and matching rematch and refused a stale rematch. It uses a real saved Career
context followed by synthetic token changes; it does not drive a complete cup.
The baseline probe and a later exact committed-source Career run emitted a
20-object ObjectDB exit warning; another corrected run did not. The broader
RaceWorld lab passed 205 checks on the Career candidate with no logged engine
errors or warnings.

Time Attack and Arcade Rush now refuse non-Guest entry when a profile load or
write has already been refused, instead of launching without a bound session and
losing the chance to save a record. Guest remains memory-only. The isolated
8-case probe failed the four expected guard checks on the old code and passed
on the new code, including real saved-profile and Guest controls. It injects
the known refusal flags and calls handlers directly, so it does not establish
that every filesystem failure produces those flags. Its storage assertion checks
only primary-file existence. The larger scene probe originally emitted a six-object shutdown warning. A
smaller CI-discoverable check passed without warnings on this Mac.

Both production changes received independent StepFun and GLM reviews. The
Career review identified the wrong-cup/round case, which was fixed and
rechecked; its final regression was expanded afterward to cover saved-token
mismatch and rematch. The record review identified probe isolation and
false-positive gaps, which were corrected and scoped-rechecked. The smaller
CI check was added after that recheck. Remaining race-start failures after this
specific token gate are not generally transactional. Pending-result retention,
retry/export, cross-instance event ownership, and full game validation remain
open. These checks do not establish Jolt performance or release readiness.

## Probe shutdown follow-up

Verbose reproductions attributed the earlier 20-object and six-object shutdown
warnings to audio streams and playback objects; no race or scene nodes appeared
in the reported leak lists. The counts and behavior were present on both sides
of the tested changes. A separate 50-cycle feedback-player stress test released
all 100 tracked streams and playbacks with both Dummy and CoreAudio drivers.

Both scene probes now wait 0.5 seconds and one frame after freeing their last
scene. Two repeated headless Dummy-driver runs of each retained passing
behavior and logged no ObjectDB leak warning or leaked-instance lines. This is
a test cleanup measure; it does not prove all production audio shutdown or
long-session behavior is leak-free.
