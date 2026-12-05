# Guest Quick Race result ownership

The menu now binds Guest ownership explicitly before the race scene starts.
GameFlow records whether an attempt is memory-only and derives reward
eligibility from that binding. A completed Guest Quick Race does not claim a
credit-save failure and remains memory-only on rematch. An existing explicit
saved-profile binding takes precedence over a stale menu selection.

The baseline synthetic result probe failed five Guest assertions; the same
probe passed on the corrected source. It enters the actual menu and race scene,
but supplies ordered checkpoint crossings instead of driving the complete
physical race. The binding probe verifies a saved profile with stale Guest slot,
Guest with a stale saved slot, and refusal of incompatible or late binding.
The GameFlow laboratory passed 16 cases and 681 checks, including saved Quick
Race and Career eligibility controls. The existing saved-player Quick Race control completed a kinematic race and
rematch with 18 checks and no failures. The scene probes and saved-player
control reported ObjectDB leak warnings on exit; those warnings remain open.

An independent StepFun review identified that the first draft could discard a
saved session based on a mutable global menu selection. The corrected explicit
binding has a failure-before/fix-after regression. The reviewer also noted that
GameFlow's saved marker alone does not prove that a session is writable; the
menu's separate refusal guard covers known Quick Race load and write refusals,
but post-race save failures and pending-result retry/export remain open.
Additional reviewer routes timed out or reached a rate limit; the second review
is waived under the user's explicit instruction, not reported as passed.

This change does not establish full Guest gameplay, physical input, rendering,
Jolt performance, or release readiness. The synthetic file check covers selected
profile and ghost files rather than all possible user-data artifacts.
