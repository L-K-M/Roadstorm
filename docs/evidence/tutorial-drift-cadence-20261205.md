# Tutorial drift across render gaps

Base: `cc4b2b1`. The tutorial previously sampled drift phase only when a
render frame ran. A deliberate stress probe advanced 200 committed physics
ticks without calling the tutorial's frame update: both brake-assisted and
handbrake scenarios entered drift and returned to grip, while the old tutorial
remained at its drift step. This is an intentionally extreme simulated render
gap, not evidence that normal play reaches that cadence.

DriveLab now publishes a phase-transition signal at the end of a fully
published driving tick, only when a valid drift proposal changes phase. The
tutorial observes those transitions and also samples the current phase on a
render frame, so it can recognize an already active drift. Reset uses its
separate committed-reset signal. Skip and replay ignore irrelevant events; a
reset during recovery still requires a new drift.

The real-scene UI lab passed 167 checks, including both 200-tick render-gap
drives, skip, replay, invalid-command and pre-refused-tick controls. The old
code failed both render-gap assertions. A separate instrumented comparison
recorded selected car state, body transform, drift phase and event fields for
400 committed ticks: baseline and candidate produced identical SHA-256
`4f8ff8df64dfd73472c043f13e7d16c03e339377d02fc601a7427282dd551ef9`.
This does not compare every game state field or establish human playability.

A clean archive passed pinned Godot strict import and seven discovered engine
checks, including failure-exit controls. The final source files matched the
imported copy byte-for-byte; after changing only its project name to isolate
Godot user data, the 167-check UI lab passed. It emitted its expected not-ready
warning and the intermittent two-object audio shutdown warning. The headless
DriveLab validator also passed 20 cases and 10,977 checks, with four ObjectDB
shutdown objects under the dummy audio driver. Audio warning causes remain open;
no audible, visual, physical-controller or human cadence acceptance is claimed.
Full tooling self-tests were not rerun for this slice.

GLM 5.3 Flash via Vibe independently reviewed the candidate and found no
important defect. It noted that resets have a separate signal and that
post-commit gearbox failure and real render timing are not directly tested.
Its suggestion that live adapter refusal was untested overlooked the separate
null-command check: the log shows the adapter refusal and the test verifies no
phase event. The pre-existing already-failed-lab control is separate. StepFun
and Mistral reviews timed out; under the user's instruction the second review
was waived, not counted as passed. See the review summary in
`review/implementation/tutorial-cadence-glm-20261205.md`.
