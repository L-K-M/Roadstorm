# Arcade Rush standings and timing evidence

Arcade Rush starts one unlocked stock car from the finish line. The
three intermediate quarter crossings each add the next sector budget.
The finish preserves the elapsed time. Pause freezes the clock, retry
starts at GO, and expiry takes the player to a timed-out result. A
successful run can set a local best and pays no credits.

The measured timing catalog covers six courses and twelve cars. Each
entry retains the source course and car hashes and the attempt-file
digest. The private pinned-engine run used exact source `0b8a45a`
with archive SHA-256
`26c075d89187bc7f7f7c749ee536d0419cf86bb7afd5a38657bd263b63d6fd84`.
All 72 validation rows passed. Each contains five clean standing
laps after warm-up and four measured 0.5 second mistake trials.
The raw data are under
`work/agents/continuation-20261203/rush-calibration-matrix/`.
The committed catalog builder verifies and reduces those measurements.

Rookie and Racer use the same measured mistake margin with factors
of 1.20 and 1.10 respectively. Expert uses 1.02 and the measured
repeat variation. The reference controller is deterministic, so its
repeat variation alone supplies no human variance measurement.
The budgets and difficulty remain subject to play calibration. Records currently capture time with a reserved revision
for future style scoring.

The normal menu-to-race witness passed 17 checks. Stock Comet
finished Riviera Run in 68.663405 seconds, recorded a best on an
existing profile, retained it on an equal result, and preserved
it through an actual timed-out retry. A separate reference run used
a more conservative path follower and measured 118.993913 seconds.

Three noncolliding checkpoint arches mark the same stations used by
the timer. The windowed GL run passed 23 checks and captured the
approach to the first gate in
`work/agents/continuation-20261203/rush-gate-visuals/visual-second/arcade-rush-gate.png`.
The finish time matched the prior headless run.
