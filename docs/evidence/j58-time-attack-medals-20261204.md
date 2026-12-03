# Stock Time Attack medals

Standard stock Comet Time Attack now shows Gold, Silver and Bronze
targets during a flying lap and the earned medal on the results screen.
Other cars retain individual bests and ghosts. The game loads measured
targets only when the selected car, source recipe, track, engine and
handling revisions match the authored reference.

All six references are medians of five clean flying laps on exact
`94158595081fa1d861c4242cb535c9fe4dfbf393`. Archive SHA-256
`c92683b53d77e28964b55210efaf324a5765d292ee6ad7c56b13e42c771f165a`.
The pinned kinematic lab also completed one warm-up and five clean
standing controls per course. Targets use the existing 1.05, 1.12 and
1.25 factors and the timer's integer rounding. These development
targets still need experience calibration.

StepFun 5 Preview via Pi implemented the catalog binding. The
coordinator restored the drift-specific personal record and ghost
keys that the Engine integration had overwritten, then verified
the new keys differ from the earlier identities without rewriting
any stored entries. Intermediate development builds from `7fcd4ac`
until this correction used the old key even with active drift.

The merged paths passed reference checks on all six courses,
non-Comet and revision mismatch controls, and 37 actual menu-to-race
checks on Stormpeak. The scripted driver cleared all 66 gates in
89.936431 seconds. Gold displayed, a personal best and ghost were
saved, and the ghost played back after retry.
